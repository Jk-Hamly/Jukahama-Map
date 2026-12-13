-- Plain Lua 5.1 test of Jukahama_Map/MapInstance.lua, outside the game: every dungeon and
-- wing of the real map data (Dungeons.lua, Places.lua) is browsed and drawn at both levels, each
-- wing showing only its own floors and markers, and the player's found position moves the view
-- to the wing holding it. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/MapInstance_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

-- Stand-ins for the game's frames: any method not given here does nothing.
local function NewObject()
  local object = { shown = false, frameLevel = 0, width = 800, height = 600 }
  function object:Show() self.shown = true end
  function object:Hide() self.shown = false end
  function object:SetShown(isShown) self.shown = isShown and true or false end
  function object:IsShown() return self.shown end
  function object:GetFrameLevel() return self.frameLevel end
  function object:SetFrameLevel(level) self.frameLevel = level end
  function object:GetSize() return self.width, self.height end
  function object:GetWidth() return self.width end
  function object:GetHeight() return self.height end
  function object:SetSize(w, h) self.width, self.height = w, h end
  function object:CreateTexture() return NewObject() end
  function object:CreateFontString() return NewObject() end
  function object:SetTexture(path) self.texture = path end
  function object:SetText(text) self.text = text end
  function object:SetDesaturated(isOn) self.desaturated = isOn end
  function object:GetEffectiveScale() return 1 end
  function object:GetLeft() return 0 end
  function object:GetTop() return 600 end
  function object:IsMouseOver() return false end
  function object:SetScript(name, handler) self[name] = handler end
  -- Methods (capitalised) not given here do nothing; fields not set are nil.
  return setmetatable(object, { __index = function(_, key)
    if key:match("^%u") then
      return function() end
    end
  end })
end

local frames = {}
function CreateFrame()
  local frame = NewObject()
  frames[#frames + 1] = frame
  return frame
end
function GetCursorPosition() return 400, 300 end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
local clock = 0
function debugprofilestop() clock = clock + 0.001 return clock end
function UnitClassBase() return "MAGE" end
C_ClassColor = { GetClassColor = function() return { GetRGB = function() return 1, 1, 1 end } end }
local instanceMapID
function IsInInstance() return true end
function GetInstanceInfo() return nil, nil, nil, nil, nil, nil, nil, instanceMapID end
local subzone = ""
function GetSubZoneText() return subzone end
local color = { GetRGB = function() return 1, 1, 1 end }
NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR, GREEN_FONT_COLOR = color, color, color
function SetPortraitTextureFromCreatureDisplayID() end
C_Sound = { PlaySound = function() end }
-- Blizzard's constant tables Style.lua reads at load: any key is a number.
SOUNDKIT = setmetatable({}, { __index = function() return 0 end })

local function Load(path, ns)
  local chunk = assert(loadfile(path))
  chunk("Test", ns)
end

dofile("Jukahama_Map_Data/assets/Dungeons.lua")
dofile("Jukahama_Map_Data/Places.lua")
MapGenData.root = ""

local coreNs = {}
Load("Jukahama_Map/Style.lua", coreNs)
local Style = coreNs.Style
function Style:CreateText() return NewObject() end
local Jukahama = {
  Style = Style,
  L = setmetatable({}, { __index = function(_, key) return key end }),
  Debug = function() end,
  GetModule = function() return nil end,
}

-- The player's found position (north, west, height), nil for none.
local position
local ns = {
  map = { db = { iconSizes = { places = 20, groupMembers = 20 } },
    RegisterEvent = function() end, UnregisterEvent = function() end },
  InstancePosition = {
    Update = function() end,
    Stop = function() end,
    GetPosition = function()
      if position then
        return position[1], position[2], position[3], 0
      end
    end,
  },
  Coordinates = { ShowText = function() end },
  Data = { GetUnitPosition = function() return nil end },
  GetZoomStep = function() return 1.25 end,
  GetZoomSpeed = function() return 8 end,
  ZOOM_SNAP = 0.001,
  FOLLOW_SNAP_PIXELS = 1,
  FOLLOW_SPEED = 6,
  SetTooltipOwner = function() end,
}
-- What the files read from the addon's namespace.
for key, value in pairs(Jukahama) do
  ns[key] = value
end
Load("Jukahama_Map/MapInstance.lua", ns)
local Instance = ns.Instance
Instance:Create(NewObject())

-- Returns the floors (by number) of every piece shown on the canvases, and how many are shown.
-- The view is the first frame made, the two levels' canvases the next.
local canvasFrames = { frames[2], frames[3] }
local function ShownFloors()
  local floors, count = {}, 0
  for _, canvas in ipairs(canvasFrames) do
    for _, piece in ipairs(canvas.pieces or {}) do
      if canvas.shown and piece.shown then
        floors[piece.floor] = true
        count = count + 1
      end
    end
  end
  return floors, count
end

local ids = {}
for id in pairs(MapGenData.dungeons) do
  ids[#ids + 1] = id
end
table.sort(ids)
for _, id in ipairs(ids) do
  local dungeon = MapGenData.dungeons[id]
  for index, wing in ipairs(dungeon.wings) do
    local door = #dungeon.wings > 1 and wing.name or nil
    Instance:Browse(id, door)
    -- Enough updates to build both levels within the frame budget, zoomed in all the way.
    for _ = 1, 400 do
      frames[1].OnMouseWheel(frames[1], 1)
      Instance:Update(0.016)
    end
    local floors, count = ShownFloors()
    Check(count > 0, ("%s wing %d: nothing drawn"):format(dungeon.name, index))
    -- Zoomed in, only the fine pieces in view are built, not the wing's every one.
    local fineTotal = 0
    for _, f in ipairs(wing.floors) do
      for _ in pairs(dungeon.floors[f].tiles[-1]) do
        fineTotal = fineTotal + 1
      end
    end
    Check(fineTotal < 500 or canvasFrames[1].count < fineTotal / 2,
      ("%s wing %d: built %d of %d fine pieces"):format(dungeon.name, index,
        canvasFrames[1].count, fineTotal))
    -- Zoomed in, the fine level (the first canvas made) shows, over the base one (kept under
    -- it, so pieces still loading never leave a gap).
    Check(canvasFrames[1].shown and canvasFrames[2].shown
      and canvasFrames[1].frameLevel > canvasFrames[2].frameLevel,
      ("%s wing %d: not on the fine level"):format(dungeon.name, index))
    local own = {}
    for _, f in ipairs(wing.floors) do
      own[f] = true
    end
    for f in pairs(floors) do
      Check(own[f], ("%s wing %d: shows floor %d of another wing"):format(dungeon.name, index, f))
    end
    Check(Instance:GetWingDoor() == door, ("%s wing %d: door %s"):format(dungeon.name, index,
      tostring(Instance:GetWingDoor())))
  end
end

-- A rare mob's marker is named as one and wears the ring in silver; a boss's keeps its gold.
Instance:Browse(34)
local rareRing, bossRing
for _, frame in ipairs(frames) do
  if frame.shown and frame.label == "Bruegal Ironknuckle (Rare)" then
    rareRing = frame.ring
  elseif frame.shown and type(frame.label) == "string" and frame.label:match("^%d+%. ") and frame.displayID then
    bossRing = frame.ring
  end
end
Check(rareRing and rareRing.desaturated == true, "Stockade: Bruegal's ring is not silver")
Check(bossRing and bossRing.desaturated == false, "Stockade: a boss's ring is not gold")

-- In the player's own Dire Maul, the found position moves the view to the wing holding it.
instanceMapID = 429
local direMaul = MapGenData.dungeons[429]
Instance:Hide()
Instance:Show()
Check(Instance:GetWingDoor() == "North", "Dire Maul opens on the wing last picked")
for index, wing in ipairs(direMaul.wings) do
  -- A point with ground in the wing: the middle of its first floor's first cover cell.
  local floor = direMaul.floors[wing.floors[1]]
  local cover, run = floor.cover, floor.cover.runs[1]
  position = { cover.x0 + (run[1] + 0.5) * cover.cell, cover.y0 + (run[2] + 0.5) * cover.cell,
    (floor.z_min + floor.z_max) / 2 }
  for _ = 1, 70 do
    Instance:Update(0.016)
  end
  Check(Instance:GetWingDoor() == wing.name, ("Dire Maul: the position in %s shows %s"):format(
    wing.name, tostring(Instance:GetWingDoor())))
end

-- The player's place for the map's arrow: there with a position, far out only when zoomed out
-- (where the arrow's ring shows), gone with no position.
local function Zoom(delta)
  for _ = 1, 200 do
    frames[1].OnMouseWheel(frames[1], delta)
    Instance:Update(0.016)
  end
end
Instance:Hide()
Instance:Show()
Zoom(-1)
local dx, dy, turn, isFarOut = Instance:GetPlayerPlace()
Check(dx and dy and turn == 0 and isFarOut == true,
  "zoomed all the way out, the player's place is not far out")
Zoom(1)
dx, dy, turn, isFarOut = Instance:GetPlayerPlace()
Check(dx and isFarOut == false, "zoomed all the way in, the player's place is still far out")
position = nil
Instance:Update(0.016)
Check(Instance:GetPlayerPlace() == nil, "there is a place for a player with no position")

if failures > 0 then
  error(("%d check(s) failed"):format(failures))
end
print("MapInstance_test: all checks passed")
