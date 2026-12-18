-- Checks the Map module's takeover of other addons' map icons (MapPins.lua) outside the game,
-- against two stand-ins for the HereBeDragons-Pins library: one whose provider is handed every
-- icon (the library as most addons ship it), and one that keeps its icons to itself, scales and
-- anchors them on one shared frame and never re-parents a placed one (Questie's copy, from
-- 12.21). Either way an icon must land on this map at its spot, at its own size, and leave it
-- when its addon removes it. Run from C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

local function NewFrame(parent)
  local frame = { level = 0, parent = parent, scale = 1, alpha = 1 }
  function frame:SetSize() end
  function frame:SetScale(scale) self.scale = scale end
  function frame:GetScale() return self.scale end
  function frame:ClearAllPoints() self.point = nil end
  function frame:SetPoint(...) self.point = { ... } end
  function frame:GetPoint() return unpack(self.point or {}) end
  function frame:SetParent(newParent) self.parent = newParent end
  function frame:GetParent() return self.parent end
  function frame:SetFrameLevel(level) self.level = level end
  function frame:GetFrameLevel() return self.level end
  function frame:HasFixedFrameLevel() return false end
  function frame:SetFixedFrameLevel() end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  function frame:IsShown() return self.shown end
  function frame:SetShown(isShown) self.shown = isShown end
  function frame:GetAlpha() return self.alpha end
  function frame:SetScript() end
  function frame:HookScript(name, script) self[name] = script end
  return frame
end
UIParent = NewFrame()
CreateFrame = function(_, _, parent) return NewFrame(parent) end
wipe = function(list) for key in pairs(list) do list[key] = nil end end
debugprofilestop = function() return 0 end
hooksecurefunc = function(object, name, hook)
  local original = object[name]
  object[name] = function(...) original(...) hook(...) end
end
C_AddOns = { IsAddOnLoaded = function() return true end }
WorldMapFrame = NewFrame()
WorldMapFrame.dataProviders = {}
function WorldMapFrame:AddDataProvider(provider) self.dataProviders[provider] = true end

-- Questie's copy, as 12.21 has it: its lists are private, the icons sit on one frame of its
-- own, scaled for Blizzard's map, and a placed icon is only anchored again, never re-parented.
local blizzardLayer = NewFrame()
local function NewPrivateLibrary()
  local registered, placed = {}, {}
  local library = { worldmapProvider = { RemovePinByIcon = function() end } }
  local function Place(icon)
    if not placed[icon] then
      placed[icon] = true
      icon:SetParent(blizzardLayer)
      icon:SetScale(0.5)
    end
    icon:SetPoint("CENTER", blizzardLayer, "TOPLEFT", 7, -7)
  end
  function library:AddWorldMapIconMap(_, icon) registered[icon] = { x = 0, y = 0 } Place(icon) end
  function library:AddWorldMapIconWorld(_, icon, instanceID, x, y)
    registered[icon] = { instanceID = instanceID, x = x, y = y }
    Place(icon)
  end
  function library:RemoveWorldMapIcon(_, icon) registered[icon], placed[icon] = nil, nil end
  function library:RemoveAllWorldMapIcons() registered, placed = {}, {} end
  function library.EnumerateRegisteredWorldMapIcons() return pairs(registered) end
  -- Blizzard's map changed: every placed icon is laid out again.
  function library.Layout()
    for icon in pairs(placed) do
      icon:SetScale(0.5)
      icon:SetPoint("CENTER", blizzardLayer, "TOPLEFT", 9, -9)
    end
  end
  return library
end
local questiePins = NewPrivateLibrary()
QuestieLoader = { _modules = { HBDPins = questiePins } }
Questie = { name = "Questie" }

-- The shared copy, as most addons ship it: its provider is handed every icon.
local shared = { worldmapPins = {}, worldmapPinRegistry = { HandyNotes = {} },
  worldmapProvider = { HandlePin = function() end, RemovePinByIcon = function() end } }
LibStub = function() return shared end

local loaded
local ns = {
  Style = { Map = { ADDON_ZONE_MAX_YARDS_PER_PIXEL = 8,
    FRAME_LEVELS = { ADDON_ICONS = 7, ADDON_ICON_BAND = 100 } } },
  -- Zone 1 spans atlas 1000..2000 both ways; no other zone is on the map.
  PointLayer = {
    GetZonePoint = function(_, uiMapID, x, y)
      if uiMapID == 1 then
        return 1000 + x * 1000, 1000 + y * 1000
      end
    end,
    FadeIn = function(_, icon) icon:Show() end,
    FadeOut = function(_, icon) icon:Hide() end,
    IsFadingOut = function() return false end,
    StopFade = function() end,
  },
  -- World positions: yards north and west of the atlas point (3000, 3000), on map 0 only.
  Data = { GetWorldAtlasPosition = function(_, mapID, north, west)
    if mapID == 0 then
      return 3000 - west, 3000 - north
    end
  end },
  map = { db = { hiddenAddons = {} }, GetAddonZoomLimit = function() return math.huge end },
  QuestieTooltips = { Attach = function() end, Detach = function() end },
  Events = { Register = function(_, _, event, handler) loaded = event == "ADDON_LOADED" and handler end },
  Debug = function() end,
}
assert(loadfile("Jukahama_Map/MapPins.lua"))("Jukahama_Map", ns)
local Pins = ns.Pins
local mapFrame = NewFrame()
Pins:Create(mapFrame)
Pins:Watch()
Check(loaded, "copies of the library are not looked for as addons load")

-- A 400 x 400 yard view at 2 yards a pixel, with all the time it needs.
local function Draw()
  Pins:Draw(1500, 1500, 2, 200, 200, math.huge)
end
local function IsOnMap(icon, x, y)
  local point = icon.point
  return icon.parent ~= blizzardLayer and icon.parent ~= UIParent and icon.shown
    and point and point[2] == icon.parent and point[4] == x and point[5] == y
end

-- Questie adds an icon by its zone spot: on this map at that spot, at its own size.
local quest = NewFrame()
questiePins:AddWorldMapIconMap(Questie, quest, 1, 0.5, 0.5, 0)
Draw()
Check(IsOnMap(quest, 750, -750), "Questie's icon is not on the map at its zone spot")
Check(quest.scale == 1, "Questie's icon kept the scale of Blizzard's map")
local names = Pins:GetAddons()
Check(#names == 1 and names[1] == "Questie", "Questie's icons are not listed as Questie's")

-- Blizzard's map lays its icons out again: back on this map's spot and size the next frame.
questiePins.Layout()
Check(Pins:IsPending(), "an icon its library anchored again is not placed again")
Draw()
Check(IsOnMap(quest, 750, -750) and quest.scale == 1, "an icon laid out again stays off its spot")

-- Blizzard's map opens: the icon goes back where its library had it; closed, it returns.
local isBlizzardMapShown = true
function WorldMapFrame:IsShown() return isBlizzardMapShown end
WorldMapFrame.OnShow()
Check(quest.parent == blizzardLayer and quest.scale == 0.5 and quest.point[2] == blizzardLayer
  and quest.point[4] == 9, "the icon did not go back to Blizzard's map as it opened")
isBlizzardMapShown = false
WorldMapFrame.OnHide()
Draw()
Check(IsOnMap(quest, 750, -750) and quest.scale == 1, "the icon did not return as Blizzard's map closed")

-- A zoom step with no time left: the shown icon still moves to its spot for the new zoom.
Pins:Draw(1500, 1500, 4, 200, 200, -1)
Check(quest.point[4] == 375 and quest.point[5] == -375, "a shown icon drifts when a zoom runs out of time")
-- Past its zoom limit with no time left: it still starts to go in that frame.
Pins:Draw(1500, 1500, 10, 200, 200, -1)
Check(not quest.shown, "a shown icon waits its turn to fade when a zoom runs out of time")
Draw()

-- By world position, moved to a zone off this map, and removed.
local world = NewFrame()
questiePins:AddWorldMapIconWorld(Questie, world, 0, 1400, 1600, 3)
Draw()
Check(IsOnMap(world, 800, -700), "an icon added by its world position is not at its spot")
questiePins:AddWorldMapIconMap(Questie, world, 99, 0.5, 0.5, 0)
Draw()
Check(not IsOnMap(world, 800, -700), "an icon moved to a zone off this map stays on it")
questiePins:RemoveWorldMapIcon(Questie, quest)
Draw()
Check(quest.parent == UIParent and not quest.shown, "a removed icon stays on the map")

-- An icon Questie added before its copy was followed is read from the copy's own list.
local earlyPins = NewPrivateLibrary()
local early = NewFrame()
earlyPins:AddWorldMapIconWorld(Questie, early, 0, 1500, 1500, 0)
QuestieLoader._modules.HBDPins = earlyPins
loaded()
Draw()
Check(IsOnMap(early, 750, -750), "an icon added before the copy was followed is not on the map")

-- The shared copy still comes through its provider, with its addon's name.
local note = NewFrame()
local entry = { instanceID = 0, x = 1600, y = 1400, worldMapShowFlag = 0 }
shared.worldmapPins[note] = entry
shared.worldmapPinRegistry.HandyNotes[note] = true
Pins:Refresh()
shared.worldmapProvider:HandlePin(note, entry)
Draw()
Check(IsOnMap(note, 700, -800), "the shared copy's icon is not on the map")
names = Pins:GetAddons()
Check(names[1] == "HandyNotes" and names[2] == "Questie", "the shared copy's addon is not listed")

-- A copy missing one of the public calls is left alone, not half-followed.
local broken = NewPrivateLibrary()
broken.RemoveAllWorldMapIcons = nil
QuestieLoader._modules.HBDPins = broken
loaded()
local lost = NewFrame()
broken:AddWorldMapIconWorld(Questie, lost, 0, 1500, 1500, 0)
Draw()
Check(lost.parent == blizzardLayer, "a copy without the public calls was followed")

print("MapPins test: all checks passed")
