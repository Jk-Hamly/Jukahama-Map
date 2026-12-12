local addonName, ns = ...

local L = ns.L
local Module = ns.questLog

local GameTooltip = GameTooltip

-- The quest list down the window's left: a search box, then the zone headings and their quests as
-- Blizzard's quest log lists them, each quest with its objectives and a box to track it. Rows are
-- pooled by the scroll list, so only those on show exist.
local List = {}
ns.QuestList = List

local scrollBox, searchBox, emptyText, countText
local selectedQuestID
-- True while the list sits on a page (beside the map): headings, objectives and the count in the
-- spellbook's dark ink instead of the colours made for dark panels.
local isInk = false

-- Returns a quest title's colour for the player's level, as Blizzard's list colours it.
local function GetDifficultyColorFor(questID)
  return GetDifficultyColor(C_PlayerInfo.GetContentDifficultyQuestForPlayer(questID))
end

-- Writes text in the page's near-black ink (or color, {r, g, b}): with a shadow of shadowColor
-- (a quest's title and level), else with none, the hard dark-panel shadow blurring it on
-- parchment.
local function Ink(text, shadowColor, color)
  local metrics = ns.Style.QuestLog
  text:SetTextColor(unpack(color or metrics.INK_COLOR))
  if shadowColor then
    text:SetShadowOffset(unpack(metrics.INK_SHADOW_OFFSET))
    text:SetShadowColor(unpack(shadowColor))
  else
    text:SetShadowOffset(0, 0)
  end
end

-- Returns how many of a quest's objectives the list shows (those with text).
local function CountObjectives(entry)
  local count = 0
  for _, objective in ipairs(entry.objectives) do
    if objective.text and objective.text ~= "" then
      count = count + 1
    end
  end
  return count
end

-- Returns a row's height: a heading's, or a quest's with a line per objective.
local function GetRowHeight(_, entry)
  local metrics = ns.Style.QuestLog
  if entry.isHeader then
    return metrics.HEADER_HEIGHT
  end
  return metrics.QUEST_HEIGHT + CountObjectives(entry) * metrics.OBJECTIVE_HEIGHT
    + metrics.QUEST_GAP
end

-- Shows a quest's tooltip: its state, objectives (or what to do to finish it) and the party's
-- progress, as Blizzard's quest list shows it.
local function ShowQuestTooltip(row)
  local entry = row.entry
  local questID = entry.questID
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:SetText(entry.title)
  -- The quest's type (dungeon, daily...) and time left, as Blizzard's quest list adds them.
  QuestUtil.SetQuestLegendToTooltip(questID, GameTooltip)
  GameTooltip_CheckAddQuestTimeToTooltip(GameTooltip, questID)
  if entry.isFailed then
    GameTooltip:AddLine(L["Failed"], RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
  end
  GameTooltip:AddLine(" ")
  if entry.isComplete then
    local completion = GetQuestLogCompletionText(entry.questLogIndex) or L["Ready for turn-in"]
    GameTooltip:AddLine(completion, 1, 1, 1, true)
  else
    local _, objectivesText = GetQuestLogQuestText(entry.questLogIndex)
    if objectivesText then
      GameTooltip:AddLine(objectivesText, 1, 1, 1, true)
    end
    for _, objective in ipairs(entry.objectives) do
      if objective.text and objective.text ~= "" then
        local color = objective.finished and GRAY_FONT_COLOR or HIGHLIGHT_FONT_COLOR
        GameTooltip:AddLine(L["- %s"]:format(objective.text), color.r, color.g, color.b, true)
      end
    end
    local requiredMoney = C_QuestLog.GetRequiredMoney(questID)
    if requiredMoney > 0 then
      GameTooltip:AddLine(L["- %s / %s"]:format(GetMoneyString(math.min(GetMoney(),
        requiredMoney)), GetMoneyString(requiredMoney)), 1, 1, 1)
    end
  end
  if QuestUtils_GetNumPartyMembersOnQuest(questID) > 0 then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Party members on this quest:"])
    GameTooltip:SetQuestPartyProgress(questID, true, true)
  end
  GameTooltip:Show()
end

-- Shows a quest's tooltip when the pointer enters its row.
local function OnRowEnter(row)
  if not row.entry.isHeader then
    ShowQuestTooltip(row)
    -- Lights the quest's marker up on maps that show Blizzard's markers, as its quest list does.
    POIButtonHighlightManager:SetHighlight(row.entry.questID)
  end
end

-- Hides the row's tooltip.
local function OnRowLeave(row)
  if GameTooltip:IsOwned(row) then
    GameTooltip:Hide()
  end
  POIButtonHighlightManager:ClearHighlight()
end

-- Plays Blizzard's check box sound: on as something is picked or ticked, off as it is unticked.
local function PlayClick(isOn)
  local sounds = ns.Style.ClickSounds
  C_Sound.PlaySound(isOn and sounds.ON or sounds.OFF)
end

-- Tracks or stops tracking a quest, with the check box sound for the way it goes.
local function ToggleTracking(questID)
  PlayClick(not QuestUtils_IsQuestWatched(questID))
  QuestMapQuestOptions_TrackQuest(questID)
end

-- Opens a quest's menu: track, focus, share and abandon, as Blizzard's quest list menu.
local function OpenQuestMenu(row, questID)
  MenuUtil.CreateContextMenu(row, function(_, root)
    local isWatched = QuestUtils_IsQuestWatched(questID)
    if not isWatched or QuestUtil.CanRemoveQuestWatch() then
      root:CreateButton(isWatched and L["Untrack"] or L["Track"], function()
        QuestMapQuestOptions_TrackQuest(questID)
      end)
    end
    if C_SuperTrack.GetSuperTrackedQuestID() ~= questID then
      root:CreateButton(L["Focus"], function()
        C_SuperTrack.SetSuperTrackedQuestID(questID)
      end)
    else
      root:CreateButton(L["Unfocus"], function()
        C_SuperTrack.SetSuperTrackedQuestID(0)
      end)
    end
    local share = root:CreateButton(L["Share"], function()
      QuestMapQuestOptions_ShareQuest(questID)
    end)
    share:SetEnabled(C_QuestLog.IsPushableQuest(questID) and IsInGroup())
    if C_QuestLog.CanAbandonQuest(questID) then
      root:CreateButton(L["Abandon"], function()
        QuestMapQuestOptions_AbandonQuest(questID)
      end)
    end
  end)
end

-- Opens a heading's menu: track or untrack all its quests, and collapse or expand every heading.
local function OpenHeadingMenu(row, headingTitle)
  MenuUtil.CreateContextMenu(row, function(_, root)
    root:CreateButton(L["Track all"], function()
      ns.QuestData:SetHeaderTracked(headingTitle, true)
    end)
    if QuestUtil.CanRemoveQuestWatch() then
      root:CreateButton(L["Untrack all"], function()
        ns.QuestData:SetHeaderTracked(headingTitle, false)
      end)
    end
    root:CreateDivider()
    root:CreateButton(L["Collapse all"], function()
      ns.QuestData:SetAllHeadersCollapsed(true)
    end)
    root:CreateButton(L["Expand all"], function()
      ns.QuestData:SetAllHeadersCollapsed(false)
    end)
  end)
end

-- A click on a row. Headings open, close, or (right) offer to track all. Quests: a link into an
-- open chat line, Blizzard's quest watch click (Shift by default) tracks or untracks, right opens
-- the menu, left shows the quest's details.
local function OnRowClick(row, mouseButton)
  local entry = row.entry
  if entry.isHeader then
    if mouseButton == "RightButton" then
      OpenHeadingMenu(row, entry.title)
    elseif not ns.QuestData:IsSearching() then
      PlayClick(true)
      ns.QuestData:ToggleHeader(entry)
    end
    return
  end
  if ChatFrameUtil.TryInsertQuestLinkForQuestID(entry.questID) then
    return
  end
  if mouseButton == "LeftButton" and IsModifiedClick("QUESTWATCHTOGGLE") then
    ToggleTracking(entry.questID)
  elseif mouseButton == "RightButton" then
    OpenQuestMenu(row, entry.questID)
  else
    -- Beside the map the page turns to the quest, with its own sound.
    if not Module:SelectQuest(entry.questID) then
      PlayClick(true)
    end
  end
end

-- Builds a row's parts the first time the list uses it.
local function BuildRow(row)
  local Style = ns.Style
  local metrics = Style.QuestLog
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", OnRowClick)
  row:SetScript("OnEnter", OnRowEnter)
  row:SetScript("OnLeave", OnRowLeave)
  Style:SetUpRowHighlight(row)

  row.collapseIcon = row:CreateTexture(nil, "ARTWORK")
  row.collapseIcon:SetSize(metrics.ICON_SIZE, metrics.ICON_SIZE)
  row.collapseIcon:SetPoint("TOPLEFT", 0, -(metrics.HEADER_HEIGHT - metrics.ICON_SIZE) / 2)

  row.title = Style:CreateText(row, "BODY")
  row.title:SetWordWrap(false)
  -- A quest's level tag ([40]) before its title, as wide as its text, in its difficulty's colour.
  row.level = Style:CreateText(row, "BODY")
  row.level:SetWordWrap(false)
  row.level:SetPoint("TOPLEFT", metrics.QUEST_INDENT, 0)
  row.level:SetHeight(metrics.QUEST_HEIGHT)

  -- Blizzard's focused-quest badge, in the indent before the focused quest's title.
  row.focusIcon = row:CreateTexture(nil, "ARTWORK")
  row.focusIcon:SetAtlas(Style.Atlases.QUEST_FOCUS)
  row.focusIcon:SetSize(metrics.ICON_SIZE, metrics.ICON_SIZE)
  row.focusIcon:SetPoint("TOPLEFT", 0, -(metrics.QUEST_HEIGHT - metrics.ICON_SIZE) / 2)

  row.objectives = {}
end

-- Returns a row's objective line number i, made when first needed.
local function GetObjectiveLine(row, i)
  local line = row.objectives[i]
  if not line then
    local Style = ns.Style
    local metrics = Style.QuestLog
    line = Style:CreateText(row, "SMALL")
    line:SetWordWrap(false)
    -- Lined up with the quest's title, after its level (InitRow places the title first).
    line:SetPoint("TOPLEFT", row.title, "TOPLEFT", 0,
      -(metrics.QUEST_HEIGHT + (i - 1) * metrics.OBJECTIVE_HEIGHT))
    line:SetPoint("RIGHT")
    row.objectives[i] = line
  end
  return line
end

-- Fills a pooled row for an entry: a heading or a quest with its objectives.
local function InitRow(row, entry)
  if not row.title then
    BuildRow(row)
  end
  local Style = ns.Style
  local metrics = Style.QuestLog
  row.entry = entry
  row.title:ClearAllPoints()
  local shownLines = 0
  if entry.isHeader then
    row.collapseIcon:SetAtlas(entry.isCollapsed and Style.Atlases.QUEST_EXPAND
      or Style.Atlases.QUEST_COLLAPSE)
    row.collapseIcon:Show()
    row.title:SetFontObject(isInk and metrics.INK_HEADER_FONT or Style.Fonts.HEADER)
    row.title:SetPoint("LEFT", row.collapseIcon, "RIGHT", Style.Layout.SPACING, 0)
    row.title:SetPoint("RIGHT")
    -- How many quests the zone holds, shown open or closed.
    row.title:SetText(L["%s (%d)"]:format(entry.title, entry.numQuests))
    -- Rows are reused: a former quest row would keep its difficulty colour.
    if isInk then
      Ink(row.title)
    else
      row.title:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
    end
    row.focusIcon:Hide()
    row.level:Hide()
  else
    row.collapseIcon:Hide()
    local font = isInk and metrics.INK_QUEST_FONT or Style.Fonts.BODY
    row.title:SetFontObject(font)
    row.level:SetFontObject(font)
    -- The quest's level first, as on Classic's quest log, then the title after it; the colour
    -- says how it compares (on a page, where the title is in ink, the level's alone).
    local color = GetDifficultyColorFor(entry.questID)
    local hasLevel = entry.level and entry.level > 0
    row.level:SetShown(hasLevel)
    if hasLevel then
      row.level:SetText(L["[%d]"]:format(entry.level))
      if isInk then
        Ink(row.level, metrics.INK_LEVEL_SHADOW_COLOR, metrics.INK_DIFFICULTY_COLORS[
          C_PlayerInfo.GetContentDifficultyQuestForPlayer(entry.questID)])
      else
        row.level:SetTextColor(color.r, color.g, color.b)
      end
      row.title:SetPoint("TOPLEFT", row.level, "TOPRIGHT", metrics.LEVEL_GAP, 0)
    else
      row.title:SetPoint("TOPLEFT", metrics.QUEST_INDENT, 0)
    end
    row.title:SetPoint("RIGHT")
    row.title:SetHeight(metrics.QUEST_HEIGHT)
    -- With Blizzard's quest type icons (daily, dungeon, important...), as its quest list shows.
    local text = QuestUtils_DecorateQuestText(entry.questID, entry.title)
    if entry.isFailed then
      text = L["%s (Failed)"]:format(text)
    elseif entry.isComplete then
      text = L["%s (Complete)"]:format(text)
    end
    row.title:SetText(text)
    if isInk then
      Ink(row.title, metrics.INK_TITLE_SHADOW_COLOR)
    else
      row.title:SetTextColor(color.r, color.g, color.b)
    end
    row.focusIcon:SetShown(entry.isFocused)
    for _, objective in ipairs(entry.objectives) do
      if objective.text and objective.text ~= "" then
        shownLines = shownLines + 1
        local line = GetObjectiveLine(row, shownLines)
        line:SetText(objective.text)
        if isInk then
          Ink(line)
          -- A finished objective fades on the page, as it greys on a dark panel.
          line:SetAlpha(objective.finished and Style.Spellbook.INACTIVE_ALPHA or 1)
        else
          -- Its own font again: no ink, its shadow back.
          line:SetFontObject(Style.Fonts.SMALL)
          line:SetAlpha(1)
          local lineColor = objective.finished and GRAY_FONT_COLOR or HIGHLIGHT_FONT_COLOR
          line:SetTextColor(lineColor.r, lineColor.g, lineColor.b)
        end
        line:Show()
      end
    end
  end
  for i = shownLines + 1, #row.objectives do
    row.objectives[i]:Hide()
  end
  -- On the page beside the map only the hover lights a row: the quest shown is its details.
  Style:SetRowSelected(row, not isInk and not entry.isHeader and entry.questID == selectedQuestID)
end

-- A change to the search text searches the log (typing, or the box's clear button).
local function OnSearchChanged(box)
  ns.QuestData:SetSearch(box:GetText())
  Module:QueueRefresh()
end

-- Creates the list in parent: a search box at the top with the quest count right of it, and the
-- scrolling list under them.
function List:Create(parent)
  local Style = ns.Style
  countText = Style:CreateText(parent, "BODY")
  countText:SetPoint("RIGHT", parent, "TOPRIGHT", 0, -Style.Toolbar.SEARCH_HEIGHT / 2)
  countText:SetJustifyH("RIGHT")
  -- The box ends where the count begins, so it narrows as the count's text widens.
  searchBox = Style:CreateSearchBox(parent)
  searchBox:SetPoint("TOPLEFT", Style.Toolbar.SEARCH_INSET, 0)
  searchBox:SetPoint("RIGHT", countText, "LEFT", -Style.Layout.SPACING, 0)
  searchBox.Instructions:SetText(L["Search quests"])
  searchBox:HookScript("OnTextChanged", OnSearchChanged)

  local view
  scrollBox, view = Style:CreateScrollList(parent)
  scrollBox:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -Style.Toolbar.SEARCH_INSET,
    -Style.Layout.SPACING)
  scrollBox:SetPoint("BOTTOMRIGHT", -Style.Layout.SCROLLBAR_GAP, 0)
  view:SetElementExtentCalculator(GetRowHeight)
  view:SetElementInitializer("Button", InitRow)

  -- Said in place of the list when it has nothing to show.
  emptyText = Style:CreateText(parent, "MUTED")
  emptyText:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", Style.Layout.SPACING, -Style.Layout.SPACING)
  emptyText:SetPoint("RIGHT", scrollBox)
  emptyText:Hide()
end

-- Shows how many quests are in the log, out of how many it holds.
function List:SetQuestCount(numQuests, maxQuests)
  countText:SetText(L["Quests: %d/%d"]:format(numQuests, maxQuests))
end

-- Lists entries (from Data:Collect), marking the selected quest; keeps the scroll position.
function List:SetEntries(entries, questID)
  selectedQuestID = questID
  ns.Style:SetListEntries(scrollBox, entries)
  if #entries == 0 then
    emptyText:SetText(ns.QuestData:IsSearching() and L["No quests match your search."]
      or L["You have no quests."])
  end
  emptyText:SetShown(#entries == 0)
end

-- Scrolls the list just enough to show a quest's row.
function List:ScrollToQuest(questID)
  scrollBox:ScrollToNearestByPredicate(function(elementData)
    return elementData.questID == questID
  end, 0, true)
end

-- Writes the list in the spellbook's ink (isOn, on a page) or in its usual colours; rows take it
-- as the list is next filled.
function List:SetInk(isOn)
  isInk = isOn
  if isOn then
    Ink(countText)
  else
    countText:SetFontObject(ns.Style.Fonts.BODY)
  end
end
