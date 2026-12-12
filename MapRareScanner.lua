local addonName, ns = ...

local GameTooltip = GameTooltip

-- Shows RareScanner's rares, treasures and events. RareScanner keeps its data to itself and draws
-- its world map icons on a canvas of its own over Blizzard's map, so this map can only copy the
-- icons RareScanner places there: each zone Blizzard's map has shown this session (RareScanner's
-- own map button and filters still apply), kept until that zone is shown there again. Its pins'
-- OnAcquired (RSEntityPinMixin, RSGroupPinMixin, globals from its XML templates) are hooked
-- once it loads. Nothing here runs without RareScanner.
local RareScanner = {}
ns.RareScanner = RareScanner

RareScanner.ADDON = "RareScanner"
local MIXINS = { "RSEntityPinMixin", "RSGroupPinMixin" }
-- Icons show up to this zoom (yards per pixel), as RareScanner shows them on zone maps.
local MAX_YARDS_PER_PIXEL = ns.Style.Map.ADDON_ZONE_MAX_YARDS_PER_PIXEL

local layer
-- uiMapID -> entity ID -> node, for every zone RareScanner placed icons on; and the zones whose
-- icons go once RareScanner places new ones (Blizzard's map showed them again).
local nodesByMap, isStale = {}, {}
local isHooked, isDirty = false, false
local point

-- Copies one icon RareScanner placed on Blizzard's map.
local function OnPinAcquired(pin, POI)
  if type(POI) ~= "table" or not POI.mapID or not pin.x or not pin.y then
    return
  end
  local mapID = POI.mapID
  if isStale[mapID] then
    isStale[mapID] = nil
    nodesByMap[mapID] = {}
  end
  point = point or CreateVector2D(0, 0)
  point:SetXY(pin.x, pin.y)
  local x, y = ns.Data:GetMapPositionAtlas(mapID, point)
  if not x then
    return
  end
  local nodes = nodesByMap[mapID] or {}
  nodesByMap[mapID] = nodes
  local name = POI.name
  if POI.POIs and POI.POIs[1] then
    name = POI.POIs[1].name
  end
  nodes[POI.entityID or pin] = { x = x, y = y, texture = POI.Texture, name = name,
    count = POI.POIs and #POI.POIs or 1 }
  isDirty = true
end

-- Blizzard's map showed a map: RareScanner places its icons there afresh.
local function OnMapSet(_, mapID)
  if WorldMapFrame:GetMapID() == mapID then
    isStale[mapID] = true
  end
end

-- Hooks RareScanner's pins once its addon has loaded.
function RareScanner:Watch()
  if isHooked or not C_AddOns.IsAddOnLoaded(self.ADDON) then
    return
  end
  for _, mixinName in ipairs(MIXINS) do
    local mixin = _G[mixinName]
    if type(mixin) == "table" and type(mixin.OnAcquired) == "function" then
      hooksecurefunc(mixin, "OnAcquired", OnPinAcquired)
      isHooked = true
    end
  end
  if isHooked then
    EventRegistry:RegisterCallback("MapCanvas.MapSet", OnMapSet, RareScanner)
  else
    ns:Debug("Map: RareScanner's map pins were not found")
  end
end

-- Names an icon's rare, treasure or event in a tooltip.
local function OnNodeEnter(button, node)
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(node.name or RareScanner.ADDON)
  if node.count > 1 then
    GameTooltip:AddLine(ns.L["And %d more here"]:format(node.count - 1), 1, 1, 1)
  end
  GameTooltip:Show()
end

-- Hands the copied icons to the layer.
local function Rebuild()
  isDirty = false
  local buckets = ns.PointLayer:NewBuckets()
  for _, nodes in pairs(nodesByMap) do
    for _, node in pairs(nodes) do
      ns.PointLayer:AddNode(buckets, node)
    end
  end
  layer:SetBuckets(buckets)
end

-- True when RareScanner's icons are hooked, so the legend offers its filter.
function RareScanner:IsAvailable()
  return isHooked
end

-- True while the icons in view are being placed.
function RareScanner:IsPending()
  return isDirty or layer:IsPending()
end

-- Shows the copied icons in view when zoomed in to zone level, until deadline.
function RareScanner:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  if not isHooked then
    layer:Hide()
    return
  end
  -- Before the hidden check: left dirty while hidden, IsPending would redraw the map each frame.
  if isDirty then
    Rebuild()
  end
  if ns.map.db.hiddenAddons[self.ADDON] then
    layer:Hide()
    return
  end
  local size = ns.Style.Map.RARE_NODE_SIZE * ns.map:GetAddonIconScale(self.ADDON) / 100
  if size ~= layer.size then
    layer:SetSize(size)
  end
  layer:SetMaxYardsPerPixel(math.min(MAX_YARDS_PER_PIXEL,
    ns.map:GetAddonZoomLimit(self.ADDON)))
  layer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
end

-- Creates the icons' layer on the map, with the gathering nodes.
function RareScanner:Create(parent)
  layer = ns.PointLayer:Create(parent, ns.Style.Map.FRAME_LEVELS.GATHER_NODES, {
    size = ns.Style.Map.RARE_NODE_SIZE, maxYardsPerPixel = MAX_YARDS_PER_PIXEL,
    onEnter = OnNodeEnter,
  })
end

-- Calls add(name, addon, atlasX, atlasY) for every icon copied, while the legend shows them.
function RareScanner:AddSearchMarkers(add)
  if not layer or ns.map.db.hiddenAddons[self.ADDON] then
    return
  end
  layer:ForEachNode(function(node)
    if node.name then
      add(node.name, self.ADDON, node.x, node.y)
    end
  end)
end
