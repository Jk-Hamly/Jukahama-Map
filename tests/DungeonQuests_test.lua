-- Plain Lua 5.1 test of the dungeons' quests (DungeonQuests.lua) outside the game: they load, and
-- every instance and quest row has the fields the quests page reads without checking. Not loaded
-- by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/DungeonQuests_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

local ns = {}
assert(loadfile("Jukahama_Map/DungeonQuests.lua"))("Jukahama_Map", ns)
assert(loadfile("Jukahama_Map/DungeonLoot.lua"))("Jukahama_Map", ns)
local SIDES = { [""] = true, a = true, h = true }
local known = {}
for _, instance in ipairs(ns.BOSS_LOOT) do
  known[instance.id] = true
end

local instances, quests = 0, 0
for mapID, instance in pairs(ns.INSTANCE_QUESTS) do
  instances = instances + 1
  Check(known[mapID], "instance " .. mapID .. " has quests but no loot page to show them beside")
  for _, section in ipairs({ "attunement", "quests" }) do
    -- The page walks both lists of every instance: an empty one is a table, never nil.
    Check(type(instance[section]) == "table", ("instance %d has no %s list"):format(mapID, section))
    for _, chain in ipairs(instance[section] or {}) do
      Check(#chain > 0, ("instance %d has an empty chain"):format(mapID))
      for _, quest in ipairs(chain) do
        quests = quests + 1
        local where = ("instance %d, quest %s"):format(mapID, tostring(quest.title))
        Check(type(quest.ids) == "table" and type(quest.ids[1]) == "number", where .. ": no ID")
        Check(type(quest.title) == "string" and quest.title ~= "", where .. ": no title")
        Check(type(quest.level) == "number", where .. ": no level")
        Check(SIDES[quest.side], where .. ": side is not \"\", a or h")
        Check(type(quest.classes) == "number", where .. ": no classes mask")
        -- Where the map goes on a click: a spot on a continent, or none.
        local at = quest.at
        Check(at == nil or ((at[1] == 0 or at[1] == 1) and type(at[2]) == "number"
          and type(at[3]) == "number"), where .. ": its spot is not on a continent")
        Check(quest.start == nil or quest.start == "ender" or quest.start == "inside",
          where .. ": its start is not ender or inside")
        Check(quest.start ~= "ender" or at ~= nil, where .. ": an ender's spot with no spot")
        -- Its rewards, each there only when it has one.
        Check(quest.xp == nil or quest.xp > 0, where .. ": no experience given as a number")
        Check(quest.money == nil or quest.money > 0, where .. ": no money given as a number")
        for _, list in pairs({ items = quest.items, choice = quest.choice }) do
          Check(type(list[1]) == "number", where .. ": an empty or bad reward item list")
        end
      end
    end
  end
end
Check(instances > 0 and quests > 0, "no instance quests in the data")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print(("DungeonQuests test: all checks passed (%d instances, %d quests)"):format(instances, quests))
