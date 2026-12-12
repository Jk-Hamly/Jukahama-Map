-- Plain Lua 5.1 test of the quest log's entries (QuestLogData.lua) outside the game, over a small
-- made-up quest log: headings and quests are listed as the game has them, a collapsed heading's
-- quests are counted but not listed, a search opens every heading, drops those with no match and
-- puts each back as it was, a heading cannot be closed while searching, and tracking a heading's
-- quests finds it by its title. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/QuestLogData_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

-- The game's quest log: headings (sort key = title) and the quests under them.
local log = {
  { isHeader = true, title = "Durotar", isCollapsed = false },
  { title = "Lazy Peons", questID = 1, level = 4 },
  { title = "Wolf Hides", questID = 2, level = 6, objectives = { { text = "Hides: 0/5" } } },
  { isHeader = true, title = "The Barrens", isCollapsed = true },
  { title = "Plainstrider Menace", questID = 3, level = 12,
    objectives = { { text = "Wolf Jaws: 1/4" } } },
  { title = "Raptor Thieves", questID = 4, level = 13 },
}
local watched = {}

function wipe(t)
  for key in pairs(t) do
    t[key] = nil
  end
  return t
end
function strtrim(text) return (text:gsub("^%s+", ""):gsub("%s+$", "")) end
function ExpandQuestHeader(index) log[index].isCollapsed = false end
function CollapseQuestHeader(index) log[index].isCollapsed = true end
function GetQuestLogQuestText() return "", "" end
function GetQuestLogCompletionText() return nil end
function QuestUtils_IsQuestWatched(questID) return watched[questID] == true end
C_SuperTrack = { GetSuperTrackedQuestID = function() return 0 end }
C_QuestLog = {
  GetNumQuestLogEntries = function() return #log, 4 end,
  GetInfo = function(index)
    local row = log[index]
    if not row then
      return nil
    end
    return { isHeader = row.isHeader == true, title = row.title, questID = row.questID,
      level = row.level, isCollapsed = row.isCollapsed == true, isHidden = false,
      headerSortKey = row.title, questLogIndex = index }
  end,
  GetQuestObjectives = function(questID)
    for _, row in ipairs(log) do
      if row.questID == questID then
        return row.objectives
      end
    end
  end,
  IsComplete = function() return false end,
  IsFailed = function() return false end,
  AddQuestWatch = function(questID) watched[questID] = true end,
  RemoveQuestWatch = function(questID) watched[questID] = nil end,
  GetMaxNumQuestsCanAccept = function() return 25 end,
}

local ns = { L = setmetatable({}, { __index = function(_, key) return key end }) }
assert(loadfile("Jukahama_Map/QuestLogData.lua"))("Jukahama_Map", ns)
local Data = ns.QuestData

-- Returns the listed entries' titles, in order, joined with "|".
local function Titles()
  local titles = {}
  for index, entry in ipairs(Data:Collect()) do
    titles[index] = entry.title
  end
  return table.concat(titles, "|")
end

-- Returns the listed entry with a title.
local function Find(title)
  for _, entry in ipairs(Data:Collect()) do
    if entry.title == title then
      return entry
    end
  end
end

-- A collapsed heading is listed with its count, its quests are not.
Check(Titles() == "Durotar|Lazy Peons|Wolf Hides|The Barrens", "the list is " .. Titles())
Check(Find("The Barrens").numQuests == 2, "a collapsed heading did not count its quests")
Check(Find("Durotar").isHeader and not Find("Wolf Hides").isHeader, "headings and quests mixed")

-- A search opens every heading and finds titles and objectives.
Data:SetSearch("  WOLF ")
Check(Data:IsSearching(), "a search did not start")
Check(Titles() == "Durotar|Wolf Hides|The Barrens|Plainstrider Menace",
  "the search lists " .. Titles())
-- A heading none of whose quests match is left out.
Data:SetSearch("raptor")
Check(Titles() == "The Barrens|Raptor Thieves", "the search lists " .. Titles())

-- A heading stays open while searching: closed, it would leave the results for good.
Data:SetSearch("wolf")
Data:ToggleHeader(Find("Durotar"))
Check(Titles() == "Durotar|Wolf Hides|The Barrens|Plainstrider Menace",
  "a heading closed during a search; the list is " .. Titles())

-- Ending the search puts every heading back as it was.
Data:SetSearch("")
Check(not Data:IsSearching(), "the search did not end")
Check(Titles() == "Durotar|Lazy Peons|Wolf Hides|The Barrens",
  "after the search the list is " .. Titles())

-- Outside a search a heading opens and closes.
Data:ToggleHeader(Find("The Barrens"))
Check(Titles() == "Durotar|Lazy Peons|Wolf Hides|The Barrens|Plainstrider Menace|Raptor Thieves",
  "an opened heading lists " .. Titles())

-- Tracking a heading's quests finds it by title, wherever it now is in the log.
table.insert(log, 1, { title = "Stray Quest", questID = 9, level = 1 })
table.insert(log, 1, { isHeader = true, title = "Orgrimmar", isCollapsed = false })
Data:SetHeaderTracked("The Barrens", true)
Check(watched[3] and watched[4] and not watched[1] and not watched[2] and not watched[9],
  "tracking a heading tracked the wrong quests")
Data:SetHeaderTracked("The Barrens", false)
Check(not watched[3] and not watched[4], "untracking a heading left its quests tracked")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("QuestLogData test: all checks passed")
