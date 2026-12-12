-- Checks the Map module's instance position fit (MapInstancePosition.lua) outside the game: from
-- the distances to the flight masters it finds the point they were measured from, and a set of
-- distances no point fits shows as a large misfit. Run from C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

local Jukahama = { Debug = function() end }
Enum = { SuperTrackingMapPinType = { TaxiNode = 2 } }
local ns = {}
-- What the files read from the addon's namespace.
for key, value in pairs(Jukahama) do
  ns[key] = value
end
assert(loadfile("Jukahama_Map/InstanceAnchors.lua"))("Jukahama_Map", ns)
assert(loadfile("Jukahama_Map/MapInstancePosition.lua"))("Jukahama_Map", ns)
local Position = ns.InstancePosition

-- The generated flight masters (InstanceAnchors.lua), as points (north, west, height); enough of
-- them to fix a point in three dimensions.
local ANCHORS = {}
for i, anchor in ipairs(ns.INSTANCE_ANCHORS) do
  Check(type(anchor[1]) == "number" and anchor[4], "flight master " .. i .. " is incomplete")
  ANCHORS[i] = { anchor[2], anchor[3], anchor[4] }
end
Check(#ANCHORS >= 4, "fewer than four flight masters")

-- Gives the fit the distances from a point to the first count flight masters, each off by noise.
local function Measure(count, x, y, z, noise)
  for i = 1, count do
    local a = ANCHORS[i]
    local distance = math.sqrt((x - a[1]) ^ 2 + (y - a[2]) ^ 2 + (z - a[3]) ^ 2)
    Position.SetFitPoint(i, a[1], a[2], a[3], distance + (i % 2 == 0 and noise or -noise))
  end
end

-- An instance's point (Deadmines-like coordinates), from a seed hundreds of yards off.
Measure(#ANCHORS, -100, -400, 60, 0)
local x, y, z, misfit = Position.Fit(#ANCHORS, 200, 0, 0)
Check(x and math.abs(x + 100) < 0.5 and math.abs(y + 400) < 0.5 and math.abs(z - 60) < 2,
  ("the exact distances do not give back their point (%s, %s, %s)"):format(x, y, z))
Check(misfit < 0.1, "the exact distances fit badly")

-- Rounded distances (half a yard off) still give the point within a few yards.
Measure(#ANCHORS, 1500, 2200, -30, 0.5)
x, y, z, misfit = Position.Fit(#ANCHORS, 1000, 2000, 0)
Check(math.abs(x - 1500) < 3 and math.abs(y - 2200) < 3,
  ("rounded distances miss the point (%s, %s)"):format(x, y))
Check(misfit < 1, "rounded distances fit badly")

-- Distances from no one point (one flight master's far off) fit badly, so the point is not shown.
Measure(#ANCHORS, -100, -400, 60, 0)
Position.SetFitPoint(3, ANCHORS[3][1], ANCHORS[3][2], ANCHORS[3][3], 100)
x, y, z, misfit = Position.Fit(#ANCHORS, 0, 0, 0)
Check(misfit == nil or misfit > 15, "distances that fit no point are taken as a point")

print("MapInstancePosition test: all checks passed")
