local addonName, ns = ...

local L = ns.L

-- The addon's settings window, its own: a navigation column of pages (General, then each part's,
-- then Credits, in the order they register) and the chosen page on the right, scrolling when it
-- runs long. It opens from /jmap, the map's settings button and the addon's entry in the game's
-- Options (AddOns). Pages lay out their controls with the helpers below, which give every
-- setting the same look, a tooltip saying what it does, and its value again after a profile
-- change (when it is given as a function that reads it).
local Options = {}
ns.Options = Options

-- Registered pages in registration order: { key, title, build, icon, panel, navButton }.
local pages = {}
local pagesByKey = {}
local selectedPage
-- True while controls are set from the settings (RefreshPages), so their handlers stay quiet.
local isRefreshing = false
-- What the search box holds, trimmed and in lower case ("" for no search).
local searchText = ""
-- The search results page, listed first in the navigation column while there is a search: one
-- row per matching setting on every page; the rows, reused; the page shown before the search.
local resultsPage
local resultRows = {}
local pageBeforeSearch

-- Returns a control's value: value itself, or what it returns when it is a function.
local function Resolve(value)
  if type(value) == "function" then
    return value()
  end
  return value
end

-- Shows the tooltip of the setting under the pointer: its name, and what it does.
local function ShowSettingTooltip(owner)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip_SetTitle(GameTooltip, owner.tooltipTitle)
  GameTooltip_AddNormalLine(GameTooltip, owner.tooltipText, true)
  GameTooltip:Show()
end

-- Hides a setting's tooltip.
local function HideSettingTooltip()
  GameTooltip:Hide()
end

-- Gives region a tooltip (title and text) while the pointer is over it; none without text.
local function AttachTooltip(region, title, text)
  if not text then
    return
  end
  region.tooltipTitle, region.tooltipText = title, text
  region:HookScript("OnEnter", ShowSettingTooltip)
  region:HookScript("OnLeave", HideSettingTooltip)
end

-- Adds a function that sets a control from the settings again after a profile change.
local function AddRefresher(layout, refresh)
  local refreshers = layout.panel.refreshers
  refreshers[#refreshers + 1] = refresh
end

-- Builds a page the first time it is shown, its height from what it laid out.
local function BuildPage(page)
  local metrics = ns.Style.Options
  local panel = CreateFrame("Frame", nil, Options.window.scrollChild)
  panel:SetPoint("TOPLEFT", metrics.PAGE_INSET, -metrics.PAGE_INSET)
  panel:SetPoint("RIGHT", -metrics.PAGE_INSET, 0)
  panel.refreshers = {}
  panel.searchItems = {}
  page.build(panel)
  panel:SetHeight(math.max(1, panel.layout and panel.layout.offset or 1))
  page.panel = panel
end

-- True when a search item's name or tooltip holds what is searched for.
local function IsMatch(item)
  return searchText ~= "" and item.text:find(searchText, 1, true) ~= nil
end

-- Marks one setting on its page (a search result picked), or none; hides every other mark.
local function MarkItem(page, marked)
  for _, item in ipairs(page.panel.searchItems) do
    if item == marked and not item.mark then
      item.mark = page.panel:CreateTexture(nil, "BACKGROUND")
      item.mark:SetAtlas(ns.Style.Atlases.ROW_HIGHLIGHT)
      item.mark:SetPoint("TOPLEFT", 0, -item.top)
      item.mark:SetSize(ns.Style.Options.TEXT_WIDTH, item.height)
    end
    if item.mark then
      item.mark:SetShown(item == marked)
    end
  end
end

-- Shows one page (or the search results) and hides the rest, building it the first time; from
-- the top, or at the setting marked (a search result picked), when one is given.
local function SelectPage(page, marked)
  if not page.panel then
    BuildPage(page)
  end
  for i = 0, #pages do
    local other = pages[i] or resultsPage
    if other.panel then
      other.panel:SetShown(other == page)
    end
    ns.Style:SetRowSelected(other.navButton, other == page)
  end
  selectedPage = page
  if page ~= resultsPage then
    MarkItem(page, marked)
  end
  local window = Options.window
  local childHeight = page.panel:GetHeight() + ns.Style.Options.PAGE_INSET * 2
  window.scrollChild:SetHeight(childHeight)
  -- The range is worked out here: the scroll frame updates its own on the next frame.
  local range = math.max(0, childHeight - window.scrollFrame:GetHeight())
  window.scrollFrame:SetVerticalScroll(marked and math.min(marked.top, range) or 0)
end

-- Opens the page of the search result clicked, at its setting, marked, and ends the search (the
-- results page leaves the navigation column).
local function OnResultClick(row)
  C_Sound.PlaySound(ns.Style.ClickSounds.ON)
  SelectPage(row.page, row.item)
  local searchBox = Options.window.searchBox
  searchBox:SetText("")
  searchBox:ClearFocus()
end

-- Shows a search result's tooltip: the setting's own, when it has one.
local function OnResultEnter(row)
  if row.tooltipText then
    ShowSettingTooltip(row)
  end
end

-- Makes a search result row: the setting's name over where it is (page and section).
local function CreateResultRow(panel)
  local Style = ns.Style
  local metrics = Style.Options
  local row = CreateFrame("Button", nil, panel)
  row:SetSize(metrics.TEXT_WIDTH, metrics.RESULT_ROW_HEIGHT)
  row.name = Style:CreateText(row, "BODY")
  row.name:SetPoint("TOPLEFT", metrics.NAV_TEXT_INSET, -metrics.RESULT_TEXT_INSET)
  row.name:SetPoint("RIGHT", -metrics.NAV_TEXT_INSET, 0)
  row.name:SetWordWrap(false)
  row.path = Style:CreateText(row, "MUTED")
  row.path:SetPoint("BOTTOMLEFT", metrics.NAV_TEXT_INSET, metrics.RESULT_TEXT_INSET)
  row.path:SetPoint("RIGHT", -metrics.NAV_TEXT_INSET, 0)
  row.path:SetWordWrap(false)
  row:SetScript("OnClick", OnResultClick)
  row:SetScript("OnEnter", OnResultEnter)
  row:SetScript("OnLeave", HideSettingTooltip)
  Style:SetUpRowHighlight(row)
  return row
end

-- Fills the search results page: every setting on every page that matches, in page order.
local function FillResults()
  local metrics = ns.Style.Options
  local panel = resultsPage.panel
  local count = 0
  for _, page in ipairs(pages) do
    for _, item in ipairs(page.panel.searchItems) do
      if IsMatch(item) then
        count = count + 1
        local row = resultRows[count] or CreateResultRow(panel)
        resultRows[count] = row
        row.page, row.item = page, item
        row.tooltipTitle, row.tooltipText = item.name, item.tooltip
        row.name:SetText(item.name)
        row.path:SetText(item.section and L["%s - %s"]:format(page.title, item.section)
          or page.title)
        row:SetPoint("TOPLEFT", 0, -(count - 1) * metrics.RESULT_ROW_HEIGHT)
        row:Show()
      end
    end
  end
  for i = count + 1, #resultRows do
    resultRows[i]:Hide()
  end
  panel.noResults:SetShown(count == 0)
  panel:SetHeight(math.max(panel.noResults:GetStringHeight(), count * metrics.RESULT_ROW_HEIGHT))
end

-- Selects the page whose navigation entry was clicked.
local function OnNavButtonClick(button)
  if button.page ~= selectedPage then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    SelectPage(button.page)
  end
end

-- Makes a page's entry in the navigation column: its icon (an atlas name, or an icon file
-- cropped inside its border) and title, with the list rows' highlights.
local function CreateNavButton(page)
  local Style = ns.Style
  local metrics = Style.Options
  local button = CreateFrame("Button", nil, Options.window.nav)
  button:SetHeight(metrics.NAV_ROW_HEIGHT)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(metrics.NAV_ICON_SIZE, metrics.NAV_ICON_SIZE)
  icon:SetPoint("LEFT", metrics.NAV_TEXT_INSET, 0)
  if type(page.icon) == "string" then
    icon:SetAtlas(page.icon)
  elseif page.icon then
    icon:SetTexture(page.icon)
    icon:SetTexCoord(unpack(metrics.NAV_ICON_TEXCOORD))
  end
  local text = Style:CreateText(button, "BODY")
  -- Titles line up whether or not a page has an icon.
  text:SetPoint("LEFT", icon, "RIGHT", Style.Layout.SPACING, 0)
  text:SetPoint("RIGHT", -metrics.NAV_TEXT_INSET, 0)
  text:SetWordWrap(false)
  text:SetText(page.title)
  button.page = page
  button:SetScript("OnClick", OnNavButtonClick)
  Style:SetUpRowHighlight(button)
  page.navButton = button
end

-- Stacks the navigation column under its search box: the search results first while there is a
-- search, then every page, in the order they registered.
local function LayoutNav()
  local Style = ns.Style
  local y = Style.Toolbar.SEARCH_HEIGHT + Style.Layout.SPACING
  for i = 0, #pages do
    local page = pages[i] or resultsPage
    local isListed = page ~= resultsPage or searchText ~= ""
    page.navButton:SetShown(isListed)
    if isListed then
      page.navButton:ClearAllPoints()
      page.navButton:SetPoint("TOPLEFT", 0, -y)
      page.navButton:SetPoint("RIGHT")
      y = y + Style.Options.NAV_ROW_HEIGHT
    end
  end
end

-- Shows what is typed in the search box on the search results page, every page built first
-- (once) so all their settings can be searched; an emptied box on the results page goes back to
-- the page shown before the search (a result picked has already left it, keeping its mark).
local function OnSearchChanged(box)
  searchText = strtrim(box:GetText()):lower()
  if not selectedPage then
    return
  end
  if searchText ~= "" then
    for _, page in ipairs(pages) do
      if not page.panel then
        BuildPage(page)
        page.panel:Hide()
      end
    end
    if selectedPage ~= resultsPage then
      pageBeforeSearch = selectedPage
    end
    FillResults()
    SelectPage(resultsPage)
  elseif selectedPage == resultsPage then
    SelectPage(pageBeforeSearch or pages[1])
  end
  LayoutNav()
end

-- Builds the window: navigation column on the left, the selected page on the right.
local function CreateMainWindow()
  local Style = ns.Style
  local metrics = Style.Options

  local window = Style:CreateWindow("JukahamaMap_SettingsWindow", L["Jukahama Map"],
    Style.Textures.SETTINGS_ICON)
  -- One size: bounds pinned to it, so a size saved while it still resized is clamped to it.
  local width, height = metrics.WINDOW_WIDTH, metrics.WINDOW_HEIGHT
  window:SetResizeBounds(width, height, width, height)
  window:SetSize(width, height)
  Options.window = window

  local nav = CreateFrame("Frame", nil, window.content)
  nav:SetPoint("TOPLEFT")
  nav:SetPoint("BOTTOMLEFT")
  nav:SetWidth(metrics.NAV_WIDTH)
  window.nav = nav
  local searchBox = Style:CreateSearchBox(nav)
  searchBox:SetPoint("TOPLEFT", Style.Toolbar.SEARCH_INSET, 0)
  searchBox:SetPoint("RIGHT")
  searchBox.Instructions:SetText(L["Search settings"])
  searchBox:HookScript("OnTextChanged", OnSearchChanged)
  window.searchBox = searchBox
  local divider = window.content:CreateTexture(nil, "ARTWORK")
  divider:SetColorTexture(unpack(metrics.DIVIDER_COLOR))
  divider:SetWidth(metrics.DIVIDER_HEIGHT)
  divider:SetPoint("TOPLEFT", nav, "TOPRIGHT", Style.Window.PADDING, 0)
  divider:SetPoint("BOTTOMLEFT", nav, "BOTTOMRIGHT", Style.Window.PADDING, 0)

  local scrollFrame, scrollChild = Style:CreateScrollFrame(window.content)
  scrollFrame:SetPoint("TOPLEFT", divider, "TOPRIGHT", Style.Window.PADDING, 0)
  -- Blizzard's scroll frame draws its bar outside itself, on the right: leave it room.
  scrollFrame:SetPoint("BOTTOMRIGHT", -Style.Layout.SCROLLBAR_GAP, 0)
  window.scrollFrame, window.scrollChild = scrollFrame, scrollChild

  ns.Movers:Register(window, ns.Database.core.window)
  ns.Movers:AttachDragHandle(window, window.titleBar)

  -- The search results page, filled by each search (FillResults).
  resultsPage = { key = "SearchResults", title = L["Search results"],
    icon = metrics.NAV_ICONS.search }
  local resultsPanel = CreateFrame("Frame", nil, scrollChild)
  resultsPanel:SetPoint("TOPLEFT", metrics.PAGE_INSET, -metrics.PAGE_INSET)
  resultsPanel:SetPoint("RIGHT", -metrics.PAGE_INSET, 0)
  resultsPanel:Hide()
  resultsPanel.noResults = Style:CreateText(resultsPanel, "MUTED")
  resultsPanel.noResults:SetPoint("TOPLEFT")
  resultsPanel.noResults:SetText(L["No settings found"])
  resultsPage.panel = resultsPanel
  CreateNavButton(resultsPage)
  for _, page in ipairs(pages) do
    CreateNavButton(page)
  end
  LayoutNav()
  SelectPage(pages[1])

  -- Appending (not replacing) lets Escape close the window like Blizzard panels.
  table.insert(UISpecialFrames, window:GetName())
  return window
end

-- Adds a settings page, after those already added; build(panel) creates its controls with the
-- layout helpers below, the first time it is shown. icon, shown beside its title in the
-- navigation column, is an atlas name or an icon file ID (optional). Pages register as the addon
-- loads, before the window is first built.
function Options:RegisterPage(key, title, build, icon)
  if pagesByKey[key] then
    error(("Jukahama Map: settings page %q is already registered"):format(key), 2)
  end
  local page = { key = key, title = title, build = build, icon = icon }
  pages[#pages + 1] = page
  pagesByKey[key] = page
end

-- Changes a built page's height after controls were added to it, and the scroll range when it
-- is the page on show.
function Options:SetPageHeight(panel, height)
  panel:SetHeight(math.max(1, height))
  if selectedPage and selectedPage.panel == panel then
    self.window.scrollChild:SetHeight(panel:GetHeight() + ns.Style.Options.PAGE_INSET * 2)
  end
end

-- Sets every built page's controls from the settings again, after a profile change; pages not
-- built yet read them when first shown.
function Options:RefreshPages()
  isRefreshing = true
  for _, page in ipairs(pages) do
    if page.panel then
      for _, refresh in ipairs(page.panel.refreshers) do
        refresh()
      end
    end
  end
  isRefreshing = false
end

-- Page layout: pages place their controls top to bottom with these, so every page lines up the
-- same way and its code reads in the order the page shows. A layout is { panel, offset, indent }.
-- A control's value may be a function returning it, so the control follows a profile change;
-- tooltip, a short sentence saying what the setting does, is shown while the pointer is on it.

-- Starts laying out controls at the top of a page panel.
function Options:CreateLayout(panel)
  local layout = { panel = panel, offset = 0, indent = 0 }
  -- Pages built outside the window (none yet) still get somewhere to keep refreshers.
  panel.refreshers = panel.refreshers or {}
  panel.searchItems = panel.searchItems or {}
  panel.layout = layout
  return layout
end

-- Notes a control or a section's heading for the search: its name and tooltip, and where it
-- sits on the page (its top, height pixels tall).
local function AddSearchItem(layout, text, tooltip, top, height)
  local items = layout.panel.searchItems
  items[#items + 1] = { text = (text .. " " .. (tooltip or "")):lower(), name = text,
    tooltip = tooltip, section = layout.section, top = top, height = height }
end

-- Places region at the layout's next free line, indent pixels in, and moves down by height.
function Options:Place(layout, region, indent, height)
  region:SetPoint("TOPLEFT", layout.panel, "TOPLEFT", indent, -layout.offset)
  layout.offset = layout.offset + height + ns.Style.Options.ROW_GAP
end

-- Adds a heading in a Style font: the page's title (HEADING), or a section's (any other), which
-- gets room above it and a line under it, and indents what follows.
function Options:AddHeading(layout, text, fontKey)
  local Style = ns.Style
  local metrics = Style.Options
  local isTitle = fontKey == "HEADING"
  if layout.offset > 0 then
    layout.offset = layout.offset + (isTitle and metrics.HEADING_GAP or metrics.SECTION_GAP)
  end
  local heading = Style:CreateText(layout.panel, fontKey)
  heading:SetText(text)
  heading:SetPoint("TOPLEFT", layout.panel, "TOPLEFT", 0, -layout.offset)
  -- A heading is in no section; what follows it is in its own (a page's title starts none).
  layout.section = nil
  if not isTitle then
    AddSearchItem(layout, text, nil, layout.offset, heading:GetStringHeight())
    layout.section = text
  end
  layout.offset = layout.offset + heading:GetStringHeight() + metrics.HEADING_GAP
  if not isTitle then
    local line = layout.panel:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(metrics.DIVIDER_COLOR))
    line:SetSize(metrics.TEXT_WIDTH, metrics.DIVIDER_HEIGHT)
    line:SetPoint("TOPLEFT", layout.panel, "TOPLEFT", 0, -layout.offset)
    layout.offset = layout.offset + metrics.DIVIDER_HEIGHT + metrics.HEADING_GAP
  end
  layout.indent = isTitle and 0 or metrics.CONTROL_INDENT
end

-- Adds a line or two of plain text explaining the page or section above it; returns it.
function Options:AddDescription(layout, text)
  local Style = ns.Style
  local description = Style:CreateText(layout.panel, "SMALL")
  description:SetWidth(Style.Options.TEXT_WIDTH - layout.indent)
  description:SetText(text)
  self:Place(layout, description, layout.indent, description:GetStringHeight())
  return description
end

-- Adds a label with a control beside it, in the page's control column; returns the label.
function Options:AddRow(layout, text, control, tooltip, labelWidth)
  local Style = ns.Style
  local rowHeight = math.max(Style.Checkbox.SIZE, control:GetHeight())
  local label = Style:CreateText(layout.panel, "BODY")
  label:SetText(text)
  label:SetSize(labelWidth or Style.Options.LABEL_WIDTH, rowHeight)
  control:SetPoint("LEFT", label, "RIGHT")
  AddSearchItem(layout, text, tooltip, layout.offset, rowHeight)
  self:Place(layout, label, layout.indent, rowHeight)
  if tooltip then
    -- Font strings take no pointer: a frame over the label shows the tooltip, letting clicks by.
    local hover = CreateFrame("Frame", nil, layout.panel)
    hover:SetAllPoints(label)
    hover:SetMouseMotionEnabled(true)
    hover:SetMouseClickEnabled(false)
    AttachTooltip(hover, text, tooltip)
    AttachTooltip(control, text, tooltip)
  end
  return label
end

-- Adds a button to the right of a row's control (AddRow, AddDropdown...), so a row's action sits
-- beside what it acts on; every such button is the same width, so they line up down the page.
-- Returns the button.
function Options:AddRowButton(control, text, onClick, tooltip)
  local Style = ns.Style
  local button = Style:CreateButton(control:GetParent(), text)
  button:SetPoint("LEFT", control, "RIGHT", Style.Layout.SPACING, 0)
  button:SetScript("OnClick", onClick)
  AttachTooltip(button, text, tooltip)
  return button
end

-- Adds a checkbox, which carries its own label, under the current heading; value is a boolean or
-- a function returning it. Returns the checkbox.
function Options:AddCheckbox(layout, text, value, onClick, tooltip)
  local Style = ns.Style
  local checkbox = Style:CreateCheckbox(layout.panel, text)
  checkbox:SetChecked(Resolve(value))
  checkbox:SetScript("OnClick", onClick)
  -- Its name is part of it: clicking or pointing at the name works as on the box.
  checkbox:SetHitRectInsets(0, -checkbox.Text:GetStringWidth() - Style.Layout.SPACING, 0, 0)
  AttachTooltip(checkbox, text, tooltip)
  AddSearchItem(layout, text, tooltip, layout.offset, Style.Checkbox.SIZE)
  if type(value) == "function" then
    AddRefresher(layout, function()
      checkbox:SetChecked(value())
    end)
  end
  self:Place(layout, checkbox, layout.indent, Style.Checkbox.SIZE)
  return checkbox
end

-- Adds a labelled whole-number slider; value is a number or a function returning it, and
-- onChange(value) runs as the player moves it. Returns the label.
function Options:AddSlider(layout, text, value, minValue, maxValue, onChange, tooltip)
  local slider = ns.Style:CreateSlider(layout.panel, Resolve(value), minValue, maxValue,
    function(newValue)
      if not isRefreshing then
        onChange(newValue)
      end
    end)
  if type(value) == "function" then
    AddRefresher(layout, function()
      slider:SetValue(value())
    end)
  end
  return self:AddRow(layout, text, slider, tooltip)
end

-- Adds a list of sliders that each pick one of the same steps, the steps named once, over their
-- stops, in a row above them (Town, Zone, Region... over every slider). rows: { label, get
-- (returns a step's index), set(index), tooltip } each, top to bottom.
function Options:AddStepSliders(layout, stepNames, rows)
  local Style = ns.Style
  local metrics = Style.Options
  local slider = Style.Slider
  local labelWidth, width = metrics.STEP_LABEL_WIDTH, metrics.STEP_SLIDER_WIDTH
  local count = #stepNames
  local firstStop = slider.TRACK_INSET + slider.THUMB_WIDTH / 2
  local stopSpacing = (width - 2 * slider.TRACK_INSET - slider.THUMB_WIDTH) / (count - 1)

  local header = CreateFrame("Frame", nil, layout.panel)
  local nameHeight = 0
  for index, name in ipairs(stepNames) do
    local text = Style:CreateText(header, "SMALL")
    text:SetText(name)
    text:SetPoint("BOTTOM", header, "BOTTOMLEFT",
      labelWidth + firstStop + (index - 1) * stopSpacing, 0)
    nameHeight = math.max(nameHeight, text:GetStringHeight())
  end
  header:SetSize(labelWidth + width, nameHeight + metrics.STEP_NAME_GAP)
  self:Place(layout, header, layout.indent, header:GetHeight())

  for _, row in ipairs(rows) do
    local control = Style:CreateSlider(layout.panel, row.get(), 1, count, function(index)
      if not isRefreshing then
        row.set(index)
      end
    end, true)
    control:SetWidth(width)
    AddRefresher(layout, function()
      control:SetValue(row.get())
    end)
    self:AddRow(layout, row.label, control, row.tooltip, labelWidth)
  end
end

-- Adds a labelled dropdown filled by generator (whose choices read the settings, so it follows a
-- profile change); returns the dropdown.
function Options:AddDropdown(layout, text, generator, tooltip)
  local dropdown = ns.Style:CreateDropdown(layout.panel, ns.Style.Options.DROPDOWN_WIDTH)
  dropdown:SetupMenu(generator)
  -- A hidden dropdown builds its menu as it shows (CLAUDE.md section 9).
  AddRefresher(layout, function()
    if dropdown:IsVisible() then
      dropdown:GenerateMenu()
    end
  end)
  self:AddRow(layout, text, dropdown, tooltip)
  return dropdown
end

-- Adds a button, as wide as its label needs, under the current heading; returns it.
function Options:AddButton(layout, text, onClick, tooltip)
  local Style = ns.Style
  local button = Style:CreateButton(layout.panel, text)
  Style:FitButtonToLabels(button, text)
  button:SetWidth(math.max(button:GetWidth(), Style.Button.WIDE_WIDTH))
  button:SetScript("OnClick", onClick)
  AttachTooltip(button, text, tooltip)
  AddSearchItem(layout, text, tooltip, layout.offset, Style.Button.HEIGHT)
  self:Place(layout, button, layout.indent, Style.Button.HEIGHT)
  return button
end

-- Opens the settings window, or closes it if it is already open.
function Options:Toggle()
  if not self.window then
    CreateMainWindow()
  end
  self.window:SetShown(not self.window:IsShown())
end

-- Opens the settings window from the game's Options, closing those as Blizzard's own buttons
-- that lead to another window do.
local function OpenFromGameSettings()
  -- UNVERIFIED: that closing Blizzard's Options from addon code works in combat, untainted.
  SettingsPanel:Close(true)
  if not Options.window or not Options.window:IsShown() then
    Options:Toggle()
  end
end

-- Adds the addon to the game's Options (AddOns): a page with its name, what it is, and a button
-- opening its own settings window, where every setting is.
function Options:RegisterGameSettingsEntry()
  local Style = ns.Style
  local metrics = Style.Options
  local frame = CreateFrame("Frame")
  local title = Style:CreateText(frame, "HEADING")
  title:SetPoint("TOPLEFT", metrics.GAME_SETTINGS_INSET, -metrics.GAME_SETTINGS_INSET)
  title:SetText(L["Jukahama Map"])
  local text = Style:CreateText(frame, "BODY")
  text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -metrics.HEADING_GAP)
  text:SetWidth(metrics.TEXT_WIDTH)
  text:SetText(L["The map, the quest log and the dungeons and raids. Its settings have a window "
    .. "of their own (also /jmap)."])
  local button = Style:CreateButton(frame, L["Open settings"])
  Style:FitButtonToLabels(button, L["Open settings"])
  button:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -metrics.SECTION_GAP)
  button:SetScript("OnClick", OpenFromGameSettings)
  local category = Settings.RegisterCanvasLayoutCategory(frame, L["Jukahama Map"])
  Settings.RegisterAddOnCategory(category)
end
