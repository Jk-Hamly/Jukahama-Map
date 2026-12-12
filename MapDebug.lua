local addonName, ns = ...

local L = ns.L

-- The map's debug panel (/jmap debug-map), for checking MapGen's detail levels: a dropdown that
-- forces one level at any zoom, and a read-out of the yards per pixel on show and the level
-- drawn. It lasts for the session only; it is no setting.
local Debug = {}
ns.DebugPanel = Debug

local panel, readout, dropdown
-- The level picked in the dropdown, or nil for the level the zoom picks.
local forcedLevel
-- Called with the new level (or nil) when the dropdown changes.
local onLevelChosen
-- What the read-out shows, to skip setting the same text again.
local shownYardsPerPixel, shownLevel

-- True when the dropdown's entry for level (nil: automatic) is the one chosen.
local function IsLevelChosen(level)
  return forcedLevel == level
end

-- Forces a level, or the automatic choice for nil, and has the map redrawn with it.
local function ChooseLevel(level)
  forcedLevel = level
  onLevelChosen(level)
end

-- Lists "Automatic", then every MapGen level with its yards per pixel, finest first.
local function BuildMenu(_, root)
  root:CreateRadio(L["Automatic"], IsLevelChosen, ChooseLevel, nil)
  local levels = ns.Data.maps[1].levels
  for level = 0, #levels do
    root:CreateRadio(L["Level %d (%.2f yd/px)"]:format(level, levels[level].ypp), IsLevelChosen,
      ChooseLevel, level)
  end
end

-- Builds the panel over the bottom middle of parent (the map), hidden. onChosen(level) runs
-- when a level is forced (nil: automatic again).
function Debug:Create(parent, onChosen)
  local Style = ns.Style
  local metrics = Style.Map
  local padding = metrics.SEARCH_PADDING
  onLevelChosen = onChosen
  panel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  panel:SetPoint("BOTTOM", 0, metrics.EDGE_OFFSET)
  panel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  -- Clicks on the panel must not start a pan of the map below.
  panel:EnableMouse(true)
  panel:Hide()

  dropdown = Style:CreateDropdown(panel, metrics.DEBUG_DROPDOWN_WIDTH)
  dropdown:SetPoint("TOPLEFT", padding, -padding)
  readout = Style:CreateText(panel, "SMALL")
  readout:SetPoint("TOPLEFT", dropdown, "BOTTOMLEFT", 0, -metrics.LEGEND_GAP)
  readout:SetText(" ")
  panel:SetSize(padding * 2 + metrics.DEBUG_DROPDOWN_WIDTH,
    padding * 2 + dropdown:GetHeight() + metrics.LEGEND_GAP + readout:GetStringHeight())
end

-- Shows or hides the panel; hiding it hands the level back to the zoom.
function Debug:SetShown(isShown)
  if isShown and not panel:IsShown() then
    -- Built here, not at window creation, so a map without debugging never builds the menu.
    dropdown:SetupMenu(BuildMenu)
  elseif not isShown and forcedLevel then
    ChooseLevel(nil)
  end
  panel:SetShown(isShown)
end

-- Shows the yards per pixel on show and the level drawn, while the panel shows.
function Debug:Update(yardsPerPixel, level)
  if not panel or not panel:IsShown() then
    return
  end
  if yardsPerPixel == shownYardsPerPixel and level == shownLevel then
    return
  end
  shownYardsPerPixel, shownLevel = yardsPerPixel, level
  readout:SetText(L["%.3f yards per pixel, level %s drawn"]:format(yardsPerPixel,
    level or "-"))
end
