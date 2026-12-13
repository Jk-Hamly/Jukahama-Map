-- Checks the Map module's instance position finder (MapInstancePosition.lua) outside the game:
-- from where the navigation's markers sit on screen it finds the player's point, for markers
-- recorded in the game (Maraudon) and for a made-up camera; and the finder itself finds a
-- runner (through camera turns, and under a camera tilted down), rests while they stand still,
-- and gives their own tracking back.
-- Run from C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

Enum = { SuperTrackingMapPinType = { TaxiNode = 2 } }
-- The game as the finder sees it: a clock, the player's speed, a 2560 x 1440 screen, and a
-- navigation that shows the tracked flight master's marker as the true camera sees it.
local SCREEN_WIDTH, SCREEN_HEIGHT, EDGE = 768 * 16 / 9, 768, 8
local FOCAL = SCREEN_HEIGHT / 2 / math.tan(math.rad(27))
local BACK_SCALE = (SCREEN_WIDTH / 2 - EDGE) / 1.27414
local ZOOM = 15
local now, speed, tracked, switches, quest = 0, 7, nil, 0, 0
-- True while the game shows no marker at all.
local isBlind = false
-- The player's true point, and the camera's turn and tilt.
local truth = { 650, 80, -85, 0.4, -0.3 }
local anchorsByID = {}
GetTime = function() return now end
GetUnitSpeed = function() return speed end
GetPhysicalScreenSize = function() return 2560, 1440 end
GetCVar = function() return "90.000000" end
GetCameraZoom = function() return ZOOM end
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

-- Returns where the game shows a flight master's marker for the true camera: x, y, and whether
-- it was pushed to an edge (behind the camera: the bottom edge; off screen in front: the top).
local function Show(anchor)
  -- The game shows every third flight master a fifth of a yard above or below the table's
  -- height (as some are, going by Dungeon Journal's own heights for them).
  local offset = anchor[1] % 3 == 0 and (anchor[1] % 2 == 0 and 0.2 or -0.2) or 0
  local cosTurn, sinTurn = math.cos(truth[4]), math.sin(truth[4])
  local cosTilt, sinTilt = math.cos(truth[5]), math.sin(truth[5])
  local north = anchor[2] - (truth[1] - ZOOM * cosTilt * cosTurn)
  local west = anchor[3] - (truth[2] - ZOOM * cosTilt * sinTurn)
  local up = anchor[4] + offset - (truth[3] + 2 - ZOOM * sinTilt)
  local right = north * sinTurn - west * cosTurn
  local above = -north * cosTurn * sinTilt - west * sinTurn * sinTilt + up * cosTilt
  local ahead = north * cosTurn * cosTilt + west * sinTurn * cosTilt + up * sinTilt
  if ahead > 1 then
    local x, y = SCREEN_WIDTH / 2 + FOCAL * right / ahead, SCREEN_HEIGHT / 2 + FOCAL * above / ahead
    if x > EDGE and x < SCREEN_WIDTH - EDGE and y > EDGE and y < SCREEN_HEIGHT - EDGE then
      return x, y, false
    end
    return SCREEN_WIDTH / 2, SCREEN_HEIGHT - EDGE, true
  end
  local angle = math.atan2(right, ahead)
  local x = SCREEN_WIDTH / 2 + BACK_SCALE * (angle >= 0 and math.pi - angle or -math.pi - angle)
  if x > EDGE and x < SCREEN_WIDTH - EDGE then
    return x, EDGE, true
  end
  return x < EDGE and EDGE or SCREEN_WIDTH - EDGE, SCREEN_HEIGHT / 2, true
end
local markerFrame = {
  GetCenter = function()
    local x, y = Show(anchorsByID[tracked])
    return x, y
  end,
  GetEffectiveScale = function() return 1 end,
}
C_Navigation = {
  GetFrame = function() return markerFrame end,
  HasValidScreenPosition = function() return not isBlind and anchorsByID[tracked] ~= nil end,
  WasClampedToScreen = function() return (select(3, Show(anchorsByID[tracked]))) end,
  GetDistance = function() end,
}
local ns = { Debug = function() end,
  map = { RegisterEvent = function() end, UnregisterEvent = function() end } }
assert(loadfile("Jukahama_Map/InstanceAnchors.lua"))("Jukahama_Map", ns)
assert(loadfile("Jukahama_Map/MapInstancePosition.lua"))("Jukahama_Map", ns)
local Position = ns.InstancePosition
for _, anchor in ipairs(ns.INSTANCE_ANCHORS) do
  Check(type(anchor[1]) == "number" and anchor[4], "a flight master is incomplete")
  anchorsByID[anchor[1]] = anchor
end

-- Markers recorded in Maraudon at 2560 x 1440 (UI scale 0.64), two cameras on one spot 13
-- seconds apart, zoom 35.15: each fits a point, and the two points agree.
local screen = { width = SCREEN_WIDTH, focal = FOCAL, backScale = BACK_SCALE, zoom = 35.14998626709 }
-- The flight masters recorded then, by TaxiNodes ID: north, west, height.
local RECORDED = { [27] = { 8643.6, 841.0, 23.3 }, [39] = { -7224.0, -3734.6, 8.4 },
  [41] = { -4373.8, 3338.6, 12.3 }, [52] = { 6799.2, -4742.4, 701.5 },
  [559] = { 5283.2, -3306.7, 1658.9 }, [79] = { -6113.8, -1142.7, -187.6 },
  [22] = { -1197.2, 29.7, 176.9 }, [3242] = { 4393.5, -2836.4, 1108.1 } }
-- Leaves out, as the finder does, a bottom-edge marker nearer than 70 to the edge's ends.
local function Recorded(markers)
  local list = {}
  for _, marker in ipairs(markers) do
    local anchor = { 0, unpack(RECORDED[marker[1]]) }
    local x = marker[2] * 0.64
    if not marker[4] or x > EDGE + 70 and x < SCREEN_WIDTH - EDGE - 70 then
      list[#list + 1] = { north = anchor[2], west = anchor[3], height = anchor[4],
        x = x, y = marker[3] * 0.64, isBack = marker[4] }
    end
  end
  return list
end
local first = Recorded({ { 27, 698.08630371094, 12.5, true }, { 39, 1148.3208007812, 1052.8438720703 },
  { 52, 95.273094177246, 12.5, true }, { 559, 171.75863647461, 12.5, true },
  { 79, 1502.0440673828, 1016.4047851562 }, { 3242, 133.98960876465, 12.5, true } })
local second = Recorded({ { 27, 1426.8057861328, 960.03259277344 }, { 39, 1127.9884033203, 12.5, true },
  { 41, 258.85363769531, 12.5, true }, { 79, 891.70135498047, 12.5, true },
  { 22, 770.19219970703, 12.5, true } })
local a, b = {}, {}
-- From the middle of the instance, hundreds of yards off.
local misfitA = Position.Locate(a, first, #first, screen, 300, -300, -60)
local misfitB = Position.Locate(b, second, #second, screen, 300, -300, -60)
-- Within the finder's own limit: a fifth of a physical pixel (1440 of them to the 768 units).
local PIXEL = 768 / 1440
Check(#first == 5 and misfitA < 0.2 * PIXEL and misfitB < 0.2 * PIXEL,
  ("the recorded markers fit badly (%.2f, %.2f pixels)")
  :format(misfitA / PIXEL, misfitB / PIXEL))
Check(math.abs(a[1] - 650) < 15 and math.abs(a[2] - 80) < 15 and math.abs(a[3] + 85) < 15,
  ("the recorded markers give another point (%.1f, %.1f, %.1f)"):format(a[1], a[2], a[3]))
Check(math.abs(a[1] - b[1]) < 20 and math.abs(a[2] - b[2]) < 20,
  ("two cameras on one spot give two points (%.1f, %.1f and %.1f, %.1f)")
  :format(a[1], a[2], b[1], b[2]))

-- (The flight masters' heights being a little off, a yard or two is as near as it gets.)
-- The finder itself, at 60 and at 30 updates a second: a runner gets their own point, soon and
-- all the while; standing still it stops switching the tracked pin and keeps the point.
local fps
local function Run(seconds)
  for _ = 1, math.floor(seconds * fps + 0.5) do
    now = now + 1 / fps
    -- Running north at the speed told.
    truth[1] = truth[1] + speed / fps
    Position:Update(300, -300, -60)
  end
end
local function CheckPoint(yards, message)
  local x, y = Position:GetPosition()
  Check(x and math.abs(x - truth[1]) < yards and math.abs(y - truth[2]) < yards,
    ("at %d updates a second %s (%s, %s; true %.1f, %.1f)")
    :format(fps, message, tostring(x), tostring(y), truth[1], truth[2]))
end
-- Runs for seconds, checking the point each update.
local function Follow(seconds, yards, message, turnBy, tiltBy)
  for _ = 1, math.floor(seconds * fps + 0.5) do
    truth[4] = truth[4] + (turnBy or 0) / fps
    truth[5] = truth[5] + (tiltBy or 0) / fps
    Run(1 / fps)
    CheckPoint(yards, message)
  end
end
for _, rate in ipairs({ 60, 30 }) do
  fps = rate
  truth[1], truth[2], truth[3], truth[4], truth[5] = 650, 80, -85, 0.4, -0.3
  speed, isBlind = 7, false
  Run(3)
  CheckPoint(2, "a runner has no true point after three seconds")
  -- The camera swung round mid-run, to where only two flight masters show free: a true point
  -- again within two seconds, and with every update after.
  truth[4] = 1.6
  Run(2)
  local moves, lastSeen = 0, nil
  for _ = 1, fps do
    Run(1 / fps)
    local seen = Position:GetPosition()
    if seen ~= lastSeen then
      moves, lastSeen = moves + 1, seen
    end
    CheckPoint(2, "a runner's point strays where few markers show")
  end
  Check(moves >= fps * 0.9, ("at %d updates a second a runner's point moves on too rarely: %d "
    .. "times in a second"):format(fps, moves))
  -- The camera turning as they run, where it sees many flight masters.
  truth[4] = 2.8
  Run(2)
  Follow(3, 3, "the point strays while the camera turns", 0.42)
  -- Tilted down so far that no marker is free: the bottom edge's and the height last found do.
  truth[4] = 0.4
  Run(2)
  Follow(0.6, 3, "the point strays while the camera tilts down", 0, -1.2)
  Run(1)
  Follow(2, 3, "a runner under a camera tilted down has no true point")
  truth[5] = -0.3
  Run(2)
  -- Stopping: the finder rests on the spot stood on.
  speed = 0
  Run(5)
  CheckPoint(1, "the resting dot is not where the player stopped")
  local switchesBefore = switches
  Run(20)
  Check(switches == switchesBefore, "the finder still switches pins while the player stands still")
  CheckPoint(1, "the point is lost while the player stands still")
  -- The camera turned while resting: the finder wakes, and the way it looks follows.
  truth[4] = truth[4] + 0.5
  Run(2)
  local _, _, _, turn = Position:GetPosition()
  Check(math.abs((turn - truth[4] + math.pi) % (2 * math.pi) - math.pi) < 0.01,
    "the camera's turn is not followed after a rest")
  speed = 7
  -- (With three free markers and the run not yet known, the first steps are a yard or two off.)
  Follow(1, 3, "the point blinks out or strays as the player moves again")
  Follow(2, 3, "the point strays once the player's run is known")
  Check(switches > switchesBefore, "the finder does not start again as the player moves")
  -- No markers at all: the point runs on for a moment, holds for a while, then goes.
  isBlind = true
  Follow(1, 3, "the point does not run on when the markers cannot be read")
  Run(4)
  Check(Position:GetPosition(), "the point goes at once when the markers cannot be read")
  Run(15)
  Check(not Position:GetPosition(), "a point long out of date is still shown")
  isBlind = false
  -- A quest the player tracks while the finder rests is theirs when it stops.
  speed = 0
  Run(20)
  CheckPoint(1, "the point does not come back with the markers")
  C_SuperTrack.SetSuperTrackedQuestID(123)
  Run(0.1)
  Position:Stop()
  Check(quest == 123 and tracked == nil, "a quest tracked while resting is not given back")
  quest = 0
end

print("MapInstancePosition test: all checks passed")
