local addonName, ns = ...

local GameTooltip = GameTooltip

-- Questie's tooltips on this map. Hovering a Questie icon builds its tooltip (and tints the icons
-- of the same quest) from the pins Blizzard's own, hidden, world map holds, and that map stays on
-- the player's zone: in other zones Questie found nothing. While a Questie icon is on this map,
-- its hover handler is swapped for one that hands Questie's own tooltip function the Questie icons
-- clustered around it here; Questie's handler goes back as soon as the icon leaves this map.
-- Questie's internals: if an update renames them, its icons simply keep Questie's own handler.
local QuestieTooltips = {}
ns.QuestieTooltips = QuestieTooltips

local TOOLTIP_MODULE, WAYPOINT_HOVER_MODULE = "MapIconTooltip", "WaypointHover"

-- Icons whose hover handler is swapped.
local isSwapped = {}

-- Returns Questie's module of this name, or nil without Questie.
local function GetQuestieModule(name)
  local questieLoader = _G.QuestieLoader
  local modules = questieLoader and questieLoader._modules
  return modules and modules[name]
end

-- Shows a hovered Questie icon's tooltip, listing the Questie icons clustered around it here.
local function OnQuestieIconEnter(icon)
  local tooltip = GetQuestieModule(TOOLTIP_MODULE)
  if not tooltip or type(tooltip.ShowOnTooltip) ~= "function" then
    return
  end
  -- As Questie's own handler does: a hovered patrol path's tooltip must end first.
  local waypointHover = GetQuestieModule(WAYPOINT_HOVER_MODULE)
  if waypointHover and type(waypointHover.End) == "function" then
    waypointHover.End(icon)
  end
  tooltip.ShowOnTooltip(icon, GameTooltip, nil, ns.Pins:GetIconsNear(icon))
end

-- Swaps a Questie icon's hover handler while the icon is on this map.
function QuestieTooltips:Attach(icon)
  if isSwapped[icon] then
    return
  end
  local tooltip = GetQuestieModule(TOOLTIP_MODULE)
  if tooltip and tooltip.Show and icon:GetScript("OnEnter") == tooltip.Show then
    icon:SetScript("OnEnter", OnQuestieIconEnter)
    isSwapped[icon] = true
  end
end

-- Gives a Questie icon its own hover handler back as it leaves this map.
function QuestieTooltips:Detach(icon)
  if isSwapped[icon] then
    isSwapped[icon] = nil
    local tooltip = GetQuestieModule(TOOLTIP_MODULE)
    if tooltip and tooltip.Show then
      icon:SetScript("OnEnter", tooltip.Show)
    end
  end
end

-- True when an icon is one of Questie's for this quest, and shown: its objectives and its
-- turn-in. Questie keeps the quest on its icons (data.Id) and hides filtered ones (hidden); its
-- manual icons (townsfolk) carry other kinds of IDs, which are left out.
function QuestieTooltips:IsQuestIcon(icon, questID)
  local data = icon.data
  return data ~= nil and data.Id == questID and not icon.hidden and not icon.isManualIcon
end

-- Returns the name a Questie icon shows (its NPC or object), and its quest's title when it has
-- one, or nil. Questie keeps them on its icons (data.Name, data.QuestData.name).
function QuestieTooltips:GetIconName(icon)
  local data = icon.data
  if type(data) ~= "table" or type(data.Name) ~= "string" then
    return nil
  end
  local quest = type(data.QuestData) == "table" and data.QuestData.name
  return data.Name, type(quest) == "string" and quest or nil
end

-- Questie's patrol paths (the lines an NPC walks). Questie draws them straight onto Blizzard's
-- world map canvas with its own line renderer (not as map icons, so the icon layer never sees
-- them); here the same renderer draws them onto a canvas of this map, in atlas yards. Each path
-- follows its Questie icon (hidden, faded, highlighted), Questie's path settings, and this map's
-- settings for Questie's icons (the legend's switch, the zoom they hide at).
-- Questie's internals (QuestieWaypoints, WaypointRenderer, WaypointMap): if an update renames
-- them, no paths show.
-- shortcut: a Shift- or Ctrl-click on a path does nothing here (on Blizzard's map it reaches
-- the NPC's icon); hand clicks to Questie's WaypointHover.Click if that is missed.
local QuestiePaths = {}
ns.QuestiePaths = QuestiePaths

local QUESTIE = "Questie"
-- Lines keep their width on screen: they are redrawn once a zoom settles, or sooner when the
-- width has drifted this far (as Questie does on Blizzard's map).
local ZOOM_REDRAW_DRIFT = 0.25

-- The canvas (its units are atlas yards), Questie's renderer on it, and the routes drawn:
-- route -> { view, path }.
local canvas, pathRenderer
local drawn = {}
-- The drawn routes as a list, for Questie's nearest-path search; and whether they changed since
-- the last hover check, with that check's cursor.
local targets, isHoverStale, hoverX, hoverY = {}, true, nil, nil
-- Questie changed its paths (or how they show) since the last draw.
local isDirty, isHooked = true, false
-- The zoom the lines' width was drawn for, and the zoom of the last draw.
local drawnYardsPerPixel, lastYardsPerPixel
-- path -> its points and bounds in atlas yards, or false off this map.
local atlasPaths = setmetatable({}, { __mode = "k" })

local function MarkDirty()
  isDirty = true
end

-- Returns Questie's path registry once Questie and its line renderer are there, hooking its
-- changes and making the renderer the first time.
local function GetWaypoints()
  local waypoints, lines = GetQuestieModule("QuestieWaypoints"), GetQuestieModule("WaypointRenderer")
  local questie = _G.Questie
  if not (waypoints and type(waypoints.paths) == "table"
      and type(waypoints.WorldMapAlpha) == "function" and type(waypoints.Color) == "function"
      and lines and type(lines.New) == "function"
      and type(questie) == "table" and questie.db and questie.db.profile) then
    return nil
  end
  if not isHooked then
    isHooked = true
    local waypointMap = GetQuestieModule("WaypointMap")
    if waypointMap and type(waypointMap.Invalidate) == "function" then
      -- Questie calls this whenever paths, their visibility or their highlight change.
      hooksecurefunc(waypointMap, "Invalidate", MarkDirty)
    end
    pathRenderer = lines.New(canvas)
  end
  return waypoints, questie.db.profile
end

-- Returns a path's points and bounds in atlas yards, or false when its zone is off this map. A
-- zone's 0-100 position is linear in atlas yards, so its two corners place every point.
local function GetAtlasPath(path)
  local atlas = atlasPaths[path]
  if atlas == nil then
    atlas = false
    local x0, y0 = ns.PointLayer:GetZonePoint(path.uiMapId, 0, 0)
    local x1, y1 = ns.PointLayer:GetZonePoint(path.uiMapId, 1, 1)
    if x0 and x1 and type(path.points) == "table" and #path.points >= 2 then
      atlas = { points = {}, x0 = math.huge, y0 = math.huge, x1 = -math.huge, y1 = -math.huge }
      for i, point in ipairs(path.points) do
        local x, y = x0 + point.x / 100 * (x1 - x0), y0 + point.y / 100 * (y1 - y0)
        atlas.points[i] = { x = x, y = y }
        atlas.x0, atlas.y0 = math.min(atlas.x0, x), math.min(atlas.y0, y)
        atlas.x1, atlas.y1 = math.max(atlas.x1, x), math.max(atlas.y1, y)
      end
    end
    atlasPaths[path] = atlas
  end
  return atlas
end

-- Takes every drawn path off the map.
local function ReleaseAll()
  for route, entry in pairs(drawn) do
    pathRenderer:Release(entry.view)
    drawn[route] = nil
  end
  wipe(targets)
  isHoverStale = true
end

-- True while Questie's paths changed and the map has not drawn them yet, or a zoom ended on
-- lines drawn for another width.
function QuestiePaths:IsPending()
  return isDirty or drawnYardsPerPixel ~= lastYardsPerPixel
end

-- Draws Questie's paths in view. A patrol several icons own (an NPC with three quests) is drawn
-- once: its highlighted copy, else its most visible one, as on Blizzard's map.
function QuestiePaths:Draw(camX, camY, yardsPerPixel, width, height)
  local wasDirty = isDirty
  isDirty = false
  local waypoints, profile = GetWaypoints()
  if not waypoints or ns.map.db.hiddenAddons[QUESTIE]
      or yardsPerPixel > ns.map:GetAddonZoomLimit(QUESTIE) then
    if pathRenderer then
      ReleaseAll()
    end
    canvas:Hide()
    drawnYardsPerPixel, lastYardsPerPixel = nil, nil
    return
  end
  canvas:SetScale(1 / yardsPerPixel)
  canvas:ClearAllPoints()
  -- Offsets are in the canvas's own scaled units: yards.
  canvas:SetPoint("TOPLEFT", canvas:GetParent(), "TOPLEFT", width / 2 * yardsPerPixel - camX,
    -(height / 2 * yardsPerPixel - camY))
  canvas:Show()

  local isSettled = yardsPerPixel == lastYardsPerPixel
  lastYardsPerPixel = yardsPerPixel
  local isRestyled = wasDirty
  if not drawnYardsPerPixel or yardsPerPixel ~= drawnYardsPerPixel and (isSettled
      or math.abs(yardsPerPixel / drawnYardsPerPixel - 1) > ZOOM_REDRAW_DRIFT) then
    drawnYardsPerPixel, isRestyled = yardsPerPixel, true
  end

  local halfWidth, halfHeight = width / 2 * yardsPerPixel, height / 2 * yardsPerPixel
  local routes = {}
  for path in pairs(waypoints.paths) do
    local atlas = GetAtlasPath(path)
    local alpha = atlas and atlas.x1 >= camX - halfWidth and atlas.x0 <= camX + halfWidth
      and atlas.y1 >= camY - halfHeight and atlas.y0 <= camY + halfHeight
      and waypoints.WorldMapAlpha(path)
    if alpha then
      local rank = alpha + (path.highlighted and 2 or 0)
      local best = routes[path.route]
      if not best or rank > best.rank then
        routes[path.route] = { path = path, alpha = alpha, rank = rank, atlas = atlas }
      end
    end
  end
  for route, entry in pairs(drawn) do
    if not routes[route] then
      pathRenderer:Release(entry.view)
      drawn[route] = nil
    end
  end
  for route, shown in pairs(routes) do
    local entry, path = drawn[route], shown.path
    local isNew = not entry or entry.path ~= path
    if isNew or isRestyled then
      local style = { thickness = (profile.waypointWidth or 3) * drawnYardsPerPixel,
        color = waypoints.Color(path), alpha = shown.alpha, frameLevel = canvas:GetFrameLevel() }
      if isNew then
        local atlas = shown.atlas
        entry = { view = pathRenderer:Draw(entry and entry.view, { atlas.points }, style),
          path = path, points = atlas.points,
          bounds = { atlas.x0, atlas.y0, atlas.x1, atlas.y1 } }
        drawn[route] = entry
        entry.view:Show()
      else
        pathRenderer:Restyle(entry.view, style)
      end
    end
  end
  wipe(targets)
  for _, entry in pairs(drawn) do
    targets[#targets + 1] = entry
  end
  isHoverStale = true
end

-- Tells Questie which path the cursor (in atlas yards, nil off the map) is on, as Questie's own
-- check does on Blizzard's map: Questie then opens the NPC's tooltip on its icon and highlights
-- its paths. Only over the bare map, so icons and buttons on top win.
function QuestiePaths:Hover(cursorX, cursorY, yardsPerPixel)
  if cursorX == hoverX and cursorY == hoverY and not isHoverStale then
    return
  end
  local hover = GetQuestieModule(WAYPOINT_HOVER_MODULE)
  local geometry = GetQuestieModule("WaypointGeometry")
  local compat = GetQuestieModule("QuestieCompat")
  if not (hover and type(hover.Set) == "function" and type(hover.Radius) == "function"
      and geometry and type(geometry.Nearest) == "function"
      and compat and type(compat.GetMouseFocus) == "function") then
    return
  end
  hoverX, hoverY, isHoverStale = cursorX, cursorY, false
  local nearest
  if cursorX and targets[1] and canvas:IsShown()
      and compat.GetMouseFocus() == canvas:GetParent() then
    -- Questie's reach is in screen pixels.
    nearest = geometry.Nearest(targets, cursorX, cursorY, hover.Radius() * yardsPerPixel)
  end
  local path = nearest and nearest.path
  hover.Set("map", path, path and path.owner)
end

-- Creates the paths' canvas on the map, under other addons' icons.
function QuestiePaths:Create(parent)
  canvas = CreateFrame("Frame", nil, parent)
  canvas:SetSize(1, 1)
  canvas:SetFrameLevel(parent:GetFrameLevel() + ns.Style.Map.FRAME_LEVELS.PLACES)
  canvas:Hide()
  -- The map closed or the paths went: the hovered path's tooltip and highlight end.
  canvas:SetScript("OnHide", function()
    local hover = GetQuestieModule(WAYPOINT_HOVER_MODULE)
    if hover and type(hover.Set) == "function" then
      hover.Set("map", nil)
    end
    isHoverStale = true
  end)
end
