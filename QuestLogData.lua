local addonName, ns = ...

-- The quest log's entries, read from the game: zone headings and the quests under them, as
-- Blizzard's quest log lists them. A search keeps the quests whose title, objectives text or
-- objectives contain the text, and the headings that still have one.
local Data = {}
ns.QuestData = Data

local NO_OBJECTIVES = {}
-- A finished quest's line when the game gives no turn-in text.
local TURN_IN_TEXT = ns.L["Ready for turn-in"]

-- The entries on show, and the reused tables they are made of.
local entries, pool = {}, {}
-- The lower-case text being searched for, or nil; and the headings' collapsed states from before
-- the search, by heading sort key, which it restores.
local searchText, savedHeaderStates

-- Returns entry table number n, reused between collections.
local function AcquireEntry(n)
  local entry = pool[n]
  if not entry then
    entry = {}
    pool[n] = entry
  end
  return entry
end

-- True when a quest matches the search (or nothing is searched for).
local function MatchesSearch(info, objectives)
  if not searchText then
    return true
  end
  if info.title:lower():find(searchText, 1, true) then
    return true
  end
  for _, objective in ipairs(objectives) do
    if objective.text and objective.text:lower():find(searchText, 1, true) then
      return true
    end
  end
  local _, objectivesText = GetQuestLogQuestText(info.questLogIndex)
  return objectivesText ~= nil and objectivesText:lower():find(searchText, 1, true) ~= nil
end

-- Expands every collapsed heading, noting how each was, so a search sees every quest.
local function SaveHeaderStates()
  savedHeaderStates = {}
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and info.isHeader then
      savedHeaderStates[info.headerSortKey] = info.isCollapsed
      if info.isCollapsed then
        ExpandQuestHeader(index)
      end
    end
  end
end

-- Puts every heading back as it was before the search.
local function RestoreHeaderStates()
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and info.isHeader then
      local wasCollapsed = savedHeaderStates[info.headerSortKey]
      if wasCollapsed == true then
        CollapseQuestHeader(index)
      elseif wasCollapsed == false then
        ExpandQuestHeader(index)
      end
    end
  end
  savedHeaderStates = nil
end

-- Searches for text (an empty text ends the search), as Blizzard's quest log does: all headings
-- open while searching, and close again after.
function Data:SetSearch(text)
  text = text and strtrim(text):lower() or ""
  searchText = text ~= "" and text or nil
  if searchText and not savedHeaderStates then
    SaveHeaderStates()
  elseif not searchText and savedHeaderStates then
    RestoreHeaderStates()
  end
end

-- True while the log is being searched.
function Data:IsSearching()
  return searchText ~= nil
end

-- Returns the entries to list: headings { isHeader, title, questLogIndex, isCollapsed, numQuests
-- (all its quests, shown or not) } and quests { title, level, questID,
-- questLogIndex, objectives, isComplete, isFailed, isFocused }.
function Data:Collect()
  wipe(entries)
  local count, heading = 0, nil
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and not info.isHidden then
      if info.isHeader then
        count = count + 1
        heading = AcquireEntry(count)
        heading.isHeader, heading.title, heading.questLogIndex = true, info.title, index
        heading.isCollapsed, heading.questID, heading.hasQuests = info.isCollapsed, nil, false
        heading.numQuests = 0
        entries[#entries + 1] = heading
      elseif heading then
        heading.numQuests = heading.numQuests + 1
      end
      -- The game lists a collapsed heading's quests too; the list leaves them out, as Blizzard's
      -- does. A search opens every heading, so it sees them all.
      if not info.isHeader and not (heading and heading.isCollapsed) then
        local questID = info.questID
        local objectives = C_QuestLog.GetQuestObjectives(questID) or NO_OBJECTIVES
        if MatchesSearch(info, objectives) then
          count = count + 1
          local quest = AcquireEntry(count)
          quest.isHeader, quest.title, quest.questID = false, info.title, questID
          quest.level = info.level
          quest.questLogIndex, quest.objectives = index, objectives
          quest.isComplete = C_QuestLog.IsComplete(questID)
          quest.isFailed = C_QuestLog.IsFailed(questID)
          quest.isFocused = questID == C_SuperTrack.GetSuperTrackedQuestID()
          if quest.isComplete then
            -- A finished quest lists what to do to turn it in instead, as Blizzard's list does.
            quest.turnIn = quest.turnIn or { {} }
            quest.turnIn[1].text = GetQuestLogCompletionText(index) or TURN_IN_TEXT
            quest.turnIn[1].finished = false
            quest.objectives = quest.turnIn
          end
          entries[#entries + 1] = quest
          if heading then
            heading.hasQuests = true
          end
        end
      end
    end
  end
  -- A search leaves out the headings none of whose quests match.
  if searchText then
    local kept = 0
    for i = 1, #entries do
      local entry = entries[i]
      if not entry.isHeader or entry.hasQuests then
        kept = kept + 1
        entries[kept] = entry
      end
    end
    for i = #entries, kept + 1, -1 do
      entries[i] = nil
    end
  end
  return entries
end

-- Opens or closes a heading. Left alone while searching: a search opens every heading, and one
-- closed then would drop out of the results with no row left to open it again.
function Data:ToggleHeader(entry)
  if savedHeaderStates then
    return
  end
  if entry.isCollapsed then
    ExpandQuestHeader(entry.questLogIndex)
  else
    CollapseQuestHeader(entry.questLogIndex)
  end
end

-- Collapses or expands every heading. While searching, every heading is open; the choice then
-- applies once the search ends.
function Data:SetAllHeadersCollapsed(isCollapsed)
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and info.isHeader then
      if savedHeaderStates then
        savedHeaderStates[info.headerSortKey] = isCollapsed
      elseif isCollapsed and not info.isCollapsed then
        CollapseQuestHeader(index)
      elseif not isCollapsed and info.isCollapsed then
        ExpandQuestHeader(index)
      end
    end
  end
end

-- Collapses every heading but zoneName's, which opens. Left alone while searching (a search
-- opens every heading).
function Data:CollapseToZone(zoneName)
  if savedHeaderStates then
    return
  end
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if info and info.isHeader then
      local isHere = info.title == zoneName
      if isHere and info.isCollapsed then
        ExpandQuestHeader(index)
      elseif not isHere and not info.isCollapsed then
        CollapseQuestHeader(index)
      end
    end
  end
end

-- Opens the heading questID is under, so its row is in the list (a quest chosen from outside).
function Data:ExpandQuestHeading(questID)
  local headerIndex = C_QuestLog.GetHeaderIndexForQuest(questID)
  local info = headerIndex and C_QuestLog.GetInfo(headerIndex)
  if info and info.isCollapsed then
    ExpandQuestHeader(headerIndex)
  end
end

-- Tracks or stops tracking every quest under the heading titled headingTitle, as Blizzard's
-- heading menu does. The heading is found by its title now: its place in the log may have changed
-- since the menu opened.
function Data:SetHeaderTracked(headingTitle, isTracked)
  local isUnder = false
  for index = 1, C_QuestLog.GetNumQuestLogEntries() do
    local info = C_QuestLog.GetInfo(index)
    if not info then
      return
    end
    if info.isHeader then
      if isUnder then
        return
      end
      isUnder = info.title == headingTitle
    elseif isUnder and not info.isHidden then
      local isWatched = QuestUtils_IsQuestWatched(info.questID)
      if isTracked and not isWatched then
        C_QuestLog.AddQuestWatch(info.questID)
      elseif not isTracked and isWatched then
        C_QuestLog.RemoveQuestWatch(info.questID)
      end
    end
  end
end

-- Returns the number of quests in the log and the most it can hold.
function Data:GetQuestCount()
  local _, numQuests = C_QuestLog.GetNumQuestLogEntries()
  return numQuests, C_QuestLog.GetMaxNumQuestsCanAccept()
end
