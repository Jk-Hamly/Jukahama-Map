local addonName, ns = ...

local debugprofilestop = debugprofilestop

-- Shows HandyNotes' notes (its plugins' treasures, rares, NPCs...). HandyNotes draws them with its
-- own data provider on Blizzard's map, not through HereBeDragons (MapPins.lua), so this map asks
-- each enabled plugin itself, zone by zone, for the nodes it would show there, through the
-- plugin interface every HandyNotes plugin implements (GetNodes2, OnEnter, OnLeave, OnClick; see
-- the documentation at the top of HandyNotes.lua), called as HandyNotes' own pins call it.
-- Nothing here runs without HandyNotes.
local HandyNotesNotes = {}
ns.HandyNotes = HandyNotesNotes

HandyNotesNotes.ADDON = "HandyNotes"
-- Notes show up to this zoom (yards per pixel), as HandyNotes shows them on zone maps.
local MAX_YARDS_PER_PIXEL = ns.Style.Map.ADDON_ZONE_MAX_YARDS_PER_PIXEL

local layer
-- The listing under way (a task, ListAll); isDirty until it starts.
local listing
local isDirty = true
local isHooked = false

-- HandyNotes or a plugin changed its notes: list them again.
local function MarkDirty()
  isDirty = true
end

-- Returns HandyNotes once loaded and switched on, hooking its updates the first time.
local function GetHandyNotes()
  local handyNotes = _G.HandyNotes
  if type(handyNotes) ~= "table" or type(handyNotes.plugins) ~= "table" or not handyNotes.db then
    return nil
  end
  if not isHooked and type(handyNotes.UpdatePluginMap) == "function" then
    -- Plugins' HandyNotes_NotifyUpdate messages end in UpdatePluginMap.
    hooksecurefunc(handyNotes, "UpdatePluginMap", MarkDirty)
    isHooked = true
  end
  if not handyNotes.db.profile.enabled then
    return nil
  end
  return handyNotes
end

-- Sets a node's look from a plugin's icon: a texture (path or file ID), or a table with its
-- texture coordinates and colour.
local function SetLook(node, icon)
  if type(icon) == "table" then
    node.texture = icon.icon
    if icon.tCoordLeft then
      node.texCoord = { icon.tCoordLeft, icon.tCoordRight, icon.tCoordTop, icon.tCoordBottom }
    end
    node.r, node.g, node.b = icon.r, icon.g, icon.b
  else
    node.texture = icon
  end
end

-- Adds one zone's nodes from every enabled plugin to the buckets being filled. Plugins without
-- GetNodes2 (the old mapFile interface) are left out. Nodes a plugin gives for another map (a
-- continent lists its zones' nodes) are left to that map's own turn, so none shows twice.
local function AskZone(handyNotes, uiMapID, buckets)
  local profile = handyNotes.db.profile
  local scale, alpha = profile.icon_scale or 1, profile.icon_alpha or 1
  local size = ns.Style.Map.HANDYNOTES_NODE_SIZE
    * ns.map:GetAddonIconScale(HandyNotesNotes.ADDON) / 100
  for pluginName, handler in pairs(handyNotes.plugins) do
    if profile.enabledPlugins[pluginName] and type(handler.GetNodes2) == "function" then
      for coord, nodeMapID, icon, nodeScale, nodeAlpha in handler:GetNodes2(uiMapID, false) do
        local x, y
        if (nodeMapID or uiMapID) == uiMapID and icon then
          x, y = ns.PointLayer:GetZonePoint(uiMapID, handyNotes:getXY(coord))
        end
        if x then
          local node = { x = x, y = y, handler = handler, pluginName = pluginName,
            uiMapID = uiMapID, coord = coord, size = size * scale * (nodeScale or 1),
            alpha = math.min(math.max(alpha * (nodeAlpha or 1), 0), 1) }
          SetLook(node, icon)
          ns.PointLayer:PauseTask()
          ns.PointLayer:AddNode(buckets, node)
        end
      end
    end
  end
end

-- Lists every zone's nodes as one task over frames (ns.PointLayer:ResumeTask), pausing within a
-- zone too; the finished list replaces the shown one at once.
local function ListAll(handyNotes)
  ns.PointLayer:ListZones(layer, AskZone, handyNotes)
end

-- Lists nodes until the deadline, starting again when they changed.
local function Collect(handyNotes, deadline)
  if isDirty then
    isDirty = false
    listing = coroutine.create(ListAll)
  end
  -- Cleared first: a plugin's error is raised again, and must not be retried every frame.
  local task = listing
  listing = nil
  listing = ns.PointLayer:ResumeTask(task, deadline, handyNotes)
end

-- Gives a button the fields HandyNotes' own pins carry, which some plugins read from self.
local function DressButton(button, node)
  button.pluginName, button.uiMapID, button.coord = node.pluginName, node.uiMapID, node.coord
end

-- Hands hovering a note to its plugin, which shows its own tooltip; the button is the note.
local function OnNodeEnter(button, node)
  if type(node.handler.OnEnter) == "function" then
    DressButton(button, node)
    node.handler.OnEnter(button, node.uiMapID, node.coord)
  end
end

-- Hands the cursor leaving a note to its plugin.
local function OnNodeLeave(button, node)
  if type(node.handler.OnLeave) == "function" then
    node.handler.OnLeave(button, node.uiMapID, node.coord)
  elseif GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- Hands a click on a note to its plugin: pressed, then released, as HandyNotes' pins report it.
local function OnNodeClick(button, node, mouseButton)
  if type(node.handler.OnClick) == "function" then
    DressButton(button, node)
    node.handler.OnClick(button, mouseButton, true, node.uiMapID, node.coord)
    node.handler.OnClick(button, mouseButton, false, node.uiMapID, node.coord)
  end
end

-- True when HandyNotes is loaded and on, so the legend offers its filter.
function HandyNotesNotes:IsAvailable()
  return GetHandyNotes() ~= nil
end

-- True while notes are being listed or placed.
function HandyNotesNotes:IsPending()
  return GetHandyNotes() ~= nil and (isDirty or listing ~= nil or layer:IsPending())
end

-- Lists the notes, and shows those in view when zoomed in to zone level, until deadline.
function HandyNotesNotes:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  local handyNotes = GetHandyNotes()
  if handyNotes and (isDirty or listing) then
    Collect(handyNotes, deadline)
  end
  if not handyNotes or ns.map.db.hiddenAddons[self.ADDON] then
    layer:Hide()
    return
  end
  layer:SetMaxYardsPerPixel(math.min(MAX_YARDS_PER_PIXEL,
    ns.map:GetAddonZoomLimit(self.ADDON)))
  layer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
end

-- Lists the notes again (as the map opens, as plugins change them while it is closed; and for a
-- new icon size, which each note takes as it is listed).
function HandyNotesNotes:Refresh()
  isDirty = true
end

-- Creates the notes' layer on the map, with the gathering nodes.
function HandyNotesNotes:Create(parent)
  layer = ns.PointLayer:Create(parent, ns.Style.Map.FRAME_LEVELS.GATHER_NODES, {
    maxYardsPerPixel = MAX_YARDS_PER_PIXEL, onEnter = OnNodeEnter, onLeave = OnNodeLeave,
    onClick = OnNodeClick,
  })
end
