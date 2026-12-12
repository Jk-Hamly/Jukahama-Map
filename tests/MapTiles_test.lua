-- Plain Lua 5.1 test of Jukahama_Map/MapTiles.lua's layering, outside the game: stand-in
-- frames and textures, one map shaped like MapGen's Eastern Kingdoms, zooms between all three
-- levels (gliding, a frame at a time) and a switch to the cave view. Not loaded by any .toc.
-- Run from C:\Projects\Addons with any Lua 5.1: lua Jukahama_Map/tests/MapTiles_test.lua

local failures = 0
local function Check(isTrue, message)
  if not isTrue then
    failures = failures + 1
    print("FAIL: " .. message)
  end
end

-- Stand-ins for the game's frames, textures and texture pools: they only record their state.
local function NewObject()
  local object = { shown = true, alpha = 1, frameLevel = 0 }
  function object:SetSize() end
  function object:SetScale() end
  function object:ClearAllPoints() end
  function object:SetPoint() end
  function object:GetParent() return self.parent end
  function object:SetFrameLevel(level) self.frameLevel = level end
  function object:GetFrameLevel() return self.frameLevel end
  function object:SetAlpha(alpha) self.alpha = alpha end
  function object:GetAlpha() return self.alpha end
  function object:Show() self.shown = true end
  function object:Hide() self.shown = false end
  function object:SetTexture() end
  function object:SetColorTexture() end
  function object:SetVertexColor(r) self.dim = r end
  function object:IsObjectLoaded() return true end
  return object
end

function CreateFrame(_, _, parent)
  local frame = NewObject()
  frame.parent = parent
  return frame
end

function CreateTexturePool(parent, _, _, _, reset)
  local pool = { active = {}, free = {} }
  function pool:Acquire()
    local texture = table.remove(self.free) or NewObject()
    texture.parent = parent
    self.active[texture] = true
    return texture
  end
  function pool:Release(texture)
    self.active[texture] = nil
    reset(self, texture)
    self.free[#self.free + 1] = texture
  end
  function pool:ReleaseAll()
    for texture in pairs(self.active) do
      self:Release(texture)
    end
  end
  return pool
end

local now = 0
function GetTime() return now end
-- Never out of time: each Draw finishes its fill, so a settled map is a whole one.
function debugprofilestop() return 0 end
function wipe(t)
  for key in pairs(t) do
    t[key] = nil
  end
  return t
end

-- Style.Map's values for the renderer (Jukahama_Map/Style.lua).
local Jukahama = { Style = { Map = { LEVEL_MAX_YARDS_PER_PIXEL = { [1] = 3.144 },
  DETAIL_EDGE_SHARE = 0.2, CAVE_MAX_YARDS_PER_PIXEL = 7.5, CAVE_FADE_SECONDS = 0.25 } } }
MapGenData = { root = "" }

-- Every tile exists, so any missing tile is the renderer's doing.
local function AllTiles()
  return setmetatable({}, { __index = function() return true end })
end
local map = {
  texture = "%s/%d/%d_%d",
  atlas = { east = 0, south = 0 },
  levels = {
    [0] = { ypp = 0.5208333333333334, range = { 32, 32, 96, 128 } },
    [1] = { ypp = 1.0416666666666667, range = { 16, 16, 48, 64 } },
    [2] = { ypp = 4.166666666666667, range = { 4, 4, 12, 16 } },
  },
  layers = {
    surface = { size = 512, opaque = true, tiles = { [0] = AllTiles(), [1] = AllTiles(),
      [2] = AllTiles() } },
    underground = { size = 128, opaque = false, tiles = { [0] = AllTiles(), [1] = AllTiles(),
      [2] = AllTiles() } },
  },
  views = {
    surface = { { layer = "surface" } },
    subterranean = { { layer = "surface", dim = 0.35 }, { layer = "underground" } },
  },
}
local ns = { Data = { maps = { map } } }
-- What the files read from the addon's namespace.
for key, value in pairs(Jukahama) do
  ns[key] = value
end
assert(loadfile("Jukahama_Map/MapTiles.lua"))("Jukahama_Map", ns)
local Tiles = ns.Tiles

local WIDTH, HEIGHT = 1000, 700
local CAM_X, CAM_Y = 17000, 30000
local parent = CreateFrame("Frame")
local renderer = Tiles:Create(parent, true)
local state = renderer.mapStates[1]
local view = "surface"

-- The coarsest level's tiles over its whole range (level 2's 8 x 12 tiles, surface only).
local WHOLE_WORLD_TILES = 8 * 12
-- Yards per pixel shown by each level (PickLevel).
local AT_LEVEL = { [0] = 0.6, [1] = 2, [2] = 6 }

local function TileCount(canvas, index)
  local count = 0
  for stepIndex, step in pairs(canvas.steps) do
    if not index or stepIndex == index then
      for _ in pairs(step.tiles) do
        count = count + 1
      end
    end
  end
  return count
end

-- One frame: time moves on a frame's worth and the map is drawn.
local function DrawFrame(yardsPerPixel)
  now = now + 1 / 60
  Tiles:Draw(renderer, CAM_X, CAM_Y, yardsPerPixel, view, WIDTH, HEIGHT, 0)
end

-- True when a finished canvas is on screen at full opacity, so the map never shows bare sea.
local function HasCover()
  for _, role in ipairs({ "current", "backdrop", "base", "floor" }) do
    local canvas = state[role]
    if canvas and canvas.isReady and canvas.shown and canvas.alpha == 1 then
      return true
    end
  end
  return false
end

-- Draws until nothing is pending, checking the map stays covered (once it has been).
local function Settle(yardsPerPixel, label)
  for _ = 1, 600 do
    DrawFrame(yardsPerPixel)
    if not Tiles:IsPending(renderer) then
      return
    end
  end
  Check(false, label .. ": still pending")
end

-- Checks each canvas has the role its level should have at this zoom, and that the others are
-- off screen with no tiles.
local function CheckRoles(wanted, label)
  local coarsest = #map.levels
  Check(state.current.level == wanted, label .. ": current level " .. state.current.level)
  Check(state.backdrop == nil, label .. ": a backdrop is left")
  Check((state.base and state.base.level) == (wanted < coarsest and wanted + 1 or nil),
    label .. ": edge level")
  Check((state.floor and state.floor.level) == (wanted + 1 < coarsest and coarsest or nil),
    label .. ": floor level")
  for level, canvas in pairs(renderer.canvases[map]) do
    if canvas == state.current or canvas == state.base or canvas == state.floor then
      Check(canvas.shown and canvas.alpha == 1 and canvas.isReady,
        label .. ": level " .. level .. " in use but not shown, opaque and ready")
      Check(TileCount(canvas) > 0, label .. ": level " .. level .. " in use with no tiles")
    else
      Check(not canvas.shown and TileCount(canvas) == 0,
        label .. ": unused level " .. level .. " still holds tiles")
    end
  end
end

-- Glides the zoom from one level's view to another's a frame at a time, as the mouse wheel does,
-- checking the map stays covered every frame, then settles and checks the roles.
local function Glide(from, to)
  local label = "zoom " .. from .. "->" .. to
  local frames = 12
  for frame = 1, frames do
    DrawFrame(AT_LEVEL[from] * (AT_LEVEL[to] / AT_LEVEL[from]) ^ (frame / frames))
    Check(HasCover(), label .. ": bare sea on frame " .. frame)
    -- Whatever its role, the coarsest level keeps the whole world (its 8 x 12 tile range), so
    -- zooming out fast never uncovers sea where land is.
    Check(TileCount(renderer.canvases[map][#map.levels]) == WHOLE_WORLD_TILES,
      label .. ": coarsest level lost tiles on frame " .. frame)
  end
  Settle(AT_LEVEL[to], label)
  CheckRoles(to, label)
end

-- First opening, close up.
Settle(AT_LEVEL[0], "first open")
CheckRoles(0, "first open")
-- The coarsest level lies under all, over the whole world.
Check(TileCount(state.floor) == WHOLE_WORLD_TILES, "floor does not hold the whole world")

-- Every tile fades in as it loads: see-through on the frame it is made (a draw at another zoom
-- makes new ones), and once nothing is pending no tile is left fading or short of full, so the
-- map stops redrawing.
local function CheckTilesFadedIn(label)
  Check(next(renderer.fadingTiles) == nil, label .. ": tiles still fading once settled")
  for _, byLevel in pairs(renderer.canvases) do
    for _, canvas in pairs(byLevel) do
      for _, step in pairs(canvas.steps) do
        for _, texture in pairs(step.tiles) do
          Check(texture.alpha == 1, label .. ": a settled tile is not at full alpha")
        end
      end
    end
  end
end
CheckTilesFadedIn("first open")
DrawFrame(AT_LEVEL[1])
local fresh = next(renderer.fadingTiles)
Check(fresh and fresh.alpha == 0, "a new tile does not start see-through")
Settle(AT_LEVEL[1], "tile fade")
CheckTilesFadedIn("tile fade")
-- Panning: the sharp level's tiles that pass into the edges, the coarser level's to show, fade
-- out (still there, part see-through) instead of vanishing, and are gone once settled.
local sawLeaving = false
for _ = 1, 600 do
  now = now + 1 / 60
  Tiles:Draw(renderer, CAM_X, CAM_Y + 600, AT_LEVEL[1], view, WIDTH, HEIGHT, 0)
  for texture in pairs(renderer.fadingTiles) do
    if texture.isLeaving then
      -- Whole on the frame it is told to leave, part see-through after.
      Check(texture.shown, "a leaving edge tile vanished at once")
      sawLeaving = sawLeaving or texture.alpha < 1
    end
  end
  if not Tiles:IsPending(renderer) then
    break
  end
end
Check(sawLeaving, "the sharp level's edge tiles did not fade out")
CheckTilesFadedIn("edge fade")
Settle(AT_LEVEL[0], "edge fade back")

for _, zoom in ipairs({ { 0, 1 }, { 1, 2 }, { 2, 0 }, { 0, 2 }, { 2, 1 }, { 1, 0 } }) do
  Glide(zoom[1], zoom[2])
end

-- Zooming out to a level already loaded, the finer level left fades out over it instead of
-- vanishing: still on screen above it, more see-through each frame, then gone.
Glide(1, 0)
DrawFrame(AT_LEVEL[1])
local left = state.backdrop
Check(left and left.level == 0 and left.shown, "zoom out: the finer level vanished at once")
Check(left.frameLevel > state.current.frameLevel, "zoom out: the finer level is not on top")
Check(Tiles:IsPending(renderer), "zoom out: not pending while fading out")
DrawFrame(AT_LEVEL[1])
local firstAlpha = left.alpha
DrawFrame(AT_LEVEL[1])
Check(left.alpha < firstAlpha and firstAlpha < 1, "zoom out: the finer level is not fading")
-- Zooming back in mid-fade brings that level back to full.
DrawFrame(AT_LEVEL[0])
Settle(AT_LEVEL[0], "zoom reversed")
CheckRoles(0, "zoom reversed")

-- The cave view keeps the surface tiles, dims them, and adds the caves.
local surfaceBefore = TileCount(state.current, 1)
view = "subterranean"
Tiles:SetView(renderer, view)
local _, texture = next(state.current.steps[1].tiles)
Check(texture.dim == 0.35, "surface not dimmed for the cave view")
Check(TileCount(state.current, 1) == surfaceBefore, "surface tiles reloaded for the cave view")
Settle(AT_LEVEL[0], "cave view")
CheckRoles(0, "cave view")
Check(TileCount(state.current, 2) > 0, "no caves in the cave view")
Check(state.base and TileCount(state.base, 2) > 0, "no caves under the view's edges")
-- The zoom's own caves reach the view's edges (the surface alone leaves them to the coarser
-- level), so caves are never cut off there.
local leftColumn = math.floor(state.current.pixelX0 / map.layers.underground.size)
local reachesEdge = false
for _, texture in pairs(state.current.steps[2].tiles) do
  if texture.tileX <= leftColumn then
    reachesEdge = true
  end
end
Check(reachesEdge, "caves cut off at the view's edge")
local _, caveTile = next(state.current.steps[2].tiles)
Check(caveTile.alpha == 1, "caves not faded in")
-- And back: caves go, the surface brightens again.
view = "surface"
Tiles:SetView(renderer, view)
Check(TileCount(state.current, 2) == 0, "caves left in the surface view")
Check(texture.dim == 1, "surface left dimmed")

-- Level 1 at its most zoomed out (once caves hid there, at a canvas scale under 0.5) keeps them.
view = "subterranean"
Tiles:SetView(renderer, view)
Settle(3, "caves at level 1")
Check(TileCount(state.current, 2) > 0, "caves hidden at 3 yards per pixel")
-- Past Style.Map.CAVE_MAX_YARDS_PER_PIXEL the caves fade out, then are released.
Settle(8, "caves zoomed out")
Check(TileCount(state.current, 2) == 0, "caves kept past their zoom limit")
Settle(AT_LEVEL[0], "caves back")
Check(TileCount(state.current, 2) > 0, "caves not back zoomed in")

if failures > 0 then
  error(failures .. " check(s) failed")
end
print("MapTiles test: all checks passed")
