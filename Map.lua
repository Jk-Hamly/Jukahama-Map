local addonName, ns = ...

local L = ns.L
local Style = ns.Style

local Module = ns:RegisterPart("Map", {
  defaults = {
    -- Draws the cave view (dimmed surface with caves and mines) instead of the surface view. With
    -- autoUnderground on, set again each opening by whether the player is in a cave.
    underground = false,
    -- Every opening centres the map on the player and follows them ("Center on me").
    followOnOpen = true,
    -- How far in the map is zoomed on its first opening in a session (a key of
    -- Style.Map.OPEN_ZOOMS).
    openZoom = "close",
    -- The window opens where it was last dragged, instead of in the middle of the screen.
    rememberPosition = false,
    -- A panel opening beside the map (the quest log, the dungeons) moves the window left by half
    -- its width, to make room for it; back as it closes.
    shiftForPanels = true,
    -- How the map goes to a place it is taken to (a search, a location card): "snap" there,
    -- "slide" there at the zoom it is at, or "fly" there (zooming out and back in), at
    -- travelSpeed percent of the usual speed.
    travelStyle = "fly",
    travelSpeed = 100,
    -- Each group member's marker pulses now and then.
    groupPulse = true,
    -- Each mouse wheel notch zooms by this many percent, gliding there at this speed.
    zoomStepPercent = 25,
    zoomSpeed = 12,
    -- Caves show zoomed in to this share (percent) of Style.Map.CAVE_MAX_YARDS_PER_PIXEL: more
    -- shows them further out.
    caveZoomPercent = 100,
    -- The side of a map icon its tooltip shows on: "left", "right", or "auto" (away from the
    -- nearer side of the screen).
    tooltipSide = "left",
    -- The player's and cursor's coordinates under the zone name, to this many decimal places.
    showCoordinates = true,
    coordinateDecimals = 1,
    -- Pulses landing on a place picked in the search.
    placePulseCount = Style.Map.PLACE_PULSE_COUNT,
    -- Other addons' icons drawn by the map (GatherMate2, HandyNotes, RareScanner), in percent of
    -- their own size.
    addonIconScale = 100,
    -- Switches to the cave view by itself while the player is in a cave.
    autoUnderground = true,
    -- Fades the map to fadeOpacity percent while the player moves.
    fadeWhileMoving = false,
    fadeOpacity = 100,
    -- Draws the doodles on the open sea (the maelstrom, the compass: Style.Map.SEA_ART).
    showSeaArt = true,
    -- How bright the map's own art is drawn (its tiles, the sea, dungeon floor maps), in percent;
    -- markers and icons keep their own.
    brightness = 100,
    -- The kinds of places shown on the map (MapLegend.lua, MapPlaces.lua): travel, the services
    -- and trainers most players look for, and repairs and ammunition at first; the other
    -- faction's, other classes' trainers and other vendors are hidden.
    legend = {
      flightPaths = true,
      enemyFlightPaths = false,
      ports = true,
      dungeons = true,
      auctioneers = true,
      bankers = true,
      innkeepers = true,
      mailboxes = true,
      stableMasters = true,
      guildMasters = true,
      battlemasters = true,
      classTrainers = true,
      professionTrainers = true,
      weaponMasters = false,
      ridingTrainers = false,
      petTrainers = false,
      otherClassTrainers = false,
      repair = true,
      ammo = true,
      food = true,
      reagents = true,
      poisons = true,
      tradeSupplies = false,
      weapons = false,
      armor = false,
      generalGoods = false,
    },
    -- The addons whose icons the legend hides, by name: a set.
    hiddenAddons = {},
    -- An addon's own icon settings, by name: { scale (percent of the icons' own size), hideZoom
    -- (a key of Style.Map.ZOOM_STOPS) }; what one lacks comes from addonIconScale and
    -- hideZoom.addons, as it does for icons whose addon cannot be told.
    addonIcons = {},
    -- Each group of markers hides once the map is zoomed out past this stop (a key of
    -- Style.Map.ZOOM_STOPS): townsfolk, trainers and vendors past a town, dungeon entrances past
    -- a continent; flight paths, ports and other addons' icons never (their addons' own limits
    -- still apply).
    hideZoom = {
      travel = "continent",
      dungeons = "continent",
      townsfolk = "town",
      trainers = "town",
      vendors = "town",
      addons = "region",
    },
    -- Off the map on show, the player and group icons are held this far inside its edge (pixels),
    -- and the player arrow gets a gold ring this big (percent of the arrow), whose pointer to the
    -- player is this big (percent of its own size).
    edgeIconInset = Style.Map.EDGE_ICON_INSET,
    playerRingSize = Style.Map.PLAYER_RING_SIZE,
    playerPointerSize = Style.Map.PLAYER_POINTER_SIZE,
    -- Seconds between the pulses that draw the eye to the player arrow on the edge.
    pulseInterval = Style.Map.PLAYER_PULSE_INTERVAL,
    -- Icon sizes in pixels: the player arrow, group members' blips, places (flight paths), and
    -- the player's markers (pins, the waypoint, the corpse).
    iconSizes = {
      player = Style.Map.ARROW_SIZE,
      groupMembers = Style.Map.GROUP_MEMBER_SIZE,
      places = Style.Map.POINT_SIZE,
      pins = Style.Map.MARKER_SIZE,
    },
    layout = {
      isPlaced = true,
      -- It always opens in the middle of the screen (a drag lasts until it closes), at the size
      -- the player last left it.
      point = "CENTER",
      relativePoint = "CENTER",
      x = 0,
      y = 0,
      width = Style.Map.DEFAULT_WIDTH,
      height = Style.Map.DEFAULT_HEIGHT,
    },
  },
  -- Saved data rather than settings, kept for the whole account whatever the profile.
  global = {
    -- The player's map pins, by world position: { mapID, north, west } each.
    pins = {},
    -- The flight paths each character has been seen to know at flight masters, by "Name-Realm":
    -- a set of node IDs (Forever's world map does not say which are undiscovered).
    knownFlightPaths = {},
    -- Set once the flight paths noted before 0.2.1 were dropped (PrepareSettings).
    hasCleanFlightPaths = false,
  },
})
ns.map = Module

-- Takes GameTooltip for an icon on the map, placed beside it, centred on it: on the side the
-- tooltipSide setting picks ("auto": away from the nearer side of the screen).
function ns.SetTooltipOwner(owner)
  local side = Module.db.tooltipSide
  if side == "auto" then
    local x = owner:GetCenter()
    local isLeftHalf = x and x * owner:GetEffectiveScale()
      < UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
    side = isLeftHalf and "right" or "left"
  end
  local gap = ns.Style.Layout.SPACING
  GameTooltip:SetOwner(owner, "ANCHOR_NONE")
  GameTooltip:ClearAllPoints()
  if side == "right" then
    GameTooltip:SetPoint("LEFT", owner, "RIGHT", gap, 0)
  else
    GameTooltip:SetPoint("RIGHT", owner, "LEFT", -gap, 0)
  end
end

-- Returns the factor each mouse wheel notch zooms by, and the glide's speed (zoomStepPercent,
-- zoomSpeed), for the world map and the instance view.
function ns.GetZoomStep()
  return 1 + Module.db.zoomStepPercent / 100
end
function ns.GetZoomSpeed()
  return Module.db.zoomSpeed
end

-- Blizzard's world map lives in this addon; its ToggleWorldMap is what the map buttons call.
local BLIZZARD_MAP_ADDON = "Blizzard_WorldMap"
local MAP_BINDING = "TOGGLEWORLDMAP"

-- True when the game turns the world map off, as Blizzard's ToggleWorldMap checks.
local function IsWorldMapDisabled()
  return C_GameRules.IsGameRuleActive(Enum.GameRule.WorldMapDisabled)
end

-- Returns the most zoomed-out view (yards per pixel) a group of markers (a key of
-- db.hideZoom) shows at, or math.huge when it never hides.
function Module:GetZoomLimit(group)
  return self:GetStopLimit(self.db.hideZoom[group])
end

-- Returns the yards per pixel of a zoom stop (a key of Style.Map.ZOOM_STOPS), or math.huge for
-- the stop that never hides (and for a key that is none of them).
function Module:GetStopLimit(key)
  for _, stop in ipairs(Style.Map.ZOOM_STOPS) do
    if stop.key == key then
      return stop.yardsPerPixel or math.huge
    end
  end
  return math.huge
end

-- Returns the zoom stop one addon's icons hide past: its own, else all other addons' icons'.
-- name is the addon's (false or nil: an icon whose addon cannot be told).
function Module:GetAddonHideZoom(name)
  local own = name and self.db.addonIcons[name]
  return own and own.hideZoom or self.db.hideZoom.addons
end

-- Returns the most zoomed-out view (yards per pixel) one addon's icons show at.
function Module:GetAddonZoomLimit(name)
  return self:GetStopLimit(self:GetAddonHideZoom(name))
end

-- Returns the size of one addon's icons, in percent of their own: its own setting, else all
-- other addons' icons'.
function Module:GetAddonIconScale(name)
  local own = self.db.addonIcons[name]
  return own and own.scale or self.db.addonIconScale
end

-- Sets one of an addon's own icon settings (field: "scale" or "hideZoom") and shows the map's
-- icons again for it.
function Module:SetAddonIconSetting(name, field, value)
  local own = self.db.addonIcons[name]
  if not own then
    own = {}
    self.db.addonIcons[name] = own
  end
  own[field] = value
  -- Each HandyNotes note takes its size as it is listed.
  ns.HandyNotes:Refresh()
  ns.QueueSettingsRefresh()
end

-- Sets the zoom a group of markers hides past (a key of Style.Map.ZOOM_STOPS).
function Module:SetHideZoom(group, key)
  self.db.hideZoom[group] = key
  ns.QueueSettingsRefresh()
end

-- Opens or closes this map, unless the game has the world map turned off.
function Module:ToggleWindow()
  if IsWorldMapDisabled() then
    ns:Debug("Map: the world map is turned off by a game rule")
    return
  end
  if self.window and self.window:IsShown() then
    self.window:Hide()
  else
    self:OpenWindow()
  end
end

-- True while the player is somewhere this map shows: on the world map, or in an instance
-- (dungeon, raid) the map data has a floor map for, which the map shows in its instance view
-- (MapInstance.lua). Elsewhere the world map keys and buttons stay Blizzard's: leaving its
-- binding in place, rather than opening its map from addon code, keeps its map untainted.
local function IsOnAddonMap()
  return ns.Data:GetUnitPosition("player") ~= nil or ns.Instance:IsAvailable()
end

-- Something else opened Blizzard's map through ToggleWorldMap (the minimap's zone button, the
-- micro menu): close it and toggle ours. The quest log opens through ToggleQuestLog instead,
-- which QuestLog.lua takes over. Where this map has nothing to show, Blizzard's stays.
-- When Blizzard's map last closed (GetTime, the same all through one frame).
local blizzardMapHiddenAt

local function OnBlizzardMapToggled()
  -- The toggle closed Blizzard's own map (opened another way, such as the quest tracker): that
  -- is all it did, so this map stays as it is.
  if not IsOnAddonMap() or blizzardMapHiddenAt == GetTime() then
    return
  end
  ns:HideBlizzardMap()
  Module:ToggleWindow()
end

-- A map pin shared in chat was clicked: Blizzard has made it the waypoint and opened its map on
-- it. Where this map shows that spot, close Blizzard's and open ours there instead.
local function OnBlizzardMapOpenedToWaypoint()
  local waypoint = C_Map.GetUserWaypoint()
  if not waypoint then
    return
  end
  local x, y = ns.Data:GetMapPositionAtlas(waypoint.uiMapID, waypoint.position)
  if not x then
    ns:Debug("Map: a shared pin is off this map; Blizzard's map shows it")
    return
  end
  ns:HideBlizzardMap()
  Module:ShowAtlasPosition(x, y, Style.Map.WAYPOINT_LEVEL)
end

-- Hooks Blizzard's world map toggle and its opening on a shared map pin, and starts watching its
-- other addons' icons if that did not start at load.
local function TakeOverWorldMap()
  hooksecurefunc("ToggleWorldMap", OnBlizzardMapToggled)
  WorldMapFrame:HookScript("OnHide", function()
    blizzardMapHiddenAt = GetTime()
  end)
  hooksecurefunc("OpenMapToUserWaypoint", OnBlizzardMapOpenedToWaypoint)
  ns.Pins:Watch()
  ns.RareScanner:Watch()
  ns.Wuber:Watch()
  ns.Instance:Watch()
end

-- Brings settings saved by older versions up to date, in this profile (at login and after a
-- profile change).
function Module:PrepareSettings()
  -- Flight paths a flight master showed as out of reach were once noted as known, but those are
  -- mostly undiscovered ones: all are dropped once, and the next flight master notes them again.
  if not self.global.hasCleanFlightPaths then
    wipe(self.global.knownFlightPaths)
    self.global.hasCleanFlightPaths = true
  end
  -- Undiscovered flight paths briefly had a toggle of their own; they share "flightPaths" now.
  self.db.legend.undiscoveredFlightPaths = nil
  -- Group members' icons were made smaller; a size never changed from the old default follows.
  if self.db.iconSizes.groupMembers == Style.Map.OLD_GROUP_MEMBER_SIZE then
    self.db.iconSizes.groupMembers = Style.Map.GROUP_MEMBER_SIZE
  end
  -- MapGen no longer ships zone borders (2026-11-28), so their toggle went.
  self.db.borders = nil
  -- The fog over undiscovered areas was tried again and taken out.
  self.db.fogOfWar = nil
end

-- Re-applies every setting after the profile changed.
function Module:OnProfileChanged()
  self:PrepareSettings()
  self:ApplyProfileSettings()
end

-- Registers this part's settings page, and starts watching the icons other addons put on
-- Blizzard's map: now, while this addon loads, so addons loading later are seen from the start.
function Module:OnInitialize()
  ns:RegisterCommand("debug-map", L["Show or hide the map's debug panel."], function()
    self:ToggleMapDebug()
  end)
  self:PrepareSettings()
  self:RegisterOptionsPage()
  if C_AddOns.IsAddOnLoaded(BLIZZARD_MAP_ADDON) then
    ns.Pins:Watch()
  end
end

-- Takes over the world map key and Blizzard's map toggle.
function Module:OnEnable()
  ns.Data:Initialize()
  ns.Legend:Watch()
  -- The map key opens this map while the player is on it; in instances it stays Blizzard's.
  ns.Bindings:TakeOver(MAP_BINDING, "Map", function()
    Module:ToggleWindow()
  end, IsOnAddonMap)
  if C_AddOns.IsAddOnLoaded(BLIZZARD_MAP_ADDON) then
    TakeOverWorldMap()
  end
  self:RegisterEvent("ADDON_LOADED", "OnAddOnLoaded")
end

-- Hooks Blizzard's map toggle once its addon has loaded, and RareScanner's map icons and
-- Wuber's drivers once theirs have.
function Module:OnAddOnLoaded(_, loadedName)
  if loadedName == BLIZZARD_MAP_ADDON then
    TakeOverWorldMap()
  elseif loadedName == ns.RareScanner.ADDON then
    ns.RareScanner:Watch()
  elseif loadedName == ns.Wuber.ADDON then
    ns.Wuber:Watch()
  end
end
