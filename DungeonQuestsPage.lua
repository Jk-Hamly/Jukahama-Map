local addonName, ns = ...

local L = ns.L
local C_QuestLog = C_QuestLog

-- The quests page beside an instance (the quests side tab on the map's dungeons panel): under the
-- instance's name, its attunement (the quests that let a player in) and its quests, each split
-- into chains (named after their last quest beside a chain's icon, a check mark once all done,
-- their quests numbered in the order they are done), every row's text lined up after its icon,
-- a quest in no chain standing alone, by level, from ns.INSTANCE_QUESTS (DungeonQuests.lua),
-- only those the player's side and class can take, each with whether the player has done it, has
-- it in their log (ready to hand in or not) or has not started it. It follows the quest log while
-- it shows. A quest with a spot on the world map lights up under the pointer, and a click takes
-- the map there.
local QuestsPage = {}
ns.QuestsPage = QuestsPage

-- A chain's name row ("Chain: <its last quest>") and a step in it ("2. <quest>").
local STEP_FORMAT = L["%d. %s"]
-- The words for each status.
local STATUS_TEXT = {
  done = L["Completed"],
  ready = L["Ready to turn in"],
  active = L["In progress"],
  new = L["Not started"],
}

-- Returns the status key of a row: done (any of its quests), in the log ready to hand in, in the
-- log, or not started.
local function GetStatus(row)
  for _, questID in ipairs(row.ids) do
    if C_QuestLog.IsQuestFlaggedCompleted(questID) then
      return "done"
    end
  end
  for _, questID in ipairs(row.ids) do
    if C_QuestLog.IsOnQuest(questID) then
      return C_QuestLog.ReadyForTurnIn(questID) and "ready" or "active"
    end
  end
  return "new"
end

-- True when the player's side and class can take the quest row.
local function IsForPlayer(row, side, classBit)
  if row.side ~= "" and row.side ~= side then
    return false
  end
  return row.classes == 0 or bit.band(row.classes, classBit) ~= 0
end

-- Takes the map to the clicked quest's spot (where it is given, else handed in).
local function OnRowClick(row)
  local at = row.at
  local x, y = ns.Data:GetWorldAtlasPosition(at[1], at[2], at[3])
  if x then
    ns.map:ShowAtlasPosition(x, y, ns.Style.Map.WAYPOINT_LEVEL)
  end
end

-- Fills a list row: a section's heading with its divider, or a quest with its status icon, its
-- title (the game's, else the data's), and its level and status under it.
local function InitRow(row, entry)
  local Style = ns.Style
  local Look = ns.Style.Dungeons
  if not row.title then
    row:SetScript("OnClick", OnRowClick)
    Style:SetUpRowHighlight(row)
    local book = Style.Spellbook
    row.heading = Style:CreateSpellbookText(row, book.FONT_NAME)
    row.heading:SetPoint("BOTTOMLEFT", 0, book.DIVIDER_HEIGHT + book.HEADING_GAP)
    row.chain = Style:CreateSpellbookText(row, book.FONT_DETAIL)
    row.chain:SetPoint("LEFT", Look.QUEST_ICON_SIZE + Look.QUEST_ICON_GAP, 0)
    row.chain:SetPoint("RIGHT")
    row.chain:SetWordWrap(false)
    row.divider = row:CreateTexture(nil, "ARTWORK")
    row.divider:SetAtlas(book.DIVIDER_ATLAS)
    row.divider:SetHeight(book.DIVIDER_HEIGHT)
    row.divider:SetPoint("BOTTOMLEFT")
    row.divider:SetPoint("BOTTOMRIGHT")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(Look.QUEST_ICON_SIZE, Look.QUEST_ICON_SIZE)
    row.icon:SetPoint("LEFT")
    row.title = Style:CreateSpellbookText(row, book.FONT_DETAIL)
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", Look.QUEST_ICON_GAP, book.ENTRY_TEXT_DROP)
    row.title:SetPoint("RIGHT")
    row.title:SetWordWrap(false)
    row.detail = Style:CreateSpellbookText(row, book.FONT_DETAIL)
    row.detail:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -book.ENTRY_LINE_GAP)
    row.detail:SetAlpha(book.INACTIVE_ALPHA)
  end
  local isHeading = entry.heading ~= nil
  local isQuest = entry.quest ~= nil
  -- Only a quest with a spot on the world map takes the pointer: it alone lights up and clicks.
  row.at = isQuest and entry.quest.at or nil
  row:EnableMouse(row.at ~= nil)
  row.heading:SetShown(isHeading)
  row.divider:SetShown(isHeading)
  row.chain:SetShown(entry.chain ~= nil)
  row.icon:SetShown(isQuest or entry.chain ~= nil)
  row.title:SetShown(isQuest)
  row.detail:SetShown(isQuest)
  if isHeading then
    row.heading:SetText(entry.heading)
    return
  elseif entry.gap then
    -- Space round a chain: nothing shows.
    return
  elseif not isQuest then
    row.chain:SetText(entry.chain)
    -- A chain all done shows the check mark instead of the chain's icon.
    local isDone = true
    for _, quest in ipairs(entry.steps) do
      if GetStatus(quest) ~= "done" then
        isDone = false
        break
      end
    end
    row.icon:SetAtlas(isDone and Look.QUEST_STATUS_ATLASES.done or Look.QUEST_CHAIN_ATLAS)
    return
  end
  local quest = entry.quest
  local status = GetStatus(quest)
  if status == "active" then
    row.icon:SetTexture(Look.QUEST_ACTIVE_FILE)
    -- A file keeps the last atlas's corner coordinates unless set back to the whole image.
    row.icon:SetTexCoord(0, 1, 0, 1)
  else
    row.icon:SetAtlas(Look.QUEST_STATUS_ATLASES[status])
  end
  local title = C_QuestLog.GetTitleForQuestID(quest.ids[1]) or quest.title
  row.title:SetText(entry.step and STEP_FORMAT:format(entry.step, title) or title)
  row.detail:SetText(("[%d] %s"):format(quest.level, STATUS_TEXT[status]))
end

-- Adds a chain's quests the player can take to entries: a chain of two or more under its name,
-- numbered in order; one alone as it is.
local function AddChain(entries, chain, side, classBit)
  local before = #entries
  local first = before + 1
  local count = 0
  local steps = {}
  for _, quest in ipairs(chain) do
    if IsForPlayer(quest, side, classBit) then
      count = count + 1
      steps[count] = quest
      entries[first + count] = { quest = quest, step = count }
    end
  end
  if count == 0 then
    return
  elseif count == 1 then
    -- Alone: no name row, no number.
    entries[first] = { quest = entries[first + 1].quest }
    entries[first + 1] = nil
    return
  end
  local last = entries[first + count].quest
  entries[first] = { chain = C_QuestLog.GetTitleForQuestID(last.ids[1]) or last.title,
    steps = steps }
  -- Space above the chain (unless a heading or the last chain's space is already there) and
  -- below it.
  local previous = entries[before]
  if previous and not previous.heading and not previous.gap then
    table.insert(entries, first, { gap = true })
  end
  entries[#entries + 1] = { gap = true }
end

-- Lists the instance's quests the player can take, under a heading per section, as new tables
-- (the list keeps a table's row look).
local function BuildEntries(data)
  local entries = {}
  if not data then
    return entries
  end
  local side = UnitFactionGroup("player") == "Horde" and "h" or "a"
  local classBit = 2 ^ (select(3, UnitClass("player")) - 1)
  local sections = { { data.attunement, L["Attunement Quests"] },
    { data.quests, L["Dungeon Quests"] } }
  for _, section in ipairs(sections) do
    local headingIndex = #entries + 1
    entries[headingIndex] = { heading = section[2] }
    for _, chain in ipairs(section[1]) do
      AddChain(entries, chain, side, classBit)
    end
    -- Nothing in it for this player: no heading either.
    if #entries == headingIndex then
      entries[headingIndex] = nil
    end
  end
  return entries
end

-- Shows the page's instance as it is now: its name, its quests, or a line saying it has none.
local function Fill(page)
  local start = debugprofilestop()
  local instance = page.getInstance()
  page.heading:SetText(instance and instance.name or "")
  local entries = BuildEntries(instance and ns.INSTANCE_QUESTS[instance.id])
  page.empty:SetShown(#entries == 0)
  ns.Style:SetListEntries(page.list, entries)
  -- The list keeps its place as quests change, but another instance starts at the top.
  if instance ~= page.shownInstance then
    page.shownInstance = instance
    page.list:ScrollToBegin()
  end
  ns:Debug(("Instance quests: filled in %.1f ms"):format(debugprofilestop() - start))
end

-- Fills the page on its first update after showing, still before that frame is drawn.
local function OnFirstUpdate(area)
  area:SetScript("OnUpdate", nil)
  Fill(area.questsPage)
end

-- Creates the page in area (shown and hidden by its owner); getInstance() returns the instance
-- (an ns.BOSS_LOOT entry) to show. The page fills as area shows, and follows quests being taken,
-- handed in or abandoned while it shows.
function QuestsPage:Create(area, getInstance)
  local Style = ns.Style
  local book = Style.Spellbook
  local Look = ns.Style.Dungeons
  local page = setmetatable({ area = area, getInstance = getInstance }, { __index = QuestsPage })
  area.questsPage = page
  local line
  page.heading, line = Style:AddSpellbookHeading(area, "")
  local list, view = Style:CreateScrollList(area, Look.QUEST_ROW_HEIGHT)
  list:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -book.HEADING_GAP)
  list:SetPoint("BOTTOMRIGHT", -Style.Layout.SCROLLBAR_GAP + book.SCROLLBAR_SHIFT, 0)
  view:SetElementInitializer("Button", InitRow)
  view:SetElementExtentCalculator(function(_, entry)
    if entry.heading then
      return Look.QUEST_SECTION_HEIGHT
    end
    if entry.gap then
      return Look.QUEST_CHAIN_GAP
    end
    return entry.chain and Look.QUEST_CHAIN_HEIGHT or Look.QUEST_ROW_HEIGHT
  end)
  page.list = list
  page.empty = Style:CreateSpellbookText(area, book.FONT_DETAIL)
  page.empty:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -book.HEADING_GAP)
  page.empty:SetText(L["No quests are known for this instance."])
  page.empty:Hide()
  -- Quest log changes come in bursts: one refresh on the next frame.
  local isQueued = false
  local function Refresh()
    isQueued = false
    if area:IsVisible() then
      Fill(page)
    end
  end
  local function QueueRefresh()
    if not isQueued then
      isQueued = true
      C_Timer.After(0, Refresh)
    end
  end
  area:HookScript("OnShow", function()
    area:SetScript("OnUpdate", OnFirstUpdate)
    ns.dungeons:RegisterEvent("QUEST_LOG_UPDATE", QueueRefresh)
    ns.dungeons:RegisterEvent("QUEST_TURNED_IN", QueueRefresh)
  end)
  area:HookScript("OnHide", function()
    ns.dungeons:UnregisterEvent("QUEST_LOG_UPDATE")
    ns.dungeons:UnregisterEvent("QUEST_TURNED_IN")
  end)
  return page
end
