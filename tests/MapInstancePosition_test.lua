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
-- The game as the finder sees it: a clock, the player's speed, and a navigation that measures
-- from the player's true point to the tracked flight master.
local now, speed, tracked, switches, quest = 0, 7, nil, 0, 0
local truth = { -100, -400, 60 }
local anchorsByID = {}
GetTime = function() return now end
GetUnitSpeed = function() return speed end
issecretvalue = function() return false end
wipe = function(t) for k in pairs(t) do t[k] = nil end end
C_SuperTrack = {
  GetSuperTrackedQuestID = function() return quest end,
  SetSuperTrackedQuestID = function(id) quest, tracked = id, nil end,
  GetSuperTrackedMapPin = function() return tracked and 2, tracked end,
  GetSuperTrackedContent = function() end,
  GetSuperTrackedVignette = function() end,
  IsSuperTrackingUserWaypoint = function() return false end,
  ClearSuperTrackedMapPin = function() tracked = nil end,
  SetSuperTrackedMapPin = function(_, id) tracked, switches, quest = id, switches + 1, 0 end,
}
C_Navigation = { GetDistance = function()
  local a = anchorsByID[tracked]
  return a and math.sqrt((truth[1] - a[2]) ^ 2 + (truth[2] - a[3]) ^ 2 + (truth[3] - a[4]) ^ 2)
end }
local ns = { map = { RegisterEvent = function() end, UnregisterEvent = function() end } }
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

-- The finder itself: a moving player gets a point; standing still it stops switching the
-- tracked pin, keeps the point past the readings' three seconds, and keeps it on the first step.
for _, anchor in ipairs(ns.INSTANCE_ANCHORS) do
  anchorsByID[anchor[1]] = anchor
end
local function Run(updates)
  for _ = 1, updates do
    now = now + 0.05
    -- Running north at the speed told.
    truth[1] = truth[1] + speed * 0.05
    Position:Update(0, 0, 0)
  end
end
Run(200)
Check(Position:GetPosition(), "the finder gives a moving player no point")
-- Stopping: the dot catches up with the spot stood on before the finder rests.
speed = 0
Run(200)
x = Position:GetPosition()
Check(x and math.abs(x - truth[1]) < 2, "the resting dot is not where the player stopped")
local switchesBefore = switches
Run(200)
Check(switches == switchesBefore, "the finder still switches pins while the player stands still")
Check(Position:GetPosition(), "the point is lost while the player stands still")
speed = 7
for _ = 1, 60 do
  Run(1)
  Check(Position:GetPosition(), "the point blinks out as the player moves again")
end
Check(switches > switchesBefore, "the finder does not start again as the player moves")
-- A quest the player tracks while the finder rests is theirs when it stops.
speed = 0
Run(200)
C_SuperTrack.SetSuperTrackedQuestID(123)
Run(5)
Position:Stop()
Check(quest == 123 and tracked == nil, "a quest tracked while resting is not given back")

print("MapInstancePosition test: all checks passed")
