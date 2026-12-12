local addonName, ns = ...

local C_Navigation, C_SuperTrack = C_Navigation, C_SuperTrack
local GetTime, GetUnitSpeed, issecretvalue = GetTime, GetUnitSpeed, issecretvalue
local abs, max, sqrt = math.abs, math.max, math.sqrt

-- The player's position inside an instance, where the game gives none (UnitPosition is nil
-- there). The idea is Dungeon Journal's (ForeverDungeonJournal, by Exehn), written anew here:
-- the game's navigation still measures how far the player is from what is super-tracked, so the
-- map points it at the flight masters below in turn, reads each distance, and finds the one point
-- those distances fit (a damped least-squares fit). It runs only while the map shows the
-- player's own instance; the player's own super-tracking (quest, map pin, waypoint, content,
-- vignette) is kept aside and given back as it stops, and Blizzard's navigation marker is kept
-- clear meanwhile (its own ForceTransparentUntil).
-- UNVERIFIED: that in an instance the navigation's distance is a straight line in yards in the
-- instance's own coordinates, the frame of the map data's boss places.
local InstancePosition = {}
ns.InstancePosition = InstancePosition

-- Flight masters (TaxiNodes ID, north, west, height), generated from the game's TaxiNodes table
-- into InstanceAnchors.lua (tools/build_instance_anchors.py, where the set is chosen).
local ANCHORS = ns.INSTANCE_ANCHORS
local TAXI_NODE = Enum.SuperTrackingMapPinType.TaxiNode
-- Seconds after pointing at a flight master before its distance counts (the game takes a frame
-- or so to measure it), and after which it is given up.
local SETTLE_SECONDS = 0.1
local GIVE_UP_SECONDS = 0.8
-- Seconds a distance stays in the fit (one round of every flight master takes about 1.5).
-- shortcut: the fit takes the player as standing still over that time, so the dot lags a
-- running player by a second or so; fit a velocity too if that shows.
local READING_SECONDS = 3
-- Seconds the navigation marker is kept clear after each switch (renewed with every switch).
local MARKER_CLEAR_SECONDS = 1
-- The fewest distances that fix a point in three dimensions, and the most a fit may miss them by
-- (yards, root mean square) before its point is not shown.
local MIN_READINGS = 4
local MAX_MISFIT = 15
-- The fit: how many steps at most, its damping (start, change per step, giving up), the step
-- small enough to stop at, and floors against dividing by nothing.
local MAX_STEPS = 60
local START_DAMPING = 0.001
local DAMPING_FACTOR = 4
local MAX_DAMPING = 1e6
local DONE_STEP = 0.01
local MIN_LENGTH = 0.001
local MIN_DETERMINANT = 1e-18

local isRunning = false
-- The flight master pointed at, since when, and the distance shown just before the switch (a
-- reading must differ from it, so it is the new target's).
local index, switchedAt, distanceBefore = 0, 0, nil
-- Per flight master: its last distance and when it was read (nil: none fresh).
local distances, readAt = {}, {}
-- The distances in the current fit, reused every time: each flight master's point and distance.
local fitNorth, fitWest, fitHeight, fitDistance = {}, {}, {}, {}
-- The player's last fitted point (north, west, height) and how well it fit, or nil.
local north, west, height, misfit
-- The player's own super-tracking, kept aside while this runs.
local kept = {}
-- Since when the player has stood still, and since when the finder rests for it, or nil.
local stillSince, restingSince
local OnLogout

-- Returns a number the game gave, or nil for none or a secret value (combat): never compared.
local function Readable(value)
  if value == nil or issecretvalue(value) then
    return nil
  end
  return value
end

-- Sums the squared misses of a point against the fit's first count distances.
local function GetMisfit(count, x, y, z)
  local sum = 0
  for i = 1, count do
    local dx, dy, dz = x - fitNorth[i], y - fitWest[i], z - fitHeight[i]
    local miss = sqrt(dx * dx + dy * dy + dz * dz) - fitDistance[i]
    sum = sum + miss * miss
  end
  return sum
end

-- Finds the point (north, west, height) whose distances to the fit's first count points best
-- match theirs, starting from x, y, z: damped Gauss-Newton steps, the damping lowered after a
-- step that fits better and raised after one that does not. Returns the point and its misfit
-- (yards, root mean square), or nil when the points cannot fix one.
function InstancePosition.Fit(count, x, y, z)
  local damping = START_DAMPING
  local sum = GetMisfit(count, x, y, z)
  for _ = 1, MAX_STEPS do
    -- The normal equations: J'J (symmetric) and J'r, J's rows the unit vectors from each point.
    local a11, a12, a13, a22, a23, a33, b1, b2, b3 = 0, 0, 0, 0, 0, 0, 0, 0, 0
    for i = 1, count do
      local dx, dy, dz = x - fitNorth[i], y - fitWest[i], z - fitHeight[i]
      local length = max(sqrt(dx * dx + dy * dy + dz * dz), MIN_LENGTH)
      local gx, gy, gz = dx / length, dy / length, dz / length
      local miss = length - fitDistance[i]
      a11, a12, a13 = a11 + gx * gx, a12 + gx * gy, a13 + gx * gz
      a22, a23, a33 = a22 + gy * gy, a23 + gy * gz, a33 + gz * gz
      b1, b2, b3 = b1 + gx * miss, b2 + gy * miss, b3 + gz * miss
    end
    local d11, d22, d33 = a11 * (1 + damping), a22 * (1 + damping), a33 * (1 + damping)
    local m1 = d22 * d33 - a23 * a23
    local m2 = a12 * d33 - a23 * a13
    local m3 = a12 * a23 - d22 * a13
    local determinant = d11 * m1 - a12 * m2 + a13 * m3
    if abs(determinant) < MIN_DETERMINANT then
      return nil
    end
    -- The step, by Cramer's rule.
    local sx = (b1 * m1 - a12 * (b2 * d33 - a23 * b3) + a13 * (b2 * a23 - d22 * b3)) / determinant
    local sy = (d11 * (b2 * d33 - a23 * b3) - b1 * m2 + a13 * (a12 * b3 - b2 * a13)) / determinant
    local sz = (d11 * (d22 * b3 - b2 * a23) - a12 * (a12 * b3 - b2 * a13) + b1 * m3) / determinant
    local nx, ny, nz = x - sx, y - sy, z - sz
    local newSum = GetMisfit(count, nx, ny, nz)
    if newSum < sum then
      x, y, z, sum = nx, ny, nz, newSum
      damping = damping / DAMPING_FACTOR
      if abs(sx) + abs(sy) + abs(sz) < DONE_STEP then
        break
      end
    else
      damping = damping * DAMPING_FACTOR
      if damping > MAX_DAMPING then
        break
      end
    end
  end
  return x, y, z, sqrt(sum / count)
end

-- Sets the fit's point i: a flight master's point and its distance (also for the fit's test).
function InstancePosition.SetFitPoint(i, pointNorth, pointWest, pointHeight, distance)
  fitNorth[i], fitWest[i], fitHeight[i], fitDistance[i] = pointNorth, pointWest, pointHeight,
    distance
end

-- Fits the player's point from the distances read in the last READING_SECONDS.
local function FitPosition(now, seedNorth, seedWest, seedHeight)
  local count = 0
  for i, anchor in ipairs(ANCHORS) do
    if readAt[i] and now - readAt[i] <= READING_SECONDS then
      count = count + 1
      InstancePosition.SetFitPoint(count, anchor[2], anchor[3], anchor[4], distances[i])
    end
  end
  if count < MIN_READINGS then
    north, west, height = nil, nil, nil
    -- Once a round, so the debug log shows the finder runs but its readings are lost.
    if index == 1 then
      ns:Debug(("Map: instance position needs %d distances, has %d"):format(MIN_READINGS, count))
    end
    return
  end
  local x, y, z, fitMisfit = InstancePosition.Fit(count, north or seedNorth, west or seedWest,
    height or seedHeight)
  north, west, height, misfit = x, y, z, fitMisfit
  -- Once a round of every flight master, so the debug log can show whether it holds.
  if x and index == 1 then
    ns:Debug(("Map: instance position %.1f north, %.1f west, %.1f high, misfit %.1f from "
      .. "%d distances"):format(x, y, z, fitMisfit, count))
  end
end

-- True when the tracked map pin is one of the finder's own flight masters.
local function IsAnchorPin(pinType, pinID)
  if Readable(pinType) ~= TAXI_NODE then
    return false
  end
  pinID = Readable(pinID)
  for _, anchor in ipairs(ANCHORS) do
    if anchor[1] == pinID then
      return true
    end
  end
  return false
end

-- True when the game tracks a quest, content, a vignette or the user waypoint (a map pin is
-- checked by the caller): something the player or another addon chose.
local function IsTrackingOther()
  local quest = Readable(C_SuperTrack.GetSuperTrackedQuestID())
  local contentType = C_SuperTrack.GetSuperTrackedContent()
  return (quest ~= nil and quest ~= 0) or contentType ~= nil
    or C_SuperTrack.GetSuperTrackedVignette() ~= nil
    or C_SuperTrack.IsSuperTrackingUserWaypoint()
end

-- Keeps the player's own super-tracking aside.
local function KeepTracking()
  kept.quest = Readable(C_SuperTrack.GetSuperTrackedQuestID())
  kept.pinType, kept.pinID = C_SuperTrack.GetSuperTrackedMapPin()
  kept.waypoint = C_SuperTrack.IsSuperTrackingUserWaypoint()
  kept.contentType, kept.contentID = C_SuperTrack.GetSuperTrackedContent()
  kept.vignette = C_SuperTrack.GetSuperTrackedVignette()
end

-- Gives the player their own super-tracking back.
local function RestoreTracking()
  C_SuperTrack.ClearSuperTrackedMapPin()
  if kept.pinType and kept.pinID then
    C_SuperTrack.SetSuperTrackedMapPin(kept.pinType, kept.pinID)
  end
  if kept.contentType and kept.contentID then
    C_SuperTrack.SetSuperTrackedContent(kept.contentType, kept.contentID)
  end
  if kept.vignette then
    C_SuperTrack.SetSuperTrackedVignette(kept.vignette)
  end
  if kept.waypoint then
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end
  if kept.quest and kept.quest ~= 0 then
    C_SuperTrack.SetSuperTrackedQuestID(kept.quest)
  end
  wipe(kept)
end

-- Points the navigation at the next flight master, keeping its marker clear.
local function SwitchAnchor(now)
  distanceBefore = Readable(C_Navigation.GetDistance())
  index = index % #ANCHORS + 1
  switchedAt = now
  C_SuperTrack.SetSuperTrackedMapPin(TAXI_NODE, ANCHORS[index][1])
  if SuperTrackedFrame then
    SuperTrackedFrame:ForceTransparentUntil(now + MARKER_CLEAR_SECONDS)
  end
end

-- True while the finder points the navigation at flight masters: the super-tracking changes it
-- makes (several a second) are its own, not the player's.
function InstancePosition:IsRunning()
  return isRunning
end

-- Stops for now: the player's own super-tracking back, the distances forgotten.
function InstancePosition:Stop()
  if not isRunning then
    return
  end
  isRunning = false
  ns.map:UnregisterEvent("PLAYER_LOGOUT")
  RestoreTracking()
  wipe(distances)
  wipe(readAt)
  index, north, west, height, stillSince, restingSince = 0, nil, nil, nil, nil, nil
end

-- A /reload or logout: the player's own super-tracking back first.
function OnLogout()
  InstancePosition:Stop()
end

-- Reads the distance to the flight master pointed at once it has settled, and moves on to the
-- next; called each update while the map shows the player's own instance. The seed (north, west,
-- height) is where the fit starts before it has a point: the middle of the instance.
function InstancePosition:Update(seedNorth, seedWest, seedHeight)
  local now = GetTime()
  if not isRunning then
    isRunning = true
    KeepTracking()
    -- A /reload or logout must not leave a flight master tracked.
    ns.map:RegisterEvent("PLAYER_LOGOUT", OnLogout)
    SwitchAnchor(now)
    return
  end
  local pinType, pinID = C_SuperTrack.GetSuperTrackedMapPin()
  -- An unreadable speed (combat) counts as moving.
  if GetUnitSpeed and Readable(GetUnitSpeed("player")) == 0 then
    stillSince = stillSince or now
  else
    stillSince = nil
  end
  -- Stood still long enough that every distance in the fit was read on this spot, and the fit
  -- holds: nothing new to measure, so the switching (an event for every addon, several times a
  -- second) rests; only the marker is kept clear. Something else tracked meanwhile (the player's
  -- or another addon's choice) is left to the checks below.
  -- shortcut: a lift or teleport moves a standing player unseen, so the dot is stale until their
  -- first step; time the rest out if that shows.
  if stillSince and now - stillSince >= READING_SECONDS and north and misfit <= MAX_MISFIT
      and Readable(pinID) == ANCHORS[index][1] then
    restingSince = restingSince or now
    if SuperTrackedFrame then
      SuperTrackedFrame:ForceTransparentUntil(now + MARKER_CLEAR_SECONDS)
    end
    return
  end
  if restingSince then
    -- The distances were read at this very spot: they stay as fresh as when the rest began.
    local rested = now - restingSince
    restingSince = nil
    switchedAt = switchedAt + rested
    for i in pairs(readAt) do
      readAt[i] = readAt[i] + rested
    end
  end
  local waited = now - switchedAt
  local distance = Readable(C_Navigation.GetDistance())
  if Readable(pinID) ~= ANCHORS[index][1] then
    -- Not this flight master's distance. When the player or another addon tracked something
    -- meanwhile, that is what is given back when the finder stops; another of the finder's own
    -- flight masters (a switch the game has not made yet), or nothing at all, is not.
    readAt[index] = nil
    if pinType and not IsAnchorPin(pinType, pinID) or not pinType and IsTrackingOther() then
      KeepTracking()
    end
  elseif waited >= SETTLE_SECONDS and distance and distance > 0 and distance ~= distanceBefore then
    distances[index], readAt[index] = distance, now
  elseif waited <= GIVE_UP_SECONDS then
    return
  else
    readAt[index] = nil
  end
  SwitchAnchor(now)
  FitPosition(now, seedNorth, seedWest, seedHeight)
end

-- Returns the player's fitted point (north, west, height), or nil while there is none that fits
-- well enough.
function InstancePosition:GetPosition()
  if north and misfit <= MAX_MISFIT then
    return north, west, height
  end
end
