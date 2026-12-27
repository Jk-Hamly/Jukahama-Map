local addonName, ns = ...

local L = ns.L
local Module = ns.map

local debugprofilestop = debugprofilestop
local GameTooltip = GameTooltip

-- Places the game itself knows, drawn on the map from the game's own map data (flight paths, and
-- the map links Blizzard's zone maps show as boats and zeppelins, kept only while the data addon
-- has no ports of its own), and the legend panel that shows or hides each kind of place on the
-- map: these, the townsfolk, dungeons and ports (MapPlaces.lua), and each addon's icons.
local Legend = {}
ns.Legend = Legend

-- The legend panel's sections, each a heading and its kinds: a kind's setting in db.legend, its
-- name, and its icon (an atlas, or a texture; none for a switch that only widens another kind).
-- The townsfolk sections take their kinds from MapPlaces.lua; the addons' section is filled as
-- addons' icons are seen.
local TRAVEL = {
  { key = "flightPaths", label = L["Flight paths"], atlas = "taxinode_neutral" },
  { key = "enemyFlightPaths", label = L["Enemy flight paths"] },
  { key = "ports", label = L["Ports"] },
}
-- The other faction's flight path icon, by the player's faction.
local ENEMY_ATLASES = { Horde = "taxinode_alliance", Alliance = "taxinode_horde" }
-- Flight path icons (Blizzard's boots): the player's own green until learned; once learned, and
-- the other faction's always, their faction's colour (neutral yellow, Horde red, Alliance blue).
local UNDISCOVERED_ATLAS = "taxinode_undiscovered"
local FACTION_ATLASES = {
  [Enum.FlightPathFaction.Neutral] = "taxinode_neutral",
  [Enum.FlightPathFaction.Horde] = "taxinode_horde",
  [Enum.FlightPathFaction.Alliance] = "taxinode_alliance",
}
-- A flight master's map lists the flight paths the player knows (Forever's server marks none as
-- undiscovered on the world map), so each time one opens, or changes, they are noted.
local TAXI_EVENTS = { "TAXI_NODE_STATUS_CHANGED", "TAXIMAP_OPENED" }

local layer, panel
-- The places found so far: { kind, button, icon, x, y (atlas yards) }; and each by its ID (a
-- flight path's node ID, a port's area POI), as maps overlap (a continent lists its zones' too).
local points, pointsByID = {}, {}
-- The maps still to ask, and the next one; nil until collecting starts.
local mapsToAsk, nextMap
local drawnYardsPerPixel
-- True while the map is zoomed out past the travel group's limit (db.hideZoom), so its places
-- are hidden.
local isZoomHidden = false
-- The panel's rows (checkbox or heading), pooled by type.
local rowPool = { checkbox = {}, heading = {} }

-- Names a place in a tooltip, with where a port leads.
local function OnPointEnter(button)
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(button.name)
  if button.description and button.description ~= "" then
    GameTooltip:AddLine(button.description, 1, 1, 1, true)
  end
  if button.linkedUiMapID then
    local info = C_Map.GetMapInfo(button.linkedUiMapID)
    if info then
      GameTooltip:AddLine(L["Click: show %s"]:format(info.name), GREEN_FONT_COLOR:GetRGB())
    end
  end
  GameTooltip:Show()
end

-- Hides a place's tooltip.
local function OnPointLeave(button)
  if GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- A click on a port shows the map it leads to.
local function OnPointClick(button)
  if button.linkedUiMapID then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    Module:ShowZoneMap(button.linkedUiMapID)
  end
end

-- Places a point's icon on the layer for the current zoom.
local function PlacePoint(point)
  point.button:ClearAllPoints()
  point.button:SetPoint("CENTER", layer, "TOPLEFT", point.x / drawnYardsPerPixel,
    -point.y / drawnYardsPerPixel)
end

-- Adds a place given in a map's 0-1 coordinates with its icon (an atlas), once per id; asked
-- again, it only takes its new kind and icon (a flight path just learned).
local function AddPoint(kind, id, uiMapID, info, atlas)
  local known = pointsByID[id]
  if known ~= nil then
    if known and (known.kind ~= kind or known.atlas ~= atlas) then
      known.kind, known.atlas = kind, atlas
      known.icon:SetAtlas(atlas)
      known.button:SetShown(Module.db.legend[kind] and not isZoomHidden)
    end
    return
  end
  -- Marked before converting, so a place off this map is not asked about again.
  pointsByID[id] = false
  local x, y = ns.Data:GetMapPositionAtlas(uiMapID, info.position)
  if not x then
    return
  end

  local size = Module.db.iconSizes.places
  local button = CreateFrame("Button", nil, layer)
  button:SetSize(size, size)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints()
  icon:SetAtlas(atlas)
  button.name, button.description = info.name, info.description
  button.linkedUiMapID = info.linkedUiMapID
  button:SetScript("OnEnter", OnPointEnter)
  button:SetScript("OnLeave", OnPointLeave)
  button:SetScript("OnClick", OnPointClick)
  button:SetShown(Module.db.legend[kind] and not isZoomHidden)

  local point = { kind = kind, atlas = atlas, button = button, icon = icon, x = x, y = y }
  points[#points + 1] = point
  pointsByID[id] = point
  if drawnYardsPerPixel then
    PlacePoint(point)
  end
end

-- Adds one map's flight paths (neutral and the player's faction's, green until known; and the
-- other faction's) and its ports.
local function AskMap(uiMapID, playerFaction)
  local known = Legend:GetKnownFlightPaths()
  for _, node in ipairs(C_TaxiMap.GetTaxiNodesForMap(uiMapID)) do
    local kind, atlas = "enemyFlightPaths", FACTION_ATLASES[node.faction] or node.atlasName
    if node.faction == Enum.FlightPathFaction.Neutral or node.faction == playerFaction then
      kind = "flightPaths"
      if node.isUndiscovered or not known[node.nodeID] then
        atlas = UNDISCOVERED_ATLAS
      end
    end
    AddPoint(kind, node.nodeID, uiMapID, node, atlas)
  end
  if not ns.Places:HasPorts() then
    for _, link in ipairs(C_Map.GetMapLinksForMap(uiMapID)) do
      AddPoint("ports", "port" .. link.areaPoiID, uiMapID, link, link.atlasName)
    end
  end
end

-- Asks the game for the next maps' places until the deadline.
local function Collect(deadline)
  if not mapsToAsk then
    mapsToAsk, nextMap = ns.Data:GetZoneMaps(), 1
  end
  local playerFaction = UnitFactionGroup("player") == "Horde" and Enum.FlightPathFaction.Horde
    or Enum.FlightPathFaction.Alliance
  while nextMap <= #mapsToAsk do
    if debugprofilestop() > deadline then
      return
    end
    AskMap(mapsToAsk[nextMap], playerFaction)
    nextMap = nextMap + 1
  end
  local counts = {}
  for _, point in ipairs(points) do
    local key = point.atlas == UNDISCOVERED_ATLAS and "undiscovered" or point.kind
    counts[key] = (counts[key] or 0) + 1
  end
  ns:Debug(("Map: %d maps; %d known, %d undiscovered, %d enemy flight paths; %d ports")
    :format(#mapsToAsk, counts.flightPaths or 0, counts.undiscovered or 0,
      counts.enemyFlightPaths or 0, counts.ports or 0))
end

-- Asks every map for its flight paths again, a few each frame while the map is drawn, so one just
-- learned changes kind.
local function AskAgain()
  if mapsToAsk then
    nextMap = 1
  end
end

-- Returns the set of flight paths (node ID -> true) this character has been seen to know, by
-- realm and name, kept in the settings.
function Legend:GetKnownFlightPaths()
  local character = UnitName("player") .. "-" .. GetRealmName()
  local known = Module.global.knownFlightPaths[character]
  if not known then
    known = {}
    Module.global.knownFlightPaths[character] = known
  end
  return known
end

-- A flight master's map opened or changed: notes every flight path on it the player can fly to
-- (or is at), then asks the maps again so they change kind.
local function OnTaxiMapChanged()
  local mapID = GetTaxiMapID()
  if not mapID then
    return
  end
  local known = Legend:GetKnownFlightPaths()
  -- A flight master's map says which flight paths the player can fly to (Reachable) or is at
  -- (Current); the rest are Unreachable, which are the undiscovered ones (it lists even unused
  -- placeholders that way), so only the first two are noted.
  -- shortcut: a known flight path with no route from this flight master stays green, until a
  -- flight master that connects to it is opened.
  for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(mapID)) do
    if node.state ~= Enum.FlightPathState.Unreachable then
      known[node.nodeID] = true
    end
  end
  AskAgain()
end

-- Forgets the flight paths this character was seen to know; the next flight master notes them
-- again.
function Module:ForgetKnownFlightPaths()
  wipe(Legend:GetKnownFlightPaths())
  AskAgain()
end

-- Starts noting known flight paths at flight masters, from login, whether or not the map has been
-- opened.
function Legend:Watch()
  for _, event in ipairs(TAXI_EVENTS) do
    ns.Events:Register(Legend, event, OnTaxiMapChanged)
  end
end

-- True while the game's places are still being gathered.
function Legend:IsPending()
  return not mapsToAsk or nextMap <= #mapsToAsk
end

-- Moves the places' layer with the camera, places the icons for a new zoom, and gathers more
-- places until deadline (a debugprofilestop time), so the first opening spreads that work over
-- frames instead of stalling. Icons sit in atlas yards on the layer, so panning moves the layer
-- only.
function Legend:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  layer:ClearAllPoints()
  layer:SetPoint("TOPLEFT", layer:GetParent(), "TOPLEFT", width / 2 - camX / yardsPerPixel,
    -(height / 2 - camY / yardsPerPixel))
  if yardsPerPixel ~= drawnYardsPerPixel then
    drawnYardsPerPixel = yardsPerPixel
    -- Only the icons on show (fading out ones too): a hidden one is placed as it fades in.
    for _, point in ipairs(points) do
      if point.button:IsShown() then
        PlacePoint(point)
      end
    end
    local isHidden = yardsPerPixel > Module:GetZoomLimit("travel")
    if isHidden ~= isZoomHidden then
      isZoomHidden = isHidden
      self:ApplySettings()
    end
  end
  if self:IsPending() then
    Collect(deadline)
  end
end

-- Returns the addons the legend offers a filter for (and the settings their own icon settings):
-- installed, loaded addons whose icons this map shows, and no others.
local function GetAddons()
  local names = ns.Pins:GetAddons()
  for _, source in ipairs({ ns.Gather, ns.HandyNotes, ns.RareScanner, ns.Wuber }) do
    if source:IsAvailable() and C_AddOns.IsAddOnLoaded(source.ADDON)
        and not tContains(names, source.ADDON) then
      names[#names + 1] = source.ADDON
    end
  end
  table.sort(names)
  return names
end

-- The same list, for the settings' page of each addon's icons.
function Legend:GetAddons()
  return GetAddons()
end

-- Returns the legend's columns, each its sections top to bottom: { label, kinds }.
local function GetSections()
  local Places = ns.Places
  local icons = ns.Style.Map.PLACE_ICONS
  local function WithIcons(kinds)
    local list = {}
    for _, kind in ipairs(kinds) do
      local icon = icons[kind.key]
      list[#list + 1] = { key = kind.key, label = kind.label, atlas = icon.atlas,
        texture = icon.texture }
    end
    return list
  end
  local travel = {}
  for _, kind in ipairs(TRAVEL) do
    travel[#travel + 1] = kind
  end
  travel[#travel + 1] = { key = Places.DUNGEONS.key, label = Places.DUNGEONS.label,
    atlas = ns.Style.Map.DUNGEON_ATLAS }
  local townsfolk = WithIcons(Places.TOWNSFOLK)
  local trainers = WithIcons(Places.TRAINERS)
  trainers[#trainers + 1] = { key = Places.OTHER_CLASSES_KEY, label = L["Other classes'"] }
  local addons = {}
  for _, name in ipairs(GetAddons()) do
    local icon = C_AddOns.DoesAddOnExist(name) and C_AddOns.GetAddOnMetadata(name, "IconTexture")
    addons[#addons + 1] = { addon = name, label = L[name], texture = icon or nil }
  end
  return {
    { { label = L["Travel"], kinds = travel }, { label = L["Townsfolk"], kinds = townsfolk } },
    { { label = L["Trainers"], kinds = trainers },
      { label = L["Vendors"], kinds = WithIcons(Places.VENDORS) } },
    { { label = L["Other addons' icons"], kinds = addons } },
  }
end

-- Returns whether a legend row's kind is shown.
local function IsKindShown(kind)
  if kind.addon then
    return not Module.db.hiddenAddons[kind.addon]
  end
  return Module.db.legend[kind.key]
end

-- A legend checkbox was clicked: shows or hides its kind.
local function OnKindClick(checkbox)
  local kind = checkbox.kind
  if kind.addon then
    Module:SetAddonShown(kind.addon, checkbox:GetChecked())
  else
    Module:SetLegendShown(kind.key, checkbox:GetChecked())
  end
end

-- Returns a pooled panel row of a type ("checkbox" or "heading"), made the first time.
local function AcquireRow(rowType, index)
  local pool = rowPool[rowType]
  local row = pool[index]
  if row then
    return row
  end
  local Style = ns.Style
  local metrics = Style.Map
  local content = panel.content
  if rowType == "heading" then
    row = Style:CreateText(content, "SMALL")
  else
    local size, gap = metrics.LEGEND_ROW_HEIGHT, metrics.LEGEND_GAP
    row = Style:CreateCheckbox(content, "")
    row:SetSize(size, size)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(metrics.LEGEND_ICON_SIZE, metrics.LEGEND_ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "RIGHT", gap, 0)
    row:SetScript("OnClick", OnKindClick)
  end
  pool[index] = row
  return row
end

-- Shows a checkbox row for a kind at offset (x, y) in the panel's content; returns its width.
local function ShowKindRow(row, kind, x, y)
  local metrics = ns.Style.Map
  local gap = metrics.LEGEND_GAP
  row.kind = kind
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", x, -y)
  row.Text:SetText(kind.label)
  row.Text:ClearAllPoints()
  if kind.atlas or kind.texture then
    if kind.atlas then
      row.icon:SetAtlas(kind.atlas)
      row.icon:SetTexCoord(0, 1, 0, 1)
    else
      row.icon:SetTexture(kind.texture)
      row.icon:SetTexCoord(unpack(metrics.ICON_TEXCOORD))
    end
    row.icon:Show()
    row.Text:SetPoint("LEFT", row.icon, "RIGHT", gap, 0)
  else
    row.icon:Hide()
    row.Text:SetPoint("LEFT", row, "RIGHT", gap, 0)
  end
  local labelWidth = gap + (row.icon:IsShown() and metrics.LEGEND_ICON_SIZE + gap or 0)
    + row.Text:GetStringWidth()
  -- The whole row, icon and name too, toggles it.
  row:SetHitRectInsets(0, -labelWidth, 0, 0)
  row:SetChecked(IsKindShown(kind))
  row:Show()
  return metrics.LEGEND_ROW_HEIGHT + labelWidth
end

-- Lays the panel out: its columns left to right, each its sections top to bottom, a section its
-- heading and then a checkbox per kind; a section with no kinds (no addons' icons yet), and a
-- column left with none, is left out.
local function LayoutPanel()
  local metrics = ns.Style.Map
  local padding, rowHeight, gap = metrics.SEARCH_PADDING, metrics.LEGEND_ROW_HEIGHT,
    metrics.LEGEND_GAP
  local x, height = 0, 0
  local headings, checkboxes = 0, 0
  for _, column in ipairs(GetSections()) do
    local width, y = 0, 0
    for _, section in ipairs(column) do
      if #section.kinds > 0 then
        if width == 0 and headings > 0 then
          x = x + metrics.LEGEND_COLUMN_GAP
        elseif y > 0 then
          y = y + metrics.LEGEND_SECTION_GAP
        end
        headings = headings + 1
        local heading = AcquireRow("heading", headings)
        heading:ClearAllPoints()
        heading:SetPoint("TOPLEFT", panel.content, "TOPLEFT", x, -(y + gap))
        heading:SetText(section.label)
        heading:Show()
        width = math.max(width, heading:GetStringWidth())
        y = y + gap + heading:GetStringHeight() + gap
        for _, kind in ipairs(section.kinds) do
          checkboxes = checkboxes + 1
          width = math.max(width, ShowKindRow(AcquireRow("checkbox", checkboxes), kind, x, y))
          y = y + rowHeight + metrics.LEGEND_ROW_SPACING
        end
      end
    end
    x = x + width
    height = math.max(height, y)
  end
  for i = headings + 1, #rowPool.heading do
    rowPool.heading[i]:Hide()
  end
  for i = checkboxes + 1, #rowPool.checkbox do
    rowPool.checkbox[i]:Hide()
  end
  local width = math.max(x, panel.title:GetStringWidth())
  panel.content:SetSize(math.max(1, width), math.max(1, height))
  panel:SetSize(padding * 2 + width, padding * 2 + panel.title:GetStringHeight() + gap + height)
end

-- Shows or hides each kind of place, and the panel's checkboxes, from the settings.
function Legend:ApplySettings()
  local shown = Module.db.legend
  isZoomHidden = drawnYardsPerPixel ~= nil
    and drawnYardsPerPixel > Module:GetZoomLimit("travel")
  for _, point in ipairs(points) do
    local isShown = shown[point.kind] and not isZoomHidden
    -- A place coming or going (its zoom reached or passed, its kind switched) fades in or out.
    local button = point.button
    local isOnShow = button:IsShown() and not ns.PointLayer:IsFadingOut(button)
    if isShown and not isOnShow then
      if drawnYardsPerPixel then
        PlacePoint(point)
      end
      ns.PointLayer:FadeIn(button, 1)
    elseif not isShown and isOnShow then
      ns.PointLayer:FadeOut(button)
    end
  end
  if panel and panel:IsShown() then
    for _, row in ipairs(rowPool.checkbox) do
      if row:IsShown() then
        row:SetChecked(IsKindShown(row.kind))
      end
    end
  end
end

-- Creates the legend panel left of anchor (the legend button, in the map's bottom-right corner),
-- its bottom-right corner level with the button's foot: a
-- three columns of sections (LayoutPanel), each a heading and a checkbox per kind with its icon.
local function CreatePanel(parent, anchor)
  local Style = ns.Style
  local metrics = Style.Map
  local padding, gap = metrics.SEARCH_PADDING, metrics.LEGEND_GAP
  panel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  panel:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMLEFT", -Style.Layout.SPACING, 0)
  -- Closed with the map.
  Style:RegisterPopup(panel)
  panel:SetFrameLevel(anchor:GetFrameLevel() + metrics.PANEL_LEVEL_OFFSET)
  -- Clicks on the panel must not start a pan of the map below.
  panel:EnableMouse(true)
  panel:Hide()
  -- Left open with the pointer away, it closes by itself.
  Style:AutoClose(panel, anchor)

  panel.title = Style:CreateText(panel, "HEADER")
  panel.title:SetPoint("TOPLEFT", padding, -padding)
  panel.title:SetText(L["Filter"])
  panel.content = CreateFrame("Frame", nil, panel)
  panel.content:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -gap)
  -- The addons' section changes as addons' icons appear: laid out afresh each time it opens.
  panel:HookScript("OnShow", LayoutPanel)
  -- The other faction's flight path icon on its row.
  TRAVEL[2].atlas = ENEMY_ATLASES[UnitFactionGroup("player")] or ENEMY_ATLASES.Horde
  TRAVEL[3].atlas = metrics.PORT_ATLAS
end

-- Creates the places' layer on the map and the legend panel above anchor (the legend button).
function Legend:Create(parent, anchor)
  layer = CreateFrame("Frame", nil, parent)
  layer:SetSize(1, 1)
  -- Below other addons' icons (MapPins.lua) and the player arrow.
  layer:SetFrameLevel(parent:GetFrameLevel() + ns.Style.Map.FRAME_LEVELS.PLACES)
  CreatePanel(parent, anchor)
  self:ApplySettings()
end

-- Resizes every place's icon, after the size setting changed.
function Legend:SetPlaceSize(size)
  for _, point in ipairs(points) do
    point.button:SetSize(size, size)
  end
end

-- Opens or closes the legend panel, with the on and off click sounds.
function Legend:TogglePanel()
  local isShown = not panel:IsShown()
  -- One menu open on the map at a time: opening this closes any other.
  if isShown then
    ns.Style:ClosePopupsIn(panel:GetParent())
  end
  panel:SetShown(isShown)
  local sounds = ns.Style.ClickSounds
  C_Sound.PlaySound(isShown and sounds.ON or sounds.OFF)
end

-- Shows or hides one kind of place on the map.
function Module:SetLegendShown(key, isShown)
  self.db.legend[key] = isShown
  ns.QueueSettingsRefresh()
end

-- Shows or hides one addon's icons on the map.
function Module:SetAddonShown(name, isShown)
  self.db.hiddenAddons[name] = not isShown or nil
  ns.QueueSettingsRefresh()
end
