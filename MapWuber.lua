local addonName, ns = ...

local GameTooltip = GameTooltip

-- Shows Wuber's drivers (Warlocks selling summons). Wuber draws its pins on frames of its own
-- over Blizzard's map, or on the OpenMap addon's map, so this map reads the driver list Wuber
-- keeps (its one global, Wuber: DriversSorted, each driver's key, name, mapID, x, y, state,
-- price in copper and dest) and draws them itself. Wuber's own "drivers on the world map"
-- switch (Wuber.db.mapPins) and its hidden drivers still apply. A click opens Wuber on that
-- driver, as a click on its own pin does. Every value is checked, so a changed Wuber shows
-- nothing here instead of raising an error. Nothing here runs without Wuber.
-- shortcut: one plain icon per driver (no ride route, "Ride here" button, glow, crown or
-- badges), add them if Wuber's users miss them on this map.
local Wuber = {}
ns.Wuber = Wuber

Wuber.ADDON = "Wuber"
local TEXTURE = "Interface\\AddOns\\Wuber\\Media\\icon"
-- Wuber's messages a driver's or a setting's change comes with.
local MESSAGES = { "DRIVERS", "SETTINGS" }
-- A driver who is not taking riders (busy, paused) is drawn this dim.
local IDLE_SHADE = 0.5

local layer
-- Driver key -> node: one table per driver for as long as they are listed, so the layer keeps
-- their icon on show (no fade out and in) as the list changes.
local nodes = {}
local isHooked, isDirty = false, false

-- Returns Wuber's table once its addon has loaded.
local function GetWuber()
  local wuber = _G.Wuber
  return type(wuber) == "table" and wuber or nil
end

local function MarkDirty()
  isDirty = true
end

-- Listens for Wuber's changes once its addon has loaded.
function Wuber:Watch()
  local wuber = GetWuber()
  if isHooked or not wuber or not C_AddOns.IsAddOnLoaded(self.ADDON) then
    return
  end
  if type(wuber.Listen) ~= "function" or type(wuber.DriversSorted) ~= "function" then
    ns:Debug("Map: Wuber's driver list was not found")
    return
  end
  for _, message in ipairs(MESSAGES) do
    wuber.Listen(message, MarkDirty)
  end
  isHooked, isDirty = true, true
end

-- Returns the drivers Wuber lists (hidden ones left out by Wuber), or none.
local function GetDrivers()
  local wuber = GetWuber()
  if not wuber or type(wuber.db) == "table" and wuber.db.mapPins == false then
    return {}
  end
  local isOk, drivers = pcall(wuber.DriversSorted)
  return isOk and type(drivers) == "table" and drivers or {}
end

-- Hands the drivers with a place on this map to the layer.
local function Rebuild()
  isDirty = false
  local buckets, seen = ns.PointLayer:NewBuckets(), {}
  for _, driver in ipairs(GetDrivers()) do
    local key = type(driver) == "table" and driver.key
    if key and type(driver.mapID) == "number" and driver.mapID > 0
        and type(driver.x) == "number" and type(driver.y) == "number" then
      local x, y = ns.PointLayer:GetZonePoint(driver.mapID, driver.x, driver.y)
      if x then
        local node = nodes[key] or { texture = TEXTURE }
        nodes[key] = node
        seen[key] = true
        local shade = driver.state == "open" and 1 or IDLE_SHADE
        node.x, node.y, node.key, node.state = x, y, key, driver.state
        node.r, node.g, node.b = shade, shade, shade
        node.name = type(driver.name) == "string" and driver.name or tostring(key)
        node.dest = type(driver.dest) == "string" and driver.dest or nil
        node.price = type(driver.price) == "number" and driver.price or nil
        ns.PointLayer:AddNode(buckets, node)
      end
    end
  end
  for key in pairs(nodes) do
    if not seen[key] then
      nodes[key] = nil
    end
  end
  layer:SetBuckets(buckets)
end

-- Names a driver, where they summon to and their price in a tooltip.
local function OnNodeEnter(button, node)
  ns.SetTooltipOwner(button)
  GameTooltip:SetText(node.name)
  if node.dest then
    GameTooltip:AddLine(node.dest, 1, 1, 1)
  end
  if node.price and node.price > 0 then
    GameTooltip:AddLine(GetMoneyString(node.price), 1, 1, 1)
  end
  if node.state ~= "open" and type(node.state) == "string" then
    GameTooltip:AddLine(node.state, 0.6, 0.6, 0.6)
  end
  GameTooltip:Show()
end

-- Opens Wuber on the driver, as a click on Wuber's own pin does (not a paused driver, nor me).
local function OnNodeClick(_, node)
  local wuber = GetWuber()
  if not wuber or node.state == "paused" or node.key == wuber.myKey
      or type(wuber.UI) ~= "table" or type(wuber.UI.Show) ~= "function" then
    return
  end
  pcall(wuber.UI.Show, "confirm", node.key)
end

-- True when Wuber's drivers are read, so the legend offers its filter.
function Wuber:IsAvailable()
  return isHooked
end

-- True while the icons in view are being placed.
function Wuber:IsPending()
  return isDirty or layer:IsPending()
end

-- Shows the drivers in view, until deadline.
function Wuber:Draw(camX, camY, yardsPerPixel, width, height, deadline)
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
  local size = ns.Style.Map.WUBER_NODE_SIZE * ns.map:GetAddonIconScale(self.ADDON) / 100
  if size ~= layer.size then
    layer:SetSize(size)
  end
  -- Drivers are few and Wuber shows them on every map, so only the options' own limit applies.
  layer:SetMaxYardsPerPixel(ns.map:GetAddonZoomLimit(self.ADDON))
  layer:Draw(camX, camY, yardsPerPixel, width, height, deadline)
end

-- Creates the drivers' layer on the map, with the gathering nodes.
function Wuber:Create(parent)
  layer = ns.PointLayer:Create(parent, ns.Style.Map.FRAME_LEVELS.GATHER_NODES, {
    size = ns.Style.Map.WUBER_NODE_SIZE, onEnter = OnNodeEnter, onClick = OnNodeClick,
  })
end
