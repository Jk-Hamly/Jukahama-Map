local addonName, ns = ...

local pairs, next, type = pairs, next, type

-- Jukahama Map: the world map, the quest log and the dungeons and raids in one addon, with its
-- map data in Jukahama_Map_Data. Everything lives in the addon's namespace (ns); its only
-- globals are its saved settings (JukahamaMapDB), its /jmap command and frames named
-- JukahamaMap_. It has three parts (the map, the quest log, the dungeons and raids), each made
-- with ns:RegisterPart, with its own settings and events; this file starts them.
ns.name = addonName

-- Missing translations fall back to the English key.
ns.L = setmetatable({}, {
  __index = function(_, key)
    return key
  end,
})
local L = ns.L

-- Writes a message the player asked for (a command's reply) to chat; diagnostics go to Debug.
function ns:Print(...)
  print("|c" .. ns.Style.Colors.CHAT_PREFIX .. L["Jukahama Map"] .. "|r:", ...)
end

-- Writes a diagnostic to chat while debug messages are on (/jmap debug), and to the debug log
-- while it records (DebugLog.lua), each switched on its own; silent otherwise, so code can say
-- why something quietly did not happen without bothering players.
function ns:Debug(...)
  local core = ns.Database.core
  if not core then
    return
  end
  if core.debug then
    self:Print(L["Debug:"], ...)
  end
  if core.logRecording then
    local text = ""
    for i = 1, select("#", ...) do
      text = (i > 1 and text .. " " or text) .. tostring((select(i, ...)))
    end
    ns.DebugLog:AddDebug(text)
  end
end

-- The game's events, each to every owner that registered it: event -> { [owner] = handler }.
local Events = {}
ns.Events = Events
local eventFrame
local eventHandlers = {}

-- Calls every handler registered for a game event; handlers get (owner, event, ...).
local function DispatchEvent(_, event, ...)
  local handlers = eventHandlers[event]
  if not handlers then
    return
  end
  -- Removing entries during pairs() is safe in Lua, so handlers may unregister themselves.
  for owner, handler in pairs(handlers) do
    handler(owner, event, ...)
  end
end

-- Subscribes owner to a game event; one handler per owner and event.
function Events:Register(owner, event, handler)
  if not eventFrame then
    eventFrame = CreateFrame("Frame")
    eventFrame:SetScript("OnEvent", DispatchEvent)
  end
  local handlers = eventHandlers[event]
  if not handlers then
    handlers = {}
    eventHandlers[event] = handlers
    eventFrame:RegisterEvent(event)
  end
  handlers[owner] = handler
end

-- Removes owner's handler for a game event.
function Events:Unregister(owner, event)
  local handlers = eventHandlers[event]
  if not handlers then
    return
  end
  handlers[owner] = nil
  if next(handlers) == nil then
    eventHandlers[event] = nil
    eventFrame:UnregisterEvent(event)
  end
end

-- Methods every part gets.
local PartPrototype = {}
local PART_METATABLE = { __index = PartPrototype }

-- Registers a game event; the handler is a function, a method name, or (none given) the method
-- named after the event.
function PartPrototype:RegisterEvent(event, handler)
  handler = handler or event
  if type(handler) == "string" then
    handler = self[handler]
  end
  if type(handler) ~= "function" then
    error(("Jukahama Map: RegisterEvent(%q) on part %q found no handler function")
      :format(tostring(event), self.name), 2)
  end
  Events:Register(self, event, handler)
end

-- Stops listening to a game event.
function PartPrototype:UnregisterEvent(event)
  Events:Unregister(self, event)
end

-- The parts, in the order they registered (the .toc's).
local parts = {}

-- Registers a part and returns its object; its settings (part.db, in the character's profile)
-- come from options.defaults, and its account-wide data, which no profile holds (part.global),
-- from options.global when it keeps any.
function ns:RegisterPart(name, options)
  if type(name) ~= "string" or type(options) ~= "table" or type(options.defaults) ~= "table" then
    error("Jukahama Map: RegisterPart(name, options) needs a name and options.defaults", 2)
  end
  local part = setmetatable({ name = name, defaults = options.defaults,
    globalDefaults = options.global }, PART_METATABLE)
  parts[#parts + 1] = part
  return part
end

-- Lets every part re-apply its settings after the profile changed (they were rewritten in
-- place), then the settings pages show the new values.
function ns:NotifyProfileChanged()
  for _, part in ipairs(parts) do
    part:OnProfileChanged()
  end
  ns.Options:RefreshPages()
end

-- Functions waiting for combat to end, in order, and the set of them (queued once each).
local Combat = {}
ns.Combat = Combat
local combatQueue, isQueued = {}, {}

-- Runs everything that was deferred during combat. The queue is emptied first, so a function
-- that fails takes this run's rest with it but nothing stays stuck in the queue for the next.
local function RunCombatQueue()
  local queue = combatQueue
  combatQueue, isQueued = {}, {}
  for i = 1, #queue do
    queue[i]()
  end
end

-- Runs fn now when out of combat, otherwise once on PLAYER_REGEN_ENABLED.
function Combat:Queue(fn)
  if not InCombatLockdown() then
    fn()
    return
  end
  if not isQueued[fn] then
    isQueued[fn] = true
    combatQueue[#combatQueue + 1] = fn
  end
end

-- Blizzard's world map, which also holds its quest log.
local BLIZZARD_MAP_ADDON = "Blizzard_WorldMap"

-- Loads Blizzard's map if the game has not yet: the map window hooks its frame, and the quest
-- log's menus call its functions.
-- UNVERIFIED: that Blizzard_WorldMap can be unloaded at login on this client at all; check with
-- /dump C_AddOns.IsAddOnLoaded("Blizzard_WorldMap") right after logging in.
function ns:LoadBlizzardMap()
  if not C_AddOns.IsAddOnLoaded(BLIZZARD_MAP_ADDON) then
    C_AddOns.LoadAddOn(BLIZZARD_MAP_ADDON)
  end
end

local function HideBlizzardMapNow()
  if WorldMapFrame:IsShown() then
    HideUIPanel(WorldMapFrame)
  end
end

-- Closes Blizzard's map (something opened it, and this addon's window opens instead). Where the
-- game protects its frame in combat, it closes once combat ends.
-- UNVERIFIED: whether WorldMapFrame is protected on this client; check with
-- /dump WorldMapFrame:IsProtected() in combat.
function ns:HideBlizzardMap()
  if InCombatLockdown() and WorldMapFrame:IsProtected() then
    Combat:Queue(HideBlizzardMapNow)
  else
    HideBlizzardMapNow()
  end
end

-- Lower-case /jmap subcommand -> { handler, description }, and their names, sorted.
local commands, commandNames = {}, {}

-- Adds a "/jmap <name>" subcommand; handler receives the rest of the input line.
function ns:RegisterCommand(name, description, handler)
  local key = name:lower()
  if commands[key] then
    error(("Jukahama Map: command %q is already registered"):format(key), 2)
  end
  commands[key] = { handler = handler, description = description }
  commandNames[#commandNames + 1] = key
  table.sort(commandNames)
end

-- "/jmap" alone opens the settings; "/jmap <name> ..." runs that subcommand, else lists them.
local function OnSlashCommand(input)
  local name, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
  if name == "" then
    ns.Options:Toggle()
    return
  end
  local command = commands[name:lower()]
  if command then
    command.handler(rest)
    -- A command can change what the settings show (debug, the log, the map's debug panel).
    ns.Options:RefreshPages()
    return
  end
  ns:Print(L["Unknown command: %s"]:format(name))
  ns:Print(L["/jmap opens the settings. Other commands:"])
  for _, key in ipairs(commandNames) do
    ns:Print(("/jmap %s - %s"):format(key, commands[key].description))
  end
end

-- Registers /jmap and its own subcommands.
local function RegisterCommands()
  SLASH_JUKAHAMAMAP1 = "/jmap"
  SlashCmdList.JUKAHAMAMAP = OnSlashCommand
  ns:RegisterCommand("debug", L["Switch debug messages on or off."], function()
    local core = ns.Database.core
    core.debug = not core.debug
    ns:Print(core.debug and L["Debug messages on."] or L["Debug messages off."])
  end)
  ns:RegisterCommand("log", L["Debug log: 'on' or 'off' records it, 'clear' empties it; alone, "
    .. "notes memory use and shows its size."], function(input)
    ns.DebugLog:RunCommand(input:lower())
  end)
end

-- Sets the addon up as its settings load, then starts its parts at login.
local function OnEvent(frame, event, loadedName)
  if event == "ADDON_LOADED" then
    if loadedName ~= addonName then
      return
    end
    frame:UnregisterEvent(event)
    ns.version = C_AddOns.GetAddOnMetadata(addonName, "Version")
    ns.Database:Initialize()
    Events:Register(Combat, "PLAYER_REGEN_ENABLED", RunCombatQueue)
    RegisterCommands()
    ns.Options:RegisterGeneralPages()
    for _, part in ipairs(parts) do
      ns.Database:ConnectPart(part)
    end
    for _, part in ipairs(parts) do
      if part.OnInitialize then
        part:OnInitialize()
      end
    end
    ns.Options:RegisterCreditsPage()
  elseif event == "PLAYER_LOGIN" then
    frame:UnregisterEvent(event)
    -- Recording starts before the parts start, so their messages are in the log.
    ns.DebugLog:Apply()
    -- The suite's settings and pins come over once, as a profile change would bring them.
    if ns.Import:Run(parts) then
      ns:NotifyProfileChanged()
    end
    for _, part in ipairs(parts) do
      if part.OnEnable then
        part:OnEnable()
      end
    end
    ns.Import:WarnAboutOldAddons()
  end
end

local bootFrame = CreateFrame("Frame")
bootFrame:RegisterEvent("ADDON_LOADED")
bootFrame:RegisterEvent("PLAYER_LOGIN")
bootFrame:SetScript("OnEvent", OnEvent)
