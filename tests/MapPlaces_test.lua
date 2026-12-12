-- Plain Lua 5.1 test of Jukahama_Map/MapPlaces.lua and MapPointLayer.lua, outside the game:
-- every townsfolk and dungeon entrance is made from the real Jukahama_Map_Data/Places.lua,
-- then the search entries and the legend's filters (faction, class, kinds, a place a search
-- picked) are checked by drawing the map round single places. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/MapPlaces_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

-- Stand-ins for the game's frames and the few globals the files read. Every frame made is kept,
-- so a test can see which places have a shown button.
local frames = {}
-- Fades out held mid-way (see CreateAnimationGroup below), and the ones held so far.
local holdFades, heldFades = false, {}
local function NewObject()
  local object = { shown = true, frameLevel = 0 }
  local function Ignore() end
  for _, name in ipairs({ "SetSize", "ClearAllPoints", "SetPoint", "SetAtlas", "SetTexture",
      "SetTexCoord", "SetVertexColor", "SetAlpha", "RegisterForClicks", "SetScript",
      "SetAllPoints" }) do
    object[name] = Ignore
  end
  function object:SetFrameLevel(level) self.frameLevel = level end
  function object:GetFrameLevel() return self.frameLevel end
  function object:GetParent() return self.parent end
  function object:Show() self.shown = true end
  function object:Hide() self.shown = false end
  function object:CreateTexture() return NewObject() end
  function object:GetAlpha() return self.alpha or 1 end
  function object:SetAlpha(alpha) self.alpha = alpha end
  function object:IsShown() return self.shown end
  -- Notes where a frame is placed (its x offset), for checks that icons stay on their spots.
  function object:SetPoint(_, _, _, x)
    self.pointX = x
  end
  -- Animations finish the moment they play, so a fade out hides its icon at once; while
  -- holdFades is set, a fade out keeps playing instead, until finishFades runs.
  function object:CreateAnimationGroup()
    local group = { CreateAnimation = NewObject, SetToFinalAlpha = Ignore }
    local owner = self
    function group:GetParent() return owner end
    function group:IsPlaying() return self.isPlaying == true end
    function group:Stop() self.isPlaying = false end
    function group:SetScript(_, handler) self.onFinished = handler end
    function group:Play()
      if self.onFinished and holdFades then
        self.isPlaying = true
        heldFades[#heldFades + 1] = self
      elseif self.onFinished then
        self.onFinished(self)
      end
    end
    return group
  end
  for _, name in ipairs({ "SetFromAlpha", "SetToAlpha", "SetDuration" }) do
    object[name] = Ignore
  end
  return object
end
function CreateFrame(_, _, parent)
  local frame = NewObject()
  frame.parent = parent
  frames[#frames + 1] = frame
  return frame
end
function Mixin(object, ...)
  for _, mixin in ipairs({ ... }) do
    for key, value in pairs(mixin) do
      object[key] = value
    end
  end
  return object
end
function wipe(t)
  for key in pairs(t) do
    t[key] = nil
  end
  return t
end
-- Never out of time.
function debugprofilestop() return 0 end
function UnitFactionGroup() return "Alliance" end
function UnitClass() return "Warrior", "WARRIOR" end
function GetRealZoneText() return "" end
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", MAGE = "Mage" }
-- Style.lua names Blizzard's sounds by their SOUNDKIT constants.
SOUNDKIT = setmetatable({}, { __index = function() return 0 end })

local L = setmetatable({}, { __index = function(_, key) return key end })
-- The legend as Map.lua's defaults have it, for the kinds checked here.
local db = { legend = { bankers = true, mailboxes = true, classTrainers = true, repair = true,
  ammo = true, dungeons = true, food = false }, iconSizes = { places = 20 },
  hideZoom = { travel = "never", dungeons = "continent", townsfolk = "town", trainers = "town",
    vendors = "town", addons = "never" } }
-- The suite's real Style (values only: nothing in it runs at load).
local styleNs = {}
assert(loadfile("Jukahama_Map/Style.lua"))("Jukahama_Map", styleNs)
local Jukahama = { L = L, Style = styleNs.Style, Debug = function() end }
MapGenData = {}
assert(loadfile("Jukahama_Map_Data/Places.lua"))()

-- Atlas yards are world yards here (the two continents side by side), which is all the filters
-- and the layer need.
-- The module's settings, with a copy of Map.lua's Module:GetZoomLimit (Map.lua itself registers
-- the module as it loads, which needs the whole suite).
local module = { db = db }
function module:GetZoomLimit(group)
  for _, stop in ipairs(Jukahama.Style.Map.ZOOM_STOPS) do
    if stop.key == self.db.hideZoom[group] then
      return stop.yardsPerPixel or math.huge
    end
  end
  return math.huge
end
local ns = { map = module, Data = {
  GetWorldAtlasPosition = function(_, mapID, north, west)
    return mapID * 100000 - west, -north
  end,
  -- Map spots (forever-db's places with no world point) land far from both continents.
  GetMapPositionAtlas = function(_, uiMapID, position)
    local x, y = position:GetXY()
    return 1000000 + uiMapID * 1000 + x * 1000, y * 1000
  end,
  GetAreaAt = function() return nil end,
} }
function CreateVector2D(x, y)
  local vector = { x = x, y = y }
  function vector:SetXY(newX, newY) self.x, self.y = newX, newY end
  function vector:GetXY() return self.x, self.y end
  return vector
end
-- What the files read from the addon's namespace.
for key, value in pairs(Jukahama) do
  ns[key] = value
end
assert(loadfile("Jukahama_Map/MapPointLayer.lua"))("Jukahama_Map", ns)
assert(loadfile("Jukahama_Map/MapPlaces.lua"))("Jukahama_Map", ns)
local Places = ns.Places

Places:Create(CreateFrame("Frame"))
local entries = Places:GetSearchEntries()
local data = MapGenData.places
Check(#entries == #data.npcs + #data.dungeons + #data.ports, "not every place is in the search")

-- Returns the first search entry whose text holds text, of a faction if given.
local function Find(text, faction)
  for _, entry in ipairs(entries) do
    if entry.searchName:find(text, 1, true) and (not faction or entry.node.faction == faction) then
      return entry
    end
  end
  Check(false, "nothing found for " .. text)
end

-- True when drawing a small view round a place at a town's zoom (or yardsPerPixel) gives it a
-- shown button.
local function IsDrawn(node, yardsPerPixel)
  Places:ApplySettings()
  Places:Draw(node.x, node.y, yardsPerPixel or 1, 50, 50, 1)
  for _, frame in ipairs(frames) do
    if frame.node == node and frame.shown then
      return true
    end
  end
  return false
end

local alliance, horde = Find("banker", "A"), Find("banker", "H")
Find("mailbox")
Find("arrows and bullets")
Find("deadmines")
Find("raid")

-- An instance with several doors has an entrance per door, each named and found by its door, and
-- the spot lookups pick the door asked for (else the first).
local library = Find("scarlet monastery: library")
Check(library.node.door == "Library", "the library door is not its own entrance")
Check(Places:GetDungeonEntrance(189, "Library") == library.node, "the library door not picked")
Check(Places:GetDungeonEntrance(189, "Nowhere") ~= nil, "an unknown door gives no entrance")
Check(Places:FindDungeonSpot(189, "Library") == library.node.x, "the library spot not picked")
Find("dire maul: north")
Find("stratholme: back door")
Check(Find("deadmines").node.door == "", "a single entrance has a door name")

-- Zoomed out, an instance's close doors show as its first, standing for them all; zoomed in, each
-- shows on its own.
local graveyard = Find("scarlet monastery: graveyard")
Check(IsDrawn(graveyard.node, 10) and not IsDrawn(library.node, 10),
  "zoomed out, the monastery's doors are not one icon")
Check(graveyard.node.isForAll, "zoomed out, the first door does not stand for all")
Check(IsDrawn(library.node, 0.5) and IsDrawn(graveyard.node, 0.5),
  "zoomed in, the monastery's doors are not apart")
Check(not graveyard.node.isForAll, "zoomed in, the first door still stands for all")

Check(IsDrawn(alliance.node), "own faction's banker hidden")
Check(not IsDrawn(horde.node), "other faction's banker shown")
Places:Focus(horde.node)
Check(IsDrawn(horde.node), "other faction's banker picked in the search is hidden")
Places:Focus(nil)

local food = Find("food and drink", "A")
Check(not IsDrawn(food.node), "a food vendor shown with food hidden")
Places:Focus(food.node)
Check(IsDrawn(food.node), "a food vendor picked in the search is hidden")
Places:Focus(nil)
Check(not IsDrawn(food.node), "a food vendor stays shown after another search")

local mage, warrior = Find("(mage)", "A"), Find("(warrior)", "A")
Check(not IsDrawn(mage.node), "another class's trainer shown")
Check(IsDrawn(warrior.node), "the player's class trainer hidden")

-- Icons fade in as they appear, and only then: drawing or zooming again within their limit fades
-- nothing, and zooming out past it and back fades them in once more.
local fades = 0
local fadeIn = ns.PointLayer.FadeIn
ns.PointLayer.FadeIn = function(...)
  fades = fades + 1
  return fadeIn(...)
end
local spot = Find("mailbox", "N").node
Places:Draw(spot.x + 5000, spot.y + 5000, 1, 50, 50, 1)
fades = 0
Places:Draw(spot.x, spot.y, 1, 50, 50, 1)
Check(fades > 0, "a mailbox appeared without fading in")
fades = 0
Places:Draw(spot.x, spot.y, 1, 50, 50, 1)
-- Zoomed in: a smaller view, so no icon newly in it.
Places:Draw(spot.x, spot.y, 0.8, 50, 50, 1)
Check(fades == 0, "icons already on show faded in again")
Places:Draw(spot.x, spot.y, 10, 50, 50, 1)
Places:Draw(spot.x, spot.y, 1, 50, 50, 1)
Check(fades > 0, "icons did not fade in as their zoom was reached again")
ns.PointLayer.FadeIn = fadeIn

-- Through a zoom (the nodes in view listed again every step), a place keeps its own button, so
-- its fade is never cut short by being handed another button.
local function ButtonOf(node)
  for _, frame in ipairs(frames) do
    if frame.node == node and frame.shown then
      return frame
    end
  end
end
Places:Draw(spot.x, spot.y, 1, 400, 400, 1)
local before = ButtonOf(spot)
for _, yardsPerPixel in ipairs({ 1.1, 1.3, 1.6, 2, 2.5 }) do
  Places:Draw(spot.x + 30, spot.y, yardsPerPixel, 400, 400, 1)
end
Check(before and ButtonOf(spot) == before, "a place changed buttons during a zoom")

-- An icon fading out (zoomed past its limit) stays on its spot as the zoom goes on, rather than
-- sliding away with the map.
Places:Draw(spot.x, spot.y, 1, 400, 400, 1)
local fading = ButtonOf(spot)
holdFades = true
Places:Draw(spot.x, spot.y, 8, 400, 400, 1)
Check(fading.fadeOut and fading.fadeOut:IsPlaying(), "an icon going did not fade out")
Places:Draw(spot.x, spot.y, 12, 400, 400, 1)
Check(fading.pointX and math.abs(fading.pointX - spot.x / 12) < 0.001,
  "an icon fading out slid away from its spot")
holdFades = false
for _, fade in ipairs(heldFades) do
  if fade:IsPlaying() then
    fade:Stop()
    fade.onFinished(fade)
  end
end
wipe(heldFades)

-- A group's zoom setting moves its limit: a repair vendor shows zoomed far out once vendors only
-- hide past a continent, while bankers (townsfolk) still hide past a town.
local repairer = Find("repairs", "A")
db.hideZoom.vendors = "continent"
Places:ApplySettings()
Places:Draw(repairer.node.x, repairer.node.y, 10, 50, 50, 1)
local isRepairerShown = false
for _, frame in ipairs(frames) do
  if frame.node == repairer.node and frame.shown then
    isRepairerShown = true
  end
end
Check(isRepairerShown, "a vendor hidden within its group's zoom limit")
db.hideZoom.vendors = "town"

-- Townsfolk go when zoomed out past a town; dungeon entrances stay.
local dungeon = Find("deadmines")
Places:Draw(alliance.node.x, alliance.node.y, 10, 50, 50, 1)
for _, frame in ipairs(frames) do
  Check(not (frame.node == alliance.node and frame.shown), "townsfolk shown zoomed far out")
end
Check(IsDrawn(dungeon.node), "a dungeon entrance hidden")

-- Ports: each sails somewhere, the other faction's zeppelins are hidden, and the map has ports
-- of its own so the game's map links are not drawn as well.
Check(Places:HasPorts(), "no ports in the data")
local boat, zeppelin = Find("boat", "A"), Find("zeppelin", "H")
Check(#boat.node.destinations > 0 and boat.node.destinations[1].isPort, "a boat sails nowhere")
db.legend.ports = true
Check(IsDrawn(boat.node), "an Alliance boat hidden")
Check(not IsDrawn(zeppelin.node), "a Horde zeppelin shown to the Alliance")

-- Places known only by a map spot (Forever's own NPCs) are made too.
local spotRows = 0
for _, row in ipairs(data.npcs) do
  if type(row[1]) == "string" then
    spotRows = spotRows + 1
  end
end
local spotEntries = 0
for _, entry in ipairs(entries) do
  if entry.node.x >= 1000000 then
    spotEntries = spotEntries + 1
  end
end
Check(spotRows > 0 and spotEntries >= spotRows, "places at map spots are missing")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("MapPlaces test: all checks passed (" .. #entries .. " places)")
