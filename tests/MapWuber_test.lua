-- Checks the Map module's Wuber drivers (MapWuber.lua) outside the game: a driver with a place
-- gets one icon that is kept as the list changes, one with no map gets none, Wuber's own map
-- switch hides them, and a Wuber without its driver list raises no error. Run from
-- C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

local set
local layer = { size = 20 }
function layer:SetBuckets(buckets) set = buckets end
function layer:IsPending() return false end
function layer:Hide() end
function layer:SetSize() end
function layer:SetMaxYardsPerPixel() end
function layer:Draw() end

local ns = {
  Style = { Map = { WUBER_NODE_SIZE = 20, FRAME_LEVELS = { GATHER_NODES = 1 } } },
  PointLayer = {
    Create = function() return layer end,
    NewBuckets = function() return {} end,
    AddNode = function(_, buckets, node) buckets[#buckets + 1] = node end,
    GetZonePoint = function(_, _, x, y) return x * 1000, y * 1000 end,
  },
  map = { db = { hiddenAddons = {} } },
  Debug = function() end,
}
function ns.map:GetAddonIconScale() return 100 end
function ns.map:GetAddonZoomLimit() return 30 end
GameTooltip = {}
C_AddOns = { IsAddOnLoaded = function() return true end }

assert(loadfile("Jukahama_Map/MapWuber.lua"))("Jukahama_Map", ns)
local Source = ns.Wuber
Source:Create({})

-- A Wuber with no driver list: not followed, no error.
Wuber = {}
Source:Watch()
Check(not Source:IsAvailable(), "a Wuber without its driver list is not followed")
Source:Draw(0, 0, 1, 100, 100, 0)

local listeners, shown = {}, nil
local drivers = {
  { key = "Ann-Realm", name = "Ann", mapID = 1453, x = 0.5, y = 0.25, state = "open", price = 5000,
    dest = "Stormwind City" },
  { key = "Bob-Realm", name = "Bob", state = "open" },
  "not a driver",
}
Wuber = {
  db = {}, myKey = "Me-Realm",
  Listen = function(message, fn) listeners[message] = fn end,
  DriversSorted = function() return drivers end,
  UI = { Show = function(screen, key) shown = screen .. ":" .. key end },
}
Source:Watch()
Check(Source:IsAvailable() and listeners.DRIVERS, "Wuber's driver changes are listened for")
Source:Draw(0, 0, 1, 100, 100, 0)
Check(#set == 1 and set[1].x == 500 and set[1].y == 250, "only the driver with a place has an icon")
local first = set[1]

-- The list changes: the same driver keeps its node (its icon does not fade out and in).
drivers[1].state = "busy"
listeners.DRIVERS()
Check(Source:IsPending(), "a change is drawn on the next frame")
Source:Draw(0, 0, 1, 100, 100, 0)
Check(set[1] == first and first.r == 0.5, "a driver's node is kept, and dimmed while busy")

-- Wuber's own switch for drivers on the map.
Wuber.db.mapPins = false
listeners.SETTINGS()
Source:Draw(0, 0, 1, 100, 100, 0)
Check(#set == 0, "Wuber's map switch hides the drivers")

print("MapWuber test: all checks passed")
