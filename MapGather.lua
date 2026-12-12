local addonName, ns = ...

local debugprofilestop = debugprofilestop
local GameTooltip = GameTooltip

-- Shows GatherMate2's gathering nodes (herbs, ore, fishing...). GatherMate2 draws its world map
-- icons with its own data provider on Blizzard's map, not through HereBeDragons (MapPins.lua), so
-- this map asks GatherMate2 itself, through its public functions, for the nodes it would show on
-- each zone: its own filters and "show on world map" setting apply. Whenever GatherMate2 updates
-- its world map (a node found, data imported, a filter changed), the nodes are listed again.
-- Nothing here runs without GatherMate2.
local Gather = {}
ns.Gather = Gather

-- The addon's name, as the legend's addon filters know it.
Gather.ADDON = "GatherMate2"
-- Nodes show up to this zoom (yards per pixel), as GatherMate2 shows them on zone maps only.
local MAX_YARDS_PER_PIXEL = ns.Style.Map.ADDON_ZONE_MAX_YARDS_PER_PIXEL

local layer
-- The listing under way (a task, ListAll). isDirty is set when GatherMate2 changed its nodes,
-- until listing starts again.
local listing
local isDirty = true
local isHooked = false

-- GatherMate2 changed its nodes or filters: list them again.
local function MarkDirty()
  isDirty = true
end

-- GatherMate2 noted one new node (its message's zone, type and packed spot): it joins the list
-- as it is, without listing every zone again. A phased zone (no map of its own here) and a
-- listing under way fall back to the full list.
-- UNVERIFIED: written from GatherMate2's source, never run with it installed.
local function OnNodeAdded(_, zone, nodeType, coord)
  local GatherMate = GatherMate2
  local x0, y0 = ns.PointLayer:GetZonePoint(zone, 0, 0)
  local x1, y1 = ns.PointLayer:GetZonePoint(zone, 1, 1)
  if isDirty or listing or not layer or not layer.buckets or not x0 or not x1 then
    isDirty = true
    return
  end
  if not GatherMate.Visible[nodeType] then
    return
  end
  local replacements = GatherMate.nodeIDReplacementMap
  local textures = GatherMate.nodeTextures[nodeType]
  for nodeCoord, nodeID in GatherMate:GetNodesForZone(zone, nodeType) do
    if nodeCoord == coord then
      local nx, ny = GatherMate:DecodeLoc(coord)
      nodeID = replacements and replacements[nodeID] or nodeID
      ns.PointLayer:AddNode(layer.buckets, { x = x0 + nx * (x1 - x0), y = y0 + ny * (y1 - y0),
        texture = textures and textures[nodeID], alpha = GatherMate.db.profile.alpha or 1,
        title = GatherMate:GetNameForNode(nodeType, nodeID) })
      layer:Refresh()
      return
    end
  end
end

-- Returns GatherMate2 once it is loaded with world map icons switched on, hooking its world map
-- updates the first time.
local function GetGatherMate()
  local GatherMate = GatherMate2
  if not GatherMate or not GatherMate.db or not GatherMate.Visible then
    return nil
  end
  if not isHooked then
    local display = GatherMate:GetModule("Display", true)
    if display and display.UpdateWorldMap then
      hooksecurefunc(display, "UpdateWorldMap", MarkDirty)
      -- Registered under this module's own table, so GatherMate2's own handlers stay.
      local AceEvent = LibStub and LibStub("AceEvent-3.0", true)
      if AceEvent then
        AceEvent.RegisterMessage(Gather, "GatherMate2NodeAdded", OnNodeAdded)
      end
      isHooked = true
    end
  end
  if not GatherMate.db.profile.showWorldMap then
    return nil
  end
  return GatherMate
end

-- Adds one zone's shown nodes to the buckets being filled. A zone's 0-1 position is linear in
-- atlas yards, so its two corners place every node.
local function AskZone(GatherMate, uiMapID, buckets)
  local x0, y0 = ns.PointLayer:GetZonePoint(uiMapID, 0, 0)
  local x1, y1 = ns.PointLayer:GetZonePoint(uiMapID, 1, 1)
  if not x0 or not x1 then
    return
  end
  local zone = GatherMate.phasing and GatherMate.phasing[uiMapID] or uiMapID
  local replacements = GatherMate.nodeIDReplacementMap
  local alpha = GatherMate.db.profile.alpha or 1
  for _, nodeType in pairs(GatherMate.db_types) do
    if GatherMate.Visible[nodeType] then
      local textures = GatherMate.nodeTextures[nodeType]
      for coord, nodeID in GatherMate:GetNodesForZone(zone, nodeType) do
        local nx, ny = GatherMate:DecodeLoc(coord)
        nodeID = replacements and replacements[nodeID] or nodeID
        ns.PointLayer:PauseTask()
        ns.PointLayer:AddNode(buckets, { x = x0 + nx * (x1 - x0), y = y0 + ny * (y1 - y0),
          texture = textures and textures[nodeID], alpha = alpha,
          title = GatherMate:GetNameForNode(nodeType, nodeID) })
      end
    end
  end
end

-- Lists every zone's nodes as one task over frames (ns.PointLayer:ResumeTask), pausing within a
-- zone too; the finished list replaces the shown one at once.
local function ListAll(GatherMate)
  ns.PointLayer:ListZones(layer, AskZone, GatherMate)
end

-- Lists nodes until the deadline, starting again when they changed.
local function Collect(GatherMate, deadline)
  if isDirty then
    isDirty = false
    listing = coroutine.create(ListAll)
  end
  -- Cleared first: a plugin's error is raised again, and must not be retried every frame.
  local task = listing
  listing = nil
  listing = ns.PointLayer:ResumeTask(task, deadline, GatherMate)
end

-- Names a node in a tooltip.
local function OnNodeEnter(button, node)
  if not node.title then
    return
  end
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(node.title)
  GameTooltip:Show()
end

-- True while the legend shows GatherMate2's nodes.
local function IsAddonShown()
  return not ns.map.db.hiddenAddons[Gather.ADDON]
end

-- True when GatherMate2 is loaded with world map icons on, so the legend offers its filter.
function Gather:IsAvailable()
  return GetGatherMate() ~= nil
end

-- True while GatherMate2's nodes are being listed, or those in view placed.
function Gather:IsPending()
  return GetGatherMate() ~= nil and (isDirty or listing ~= nil or layer:IsPending())
end

-- Lists GatherMate2's nodes, and shows those in view when zoomed in to zone level, all until
-- deadline (a debugprofilestop time). Nodes are listed at any zoom, so a zoomed-out map is not
-- left waiting on the list.
function Gather:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  local GatherMate = GetGatherMate()
  if GatherMate and (isDirty or listing) then
    Collect(GatherMate, deadline)
  end
  if not GatherMate or not IsAddonShown() then
    layer:Hide()
    return
  end
  local size = ns.Style.Map.GATHER_NODE_SIZE * (GatherMate.db.profile.scale or 1)
    * ns.map:GetAddonIconScale(Gather.ADDON) / 100
  if size ~= layer.size then
    layer:SetSize(size)
  end
  layer:SetMaxYardsPerPixel(math.min(MAX_YARDS_PER_PIXEL,
    ns.map:GetAddonZoomLimit(Gather.ADDON)))
  layer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
end

-- Drops the listed nodes once the map has stayed closed (with the tiles); they are listed again
-- as it opens.
function Gather:Release()
  if layer and layer.buckets then
    listing = nil
    layer:SetBuckets(ns.PointLayer:NewBuckets())
    isDirty = true
  end
end

-- Creates the nodes' layer on the map, above the tiles and below the game's places.
function Gather:Create(parent)
  layer = ns.PointLayer:Create(parent, ns.Style.Map.FRAME_LEVELS.GATHER_NODES, {
    size = ns.Style.Map.GATHER_NODE_SIZE, maxYardsPerPixel = MAX_YARDS_PER_PIXEL,
    onEnter = OnNodeEnter,
  })
end

-- Calls add(name, addon, atlasX, atlasY) for every node listed, while the legend shows them.
function Gather:AddSearchMarkers(add)
  if not layer or not IsAddonShown() then
    return
  end
  layer:ForEachNode(function(node)
    if node.title then
      add(node.title, self.ADDON, node.x, node.y)
    end
  end)
end
