local addonName, ns = ...

-- The addon's look is Blizzard's own: every factory here builds on a stock template, font object
-- or atlas, so its windows match the default interface. Each part's own sizes, colours and fonts
-- are a table here (Style.Map, Style.QuestLog, Style.Dungeons), so every number has one home.
local Style = {}
ns.Style = Style

Style.Templates = {
  WINDOW = "ButtonFrameTemplate",
  RESIZE_GRIP = "PanelResizeButtonTemplate",
  BUTTON = "UIPanelButtonTemplate",
  CHECKBOX = "UICheckButtonTemplate",
  LIST = "WowScrollBoxList",
  -- Forever's own Camelot panels use the minimal bar for their scrolling lists.
  SCROLL_BAR = "MinimalScrollBar",
  SEARCH_BOX = "SearchBoxTemplate",
  -- A plain scrolling area with Blizzard's scroll bar, for text that runs long (quest details).
  SCROLL_FRAME = "ScrollFrameTemplate",
  -- The tooltip's dark bordered panel, for small panels floating over other content.
  FLOATING_PANEL = "TooltipBackdropTemplate",
  DROPDOWN = "WowStyle1DropdownTemplate",
  -- The settings panel's slider with arrow steppers either side.
  SLIDER = "MinimalSliderWithSteppersTemplate",
  -- Blizzard's plain text edit box.
  EDIT_BOX = "InputBoxTemplate",
  -- Blizzard's red X that hides its parent when clicked.
  CLOSE_BUTTON = "UIPanelCloseButton",
}

Style.Fonts = {
  HEADING = "GameFontNormalLarge",
  HEADER = "GameFontNormal",
  BODY = "GameFontHighlight",
  SMALL = "GameFontHighlightSmall",
  MUTED = "GameFontDisable",
}

Style.Colors = {
  -- AARRGGBB, for the "|c" chat escape in front of the addon's messages.
  CHAT_PREFIX = "ff33ccff",
  -- AARRGGBB, for "|c" escapes on dark panels: done or no longer relevant, such as learned.
  MUTED_HEX = "ff808080",
  -- AARRGGBB, for "|c" escapes naming something in running text on dark panels (a credit's
  -- source), in Blizzard's gold.
  NAME_HEX = "ffffd100",
}

Style.Atlases = {
  -- Blizzard's cave map marker, on the map's "Caves and mines" button.
  CAVES_ICON = "ui-eventpoi-cave",
  -- Blizzard's group finder person, on the map's "Center on me" button.
  CENTER_ICON = "groupfinder-icon-friend",
  -- Blizzard's communities search glass, on the map's "Legend" button.
  LEGEND_ICON = "communities-icon-searchmagnifyingglass",
  -- The map's button that opens the quest log beside it: Blizzard's quest giver mark.
  QUEST_LOG_ICON = "questnormal",
  -- The map's button that opens the dungeons and raids beside it: Blizzard's dungeon map icon.
  DUNGEONS_ICON = "dungeon",
  -- The map's button that opens the settings window: the quest log's gear.
  SETTINGS_ICON = "questlog-icon-setting",
  -- The Auction House's row art: a soft hover highlight and a distinct selected highlight, for
  -- every clickable list row and grid tile (Style:SetUpRowHighlight).
  ROW_HIGHLIGHT = "auctionhouse-ui-row-highlight",
  ROW_SELECTED = "auctionhouse-ui-row-select",
  -- Blizzard's white raid blip, tinted by class for each group member on the map.
  GROUP_MEMBER = "WhiteCircle-RaidBlips",
  -- Blizzard's map pins: one of the player's own, and the active waypoint.
  MAP_PIN = "Waypoint-MapPin-Untracked",
  WAYPOINT = "Waypoint-MapPin-Tracked",
  -- The quest log's heading icons: open a closed heading, close an open one.
  QUEST_EXPAND = "questlog-icon-expand",
  QUEST_COLLAPSE = "questlog-icon-shrink",
  -- Blizzard's badge for the focused (super-tracked) quest, beside its title in the quest log.
  QUEST_FOCUS = "ui-questpoi-questnumber-supertracked",
}

Style.Textures = {
  MINIMAP_BORDER = 136430, -- interface/minimap/minimap-trackingborder
  -- The minimap's own border sheet (its ring, with and without the north marker).
  MINIMAP_FRAME = 8026705, -- interface/hud/uiminimapc60
  MINIMAP_HIGHLIGHT = 136477, -- interface/minimap/ui-minimap-zoombutton-highlight
  SETTINGS_ICON = 134063, -- interface/icons/inv_misc_gear_01
  BAG_ICON = 7349174, -- interface/icons/ui-hud-actionbar-bag, Blizzard's backpack button
  -- A white disc on clear; the bag button's fill ring sweeps it.
  ROUND_MASK = 130924, -- interface/characterframe/tempportraitalphamask
  PLAYER_ARROW = 136431, -- interface/minimap/minimaparrow
  -- The map's round buttons.
  -- The corpse marker: Blizzard's map draws it from this sheet, cut by Map.CORPSE_TEXCOORD.
  CORPSE = 136441, -- interface/minimap/poiicons
}

-- The check box sounds Blizzard's lists play as an item is picked or ticked (ON), or unticked.
Style.ClickSounds = {
  ON = SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON,
  OFF = SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF,
  -- A book's page turning (the spellbook's), as a page of the book-style panels changes
  -- for another (the quest log beside the map: its list and a quest's details).
  PAGE_TURN = SOUNDKIT.IG_ABILITY_PAGE_TURN,
  -- A map waypoint shared in chat (Shift-click), as Blizzard's map plays it.
  SHARE = SOUNDKIT.UI_MAP_WAYPOINT_CHAT_SHARE,
}
-- Open and close sounds for windows, matching the Blizzard window each kind stands in for.
Style.Sounds = {
  -- Menu-style panels such as settings and the friends list.
  MENU = { open = SOUNDKIT.IG_MAINMENU_OPEN, close = SOUNDKIT.IG_MAINMENU_CLOSE },
  -- Character-style panels.
  CHARACTER = {
    open = SOUNDKIT.IG_CHARACTER_INFO_OPEN,
    close = SOUNDKIT.IG_CHARACTER_INFO_CLOSE,
  },
  -- The world map.
  MAP = { open = SOUNDKIT.IG_QUEST_LOG_OPEN, close = SOUNDKIT.IG_QUEST_LOG_CLOSE },
  -- The quest log.
  QUEST_LOG = { open = SOUNDKIT.IG_QUEST_LOG_OPEN, close = SOUNDKIT.IG_QUEST_LOG_CLOSE },
}

Style.Window = {
  DEFAULT_WIDTH = 640,
  DEFAULT_HEIGHT = 480,
  MIN_WIDTH = 360,
  MIN_HEIGHT = 240,
  MAX_WIDTH = 1600,
  MAX_HEIGHT = 1200,
  -- Blizzard's own panels (merchant, character, map) sit in MEDIUM; HIGH and DIALOG belong to
  -- the quantity box and confirmation pop-ups, which must stay above windows.
  STRATA = "MEDIUM",
  -- Space between the inset's edge and the content inside it.
  PADDING = 8,
  -- Resize grip position, tucked inside the bottom-right corner of the border.
  GRIP_OFFSET_X = -4,
  GRIP_OFFSET_Y = 4,
  -- How far above its window the grip sits, over everything in the window (the map's controls
  -- are 120 levels up), so nothing ever covers it or takes its clicks.
  GRIP_LEVEL = 500,
}

Style.Layout = {
  SPACING = 6,
  -- A list's scroll bar (Blizzard's MinimalScrollBar, 8px wide) sits this far right of the list,
  -- and keeps this margin from whatever is right of it.
  SCROLLBAR_SPACING = 6,
  SCROLLBAR_WIDTH = 8,
  SCROLLBAR_MARGIN = 6,
}
-- Room kept on the right of a scrolling area for its scroll bar and the margins either side of
-- it. Every module leaves this beside its lists (CLAUDE.md section 6).
Style.Layout.SCROLLBAR_GAP = Style.Layout.SCROLLBAR_SPACING + Style.Layout.SCROLLBAR_WIDTH
  + Style.Layout.SCROLLBAR_MARGIN

-- Menus that close by themselves (Style:AutoClose): after this many seconds with the pointer off
-- them, checked this often while they are open.
Style.Popups = {
  AUTO_CLOSE_SECONDS = 8,
  CHECK_SECONDS = 0.5,
}

-- A search with suggestions (Style:CreateSuggestionSearch: the map's place search, the work order
-- form's item search): the most suggestions shown at once, and the size of a suggestion's icon.
Style.Suggestions = {
  MAX_ROWS = 8,
  ICON_SIZE = 18,
}

-- The spellbook look (Forever's spellbook: Blizzard's two-page parchment book, its ink, fonts and
-- entry art), for windows written as a book (the dungeons and raids). Made with
-- Style:CreateSpellbookPage, CreateSpellbookText, AddSpellbookHeading and SetSpellbookEntry.
Style.Spellbook = {
  -- The book's two halves: Blizzard's spellbook pages (atlases spellbook-page-left-c60 and
  -- -right-c60), cropped below the dark leather band across their tops (measured: the book's top
  -- rim starts at texel 51 of the 1024 files; the pages are texels 1-811 x 1-683).
  PAGE_RIGHT_FILE = 8116698, -- interface/spellbook/spellbookbackgroundpagerightc60
  PAGE_TEXCOORD = { 1 / 1024, 811 / 1024, 51 / 1024, 683 / 1024 },
  -- Where a page's own content sits on its half of the book (inside the page art's edges).
  PAGE_INSET_LEFT = 42,
  PAGE_INSET_RIGHT = 26,
  PAGE_INSET_TOP = 30,
  PAGE_INSET_BOTTOM = 28,
  -- How far a list's scroll bar sits out past a page's writing area, into its blank margin (the
  -- list's right edge moves with it, keeping Style.Layout.SCROLLBAR_GAP between them).
  SCROLLBAR_SHIFT = 12,
  -- The spellbook's ink (SPELLBOOK_FONT_COLOR when the game has one), and the share of full
  -- strength a thing not reached yet is drawn at, as the spellbook draws spells not learned.
  TEXT_COLOR = { 0.24, 0.14, 0.05 },
  INACTIVE_ALPHA = 0.6,
  -- The spellbook's fonts: a page's title, an entry's name, an entry's second line.
  FONT_TITLE = "SystemFont_Huge2",
  FONT_NAME = "SystemFont_Large",
  FONT_DETAIL = "SystemFont_Med1",
  -- A heading: its text, the spellbook's line under it and the gap round them.
  DIVIDER_ATLAS = "spellbook-divider",
  DIVIDER_HEIGHT = 11,
  HEADING_GAP = 6,
  -- An entry (a spell-like row): its height, its icon in the spellbook's frame (the frame's art is
  -- not centred on the icon, so it is anchored off by these texels, as Blizzard does), and the
  -- gap between its icon and its text.
  ENTRY_HEIGHT = 54,
  ENTRY_ICON_SIZE = 36,
  ENTRY_ICON_FRAME_ATLAS = "spellbook-item-iconframe",
  ENTRY_ICON_FRAME_INACTIVE_ATLAS = "spellbook-item-iconframe-inactive",
  ENTRY_ICON_MASK_ATLAS = "spellbook-item-spellicon-mask",
  ENTRY_ICON_FRAME_OFFSETS = { -11, 1, 1, -7 },
  ENTRY_TEXT_GAP = 12,
  -- The gap between an entry's name and its second line, which sit either side of the icon's
  -- middle so the text is centred on the icon.
  ENTRY_LINE_GAP = 2,
  -- How far an entry's text sits under the icon's middle: the frame's art hangs 7 below the
  -- icon (ENTRY_ICON_FRAME_OFFSETS), so the frame's visible middle is lower than the icon's.
  ENTRY_TEXT_DROP = 3,
}

-- The options window (Options.lua): its first and least size; its navigation column (width, row
-- height, the text's inset, the gap above a group's heading); and its pages: their inset in the
-- scrolling area, the column labels sit in, the gaps between rows, under a heading and above a
-- section, how far controls sit in under a heading, how wide wrapped text runs, the line under a
-- section heading (height, r, g, b, a), the profile name box and dropdowns, the export panel (and
-- how far above the window it sits), how long a button waits for its second, confirming click
-- (seconds), and the installed modules list: its columns' offsets and the Loaded checkmark's size.
Style.Options = {
  -- The window's one size (it does not resize): the navigation column beside the widest row
  -- (indent, label, slider) and the scroll bar. A saved size is clamped to it (Movers clamps to
  -- the resize bounds).
  WINDOW_WIDTH = 800,
  WINDOW_HEIGHT = 560,
  NAV_WIDTH = 180,
  NAV_ROW_HEIGHT = 26,
  NAV_TEXT_INSET = 12,
  -- Each page's icon in the navigation column: its size, and the crop of an icon file's border
  -- (an atlas is drawn whole). The pages' icons, Blizzard atlases unless noted, checked by
  -- exporting them: the quest log's gear, the auctioneer's coins, the quest log's map scroll,
  -- the bag button's own bag (Textures.BAG_ICON), the quest "!", the profession book and the
  -- banker's coin sacks.
  NAV_ICON_SIZE = 16,
  -- A search result's row on the search results page: its height, and its text's inset from the
  -- row's top and bottom (the setting's name over its page and section).
  RESULT_ROW_HEIGHT = 36,
  RESULT_TEXT_INSET = 3,
  NAV_ICON_TEXCOORD = { 0.08, 0.92, 0.08, 0.92 },
  NAV_ICONS = {
    general = "questlog-icon-setting",
    -- The search results: the communities search glass (Style.Atlases.LEGEND_ICON).
    search = "communities-icon-searchmagnifyingglass",
    credits = "questlog-storylineicon",
    -- The map's own icons (Style.Atlases): the group finder person, the tracked waypoint, a map
    -- pin, and the dungeons button's dungeon.
    profile = "groupfinder-icon-friend",
    navigation = "Waypoint-MapPin-Tracked",
    icons = "Waypoint-MapPin-Untracked",
    questLog = "questnormal",
    dungeons = "dungeon",
  },
  PAGE_INSET = 12,
  -- The addon's page in the game's Options (AddOns): its text's inset from the page's corner.
  GAME_SETTINGS_INSET = 16,
  -- A row's label column, and the width of a page's text, headings' lines and search marks: a
  -- row with a button beside its control (indent, label, a dropdown or text box, spacing and a
  -- button: 14 + 200 + 200 + 6 + 120) ends where the lines end, inside the page.
  LABEL_WIDTH = 200,
  ROW_GAP = 8,
  HEADING_GAP = 6,
  SECTION_GAP = 22,
  CONTROL_INDENT = 14,
  TEXT_WIDTH = 540,
  DIVIDER_HEIGHT = 1,
  DIVIDER_COLOR = { 1, 0.82, 0, 0.3 },
  -- How far Blizzard's text box art reaches left of the box (InputBoxVisualTemplate's left edge
  -- at x = -5): the box sits this far in, so its art lines up with the dropdowns above and below.
  EDIT_BOX_ART_INSET = 5,
  DROPDOWN_WIDTH = 200,
  CONFIRM_SECONDS = 4,
  -- Step sliders (Options:AddStepSliders): the width of their names' column and of the sliders,
  -- wide enough that the step names over their stops stay apart, and the room under the names.
  STEP_LABEL_WIDTH = 150,
  STEP_SLIDER_WIDTH = 320,
  STEP_NAME_GAP = 2,
}

Style.List = {
  -- Matches the height of Blizzard's list header art.
  ROW_HEIGHT = 22,
  -- The selected highlight's opacity, as on the Auction House's rows.
  SELECTED_ALPHA = 0.8,
}

Style.Button = {
  WIDTH = 120,
  WIDE_WIDTH = 170,
  HEIGHT = 22,
  -- Room around the label of a button sized to its text.
  TEXT_PADDING = 24,
}

Style.Checkbox = {
  SIZE = 26,
}

Style.Toolbar = {
  DROPDOWN_WIDTH = 120,
  SEARCH_HEIGHT = 20,
  -- The search box art sits a few pixels outside its frame on the left.
  SEARCH_INSET = 6,
  -- The search box's hint ("Search quests") until something is typed: lighter than Blizzard's
  -- dim grey, so it reads on the box's dark field.
  PLACEHOLDER_COLOR = { 0.78, 0.78, 0.78 },
}

Style.Slider = {
  WIDTH = 240,
  HEIGHT = 20,
  -- Blizzard's MinimalSliderWithSteppersTemplate: its bar starts this far in from either end
  -- (past the stepper arrows), and its thumb (Minimal_SliderBar_Button) is this wide, so a stop's
  -- middle is TRACK_INSET + THUMB_WIDTH / 2 in, then evenly spaced.
  TRACK_INSET = 19,
  THUMB_WIDTH = 20,
}

-- A panel docked beside the map (the quest log, the dungeons and raids), on a spellbook page
-- (Style:CreateDockedPage): its width (one of the spellbook's two pages), its close button in the
-- page's top-right margin, and the bar its back button sits in, with the button's width.
Style.DockedPage = {
  WIDTH = 490,
  CLOSE_OFFSET = { -12, -4 },
  BAR_HEIGHT = 26,
  BACK_BUTTON_WIDTH = 80,
}

-- The map window: its first size, what is drawn on it, its search panel
-- floating over the map's top-left corner and its round buttons down the top-right corner.
Style.Map = {
  -- Other addons' zone icons (GatherMate2, HandyNotes, RareScanner, the icon libraries') show up
  -- to this zoom (yards per pixel), as those addons show them on zone maps only.
  ADDON_ZONE_MAX_YARDS_PER_PIXEL = 6,
  -- Zoomed in past this many yards per screen pixel, a MapGen level shows instead of the next,
  -- coarser one; levels not listed show up to 2x their own yards per pixel. Level 1 stays on
  -- past that, down to 33% size, as level 2 is 4x coarser.
  LEVEL_MAX_YARDS_PER_PIXEL = { [1] = 3.144 },
  -- The share of the map's width and height on each side drawn from the next coarser level, so
  -- only the middle loads the zoom's own, sharper tiles.
  DETAIL_EDGE_SHARE = 0.2,
  -- Milliseconds per frame the map's layers share for their work (making tiles, listing and
  -- placing icons), tiles first; the rest carries on next frame. The icons always get at least
  -- POINT_BUDGET_MS after the tiles, so a frame of heavy tile work (caves loading) never leaves
  -- them placed for the last frame's zoom, lagging behind the map. The map's first update after
  -- opening keeps to OPENING_BUDGET_MS for all of them, the rest following over the next frames.
  FRAME_BUDGET_MS = 2,
  POINT_BUDGET_MS = 1,
  OPENING_BUDGET_MS = 0.3,
  -- The caves and mines (MapGen's underground layer, in the cave view) show only zoomed in to
  -- this many yards per pixel or closer, fading in and out over CAVE_FADE_SECONDS as the zoom
  -- crosses it; each cave tile also fades in as it loads.
  CAVE_MAX_YARDS_PER_PIXEL = 7.5,
  CAVE_FADE_SECONDS = 0.25,
  -- The range of the cave distance setting (caveZoomPercent, percent of the limit above).
  CAVE_ZOOM_PERCENT_MIN = 40,
  CAVE_ZOOM_PERCENT_MAX = 200,
  -- The zooms the map can open at on its first opening (openZoom): close is the minimap's
  -- detail (MapGen level 1), the others the zoom stops' (ZOOM_STOPS).
  OPEN_ZOOMS = {
    { key = "close", level = 1 },
    { key = "town", yardsPerPixel = 3 },
    { key = "zone", yardsPerPixel = 6 },
    { key = "region", yardsPerPixel = 12 },
    { key = "continent", yardsPerPixel = 30 },
  },
  -- The ranges of the mouse wheel's zoom settings: percent per notch, and the glide's speed.
  ZOOM_STEP_PERCENT_MIN = 5,
  ZOOM_STEP_PERCENT_MAX = 100,
  ZOOM_SPEED_MIN = 4,
  ZOOM_SPEED_MAX = 30,
  -- The ranges of the search's pulse count, and of other addons' icon size (percent).
  PLACE_PULSE_COUNT_MIN = 0,
  PLACE_PULSE_COUNT_MAX = 5,
  ADDON_ICON_SCALE_MIN = 50,
  ADDON_ICON_SCALE_MAX = 200,
  DEFAULT_WIDTH = 960,
  DEFAULT_HEIGHT = 680,
  -- How far a panel docked beside the map (DockPanel) slides in under the window's right edge,
  -- so its own frame's corners hide under the window's border.
  DOCK_OVERLAP = 12,
  -- Seconds a docked panel takes to slide out from under the window as it opens (the window
  -- moving aside the same while), and the share of the panel's width the window moves left
  -- (shiftForPanels).
  DOCK_SLIDE_SECONDS = 0.25,
  -- Taking the map somewhere (a search, the quest log's or the journal's location card) flies
  -- there in one smooth sweep, zooming out and back in while it pans (van Wijk and Nuij's
  -- smooth zooming path): FLY_CURVATURE is how far out it goes (higher: further out, less pan
  -- at close zoom), and it lasts FLY_SECONDS_PER_LENGTH for each unit of the path's length,
  -- between FLY_MIN_SECONDS and FLY_MAX_SECONDS, eased in and out.
  FLY_CURVATURE = 1.4,
  FLY_SECONDS_PER_LENGTH = 0.4,
  FLY_MIN_SECONDS = 0.5,
  FLY_MAX_SECONDS = 2.5,
  -- The MapGen level (detail) the map opens at on a shared map pin clicked in chat.
  WAYPOINT_LEVEL = 0,
  -- The travelSpeed setting's range, in percent of the usual speed.
  TRAVEL_SPEED_MIN = 50,
  TRAVEL_SPEED_MAX = 200,
  DOCK_SHIFT_SHARE = 0.5,
  -- Default sizes of the player arrow and group members' blips; each is a setting, between
  -- ICON_SIZE_MIN and ICON_SIZE_MAX.
  ARROW_SIZE = 40,
  GROUP_MEMBER_SIZE = 10,
  -- The group members' size before it was made smaller; settings still on it move to the new one.
  OLD_GROUP_MEMBER_SIZE = 22,
  ICON_SIZE_MIN = 8,
  ICON_SIZE_MAX = 64,
  -- The player's pins, the waypoint and the corpse: their size, and the corpse's cut of its sheet.
  MARKER_SIZE = 24,
  CORPSE_TEXCOORD = { 0.56640625, 0.6328125, 0.001953125, 0.03515625 },
  -- The map's opacity while the player moves, in percent: the range of its setting.
  FADE_OPACITY_MIN = 10,
  FADE_OPACITY_MAX = 100,
  -- The map art's brightness setting's range, in percent (the map's brightness setting).
  BRIGHTNESS_MIN = 30,
  BRIGHTNESS_MAX = 100,
  -- The water behind the map's tiles, #3C607E as r, g, b (0-1).
  SEA_COLOR = { 0x3C / 255, 0x60 / 255, 0x7E / 255 },
  -- The drawings on the open sea, as on an old chart: each one's art (a file in Media), its
  -- middle (atlas yards east and south) and how many yards across it is. Both clear of land.
  SEA_ART_PATH = "Interface/AddOns/Jukahama_Map/Media/",
  SEA_ART = {
    { "Map_Maelstrom", 33200, 17500, 9500 }, -- between the continents
    { "Map_Compas", 27500, 26500, 7000 },    -- south-east of Kalimdor
  },
  -- What draws over what, as frame levels above the map's own (its tiles sit at 1-2). Other
  -- addons' icons are brought into a band ADDON_ICON_BAND levels deep, keeping their own order,
  -- so the player, the group and the map's controls always draw over them.
  -- Above the map's four tile canvases (MapTiles.lua: levels 1 to 4).
  FRAME_LEVELS = {
    GATHER_NODES = 5,
    PLACES = 6,
    ADDON_ICONS = 7,
    ADDON_ICON_BAND = 100,
    QUESTS = 108,
    MARKERS = 109,
    PLAYER = 111,
    -- The player's arrow, its ring and pulses: over the group on the world map, and over the
    -- instance view's markers (its own level and 6 above) in the player's own instance.
    PLAYER_ARROW = 112,
    INSTANCE_PLAYER = 121,
    -- The instance view (MapInstance.lua), over the whole world map in dungeons and raids.
    INSTANCE = 115,
    -- Over the instance view's floors, markers and player (its own level and 6 above).
    CONTROLS = 122,
  },
  -- The instance view: the parchment behind the floor maps (MapGen's 226, 214, 180, which its
  -- pieces fade into), how dim the floors under the one on show are drawn, and how far past its
  -- finest level a dungeon zooms in (a share of that level's yards per pixel).
  INSTANCE_PARCHMENT = { 226 / 255, 214 / 255, 180 / 255, 1 },
  INSTANCE_FLOOR_DIM = 0.55,
  INSTANCE_ZOOM_IN_FACTOR = 0.25,
  -- The player arrow's ring and its pulses show in their own instance (as well as on the view's
  -- edge) once more than this share of the whole dungeon fits the view (zoomed out so far that the
  -- arrow is easily missed).
  INSTANCE_RING_ZOOM_SHARE = 0.5,
  -- The instance view's markers: Blizzard's minimap icons for a door and a boss.
  INSTANCE_ENTRANCE_ATLAS = "poi-door",
  INSTANCE_BOSS_ATLAS = "dungeonskull",
  -- A boss with a known model shows it as Blizzard's map pins do (EncounterJournalPinTemplate):
  -- a round portrait of its creature inside the Adventure Guide's ring (a 50 x 49 ring round a
  -- 36 portrait), this many times the place icon size, glowing with the ring's own highlight.
  INSTANCE_BOSS_RING_FILE = 522972, -- interface/encounterjournal/ui-encounterjournaltextures
  INSTANCE_BOSS_RING_TEXCOORD = { 0.84960938, 0.97070313, 0.42871094, 0.48828125 },
  INSTANCE_BOSS_GLOW_TEXCOORD = { 0.68945313, 0.81054688, 0.33300781, 0.39257813 },
  INSTANCE_BOSS_PORTRAIT_SHARE = 36 / 50,
  -- A rare mob's ring: the same ring, desaturated, with a cool tint for silver.
  INSTANCE_RARE_RING_COLOR = { 0.92, 0.94, 1 },
  INSTANCE_BOSS_SCALE = 2,
  -- The instance view's floor buttons, stacked top floor highest: each rectangle's size, how
  -- much it grows under the pointer, the gap between rows, the room for its name (1F, 2F...),
  -- its colour (r, g, b, a), the floor on show's, and its glow under the pointer (added).
  INSTANCE_FLOOR_BUTTON = {
    WIDTH = 44,
    HEIGHT = 12,
    GROW = 1.3,
    GAP = 4,
    LABEL_WIDTH = 24,
    COLOR = { 0.45, 0.38, 0.26, 1 },
    SELECTED_COLOR = { 1, 0.82, 0, 1 },
    HOVER_COLOR = { 1, 1, 1, 0.25 },
  },
  -- The wing picker in an instance made of wings (Scarlet Monastery), above the floor buttons: a
  -- row per wing (and the whole instance), its size and gap, and its glow under the pointer.
  INSTANCE_WING_BUTTON = {
    WIDTH = 140,
    HEIGHT = 18,
    GAP = 2,
    HOVER_COLOR = { 1, 1, 1, 0.15 },
  },
  -- Going out of a dungeon's map to the world map shows a square this many yards wide round its
  -- entrance.
  DUNGEON_EXIT_YARDS = 1500,
  SEARCH_WIDTH = 280,
  -- Gap between the map's edges and the panels and buttons floating over it.
  EDGE_OFFSET = 10,
  -- How far inside the map's edge the player and group icons are held while their unit is off
  -- the map on show (pixels, beyond half the icon's size): the default and the setting's range.
  EDGE_ICON_INSET = 80,
  EDGE_ICON_INSET_MIN = 0,
  EDGE_ICON_INSET_MAX = 100,
  -- The gold ring round the player arrow while it is held on the edge (the minimap's border):
  -- its inside as a percentage of the arrow's size, the default and the setting's range.
  PLAYER_RING_SIZE = 163,
  PLAYER_RING_SIZE_MIN = 30,
  PLAYER_RING_SIZE_MAX = 200,
  -- The ring's art (Textures.MINIMAP_BORDER) cropped to a square round its measured middle
  -- (texels 4-37 x 3.25-36.25 of its 64), so it centres on the arrow; its clear inside is this
  -- share of its width. The round buttons' hover glow, cropped to its art (texels 3-29 x 2-28 of
  -- its 32), covers the same square.
  PLAYER_RING_TEXCOORD = { 4 / 64, 37 / 64, 3.25 / 64, 36.25 / 64 },
  PLAYER_RING_INSIDE = 0.625,
  -- The map's ring round the player is the minimap's own border, without its north marker
  -- (atlas ui-hud-minimap-frame-circle-c60 in Textures.MINIMAP_FRAME), cropped to its ring
  -- (texels 278-488 x 23-233 of the 512 sheet, measured: centred, 210 wide); its clear inside is
  -- this share of its width (94 of 105 texels).
  PLAYER_FINDER_TEXCOORD = { 278 / 512, 488 / 512, 23 / 512, 233 / 512 },
  PLAYER_FINDER_INSIDE = 94 / 105,
  -- Its inner highlight, filling the ring's clear inside: a ring brightest at its edge and fading
  -- inwards (measured: centred in its 46 texels), drawn white (desaturated) and in its own blue
  -- while the pointer is on the ring.
  PLAYER_FINDER_HIGHLIGHT_ATLAS = "Artifacts-PerkRing-Highlight",
  -- The minimap's north pointer (atlas ui-hud-minimap-frame-pointer-c60, drawn on the ring's own
  -- square), cropped to the triangle (texels 113-144 x 268-289 of the sheet, measured): its width
  -- and height as shares of the ring's width (31 and 21 of 210 texels). Its base sits on the
  -- ring's inner edge (PLAYER_FINDER_INSIDE) and its tip points out; its size is a setting, a
  -- percentage of its own, with the default and range below.
  PLAYER_FINDER_POINTER_TEXCOORD = { 113 / 512, 144 / 512, 268 / 512, 289 / 512 },
  PLAYER_FINDER_POINTER_WIDTH = 31 / 210,
  PLAYER_FINDER_POINTER_HEIGHT = 21 / 210,
  PLAYER_POINTER_SIZE = 180,
  PLAYER_POINTER_SIZE_MIN = 50,
  PLAYER_POINTER_SIZE_MAX = 300,
  -- While the arrow is held on the edge, a copy of its ring pulses in onto it: from this many
  -- times its size, over PLAYER_PULSE_SECONDS, every PLAYER_PULSE_INTERVAL seconds (a setting,
  -- between its MIN and MAX). It fades in, and starts fading out once its inside is this share of
  -- the ring's width (PLAYER_PULSE_END_GAP) beyond the ring's edge, just before it reaches the
  -- ring; it is gone as it settles onto it, so it seems to sink into the ring.
  PLAYER_PULSE_START_SCALE = 3,
  PLAYER_PULSE_END_GAP = 0.05,
  -- The ring (and its pulses) also shows wherever the map is zoomed out past this (yards per
  -- pixel: beyond a zone), where the arrow is easily missed.
  PLAYER_RING_MIN_YARDS_PER_PIXEL = 6,
  -- Seconds the ring takes to fade in as it appears, and out as it goes.
  PLAYER_RING_FADE_SECONDS = 0.15,
  PLAYER_PULSE_SECONDS = 0.64,
  -- A place picked in the search gets this many of the same pulses landing on it, one after
  -- another: rings PLACE_PULSE_SIZE wide as they land, from PLAYER_PULSE_START_SCALE times that,
  -- fading out over the last PLACE_PULSE_FADE_OUT share of each.
  PLACE_PULSE_COUNT = 3,
  PLACE_PULSE_SIZE = 40,
  PLACE_PULSE_FADE_OUT = 0.35,
  PLAYER_PULSE_INTERVAL = 2,
  PLAYER_PULSE_INTERVAL_MIN = 1,
  PLAYER_PULSE_INTERVAL_MAX = 10,
  -- A larger copy of each group member's blip pulses in onto it, every this many seconds.
  GROUP_PULSE_INTERVAL = 3,
  -- The pulse's size, as a share of the blip's (it shrinks to this from PLAYER_PULSE_START_SCALE
  -- times it).
  GROUP_PULSE_SCALE = 1.5,
  PLAYER_RING_GLOW_TEXCOORD = { 3 / 32, 29 / 32, 2 / 32, 28 / 32 },
  SEARCH_PADDING = 8,
  -- A switched-off toggle's icon is dimmed to this brightness, besides being greyed out.
  OFF_ICON_BRIGHTNESS = 0.5,
  -- The map's resize grip sits further in from the window's corner than other windows' (over the
  -- map, off the border), so it is seen to resize the map; the filter button at the foot of the
  -- buttons' column stands this far up from the map's bottom, clear of it.
  GRIP_OFFSET_X = -12,
  GRIP_OFFSET_Y = 12,
  LEGEND_RAISE = 34,
  -- The round buttons down the map's top-right corner are the ring buttons' art
  -- (Style:CreateRoundButton) at this scale.
  BUTTON_SCALE = 1.3,
  -- The settings gear in the title bar: its gap left of the close button, and its hover glow
  -- (Blizzard's UIPanelIconDropdownButtonTemplate's).
  SETTINGS_GAP = 8,
  SETTINGS_GLOW_ALPHA = 0.4,
  -- Places drawn on the map (flight paths; their default size, a setting too), and the legend
  -- panel that lists them with a smaller copy of each icon.
  POINT_SIZE = 20,
  -- The legend panel is a compact list sized to its names: rows this tall, with this gap between
  -- checkbox, icon and name, and under the title.
  LEGEND_ROW_HEIGHT = 20,
  LEGEND_GAP = 4,
  -- The debug panel's (/jmap debug-map) level dropdown, wide enough for "Level 9 (99.99 yd/px)".
  DEBUG_DROPDOWN_WIDTH = 190,
  LEGEND_ICON_SIZE = 16,
  -- GatherMate2's nodes: the size its own world map draws them at, before its scale setting.
  GATHER_NODE_SIZE = 12,
  -- HandyNotes' notes, at the size its own world map draws them before its scale settings, and
  -- RareScanner's copied icons.
  HANDYNOTES_NODE_SIZE = 12,
  RARE_NODE_SIZE = 20,
  -- Wuber's drivers.
  WUBER_NODE_SIZE = 20,
  -- The zooms a kind of marker can be hidden past (the map options' "Hide when zoomed out
  -- past"), in order, each the most zoomed-out view (yards per pixel) it still shows at: a town
  -- fills the map, a zone, a region of zones, a continent; "never" has none.
  ZOOM_STOPS = {
    { key = "town", yardsPerPixel = 3 },
    { key = "zone", yardsPerPixel = 6 },
    { key = "region", yardsPerPixel = 12 },
    { key = "continent", yardsPerPixel = 30 },
    { key = "never" },
  },
  -- A townsfolk or dungeon picked in the search is shown in a square this many yards wide. The
  -- suggestions are sorted by distance again this often (seconds) while the map is open, once
  -- the player has moved this many yards.
  SEARCH_POINT_YARDS = 300,
  SEARCH_RESORT_SECONDS = 0.5,
  -- How often, at most, the coordinates ask the game for the player's and the cursor's zone
  -- position while either moves (each answer is a new table).
  COORDINATES_SECONDS = 0.1,
  -- Seconds a map icon takes to fade in as it appears, or out as it goes (its zoom reached or
  -- passed, panned into or out of view, or switched in the filter).
  ICON_FADE_SECONDS = 0.25,
  SEARCH_RESORT_YARDS = 5,
  -- Blizzard's minimap tracking icons for dungeon and raid entrances.
  DUNGEON_ATLAS = "dungeon",
  RAID_ATLAS = "raid",
  -- Ports' icons by the faction their boats or zeppelins serve (N: both): Blizzard's round
  -- transport icons from its maps, in the faction's colour; the legend shows the neutral one.
  PORT_ICONS = {
    A = "taxinode_continent_alliance",
    H = "taxinode_continent_horde",
    N = "taxinode_continent_neutral",
  },
  PORT_ATLAS = "taxinode_continent_neutral",
  -- Each townsfolk kind's icon (MapPlaces.lua): Blizzard's minimap tracking atlas where the game
  -- has one, else an item or spell icon, cropped by ICON_TEXCOORD to inside its border.
  PLACE_ICONS = {
    auctioneers = { atlas = "auctioneer" },
    bankers = { atlas = "banker" },
    innkeepers = { atlas = "innkeeper" },
    mailboxes = { atlas = "mailbox" },
    stableMasters = { atlas = "stablemaster" },
    guildMasters = { texture = 135026 }, -- interface/icons/inv_shirt_guildtabard_01
    battlemasters = { atlas = "battlemaster" },
    classTrainers = { atlas = "class" },
    professionTrainers = { atlas = "profession" },
    weaponMasters = { texture = 135274 }, -- interface/icons/inv_sword_04
    ridingTrainers = { texture = 132261 }, -- interface/icons/ability_mount_ridinghorse
    petTrainers = { texture = 132164 }, -- interface/icons/ability_hunter_beasttaming
    repair = { atlas = "repair" },
    ammo = { atlas = "ammunition" },
    food = { atlas = "food" },
    reagents = { atlas = "reagents" },
    poisons = { atlas = "poisons" },
    tradeSupplies = { texture = 132889 }, -- interface/icons/inv_fabric_linen_01
    weapons = { texture = 132395 }, -- interface/icons/inv_axe_04
    armor = { texture = 132624 }, -- interface/icons/inv_chest_chain
    generalGoods = { texture = 133639 }, -- interface/icons/inv_misc_bag_10
  },
  ICON_TEXCOORD = { 0.08, 0.92, 0.08, 0.92 },
  -- The space between the legend panel's columns, between two sections in a column (Travel over
  -- Townsfolk), and between its rows; it and the addon drawer sit this many levels above their
  -- round button.
  LEGEND_COLUMN_GAP = 40,
  LEGEND_SECTION_GAP = 12,
  LEGEND_ROW_SPACING = 4,
  PANEL_LEVEL_OFFSET = 5,
  -- The drawer of other addons' map buttons: its icon (a lockbox), its
  -- columns and the size of a cell.
  ADDON_DRAWER_ICON = 644388, -- interface/icons/inv_misc_lockboxghostiron
  ADDON_DRAWER_COLUMNS = 4,
  ADDON_DRAWER_CELL_SIZE = 36,
}
-- The quest log window: its first size, its quest list, and the card
-- showing where the selected quest's objective is.
Style.QuestLog = {
  DEFAULT_WIDTH = 900,
  DEFAULT_HEIGHT = 640,
  MIN_WIDTH = 700,
  MIN_HEIGHT = 460,
  LIST_WIDTH = 300,
  -- A zone heading and a quest in the list.
  HEADER_HEIGHT = 24,
  QUEST_HEIGHT = 20,
  -- A quest's level starts under its zone heading's name: past the heading's open/close icon
  -- (ICON_SIZE) and the gap after it (Style.Layout.SPACING).
  QUEST_INDENT = 20,
  -- The room between a quest's level tag ([40]) and its title.
  LEVEL_GAP = 4,
  -- A line of a quest's objectives under it, a heading's open/close icon, and a quest's track box.
  OBJECTIVE_HEIGHT = 14,
  -- Room after each quest's objectives, so quests stand apart.
  QUEST_GAP = 6,
  ICON_SIZE = 14,
  -- The location card above the quest details, and the map scale it shows (a MapGen level).
  CARD_HEIGHT = 150,
  CARD_LEVEL = 2,
  -- The map's detail when the card opens it on the quest: level 0, its finest, the most zoomed in.
  MAP_LEVEL = 0,
  CARD_PADDING = 4,
  -- Where Blizzard's quest giver portrait hangs beside the window, as on its pop-up quest window.
  PORTRAIT_OFFSET_X = 1,
  PORTRAIT_OFFSET_Y = -42,
  -- The card's location label: the dark band behind it, and the band's margin round the text.
  LABEL_BACKDROP_ALPHA = 0.6,
  LABEL_PADDING = 4,
  -- How much the card brightens under the pointer.
  CARD_HOVER_ALPHA = 0.12,
  -- Blizzard's quest text colours for its parchment (dark ink), which the details sit on.
  TEXT_MATERIAL = "Parchment",
  -- On the page docked beside the map (Style.DockedPage) the list is written in a near-black ink (darker than the spellbook's, so it reads
  -- clearly over the parchment), and text has no shadow. A quest's level tag alone keeps its
  -- difficulty's colour, in inks of its own that stand out on parchment (Blizzard's are made for
  -- dark panels: its yellow vanishes on the page), by Enum.RelativeContentDifficulty: trivial
  -- grey, easy green, fair a dark mustard (a light yellow is lost on the page), difficult
  -- orange, impossible red.
  INK_COLOR = { 0.1, 0.06, 0.02 },
  -- A quest's title and level there have a shadow: its offset (x, y), and its colour (r, g, b,
  -- a) under the title (soft, a little under the dungeons' item names' on parchment)
  -- and under the level (stronger, so the difficulty's colour stands off the page).
  INK_SHADOW_OFFSET = { 1, -1 },
  INK_TITLE_SHADOW_COLOR = { 0, 0, 0, 0.15 },
  INK_LEVEL_SHADOW_COLOR = { 0, 0, 0, 0.8 },
  INK_DIFFICULTY_COLORS = {
    [0] = { 0.32, 0.3, 0.26 },
    [1] = { 0.04, 0.47, 0.04 },
    [2] = { 0.52, 0.4, 0 },
    [3] = { 0.77, 0.3, 0 },
    [4] = { 0.7, 0.03, 0.03 },
  },
  -- There the sizes step down from a zone's heading (14) to a quest's title (12) to its
  -- objectives and status (Fonts.SMALL, 10), so the page reads in that order, at the sizes of
  -- the dungeon list beside the map.
  INK_HEADER_FONT = "SystemFont_Med3",
  INK_QUEST_FONT = "SystemFont_Med1",
}

-- The round buttons' ring: the minimap buttons' gold ring, cropped to
-- a square round its measured middle (Map.PLAYER_RING_TEXCOORD; its clear inside is
-- Map.PLAYER_RING_INSIDE of its width), with every layer centred on the button.
Style.RingButton = {
  SIZE = 32,
  -- The ring: Blizzard's day/night indicator's on the minimap (Blizzard_Minimap's Diel.lua,
  -- atlas UI-HUD-Minimap-Frame-Cycle), taken from its sheet by texels (the 2x sheet
  -- interface/hud/uiminimap2xc60, 1024 square: texels 509-593 x 557-641), as the atlas name the
  -- client lists for it does not load. Centred in its art (measured: its solid band spans 67 of
  -- the art's 84 texels, its hole 59). Drawn this big, its band is the button's size.
  RING_FILE = 8026708,
  RING_TEXCOORD = { 509 / 1024, 593 / 1024, 557 / 1024, 641 / 1024 },
  RING_SIZE = 40,
  -- The dark disc under the ring, a little wider than its hole (28 at this size), so the ring
  -- covers its edge. An icon fills it all.
  FILL_SIZE = 30,
  -- An atlas (a shape drawn on clear, such as the map's buttons' quest mark) is drawn this big in
  -- the disc, inside the ring's hole, rather than filling it as a square icon does.
  ATLAS_ICON_SIZE = 20,
  DISC_COLOR = { 0, 0, 0, 0.8 },
}

-- Trims the baked-in border off standard 64x64 spell and item icons in a round button.
Style.Minimap = {
  ICON_TEXCOORD = { 0.08, 0.92, 0.08, 0.92 },
}

-- The dungeons and raids beside the map: its pages' own sizes, its side tabs' art.
Style.Dungeons = {
  -- How long a search waits for more item names to arrive before searching again with them.
  ITEM_NAMES_SEARCH_SECONDS = 0.25,
  -- A boss's header on the dungeon page: its row's height, and its portrait (the Adventure
  -- Guide's art, a little over half the guide's size, raised this far so its foot stands on the
  -- line's stroke), with the guide's question mark for a boss it has none of.
  BOSS_ROW_HEIGHT = 72,
  BOSS_PORTRAIT_SIZE = { 88, 44 },
  BOSS_PORTRAIT_RAISE = 3,
  -- How far a boss's name stands above its line, clear of the line's stroke.
  BOSS_NAME_RAISE = 3,
  BOSS_PORTRAIT_DEFAULT = "Interface/EncounterJournal/UI-EJ-BOSS-Default",
  -- The entrance card under a dungeon's name: its height, and the MapGen level its map is drawn
  -- at (the quest log card's, Style.QuestLog.CARD_LEVEL).
  CARD_HEIGHT = 120,
  CARD_MAP_LEVEL = 2,
  -- The side tabs beside an instance on the dungeons panel beside the map (gear, quests): their art (a 300 x 225
  -- drawing at the top left of a 512 x 256 file), their size, how far below the page's top the
  -- first sits and the gap under each, how far each stands out of the page (the selected one
  -- further), how fast they glide there (the share of the way left covered per second), and how
  -- bright the hover light on them is. They come out of the seam at the page's dark edge, this
  -- far inside the panel's right side (the page art's last 17 of its 810 texels, at 490 wide),
  -- and are hidden left of it.
  SIDE_TAB_FILES = {
    gear = "Interface/AddOns/Jukahama_Map/Media/Side_Tab_Armor",
    quests = "Interface/AddOns/Jukahama_Map/Media/Side_Tab_Quests",
  },
  SIDE_TAB_TEXCOORD = { 0, 300 / 512, 0, 225 / 256 },
  SIDE_TAB_SIZE = { 128, 96 },
  SIDE_TAB_TOP = 60,
  SIDE_TAB_GAP = 4,
  SIDE_TAB_OUT = 76,
  SIDE_TAB_SELECTED_OUT = 92,
  SIDE_TAB_SPEED = 10,
  SIDE_TAB_SNAP = 0.5,
  SIDE_TAB_HIGHLIGHT_ALPHA = 0.3,
  SIDE_TAB_SEAM_INSET = 10,
  -- The quests page beside an instance (DungeonQuestsPage.lua): a section heading's row and a
  -- quest's row heights, the status icon's size and the gap after it (every row's text starts
  -- there), each status's icon (atlases; a quest started but not ready to hand in shows the
  -- game's own grey question mark, a file), and a chain's (the check mark once all of it is
  -- done).
  QUEST_SECTION_HEIGHT = 34,
  QUEST_ROW_HEIGHT = 40,
  -- A quest row's extra height for its rewards line, and how long the page waits for the game to
  -- load reward items' names before showing them.
  QUEST_REWARD_HEIGHT = 16,
  QUEST_ITEM_WAIT_SECONDS = 0.5,
  QUEST_ICON_SIZE = 20,
  QUEST_ICON_GAP = 8,
  -- A quest chain's name row's height (its icon's, so its first quest sits close under it) and
  -- the space kept above a chain and below its last quest, setting it apart.
  QUEST_CHAIN_HEIGHT = 20,
  QUEST_CHAIN_GAP = 12,
  QUEST_STATUS_ATLASES = {
    done = "common-icon-checkmark",
    ready = "questturnin",
    new = "questnormal",
  },
  QUEST_ACTIVE_FILE = 365195, -- interface/gossipframe/incompletequesticon
  QUEST_CHAIN_ATLAS = "questlog-storylineicon",
  -- The soft pulse on a loot row a search or a boss marker leads to: the selected row's glow,
  -- brightening to PULSE_ALPHA and fading back PULSE_COUNT times, each half PULSE_SECONDS long.
  PULSE_ALPHA = 0.8,
  PULSE_COUNT = 3,
  PULSE_SECONDS = 0.45,
  -- The search's suggestions under its box: how many at most, the room round them inside their
  -- panel, and how far above the instance list the panel sits.
  SUGGESTION_COUNT = 5,
  SUGGESTION_PADDING = 6,
  SUGGESTION_FRAME_LEVEL = 10,
  -- A suggestion's icon, telling what it leads to: Blizzard's map icons for a dungeon, a raid and
  -- a boss (an item shows its own icon), at this size.
  SUGGESTION_ICONS = { dungeon = "dungeon", raid = "raid", boss = "dungeonskull" },
  SUGGESTION_ICON_SIZE = 16,
  -- An item on the dungeon page: its drop chance's font, a step under the spellbook's entry
  -- detail font (12).
  LOOT_FONT_DETAIL = "SystemFont_Small2",
  -- An item's name, and its type beside it, in the instance list's lettering (the SystemFont
  -- family, as its drop chance: 13 for the name, 11 for the type); its quality colour darkened
  -- to this share, as those colours are made for dark panels; and the extra room between its
  -- name and its drop chance, in all.
  LOOT_ITEM_FONT = "SystemFont_Med2",
  LOOT_TYPE_FONT = "SystemFont_Small2",
  LOOT_QUALITY_SHADE = 0.8,
  LOOT_LINE_GAP = 2,
  -- A soft shadow under an item's name: its offset (x, y) and colour (r, g, b, a).
  LOOT_NAME_SHADOW_OFFSET = { 1, -1 },
  LOOT_NAME_SHADOW_COLOR = { 0, 0, 0, 0.4 },
  -- An item's type beside its name: a lighter brown than the book's ink.
  LOOT_TYPE_COLOR = { 0.42, 0.3, 0.17 },
  -- The loot page's Filter menu, by its heading: its width.
  LOOT_FILTER_WIDTH = 130,
  -- As the filter changes, the loot rows still shown glide to their new places over this many
  -- seconds (easing out), and rows new to the view fade in over it.
  LOOT_SLIDE_SECONDS = 0.2,
  -- A row in the dungeon list: its height and how far a dungeon is set in under its heading.
  CATEGORY_HEIGHT = 22,
  CATEGORY_INDENT = 14,
}

-- Plays a window's open sound.
local function PlayOpenSound(window)
  C_Sound.PlaySound(window.sounds.open)
end

-- Plays a window's close sound; not for a panel hidden only because the window holding it closed
-- (still shown itself), which that window's own sound covers.
local function PlayCloseSound(window)
  if not window:IsShown() then
    C_Sound.PlaySound(window.sounds.close)
  end
end

-- Gives a frame a window's open and close sounds (soundKind: a key of Style.Sounds), as
-- Style:CreateWindow does: for a panel that is not a window of its own but opens and closes like
-- one (a page docked beside the map). Call it while the frame is hidden, so it makes no sound.
function Style:AddWindowSounds(frame, soundKind)
  local sounds = self.Sounds[soundKind]
  if not sounds then
    error(("Jukahama: Style:AddWindowSounds got unknown sound kind %q"):format(
      tostring(soundKind)), 2)
  end
  frame.sounds = sounds
  frame:HookScript("OnShow", PlayOpenSound)
  frame:HookScript("OnHide", PlayCloseSound)
end

-- The panels that open over a window (the map's legend, a drawer), registered with
-- Style:RegisterPopup: a set.
local popups = {}

-- True when region is frame or lies inside it.
local function IsInside(region, frame)
  while region do
    if region == frame then
      return true
    end
    region = region:GetParent()
  end
  return false
end

-- Closes what was left open in frame (a window or pane that just closed), so it opens clean next
-- time: the panels registered inside it (Style:RegisterPopup), and Blizzard's dropdown menu (a
-- filter menu, an addon's map button's) when one of frame's own controls opened it. Every
-- Style:CreateWindow window does this as it hides; a pane in a Blizzard window (the
-- auction house's) calls it from its own OnHide.
function Style:ClosePopupsIn(frame)
  for popup in pairs(popups) do
    if popup:IsShown() and IsInside(popup, frame) then
      popup:Hide()
    end
  end
  local manager = Menu and Menu.GetManager()
  local menu = manager and manager:GetOpenMenu()
  local owner = menu and menu:GetOwnerRegion()
  if owner and IsInside(owner, frame) then
    manager:CloseMenus()
  end
end

-- A window closed: closes what was left open in it.
local function ClosePopups(window)
  Style:ClosePopupsIn(window)
end

-- Registers a panel that opens over a window (on a button's click), so it is closed whenever its
-- window closes.
function Style:RegisterPopup(frame)
  popups[frame] = true
end

-- Closes a menu (a drawer, a filter panel, a search's suggestions) once the pointer has been off
-- it, and off owner (the button that opened it), for Popups.AUTO_CLOSE_SECONDS, so one left open
-- goes by itself. isOpen() tells whether it is open and close() closes it; without them the menu is
-- panel itself, open while shown. The wait starts as panel shows; the returned function starts
-- it again (a menu that opens without showing, like a search's suggestions, or a key typed in).
function Style:AutoClose(panel, owner, isOpen, close)
  local metrics = self.Popups
  local idleSeconds, ticker = 0, nil
  isOpen = isOpen or function()
    return panel:IsShown()
  end
  close = close or function()
    panel:Hide()
  end

  -- Counts the time the pointer has been away; closes the menu when it is up, or stops counting
  -- once the menu has closed some other way.
  local function Check()
    if not isOpen() then
      ticker:Cancel()
      ticker = nil
    elseif panel:IsMouseOver() or (owner and owner:IsMouseOver()) then
      idleSeconds = 0
    else
      idleSeconds = idleSeconds + metrics.CHECK_SECONDS
      if idleSeconds >= metrics.AUTO_CLOSE_SECONDS then
        ticker:Cancel()
        ticker = nil
        close()
      end
    end
  end

  -- Starts the wait over.
  local function Restart()
    idleSeconds = 0
    if not ticker then
      ticker = C_Timer.NewTicker(metrics.CHECK_SECONDS, Check)
    end
  end

  panel:HookScript("OnShow", Restart)
  return Restart
end

-- Creates a hidden Blizzard portrait window: stone border, title bar, close button, inset.
-- Closing it closes what was left open in it (ClosePopups).
-- portrait is its icon (nil only for the map and quest log windows); soundKind is a key of
-- Style.Sounds and defaults to MENU.
function Style:CreateWindow(name, title, portrait, soundKind)
  local sounds = self.Sounds[soundKind or "MENU"]
  if not sounds then
    error(("Jukahama: Style:CreateWindow got unknown sound kind %q"):format(soundKind), 2)
  end
  local window = CreateFrame("Frame", name, UIParent, self.Templates.WINDOW)
  window:SetFrameStrata(self.Window.STRATA)
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  -- Swallow clicks so they do not fall through to the game world.
  window:EnableMouse(true)
  ButtonFrameTemplate_HideButtonBar(window)
  if portrait then
    -- The round portrait hangs about 55px down from the top-left corner. The attic (the strip
    -- between title bar and inset) is what keeps the inset, and everything in it, clear of it.
    ButtonFrameTemplate_ShowAttic(window)
    window:SetPortraitToAsset(portrait)
  else
    -- Without a portrait (approved for the map and quest log windows only, CLAUDE.md section 6),
    -- nothing needs the attic, and the inset starts right under the title bar. The attic goes
    -- first: it re-anchors the inset's top-left at the portrait frame's left offset, and hiding
    -- the portrait then moves it in to the thinner no-portrait border, as Blizzard places it.
    ButtonFrameTemplate_HideAttic(window)
    ButtonFrameTemplate_HidePortrait(window)
    -- Without a portrait the title bar reaches over the close button, and as a drag handle
    -- (Movers:AttachDragHandle) it would take the button's clicks; keep the button on top.
    window.CloseButton:SetFrameLevel(window.TitleContainer:GetFrameLevel() + 1)
  end
  window.TitleContainer.TitleText:SetText(title)
  window:Hide()
  -- Hooked after the initial Hide, so creating a window makes no sound.
  window.sounds = sounds
  window:HookScript("OnShow", PlayOpenSound)
  window:HookScript("OnHide", PlayCloseSound)
  window:HookScript("OnHide", ClosePopups)

  window.titleBar = window.TitleContainer

  -- Content area inside the inset, padded off its border.
  local padding = self.Window.PADDING
  local content = CreateFrame("Frame", nil, window.Inset)
  content:SetPoint("TOPLEFT", padding, -padding)
  content:SetPoint("BOTTOMRIGHT", -padding, padding)
  window.content = content

  return window
end

-- Makes a window's content fill its inset edge to edge, with no padding: for a map, which runs
-- up to the window's border on every side.
function Style:FillInset(window)
  window.content:ClearAllPoints()
  window.content:SetAllPoints(window.Inset)
end


-- Sizes a button to fit the widest of the labels it switches between, so it never changes
-- size (and never moves what is anchored to it) when its label changes.
function Style:FitButtonToLabels(button, ...)
  local widest = 0
  for i = 1, select("#", ...) do
    button:SetText((select(i, ...)))
    widest = math.max(widest, button:GetTextWidth())
  end
  button:SetWidth(widest + self.Button.TEXT_PADDING)
end

-- Creates Blizzard's resize grip in the bottom-right corner of a window.
function Style:CreateResizeGrip(window)
  local grip = CreateFrame("Button", nil, window, self.Templates.RESIZE_GRIP)
  grip:SetPoint("BOTTOMRIGHT", self.Window.GRIP_OFFSET_X, self.Window.GRIP_OFFSET_Y)
  -- Above everything in the window, the inset and its content included.
  grip:SetFrameLevel(window:GetFrameLevel() + self.Window.GRIP_LEVEL)
  return grip
end

-- Creates a standard red Blizzard push button with a label.
function Style:CreateButton(parent, text)
  local button = CreateFrame("Button", nil, parent, self.Templates.BUTTON)
  button:SetSize(self.Button.WIDTH, self.Button.HEIGHT)
  button:SetText(text)
  return button
end

-- Creates a labelled Blizzard checkbox.
function Style:CreateCheckbox(parent, text)
  local checkbox = CreateFrame("CheckButton", nil, parent, self.Templates.CHECKBOX)
  checkbox:SetSize(self.Checkbox.SIZE, self.Checkbox.SIZE)
  checkbox.Text:SetFontObject(self.Fonts.BODY)
  checkbox.Text:SetText(text)
  return checkbox
end

-- Wraps text in a "|c" colour escape; hex is AARRGGBB, such as a Style.Colors value.
function Style:Colorize(text, hex)
  return "|c" .. hex .. text .. "|r"
end

-- Creates a font string in one of the Style fonts.
function Style:CreateText(parent, fontKey)
  local text = parent:CreateFontString(nil, "ARTWORK", self.Fonts[fontKey or "BODY"])
  text:SetJustifyH("LEFT")
  return text
end

-- Shows entries (a list; copied, so it may be reused) in a scroll list or grid, replacing what
-- it showed in one step and keeping its scroll position, as Blizzard's own lists do. Emptying a
-- list's data provider and filling it again instead scrolls it to the top and back and draws
-- every row twice, so lists change their entries only through this (CLAUDE.md section 9).
function Style:SetListEntries(scrollBox, entries)
  scrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
end

-- rowHeight defaults to List.ROW_HEIGHT, the height of Blizzard's list header art.
function Style:CreateScrollList(parent, rowHeight)
  local scrollBox = CreateFrame("Frame", nil, parent, self.Templates.LIST)
  local scrollBar = CreateFrame("EventFrame", nil, parent, self.Templates.SCROLL_BAR)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", self.Layout.SCROLLBAR_SPACING, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", self.Layout.SCROLLBAR_SPACING, 0)

  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(rowHeight or self.List.ROW_HEIGHT)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  -- Shows the bar only while there is something to scroll.
  ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, scrollBar)
  self:EnableSmoothScrolling(scrollBox, scrollBar)
  return scrollBox, view
end

-- Makes a scroll box and its bar glide to each new position (Blizzard's built-in ease-out)
-- instead of jumping. Blizzard's set-up turns this off unless both sides allow it, so it is
-- switched on after set-up, on both.
function Style:EnableSmoothScrolling(scrollBox, scrollBar)
  scrollBox:SetInterpolateScroll(true)
  scrollBar:SetInterpolateScroll(true)
end

-- Creates Blizzard's search box with the magnifier and clear button, its hint lightened.
function Style:CreateSearchBox(parent)
  local box = CreateFrame("EditBox", nil, parent, self.Templates.SEARCH_BOX)
  box:SetHeight(self.Toolbar.SEARCH_HEIGHT)
  box.Instructions:SetTextColor(unpack(self.Toolbar.PLACEHOLDER_COLOR))
  return box
end

-- Creates a search panel: a search box on a floating panel, the suggestions for what is typed
-- dropping under it (the panel grows to hold them, over what lies below) and closing by themselves
-- once the pointer has been off it a while. The arrow keys move the highlight, Enter or a click
-- picks one: its name goes in the box and pick(entry) runs. find(text, matches) fills matches
-- (emptied first) with the entries matching the typed text, best first; describe(entry) returns a
-- suggestion's text, the text on its right, and optionally an icon (file ID or path) on its
-- left. Returns the panel, with searchBox and matches, and its methods ShowMatches(keepEntry)
-- (draws the matches again, the highlight kept on keepEntry),
-- GetHighlighted() and Close() (closes the suggestions and leaves the box; the text stays). The
-- caller places it.
function Style:CreateSuggestionSearch(parent, padding, prompt, find, describe, pick)
  local panel = CreateFrame("Frame", nil, parent, self.Templates.FLOATING_PANEL)
  -- Clicks on the panel must not reach what lies under it (the map's panning).
  panel:EnableMouse(true)
  local matches, rows, highlighted = {}, {}, 1
  panel.matches = matches
  local maxRows, rowHeight = self.Suggestions.MAX_ROWS, self.List.ROW_HEIGHT
  local restartAutoClose

  -- Shows the best matches, the highlighted one marked, and sizes the panel to them; while any
  -- show, they close by themselves once the pointer has been off the panel a while.
  local function ShowRows()
    local shown = math.min(#matches, maxRows)
    if shown > 0 and restartAutoClose then
      restartAutoClose()
    end
    for i, row in ipairs(rows) do
      if i <= shown then
        row.entry = matches[i]
        local text, aside, icon = describe(matches[i])
        row.label:SetText(text)
        row.aside:SetText(aside or "")
        row.icon:SetTexture(icon)
        row.icon:SetShown(icon ~= nil)
        -- The name starts after the icon, or where the box's text starts without one.
        row.label:SetPoint("LEFT", icon and row.icon or row, icon and "RIGHT" or "LEFT",
          icon and self.Layout.SPACING or self.Toolbar.SEARCH_INSET, 0)
        self:SetRowSelected(row, i == highlighted)
        row:Show()
      else
        row:Hide()
      end
    end
    panel:SetHeight(padding * 2 + self.Toolbar.SEARCH_HEIGHT + shown * rowHeight)
  end

  function panel:ShowMatches(keepEntry)
    highlighted = 1
    for i = 1, math.min(#matches, maxRows) do
      if matches[i] == keepEntry then
        highlighted = i
      end
    end
    ShowRows()
  end

  function panel:GetHighlighted()
    return matches[highlighted]
  end

  function panel:Close()
    wipe(matches)
    ShowRows()
    panel.searchBox:ClearFocus()
  end

  -- Picks a suggestion: its name in the box, the suggestions closed.
  local function Pick(entry)
    panel.searchBox:SetText(entry.name)
    panel:Close()
    pick(entry)
  end

  restartAutoClose = self:AutoClose(panel, nil, function()
    return #matches > 0
  end, function()
    panel:Close()
  end)

  local box = self:CreateSearchBox(panel)
  panel.searchBox = box
  box:SetPoint("TOPLEFT", padding + self.Toolbar.SEARCH_INSET, -padding)
  box:SetPoint("TOPRIGHT", -padding, -padding)
  box.Instructions:SetText(prompt)
  -- Typing updates the suggestions; text set by code (a picked entry) leaves them closed, except
  -- that clearing the box always closes them.
  box:HookScript("OnTextChanged", function(_, isUserInput)
    local text = box:GetText()
    if isUserInput or text == "" then
      wipe(matches)
      find(text, matches)
      panel:ShowMatches()
    end
  end)
  box:HookScript("OnEnterPressed", function()
    if matches[highlighted] then
      Pick(matches[highlighted])
    end
  end)
  box:HookScript("OnArrowPressed", function(_, key)
    local shown = math.min(#matches, maxRows)
    if shown == 0 then
      return
    end
    if key == "UP" then
      highlighted = highlighted > 1 and highlighted - 1 or shown
    elseif key == "DOWN" then
      highlighted = highlighted < shown and highlighted + 1 or 1
    end
    ShowRows()
  end)

  local function OnRowClick(row)
    Pick(row.entry)
  end
  for i = 1, maxRows do
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(rowHeight)
    row:SetPoint("TOPLEFT", padding, -(padding + self.Toolbar.SEARCH_HEIGHT + (i - 1) * rowHeight))
    row:SetPoint("RIGHT", -padding, 0)
    -- The text on the right, whole; the name fills what is left and is cut short.
    local aside = self:CreateText(row, "SMALL")
    aside:SetPoint("RIGHT")
    aside:SetJustifyH("RIGHT")
    row.aside = aside
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(self.Suggestions.ICON_SIZE, self.Suggestions.ICON_SIZE)
    icon:SetPoint("LEFT", self.Toolbar.SEARCH_INSET, 0)
    row.icon = icon
    local label = self:CreateText(row, "BODY")
    label:SetPoint("RIGHT", aside, "LEFT", -self.Layout.SPACING, 0)
    label:SetWordWrap(false)
    row.label = label
    self:SetUpRowHighlight(row)
    row:SetScript("OnClick", OnRowClick)
    row:Hide()
    rows[i] = row
  end
  ShowRows()
  return panel
end

-- Creates a scrolling area with Blizzard's scroll bar, which sits inside its right edge; returns
-- the scroll frame and the child its content goes in. The child is as wide as the frame, less
-- the bar.
function Style:CreateScrollFrame(parent)
  local scrollFrame = CreateFrame("ScrollFrame", nil, parent, self.Templates.SCROLL_FRAME)
  -- Shows the bar only while there is something to scroll, as the other lists do.
  scrollFrame.ScrollBar:SetHideIfUnscrollable(true)
  local child = CreateFrame("Frame", nil, scrollFrame)
  child:SetSize(1, 1)
  scrollFrame:SetScrollChild(child)
  scrollFrame:HookScript("OnSizeChanged", function(_, width)
    child:SetWidth(math.max(1, width - self.Layout.SCROLLBAR_GAP))
  end)
  return scrollFrame, child
end

-- Creates Blizzard's one-line text box, width pixels wide; Escape and Enter leave it.
function Style:CreateEditBox(parent, width)
  local box = CreateFrame("EditBox", nil, parent, self.Templates.EDIT_BOX)
  box:SetSize(width, self.Toolbar.SEARCH_HEIGHT)
  box:SetAutoFocus(false)
  box:SetFontObject(self.Fonts.BODY)
  return box
end

-- Creates Blizzard's dropdown button; fill it with dropdown:SetupMenu(generator).
function Style:CreateDropdown(parent, width)
  local dropdown = CreateFrame("DropdownButton", nil, parent, self.Templates.DROPDOWN)
  dropdown:SetWidth(width or self.Toolbar.DROPDOWN_WIDTH)
  return dropdown
end

-- Creates a whole-number slider with steppers and its value shown on the right (none with
-- hideValue, where something else names the steps). onChange(value) runs whenever the value
-- changes.
function Style:CreateSlider(parent, value, minValue, maxValue, onChange, hideValue)
  local slider = CreateFrame("Frame", nil, parent, self.Templates.SLIDER)
  slider:SetSize(self.Slider.WIDTH, self.Slider.HEIGHT)
  local formatters = {}
  if not hideValue then
    formatters[MinimalSliderWithSteppersMixin.Label.Right] = tostring
  end
  slider:Init(value, minValue, maxValue, maxValue - minValue, formatters)
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged,
    function(_, newValue)
      onChange(math.floor(newValue + 0.5))
    end, slider)
  return slider
end

-- Shows a row's hover highlight.
local function ShowRowHover(button)
  button.hoverHighlight:Show()
end

-- Hides a row's hover highlight, also when the row is hidden under the mouse.
local function HideRowHover(button)
  button.hoverHighlight:Hide()
end

-- Creates one highlight texture behind everything else on a row, so its text stays on top.
local function CreateRowHighlightTexture(button, atlas, subLevel)
  local texture = button:CreateTexture(nil, "BACKGROUND", nil, subLevel)
  texture:SetAtlas(atlas)
  texture:SetBlendMode("ADD")
  texture:SetAllPoints()
  texture:Hide()
  return texture
end

-- Gives a clickable list row or grid tile the addon's highlights, as on the Auction House's rows:
-- a soft one while the mouse is over it, and a distinct one while selected (SetRowSelected).
-- Both are plain textures on the BACKGROUND layer, as the Auction House does it, because a
-- button's own highlight texture always draws above its text. Call this after setting the
-- row's OnEnter and OnLeave scripts, since it hooks them. Safe to call again on a reused
-- pooled frame; the highlights are made only once.
function Style:SetUpRowHighlight(button)
  if button.selectedHighlight then
    return
  end
  local selected = CreateRowHighlightTexture(button, self.Atlases.ROW_SELECTED, 1)
  selected:SetAlpha(self.List.SELECTED_ALPHA)
  button.selectedHighlight = selected
  -- Above the selected highlight, so hovering the selected row still shows.
  button.hoverHighlight = CreateRowHighlightTexture(button, self.Atlases.ROW_HIGHLIGHT, 2)
  button:HookScript("OnEnter", ShowRowHover)
  button:HookScript("OnLeave", HideRowHover)
  button:HookScript("OnHide", HideRowHover)
end

-- Shows or hides a row's or tile's selected highlight (see SetUpRowHighlight).
function Style:SetRowSelected(button, isSelected)
  button.selectedHighlight:SetShown(isSelected)
end

-- Shows a ring button's glow while the pointer is over it.
local function ShowRingGlow(button)
  button.glow:Show()
end

-- Hides a ring button's glow.
local function HideRingGlow(button)
  button.glow:Hide()
end

-- Creates a round button on parent in the ring of Blizzard's day/night indicator
-- (Style.RingButton), every layer centred on the button: a dark disc; the icon (a file ID or an
-- atlas, button.icon) cut round, a file filling the ring's inside, an atlas smaller inside its
-- hole; the ring; and, under the pointer, a round glow the
-- ring's size (hooked on OnEnter and OnLeave: give the button its own with HookScript). Anything
-- drawn over the icon goes on button.art, the frame holding it.
local function CreateRingButton(self, parent, icon, name)
  local metrics = self.RingButton
  local textures = self.Textures
  local button = CreateFrame("Button", name, parent)
  button:SetSize(metrics.SIZE, metrics.SIZE)

  local disc = button:CreateTexture(nil, "BACKGROUND")
  disc:SetTexture(textures.ROUND_MASK)
  disc:SetVertexColor(unpack(metrics.DISC_COLOR))
  disc:SetSize(metrics.FILL_SIZE, metrics.FILL_SIZE)
  disc:SetPoint("CENTER")

  -- Above the disc.
  local art = CreateFrame("Frame", nil, button)
  art:SetAllPoints()
  art:SetFrameLevel(button:GetFrameLevel() + 2)
  button.art = art

  local iconTexture = art:CreateTexture(nil, "ARTWORK")
  local iconSize = metrics.FILL_SIZE
  if type(icon) == "string" then
    iconTexture:SetAtlas(icon)
    iconSize = math.min(iconSize, metrics.ATLAS_ICON_SIZE)
  else
    iconTexture:SetTexture(icon)
    iconTexture:SetTexCoord(unpack(self.Minimap.ICON_TEXCOORD))
  end
  iconTexture:SetSize(iconSize, iconSize)
  iconTexture:SetPoint("CENTER")
  local mask = art:CreateMaskTexture()
  mask:SetTexture(textures.ROUND_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  mask:SetAllPoints(iconTexture)
  iconTexture:AddMaskTexture(mask)
  button.icon = iconTexture

  local ring = art:CreateTexture(nil, "OVERLAY")
  ring:SetTexture(metrics.RING_FILE)
  ring:SetTexCoord(unpack(metrics.RING_TEXCOORD))
  ring:SetSize(metrics.RING_SIZE, metrics.RING_SIZE)
  ring:SetPoint("CENTER")

  -- The art frame covers the button's own highlight layer, so the glow is shown by hand.
  local glow = art:CreateTexture(nil, "OVERLAY", nil, 1)
  glow:SetTexture(textures.MINIMAP_HIGHLIGHT)
  glow:SetTexCoord(unpack(self.Map.PLAYER_RING_GLOW_TEXCOORD))
  glow:SetBlendMode("ADD")
  glow:SetSize(metrics.SIZE, metrics.SIZE)
  glow:SetPoint("CENTER")
  glow:Hide()
  button.glow = glow
  button:HookScript("OnEnter", ShowRingGlow)
  button:HookScript("OnLeave", HideRingGlow)
  button:HookScript("OnHide", HideRingGlow)
  return button
end

-- Creates a round icon button on parent in the rim buttons' ring art (see CreateRingButton); icon
-- is an icon file or an atlas name, and its texture is button.icon. name is optional.
function Style:CreateRoundButton(parent, icon, name)
  return CreateRingButton(self, parent, icon, name)
end

-- Gives a font string the spellbook's ink: the game's own colour when it has one, else
-- Style.Spellbook's.
function Style:ApplySpellbookTextColor(text)
  local color = SPELLBOOK_FONT_COLOR
  if type(color) == "table" and color.GetRGB then
    text:SetTextColor(color:GetRGB())
  else
    text:SetTextColor(unpack(self.Spellbook.TEXT_COLOR))
  end
end

-- Creates a font string in one of the spellbook's fonts (a Style.Spellbook FONT_ value), in its
-- ink, left-justified.
function Style:CreateSpellbookText(parent, font)
  local text = parent:CreateFontString(nil, "ARTWORK", font)
  text:SetJustifyH("LEFT")
  self:ApplySpellbookTextColor(text)
  return text
end

-- Lays one spellbook page (the book's right-hand page) over the whole of parent, behind its
-- content, and returns the area inside its edges where a page's content goes.
function Style:CreateSpellbookPage(parent)
  local book = self.Spellbook
  local art = parent:CreateTexture(nil, "BACKGROUND")
  art:SetTexture(book.PAGE_RIGHT_FILE)
  art:SetTexCoord(unpack(book.PAGE_TEXCOORD))
  art:SetAllPoints()
  local area = CreateFrame("Frame", nil, parent)
  area:SetPoint("TOPLEFT", book.PAGE_INSET_RIGHT, -book.PAGE_INSET_TOP)
  area:SetPoint("BOTTOMRIGHT", -book.PAGE_INSET_LEFT, book.PAGE_INSET_BOTTOM)
  return area
end

-- Builds a panel to dock beside the map (MapDock.lua), hidden: one spellbook page, Blizzard's
-- close button in its margin, which asks onClose before hiding the panel (false: the map slides
-- it in instead), and a Back button on the page (onBack), which the caller places. Returns the
-- panel, the page's writing area and the back button.
function Style:CreateDockedPage(onClose, onBack)
  local metrics = self.DockedPage
  local panel = CreateFrame("Frame", nil, UIParent)
  panel:SetWidth(metrics.WIDTH)
  -- Catches the pointer, so clicks on the panel do not reach what lies under it.
  panel:EnableMouse(true)
  panel:Hide()
  local area = self:CreateSpellbookPage(panel)
  -- Blizzard's buttons play their own sounds; the close button hides the panel (its parent).
  local close = CreateFrame("Button", nil, panel, self.Templates.CLOSE_BUTTON)
  close:SetPoint("TOPRIGHT", metrics.CLOSE_OFFSET[1], metrics.CLOSE_OFFSET[2])
  panel.onCloseCallback = onClose
  local backButton = CreateFrame("Button", nil, area, self.Templates.BUTTON)
  backButton:SetSize(metrics.BACK_BUTTON_WIDTH, self.Toolbar.SEARCH_HEIGHT)
  backButton:SetText(ns.L["Back"])
  backButton:SetScript("OnClick", onBack)
  return panel, area, backButton
end

-- Writes a spellbook heading at the top of area (or under below, another of its regions): the
-- title in the spellbook's title font and its line under it. Returns the heading's text and its
-- line, which what follows anchors under.
function Style:AddSpellbookHeading(area, title, below)
  local book = self.Spellbook
  local text = self:CreateSpellbookText(area, book.FONT_TITLE)
  text:SetText(title)
  if below then
    text:SetPoint("TOPLEFT", below, "BOTTOMLEFT", 0, -book.HEADING_GAP * 2)
  else
    text:SetPoint("TOPLEFT")
  end
  text:SetPoint("RIGHT", area, "RIGHT")
  local line = area:CreateTexture(nil, "ARTWORK")
  line:SetAtlas(book.DIVIDER_ATLAS)
  line:SetHeight(book.DIVIDER_HEIGHT)
  line:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -book.HEADING_GAP)
  line:SetPoint("RIGHT", area, "RIGHT")
  return text, line
end

-- Creates a spellbook icon on parent, unplaced: the icon texture (returned) masked to the
-- spellbook's shape, and its frame round it (returned second; SetSpellbookEntry swaps its art for
-- the inactive frame on entries not reached).
function Style:CreateSpellbookIcon(parent)
  local book = self.Spellbook
  local icon = parent:CreateTexture(nil, "ARTWORK")
  icon:SetSize(book.ENTRY_ICON_SIZE, book.ENTRY_ICON_SIZE)
  local mask = parent:CreateMaskTexture()
  mask:SetAtlas(book.ENTRY_ICON_MASK_ATLAS)
  mask:SetAllPoints(icon)
  icon:AddMaskTexture(mask)
  local frame = parent:CreateTexture(nil, "OVERLAY")
  frame:SetAtlas(book.ENTRY_ICON_FRAME_ATLAS)
  local offsets = book.ENTRY_ICON_FRAME_OFFSETS
  frame:SetPoint("TOPLEFT", icon, "TOPLEFT", offsets[1], offsets[2])
  frame:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", offsets[3], offsets[4])
  return icon, frame
end

-- Builds a spellbook entry's parts on a list row the first time it is used: its icon, masked and
-- set in the spellbook's frame, its name and its second line.
local function SetUpSpellbookEntry(row)
  local book = Style.Spellbook
  local icon, frame = Style:CreateSpellbookIcon(row)
  icon:SetPoint("LEFT", book.ENTRY_TEXT_GAP / 2, 0)
  -- The name is placed as each entry shows (SetSpellbookEntry); the second line hangs just under
  -- the icon's middle.
  local name = Style:CreateSpellbookText(row, book.FONT_NAME)
  name:SetWordWrap(false)
  local detail = Style:CreateSpellbookText(row, book.FONT_DETAIL)
  detail:SetPoint("TOPLEFT", icon, "RIGHT", book.ENTRY_TEXT_GAP,
    -book.ENTRY_LINE_GAP / 2 - book.ENTRY_TEXT_DROP)
  detail:SetPoint("RIGHT")
  detail:SetWordWrap(false)
  row.icon, row.iconFrame, row.name, row.detail = icon, frame, name, detail
end

-- Shows a spellbook entry on a list row: its icon, name and second line, drawn faded with the
-- inactive frame when not reached (not earned, a level ahead), as the spellbook draws spells not
-- learned.
function Style:SetSpellbookEntry(row, icon, name, detail, isReached)
  local book = self.Spellbook
  if not row.icon then
    SetUpSpellbookEntry(row)
  end
  row.icon:SetTexture(icon)
  row.iconFrame:SetAtlas(isReached and book.ENTRY_ICON_FRAME_ATLAS
    or book.ENTRY_ICON_FRAME_INACTIVE_ATLAS)
  row.name:SetText(name)
  row.detail:SetText(detail or "")
  -- Two lines sit either side of the icon's middle; a name alone sits on it.
  local hasDetail = detail and detail ~= ""
  row.name:ClearAllPoints()
  row.name:SetPoint(hasDetail and "BOTTOMLEFT" or "LEFT", row.icon, "RIGHT", book.ENTRY_TEXT_GAP,
    (hasDetail and book.ENTRY_LINE_GAP / 2 or 0) - book.ENTRY_TEXT_DROP)
  row.name:SetPoint("RIGHT", row, "RIGHT")
  row:SetAlpha(isReached and 1 or book.INACTIVE_ALPHA)
end
