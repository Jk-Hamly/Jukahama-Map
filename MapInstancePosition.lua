local addonName, ns = ...

local C_Navigation, C_SuperTrack = C_Navigation, C_SuperTrack
local GetTime, GetUnitSpeed, issecretvalue = GetTime, GetUnitSpeed, issecretvalue
local abs, atan2, cos, sin, sqrt, pi = math.abs, math.atan2, math.cos, math.sin, math.sqrt, math.pi
local floor, max, min = math.floor, math.max, math.min

-- The player's position inside an instance, where the game gives none (UnitPosition is nil
-- there, and so is the navigation's distance). The method is Dungeon Journal's
-- (ForeverDungeonJournal, by Exehn): how the game places the markers (the lens, the screen's
-- edge, the bottom edge's rule and its span) and how to read and fit them fast (one marker an
-- update, a short window, a strict fit, what to read next, what to do between fits) were
-- learned from reading its code; the code here is this addon's own. The game's navigation
-- still shows a marker on screen for what is super-tracked, so the map points it at one of the
-- flight masters below every update, reads where the last one's marker sits, and finds the one
-- camera (the player's point, and which way the camera looks) that would show the markers of
-- the last half second all there (a damped least-squares fit). A marker freely on screen sits
-- where a plain camera projects its flight master; three of those make a fit. One for a flight
-- master behind the camera sits on the bottom edge, as far from the middle as it is from
-- straight behind: those say less, and only help out when too few are free (camera tilted
-- down), together with the height the player was last found at. Any other (pushed to another
-- edge) is left out. A runner has moved between the readings, and the camera may have turned:
-- the fit finds the run, and when need be the turn, too. A point far from the last one is taken
-- only once several fits in a row agree. Between fits the point runs on the way it was going
-- for a moment, and the camera's angle is kept up from any one free marker. It runs for as long
-- as the player is in an instance the map has floors for, map open or not (MapInstance.lua);
-- the player's own super-tracking (quest, map pin, waypoint, content, vignette) is kept aside
-- and given back as it stops, and Blizzard's navigation marker is kept clear meanwhile (its own
-- ForceTransparentUntil).
-- Checked against markers recorded in Maraudon: two cameras on one spot fit one point, inside
-- the dungeon's bounds.
-- UNVERIFIED: against a true position; "/jmap probe" out in the world (below) tells.
-- shortcut: the camera is taken as standing its full zoom behind the player; where a wall pushes
-- it closer, the dot is off by that much along the view. Read the camera's true distance if the
-- game ever gives it.
-- shortcut: the windows are in seconds, so under some 30 updates a second a runner with fewer
-- than three free markers gets too few readings for a fit; widen them by the frame time if
-- anyone plays so. (The first point takes one round of all the flight masters: as many updates
-- as there are of them.)
-- shortcut: before the first point three free markers are needed (the bottom edge's need a
-- camera to start from): entering with the camera tilted down, there is no dot until it is
-- raised once. Search with the bottom edge's too if that shows.
-- shortcut: the bottom edge's span is known for 16:9 screens at the default field of view only;
-- on others the dot goes when the camera is tilted down. Measure the span from fits if asked.
local InstancePosition = {}
ns.InstancePosition = InstancePosition

-- Flight masters (TaxiNodes ID, north, west, height), generated from the game's TaxiNodes table
-- into InstanceAnchors.lua (tools/build_instance_anchors.py, where the set is chosen).
local ANCHORS = ns.INSTANCE_ANCHORS
local TAXI_NODE = Enum.SuperTrackingMapPinType.TaxiNode
-- Seconds a marker's place stays in the fit; for a runner only the RUN_NEWEST newest free ones
-- of the last RUN_SECONDS (Dungeon Journal takes five; with the table's heights a fifth of a
-- yard off for some flight masters, five side by side place the player yards off).
local FIT_SECONDS = 0.6
local RUN_SECONDS = 0.35
local RUN_NEWEST = 8
-- The most a fit may miss its markers by (physical pixels, root mean square) for its point to
-- count, standing and running. Dungeon Journal's are half these; the flight masters' heights
-- here are the table's, a fifth of a yard off for some.
local FIT_PIXELS = 0.2
local RUN_FIT_PIXELS = 0.3
-- The fewest free markers for a fit, for one that finds the run too (at once; only after the
-- fit with the run held failed), and for one over all of FIT_SECONDS that finds the camera's
-- turn as well (standing, running).
local MIN_FREE = 3
local RUN_MIN_FREE = 5
local RUN_SPARE_FREE = 4
local TURN_MIN_FREE = 6
local RUN_TURN_MIN_FREE = 8
-- A fit helped by bottom-edge markers: the fewest of those and the fewest equations (a free
-- marker gives two, a bottom-edge one one), for one that finds the run too, and for a runner's
-- over all of FIT_SECONDS (which finds the turn as well); its steps at most.
local MIN_BACKS = 4
local BACK_EQUATIONS = 7
local RUN_BACK_EQUATIONS = 10
local TURN_MIN_BACKS = 6
local TURN_BACK_EQUATIONS = 14
local BACK_STEPS = 8
-- Bottom-edge markers count as a third of a free one towards MANY_MARKERS.
local BACKS_PER_MARKER = 3
-- A fit's point no further (yards) from the last one than NEAR_YARDS and what the player can
-- have run since (RUN_SPARE times their speed, MIN_RUN at least, UNREAD_RUN while the game does
-- not tell: combat) is taken at once, if the last is newer than NEAR_SECONDS. Any other waits
-- for AGREE_FITS fits in a row (AGREE_FITS_FEW from fewer than MANY_MARKERS markers) no more
-- than AGREE_SECONDS and AGREE_YARDS (and the run) apart.
local NEAR_YARDS = 4
local NEAR_SECONDS = 5
local RUN_SPARE = 1.5
local MIN_RUN = 3
local UNREAD_RUN = 10
local AGREE_FITS = 3
local AGREE_FITS_FEW = 6
local MANY_MARKERS = 6
local AGREE_SECONDS = 0.5
local AGREE_YARDS = 2
-- A fitted run faster than this (yards a second) is no player's, where the game tells no speed.
local MAX_PACE = 16
-- Seconds between searches for a point from nothing (the costly fit: every way round), and the
-- work an update's fits may have done (markers placed on screen; 3000 is thought to be a
-- millisecond or so, and the debug log tells the most an update took) for another fit to be
-- tried after one that failed; the search then goes on in the next update.
local SEARCH_SECONDS = 0.25
local MAX_WORK = 3000
-- Between fits the point runs on for COAST_SECONDS, the way it went over the last
-- TRAIL_SECONDS or so (when faster than TRAIL_PACE), and is shown HOLD_SECONDS longer.
local COAST_SECONDS = 1.5
local TRAIL_SECONDS = 0.5
local TRAIL_OLD_SECONDS = 1
local TRAIL_PACE = 0.5
local HOLD_SECONDS = 10
local MAX_ELAPSED = 0.25
-- The heights last found that the player's height is taken from (their middle one).
local HEIGHTS = 5
-- Standing REST_SECONDS on a point that fits, the finder rests (no more switching: an event for
-- every addon each time) until the marker it watches moves REST_PIXELS: the camera turned.
local REST_SECONDS = 3
local REST_PIXELS = 0.3
-- What to read next. The camera found says which flight masters will show free (SEEN_MARGIN
-- screen units inside the screen) or on the bottom edge (BACK_SPARE radians inside its span),
-- while it is newer than CAMERA_SECONDS; after that, what was read in the last SEEN_SECONDS
-- does. One that gave no marker QUIET_TRIES times running is read with the rest only.
local CAMERA_SECONDS = 0.5
local SEEN_SECONDS = 3
local SEEN_MARGIN = 16
local BACK_SPARE = 0.15
local QUIET_TRIES = 3
-- With no more than FEW_FREE (SOME_FREE) free markers, most (half) of the readings go to the
-- bottom edge's.
local FEW_FREE = 2
local SOME_FREE = 4
-- Seconds the navigation marker is kept clear after each update.
local MARKER_CLEAR_SECONDS = 1
-- Seconds between the debug log's lines.
local LOG_SECONDS = 2
-- The screen as the fit sees it: SCREEN_HEIGHT units high whatever its size (a frame's place
-- times its effective scale). The game keeps markers SCREEN_EDGE inside it. The camera's lens:
-- its half height is seen under LENS_DEGREES at the default field of view (the cameraFov
-- setting, DEFAULT_FOV), and in proportion at others.
-- A flight master behind the camera shows on the bottom edge, BACK_SPAN radians from straight
-- behind at the edge's end; one nearer than BACK_MARGIN to the edge's ends is left out (in the
-- markers recorded in Maraudon, one in the edge's last tenth sat most of a pixel off the rule).
local SCREEN_HEIGHT = 768
local SCREEN_EDGE = 8
local LENS_DEGREES = 27
local DEFAULT_FOV = 90
local WIDE_SCREEN = 16 / 9
local BACK_SPAN = 1.27414
local BACK_MARGIN = 70
-- The camera looks at the player's head, this far above their feet (yards).
local EYE_HEIGHT = 2
-- The fit: its unknowns (the player's north, west and height, the camera's turn and tilt, the
-- run north and west in yards a second, the turn's and tilt's change a second), how many steps
-- at most, its damping (start, change per step, giving up), the unknowns' steps for the slopes,
-- the gain too small to go on for, what a marker that cannot be where it was seen (its flight
-- master on the camera's wrong side) counts as missing by, and the cameras tried when there is
-- no point to start from (every way round, at each of these tilts).
local UNKNOWNS = 9
local POSE, RUN, TURN = 5, 7, 9
local MAX_STEPS = 25
local START_DAMPING = 0.001
local DAMPING_FACTOR = 4
local MAX_DAMPING = 1e6
local SLOPE_STEPS = { 0.5, 0.5, 0.5, 1e-4, 1e-4, 0.05, 0.05, 1e-3, 1e-3 }
local DONE_GAIN = 1e-9
local WRONG_SIDE = 3000
local START_TURNS = 8
local START_TILTS = { -0.25, -0.8 }

local isRunning = false
-- The work done by this update's fits.
local work = 0
-- The finder's state (one table: too many for a function's upvalues). index: the flight master
-- pointed at; turns: how many were; updatedAt. hasPose, fixAt, fixNorth, fixWest: the last fit
-- taken; shownAt: when the point was last good to show; cameraAt: when the camera's angle was
-- last found. hasCandidate, tryNorth, tryWest, tryAt, tryCount: a far point waiting for fits to
-- agree. runNorth, runWest: the run last fitted (isRunFitted) or last seen from the trail. trailNorth, trailWest, trailAt, runHeading,
-- runPace, runTurn, runAt: the way the point went, for running on. feet: the player's height.
-- hasMoved: since the last fit. stillSince; isResting, restX, restY. searchedAt, nextStart: the
-- search. logAt, fixes, updates, wrongPins, noMarkers, peak (the most milliseconds an update
-- took), missID, missBy, missFit (a fit of enough free markers that missed the limit: its worst
-- marker's flight master, how far off, and the misfit): for the debug log.
local state = {}
-- Per flight master: its marker's reading ({ id, north, west, height, x, y, isBack, at }) or nil,
-- when it was last pointed at, and how many times running it gave no marker.
local readings, tried, quiet = {}, {}, {}
-- The readings in a fit (free in the window, free in all of FIT_SECONDS, free and bottom-edge,
-- the one just read), the screen they were read on ({ width, focal, backScale, zoom, pixel,
-- now, feet }), and the fit's working tables.
local fitList, longList, bothList, oneList, view = {}, {}, {}, {}, {}
local ages, heights, sorted = {}, {}, {}
local misses, moved, gradient, step, trial = {}, {}, {}, {}, {}
local slopes, normal, system = {}, {}, {}
for i = 1, UNKNOWNS do
  slopes[i], normal[i], system[i] = {}, {}, {}
end
-- The camera last found (the fit's unknowns; its point runs on between fits), the one being
-- fitted, another tried beside it, the far one waiting, and the search's.
local pose, located, other, candidate, startPose = {}, {}, {}, {}, {}
-- The player's own super-tracking, kept aside while this runs.
local kept = {}
local OnLogout

-- Returns a number the game gave, or nil for none or a secret value (combat): never compared.
local function Readable(value)
  if value == nil or issecretvalue(value) then
    return nil
  end
  return value
end

local function CopyPose(from, to)
  for a = 1, UNKNOWNS do
    to[a] = from[a]
  end
end

-- Works out how far each reading's marker is from where the camera q would show it, into out;
-- returns how many numbers that is (two for a free marker, one for one on the bottom edge, and
-- one for the player's height when the screen tells it: screen.feet). A reading taken a while
-- before screen.now was taken that much of the run and the turn back.
local function GetMisses(q, list, count, screen, out)
  local zoom, middle, now = screen.zoom, screen.width / 2, screen.now
  work = work + count
  local n = 0
  for i = 1, count do
    local reading = list[i]
    local back = now and reading.at and reading.at - now or 0
    local turn, tilt = q[4] + q[8] * back, q[5] + q[9] * back
    local cosTurn, sinTurn, cosTilt, sinTilt = cos(turn), sin(turn), cos(tilt), sin(tilt)
    local north = reading.north - (q[1] + q[6] * back - zoom * cosTilt * cosTurn)
    local west = reading.west - (q[2] + q[7] * back - zoom * cosTilt * sinTurn)
    local up = reading.height - (q[3] + EYE_HEIGHT - zoom * sinTilt)
    local right = north * sinTurn - west * cosTurn
    local above = -north * cosTurn * sinTilt - west * sinTurn * sinTilt + up * cosTilt
    local ahead = north * cosTurn * cosTilt + west * sinTurn * cosTilt + up * sinTilt
    if reading.isBack then
      n = n + 1
      if ahead < 0 then
        local angle = atan2(right, ahead)
        out[n] = middle + screen.backScale * (angle >= 0 and pi - angle or -pi - angle)
          - reading.x
      else
        out[n] = WRONG_SIDE
      end
    elseif ahead > 1 then
      out[n + 1] = middle + screen.focal * right / ahead - reading.x
      out[n + 2] = SCREEN_HEIGHT / 2 + screen.focal * above / ahead - reading.y
      n = n + 2
    else
      out[n + 1], out[n + 2] = WRONG_SIDE, WRONG_SIDE
      n = n + 2
    end
  end
  if screen.feet then
    n = n + 1
    out[n] = q[3] - screen.feet
  end
  return n
end

local function SumSquares(list, count)
  local sum = 0
  for i = 1, count do
    sum = sum + list[i] * list[i]
  end
  return sum
end

-- Solves the fit's step for its unknowns from its equations (normal, damped; gradient) into
-- step, by Gaussian elimination; false when they cannot be solved.
local function SolveStep(unknowns, damping)
  for a = 1, unknowns do
    local row = system[a]
    for b = 1, unknowns do
      row[b] = normal[a][b]
    end
    row[a] = row[a] * (1 + damping) + 1e-12
    row[unknowns + 1] = -gradient[a]
  end
  for a = 1, unknowns do
    local pivot = a
    for b = a + 1, unknowns do
      if abs(system[b][a]) > abs(system[pivot][a]) then
        pivot = b
      end
    end
    system[a], system[pivot] = system[pivot], system[a]
    local row = system[a]
    if abs(row[a]) < 1e-30 then
      return false
    end
    for b = a + 1, unknowns do
      local below = system[b]
      local factor = below[a] / row[a]
      for c = a, unknowns + 1 do
        below[c] = below[c] - factor * row[c]
      end
    end
  end
  for a = unknowns, 1, -1 do
    local row = system[a]
    local value = row[unknowns + 1]
    for b = a + 1, unknowns do
      value = value - row[b] * step[b]
    end
    step[a] = value / row[a]
  end
  return true
end

-- Moves the camera q (all UNKNOWNS set; changed in place) to where the first count readings of
-- list fit best on screen, changing its unknowns first to last only (the rest stay as given):
-- damped Gauss-Newton steps from slopes measured by nudging each unknown, the damping lowered
-- after a step that fits better and raised after one that does not. Returns the misfit (screen
-- units, root mean square) and the number of equations.
function InstancePosition.Fit(q, list, count, screen, first, last, maxSteps)
  local unknowns = last - first + 1
  local equations = GetMisses(q, list, count, screen, misses)
  local sum = SumSquares(misses, equations)
  local damping = START_DAMPING
  for _ = 1, maxSteps or MAX_STEPS do
    for k = 1, unknowns do
      local a = first + k - 1
      local value = q[a]
      q[a] = value + SLOPE_STEPS[a]
      GetMisses(q, list, count, screen, moved)
      q[a] = value
      local column = slopes[k]
      for i = 1, equations do
        column[i] = (moved[i] - misses[i]) / SLOPE_STEPS[a]
      end
    end
    for a = 1, unknowns do
      local columnA = slopes[a]
      local sumA = 0
      for i = 1, equations do
        sumA = sumA + columnA[i] * misses[i]
      end
      gradient[a] = sumA
      for b = a, unknowns do
        local columnB = slopes[b]
        local sumB = 0
        for i = 1, equations do
          sumB = sumB + columnA[i] * columnB[i]
        end
        normal[a][b], normal[b][a] = sumB, sumB
      end
    end
    local gain
    while damping <= MAX_DAMPING do
      if SolveStep(unknowns, damping) then
        CopyPose(q, trial)
        for k = 1, unknowns do
          trial[first + k - 1] = q[first + k - 1] + step[k]
        end
        GetMisses(trial, list, count, screen, moved)
        local newSum = SumSquares(moved, equations)
        if newSum < sum then
          CopyPose(trial, q)
          misses, moved = moved, misses
          gain, sum = sum - newSum, newSum
          damping = damping / DAMPING_FACTOR
          break
        end
      end
      damping = damping * DAMPING_FACTOR
    end
    if not gain or gain <= DONE_GAIN * (1 + sum) then
      break
    end
  end
  return sqrt(sum / equations), equations
end

-- Finds the camera with no point to start from: fits from the seed (north, west, height)
-- looking every way round, and keeps the best into q; stops at the first within limit (when
-- given). While the finder runs it also stops when the update has done MAX_WORK, and goes on
-- from there the next time. Returns the best misfit.
function InstancePosition.Locate(q, list, count, screen, seedNorth, seedWest, seedHeight, limit)
  local starts = START_TURNS * #START_TILTS
  local start = state.nextStart or 0
  state.nextStart = nil
  local best
  while start < starts do
    for a = 1, UNKNOWNS do
      startPose[a] = 0
    end
    startPose[1], startPose[2], startPose[3] = seedNorth, seedWest, seedHeight
    startPose[4] = (start % START_TURNS) * 2 * pi / START_TURNS
    startPose[5] = START_TILTS[floor(start / START_TURNS) + 1]
    local found = InstancePosition.Fit(startPose, list, count, screen, 1, POSE)
    start = start + 1
    if not best or found < best then
      best = found
      CopyPose(startPose, q)
    end
    if limit and best <= limit then
      break
    end
    if isRunning and start < starts and work > MAX_WORK then
      state.nextStart = start
      break
    end
  end
  return best
end

-- Notes the screen and the camera's zoom for the fit.
local function ReadView()
  local width, height = GetPhysicalScreenSize()
  local aspect = width / height
  local fov = tonumber(GetCVar("cameraFov")) or DEFAULT_FOV
  view.width = SCREEN_HEIGHT * aspect
  view.focal = SCREEN_HEIGHT / 2 / math.tan(math.rad(LENS_DEGREES * fov / DEFAULT_FOV))
  local isMeasured = abs(aspect - WIDE_SCREEN) < 0.01 and fov == DEFAULT_FOV
  view.backScale = isMeasured and (view.width / 2 - SCREEN_EDGE) / BACK_SPAN or nil
  view.zoom = Readable(GetCameraZoom()) or 0
  -- A physical pixel in screen units.
  view.pixel = SCREEN_HEIGHT / height
end

-- Returns the navigation marker's place on the fit's screen and whether the game pushed it to
-- an edge, or nil while it has none to tell.
local function ReadMarker()
  local frame = C_Navigation.GetFrame()
  if not frame or not Readable(C_Navigation.HasValidScreenPosition()) then
    return nil
  end
  local isClamped = C_Navigation.WasClampedToScreen()
  local x, y = frame:GetCenter()
  if issecretvalue(isClamped) or not Readable(x) or not Readable(y) then
    return nil
  end
  local scale = frame:GetEffectiveScale()
  return x * scale, y * scale, isClamped
end

local function GetDistance(north, west)
  return sqrt(north * north + west * west)
end

-- Fits the camera (into other, from the camera given and the run last fitted) to count free
-- markers of list and the bottom edge's of the last seconds, changing its unknowns up to last.
-- Returns whether there were enough of them to try, then the misfit and how many bottom-edge
-- ones when the fit is within limit and no faster than the player.
local function FitWithBacks(now, list, count, seconds, last, minBacks, minEquations, limit, speed,
    from, runNorth, runWest)
  -- With no free marker the bottom edge's cannot tell the height: the last one found does.
  if count == 0 and not state.feet or work > MAX_WORK then
    return false
  end
  local n = count
  for i = 1, count do
    bothList[i] = list[i]
  end
  for i = 1, #ANCHORS do
    local reading = readings[i]
    if reading and reading.isBack and now - reading.at <= seconds then
      n = n + 1
      bothList[n] = reading
    end
  end
  if n - count < minBacks or count + n < minEquations then
    return false
  end
  CopyPose(from, other)
  other[6], other[7], other[8], other[9] = runNorth, runWest, 0, 0
  view.feet = count == 0 and state.feet or nil
  -- The camera's angle first, from where the point is thought to be: tilted since it was last
  -- found, the whole fit would start too far off.
  InstancePosition.Fit(other, bothList, n, view, 4, POSE, BACK_STEPS)
  local misfit = InstancePosition.Fit(other, bothList, n, view, 1, last, BACK_STEPS)
  view.feet = nil
  local fastest = speed and max(RUN_SPARE * speed, MIN_RUN) or MAX_PACE
  if misfit <= limit and GetDistance(other[6], other[7]) <= fastest then
    return true, misfit, n - count
  end
  return true
end

-- Fits the camera (into located) to the free markers and the bottom edge's together. A
-- runner's run is held at the one last known (the bottom edge's say little of it); failing
-- that it is found with enough of them; failing that over all of FIT_SECONDS, with the turn as
-- well. Returns the misfit and how many bottom-edge ones, or nil for no fit within limit.
local function FitThin(now, speed, isMoving, limit, window, count, longCount, from)
  local runNorth, runWest = isMoving and state.runNorth or 0, isMoving and state.runWest or 0
  local _, misfit, used = FitWithBacks(now, fitList, count, window, POSE, MIN_BACKS,
    BACK_EQUATIONS, limit, speed, from, runNorth, runWest)
  local isRunFitted = false
  if not misfit and isMoving then
    isRunFitted = true
    _, misfit, used = FitWithBacks(now, fitList, count, window, RUN, MIN_BACKS,
      RUN_BACK_EQUATIONS, limit, speed, from, runNorth, runWest)
    if not misfit then
      _, misfit, used = FitWithBacks(now, longList, longCount, FIT_SECONDS, TURN,
        TURN_MIN_BACKS, TURN_BACK_EQUATIONS, FIT_PIXELS * view.pixel, speed, from, runNorth,
        runWest)
    end
  end
  if misfit then
    CopyPose(other, located)
    state.isRunFitted = isRunFitted
  end
  return misfit, used
end

-- Fits the camera to the markers read lately, into located: from the last camera (or the far
-- one waiting), finding the run too with enough markers; failing that over all of FIT_SECONDS
-- with the camera's turn; failing that from every way round; failing that (and before all
-- that when few are free) with the bottom edge's markers. Returns the misfit (nil for no fit), how many markers it is from (bottom-edge
-- ones as a third each), and how many bottom-edge ones.
local function FitMarkers(now, speed, isMoving, limit, seedNorth, seedWest, seedHeight)
  local window = FIT_SECONDS
  if isMoving then
    local n = 0
    for i = 1, #ANCHORS do
      local reading = readings[i]
      if reading and not reading.isBack and now - reading.at <= RUN_SECONDS then
        n = n + 1
        ages[n] = now - reading.at
      end
    end
    for i = n + 1, #ages do
      ages[i] = nil
    end
    table.sort(ages)
    window = ages[RUN_NEWEST] or RUN_SECONDS
  end
  local count, longCount = 0, 0
  for i = 1, #ANCHORS do
    local reading = readings[i]
    if reading and not reading.isBack and now - reading.at <= FIT_SECONDS then
      longCount = longCount + 1
      longList[longCount] = reading
      if now - reading.at <= window then
        count = count + 1
        fitList[count] = reading
      end
    end
  end
  view.now, view.feet = now, nil
  local runNorth, runWest = isMoving and state.runNorth or 0, isMoving and state.runWest or 0
  local from = state.hasCandidate and candidate or state.hasPose and pose or nil
  local found
  local backs = 0
  if view.backScale and from and count < RUN_MIN_FREE then
    -- Few free markers place the player poorly (three close together: hardly at all), so the
    -- bottom edge's are taken along from the start.
    found, backs = FitThin(now, speed, isMoving, limit, window, count, longCount, from)
    backs = backs or 0
  end
  if not found and count >= MIN_FREE then
    if from then
      CopyPose(from, located)
      -- Too few to find a runner's run from: it is held at the one last known, so that each
      -- marker still counts for where the player was when it was read.
      located[6], located[7], located[8], located[9] = runNorth, runWest, 0, 0
      local last = isMoving and count >= RUN_MIN_FREE and RUN or POSE
      state.isRunFitted = last == RUN
      found = InstancePosition.Fit(located, fitList, count, view, 1, last)
      if found > limit and last == POSE and isMoving and count >= RUN_SPARE_FREE
          and work <= MAX_WORK then
        -- The run held is not the player's (they turned, or it was never known): with a marker
        -- to spare, it is found after all.
        CopyPose(from, other)
        other[6], other[7], other[8], other[9] = runNorth, runWest, 0, 0
        local misfit = InstancePosition.Fit(other, fitList, count, view, 1, RUN)
        if misfit < found then
          CopyPose(other, located)
          found, state.isRunFitted = misfit, true
        end
      end
      if found > limit and longCount >= (isMoving and RUN_TURN_MIN_FREE or TURN_MIN_FREE)
          and work <= MAX_WORK then
        CopyPose(from, other)
        other[6], other[7], other[8], other[9] = runNorth, runWest, 0, 0
        local misfit = InstancePosition.Fit(other, longList, longCount, view, 1, TURN)
        if misfit < found and misfit <= FIT_PIXELS * view.pixel then
          CopyPose(other, located)
          found, state.isRunFitted = misfit, true
        end
      end
    end
    if (not found or found > limit) and work <= MAX_WORK
        and (state.nextStart or now - (state.searchedAt or -SEARCH_SECONDS) >= SEARCH_SECONDS) then
      state.searchedAt = now
      local misfit = InstancePosition.Locate(other, fitList, count, view,
        state.hasPose and pose[1] or seedNorth, state.hasPose and pose[2] or seedWest,
        state.hasPose and pose[3] or seedHeight, limit)
      if not found or misfit < found then
        CopyPose(other, located)
        found, state.isRunFitted = misfit, false
      end
    end
    if found and found > limit and count >= RUN_MIN_FREE then
      -- Enough markers and still no fit: the worst of them, for the debug log (a flight master
      -- the game shows elsewhere than the table says, or a limit too strict, shows here).
      GetMisses(located, fitList, count, view, misses)
      local worst, by = 1, 0
      for i = 1, count do
        local miss = max(abs(misses[2 * i - 1]), abs(misses[2 * i]))
        if miss > by and miss < WRONG_SIDE then
          worst, by = i, miss
        end
      end
      state.missID, state.missBy, state.missFit = fitList[worst].id, by, found
    end
    -- A run no player makes, where the game tells none to hold it to.
    if found and not speed and GetDistance(located[6], located[7]) > MAX_PACE then
      found = nil
    end
  end
  if view.backScale and from and count >= RUN_MIN_FREE and (not found or found > limit) then
    local misfit, used = FitThin(now, speed, isMoving, limit, window, count, longCount, from)
    if misfit then
      found, backs = misfit, used
    end
  end
  return found, count + floor(backs / BACKS_PER_MARKER), backs
end

-- True when the fit in located is to be taken as the player's point: near the last one, or the
-- last of enough fits in a row that agree.
local function IsTaken(now, speed, markers)
  local north, west = located[1], located[2]
  local run = speed and max(RUN_SPARE * speed, MIN_RUN) or UNREAD_RUN
  if state.fixAt and now - state.fixAt < NEAR_SECONDS
      and GetDistance(north - state.fixNorth, west - state.fixWest)
        <= NEAR_YARDS + run * (now - state.fixAt) then
    return true
  end
  local gap = state.tryAt and now - state.tryAt
  local agrees = gap and gap <= AGREE_SECONDS
    and GetDistance(north - state.tryNorth, west - state.tryWest)
      <= AGREE_YARDS + (speed or 0) * gap
  state.tryCount = agrees and state.tryCount + 1 or 1
  state.tryNorth, state.tryWest, state.tryAt = north, west, now
  if state.tryCount >= (markers >= MANY_MARKERS and AGREE_FITS or AGREE_FITS_FEW) then
    return true
  end
  -- The next fit starts from this one.
  CopyPose(located, candidate)
  state.hasCandidate = true
  return false
end

-- Takes the fit in located as the player's point, and notes their height (from fits of free
-- markers only) and which way the point is going.
local function TakeFix(now, speed, backs)
  CopyPose(located, pose)
  if state.isRunFitted then
    state.runNorth, state.runWest = located[6], located[7]
  end
  state.hasPose, state.hasCandidate, state.tryAt, state.hasMoved = true, false, nil, false
  state.fixAt, state.shownAt, state.cameraAt = now, now, now
  state.fixNorth, state.fixWest = pose[1], pose[2]
  if backs == 0 then
    heights[#heights + 1] = pose[3]
    if #heights > HEIGHTS then
      table.remove(heights, 1)
    end
    for i = 1, #heights do
      sorted[i] = heights[i]
    end
    table.sort(sorted)
    state.feet = sorted[floor((#heights + 1) / 2)]
  end
  if not state.trailAt or now - state.trailAt > TRAIL_OLD_SECONDS then
    state.trailNorth, state.trailWest, state.trailAt = pose[1], pose[2], now
  elseif now - state.trailAt >= TRAIL_SECONDS then
    local north, west = pose[1] - state.trailNorth, pose[2] - state.trailWest
    state.runHeading, state.runTurn = atan2(west, north), pose[4]
    state.runPace = GetDistance(north, west) / (now - state.trailAt)
    state.trailNorth, state.trailWest, state.trailAt = pose[1], pose[2], now
    if not state.isRunFitted and speed ~= 0 then
      -- No run fitted: the way the point went, at the speed the game tells.
      local pace = speed or state.runPace
      state.runNorth, state.runWest = pace * cos(state.runHeading), pace * sin(state.runHeading)
    end
  end
  if state.runHeading then
    state.runAt = now
  end
end

-- No fit this update: keeps the camera's angle up from the marker just read (when free), and
-- the point good to show while the player has stood still since the last fit, or runs it on the
-- way it was going (turned with the camera, as a runner steering by it is) for a moment.
local function Coast(now, speed, elapsed, fresh, limit)
  if not state.hasPose then
    return
  end
  if fresh and not fresh.isBack then
    oneList[1] = fresh
    -- From the angle it had; after a swing too far for that, from every way round, taking the
    -- tilt nearest the one it had (one marker fits two).
    local turn, tilt
    for start = 0, START_TURNS do
      CopyPose(pose, other)
      other[4] = pose[4] + start * 2 * pi / START_TURNS
      other[6], other[7], other[8], other[9] = 0, 0, 0, 0
      if InstancePosition.Fit(other, oneList, 1, view, 4, POSE) <= limit
          and (not tilt or abs(other[5] - pose[5]) < abs(tilt - pose[5])) then
        turn, tilt = other[4], other[5]
      end
      if start == 0 and turn then
        break
      end
    end
    if turn then
      pose[4], pose[5], state.cameraAt = turn, tilt, now
    end
  end
  if speed == 0 and not state.hasMoved then
    state.shownAt = now
  elseif state.runAt and now - state.runAt <= COAST_SECONDS then
    local pace = speed or (state.runPace <= UNREAD_RUN and state.runPace or 0)
    if pace > 0 and state.runPace > TRAIL_PACE then
      local heading = state.runHeading + pose[4] - state.runTurn
      pose[1] = pose[1] + pace * elapsed * cos(heading)
      pose[2] = pose[2] + pace * elapsed * sin(heading)
    end
    state.shownAt = now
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

-- Keeps Blizzard's navigation marker clear.
local function ClearMarker(now)
  if SuperTrackedFrame then
    SuperTrackedFrame:ForceTransparentUntil(now + MARKER_CLEAR_SECONDS)
  end
end

-- Points the navigation at the flight master to read next: the one longest unread of those
-- whose marker will show free, of those on the bottom edge when few are free, and every fourth
-- time of all the rest (to find what a turned camera shows).
local function PointAtNext(now)
  local isCameraFresh = state.hasPose and state.cameraAt
    and now - state.cameraAt <= CAMERA_SECONDS
  local cosTurn, sinTurn, cosTilt, sinTilt, cameraNorth, cameraWest, cameraHeight
  if isCameraFresh then
    cosTurn, sinTurn, cosTilt, sinTilt = cos(pose[4]), sin(pose[4]), cos(pose[5]), sin(pose[5])
    cameraNorth = pose[1] - view.zoom * cosTilt * cosTurn
    cameraWest = pose[2] - view.zoom * cosTilt * sinTurn
    cameraHeight = pose[3] + EYE_HEIGHT - view.zoom * sinTilt
  end
  local free, back, rest, freeAt, backAt, restAt
  local freeCount = 0
  local inset = SCREEN_EDGE + SEEN_MARGIN
  for i = 1, #ANCHORS do
    local isFree, isBehind = false, false
    if (quiet[i] or 0) >= QUIET_TRIES then
      -- Gives no marker: with the rest.
    elseif isCameraFresh then
      local anchor = ANCHORS[i]
      local north, west, up = anchor[2] - cameraNorth, anchor[3] - cameraWest,
        anchor[4] - cameraHeight
      local right = north * sinTurn - west * cosTurn
      local ahead = north * cosTurn * cosTilt + west * sinTurn * cosTilt + up * sinTilt
      if ahead > 1 then
        local above = -north * cosTurn * sinTilt - west * sinTurn * sinTilt + up * cosTilt
        local x = view.width / 2 + view.focal * right / ahead
        local y = SCREEN_HEIGHT / 2 + view.focal * above / ahead
        isFree = x > inset and x < view.width - inset and y > inset and y < SCREEN_HEIGHT - inset
      elseif ahead < 0 and view.backScale then
        local angle = atan2(right, ahead)
        isBehind = abs(angle >= 0 and pi - angle or -pi - angle) < BACK_SPAN - BACK_SPARE
      end
    else
      local reading = readings[i]
      if reading and now - reading.at < SEEN_SECONDS then
        isFree, isBehind = not reading.isBack, reading.isBack
      end
    end
    local at = tried[i] or 0
    if isFree then
      freeCount = freeCount + 1
      if not freeAt or at < freeAt then
        free, freeAt = i, at
      end
    else
      if isBehind and (not backAt or at < backAt) then
        back, backAt = i, at
      end
      if not restAt or at < restAt then
        rest, restAt = i, at
      end
    end
  end
  local turn = (state.turns or 0) + 1
  state.turns = turn
  local nextOne
  -- The bottom edge's get their share only once there was a point: before that they cannot
  -- make one, and reading them again and again would keep the free ones from being found.
  if state.hasPose and back and freeCount <= FEW_FREE and turn % 8 ~= 0
      and not (free and turn % 4 == 2) then
    nextOne = back
  elseif state.hasPose and back and freeCount <= SOME_FREE and turn % 2 == 1 then
    nextOne = back
  elseif free and (turn % 4 ~= 0 or not rest) then
    nextOne = free
  else
    nextOne = rest or free
  end
  state.index, tried[nextOne] = nextOne, now
  C_SuperTrack.SetSuperTrackedMapPin(TAXI_NODE, ANCHORS[nextOne][1])
  ClearMarker(now)
end

-- True while the finder points the navigation at flight masters: the super-tracking changes it
-- makes (one an update) are its own, not the player's.
function InstancePosition:IsRunning()
  return isRunning
end

-- Stops for now: the player's own super-tracking back, everything found forgotten.
function InstancePosition:Stop()
  if not isRunning then
    return
  end
  isRunning = false
  ns.map:UnregisterEvent("PLAYER_LOGOUT")
  RestoreTracking()
  wipe(state)
  wipe(readings)
  wipe(tried)
  wipe(quiet)
  wipe(heights)
end

-- A /reload or logout: the player's own super-tracking back first.
function OnLogout()
  InstancePosition:Stop()
end

-- Writes how the finder does to the debug log, every LOG_SECONDS.
local function Log(now, isFixed, found, markers, backs)
  state.updates = (state.updates or 0) + 1
  state.fixes = (state.fixes or 0) + (isFixed and 1 or 0)
  if now - (state.logAt or 0) < LOG_SECONDS then
    return
  end
  ns:Debug(("Map: instance position %s; %d of %d updates fitted, the last to %s pixels from %d "
    .. "markers (%d on the bottom edge); %d times the game tracked another pin, %d times the "
    .. "marker gave nothing")
    :format(state.shownAt == now
      and ("%.1f north, %.1f west, %.1f high"):format(pose[1], pose[2], pose[3]) or "not found",
      state.fixes, state.updates, found and ("%.2f"):format(found / view.pixel) or "none",
      markers, backs, state.wrongPins or 0, state.noMarkers or 0)
    .. (state.peak and ("; an update took %.1f ms at most"):format(state.peak) or "")
    .. (state.missID and ("; a fit of free markers missed by %.2f pixels, worst flight master "
      .. "%d by %.2f"):format(state.missFit / view.pixel, state.missID,
        state.missBy / view.pixel) or ""))
  state.wrongPins, state.noMarkers, state.peak, state.missID = 0, 0, nil, nil
  state.logAt, state.fixes, state.updates = now, 0, 0
end

-- Reads the marker of the flight master pointed at in the last update, fits the player's point,
-- and points at the next; called every update while the player is in an instance the map has
-- floors for. The seed (north, west, height) is where the search starts before there is a
-- point: the middle of the instance.
function InstancePosition:Update(seedNorth, seedWest, seedHeight)
  local now = GetTime()
  local began = debugprofilestop and debugprofilestop()
  work = 0
  ReadView()
  if not isRunning then
    isRunning = true
    KeepTracking()
    -- A /reload or logout must not leave a flight master tracked.
    ns.map:RegisterEvent("PLAYER_LOGOUT", OnLogout)
    state.updatedAt = now
    PointAtNext(now)
    return
  end
  -- An unreadable speed (combat) counts as moving.
  local speed = GetUnitSpeed and Readable(GetUnitSpeed("player")) or nil
  local isMoving = speed ~= 0
  if isMoving then
    state.stillSince, state.hasMoved = nil, true
  else
    state.stillSince = state.stillSince or now
    state.runNorth, state.runWest = 0, 0
  end
  local elapsed = min(MAX_ELAPSED, now - state.updatedAt)
  state.updatedAt = now
  local index = state.index
  local pinType, pinID = C_SuperTrack.GetSuperTrackedMapPin()
  local x, y, isClamped
  local isOwnPin = Readable(pinID) == ANCHORS[index][1]
  if isOwnPin then
    x, y, isClamped = ReadMarker()
  end
  if state.isResting then
    -- Standing on a point that fits, the marker watched where it was: nothing new to measure.
    -- shortcut: a lift or teleport moves a standing player unseen, so the dot is stale until
    -- their first step or camera turn; time the rest out if that shows.
    local creep = REST_PIXELS * view.pixel
    if not isMoving and x and not isClamped and abs(x - state.restX) <= creep
        and abs(y - state.restY) <= creep then
      state.fixAt, state.shownAt, state.cameraAt = now, now, now
      ClearMarker(now)
      return
    end
    state.isResting = false
  end
  local fresh
  if not isOwnPin then
    -- Not this flight master's marker. When the player or another addon tracked something
    -- meanwhile, that is what is given back when the finder stops; another of the finder's own
    -- flight masters (a switch the game has not made yet), or nothing at all, is not.
    readings[index] = nil
    state.wrongPins = (state.wrongPins or 0) + 1
    if pinType and not IsAnchorPin(pinType, pinID) or not pinType and IsTrackingOther() then
      KeepTracking()
    end
  elseif not x then
    readings[index] = nil
    quiet[index] = (quiet[index] or 0) + 1
    state.noMarkers = (state.noMarkers or 0) + 1
  else
    quiet[index] = 0
    -- On the bottom edge, away from its ends: a flight master behind the camera.
    local isBack = isClamped and view.backScale ~= nil and y <= SCREEN_EDGE + 0.5
      and x > SCREEN_EDGE + BACK_MARGIN and x < view.width - SCREEN_EDGE - BACK_MARGIN
    if isClamped and not isBack then
      readings[index] = nil
    else
      local anchor = ANCHORS[index]
      fresh = readings[index] or {}
      fresh.id, fresh.north, fresh.west, fresh.height = anchor[1], anchor[2], anchor[3], anchor[4]
      fresh.x, fresh.y, fresh.isBack, fresh.at = x, y, isBack, now
      readings[index] = fresh
    end
  end
  local limit = (isMoving and RUN_FIT_PIXELS or FIT_PIXELS) * view.pixel
  local found, markers, backs = FitMarkers(now, speed, isMoving, limit, seedNorth, seedWest,
    seedHeight)
  local isFixed = found ~= nil and found <= limit and IsTaken(now, speed, markers)
  if isFixed then
    TakeFix(now, speed, backs)
  else
    Coast(now, speed, elapsed, fresh, limit)
  end
  if began then
    state.peak = max(state.peak or 0, debugprofilestop() - began)
  end
  Log(now, isFixed, found, markers, backs)
  if isFixed and state.stillSince and now - state.stillSince >= REST_SECONDS and fresh
      and not fresh.isBack then
    -- Rests, still pointing at the flight master just read.
    state.isResting, state.restX, state.restY = true, x, y
    ClearMarker(now)
    return
  end
  PointAtNext(now)
end

-- Returns the player's point (north, west, height) and the way the camera looks (radians
-- anticlockwise from north, as the game tells a facing), or nil when there is none, or none
-- good for longer than HOLD_SECONDS.
function InstancePosition:GetPosition()
  if state.shownAt and GetTime() - state.shownAt <= HOLD_SECONDS then
    return pose[1], pose[2], pose[3], pose[4]
  end
end

-- "/jmap probe": checks the finder against a true position. Out in the world, where the game
-- tells the player's position, it runs the finder for PROBE_SECONDS from a seed off to one side
-- and writes what it found beside the truth.
local PROBE_SECONDS = 10
local PROBE_SEED_YARDS = 300
local probeFrame

if ns.RegisterCommand then
  ns:RegisterCommand("probe", "Check the instance position finder against your true position.",
    function()
      local north, west, height = UnitPosition("player")
      if isRunning or not north then
        ns:Print("The probe works out in the world only, one at a time.")
        return
      end
      probeFrame = probeFrame or CreateFrame("Frame")
      local began = GetTime()
      probeFrame:SetScript("OnUpdate", function()
        InstancePosition:Update(north + PROBE_SEED_YARDS, west - PROBE_SEED_YARDS, height)
        if GetTime() - began < PROBE_SECONDS then
          return
        end
        probeFrame:SetScript("OnUpdate", nil)
        local foundNorth, foundWest, foundHeight = InstancePosition:GetPosition()
        InstancePosition:Stop()
        north, west, height = UnitPosition("player")
        local result = foundNorth
          and ("found %.1f, %.1f, %.1f; true %.1f, %.1f, %.1f; %.1f yards off"):format(
            foundNorth, foundWest, foundHeight, north, west, height,
            GetDistance(foundNorth - north, foundWest - west))
          or "found nothing"
        ns:Debug("Map: probe " .. result)
        ns:Print("Probe: " .. result)
      end)
    end)
end
