-- Plain Lua 5.1 test of Import.lua outside the game: with no suite nothing happens (and it tries
-- again next login); with the suite's settings, every profile, each character's choice and the
-- map pins come over, the live settings follow this character's profile, and the profile the
-- live tables left keeps its own values. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/Import_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

function UnitName() return "Ann" end
function GetRealmName() return "Realm" end
function InCombatLockdown() return false end
C_AddOns = { IsAddOnLoaded = function() return false end }

-- Loads the database and import afresh and connects the three parts; returns ns and the parts.
local function Start()
  local ns = {
    L = setmetatable({}, { __index = function(_, key) return key end }),
    Style = { Options = { WINDOW_WIDTH = 1, WINDOW_HEIGHT = 1 } },
    Print = function() end,
    Debug = function() end,
  }
  assert(loadfile("Jukahama_Map/Database.lua"))("Jukahama_Map", ns)
  assert(loadfile("Jukahama_Map/Import.lua"))("Jukahama_Map", ns)
  ns.Database:Initialize()
  local parts = {
    { name = "Map", defaults = { zoom = 1, other = 3 }, globalDefaults = { pins = {} } },
    { name = "QuestLog", defaults = { x = 0 } },
    { name = "Dungeons", defaults = { lootFilter = { hidden = {} } } },
  }
  for _, part in ipairs(parts) do
    ns.Database:ConnectPart(part)
  end
  return ns, parts
end

-- No suite: nothing is imported, and the next login tries again.
JukahamaMapDB, JukahamaDB = nil, nil
local ns, parts = Start()
Check(ns.Import:Run(parts) == nil, "imported with no suite")
Check(not JukahamaMapDB.imported, "marked as imported with no suite")

-- The suite: a Default profile and this character's own, which it uses.
JukahamaMapDB = nil
JukahamaDB = {
  profiles = {
    Default = { Map = { zoom = 2, enabled = true }, QuestLog = { x = 7 } },
    ["Ann - Realm"] = { Map = { zoom = 5 } },
  },
  profileKeys = { ["Ann - Realm"] = "Ann - Realm" },
  global = { Map = { pins = { "pin" } } },
}
ns, parts = Start()
local map, questLog, dungeons = parts[1], parts[2], parts[3]
local liveMap = map.db
Check(ns.Import:Run(parts) == true, "did not import the suite's settings")
Check(JukahamaMapDB.imported, "not marked as imported")
Check(map.db == liveMap, "the live settings table was replaced")
Check(map.db.zoom == 5 and map.db.other == 3, "live settings are not this character's profile's")
Check(map.db.enabled == nil, "the suite's enabled switch came over")
Check(questLog.db.x == 0, "a part the profile lacks did not get its defaults")
Check(type(dungeons.db.lootFilter.hidden) == "table", "the dungeons lost their defaults")
Check(ns.Database:GetProfileName() == "Ann - Realm", "the character's profile choice was lost")
local default = JukahamaMapDB.profiles.Default
Check(default.Map.zoom == 2 and default.QuestLog.x == 7, "the Default profile was overwritten")
Check(default.Map ~= map.db, "the Default profile still holds the live table")
Check(map.global.pins[1] == "pin", "the map pins did not come over")
Check(ns.Import:Run(parts) == nil, "imported twice")

-- A suite with no Default profile: this addon's Default keeps its own values.
JukahamaMapDB = nil
JukahamaDB = {
  profiles = { ["Ann - Realm"] = { Map = { zoom = 9 } } },
  profileKeys = { ["Ann - Realm"] = "Ann - Realm" },
}
ns, parts = Start()
parts[1].db.zoom = 4
ns.Import:Run(parts)
Check(parts[1].db.zoom == 9, "live settings are not the imported profile's")
Check(JukahamaMapDB.profiles.Default.Map.zoom == 4, "the addon's own Default profile changed")

-- Jukahama Map used before the suite's core was enabled: its own profile and its own pins stay,
-- the suite's pins it lacks and a suite profile it lacks come over.
JukahamaMapDB = {
  profiles = { Default = { Map = { zoom = 3 } } },
  global = { Map = { pins = { { mapID = 1, north = 2, west = 3 } } } },
}
JukahamaDB = {
  profiles = { Default = { Map = { zoom = 8 } }, Other = { Map = { zoom = 6 } } },
  profileKeys = { ["Ann - Realm"] = "Other" },
  global = { Map = { pins = { { mapID = 1, north = 2, west = 3 }, { mapID = 4, north = 5,
    west = 6 } } } },
}
ns, parts = Start()
ns.Import:Run(parts)
Check(parts[1].db.zoom == 3, "the addon's own profile was overwritten by the suite's")
Check(ns.Database:GetProfileName() == "Default", "the character was moved to the suite's profile")
Check(JukahamaMapDB.profiles.Other.Map.zoom == 6, "a suite profile the addon lacks did not come")
local pins = parts[1].global.pins
Check(#pins == 2 and pins[2].mapID == 4, "the pins were not merged, each once")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("Import test: all checks passed")
