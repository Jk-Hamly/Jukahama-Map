-- Plain Lua 5.1 test of Jukahama_Map/DebugLog.lua, outside the game: the log records only
-- while log recording is on, keeps its last lines once full, and is left in order (oldest
-- first) when recording stops. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/DebugLog_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

-- Stand-ins for the game: one loaded addon, no BugGrabber, a frame and ticker that do nothing.
local function Ignore() end
GetTime = function() return 0 end
GetFramerate = function() return 60 end
InCombatLockdown = function() return false end
date = function() return "00:00:00" end
UpdateAddOnMemoryUsage = Ignore
GetAddOnMemoryUsage = function() return 100 end
GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
GetLocale = function() return "enUS" end
GetRealZoneText = function() return "Elwynn Forest" end
IsInInstance = function() return false end
UIParent = { GetEffectiveScale = function() return 1 end }
C_AddOns = {
  GetNumAddOns = function() return 1 end,
  GetAddOnInfo = function() return "Jukahama_Map" end,
  IsAddOnLoaded = function(name) return name == "Jukahama_Map" end,
  GetAddOnMetadata = function() return "0.1.8" end,
}
C_Timer = { NewTicker = function() return { Cancel = Ignore } end }
CreateFrame = function() return { SetScript = Ignore } end

local printed = {}
local ns = {
  L = setmetatable({}, { __index = function(_, key) return key end }),
  Database = { core = { debug = false }, debugLog = { lines = {} } },
  Events = { Register = Ignore, Unregister = Ignore },
}
function ns:Print(text) printed[#printed + 1] = text end
assert(loadfile("Jukahama_Map/DebugLog.lua"))("Jukahama_Map", ns)
local DebugLog, log = ns.DebugLog, ns.Database.debugLog

DebugLog:AddDebug("before debug was on")
Check(#log.lines == 0, "a line was recorded with log recording off")

ns.Database.core.logRecording = true
DebugLog:Apply()
local sessionLines = #log.lines
Check(sessionLines > 0, "the session's context was not recorded")
Check(log.lines[1]:find("SESSION", 1, true) ~= nil, "the log does not start with its session")

-- Past the log's size: the oldest go, and stopping leaves the rest in order.
for i = 1, 3100 do
  DebugLog:AddDebug("line " .. i)
end
Check(#log.lines == 3000, "the log holds " .. #log.lines .. " lines, not its 3000")
ns.Database.core.logRecording = false
DebugLog:Apply()
Check(log.next == nil, "the log was not left in order")
Check(log.lines[#log.lines]:find("switched off", 1, true) ~= nil, "the last line is not the end")
Check(log.lines[#log.lines - 1]:find("line 3100", 1, true) ~= nil, "the newest line is lost")
Check(log.lines[1]:find("line 102", 1, true) ~= nil, "the oldest kept line is " .. log.lines[1])

-- A new session after a full log goes on from its oldest line, without growing it.
ns.Database.core.logRecording = true
DebugLog:Apply()
Check(#log.lines == 3000, "a new session grew the full log")
DebugLog:RunCommand("clear")
Check(#log.lines == sessionLines, "clearing did not start the log over with its session")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("DebugLog test: all checks passed")
