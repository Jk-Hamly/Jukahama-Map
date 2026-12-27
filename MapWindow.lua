local addonName, ns = ...

local L = ns.L
local Module = ns.map
local Data, Tiles, Group, Search, Pins = ns.Data, ns.Tiles, ns.Group, ns.Search, ns.Pins
local Legend, Coordinates, Markers, Quests = ns.Legend, ns.Coordinates, ns.Markers, ns.Quests
local Gather, Debug = ns.Gather, ns.DebugPanel
local Places, HandyNotes, RareScanner, AddonDrawer = ns.Places, ns.HandyNotes, ns.RareScanner,
  ns.AddonDrawer
local Instance = ns.Instance

local GetCursorPosition = GetCursorPosition
local GetPlayerFacing = GetPlayerFacing
local GetTime = GetTime
local abs, max, min, atan2, sqrt = math.abs, math.max, math.min, math.atan2, math.sqrt

-- Each wheel notch zooms by a factor, and the zoom glides there at a rate (per second, in the log
-- of the zoom), both settings (ns.GetZoomStep, ns.GetZoomSpeed), until within ZOOM_SNAP of it.
local ZOOM_SNAP = 0.001
-- The instance view (MapInstance.lua) zooms the same way.
ns.ZOOM_SNAP = ZOOM_SNAP
-- Yards of sea the view may show past the world's edges.
local PAN_MARGIN = 2000
-- A place found by search fills this share of the map's width or height.
local PLACE_FILL = 0.8
-- The player arrow and the zone under the cursor update this often (seconds).
local TRACK_INTERVAL = 1 / 30
-- The map's on/off settings, as round buttons below "Center on me"; icon is a Style.Atlases key.
local TOGGLES = {
  { key = "underground", label = L["Underground view"], icon = "CAVES_ICON" },
}

local window, mapFrame, renderer, arrow, arrowRing, seaTexture
-- The frame the player's arrow, its ring and its pulses are on: over the group, and in the
-- player's own instance over the instance view.
local playerOverlay
-- The drawings on the sea (Style.Map.SEA_ART), in its order.
local seaArt = {}
-- The facing the player arrow was last turned to.
local shownFacing
-- The pulses landing on a place picked in the search: the ring, its animation, the place (atlas
-- yards) and how many pulses are left to play.
local placePulse, placePulseAnimation, placePulseX, placePulseY
local placePulsesLeft = 0
-- The white highlight just inside the ring, blue while the pointer is on it; and the minimap's
-- north pointer on the ring, aimed at where the player really is while the arrow is held on the
-- map's edge.
local ringHighlight, ringPointer
-- How far the pointer's middle sits from the ring's (its base on the ring's inner edge).
local pointerDistance = 0
-- The pulse drawn in onto the arrow's ring (while the ring shows, and once as the map opens), and
-- whether it is repeating (else it plays once).
local pulse, pulseAnimation
-- The ring's fades as it appears and goes (hidden once faded out).
local ringFade, ringFadeOut
local isPulseRepeating = false
-- The camera: the atlas point at the view's centre, and the yards per window unit (the zoom).
local camX, camY, yardsPerPixel, targetYardsPerPixel
-- While zooming: the atlas point held under the cursor, and the cursor's offset from the centre.
local zoomX, zoomY, zoomOffsetX, zoomOffsetY
local minYardsPerPixel, maxYardsPerPixel
-- While dragging: the cursor's last screen position. Where the last press began, and how far
-- (pixels) the cursor may move before a press is a drag, not a click.
local isDragging, dragX, dragY
local pressX, pressY = 0, 0
local CLICK_SLOP_PIXELS = 4
local trackElapsed = 0
-- The zone under the cursor at the last update, and its name.
local shownAreaID, shownAreaName
-- Frees the tiles once the map has been closed this long (seconds); reopening cancels it.
local RELEASE_AFTER_CLOSE_SECONDS = 60
local releaseTimer
-- Reopening after the map stayed closed this long (seconds) centres it on the player again.
local RECENTER_AFTER_CLOSE_SECONDS = 10
local closedAt
-- While following ("Center on me"), the camera closes this share of the distance to the player
-- per second, and stops once within FOLLOW_SNAP_PIXELS of them.
local FOLLOW_SPEED = 8
local FOLLOW_SNAP_PIXELS = 0.1
-- The instance view follows the player the same way.
ns.FOLLOW_SPEED, ns.FOLLOW_SNAP_PIXELS = FOLLOW_SPEED, FOLLOW_SNAP_PIXELS
local isFollowing = false
-- True while /jmap debug-map has the debug panel on (this session only).
local isDebugOn = false
local centerButton
-- True from the window showing until its first update finishes opening it (FinishOpening,
-- defined further down).
local isOpening = false
local FinishOpening
-- A spot another module asked the map to show (ShowAtlasPosition), until the camera goes there.
local focusX, focusY, focusYardsPerPixel
-- A flight the camera is on (FlyTo): where it started and ends (atlas yards, yards per pixel), its
-- smooth zooming path (its start r0, nil for a zoom on the spot, and length, the distance and the
-- map's shorter side in pixels; or a slide, panning at one zoom), how long it lasts and has
-- lasted, and what to call on arrival.
local isFlying = false
local flyFromX, flyFromY, flyFromZoom, flyToX, flyToY, flyToZoom
local flyR0, flyLength, flyDistance, flySide, isSliding
local flySeconds, flyElapsed = 0, 0
local flyOnArrive
local ApplyFocus
-- Whether the player was in a cave at the last check (autoUnderground); checked every
-- CAVE_CHECK_INTERVAL seconds while the map is open.
local isInCave = false
-- The cave check's last two answers (the game's indoors flag, MapGen's caves at the player),
-- reported in debug as either changes.
local wasIndoors, wasCaveHere
local CAVE_CHECK_INTERVAL = 0.5
-- Cities under the ground the game does not count as indoors (mounts are allowed there), by
-- their uiMapID: inside them the player is underground all the same. Undercity: the ruins of
-- Lordaeron above it are outdoors, so only the game's map for the player tells them apart.
local UNDERGROUND_CITY_MAPS = {
  [1458] = true,
}
local caveElapsed = 0
-- True while the map shows the instance view (MapInstance.lua) instead of the world map; the
-- map's own controls (search, round buttons) stay over both.
local isInstanceMode = false
-- True when the player went out to the world map from their instance's view (a right-click):
-- the map stays on the world until it opens again or the player enters another instance. And
-- whether the player was in an instance at the last check.
local isWorldChosen, wasInInstance = false, false
-- The dungeon entrance whose map was opened from the world map, and the way back out of the
-- instance view (defined further down).
local browsedEntrance
local ExitInstanceView
local resortElapsed = 0
local UpdateCaveView
local ShowToggleState
-- Seconds the map takes to fade while the player moves (fadeWhileMoving), and the check Blizzard's
-- fader asks before fading: not while the cursor is over the map.
local FADE_SECONDS = 0.5
local fadePredicate

-- Returns the view to draw: caves and mines when switched on (by the underground button, or by
-- itself in a cave); else the surface.
local function GetView()
  return Module.db.underground and "subterranean" or "surface"
end

-- Keeps value within [low, high].
local function Clamp(value, low, high)
  return max(low, min(high, value))
end

-- Keeps the camera over the world, give or take PAN_MARGIN.
local function ClampCamera()
  local bounds = Data.bounds
  camX = Clamp(camX, bounds[1] - PAN_MARGIN, bounds[3] + PAN_MARGIN)
  camY = Clamp(camY, bounds[2] - PAN_MARGIN, bounds[4] + PAN_MARGIN)
end

-- Sizes the player arrow, and the gold ring round it on the map's edge so the ring's inside is
-- playerRingSize percent of the arrow, and the ring's pointer (playerPointerSize percent). Ring,
-- glow and arrow all share one middle.
local function SizeArrow(size)
  arrow:SetSize(size, size)
  local ringSize = size * Module.db.playerRingSize / 100
    / ns.Style.Map.PLAYER_FINDER_INSIDE
  arrowRing:SetSize(ringSize, ringSize)
  local highlightSize = ringSize * ns.Style.Map.PLAYER_FINDER_INSIDE
  ringHighlight:SetSize(highlightSize, highlightSize)
  local metrics = ns.Style.Map
  local pointerScale = ringSize * Module.db.playerPointerSize / 100
  local pointerHeight = pointerScale * metrics.PLAYER_FINDER_POINTER_HEIGHT
  ringPointer:SetSize(pointerScale * metrics.PLAYER_FINDER_POINTER_WIDTH, pointerHeight)
  pointerDistance = highlightSize / 2 + pointerHeight / 2
  pulse:SetSize(ringSize, ringSize)
end

-- Spaces repeating pulses pulseInterval seconds apart, each waiting out the rest of the interval;
-- a single pulse starts at once. Each animation also waits for its own place within the pulse
-- (animation.offset).
local function ApplyPulseInterval()
  local metrics = ns.Style.Map
  local delay = 0
  if isPulseRepeating then
    delay = math.max(0, Module.db.pulseInterval - metrics.PLAYER_PULSE_SECONDS)
  end
  for _, animation in ipairs({ pulseAnimation:GetAnimations() }) do
    animation:SetStartDelay(delay + animation.offset)
  end
end

-- Starts the pulse over: repeating (while the ring shows), or once, at once.
local function StartPulse(isRepeating)
  pulseAnimation:Stop()
  isPulseRepeating = isRepeating
  pulseAnimation:SetLooping(isRepeating and "REPEAT" or "NONE")
  ApplyPulseInterval()
  pulseAnimation:Play()
end

-- Turns the ring's inner highlight blue while the pointer is on the ring, white otherwise.
local function SetRingHovered(isHovered)
  ringHighlight:SetDesaturated(not isHovered)
end

-- The pointer came onto the ring: its highlight turns blue.
local function OnRingEnter()
  SetRingHovered(true)
end

-- The pointer left the ring: its highlight turns white again.
local function OnRingLeave()
  SetRingHovered(false)
end

-- The ring appeared: it pulses, unless the single pulse of the opening is still playing (which
-- hands over as it ends). Its highlight starts white: a ring that went while hovered never saw
-- the pointer leave.
local function OnRingShown()
  SetRingHovered(arrowRing:IsMouseOver())
  if isPulseRepeating or not pulseAnimation:IsPlaying() then
    StartPulse(true)
  end
end

-- The ring went: its repeating pulses stop; a single pulse plays out.
local function OnRingHidden()
  if isPulseRepeating then
    pulseAnimation:Stop()
  end
end

-- The single pulse ended: the ring, if it shows, carries on pulsing.
local function OnSinglePulseFinished()
  if arrowRing:IsShown() then
    StartPulse(true)
  end
end

-- Returns the share of a pulse after which its fade-out starts: when its shrink (from
-- PLAYER_PULSE_START_SCALE to the ring's size, easing out) brings its inside to
-- PLAYER_PULSE_END_GAP of the ring's width beyond the ring's edge, just before it reaches it.
local function GetPulseFadeStart()
  local metrics = ns.Style.Map
  local startScale = metrics.PLAYER_PULSE_START_SCALE
  local touchScale = (1 + metrics.PLAYER_PULSE_END_GAP) / metrics.PLAYER_FINDER_INSIDE
  local progress = (startScale - touchScale) / (startScale - 1)
  -- UNVERIFIED: that "OUT" smoothing eases quadratically (progress = 1 - (1 - t)^2); check the
  -- fade starts as the pulse nears the ring.
  return 1 - math.sqrt(1 - progress)
end

-- Creates the pulse on layer (the arrow's): a copy of the arrow's ring that shrinks onto it,
-- fading in, and fades out from just before it reaches the ring, gone as it settles onto it. It
-- is not part of the ring, so it can play once without it.
local function CreatePulse(layer)
  local metrics = ns.Style.Map
  pulse = layer:CreateTexture(nil, "ARTWORK")
  pulse:SetTexture(ns.Style.Textures.MINIMAP_FRAME)
  pulse:SetTexCoord(unpack(metrics.PLAYER_FINDER_TEXCOORD))
  pulse:SetPoint("CENTER", arrow)
  -- Unseen between pulses: the animation shows it while it plays.
  pulse:SetAlpha(0)
  pulseAnimation = pulse:CreateAnimationGroup()
  pulseAnimation:SetScript("OnFinished", OnSinglePulseFinished)
  local seconds = metrics.PLAYER_PULSE_SECONDS
  local fadeOutSeconds = seconds * (1 - GetPulseFadeStart())
  local shrink = pulseAnimation:CreateAnimation("Scale")
  shrink:SetScaleFrom(metrics.PLAYER_PULSE_START_SCALE, metrics.PLAYER_PULSE_START_SCALE)
  shrink:SetScaleTo(1, 1)
  shrink:SetDuration(seconds)
  shrink:SetSmoothing("OUT")
  shrink.offset = 0
  local fadeIn = pulseAnimation:CreateAnimation("Alpha")
  fadeIn:SetFromAlpha(0)
  fadeIn:SetToAlpha(1)
  fadeIn:SetDuration(seconds - fadeOutSeconds)
  fadeIn.offset = 0
  -- Ends fully clear, so the ring is never seen at its starting size as the pulse starts over.
  local fadeOut = pulseAnimation:CreateAnimation("Alpha")
  fadeOut:SetFromAlpha(1)
  fadeOut:SetToAlpha(0)
  fadeOut:SetDuration(fadeOutSeconds)
  fadeOut.offset = seconds - fadeOutSeconds
  arrowRing:SetScript("OnShow", OnRingShown)
  arrowRing:SetScript("OnHide", OnRingHidden)
end

-- Places the player arrow (on the edge when off the map on show), or hides it where the player
-- has no position on this map. The ring shows on the edge, and wherever the map is zoomed out so
-- far that the arrow is easily missed. In the instance view it is the same arrow, placed where
-- the view has the player (MapInstance.lua), pointing the way the camera looks.
local function UpdateArrow()
  local dx, dy, facing, isFarOut
  if isInstanceMode then
    dx, dy, facing, isFarOut = Instance:GetPlayerPlace()
  else
    local playerX, playerY = Data:GetUnitPosition("player")
    facing = GetPlayerFacing()
    if playerX and facing then
      dx, dy = (playerX - camX) / yardsPerPixel, (playerY - camY) / yardsPerPixel
      isFarOut = yardsPerPixel > ns.Style.Map.PLAYER_RING_MIN_YARDS_PER_PIXEL
    end
  end
  if not dx then
    arrow:Hide()
    arrowRing:Hide()
    pulse:Hide()
    return
  end
  pulse:Show()
  local width, height = mapFrame:GetSize()
  local isOnEdge = Group:PlaceUnitIcon(arrow, dx, dy, width, height)
  -- On the edge the arrow sits on the line from the map's middle to the player, so the pointer
  -- aims along it. Its art points up (north); a rotation turns it anticlockwise, and the map's
  -- y grows downwards.
  ringPointer:SetShown(isOnEdge)
  if isOnEdge then
    -- Round the ring to the player's side, turned to point out.
    local length = sqrt(dx * dx + dy * dy)
    ringPointer:SetPoint("CENTER", arrowRing, "CENTER", dx / length * pointerDistance,
      -dy / length * pointerDistance)
    ringPointer:SetRotation(atan2(-dx, -dy))
  end
  if isOnEdge or isFarOut then
    if not arrowRing:IsShown() or ringFadeOut:IsPlaying() then
      -- Appearing, or wanted back while fading out: fades in.
      ringFadeOut:Stop()
      arrowRing:Show()
      ringFade:Restart()
    end
  elseif arrowRing:IsShown() and not ringFadeOut:IsPlaying() then
    ringFade:Stop()
    ringFadeOut:Restart()
  end
  shownFacing = facing
  arrow:SetRotation(facing)
end

-- Turns the player arrow to the player's facing, when it changed: every frame while the map shows,
-- so it turns as smoothly as the game runs.
local function TurnArrow()
  local facing = GetPlayerFacing()
  if facing and facing ~= shownFacing and arrow:IsShown() then
    shownFacing = facing
    arrow:SetRotation(facing)
  end
end

-- Places the player arrow and the group members for the current camera.
local function UpdateUnits()
  UpdateArrow()
  local width, height = mapFrame:GetSize()
  Group:Update(camX, camY, yardsPerPixel, width, height)
end

-- Keeps the search's pulses on their place as the map pans and zooms.
local function PlacePlacePulse()
  if placePulsesLeft == 0 then
    return
  end
  local width, height = mapFrame:GetSize()
  placePulse:SetPoint("CENTER", mapFrame, "TOPLEFT",
    width / 2 + (placePulseX - camX) / yardsPerPixel,
    -(height / 2 + (placePulseY - camY) / yardsPerPixel))
end

-- One pulse landed on the searched place: the next one starts, until all have played.
local function OnPlacePulseFinished()
  placePulsesLeft = placePulsesLeft - 1
  if placePulsesLeft > 0 then
    placePulseAnimation:Play()
  end
end

-- Stops the search's pulses (the map closed, or another place was picked).
local function StopPlacePulses()
  placePulsesLeft = 0
  placePulseAnimation:Stop()
  placePulse:SetAlpha(0)
end

-- Creates the search's pulse on layer (the group's): the player ring's art, shrinking onto its
-- place and fading out as it lands. Unseen until a place is picked.
local function CreatePlacePulse(layer)
  local metrics = ns.Style.Map
  placePulse = layer:CreateTexture(nil, "ARTWORK")
  placePulse:SetTexture(ns.Style.Textures.MINIMAP_FRAME)
  placePulse:SetTexCoord(unpack(metrics.PLAYER_FINDER_TEXCOORD))
  placePulse:SetSize(metrics.PLACE_PULSE_SIZE, metrics.PLACE_PULSE_SIZE)
  placePulse:SetAlpha(0)
  placePulseAnimation = placePulse:CreateAnimationGroup()
  placePulseAnimation:SetScript("OnFinished", OnPlacePulseFinished)
  local seconds = metrics.PLAYER_PULSE_SECONDS
  local fadeOutSeconds = seconds * metrics.PLACE_PULSE_FADE_OUT
  local shrink = placePulseAnimation:CreateAnimation("Scale")
  shrink:SetScaleFrom(metrics.PLAYER_PULSE_START_SCALE, metrics.PLAYER_PULSE_START_SCALE)
  shrink:SetScaleTo(1, 1)
  shrink:SetDuration(seconds)
  shrink:SetSmoothing("OUT")
  local fadeIn = placePulseAnimation:CreateAnimation("Alpha")
  fadeIn:SetFromAlpha(0)
  fadeIn:SetToAlpha(1)
  fadeIn:SetDuration(seconds - fadeOutSeconds)
  local fadeOut = placePulseAnimation:CreateAnimation("Alpha")
  fadeOut:SetFromAlpha(1)
  fadeOut:SetToAlpha(0)
  fadeOut:SetDuration(fadeOutSeconds)
  fadeOut:SetStartDelay(seconds - fadeOutSeconds)
end

-- Redraws the tiles, gathering nodes, HandyNotes' and RareScanner's icons, the townsfolk and
-- dungeons, the game's places, other addons' icons, the arrow and the group for the current
-- camera. The layers share one frame budget, tiles first, the icons with a share of their own
-- after them; what does not fit carries on next frame. isOpening keeps to the opening's smaller
-- budget (Style.Map.OPENING_BUDGET_MS), as the first update must stay quick.
local function Redraw(isOpening)
  ClampCamera()
  local metrics = ns.Style.Map
  local width, height = mapFrame:GetSize()
  local deadline = debugprofilestop()
    + (isOpening and metrics.OPENING_BUDGET_MS or metrics.FRAME_BUDGET_MS)
  Tiles:Draw(renderer, camX, camY, yardsPerPixel, GetView(), width, height, deadline)
  local showsSeaArt = Module.db.showSeaArt
  for index, art in ipairs(metrics.SEA_ART) do
    local texture = seaArt[index]
    texture:SetShown(showsSeaArt)
    texture:SetSize(art[4] / yardsPerPixel, art[4] / yardsPerPixel)
    texture:SetPoint("CENTER", mapFrame, "TOPLEFT", width / 2 + (art[2] - camX) / yardsPerPixel,
      -(height / 2 + (art[3] - camY) / yardsPerPixel))
  end
  if not isOpening then
    -- The icons' own share, however long the tiles took (Style.Map.POINT_BUDGET_MS).
    deadline = max(deadline, debugprofilestop() + metrics.POINT_BUDGET_MS)
  end
  Gather:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  HandyNotes:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  RareScanner:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  ns.Wuber:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  Places:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  Legend:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  Markers:Draw(camX, camY, yardsPerPixel, width, height)
  Quests:Draw(camX, camY, yardsPerPixel, width, height)
  Pins:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  ns.QuestiePaths:Draw(camX, camY, yardsPerPixel, width, height)
  UpdateUnits()
  PlacePlacePulse()
  Debug:Update(yardsPerPixel, Tiles:GetDrawnLevel(renderer))
end

-- Darkens the water behind the tiles by the map's brightness setting, and in the cave view by as
-- much as MapGen darkens its surface tiles there, so places without a surface tile (the open sea)
-- match the rest.
local function UpdateSeaDim()
  local dim = Module.db.brightness / 100
  if GetView() == "subterranean" then
    for _, step in ipairs(Data.maps[1].views.subterranean) do
      if step.layer == "surface" then
        dim = dim * (step.dim or 1)
      end
    end
  end
  seaTexture:SetVertexColor(dim, dim, dim)
  for _, texture in ipairs(seaArt) do
    texture:SetVertexColor(dim, dim, dim)
  end
end

-- Shows caves out to the zoom the cave distance setting allows (caveZoomPercent).
local function ApplyCaveZoom()
  Tiles:SetCaveLimit(renderer, ns.Style.Map.CAVE_MAX_YARDS_PER_PIXEL
    * Module.db.caveZoomPercent / 100)
end

-- Draws the map's art (tiles, sea, dungeon floor maps) at the brightness setting.
local function ApplyBrightness()
  local brightness = Module.db.brightness / 100
  Tiles:SetBrightness(renderer, brightness)
  Instance:SetBrightness(brightness)
  UpdateSeaDim()
  Tiles:SetView(renderer, GetView())
end

-- Redraws the map for a new view: the surface kept and dimmed for it, the caves added or dropped,
-- and the water darkened to match.
local function ShowView()
  UpdateSeaDim()
  Tiles:SetView(renderer, GetView())
  Redraw()
end

-- Switches to the cave view as the map opens with the player in a cave, or as they go into one,
-- and to the surface as it opens with them outside, or as they leave (autoUnderground): in a cave
-- is indoors (or in a city under the ground), where MapGen's cave layer has caves. In between,
-- the underground button switches the view at will. force: decide now, as if it just changed;
-- isFinishing: the opening redraws everything next, so only the view's tiles change here.
function UpdateCaveView(force, isFinishing)
  local inCave = false
  if Module.db.autoUnderground then
    local uiMapID = C_Map.GetBestMapForUnit("player")
    local isIndoors = IsIndoors() or UNDERGROUND_CITY_MAPS[uiMapID] == true
    local playerX, playerY = Data:GetUnitPosition("player")
    local isCaveHere = playerX ~= nil and Data:IsCaveAt(playerX, playerY)
    inCave = isIndoors and isCaveHere
    -- Says which half decided, as either changes, so a cave the switch misses can be told apart.
    if isIndoors ~= wasIndoors or isCaveHere ~= wasCaveHere then
      wasIndoors, wasCaveHere = isIndoors, isCaveHere
      ns:Debug(("Map: cave check: indoors %s, cave here %s, map %s"):format(
        tostring(isIndoors), tostring(isCaveHere), tostring(uiMapID)))
    end
  end
  if not Module.db.autoUnderground or inCave == isInCave and not force then
    return
  end
  isInCave = inCave
  if Module.db.underground == inCave then
    return
  end
  Module.db.underground = inCave
  ShowToggleState(window.toggles.underground, inCave)
  if isFinishing then
    UpdateSeaDim()
    Tiles:SetView(renderer, GetView())
  else
    ShowView()
  end
end

-- Returns the cursor's offset from the map's centre, in window units.
local function GetCursorOffset()
  local x, y = GetCursorPosition()
  local scale = mapFrame:GetEffectiveScale()
  local width, height = mapFrame:GetSize()
  return x / scale - mapFrame:GetLeft() - width / 2, mapFrame:GetTop() - y / scale - height / 2
end

-- Shows the zone under the cursor and the player's and cursor's coordinates at the bottom
-- left.
local function UpdateHoverInfo()
  local cursorX, cursorY, areaID, map
  if mapFrame:IsMouseOver() then
    local offsetX, offsetY = GetCursorOffset()
    cursorX, cursorY = camX + offsetX * yardsPerPixel, camY + offsetY * yardsPerPixel
    areaID, map = Data:GetAreaAt(cursorX, cursorY)
  end
  -- Only a new zone builds a new name.
  if areaID ~= shownAreaID then
    shownAreaID = areaID
    shownAreaName = areaID and Data:GetAreaName(map, areaID, L["%s, %s"], true) or nil
  end
  Coordinates:Update(cursorX, cursorY, shownAreaName)
  ns.QuestiePaths:Hover(cursorX, cursorY, yardsPerPixel)
end

-- Names a round button in a tooltip on its left, with a toggle's state ("Center on me: On");
-- the icons carry no text.
local function ShowRoundButtonTooltip(button)
  ns.SetTooltipOwner(button)
  if button.isOn == nil then
    GameTooltip:SetText(button.label)
  else
    GameTooltip:SetText(L["%s: %s"]:format(button.label, button.isOn and L["On"] or L["Off"]))
  end
  GameTooltip:Show()
end

-- Shows a toggle button's state: its icon in full colour when on, greyed and dimmed when off.
function ShowToggleState(button, isOn)
  local brightness = isOn and 1 or ns.Style.Map.OFF_ICON_BRIGHTNESS
  button.icon:SetDesaturated(not isOn)
  button.icon:SetVertexColor(brightness, brightness, brightness)
  button.isOn = isOn
  if GameTooltip:IsOwned(button) then
    ShowRoundButtonTooltip(button)
  end
end

-- Starts or stops keeping the player in the middle of the map; "Center on me" shows which.
local function SetFollowing(isOn)
  isFollowing = isOn
  -- Following takes the camera: any flight ends where it is.
  if isOn then
    isFlying = false
  end
  -- The instance view keeps its own player in the middle the same way.
  Instance:SetFollowing(isOn)
  if centerButton then
    ShowToggleState(centerButton, isOn)
  end
end

-- While following, glides the camera towards the player; true when it moved.
local function FollowPlayer(elapsed)
  local playerX, playerY = Data:GetUnitPosition("player")
  if not playerX then
    return false
  end
  local dx, dy = playerX - camX, playerY - camY
  -- Close enough: standing still redraws nothing.
  local snap = FOLLOW_SNAP_PIXELS * yardsPerPixel
  if abs(dx) <= snap and abs(dy) <= snap then
    return false
  end
  local step = min(1, elapsed * FOLLOW_SPEED)
  camX, camY = camX + dx * step, camY + dy * step
  return true
end

-- Returns smoothstep of value's share of the way from from to from + length (0 before, 1 after).
local function Ease(value, from, length)
  local t = min(1, max(0, (value - from) / length))
  return t * t * (3 - 2 * t)
end

-- Returns the inverse hyperbolic sine of value, without losing precision far from 0.
local function Asinh(value)
  local size = math.log(abs(value) + sqrt(value * value + 1))
  return value < 0 and -size or size
end

-- Takes the camera to x, y (atlas yards) at zoom (yards per pixel) as the travelStyle setting
-- asks: a snap there; a slide, panning at the zoom it is at (zoom left out); or a flight along van
-- Wijk and Nuij's smooth zooming path, one sweep out, across and in, as far out as the distance
-- asks, its speed even to the eye. onArrive (optional) is called once there. A drag, the wheel or
-- following the player ends it where it is.
local function FlyTo(x, y, zoom, onArrive)
  local metrics = ns.Style.Map
  local travelStyle = Module.db.travelStyle
  SetFollowing(false)
  isSliding = travelStyle == "slide"
  if isSliding then
    zoom = yardsPerPixel
  end
  zoom = Clamp(zoom, minYardsPerPixel, maxYardsPerPixel)
  local width, height = mapFrame:GetSize()
  flySide = min(width, height)
  local rho = metrics.FLY_CURVATURE
  local rho2 = rho * rho
  -- The view's size in yards at each end.
  local w0, w1 = yardsPerPixel * flySide, zoom * flySide
  flyDistance = sqrt((x - camX) ^ 2 + (y - camY) ^ 2)
  if isSliding then
    -- Panning alone, its length is the distance in views.
    flyLength = flyDistance / w0
  elseif travelStyle == "snap" or flyDistance < yardsPerPixel then
    -- Less than a pixel away (or a snap): a zoom on the spot.
    flyR0 = nil
    flyLength = math.log(w1 / w0) / rho
  else
    local spread = w1 * w1 - w0 * w0
    local reach = rho2 * rho2 * flyDistance * flyDistance
    flyR0 = -Asinh((spread + reach) / (2 * w0 * rho2 * flyDistance))
    flyLength = (-Asinh((spread - reach) / (2 * w1 * rho2 * flyDistance)) - flyR0) / rho
  end
  flySeconds = Clamp(abs(flyLength) * metrics.FLY_SECONDS_PER_LENGTH, metrics.FLY_MIN_SECONDS,
    metrics.FLY_MAX_SECONDS) * 100 / Module.db.travelSpeed
  if travelStyle == "snap" then
    -- Arrives on the next frame.
    flySeconds = 0
  end
  flyFromX, flyFromY, flyFromZoom = camX, camY, yardsPerPixel
  flyToX, flyToY, flyToZoom = x, y, zoom
  flyElapsed, flyOnArrive, isFlying = 0, onArrive, true
  targetYardsPerPixel = yardsPerPixel
end

-- Moves the camera a frame further along its flight; true when it moved.
local function StepFlight(elapsed)
  local metrics = ns.Style.Map
  flyElapsed = flyElapsed + elapsed
  local t = flySeconds > 0 and min(1, flyElapsed / flySeconds) or 1
  local rho = metrics.FLY_CURVATURE
  local s = Ease(t, 0, 1) * flyLength
  local across
  if isSliding then
    across = Ease(t, 0, 1)
  elseif flyR0 then
    local r0 = math.exp(flyR0)
    local coshR0, sinhR0 = (r0 + 1 / r0) / 2, (r0 - 1 / r0) / 2
    local r = math.exp(rho * s + flyR0)
    local coshR = (r + 1 / r) / 2
    across = flyFromZoom * flySide / (rho * rho * flyDistance)
      * (coshR0 * (r - 1 / r) / (r + 1 / r) - sinhR0)
    yardsPerPixel = flyFromZoom * coshR0 / coshR
  else
    across = 1
    yardsPerPixel = flyFromZoom * math.exp(rho * s)
  end
  yardsPerPixel = Clamp(yardsPerPixel, minYardsPerPixel, maxYardsPerPixel)
  camX = flyFromX + (flyToX - flyFromX) * across
  camY = flyFromY + (flyToY - flyFromY) * across
  targetYardsPerPixel = yardsPerPixel
  if t >= 1 then
    isFlying = false
    camX, camY = flyToX, flyToY
    yardsPerPixel, targetYardsPerPixel = flyToZoom, flyToZoom
    zoomX, zoomY, zoomOffsetX, zoomOffsetY = camX, camY, 0, 0
    local onArrive = flyOnArrive
    flyOnArrive = nil
    if onArrive then
      onArrive()
    end
  end
  return true
end

-- Switches between the world map and the instance view (in a dungeon or raid with a floor map):
-- shows one and hides the other, closing anything left open over them. The map's controls stay,
-- so the view changes and nothing else does.
local function SetInstanceMode(isOn)
  if isOn == isInstanceMode then
    return
  end
  isInstanceMode = isOn
  ns.Style:ClosePopupsIn(mapFrame)
  local levels = ns.Style.Map.FRAME_LEVELS
  playerOverlay:SetFrameLevel(mapFrame:GetFrameLevel()
    + (isOn and levels.INSTANCE_PLAYER or levels.PLAYER_ARROW))
  if isOn then
    Instance:Show()
    UpdateArrow()
  else
    Instance:Hide()
    Redraw()
  end
end

-- Pans with a drag, glides the zoom, follows the player, and keeps the arrow and zone name
-- current. In the instance view, pans and zooms it, and goes back to the world map as the player
-- leaves the instance.
local function OnMapUpdate(_, elapsed)
  if isOpening then
    isOpening = false
    FinishOpening()
  end
  caveElapsed = caveElapsed + elapsed
  if isInstanceMode then
    Instance:Update(elapsed)
    -- The arrow glides with every update there.
    UpdateArrow()
    if caveElapsed >= CAVE_CHECK_INTERVAL then
      caveElapsed = 0
      if Instance:IsBrowsing() then
        -- A dungeon opened from the world map stays until a right-click.
        wasInInstance = Instance:IsAvailable()
      elseif not Instance:IsAvailable() then
        -- The player left their instance: back on the world map.
        wasInInstance = false
        SetInstanceMode(false)
      end
    end
    return
  end
  local isMoved = false
  if isFlying then
    isMoved = StepFlight(elapsed)
  elseif isDragging then
    local x, y = GetCursorPosition()
    if x ~= dragX or y ~= dragY then
      local scale = mapFrame:GetEffectiveScale()
      -- Screen y grows up; atlas y grows south.
      camX = camX - (x - dragX) / scale * yardsPerPixel
      camY = camY + (y - dragY) / scale * yardsPerPixel
      dragX, dragY = x, y
      isMoved = true
    end
  elseif yardsPerPixel ~= targetYardsPerPixel then
    local step = min(1, elapsed * ns.GetZoomSpeed())
    yardsPerPixel = yardsPerPixel * (targetYardsPerPixel / yardsPerPixel) ^ step
    if abs(yardsPerPixel / targetYardsPerPixel - 1) < ZOOM_SNAP then
      yardsPerPixel = targetYardsPerPixel
    end
    -- While following, the zoom keeps the player in the middle instead of the cursor's point.
    if not isFollowing then
      camX = zoomX - zoomOffsetX * yardsPerPixel
      camY = zoomY - zoomOffsetY * yardsPerPixel
    end
    isMoved = true
  end
  if isFollowing and not isDragging and FollowPlayer(elapsed) then
    isMoved = true
  end
  if isMoved or Tiles:IsPending(renderer) or Pins:IsPending() or Legend:IsPending()
      or Gather:IsPending() or Places:IsPending() or HandyNotes:IsPending()
      or RareScanner:IsPending() or ns.Wuber:IsPending() or ns.QuestiePaths:IsPending() then
    Redraw()
  end
  -- The arrow turns every frame, at the game's frame rate; its place follows at TRACK_INTERVAL.
  TurnArrow()
  trackElapsed = trackElapsed + elapsed
  if trackElapsed >= TRACK_INTERVAL then
    trackElapsed = 0
    if not isMoved then
      UpdateUnits()
    end
    UpdateHoverInfo()
    Group:UpdateTooltip(mapFrame)
  end
  if caveElapsed >= CAVE_CHECK_INTERVAL then
    caveElapsed = 0
    UpdateCaveView()
    -- Into a dungeon or raid with the map open: its instance view, unless the player went out to
    -- the world map from it (until they enter another).
    local isInInstance = Instance:IsAvailable()
    if isInInstance and not wasInInstance then
      isWorldChosen = false
    end
    wasInInstance = isInInstance
    if isInInstance and not isWorldChosen then
      SetInstanceMode(true)
    end
  end
  -- The search's suggestions stay sorted nearest first as the player moves.
  resortElapsed = resortElapsed + elapsed
  if resortElapsed >= ns.Style.Map.SEARCH_RESORT_SECONDS then
    resortElapsed = 0
    Search:Resort()
  end
end

-- Starts a zoom step towards or away from the point under the cursor.
local function OnMapWheel(_, delta)
  isFlying = false
  local zoomStep = ns.GetZoomStep()
  local factor = delta > 0 and 1 / zoomStep or zoomStep
  targetYardsPerPixel = Clamp(targetYardsPerPixel * factor, minYardsPerPixel, maxYardsPerPixel)
  zoomOffsetX, zoomOffsetY = GetCursorOffset()
  zoomX = camX + zoomOffsetX * yardsPerPixel
  zoomY = camY + zoomOffsetY * yardsPerPixel
end

-- Starts a pan; a drag ends any zoom glide where it is, and stops following the player. A
-- Shift-click drops a pin instead, and a Ctrl-click sets the game's waypoint there (as on
-- Blizzard's map).
local function OnMapMouseDown(_, button)
  pressX, pressY = GetCursorPosition()
  if button == "LeftButton" and (IsShiftKeyDown() or IsControlKeyDown()) then
    local offsetX, offsetY = GetCursorOffset()
    local x, y = camX + offsetX * yardsPerPixel, camY + offsetY * yardsPerPixel
    if IsShiftKeyDown() then
      Markers:AddPinAt(x, y)
    else
      Markers:SetWaypointAt(x, y)
    end
  elseif button == "LeftButton" then
    SetFollowing(false)
    isFlying = false
    isDragging = true
    dragX, dragY = GetCursorPosition()
    targetYardsPerPixel = yardsPerPixel
  end
end

-- True when the cursor is within the player ring's circle round the arrow (ring or not).
local function IsCursorOnPlayer()
  if not arrow:IsShown() then
    return false
  end
  local centerX, centerY = arrow:GetCenter()
  if not centerX then
    return false
  end
  local x, y = GetCursorPosition()
  local scale = arrow:GetEffectiveScale()
  local radius = arrowRing:GetWidth() / 2
  local dx, dy = x / scale - centerX, y / scale - centerY
  return dx * dx + dy * dy <= radius * radius
end

-- Ends a pan. A plain click (no drag) round the player arrow, inside the circle its ring would
-- fill, centres the map on the player and keeps following them, like clicking the ring; the
-- circle shows nothing (CLAUDE.md section 6 exception).
local function OnMapMouseUp(_, button)
  if button ~= "LeftButton" then
    return
  end
  isDragging = false
  -- A wheel turned during the drag glides from where the drag left the map, not from before it.
  if yardsPerPixel ~= targetYardsPerPixel then
    zoomX = camX + zoomOffsetX * yardsPerPixel
    zoomY = camY + zoomOffsetY * yardsPerPixel
  end
  local x, y = GetCursorPosition()
  local slop = CLICK_SLOP_PIXELS * mapFrame:GetEffectiveScale()
  if not IsShiftKeyDown() and not IsControlKeyDown()
      and abs(x - pressX) <= slop and abs(y - pressY) <= slop
      and IsCursorOnPlayer() then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    SetFollowing(true)
  end
end

-- Lets the zoom go out until the whole world fits the map, and redraws for the new size.
local function OnMapSizeChanged()
  local width, height = mapFrame:GetSize()
  if width <= 0 or height <= 0 then
    return
  end
  local bounds = Data.bounds
  maxYardsPerPixel = max((bounds[3] - bounds[1]) / width, (bounds[4] - bounds[2]) / height)
  if yardsPerPixel then
    yardsPerPixel = Clamp(yardsPerPixel, minYardsPerPixel, maxYardsPerPixel)
    targetYardsPerPixel = Clamp(targetYardsPerPixel, minYardsPerPixel, maxYardsPerPixel)
    Redraw()
  end
end

-- Moves the camera onto the player; false where the map has no position for them.
local function MoveToPlayer()
  local playerX, playerY = Data:GetUnitPosition("player")
  if not playerX then
    ns:Debug("Map: no player position here (instances are not on this map)")
    return false
  end
  camX, camY = playerX, playerY
  targetYardsPerPixel = yardsPerPixel
  return true
end

-- Flies the view to a place found by search (or a port's destination), zoomed until the place
-- fits; a townsfolk or dungeon found shows whatever the legend says. onArrive (optional) is
-- called once there.
local function ShowPlace(place, onArrive)
  if place.node then
    Places:Focus(place.node)
  end
  local width, height = mapFrame:GetSize()
  FlyTo(place.x, place.y, max(place.width / width, place.height / height) / PLACE_FILL,
    onArrive)
end

-- Leaves the instance view for the world map, which then stays while in the instance (a search
-- or another module asked for a spot on the world map).
local function LeaveInstanceView()
  if isInstanceMode then
    isWorldChosen = Instance:IsAvailable()
    browsedEntrance = nil
    SetInstanceMode(false)
  end
end

-- A place picked in the search (Enter or a click): shows it, and lands placePulseCount pulses on
-- it so the eye finds it.
local function ShowSearchedPlace(place)
  -- Found from the instance view: out to the world map.
  LeaveInstanceView()
  StopPlacePulses()
  placePulseX, placePulseY = place.x, place.y
  placePulsesLeft = Module.db.placePulseCount
  -- The pulses land once the map is there.
  ShowPlace(place, function()
    if placePulsesLeft > 0 then
      placePulseAnimation:Play()
    end
  end)
end

-- "Center on me": starts following the player (the camera glides there and keeps them in the
-- middle), or stops.
local function OnCenterClick()
  SetFollowing(not isFollowing)
end

-- A click on the player arrow's ring, shown while the player is off the map on show: follows the
-- player, as "Center on me" does, so the camera glides there.
local function OnArrowRingClick()
  C_Sound.PlaySound(ns.Style.ClickSounds.ON)
  SetFollowing(true)
end

-- Lets Blizzard's fader, the one its world map uses, fade the map while the player moves
-- (fadeWhileMoving), or stops it and restores full opacity.
local function ApplyFade()
  local db = Module.db
  if db.fadeWhileMoving and window:IsShown() then
    PlayerMovementFrameFader.AddDeferredFrame(window, db.fadeOpacity / 100, 1, FADE_SECONDS,
      fadePredicate)
  else
    PlayerMovementFrameFader.RemoveFrame(window)
  end
end

-- Flies the camera to the spot ShowAtlasPosition asked for, at its zoom, on the world map.
function ApplyFocus()
  if not focusX then
    return
  end
  LeaveInstanceView()
  FlyTo(focusX, focusY, focusYardsPerPixel)
  focusX = nil
end

-- Returns the zoom (yards per pixel) the map takes on its first opening, from openZoom.
local function GetOpenZoom()
  for _, zoom in ipairs(ns.Style.Map.OPEN_ZOOMS) do
    if zoom.key == Module.db.openZoom then
      return zoom.yardsPerPixel or Data.maps[1].levels[zoom.level].ypp
    end
  end
  return Data.maps[1].levels[1].ypp
end

-- Fills in what lies over the map, on the frame after it opened (FinishOpening): the group, pins,
-- other addons' icons and buttons, markers and quests, and a quest log window open as the map
-- opened, which moves beside the map (its panel) and closes.
local isOverlayQueued = false
local function FinishOpeningOverlays()
  isOverlayQueued = false
  if not window:IsShown() or isOpening then
    return
  end
  local start = debugprofilestop()
  Group.UpdateRoster()
  Pins:Refresh()
  HandyNotes:Refresh()
  AddonDrawer:Borrow()
  Markers:SetActive(true)
  Quests:SetActive(true)
  -- Other addons' icons appear now, not in the opening: see Pins:SetShown.
  Pins:SetShown(true)
  local questLog = ns.questLog
  if questLog.db.dockBesideMap and questLog.window and questLog.window:IsShown() then
    questLog:OpenMapPanel(Module)
  end
  ns:Debug(("Map: filled in its overlays on the next frame in %.1f ms"):format(
    debugprofilestop() - start))
end

-- Finishes opening the map on its first update. The first opening shows the player close up,
-- or the whole world. Later ones keep the last view, unless the map stayed closed longer than
-- RECENTER_AFTER_CLOSE_SECONDS: then it opens on the player at the same zoom. With followOnOpen,
-- every opening centres on the player and follows them.
function FinishOpening()
  local start = debugprofilestop()
  -- The camera first: every later update draws from it.
  if not yardsPerPixel then
    OnMapSizeChanged()
    local bounds = Data.bounds
    camX, camY = (bounds[1] + bounds[3]) / 2, (bounds[2] + bounds[4]) / 2
    yardsPerPixel = GetOpenZoom()
    targetYardsPerPixel = yardsPerPixel
    if not MoveToPlayer() then
      yardsPerPixel, targetYardsPerPixel = maxYardsPerPixel, maxYardsPerPixel
    end
  elseif closedAt and GetTime() - closedAt > RECENTER_AFTER_CLOSE_SECONDS then
    MoveToPlayer()
  end
  -- One pulse as the map opens, to show where the player is; a ring still showing from the last
  -- opening fades in again with the map.
  StartPulse(false)
  if arrowRing:IsShown() then
    ringFade:Restart()
  end
  ApplyFade()
  -- In an instance there is no world spot to move to: its view follows the player found there.
  if Module.db.followOnOpen and (MoveToPlayer() or Instance:IsAvailable()) then
    SetFollowing(true)
  end
  -- In a dungeon or raid the map opens on its instance view, unless another module asked for a
  -- spot (ShowAtlasPosition): that wins over all of these, on the world map.
  local isInInstance = Instance:IsAvailable()
  local hasFocus = focusX ~= nil
  ApplyFocus()
  isWorldChosen, wasInInstance = isInInstance and hasFocus, isInInstance
  if isInInstance and not hasFocus then
    -- Switching to the instance view shows it; already on it, it shows again for this instance.
    if isInstanceMode then
      -- A dungeon opened from the world map before the window closed is not this instance.
      if Instance:IsBrowsing() then
        Instance:Hide()
        browsedEntrance = nil
      end
      Instance:Show()
    else
      SetInstanceMode(true)
    end
  else
    SetInstanceMode(false)
    -- After the camera exists: the view is the one where the player is now.
    UpdateCaveView(true, true)
    -- Within the opening's budget; the rest fills in over the next frames (IsPending).
    Redraw(true)
  end
  ns:Debug(("Map: finished opening on its first update in %.1f ms"):format(
    debugprofilestop() - start))
  -- What lies over the map comes a frame later, to keep this update within its budget.
  if not isOverlayQueued then
    isOverlayQueued = true
    C_Timer.After(0, FinishOpeningOverlays)
  end
end

-- The group changed: its members are read again once, on the next frame, however many roster
-- events a group forming or a raid joining sends at once.
local isRosterQueued = false
local function UpdateRosterNow()
  isRosterQueued = false
  Group.UpdateRoster()
end
local function QueueRosterUpdate()
  if not isRosterQueued then
    isRosterQueued = true
    C_Timer.After(0, UpdateRosterNow)
  end
end

-- Opening does next to nothing, so the map opens within 0.1 ms: the tiles kept from the last
-- view are still in place, and everything else (FinishOpening) runs on the map's first update,
-- before the frame is drawn.
local function OnWindowShow()
  if releaseTimer then
    releaseTimer:Cancel()
    releaseTimer = nil
  end
  Module:RegisterEvent("GROUP_ROSTER_UPDATE", QueueRosterUpdate)
  isOpening = true
end

-- Frees the tiles of a map that has stayed closed.
local function ReleaseClosedTiles()
  releaseTimer = nil
  Tiles:Clear(renderer)
  Instance:Release()
  Gather:Release()
end

-- Drops a pan in progress. The tiles stay for a while, so reopening soon after makes no
-- textures, then are freed.
local function OnWindowHide()
  Module:UnregisterEvent("GROUP_ROSTER_UPDATE")
  StopPlacePulses()
  Group:HideTooltip(mapFrame)
  -- The legend, drawer and dropdown menus close with the window (Style:CreateWindow); the
  -- search's suggestions are not a panel of their own.
  Search:Close()
  isDragging = false
  Instance:StopDrag()
  shownAreaID, shownAreaName = nil, nil
  closedAt = GetTime()
  Pins:SetShown(false)
  Markers:SetActive(false)
  Quests:SetActive(false)
  AddonDrawer:Return()
  ApplyFade()
  releaseTimer = C_Timer.NewTimer(RELEASE_AFTER_CLOSE_SECONDS, ReleaseClosedTiles)
end


-- Shows a round button's tooltip.
local function OnRoundButtonEnter(button)
  ShowRoundButtonTooltip(button)
end

-- Hides a round button's tooltip.
local function OnRoundButtonLeave(button)
  if GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- Flips a toggle button's setting (its tooltip follows, ShowToggleState).
local function OnToggleClick(button)
  Module:SetMapSetting(button.key, not Module.db[button.key])
end

-- Returns the offset (map pixels) of a round button's top that puts the middle of its ring on
-- the middle of the search box, so the corner's controls line up across the top of the map.
local function GetTopButtonOffset()
  local Style = ns.Style
  local searchMiddle = Style.Map.EDGE_OFFSET + Style.Map.SEARCH_PADDING
    + Style.Toolbar.SEARCH_HEIGHT / 2
  -- The ring centres on its button.
  return searchMiddle - Style.RingButton.SIZE / 2 * Style.Map.BUTTON_SCALE
end

-- Creates one round button below previous (or in the map's top-right corner, level with the
-- search box). All share one right edge, so they stand in a column.
local function CreateRoundButton(icon, label, previous)
  local Style = ns.Style
  local button = Style:CreateRoundButton(mapFrame, icon)
  -- Scaled, so the round art keeps its fit; offsets are in the button's own scaled units.
  local scale = Style.Map.BUTTON_SCALE
  button:SetScale(scale)
  if previous then
    button:SetPoint("TOP", previous, "BOTTOM", 0, -Style.Layout.SPACING / scale)
  else
    button:SetPoint("TOPRIGHT", -Style.Map.EDGE_OFFSET / scale, -GetTopButtonOffset() / scale)
  end
  -- Above the tile canvases and the player overlay.
  button:SetFrameLevel(mapFrame:GetFrameLevel() + Style.Map.FRAME_LEVELS.CONTROLS)
  button.label = label
  -- Hooked, as the button's own scripts show its glow.
  button:HookScript("OnEnter", OnRoundButtonEnter)
  button:HookScript("OnLeave", OnRoundButtonLeave)
  return button
end

-- Returns the game's zone map (uiMapID) at the middle of the map, else (over the sea, or before
-- the first opening has placed the camera) the player's own; nil where there is neither.
local function GetShownZoneMap()
  local uiMapID
  if camX then
    local mapID, north, west = Data:GetAtlasWorldPosition(camX, camY)
    uiMapID = mapID and Data:GetZoneMapPosition(mapID, north, west)
  end
  return uiMapID or C_Map.GetBestMapForUnit("player")
end

-- Creates the round buttons down the map's top-right corner (centre on the player, a toggle per
-- map setting, the quest log, the dungeons and raids), and the filter's (the legend) at the foot
-- of the same column, clear of the window's resize grip, with the drawer of other addons' map
-- buttons above it; and the settings gear beside the close button.
local function CreateMapButtons()
  local atlases = ns.Style.Atlases
  local previous = CreateRoundButton(atlases.CENTER_ICON, L["Center on me"])
  previous:SetScript("OnClick", OnCenterClick)
  centerButton = previous
  ShowToggleState(centerButton, isFollowing)
  window.toggles = {}
  for _, toggle in ipairs(TOGGLES) do
    local button = CreateRoundButton(atlases[toggle.icon], toggle.label, previous)
    button.key = toggle.key
    button:SetScript("OnClick", OnToggleClick)
    window.toggles[toggle.key] = button
    previous = button
  end
  -- The quest log beside the map.
  local questButton = CreateRoundButton(atlases.QUEST_LOG_ICON, L["Quest Log"], previous)
  questButton:SetScript("OnClick", function()
    local sounds = ns.Style.ClickSounds
    C_Sound.PlaySound(ns.questLog:ToggleMapPanel(Module) and sounds.ON or sounds.OFF)
  end)
  -- The dungeons and raids beside the map.
  local dungeonsButton = CreateRoundButton(atlases.DUNGEONS_ICON, L["Dungeons and Raids"],
    questButton)
  dungeonsButton:SetScript("OnClick", function()
    local sounds = ns.Style.ClickSounds
    C_Sound.PlaySound(ns.dungeons:ToggleMapPanel(Module) and sounds.ON or sounds.OFF)
  end)
  -- The addon's settings window (it plays its own sounds), a gear left of the close button, as
  -- Blizzard draws its own (UIPanelIconDropdownButtonTemplate). Above the title bar, which as a
  -- drag handle would take its clicks.
  local Style = ns.Style
  local settingsButton = CreateFrame("Button", nil, window)
  settingsButton:SetFrameLevel(window.CloseButton:GetFrameLevel())
  local icon = settingsButton:CreateTexture(nil, "ARTWORK")
  icon:SetAtlas(atlases.SETTINGS_ICON, true)
  icon:SetPoint("CENTER")
  local glow = settingsButton:CreateTexture(nil, "HIGHLIGHT")
  glow:SetAtlas(atlases.SETTINGS_ICON, true)
  glow:SetBlendMode("ADD")
  glow:SetAlpha(Style.Map.SETTINGS_GLOW_ALPHA)
  glow:SetPoint("CENTER")
  settingsButton:SetSize(icon:GetSize())
  settingsButton:SetPoint("RIGHT", window.CloseButton, "LEFT", -Style.Map.SETTINGS_GAP, 0)
  settingsButton.label = L["Settings"]
  settingsButton:SetScript("OnEnter", OnRoundButtonEnter)
  settingsButton:SetScript("OnLeave", OnRoundButtonLeave)
  settingsButton:SetScript("OnClick", function()
    ns.Options:Toggle()
  end)
  -- The filter (the legend) in the same column at the bottom, raised clear of the window's
  -- resize grip.
  local scale = Style.Map.BUTTON_SCALE
  local legend = CreateRoundButton(atlases.LEGEND_ICON, L["Filter"])
  legend:ClearAllPoints()
  legend:SetPoint("BOTTOMRIGHT", -Style.Map.EDGE_OFFSET / scale,
    Style.Map.LEGEND_RAISE / scale)
  legend:SetScript("OnClick", function()
    Legend:TogglePanel()
  end)
  Legend:Create(mapFrame, legend)
  -- The drawer of other addons' map buttons right above the filter; it opens upward from there.
  local drawerButton = AddonDrawer:Create(mapFrame, legend, CreateRoundButton, GetShownZoneMap)
  drawerButton:ClearAllPoints()
  drawerButton:SetPoint("BOTTOM", legend, "TOP", 0, Style.Layout.SPACING / scale)
end

-- The debug panel forced a level (nil: the zoom picks it again): redraw with it.
local function OnDebugLevelChosen(level)
  Tiles:SetForcedLevel(renderer, level)
  if window:IsShown() then
    Redraw()
  end
end

-- Puts the window in the middle of the screen at its saved size: it opens there, wherever it was
-- dragged (a drag lasts until it closes), unless rememberPosition keeps where it was dragged; the
-- grip saves its size as a resize ends.
local function CentreWindow()
  local layout = Module.db.layout
  if not Module.db.rememberPosition then
    layout.point, layout.relativePoint, layout.x, layout.y = "CENTER", "CENTER", 0, 0
  end
  ns.Movers:Apply(window)
end

-- Builds the map window on first open.
local function CreateMapWindow()
  local Style = ns.Style
  local metrics = Style.Window
  -- No portrait, and so no strip under the title bar: the map gets that room (CLAUDE.md
  -- section 6). The title bar still drags the window.
  window = Style:CreateWindow("JukahamaMap_MapFrame", L["World Map"], nil, "MAP")
  window:SetResizeBounds(metrics.MIN_WIDTH, metrics.MIN_HEIGHT, metrics.MAX_WIDTH,
    metrics.MAX_HEIGHT)
  Module.window = window

  -- The map runs up to the window's border on every side.
  Style:FillInset(window)
  mapFrame = window.content
  mapFrame:SetClipsChildren(true)
  seaTexture = mapFrame:CreateTexture(nil, "BACKGROUND")
  seaTexture:SetAllPoints()
  seaTexture:SetColorTexture(unpack(Style.Map.SEA_COLOR))
  -- Over the tiles (a continent's coarse tiles reach far out to sea), under every icon.
  local seaArtFrame = CreateFrame("Frame", nil, mapFrame)
  seaArtFrame:SetAllPoints()
  seaArtFrame:SetFrameLevel(mapFrame:GetFrameLevel() + Style.Map.FRAME_LEVELS.GATHER_NODES)
  for index, art in ipairs(Style.Map.SEA_ART) do
    seaArt[index] = seaArtFrame:CreateTexture(nil, "BACKGROUND")
    seaArt[index]:SetTexture(Style.Map.SEA_ART_PATH .. art[1])
  end
  UpdateSeaDim()
  renderer = Tiles:Create(mapFrame, true)
  ApplyCaveZoom()
  Gather:Create(mapFrame)
  HandyNotes:Create(mapFrame)
  RareScanner:Create(mapFrame)
  ns.Wuber:Create(mapFrame)
  Places:Create(mapFrame)
  minYardsPerPixel = Data.finestYardsPerPixel
  Pins:Create(mapFrame)
  ns.QuestiePaths:Create(mapFrame)

  -- Above every tile canvas and other addons' icons.
  local overlay = CreateFrame("Frame", nil, mapFrame)
  overlay:SetAllPoints()
  overlay:SetFrameLevel(mapFrame:GetFrameLevel() + Style.Map.FRAME_LEVELS.PLAYER)
  Group:Create(overlay)
  -- Above the group's blips.
  playerOverlay = CreateFrame("Frame", nil, mapFrame)
  playerOverlay:SetAllPoints()
  playerOverlay:SetFrameLevel(mapFrame:GetFrameLevel() + Style.Map.FRAME_LEVELS.PLAYER_ARROW)
  arrow = playerOverlay:CreateTexture(nil, "OVERLAY", nil, 1)
  arrow:SetTexture(Style.Textures.PLAYER_ARROW)
  -- The ring round the arrow on the map's edge; clicking it centres the map on the player.
  arrowRing = CreateFrame("Button", nil, playerOverlay)
  arrowRing:SetPoint("CENTER", arrow)
  arrowRing:SetScript("OnClick", OnArrowRingClick)
  -- The ring, cropped to its round art and filling the button so it centres on the arrow, and
  -- beneath it the highlight filling its clear inside: white, blue under the pointer (the ring's
  -- hover highlight, the same shape, on the same middle).
  local ring = arrowRing:CreateTexture(nil, "OVERLAY")
  ring:SetTexture(Style.Textures.MINIMAP_FRAME)
  ring:SetTexCoord(unpack(Style.Map.PLAYER_FINDER_TEXCOORD))
  ring:SetAllPoints()
  ringHighlight = arrowRing:CreateTexture(nil, "OVERLAY", nil, -1)
  ringHighlight:SetAtlas(Style.Map.PLAYER_FINDER_HIGHLIGHT_ATLAS)
  ringHighlight:SetPoint("CENTER")
  ringPointer = arrowRing:CreateTexture(nil, "OVERLAY", nil, 1)
  ringPointer:SetTexture(Style.Textures.MINIMAP_FRAME)
  ringPointer:SetTexCoord(unpack(Style.Map.PLAYER_FINDER_POINTER_TEXCOORD))
  ringPointer:Hide()
  SetRingHovered(false)
  arrowRing:SetScript("OnEnter", OnRingEnter)
  arrowRing:SetScript("OnLeave", OnRingLeave)
  arrowRing:Hide()
  CreatePulse(playerOverlay)
  CreatePlacePulse(overlay)
  -- The ring fades in rather than popping up.
  ringFade = arrowRing:CreateAnimationGroup()
  ringFade:SetToFinalAlpha(true)
  local fadeIn = ringFade:CreateAnimation("Alpha")
  fadeIn:SetFromAlpha(0)
  fadeIn:SetToAlpha(1)
  fadeIn:SetDuration(Style.Map.PLAYER_RING_FADE_SECONDS)
  -- And fades out as it goes, hiding once clear.
  ringFadeOut = arrowRing:CreateAnimationGroup()
  ringFadeOut:SetToFinalAlpha(true)
  local fadeOut = ringFadeOut:CreateAnimation("Alpha")
  fadeOut:SetFromAlpha(1)
  fadeOut:SetToAlpha(0)
  fadeOut:SetDuration(Style.Map.PLAYER_RING_FADE_SECONDS)
  ringFadeOut:SetScript("OnFinished", function()
    arrowRing:Hide()
  end)
  SizeArrow(Module.db.iconSizes.player)
  -- The search lists townsfolk nearest the player first; where the player has no spot on this
  -- map (an instance), nearest the map's middle.
  Search:Create(mapFrame, ShowSearchedPlace, function()
    local playerX, playerY = Data:GetUnitPosition("player")
    if playerX then
      return playerX, playerY, true
    end
    return camX, camY, false
  end)

  mapFrame:EnableMouse(true)
  mapFrame:EnableMouseWheel(true)
  mapFrame:SetScript("OnMouseDown", OnMapMouseDown)
  mapFrame:SetScript("OnMouseUp", OnMapMouseUp)
  mapFrame:SetScript("OnMouseWheel", OnMapWheel)
  mapFrame:SetScript("OnUpdate", OnMapUpdate)
  mapFrame:SetScript("OnSizeChanged", OnMapSizeChanged)

  CreateMapButtons()
  -- Not a world-only control: the instance view writes its dungeon and floor there.
  Coordinates:Create(mapFrame)
  Instance:Create(mapFrame)
  ApplyBrightness()
  Instance:SetOnExit(ExitInstanceView)
  -- A drag in the instance view stops following, as on the world map.
  Instance:SetOnFollowStop(function()
    SetFollowing(false)
  end)
  Markers:Create(mapFrame)
  Quests:Create(mapFrame)
  Debug:Create(mapFrame, OnDebugLevelChosen)
  if isDebugOn then
    Debug:SetShown(true)
  end
  fadePredicate = function()
    return not window:IsMouseOver()
  end

  ns.Movers:Register(window, Module.db.layout)
  ns.Movers:AttachDragHandle(window, window.titleBar)
  local grip = Style:CreateResizeGrip(window)
  grip:ClearAllPoints()
  grip:SetPoint("BOTTOMRIGHT", Style.Map.GRIP_OFFSET_X, Style.Map.GRIP_OFFSET_Y)
  ns.Movers:AttachResizeGrip(window, grip)
  window:HookScript("OnShow", OnWindowShow)
  window:HookScript("OnHide", OnWindowHide)
  -- Appending (not replacing) lets Escape close the window like Blizzard panels.
  table.insert(UISpecialFrames, window:GetName())
end

-- Opens the map window, building it the first time.
function Module:OpenWindow()
  local start = debugprofilestop()
  local isFirst = not window
  if isFirst then
    ns:LoadBlizzardMap()
    -- A window that failed part-built is dropped, so the next opening builds it again rather
    -- than failing on the half of it for the rest of the session.
    local isBuilt, problem = pcall(CreateMapWindow)
    if not isBuilt then
      window, Module.window = nil, nil
      error(problem, 0)
    end
  end
  for key, button in pairs(window.toggles) do
    ShowToggleState(button, self.db[key])
  end
  CentreWindow()
  window:Show()
  -- The map must open within 0.1 to 0.3 ms (CLAUDE.md section 9); /jmap debug shows what each
  -- opening took.
  ns:Debug(("Map: opened in %.1f ms%s"):format(debugprofilestop() - start,
    isFirst and " (built the window)" or ""))
end

-- Opens the map on a point of its own (an atlas point, as a preview's GetCenter gives), at the
-- detail of MapGen level `level`. For other modules (the quest log's location card); what is
-- there shows on the map itself (the quest's marker, or Questie's icons).
function Module:ShowAtlasPosition(atlasX, atlasY, level)
  focusX, focusY = atlasX, atlasY
  focusYardsPerPixel = Data.maps[1].levels[level].ypp
  if window and window:IsShown() and not isOpening then
    ApplyFocus()
  else
    self:OpenWindow()
  end
  return true
end

-- Changes one of the map's TOGGLES settings and redraws the map for it.
function Module:SetMapSetting(key, value)
  self.db[key] = value
  if not window then
    return
  end
  if window.toggles[key] then
    ShowToggleState(window.toggles[key], value)
  end
  if key == "playerRingSize" or key == "playerPointerSize" then
    SizeArrow(self.db.iconSizes.player)
  elseif key == "pulseInterval" then
    ApplyPulseInterval()
  end
  if key == "brightness" then
    ApplyBrightness()
  elseif key == "caveZoomPercent" then
    ApplyCaveZoom()
  elseif key == "showCoordinates" or key == "coordinateDecimals" then
    Coordinates:ApplySettings()
  elseif key == "addonIconScale" then
    -- Each HandyNotes note takes its size as it is listed.
    HandyNotes:Refresh()
  end
  if key == "underground" and not window:IsShown() then
    -- Changed from the options page with the map closed: the next opening draws the new view.
    UpdateSeaDim()
    Tiles:SetView(renderer, GetView())
  end
  if not window:IsShown() then
    return
  end
  if key == "fadeWhileMoving" or key == "fadeOpacity" then
    ApplyFade()
  elseif key == "autoUnderground" then
    UpdateCaveView(true)
  elseif key == "underground" then
    -- Switching view redims the surface and the water behind it.
    ShowView()
  else
    -- Other toggles only add or drop their own layer.
    Redraw()
  end
end

-- Opens a dungeon's own map from its entrance on the world map (a left-click on it).
function Module:OpenDungeonMap(node)
  if not Instance:HasMap(node.instanceMapID) then
    ns:Debug(("Map: the map data has no floor map for %s (instance %d)"):format(
      Places:GetDungeonName(node), node.instanceMapID))
    return
  end
  browsedEntrance = node
  -- A door standing for all of its instance's leads to no one wing.
  Instance:Browse(node.instanceMapID, not node.isForAll and node.door or nil)
  SetInstanceMode(true)
end

-- A right-click on the instance view: out to the world map, on the dungeon's entrance (the one
-- opened from the world map, else the player's own instance's, the shown wing's door). Inside an
-- instance, the world map then stays.
function ExitInstanceView()
  local entrance = Instance:IsBrowsing() and browsedEntrance or nil
  if Instance:IsAvailable() then
    entrance = entrance or Places:GetDungeonEntrance(select(8, GetInstanceInfo()),
      Instance:GetWingDoor())
    isWorldChosen = true
  end
  browsedEntrance = nil
  SetInstanceMode(false)
  if entrance then
    ShowPlace({ x = entrance.x, y = entrance.y, width = ns.Style.Map.DUNGEON_EXIT_YARDS,
      height = ns.Style.Map.DUNGEON_EXIT_YARDS })
  end
end

-- Shows one of the game's zone maps whole (a port's destination), as a search shows a place.
function Module:ShowZoneMap(uiMapID)
  local x0, y0 = Data:GetMapPositionAtlas(uiMapID, CreateVector2D(0, 0))
  local x1, y1 = Data:GetMapPositionAtlas(uiMapID, CreateVector2D(1, 1))
  if not x0 or not x1 or not window or not window:IsShown() then
    ns:Debug("Map: that map is not on this one")
    return
  end
  ShowPlace({ x = (x0 + x1) / 2, y = (y0 + y1) / 2, width = abs(x1 - x0),
    height = abs(y1 - y0) })
end

-- Shows a square yards wide round an atlas point (where a port sails to), as a search shows a
-- place.
function Module:ShowAtlasArea(x, y, yards)
  if window and window:IsShown() then
    ShowPlace({ x = x, y = y, width = yards, height = yards })
  end
end

-- Applies the legend's settings to every layer and redraws, once on the next frame however many
-- checkboxes change in this one.
local isSettingsRefreshQueued = false
local function RefreshSettings()
  isSettingsRefreshQueued = false
  Legend:ApplySettings()
  Places:ApplySettings()
  Pins:ApplySettings()
  if window and window:IsShown() then
    Redraw()
  end
end

-- Queues RefreshSettings for the next frame, after a legend checkbox changed.
function ns.QueueSettingsRefresh()
  if not isSettingsRefreshQueued and window then
    isSettingsRefreshQueued = true
    C_Timer.After(0, RefreshSettings)
  end
end

-- Applies every setting again, after the profile changed (the settings were rewritten in
-- place): the window's place and size, the toggles, every icon size, the ring's pulses, fading,
-- the cave view and what the legend shows. Nothing to do before the window is first built.
function Module:ApplyProfileSettings()
  if not window then
    return
  end
  local db = self.db
  ns.Movers:Apply(window)
  for key, button in pairs(window.toggles) do
    ShowToggleState(button, db[key])
  end
  SizeArrow(db.iconSizes.player)
  Group:SetBlipSize(db.iconSizes.groupMembers)
  Legend:SetPlaceSize(db.iconSizes.places)
  Places:SetSize(db.iconSizes.places)
  Instance:SetMarkerSize(db.iconSizes.places)
  Markers:SetSize(db.iconSizes.pins)
  ApplyPulseInterval()
  ApplyFade()
  ApplyBrightness()
  ApplyCaveZoom()
  Coordinates:ApplySettings()
  HandyNotes:Refresh()
  ns.QueueSettingsRefresh()
end

-- Changes the size of one kind of icon (a key of db.iconSizes) and resizes those on the map.
function Module:SetIconSize(key, size)
  self.db.iconSizes[key] = size
  if not window then
    return
  end
  if key == "player" then
    SizeArrow(size)
  elseif key == "groupMembers" then
    Group:SetBlipSize(size)
  elseif key == "pins" then
    Markers:SetSize(size)
  else
    Legend:SetPlaceSize(size)
    Places:SetSize(size)
    Instance:SetMarkerSize(size)
    if window:IsShown() then
      Redraw()
    end
  end
end

-- Puts the window back at its default size and place (the middle of the screen).
function Module:ResetLayout()
  if window then
    ns.Movers:Reset(window, self.defaults.layout)
  else
    for key, value in pairs(self.defaults.layout) do
      self.db.layout[key] = value
    end
  end
end

-- Switches the map's debug panel (forced detail level, yards per pixel read-out) on or off, for
-- /jmap debug-map, and says which.
function Module:ToggleMapDebug()
  self:SetDebugShown(not isDebugOn)
  ns:Print(isDebugOn and L["Map debug panel on."] or L["Map debug panel off."])
end

-- Shows or hides the map's debug panel; the General page's module list switches it too.
function Module:SetDebugShown(isShown)
  isDebugOn = isShown
  if window then
    Debug:SetShown(isDebugOn)
  end
end

-- True while the map's debug panel is switched on.
function Module:IsDebugShown()
  return isDebugOn
end
