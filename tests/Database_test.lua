-- Plain Lua 5.1 test of Database.lua outside the game: a part keeps one live settings table
-- through every profile change, switching saves the old profile's values apart, and duplicating,
-- resetting and deleting profiles touch only what they should. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/Database_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

function UnitName() return "Ann" end
function GetRealmName() return "Realm" end
local inCombat = false
function InCombatLockdown() return inCombat end

local notified = 0
local ns = {
  L = setmetatable({}, { __index = function(_, key) return key end }),
  Style = { Options = { WINDOW_WIDTH = 1, WINDOW_HEIGHT = 1 } },
  NotifyProfileChanged = function() notified = notified + 1 end,
}
JukahamaMapDB = { profiles = { Default = { Map = { zoom = 2 } } } }
assert(loadfile("Jukahama_Map/Database.lua"))("Jukahama_Map", ns)
local Database = ns.Database
Database:Initialize()
local map = { name = "Map", defaults = { zoom = 1, layout = { x = 0 } },
  globalDefaults = { pins = {} } }
Database:ConnectPart(map)
local live, layout = map.db, map.db.layout
Check(map.db.zoom == 2 and map.db.layout.x == 0, "saved values and defaults did not combine")
Check(type(map.global.pins) == "table", "account-wide data has no defaults")

-- A new profile starts as a copy of the current one; the old one keeps its values apart.
Check(Database:SetProfile("Raid"), "could not switch profiles")
map.db.zoom = 7
Check(map.db == live and map.db.layout == layout, "the live table was replaced")
Check(JukahamaMapDB.profiles.Default.Map.zoom == 2, "the old profile changed with the new")
Check(JukahamaMapDB.profileKeys["Ann - Realm"] == "Raid", "the choice was not saved")
Check(Database:SetProfile("Default") and map.db.zoom == 2, "switching back lost the values")
Check(JukahamaMapDB.profiles.Raid.Map.zoom == 7, "the left profile lost its values")
Check(JukahamaMapDB.profiles.Raid.Map ~= live, "a saved profile shares the live table")
Check(JukahamaMapDB.profileKeys["Ann - Realm"] == nil, "Default was stored as a choice")

-- Duplicating copies values, never tables, and leaves this character's profile as it is.
local copyName = Database:DuplicateProfile("Raid")
Check(JukahamaMapDB.profiles[copyName].Map.zoom == 7, "the duplicate lost the values")
Check(JukahamaMapDB.profiles[copyName].Map ~= JukahamaMapDB.profiles.Raid.Map,
  "the duplicate shares a table with its profile")
Check(map.db.zoom == 2 and Database:GetProfileName() == "Default", "duplicating switched profiles")

-- Resetting puts the defaults back in the same table.
Database:ResetProfile()
Check(map.db.zoom == 1 and map.db == live and map.db.layout == layout, "reset broke the table")
Check(JukahamaMapDB.profiles.Raid.Map.zoom == 7, "reset touched another profile")

-- Deleting forgets the profile and every character's choice of it.
JukahamaMapDB.profileKeys["Bo - Realm"] = "Raid"
Database:DeleteProfile("Raid")
Check(JukahamaMapDB.profiles.Raid == nil, "the profile was not deleted")
Check(JukahamaMapDB.profileKeys["Bo - Realm"] == nil, "a character still points at it")

-- No profile changes in combat.
inCombat = true
local changed = notified
Check(not Database:SetProfile("Default2"), "a profile changed in combat")
Check(notified == changed, "parts were told of a change that did not happen")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("Database test: all checks passed")
