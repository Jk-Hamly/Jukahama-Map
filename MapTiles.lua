local addonName, ns = ...

local floor = math.floor
local format = string.format
local pairs = pairs
local debugprofilestop = debugprofilestop
local GetTime = GetTime

-- Draws MapGen's tiles (Jukahama_Map_Data/assets/map-asset-instructions.md, section 4).
-- Each map's tiles at one level sit on a canvas frame at fixed spots in that level's pixels, so
-- panning moves one canvas and zooming rescales it; textures are only made or released as tiles
-- enter or leave the view.
-- A new level fades in over the previous one once its tiles have loaded; a level already loaded
-- (the coarser one, zooming out) takes over at once under the one left, which fades out. The caves (a layer that
-- is not opaque) show only zoomed in to the renderer's cave limit (Tiles:SetCaveLimit, by default
-- Style.Map.CAVE_MAX_YARDS_PER_PIXEL), fading in and out as the zoom crosses it. Every tile
-- fades in as it loads, so tiles arriving while panning, and the coarser level filling the
-- view's edges after a level change, do not pop in; and the sharp level's edge tiles fade out as
-- it leaves the edges to the coarser level.
local Tiles = {}
ns.Tiles = Tiles
-- Seconds a new detail level takes to fade in over the one it replaces, or the one left to fade
-- out over a level already loaded.
local FADE_SECONDS = 0.3
-- Tiles out of view are kept this many tiles beyond the edge before they are released.
local KEEP_MARGIN = 1
-- Frame levels above the map: the coarsest level (under everything), the next coarser level
-- (at the view's edges), the level being faded out, and the zoom's own level. The map's other
-- layers start above these (Style.Map.FRAME_LEVELS).
local FLOOR_FRAME_LEVEL, BASE_FRAME_LEVEL = 1, 2
local BACKDROP_FRAME_LEVEL, CURRENT_FRAME_LEVEL = 3, 4
-- A map state's keys for the canvases drawn under the current level.
local LOWER_ROLES = { "base", "floor" }
-- The tile size map.levels[L].range is counted in.
local RANGE_TILE_SIZE = 512

-- Picks the finest level not more detailed than the screen: a level shows up to 2x its own
-- yards per pixel (at 50-100% size), or up to its Style.Map.LEVEL_MAX_YARDS_PER_PIXEL.
local function PickLevel(map, yardsPerPixel)
  local levels = map.levels
  local maxYards = ns.Style.Map.LEVEL_MAX_YARDS_PER_PIXEL
  for level = 0, #levels do
    if (maxYards[level] or levels[level].ypp * 2) > yardsPerPixel then
      return level
    end
  end
  return #levels
end

-- Returns the canvas for one map at one level, made on first use.
local function GetCanvas(renderer, map, level)
  local byLevel = renderer.canvases[map]
  if not byLevel then
    byLevel = {}
    renderer.canvases[map] = byLevel
  end
  local canvas = byLevel[level]
  if not canvas then
    canvas = CreateFrame("Frame", nil, renderer.parent)
    canvas:SetSize(1, 1)
    canvas.map, canvas.level, canvas.renderer = map, level, renderer
    -- One texture pool per view step, each step a sublevel above the one below.
    canvas.steps = {}
    byLevel[level] = canvas
  end
  return canvas
end

-- Hides a released tile and drops its file, so the game can unload a texture nothing shows.
local function ResetTile(_, texture)
  texture:GetParent().renderer.fadingTiles[texture] = nil
  texture:Hide()
  texture:ClearAllPoints()
  texture:SetTexture(nil)
end

-- Returns a view step's tile state on a canvas, made on first use. Its tiles are keyed by
-- TileIndex, and the pool only ever holds as many textures as were once on screen together.
local function GetStep(canvas, index)
  local step = canvas.steps[index]
  if not step then
    step = { pool = CreateTexturePool(canvas, "ARTWORK", index - 1, nil, ResetTile), tiles = {} }
    canvas.steps[index] = step
  end
  return step
end

-- A tile's key in a step's tiles; tile numbers are clamped to the level's range, so never
-- negative, and stay far below TILE_INDEX_STRIDE.
local TILE_INDEX_STRIDE = 65536
local function TileIndex(tileX, tileY)
  return tileY * TILE_INDEX_STRIDE + tileX
end

-- Releases every tile of a view step.
local function ClearStep(step)
  step.pool:ReleaseAll()
  wipe(step.tiles)
  step.x0 = nil
  step.isWhole = nil
end

-- Releases every tile on a canvas.
local function ClearCanvas(canvas)
  for _, step in pairs(canvas.steps) do
    ClearStep(step)
  end
end

-- True when tile (tileX, tileY) lies in the range x0..x1, y0..y1 (x0 nil: an empty range).
local function IsInRange(tileX, tileY, x0, y0, x1, y1)
  return x0 ~= nil and tileX >= x0 and tileX <= x1 and tileY >= y0 and tileY <= y1
end

-- Shows the tiles of one layer in the tile range x0..x1, y0..y1. Tiles are released only once
-- they are margin tiles out of range, so panning to and fro does not reload the same edge.
-- Returns false when the deadline (a debugprofilestop time) passed first; calling again carries
-- on where it stopped.
local function FillStep(canvas, step, viewStep, x0, y0, x1, y1, margin, deadline)
  local map, level, layerName = canvas.map, canvas.level, viewStep.layer
  local layer = map.layers[layerName]
  local size = layer.size
  -- Which layer the step's tiles are of, for SetView.
  step.layer = layerName
  -- Only the level's own tiles exist: no lookups for the sea or the other continent.
  local range, perRangeTile = map.levels[level].range, RANGE_TILE_SIZE / size
  x0 = math.max(x0, range[1] * perRangeTile)
  y0 = math.max(y0, range[2] * perRangeTile)
  x1 = math.min(x1, range[3] * perRangeTile - 1)
  y1 = math.min(y1, range[4] * perRangeTile - 1)
  if step.x0 == x0 and step.y0 == y0 and step.x1 == x1 and step.y1 == y1 then
    return true
  end

  local tiles, pool = step.tiles, step.pool
  local fading = canvas.renderer.fadingTiles
  for index, texture in pairs(tiles) do
    if not IsInRange(texture.tileX, texture.tileY, x0 - margin, y0 - margin, x1 + margin,
        y1 + margin) then
      if margin == 0 then
        -- The middle's edge tiles, now the coarser level's to show: faded out, then released
        -- (UpdateCaveFades).
        texture.isLeaving, texture.step, texture.index = true, step, index
        fading[texture] = true
      else
        pool:Release(texture)
        tiles[index] = nil
      end
    elseif texture.isLeaving then
      -- Back in range before it had gone: it fades in again from where it is.
      texture.isLeaving = nil
    end
  end

  -- Cells of the last finished range were all looked up already, and the ones still within the
  -- kept area have their tiles; only the other cells need looking up.
  local doneX0, doneY0, doneX1, doneY1
  if step.x0 then
    doneX0, doneY0 = math.max(step.x0, x0 - margin), math.max(step.y0, y0 - margin)
    doneX1, doneY1 = math.min(step.x1, x1 + margin), math.min(step.y1, y1 + margin)
    if doneX0 > doneX1 or doneY0 > doneY1 then
      doneX0 = nil
    end
  end
  -- Stays valid if this call runs out of time before the new range is done.
  step.x0, step.y0, step.x1, step.y1 = doneX0, doneY0, doneX1, doneY1
  local present = layer.tiles[level]
  -- Open sea fills were dropped at load (Data:Initialize): the background shows the sea.
  local fills = layer.fill and layer.fill[level]
  local dim = (viewStep.dim or 1) * canvas.renderer.brightness
  for tileY = y0, y1 do
    for tileX = x0, x1 do
      local index = TileIndex(tileX, tileY)
      if not tiles[index] and not IsInRange(tileX, tileY, doneX0, doneY0, doneX1, doneY1) then
        if debugprofilestop() > deadline then
          -- Unfinished: the next call carries on, skipping tiles already made.
          return false
        end
        local key = tileX .. "_" .. tileY
        local texture
        local fill = fills and fills[key]
        if present[key] then
          texture = pool:Acquire()
          -- MapGenData.root is the data addon's assets folder, as MapGen ships it.
          texture:SetTexture(MapGenData.root .. format(map.texture, layerName, level, tileX, tileY),
            "CLAMP", "CLAMP", "TRILINEAR")
        elseif fill then
          texture = pool:Acquire()
          texture:SetColorTexture(fill[1] / 255, fill[2] / 255, fill[3] / 255)
        end
        if texture then
          texture.tileX, texture.tileY = tileX, tileY
          texture:SetPoint("TOPLEFT", canvas, "TOPLEFT", tileX * size, -tileY * size)
          texture:SetSize(size, size)
          texture:SetVertexColor(dim, dim, dim)
          -- Fades in once loaded (UpdateCaveFades); a cave tile also takes the caves' own fade.
          texture.isCave = not layer.opaque
          texture.isLoaded, texture.isLeaving, texture.ownAlpha = nil, nil, 0
          texture:SetAlpha(0)
          fading[texture] = true
          texture:Show()
          tiles[index] = texture
        end
      end
    end
  end
  step.x0, step.y0, step.x1, step.y1 = x0, y0, x1, y1
  return true
end

-- True once the game has loaded every texture on a canvas and (isFadedIn, for a canvas the
-- level above leaves the view's edges to) every tile has faded in.
local function IsCanvasLoaded(canvas, isFadedIn)
  for _, step in pairs(canvas.steps) do
    for _, texture in pairs(step.tiles) do
      if not texture:IsObjectLoaded() or isFadedIn and texture.ownAlpha < 1 then
        return false
      end
    end
  end
  return true
end

-- Takes a canvas off screen and frees its tiles.
local function RetireCanvas(canvas)
  ClearCanvas(canvas)
  canvas:Hide()
  canvas.isReady = false
end

-- Switches a map to the canvas for level. The canvas left behind stays as a backdrop until the
-- change is over, so a level change never shows bare sea: drawn below a new canvas, which fades
-- in once loaded; drawn above one already loaded, and fading out over it (UpdateFade).
local function SwitchLevel(renderer, mapState, map, level)
  local canvas = GetCanvas(renderer, map, level)
  local current, backdrop = mapState.current, mapState.backdrop
  if backdrop == canvas then
    -- Back to the backdrop's level: it is complete, so it simply takes over again.
    backdrop = nil
  end
  if current and current.isReady then
    if backdrop then
      RetireCanvas(backdrop)
    end
    backdrop = current
  elseif current then
    -- An unfinished canvas is no backdrop; the older, complete one stays instead.
    RetireCanvas(current)
  end
  mapState.current, mapState.backdrop = canvas, backdrop

  local parentLevel = renderer.parent:GetFrameLevel()
  local isFadingOut = canvas.isReady and backdrop ~= nil
  if backdrop then
    backdrop:SetFrameLevel(parentLevel
      + (isFadingOut and CURRENT_FRAME_LEVEL or BACKDROP_FRAME_LEVEL))
    if not isFadingOut then
      -- Left half faded by a change it cut short: whole again under the new canvas.
      backdrop:SetAlpha(1)
    end
  end
  canvas:SetFrameLevel(parentLevel
    + (isFadingOut and BACKDROP_FRAME_LEVEL or CURRENT_FRAME_LEVEL))
  canvas.fadeStart = nil
  -- The fades' steps are counted from the next draw.
  mapState.fadedAt = nil
  if not canvas.isReady then
    -- With nothing below to cover for it, a canvas shows its tiles as they arrive.
    canvas:SetAlpha((backdrop or mapState.base or mapState.floor) and 0 or 1)
  end
  canvas:Show()
end

-- Retires a canvas that just lost its role below the current level, unless it holds another.
local function RetireUnused(mapState, canvas)
  if canvas and canvas ~= mapState.current and canvas ~= mapState.backdrop
      and canvas ~= mapState.base and canvas ~= mapState.floor then
    RetireCanvas(canvas)
  end
end

-- Shows a canvas below the current level at frameLevel. A backdrop at its level becomes it,
-- which the current level fades in over instead.
local function ShowBelow(renderer, mapState, canvas, frameLevel)
  if not canvas then
    return
  end
  if canvas == mapState.backdrop then
    mapState.backdrop = nil
  end
  canvas:SetFrameLevel(renderer.parent:GetFrameLevel() + frameLevel)
  canvas.fadeStart = nil
  canvas:SetAlpha(1)
  canvas:Show()
end

-- Sets the canvases drawn under the current level, filling the whole view: base, the next
-- coarser level (or nil at the coarsest), whose loading lets the current level fill only the
-- middle; and floor, the coarsest level under both (or nil where base is the coarsest). Both are
-- set before either old one is retired, as roles move between canvases when the level changes.
local function SetLowerCanvases(renderer, mapState, base, floor)
  local oldBase, oldFloor = mapState.base, mapState.floor
  if oldBase == base and oldFloor == floor then
    return
  end
  mapState.base, mapState.floor = base, floor
  RetireUnused(mapState, oldBase)
  RetireUnused(mapState, oldFloor)
  ShowBelow(renderer, mapState, base, BASE_FRAME_LEVEL)
  ShowBelow(renderer, mapState, floor, FLOOR_FRAME_LEVEL)
end

-- Scales and anchors a canvas so atlas point (camX, camY) is at the parent's centre, and notes
-- the level pixels on show.
local function PlaceCanvas(canvas, camX, camY, yardsPerPixel, width, height)
  local map = canvas.map
  -- Parent units per level pixel. SetPoint offsets are in the canvas's own, scaled units.
  local scale = map.levels[canvas.level].ypp / yardsPerPixel
  canvas:SetScale(scale)
  local left = width / 2 + (map.atlas.east - camX) / yardsPerPixel
  local top = height / 2 + (map.atlas.south - camY) / yardsPerPixel
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", canvas:GetParent(), "TOPLEFT", left / scale, -top / scale)
  canvas.scale = scale
  canvas.pixelX0, canvas.pixelY0 = -left / scale, -top / scale
  canvas.pixelX1, canvas.pixelY1 = (width - left) / scale, (height - top) / scale
end

-- Fades a filled canvas in over its backdrop once its textures have loaded, then drops the
-- backdrop; over a canvas already loaded, fades the backdrop out instead. Returns true while
-- either is still under way.
local function UpdateFade(mapState, now)
  local canvas, backdrop = mapState.current, mapState.backdrop
  local below = backdrop or mapState.base or mapState.floor
  -- How much of a fade the time since the last draw is worth.
  local step = (now - (mapState.fadedAt or now)) / FADE_SECONDS
  mapState.fadedAt = now
  if canvas.isReady then
    -- A loaded canvas made current (zooming out, or back to a level just left): the level left
    -- fades out over it, and it fades back in if it was itself cut short fading out.
    local isFading = false
    local alpha = canvas:GetAlpha()
    if alpha < 1 then
      alpha = math.min(1, alpha + step)
      canvas:SetAlpha(alpha)
      isFading = alpha < 1
    end
    if backdrop then
      local backdropAlpha = backdrop:GetAlpha() - step
      if backdropAlpha > 0 then
        backdrop:SetAlpha(backdropAlpha)
        isFading = true
      else
        RetireCanvas(backdrop)
        mapState.backdrop = nil
      end
    end
    return isFading
  end
  if not canvas.isFilled then
    return true
  end
  if not canvas.fadeStart then
    if not IsCanvasLoaded(canvas) then
      return true
    end
    canvas.fadeStart = now
  end
  local progress = below and (now - canvas.fadeStart) / FADE_SECONDS or 1
  if progress < 1 then
    canvas:SetAlpha(progress)
    return true
  end
  canvas:SetAlpha(1)
  canvas.isReady = true
  if backdrop then
    RetireCanvas(backdrop)
    mapState.backdrop = nil
  end
  return false
end

-- Fills one view step of a canvas over the whole view, or (isMiddleOnly, once the next coarser
-- level below covers the edges, and for the opaque surface only) only its middle, leaving
-- Style.Map.DETAIL_EDGE_SHARE of the view's width and height on each side to that level, with no
-- tiles kept past it. Notes an
-- unfinished fill of the view in canvas.isFilled.
-- On a renderer that keeps the whole coarsest level (the map window's), that level never
-- releases tiles while shown, and the whole-world pass (isWholePass, run after every view is
-- filled) fills its whole map once the view is in, so zooming out fast uncovers its land rather
-- than bare sea while finer tiles load; canvas.isWholePending notes that it is not all in yet.
local function FillCanvasStep(renderer, canvas, index, viewStep, isMiddleOnly, deadline,
    isWholePass)
  local layer = canvas.map.layers[viewStep.layer]
  local step = GetStep(canvas, index)
  -- A layer may have no tiles at a level (MapGen's caves did not always reach every level), and
  -- caves show only zoomed in far enough; ones fading out stay until they have.
  if not (layer.tiles[canvas.level] and (layer.opaque or renderer.showsCaves)) then
    if next(step.tiles) and (layer.opaque or renderer.caveAlpha == 0) then
      ClearStep(step)
    end
    return
  end
  local size = layer.size
  local x0, y0, x1, y1 = canvas.pixelX0, canvas.pixelY0, canvas.pixelX1, canvas.pixelY1
  local huge = math.huge
  if renderer.keepsCoarsest and canvas.level == #canvas.map.levels then
    if step.isWhole then
      return
    end
    if not isWholePass then
      if not FillStep(canvas, step, viewStep, floor(x0 / size), floor(y0 / size),
          floor(x1 / size), floor(y1 / size), huge, deadline) then
        canvas.isFilled = false
      end
    -- Only once the view is in and loaded; FillStep keeps the level to its own tile range.
    elseif canvas.isReady and FillStep(canvas, step, viewStep, -huge, -huge, huge, huge, huge,
        deadline) then
      step.isWhole = true
    else
      canvas.isWholePending = true
    end
    return
  end
  if isWholePass then
    return
  end
  local margin = KEEP_MARGIN
  -- Only the opaque surface leaves the edges to the coarser level: caves drawn there from it
  -- look cut off beside the sharp middle, and their small tiles cost little over the whole view.
  if isMiddleOnly and layer.opaque then
    local share = ns.Style.Map.DETAIL_EDGE_SHARE
    local insetX, insetY = (x1 - x0) * share, (y1 - y0) * share
    x0, y0, x1, y1 = x0 + insetX, y0 + insetY, x1 - insetX, y1 - insetY
    margin = 0
  end
  if not FillStep(canvas, step, viewStep, floor(x0 / size), floor(y0 / size), floor(x1 / size),
      floor(y1 / size), margin, deadline) then
    canvas.isFilled = false
  end
end

-- Creates a tile renderer drawing into parent, which should clip its children. keepsCoarsest
-- keeps the coarsest level loaded over the whole world while shown (see FillCanvasStep).
function Tiles:Create(parent, keepsCoarsest)
  -- The caves: whether the zoom shows them, how far faded in they are as a whole, the time of the
  -- last draw (for the fade), and the tiles still fading in as they load.
  local renderer = { parent = parent, canvases = {}, mapStates = {}, isPending = false,
    keepsCoarsest = keepsCoarsest, brightness = 1, showsCaves = false, caveAlpha = 0,
    fadingTiles = {}, caveMaxYardsPerPixel = ns.Style.Map.CAVE_MAX_YARDS_PER_PIXEL }
  -- Per map, by its index in Data.maps: the canvas at the level on show, the one below it while
  -- that one loads, the next coarser level's at the view's edges, and the coarsest under all.
  for i = 1, #ns.Data.maps do
    renderer.mapStates[i] = { current = nil, backdrop = nil, base = nil, floor = nil }
  end
  return renderer
end

-- True while tiles are still being made, loaded or faded in; drawing again next frame carries on.
function Tiles:IsPending(renderer)
  return renderer.isPending
end

-- Draws every map at one level whatever the zoom (the debug panel's choice), or picks the level
-- from the zoom again for nil.
function Tiles:SetForcedLevel(renderer, level)
  renderer.forcedLevel = level
end

-- The level the first map's tiles are drawn at, or nil before anything was drawn.
function Tiles:GetDrawnLevel(renderer)
  local canvas = renderer.mapStates[1].current
  return canvas and canvas.level
end

-- A map state's keys for the canvases Clear takes off screen; the current one stays, emptied.
local RETIRED_ROLES = { "backdrop", "base", "floor" }

-- Releases every tile, so the next Draw starts afresh (a map closed for a while, a preview hidden).
function Tiles:Clear(renderer)
  for _, mapState in ipairs(renderer.mapStates) do
    for _, role in ipairs(RETIRED_ROLES) do
      if mapState[role] then
        RetireCanvas(mapState[role])
        mapState[role] = nil
      end
    end
    local canvas = mapState.current
    if canvas then
      ClearCanvas(canvas)
      canvas.isReady = false
      canvas.fadeStart = nil
      canvas:SetAlpha(1)
    end
  end
end

-- Sets the most zoomed-out view (yards per pixel) a renderer shows caves at, from the next Draw.
function Tiles:SetCaveLimit(renderer, yardsPerPixel)
  renderer.caveMaxYardsPerPixel = yardsPerPixel
end

-- Sets how bright a renderer draws its tiles (1 as made, less darker), for tiles made from now
-- on; Tiles:SetView with the view on show applies it to those already drawn.
function Tiles:SetBrightness(renderer, brightness)
  renderer.brightness = brightness
end

-- Switches to another view (a key of map.views) without reloading what both views share: a view
-- step drawing the same layer keeps its tiles and only takes the new dimming, so the surface
-- stays on screen; the others' tiles are released and come in on the next Draw.
function Tiles:SetView(renderer, view)
  for map, byLevel in pairs(renderer.canvases) do
    local viewSteps = map.views[view]
    for _, canvas in pairs(byLevel) do
      for index, step in pairs(canvas.steps) do
        local viewStep = viewSteps[index]
        if viewStep and viewStep.layer == step.layer then
          local dim = (viewStep.dim or 1) * renderer.brightness
          for _, texture in pairs(step.tiles) do
            texture:SetVertexColor(dim, dim, dim)
          end
        else
          ClearStep(step)
        end
      end
    end
  end
end

-- Fades the caves as a whole toward shown (the zoom within the renderer's cave limit)
-- or hidden, and each cave tile in as it loads; sets every cave tile's alpha to both. Returns true
-- while either fade is under way.
local function UpdateCaveFades(renderer, yardsPerPixel, now)
  local metrics = ns.Style.Map
  renderer.showsCaves = yardsPerPixel <= renderer.caveMaxYardsPerPixel
  local elapsed = renderer.drawnAt and now - renderer.drawnAt or 0
  renderer.drawnAt = now
  local target = renderer.showsCaves and 1 or 0
  local alpha = renderer.caveAlpha
  local step = elapsed / metrics.CAVE_FADE_SECONDS
  local newAlpha = target > alpha and math.min(target, alpha + step)
    or math.max(target, alpha - step)
  renderer.caveAlpha = newAlpha
  local fading = renderer.fadingTiles
  for texture in pairs(fading) do
    local tileStep = elapsed / (texture.isCave and metrics.CAVE_FADE_SECONDS or FADE_SECONDS)
    if texture.isLeaving then
      texture.ownAlpha = texture.ownAlpha - tileStep
    elseif texture.isLoaded then
      texture.ownAlpha = math.min(1, texture.ownAlpha + tileStep)
    elseif texture:IsObjectLoaded() then
      -- Fades in from the next draw.
      texture.isLoaded = true
    end
    if texture.isLeaving and texture.ownAlpha <= 0 then
      -- Releasing takes it off the fading tiles too (ResetTile).
      texture.step.tiles[texture.index] = nil
      texture.step.pool:Release(texture)
    else
      if texture.ownAlpha >= 1 then
        -- Done: no longer pending, so the map stops redrawing for it.
        fading[texture] = nil
      end
      texture:SetAlpha(texture.isCave and texture.ownAlpha * newAlpha or texture.ownAlpha)
    end
  end
  if newAlpha ~= alpha then
    for map, byLevel in pairs(renderer.canvases) do
      for _, canvas in pairs(byLevel) do
        for _, canvasStep in pairs(canvas.steps) do
          local layer = canvasStep.layer and map.layers[canvasStep.layer]
          if layer and not layer.opaque then
            for _, texture in pairs(canvasStep.tiles) do
              texture:SetAlpha(texture.ownAlpha * newAlpha)
            end
          end
        end
      end
    end
  end
  return newAlpha ~= target or next(fading) ~= nil
end

-- Draws the world centred on atlas point (camX, camY) at yardsPerPixel, into a parent of the
-- given size, using the layers of view (a key of map.views). Tiles are made only until deadline
-- (a debugprofilestop time); a view needing more (a first open, a new detail level) fills in
-- over the next frames, surface first, so opening and zooming never stall.
function Tiles:Draw(renderer, camX, camY, yardsPerPixel, view, width, height, deadline)
  local maps = ns.Data.maps
  local now = GetTime()
  local isCaveFading = UpdateCaveFades(renderer, yardsPerPixel, now)
  for mapIndex, map in ipairs(maps) do
    local mapState = renderer.mapStates[mapIndex]
    local level = renderer.forcedLevel and math.min(renderer.forcedLevel, #map.levels)
      or PickLevel(map, yardsPerPixel)
    mapState.wantedLevel = level
    local current = mapState.current
    if not (current and current.isReady) and not mapState.backdrop
        and not (mapState.base and mapState.base.isReady)
        and not (mapState.floor and mapState.floor.isReady) then
      -- Nothing finished to show (first open, tiles freed, view switched): the coarsest level
      -- first, a few large textures that cover the view at once; the chosen level then fades
      -- in over it.
      level = #map.levels
    end
    if not current or current.level ~= level then
      SwitchLevel(renderer, mapState, map, level)
    end
    -- The edges come from the next coarser level; on the map window, the coarsest level also
    -- lies under everything.
    local coarsest, shown = #map.levels, mapState.current.level
    SetLowerCanvases(renderer, mapState,
      shown < coarsest and GetCanvas(renderer, map, shown + 1) or nil,
      renderer.keepsCoarsest and shown + 1 < coarsest and GetCanvas(renderer, map, coarsest)
        or nil)
    PlaceCanvas(mapState.current, camX, camY, yardsPerPixel, width, height)
    mapState.current.isFilled = true
    mapState.current.isWholePending = false
    for _, below in ipairs(LOWER_ROLES) do
      local canvas = mapState[below]
      if canvas then
        PlaceCanvas(canvas, camX, camY, yardsPerPixel, width, height)
        canvas.isFilled = true
        canvas.isWholePending = false
      end
    end
    if mapState.backdrop then
      PlaceCanvas(mapState.backdrop, camX, camY, yardsPerPixel, width, height)
    end
  end

  -- Layer by layer across every map, so the surface is everywhere before caves; each map's
  -- coarsest level, then its edges, before its own level.
  for index = 1, #maps[1].views[view] do
    for mapIndex, map in ipairs(maps) do
      local mapState = renderer.mapStates[mapIndex]
      local viewStep = map.views[view][index]
      if mapState.floor then
        FillCanvasStep(renderer, mapState.floor, index, viewStep, false, deadline)
      end
      local base = mapState.base
      if base then
        FillCanvasStep(renderer, base, index, viewStep, false, deadline)
      end
      FillCanvasStep(renderer, mapState.current, index, viewStep, base and base.isReady,
        deadline)
    end
  end
  if renderer.keepsCoarsest then
    for index = 1, #maps[1].views[view] do
      for mapIndex, map in ipairs(maps) do
        local mapState = renderer.mapStates[mapIndex]
        local viewStep = map.views[view][index]
        local canvas = mapState.floor or mapState.base or mapState.current
        FillCanvasStep(renderer, canvas, index, viewStep, false, deadline, true)
      end
    end
  end

  -- Tiles made by this draw start fading in on the next.
  local isPending = isCaveFading or next(renderer.fadingTiles) ~= nil
  for _, mapState in ipairs(renderer.mapStates) do
    -- A map still showing its coarse first level is pending until the zoom's own level is in; a
    -- canvas whose view ran out of time is pending however finished it was before.
    if UpdateFade(mapState, now) or mapState.current.level ~= mapState.wantedLevel
        or mapState.current.isWholePending or not mapState.current.isFilled then
      isPending = true
    end
    for _, below in ipairs(LOWER_ROLES) do
      local canvas = mapState[below]
      if canvas and not canvas.isReady and canvas.isFilled and IsCanvasLoaded(canvas, true) then
        canvas.isReady = true
      end
      if canvas and (not canvas.isReady or canvas.isWholePending or not canvas.isFilled) then
        isPending = true
      end
    end
  end
  renderer.isPending = isPending
end
