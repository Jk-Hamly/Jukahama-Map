local addonName, ns = ...

local L = ns.L
local Style = ns.Style
local Spellbook = Style.Spellbook

-- The list of every dungeon and raid (ns.BOSS_LOOT) in level order under its heading and a
-- search: typing filters the list to the instances whose name, a boss's or a drop's matches, and
-- offers the best matches under the box (instances, then bosses, then items). Clicking an
-- instance or picking a suggestion calls the list's onPick(list, index, bossName, itemID). The
-- journal's dungeon page has one on its left page, the dungeons panel beside the map another.
local InstanceList = {}
InstanceList.__index = InstanceList
ns.InstanceList = InstanceList

-- The section each kind of instance is listed under.
local KIND_TITLES = { dungeon = L["Dungeons"], raid = L["Raids"] }

-- Items' names in lower case (false when the game has none) and the items a search has asked
-- the game for, shared by every list; and the lists made.
local itemNames, requested = {}, {}
local lists = {}

-- Returns an item's name in lower case, or nil while the game has none; asks the game for it the
-- first time.
local function GetItemSearchName(itemID)
  local name = itemNames[itemID]
  if name == nil then
    name = C_Item.GetItemNameByID(itemID)
    if name then
      name = name:lower()
      itemNames[itemID] = name
    elseif not requested[itemID] then
      -- shortcut: the first search asks for every item not cached yet (about 1,800 at most, once
      -- a session); spread the requests over frames if that ever shows as a hitch.
      requested[itemID] = true
      C_Item.RequestLoadItemDataByID(itemID)
    end
  end
  return name or nil
end

-- Returns whether an instance matches text (its name, a boss's, or one of a boss's drops), the
-- first boss it matches by (nil when its own name matches) and the item, when a drop's name
-- matched.
local function MatchInstance(instance, text)
  if instance.name:lower():find(text, 1, true) then
    return true, nil, nil
  end
  for _, boss in ipairs(instance.bosses) do
    if boss.name:lower():find(text, 1, true) then
      return true, boss.name, nil
    end
    for itemID in boss.loot:gmatch("(%d+):") do
      itemID = tonumber(itemID)
      local name = GetItemSearchName(itemID)
      if name and name:find(text, 1, true) then
        return true, boss.name, itemID
      end
    end
  end
  return false, nil, nil
end

-- Returns the list's rows: a title over each kind, then its instances; while searching, only the
-- instances that match, each with the boss and item it matched by.
local function BuildEntries(list)
  local entries, lastKind = {}, nil
  for index, instance in ipairs(ns.BOSS_LOOT) do
    local isMatch, boss, item = true, nil, nil
    if list.searchText ~= "" then
      isMatch, boss, item = MatchInstance(instance, list.searchText)
    end
    if isMatch then
      if instance.kind ~= lastKind then
        lastKind = instance.kind
        entries[#entries + 1] = { title = KIND_TITLES[instance.kind] or instance.kind }
      end
      entries[#entries + 1] = { index = index, name = instance.name, levels = instance.levels,
        boss = boss, item = item }
    end
  end
  if #entries == 0 then
    entries[1] = { title = L["No matches"] }
  end
  return entries
end

-- An instance was clicked: its list picks it, at the boss or item the search matched it by.
local function OnInstanceClick(row)
  if row.index then
    row.list:onPick(row.index, row.boss, row.item)
  end
end

-- Shows one instance (or a kind's title) in the list.
local function InitInstanceRow(list, row, entry)
  local Look = ns.Style.Dungeons
  if not row.name then
    row.list = list
    row.name = Style:CreateSpellbookText(row, Spellbook.FONT_DETAIL)
    row.name:SetPoint("LEFT", Look.CATEGORY_INDENT, 0)
    row.name:SetWordWrap(false)
    row.levels = Style:CreateSpellbookText(row, Spellbook.FONT_DETAIL)
    row.levels:SetPoint("RIGHT")
    row.levels:SetJustifyH("RIGHT")
    row.name:SetPoint("RIGHT", row.levels, "LEFT", -Spellbook.HEADING_GAP, 0)
    row.title = Style:CreateSpellbookText(row, Spellbook.FONT_NAME)
    row.title:SetPoint("LEFT")
    row:SetScript("OnClick", OnInstanceClick)
    Style:SetUpRowHighlight(row)
  end
  local isTitle = entry.title ~= nil
  row.title:SetShown(isTitle)
  row.name:SetShown(not isTitle)
  row.levels:SetShown(not isTitle)
  -- A title is not a choice: no hover, no click.
  row:EnableMouse(not isTitle)
  row.index = entry.index
  row.boss = entry.boss
  row.item = entry.item
  if isTitle then
    row.title:SetText(entry.title)
    Style:SetRowSelected(row, false)
  else
    row.name:SetText(entry.name)
    row.levels:SetText(entry.levels)
    Style:SetRowSelected(row, false)
  end
end

-- Adds a suggestion; returns true once there are as many as are shown.
local function AddSuggestion(list, suggestion)
  local suggestions = list.suggestions
  suggestions[#suggestions + 1] = suggestion
  return #suggestions >= ns.Style.Dungeons.SUGGESTION_COUNT
end

-- Finds the best matches for the search: instances by name, then bosses, then items, each in
-- level order, as many as are shown.
local function FindSuggestions(list)
  wipe(list.suggestions)
  list.highlighted = 1
  local text = list.searchText
  if text == "" then
    return
  end
  for index, instance in ipairs(ns.BOSS_LOOT) do
    if instance.name:lower():find(text, 1, true)
        and AddSuggestion(list, { index = index, name = instance.name, detail = instance.levels,
          atlas = ns.Style.Dungeons.SUGGESTION_ICONS[instance.kind] }) then
      return
    end
  end
  for index, instance in ipairs(ns.BOSS_LOOT) do
    for _, boss in ipairs(instance.bosses) do
      if boss.name:lower():find(text, 1, true) and AddSuggestion(list, { index = index,
          boss = boss.name, name = boss.name, detail = instance.name,
          atlas = ns.Style.Dungeons.SUGGESTION_ICONS.boss }) then
        return
      end
    end
  end
  for index, instance in ipairs(ns.BOSS_LOOT) do
    for _, boss in ipairs(instance.bosses) do
      for itemID in boss.loot:gmatch("(%d+):") do
        itemID = tonumber(itemID)
        local name = GetItemSearchName(itemID)
        if name and name:find(text, 1, true) and AddSuggestion(list, { index = index,
            boss = boss.name, item = itemID, name = C_Item.GetItemNameByID(itemID) or name,
            detail = instance.name, icon = C_Item.GetItemIconByID(itemID) }) then
          return
        end
      end
    end
  end
end

-- Shows the suggestions under the search box, the one Enter picks marked; none hides the panel.
-- While any show, they close by themselves once the pointer has been off them a while.
local function ShowSuggestions(list)
  local suggestions = list.suggestions
  local shown = #suggestions
  for i, row in ipairs(list.suggestionRows) do
    local suggestion = suggestions[i]
    if suggestion then
      row.suggestion = suggestion
      row.label:SetText(suggestion.name)
      row.detail:SetText(suggestion.detail)
      if suggestion.atlas then
        row.icon:SetAtlas(suggestion.atlas)
      else
        row.icon:SetTexture(suggestion.icon)
        -- A file keeps the last atlas's corner coordinates unless set back to the whole image.
        row.icon:SetTexCoord(0, 1, 0, 1)
      end
      Style:SetRowSelected(row, i == list.highlighted)
      row:Show()
    else
      row:Hide()
    end
  end
  local padding = ns.Style.Dungeons.SUGGESTION_PADDING
  list.suggestionPanel:SetHeight(padding * 2 + shown * Style.List.ROW_HEIGHT)
  list.suggestionPanel:SetShown(shown > 0)
  if shown > 0 and list.restartAutoClose then
    list.restartAutoClose()
  end
end

-- Filters the list by the search, and updates the suggestions while the search is in use
-- (typing in it, or its suggestions open): a name arriving later never reopens them.
local function ApplySearch(list)
  list.isSearchQueued = false
  Style:SetListEntries(list.scrollBox, BuildEntries(list))
  if list.searchBox:HasFocus() or list.suggestionPanel:IsShown() then
    FindSuggestions(list)
    ShowSuggestions(list)
  end
end

-- Filters the list on the next frame, once however many changes come before it.
local function QueueSearch(list)
  if not list.isSearchQueued then
    list.isSearchQueued = true
    C_Timer.After(0, list.applySearch)
  end
end

-- Searches again a little later for item names that arrived, however many arrive meanwhile; a
-- search typed in the meantime still runs on the next frame (QueueSearch).
local function QueueNamesSearch(list)
  if not list.isNamesSearchQueued then
    list.isNamesSearchQueued = true
    C_Timer.After(ns.Style.Dungeons.ITEM_NAMES_SEARCH_SECONDS, list.applyNamesSearch)
  end
end

-- The search changed (typing, or the box's clear button).
local function OnSearchChanged(box)
  local list = box.list
  list.searchText = box:GetText():lower()
  QueueSearch(list)
end

-- Opens a suggestion's instance at its boss or item, and closes the suggestions.
local function PickSuggestion(list, suggestion)
  list.searchBox:ClearFocus()
  list:CloseSuggestions()
  list:onPick(suggestion.index, suggestion.boss, suggestion.item)
end

-- Enter in the search opens the marked suggestion.
local function OnSearchEnterPressed(box)
  local list = box.list
  local suggestion = list.suggestions[list.highlighted]
  if suggestion then
    PickSuggestion(list, suggestion)
  elseif list.searchText ~= "" then
    ns:Debug(("Dungeons: nothing matches %q"):format(list.searchText))
  end
end

-- The up and down arrows move the mark through the suggestions.
local function OnSearchArrowPressed(box, key)
  local list = box.list
  local shown = #list.suggestions
  if shown == 0 then
    return
  end
  if key == "UP" then
    list.highlighted = list.highlighted > 1 and list.highlighted - 1 or shown
  elseif key == "DOWN" then
    list.highlighted = list.highlighted < shown and list.highlighted + 1 or 1
  end
  ShowSuggestions(list)
end

-- A clicked suggestion is picked.
local function OnSuggestionClick(row)
  PickSuggestion(row.list, row.suggestion)
end

-- Builds the suggestions' panel under the search box, over the instance list.
local function CreateSuggestions(list, area)
  local Look = ns.Style.Dungeons
  local padding = Look.SUGGESTION_PADDING
  local searchBox = list.searchBox
  local panel = CreateFrame("Frame", nil, area, Style.Templates.FLOATING_PANEL)
  panel:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -Style.Toolbar.SEARCH_INSET, 0)
  panel:SetPoint("RIGHT", searchBox, "RIGHT")
  panel:SetFrameLevel(list.scrollBox:GetFrameLevel() + Look.SUGGESTION_FRAME_LEVEL)
  panel:EnableMouse(true)
  panel:Hide()
  Style:RegisterPopup(panel)
  list.suggestionPanel = panel
  list.restartAutoClose = Style:AutoClose(panel, searchBox, function()
    return #list.suggestions > 0
  end, function()
    list:CloseSuggestions()
  end)
  local rowHeight = Style.List.ROW_HEIGHT
  for i = 1, Look.SUGGESTION_COUNT do
    local row = CreateFrame("Button", nil, panel)
    row.list = list
    row:SetHeight(rowHeight)
    row:SetPoint("TOPLEFT", padding, -(padding + (i - 1) * rowHeight))
    row:SetPoint("RIGHT", -padding, 0)
    -- Where it is on the right, whole; the name fills what is left and is cut short.
    local detail = Style:CreateText(row, "SMALL")
    detail:SetPoint("RIGHT")
    detail:SetJustifyH("RIGHT")
    row.detail = detail
    -- What it leads to (an instance, a boss or an item), then its name.
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(Look.SUGGESTION_ICON_SIZE, Look.SUGGESTION_ICON_SIZE)
    icon:SetPoint("LEFT", Style.Toolbar.SEARCH_INSET, 0)
    row.icon = icon
    local label = Style:CreateText(row, "BODY")
    label:SetPoint("LEFT", icon, "RIGHT", Style.Layout.SPACING, 0)
    label:SetPoint("RIGHT", detail, "LEFT", -Style.Layout.SPACING, 0)
    label:SetWordWrap(false)
    row.label = label
    Style:SetUpRowHighlight(row)
    row:SetScript("OnClick", OnSuggestionClick)
    row:Hide()
    list.suggestionRows[i] = row
  end
end

-- An item's data arrived: every list whose search was waiting for its name searches again, a
-- little later, so the hundreds of names a first search asks for bring a few searches, not one
-- a frame.
local function OnItemLoaded(itemID, success)
  if not requested[itemID] then
    return
  end
  requested[itemID] = nil
  local name = success and C_Item.GetItemNameByID(itemID)
  itemNames[itemID] = name and name:lower() or false
  for _, list in ipairs(lists) do
    if list.searchText ~= "" then
      QueueNamesSearch(list)
    end
  end
end

-- Builds a list in area (a spellbook page's writing area): its heading, search box, the
-- scrolling list and the search's suggestions. onPick(list, index, bossName, itemID) is called
-- as an instance is clicked or a suggestion picked. Returns the list.
function InstanceList:Create(area, onPick)
  local Look = ns.Style.Dungeons
  local list = setmetatable({ onPick = onPick, searchText = "",
    suggestions = {}, suggestionRows = {}, highlighted = 1, isSearchQueued = false,
    isNamesSearchQueued = false }, InstanceList)
  list.applySearch = function()
    ApplySearch(list)
  end
  list.applyNamesSearch = function()
    list.isNamesSearchQueued = false
    ApplySearch(list)
  end
  local _, line = Style:AddSpellbookHeading(area, L["Dungeons and Raids"])
  local listRight = -Style.Layout.SCROLLBAR_GAP + Spellbook.SCROLLBAR_SHIFT
  -- The search stays at the top of the page, over the list that scrolls.
  local searchBox = Style:CreateSearchBox(area)
  searchBox.list = list
  searchBox:SetPoint("TOPLEFT", line, "BOTTOMLEFT", Style.Toolbar.SEARCH_INSET,
    -Spellbook.HEADING_GAP)
  searchBox:SetPoint("RIGHT", area, "RIGHT", listRight, 0)
  searchBox.Instructions:SetText(L["Search dungeons, bosses, items"])
  searchBox:HookScript("OnTextChanged", OnSearchChanged)
  searchBox:HookScript("OnEnterPressed", OnSearchEnterPressed)
  searchBox:HookScript("OnArrowPressed", OnSearchArrowPressed)
  list.searchBox = searchBox
  local scrollBox, view = Style:CreateScrollList(area, Look.CATEGORY_HEIGHT)
  scrollBox:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -Style.Toolbar.SEARCH_INSET,
    -Spellbook.HEADING_GAP)
  scrollBox:SetPoint("BOTTOMRIGHT", listRight, 0)
  view:SetElementInitializer("Button", function(row, entry)
    InitInstanceRow(list, row, entry)
  end)
  list.scrollBox = scrollBox
  CreateSuggestions(list, area)
  -- Item names arrive while the list shows, for its search.
  ns.LootPage:FollowItemsWhileShown(area)
  ns.LootPage:SetItemListener(OnItemLoaded)
  lists[#lists + 1] = list
  return list
end

-- Shows the list as it is now.
function InstanceList:Refresh()
  Style:SetListEntries(self.scrollBox, BuildEntries(self))
end

-- Closes the suggestions; the typed text and the filtered list stay.
function InstanceList:CloseSuggestions()
  wipe(self.suggestions)
  ShowSuggestions(self)
end
