-- Plain Lua 5.1 test of the dungeons' boss drops (DungeonLoot.lua) outside the game: they load,
-- and every boss's drops read as the loot page reads them. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/DungeonLoot_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

local ns = {}
assert(loadfile("Jukahama_Map/DungeonLoot.lua"))("Jukahama_Map", ns)
Check(#ns.BOSS_LOOT > 0, "no dungeons in the loot data")
for _, instance in ipairs(ns.BOSS_LOOT) do
  Check(instance.name and instance.levels and #instance.bosses > 0,
    "an instance lacks a name, levels or bosses")
  for _, boss in ipairs(instance.bosses) do
    local _, read = boss.loot:gsub("(%d+):([%d%.]+)", "")
    local _, listed = boss.loot:gsub("[^;]+", "")
    Check(read == listed, boss.name .. "'s drops do not all read")
    -- Nothing but "item:chance;...": a chance written as 5e-05 would read as 5.
    Check(not boss.loot:find("[^%d:;%.]"), boss.name .. "'s drops hold more than IDs and chances")
  end
end

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("DungeonLoot test: all checks passed")
