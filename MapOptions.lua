local addonName, ns = ...

local L = ns.L
local Module = ns.map

-- The icons whose size is a setting: a key of db.iconSizes, its name on the page and its tooltip.
local ICON_SIZES = {
  { key = "player", label = L["Player"], tooltip = L["The size of your arrow, in pixels."] },
  { key = "groupMembers", label = L["Party and raid"],
    tooltip = L["The size of your group's icons, in pixels."] },
  { key = "places", label = L["Places"], tooltip = L["The size of flight paths, ports, "
    .. "townsfolk, trainers, vendors and dungeon entrances, in pixels."] },
  { key = "pins", label = L["Pins and waypoint"],
    tooltip = L["The size of your pins, the waypoint and your corpse, in pixels."] },
}

-- The map's own groups of markers that can hide as the map zooms out: a key of db.hideZoom and
-- its name. Other addons' icons have a section of their own.
local ZOOM_GROUPS = {
  { key = "travel", label = L["Flight paths and ports"] },
  { key = "dungeons", label = L["Dungeon entrances"] },
  { key = "townsfolk", label = L["Townsfolk"] },
  { key = "trainers", label = L["Trainers"] },
  { key = "vendors", label = L["Vendors"] },
}
-- The names of the zooms they can hide past (Style.Map.ZOOM_STOPS), and the map can open at
-- (Style.Map.OPEN_ZOOMS), over the sliders.
local ZOOM_STOP_LABELS = {
  close = L["Close"], town = L["Town"], zone = L["Zone"], region = L["Region"],
  continent = L["Continent"], never = L["Never Hide"],
}
-- How the map can go to a place (db.travelStyle), in the menu's order.
local TRAVEL_STYLES = {
  { key = "snap", label = L["Snap to location"] },
  { key = "slide", label = L["Slide to location"] },
  { key = "fly", label = L["Fly to location"] },
}
-- The sides a map icon's tooltip can show on (db.tooltipSide), in the menu's order.
local TOOLTIP_SIDES = {
  { key = "left", label = L["Left"] },
  { key = "right", label = L["Right"] },
  { key = "auto", label = L["Away from the screen's edge"] },
}

-- Returns the index in stops (a list of { key }) of the stop whose key is key, else the last.
local function GetStopIndex(stops, key)
  for index, stop in ipairs(stops) do
    if stop.key == key then
      return index
    end
  end
  return #stops
end

-- Returns the names of stops (a list of { key }), in order, for a step slider's heading.
local function GetStopNames(stops)
  local names = {}
  for index, stop in ipairs(stops) do
    names[index] = ZOOM_STOP_LABELS[stop.key]
  end
  return names
end

-- Asks before running onAccept, which deletes saved data, with Blizzard's confirmation dialog.
local function Confirm(text, onAccept)
  StaticPopup_ShowCustomGenericConfirmation({ text = text, callback = onAccept })
end

-- The addons whose icons the map draws itself, so their size is the map's to set (the others'
-- icons are their addons' own frames, at the size those give them).
local SIZED_ADDONS = {
  [ns.Gather.ADDON] = true, [ns.HandyNotes.ADDON] = true, [ns.RareScanner.ADDON] = true,
  [ns.Wuber.ADDON] = true,
}

-- Returns a function reading one setting (a key of db, or of db.iconSizes), so its control
-- follows a profile change.
local function Get(key)
  return function()
    return Module.db[key]
  end
end
local function GetIconSize(key)
  return function()
    return Module.db.iconSizes[key]
  end
end
-- Returns a slider's onChange or a checkbox's onClick writing one setting.
local function Set(key)
  return function(value)
    Module:SetMapSetting(key, value)
  end
end
local function SetChecked(key)
  return function(checkbox)
    Module:SetMapSetting(key, checkbox:GetChecked())
  end
end

-- Adds the map's own settings to the General page (SettingsGeneral.lua builds it): its opening,
-- look, underground view, coordinates, window and tooltips.
function Module:AddGeneralSettings(layout)
  local Options = ns.Options
  local metrics = ns.Style.Map
  Options:AddHeading(layout, L["When the map opens"], "HEADER")
  Options:AddCheckbox(layout, L["Open centred on me and following"], Get("followOnOpen"),
    SetChecked("followOnOpen"), L["Every opening centres the map on you and keeps you in "
      .. "the middle as you move, until you drag the map."])
  local openZooms = metrics.OPEN_ZOOMS
  Options:AddStepSliders(layout, GetStopNames(openZooms), { {
    label = L["Zoom on the first opening"],
    get = function()
      return GetStopIndex(openZooms, self.db.openZoom)
    end,
    set = function(index)
      self:SetMapSetting("openZoom", openZooms[index].key)
    end,
    tooltip = L["How far in the map is zoomed the first time you open it in a session; "
      .. "later openings keep the zoom you left it at."],
  } })

  Options:AddHeading(layout, L["Look"], "HEADER")
  Options:AddSlider(layout, L["Brightness (%)"], Get("brightness"), metrics.BRIGHTNESS_MIN,
    metrics.BRIGHTNESS_MAX, Set("brightness"), L["How bright the map itself is drawn: its "
      .. "land, sea and dungeon maps. Markers and icons keep their own brightness."])
  Options:AddCheckbox(layout, L["Show doodles on the sea"], Get("showSeaArt"),
    SetChecked("showSeaArt"), L["Draws the maelstrom and the compass on the open sea."])
  Options:AddCheckbox(layout, L["Fade the map while moving"], Get("fadeWhileMoving"),
    SetChecked("fadeWhileMoving"), L["The map turns see-through while you move, unless the "
      .. "pointer is over it."])
  Options:AddSlider(layout, L["Opacity while moving (%)"], Get("fadeOpacity"),
    metrics.FADE_OPACITY_MIN, metrics.FADE_OPACITY_MAX, Set("fadeOpacity"),
    L["How solid the map stays while you move, when fading while moving is on."])

  Options:AddHeading(layout, L["Underground"], "HEADER")
  Options:AddCheckbox(layout, L["Show caves and mines while in one"], Get("autoUnderground"),
    SetChecked("autoUnderground"), L["Switches to the underground view by itself while you "
      .. "are in a cave or mine, and back as you leave."])
  Options:AddSlider(layout, L["Cave distance (%)"], Get("caveZoomPercent"),
    metrics.CAVE_ZOOM_PERCENT_MIN, metrics.CAVE_ZOOM_PERCENT_MAX, Set("caveZoomPercent"),
    L["How far zoomed out caves and mines still show in the underground view: higher shows "
      .. "them further out."])

  Options:AddHeading(layout, L["Coordinates"], "HEADER")
  Options:AddCheckbox(layout, L["Show coordinates"], Get("showCoordinates"),
    SetChecked("showCoordinates"), L["Shows your and the cursor's coordinates in the map's "
      .. "bottom-left corner, under the zone's name."])
  Options:AddSlider(layout, L["Decimal places"], Get("coordinateDecimals"), 0, 1,
    Set("coordinateDecimals"), L["Coordinates to whole numbers (0) or to one decimal place "
      .. "(1)."])

  Options:AddHeading(layout, L["Tooltips"], "HEADER")
  Options:AddDropdown(layout, L["Tooltip side"], function(_, root)
    for _, side in ipairs(TOOLTIP_SIDES) do
      root:CreateRadio(side.label, function(key)
        return self.db.tooltipSide == key
      end, function(key)
        self:SetMapSetting("tooltipSide", key)
      end, side.key)
    end
  end, L["Which side of a map icon its tooltip shows on. Away from the screen's edge puts it "
    .. "on the side with more room."])

  Options:AddHeading(layout, L["Window"], "HEADER")
  Options:AddCheckbox(layout, L["Remember where the window was dragged"],
    Get("rememberPosition"), SetChecked("rememberPosition"), L["The map opens where you "
      .. "last dragged it by its title bar, instead of in the middle of the screen."])
  Options:AddCheckbox(layout, L["Make room for panels beside the map"],
    Get("shiftForPanels"), SetChecked("shiftForPanels"), L["A panel opening beside the "
      .. "map (the quest log, the dungeons and raids) moves the map left by half its width, "
      .. "and back as it closes."])
  Options:AddButton(layout, L["Reset window size and position"], function()
    self:ResetLayout()
  end, L["Puts the map window back in the middle of the screen at its first size."])
end

-- Builds the navigation page (zoom, going to a place) the first time it is shown.
local function BuildNavigationPage(panel)
  local Options = ns.Options
  local metrics = ns.Style.Map
  local layout = Options:CreateLayout(panel)
  Options:AddHeading(layout, L["Navigation"], "HEADING")
  Options:AddDescription(layout, L["How the map zooms, and how it takes you to a place you "
    .. "search for or pick."])

  Options:AddHeading(layout, L["Zoom"], "HEADER")
  Options:AddSlider(layout, L["Zoom per wheel notch (%)"], Get("zoomStepPercent"),
    metrics.ZOOM_STEP_PERCENT_MIN, metrics.ZOOM_STEP_PERCENT_MAX, Set("zoomStepPercent"),
    L["How much one turn of the mouse wheel zooms the map: more takes fewer turns."])
  Options:AddSlider(layout, L["Zoom speed"], Get("zoomSpeed"), metrics.ZOOM_SPEED_MIN,
    metrics.ZOOM_SPEED_MAX, Set("zoomSpeed"),
    L["How quickly the map glides to a new zoom: higher is snappier."])

  Options:AddHeading(layout, L["Going to a place"], "HEADER")
  Options:AddDropdown(layout, L["Transition"], function(_, root)
    for _, travelStyle in ipairs(TRAVEL_STYLES) do
      root:CreateRadio(travelStyle.label, function(key)
        return Module.db.travelStyle == key
      end, function(key)
        Module:SetMapSetting("travelStyle", key)
      end, travelStyle.key)
    end
  end, L["How the map goes to a place you search for or pick (the quest log's or the "
    .. "dungeons' location cards). Snap: there at once. Slide: pans there without zooming. "
    .. "Fly: zooms out, across and back in, further out the further it goes."])
  Options:AddSlider(layout, L["Transition speed (%)"], Get("travelSpeed"),
    metrics.TRAVEL_SPEED_MIN, metrics.TRAVEL_SPEED_MAX, Set("travelSpeed"),
    L["How fast the map slides or flies to a place, in percent of the usual speed."])
  Options:AddSlider(layout, L["Pulses on a found place"], Get("placePulseCount"),
    metrics.PLACE_PULSE_COUNT_MIN, metrics.PLACE_PULSE_COUNT_MAX, Set("placePulseCount"),
    L["How many rings land on a place you pick in the search, to catch the eye; 0 for none."])
end

-- Adds one addon's own icon settings to the icons page: its name, the size of its icons where
-- the map draws them itself, and the zoom they hide past.
local function AddAddonSettings(layout, name)
  local Options = ns.Options
  local metrics = ns.Style.Map
  local stops = metrics.ZOOM_STOPS
  Options:AddHeading(layout, name, "HEADER")
  local isSized = SIZED_ADDONS[name]
  if isSized then
    Options:AddSlider(layout, L["Icon size (%)"], function()
      return Module:GetAddonIconScale(name)
    end, metrics.ADDON_ICON_SCALE_MIN, metrics.ADDON_ICON_SCALE_MAX, function(scale)
      Module:SetAddonIconSetting(name, "scale", scale)
    end, L["The size of %s's icons on the map, in percent of their own."]:format(name))
  end
  Options:AddStepSliders(layout, GetStopNames(stops), { {
    label = L["Hide when zoomed out past"],
    get = function()
      return GetStopIndex(stops, Module:GetAddonHideZoom(name))
    end,
    set = function(index)
      Module:SetAddonIconSetting(name, "hideZoom", stops[index].key)
    end,
    tooltip = isSized and L["Slide to where %s's icons hide as the map zooms out. They always "
      .. "hide past a zone, as on %s's own map."]:format(name, name)
      or L["Slide to where %s's icons hide as the map zooms out: past a town, a zone, a region "
        .. "or a continent, or never."]:format(name),
  } })
end

-- Builds the icons page (sizes, hiding as the map zooms out, the player and group, saved data,
-- and each other addon's icons) the first time it is shown.
local function BuildIconsPage(panel)
  local Options = ns.Options
  local metrics = ns.Style.Map
  local layout = Options:CreateLayout(panel)
  Options:AddHeading(layout, L["Icons"], "HEADING")
  Options:AddDescription(layout, L["The map's icons: their size, when they hide as the map "
    .. "zooms out, how you and your group are marked, your saved pins, and other addons' "
    .. "icons."])

  Options:AddHeading(layout, L["Icon sizes"], "HEADER")
  for _, icon in ipairs(ICON_SIZES) do
    Options:AddSlider(layout, icon.label, GetIconSize(icon.key), metrics.ICON_SIZE_MIN,
      metrics.ICON_SIZE_MAX, function(size)
        Module:SetIconSize(icon.key, size)
      end, icon.tooltip)
  end

  Options:AddHeading(layout, L["Hide when zoomed out past"], "HEADER")
  Options:AddDescription(layout, L["Each kind of marker hides once the map is zoomed out "
    .. "further than this, so the zoomed-out map stays clear."])
  local stops = metrics.ZOOM_STOPS
  local rows = {}
  for _, group in ipairs(ZOOM_GROUPS) do
    rows[#rows + 1] = {
      label = group.label,
      get = function()
        return GetStopIndex(stops, Module.db.hideZoom[group.key])
      end,
      set = function(index)
        Module:SetHideZoom(group.key, stops[index].key)
      end,
      tooltip = L["Slide to where these markers hide as the map zooms out: past a town, a "
        .. "zone, a region or a continent, or never."],
    }
  end
  Options:AddStepSliders(layout, GetStopNames(stops), rows)

  Options:AddHeading(layout, L["Your arrow's ring"], "HEADER")
  Options:AddDescription(layout, L["Zoomed far out, a ring marks your arrow."])
  Options:AddSlider(layout, L["Player ring size (%)"], Get("playerRingSize"),
    metrics.PLAYER_RING_SIZE_MIN, metrics.PLAYER_RING_SIZE_MAX, Set("playerRingSize"),
    L["The gold ring round your arrow: the size of its inside, in percent of the arrow."])
  Options:AddSlider(layout, L["Pointer size (%)"], Get("playerPointerSize"),
    metrics.PLAYER_POINTER_SIZE_MIN, metrics.PLAYER_POINTER_SIZE_MAX, Set("playerPointerSize"),
    L["The pointer on the ring, aimed at where you are, in percent of its own size."])

  Options:AddHeading(layout, L["Off the map's edge"], "HEADER")
  Options:AddDescription(layout, L["When you or your group are off the part of the map on "
    .. "show, your icons wait at its edge, pointing the way."])
  Options:AddSlider(layout, L["Distance from the edge"], Get("edgeIconInset"),
    metrics.EDGE_ICON_INSET_MIN, metrics.EDGE_ICON_INSET_MAX, Set("edgeIconInset"),
    L["How far inside the map's edge the icons wait, in pixels."])

  Options:AddHeading(layout, L["Pulses"], "HEADER")
  Options:AddSlider(layout, L["Pulse every (seconds)"], Get("pulseInterval"),
    metrics.PLAYER_PULSE_INTERVAL_MIN, metrics.PLAYER_PULSE_INTERVAL_MAX, Set("pulseInterval"),
    L["How often a ring pulses in towards your arrow to catch the eye."])
  Options:AddCheckbox(layout, L["Pulse group members"], Get("groupPulse"),
    SetChecked("groupPulse"), L["Each party or raid member's icon pulses every few seconds, "
      .. "so they are easy to find."])

  Options:AddHeading(layout, L["Saved data"], "HEADER")
  Options:AddButton(layout, L["Remove all pins"], function()
    Confirm(L["Remove every pin you dropped on the map, for all your characters?"],
      function()
        Module:ClearPins()
      end)
  end, L["Removes every pin you dropped on the map (Shift-click), after asking. Pins are kept "
    .. "for all your characters, whatever the profile."])
  Options:AddButton(layout, L["Forget this character's flight paths"], function()
    Confirm(L["Forget the flight paths this character is known to have?"], function()
      Module:ForgetKnownFlightPaths()
    end)
  end, L["After asking: the map shows flight paths this character has not been seen to know "
    .. "as undiscovered; the next flight master you talk to notes them again."])

  -- Last on the page: an addon is only known once its icons have been on the map, so those
  -- found later are added under the others each time the page shows.
  Options:AddHeading(layout, L["Other addons' icons"], "HEADER")
  Options:AddDescription(layout, L["Icons other addons put on the map. Each addon found so far "
    .. "has its own settings below; until you change one, it follows these. The map draws "
    .. "GatherMate2's, HandyNotes', RareScanner's and Wuber's icons itself, so it can size them; other "
    .. "addons' icons keep the size their addon gives them."])
  -- The addons below with no setting of their own follow these two, so their controls are set
  -- again as these change.
  Options:AddSlider(layout, L["All other addons' icons (%)"], Get("addonIconScale"),
    metrics.ADDON_ICON_SCALE_MIN, metrics.ADDON_ICON_SCALE_MAX, function(scale)
      Module:SetMapSetting("addonIconScale", scale)
      Options:RefreshPages()
    end,
    L["The size of GatherMate2, HandyNotes, RareScanner and Wuber icons on the map, in percent of "
      .. "their own, where the addon has no size of its own set below."])
  Options:AddStepSliders(layout, GetStopNames(stops), { {
    label = L["Hide when zoomed out past"],
    get = function()
      return GetStopIndex(stops, Module.db.hideZoom.addons)
    end,
    set = function(index)
      Module:SetHideZoom("addons", stops[index].key)
      Options:RefreshPages()
    end,
    tooltip = L["Slide to where other addons' icons hide as the map zooms out, where the addon "
      .. "has no zoom of its own set below. GatherMate2, HandyNotes and RareScanner icons "
      .. "always hide past a zone, as on their own maps."],
  } })
  local listed = {}
  local function AddNewAddons()
    for _, name in ipairs(ns.Legend:GetAddons()) do
      if not listed[name] then
        listed[name] = true
        AddAddonSettings(layout, name)
      end
    end
    Options:SetPageHeight(panel, layout.offset)
  end
  AddNewAddons()
  panel:HookScript("OnShow", AddNewAddons)
end

-- Registers the map's pages with the options window, after the General and Profile pages:
-- navigation and icons. Its own general settings are on the General page (AddGeneralSettings).
function Module:RegisterOptionsPage()
  local icons = ns.Style.Options.NAV_ICONS
  ns.Options:RegisterPage("MapNavigation", L["Navigation"], BuildNavigationPage,
    icons.navigation)
  ns.Options:RegisterPage("MapIcons", L["Icons"], BuildIconsPage, icons.icons)
end
