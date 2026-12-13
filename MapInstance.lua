local addonName, ns = ...

local L = ns.L

local GetCursorPosition = GetCursorPosition
local abs, floor, max, min = math.abs, math.floor, math.max, math.min

-- The map window's view inside dungeons and raids, where the one world map has no place for the
-- player (the game gives no world position there). It shows the instance's floor maps from the
-- map data (MapGenData.dungeons, map-asset-instructions.md section 6b), every floor stacked, the
-- picked one on top and the others dimmed beneath it, on parchment. It zooms with the wheel and
-- pans with a drag, as the world map does. Its entrances and bosses are marked (the map data's
-- places), each on its floor, dimmed with it. The player's marker shows where
-- MapInstancePosition.lua finds them in their own instance. There is no automatic floor: a stack
-- of floor buttons picks it, and each dungeon's last pick is kept for the session. Each wing of an
-- instance (the map data's wings: Scarlet Monastery's, Dire Maul's, Blackrock Spire's) is a map
-- of its own, its floors and markers only; a wing picker above the floor buttons switches. In the
-- player's own instance the view opens on the wing whose rooms hold the subzone the game names,
-- else the one last picked this session, else the first; and goes to the wing the player's found
-- position lies in as they enter it (map-asset-instructions.md section 6b, "Choosing the floor").
local Instance = {}
ns.Instance = Instance

-- A dungeon's levels (map-asset-instructions.md section 6b): the finest, drawn while the screen
-- shows less than twice its yards per pixel (as the world map picks its levels in MapTiles.lua),
-- else the coarsest, the one the view opens on.
local FINE_LEVEL, BASE_LEVEL = -1, 0
local LEVEL_SWITCH_FACTOR = 2
-- The floor on show is drawn on the top draw sublevel; the others each on their own beneath it,
-- lowest first, from the bottom sublevel up.
local TOP_SUBLEVEL = 7
local BOTTOM_SUBLEVEL = -8

-- The player's marker glides to each new fit rather than jumping: the share of the way it goes
-- per second (exponential), and how far away (yards) a fit is a jump made at once (the first
-- one, a port).
local PLAYER_GLIDE_SPEED = 8
local PLAYER_SNAP_YARDS = 60
-- How often (seconds) the wing holding the player's found position is looked for.
local WING_CHECK_SECONDS = 1

local view, floorPanel, wingPanel, markerLayer, parchment
-- The player's arrow in their own instance is the world map's own, with its ring, pulses and
-- settings: MapWindow.lua draws it from GetPlayerPlace, where MapInstancePosition.lua found them.
-- Where the player's marker shows (floor map yards, east and south of the grid's corner), gliding
-- to the fit; nil while it is hidden.
local markerX, markerY
-- The way the marker's arrow points (radians anticlockwise from north), gliding to the fit's.
local markerTurn
-- Dungeon -> where the player's position fit starts in it ({ north, west, height }): its middle.
local seeds = {}
-- Seconds between checks for whether the player is in an instance the map has floors for.
local WATCH_SECONDS = 1
-- How bright the floor maps and their parchment are drawn (the map's brightness setting).
local brightness = 1
-- The shown dungeon's entrance and boss markers, reused across dungeons, and how many are in use.
local markers = {}
local markerCount = 0
-- The floor picker's buttons, one per floor of the dungeon with the most, reused.
local floorButtons = {}
-- The wing picker's buttons, one per wing, reused.
local wingButtons = {}
-- One canvas per level: a frame holding that level's pieces of every floor at their size in the
-- level's pixels, scaled and moved as one for the camera. Each keeps the dungeon it is built for,
-- its pieces (reused across dungeons, each with its floor), and how many are built so far: a
-- canvas is filled over several frames, within the map's frame budget.
local canvases = {}
-- The shown dungeon's pieces per level, as two lists in step: each piece's floor and its key.
-- A piece's tile column and row make one number (CELL_SPAN columns per row), and with its floor
-- another, so lookups while the camera moves make no strings.
local CELL_SPAN = 4096
-- The wing's pieces per level: cell number -> the floors with a piece there, lowest first.
local cellFloors = { [FINE_LEVEL] = {}, [BASE_LEVEL] = {} }
-- The dungeon on show (its MapGenData.dungeons entry), its wing on show (its index in the
-- dungeon's wings) and that wing's own entry (what is on show), its floor on top, and the floor
-- last on top in each wing this session (wing entry -> floor).
local shownDungeon, shownWing, shownView, shownFloor
local chosenFloors = {}
-- The floors on show (the wing's, indexes in the dungeon's floors, lowest first), and the wing
-- last picked in each dungeon this session (Map table ID -> wing index).
local shownFloors = {}
local chosenWings = {}
-- The wing the player's position was last found in (its index), and the time since the last look.
local foundWing
local wingElapsed = 0
-- The shown wing's extent over all its floors at the base level, in yards: left, top, right,
-- bottom.
local extent = {}
-- The camera: the point at the view's centre (yards) and the yards per view unit (the zoom), the
-- zoom it glides to, and how far out it may go (the whole dungeon fits).
local camX, camY, yardsPerPixel, targetYardsPerPixel, maxYardsPerPixel
-- While zooming: the point held under the cursor and the cursor's offset from the centre.
local zoomX, zoomY, zoomOffsetX, zoomOffsetY
-- While dragging: the cursor's last screen position.
local isDragging, dragX, dragY = false, 0, 0
-- True while the level the zoom wants is still being built (Place goes on each update).
local isBuilding = false
-- Whether the view shows a dungeon opened from its entrance on the world map rather than the
-- player's own.
local isBrowsing = false
-- Called on a right-click in the view: back to the world map.
local onExit
-- Whether the camera keeps the player in the middle ("Center on me"), and what to call when a
-- drag stops that.
local isFollowing = false
local onFollowStop
-- Colours the floor buttons (defined further down, after ShowFloor, which their clicks call).
local ColorFloorButtons

-- Returns the map data's floor maps of an instance (its Map table ID), or nil.
local function GetDungeon(instanceMapID)
  return instanceMapID and MapGenData.dungeons and MapGenData.dungeons[instanceMapID]
end

-- Returns a piece key's ("x_y") tile column and row.
local function ParseKey(key)
  local x, y = key:match("(%d+)_(%d+)")
  return tonumber(x), tonumber(y)
end

-- Returns the floor of the wing on show with the most pieces at the base level (its main floor).
local function GetLargestFloor(dungeon)
  local best, bestCount = shownFloors[1] or 1, 0
  for _, index in ipairs(shownFloors) do
    local count = 0
    for _ in pairs(dungeon.floors[index].tiles[BASE_LEVEL] or {}) do
      count = count + 1
    end
    if count > bestCount then
      best, bestCount = index, count
    end
  end
  return best
end

-- Works out the extent of the wing's pieces over all its floors at the base level, so the
-- stacked floors share one origin.
local function MeasureExtent(dungeon)
  local x0, y0, x1, y1
  for _, index in ipairs(shownFloors) do
    for key in pairs(dungeon.floors[index].tiles[BASE_LEVEL] or {}) do
      local x, y = ParseKey(key)
      x0, y0 = min(x0 or x, x), min(y0 or y, y)
      x1, y1 = max(x1 or x, x), max(y1 or y, y)
    end
  end
  local yards = dungeon.size * dungeon.levels[BASE_LEVEL].ypp
  extent[1], extent[2] = (x0 or 0) * yards, (y0 or 0) * yards
  extent[3], extent[4] = ((x1 or 0) + 1) * yards, ((y1 or 0) + 1) * yards
end

-- Lists the wing's floors (lowest first) and their pieces at both levels.
local function ListPieces(dungeon, wing)
  for i = #shownFloors, 1, -1 do
    shownFloors[i] = nil
  end
  for i, floorIndex in ipairs(wing.floors) do
    shownFloors[i] = floorIndex
  end
  for _, level in ipairs({ FINE_LEVEL, BASE_LEVEL }) do
    local cells = {}
    for _, floorIndex in ipairs(shownFloors) do
      for key in pairs(dungeon.floors[floorIndex].tiles[level] or {}) do
        local x, y = ParseKey(key)
        local cell = x * CELL_SPAN + y
        local floors = cells[cell]
        if not floors then
          floors = {}
          cells[cell] = floors
        end
        floors[#floors + 1] = floorIndex
      end
    end
    cellFloors[level] = cells
  end
end

-- Returns a floor's number within the wing on show (1 its lowest), as its button names it.
local function GetFloorNumber(floorIndex)
  for number, index in ipairs(shownFloors) do
    if index == floorIndex then
      return number
    end
  end
  return 1
end

-- Returns a floor's name: the map data's, else its number within the wing (1F, 2F...).
local function GetFloorName(floorIndex)
  return shownDungeon.floors[floorIndex].name or L["%dF"]:format(GetFloorNumber(floorIndex))
end

-- Gives a piece its place in the stack: the floor on show on top in full colour, the floors
-- under it beneath, lowest first, dimmed; the floors above it are not drawn, as they would
-- only show round its edges.
local function StackPiece(piece)
  piece:SetAlpha(piece.floor > shownFloor and 0 or 1)
  if piece.floor == shownFloor then
    piece:SetDrawLayer("ARTWORK", TOP_SUBLEVEL)
    piece:SetVertexColor(brightness, brightness, brightness)
  else
    local dim = ns.Style.Map.INSTANCE_FLOOR_DIM * brightness
    piece:SetDrawLayer("ARTWORK", min(BOTTOM_SUBLEVEL + piece.floor - 1, TOP_SUBLEVEL - 1))
    piece:SetVertexColor(dim, dim, dim)
  end
end

-- Builds the pieces of a level's canvas that the view shows (and a piece round it) until the
-- deadline (a debugprofilestop time); pieces built stay, so a pan or zoom builds only what comes
-- into view. Returns true once every piece in view is in place.
local function BuildInView(canvas, level, deadline)
  local size = shownDungeon.size
  local ypp = shownDungeon.levels[level].ypp
  local originX, originY = extent[1] / ypp, extent[2] / ypp
  -- The tiles in view, in yards: the view's half size at the zoom, a tile's yards.
  local width, height = view:GetSize()
  local halfX, halfY = width / 2 * yardsPerPixel, height / 2 * yardsPerPixel
  local tileYards = size * ypp
  local x0, x1 = floor((camX - halfX) / tileYards) - 1, floor((camX + halfX) / tileYards) + 1
  local y0, y1 = floor((camY - halfY) / tileYards) - 1, floor((camY + halfY) / tileYards) + 1
  local cells, built = cellFloors[level], canvas.built
  for x = max(x0, 0), x1 do
    for y = max(y0, 0), y1 do
      local floors = cells[x * CELL_SPAN + y]
      if floors then
        for _, floorIndex in ipairs(floors) do
          local id = (floorIndex * CELL_SPAN + x) * CELL_SPAN + y
          if not built[id] then
            if debugprofilestop() >= deadline then
              return false
            end
            local index = canvas.count + 1
            local piece = canvas.pieces[index]
            if not piece then
              piece = canvas:CreateTexture(nil, "ARTWORK")
              canvas.pieces[index] = piece
            end
            piece.floor = floorIndex
            piece:SetTexture(MapGenData.root .. shownDungeon.texture:format(floorIndex, level, x,
              y), nil, nil, "TRILINEAR")
            piece:SetSize(size, size)
            piece:ClearAllPoints()
            piece:SetPoint("TOPLEFT", x * size - originX, -(y * size - originY))
            StackPiece(piece)
            piece:Show()
            canvas.count = index
            built[id] = true
          end
        end
      end
    end
  end
  return true
end


-- Builds a level's canvas for the view (BuildInView), starting over for another wing; each
-- first build of a level for a wing reports its pieces, frames and times in the debug output.
local function BuildCanvas(level, deadline)
  local canvas = canvases[level]
  local loopStart = debugprofilestop()
  if canvas.view ~= shownView then
    canvas.view, canvas.count = shownView, 0
    for _, piece in ipairs(canvas.pieces) do
      piece:Hide()
    end
    wipe(canvas.built)
    canvas.timedFrom, canvas.timedFrames, canvas.timedMs = loopStart, 0, 0
  end
  local isDone = BuildInView(canvas, level, deadline)
  if canvas.timedFrom then
    canvas.timedFrames = canvas.timedFrames + 1
    canvas.timedMs = canvas.timedMs + debugprofilestop() - loopStart
    if isDone then
      ns:Debug(("Map: %s wing %d, level %d: %d pieces in %d frames, %.0f ms (%.1f ms"
        .. " building)"):format(shownDungeon.name, shownWing, level, canvas.count,
          canvas.timedFrames, debugprofilestop() - canvas.timedFrom, canvas.timedMs))
      canvas.timedFrom = nil
    end
  end
  return isDone
end

-- Scales and moves a level's canvas as one for the camera, and shows it.
local function PlaceCanvas(level)
  local canvas = canvases[level]
  local ypp = shownDungeon.levels[level].ypp
  canvas:SetScale(ypp / yardsPerPixel)
  -- Offsets are in the canvas's own scaled units: its level's pixels.
  canvas:ClearAllPoints()
  canvas:SetPoint("TOPLEFT", view, "CENTER", (extent[1] - camX) / ypp, -(extent[2] - camY) / ypp)
  canvas:Show()
end

-- Places the floors for the camera, kept over the dungeon: the level that suits the zoom, its
-- canvas scaled and moved as one, over the base level's. Only the pieces in view are built,
-- within the frame budget, a part each update: the base level first (the view opens on it), then
-- the fine one. Returns true while a level the zoom wants is still being built.
local function Place()
  if not shownDungeon or yardsPerPixel == math.huge then
    return false
  end
  camX = max(extent[1], min(extent[3], camX))
  camY = max(extent[2], min(extent[4], camY))
  local wantsFine = yardsPerPixel < shownDungeon.levels[FINE_LEVEL].ypp * LEVEL_SWITCH_FACTOR
  local deadline = debugprofilestop() + ns.Style.Map.FRAME_BUDGET_MS
  -- The base level first, then the fine one, each within the frame budget. The base one always
  -- shows, under the fine one, so a fine piece not yet built or loaded shows the base one beneath
  -- it rather than a gap: the map sharpens as the fine pieces come, and never flickers.
  local isPending = not BuildCanvas(BASE_LEVEL, deadline)
  PlaceCanvas(BASE_LEVEL)
  if wantsFine then
    isPending = not BuildCanvas(FINE_LEVEL, deadline) or isPending
    PlaceCanvas(FINE_LEVEL)
  else
    canvases[FINE_LEVEL]:Hide()
  end
  -- The markers keep their size at every zoom.
  for i = 1, markerCount do
    local marker = markers[i]
    marker:SetPoint("CENTER", view, "CENTER", (marker.x - camX) / yardsPerPixel,
      -(marker.y - camY) / yardsPerPixel)
  end
  return isPending
end

-- Puts the player's marker at its spot for the camera.
-- Glides the player's marker towards where MapInstancePosition.lua last found them, so the fits'
-- small differences do not shake it, or hides it while there is no point.
local function PlacePlayer(elapsed)
  local north, west, _, turn = ns.InstancePosition:GetPosition()
  if not north then
    markerX = nil
    return
  end
  -- The game tells no facing in an instance: the arrow points the way the camera looks, turned
  -- to it the short way round so the fits' small differences do not shake it.
  local step = min(1, elapsed * PLAYER_GLIDE_SPEED)
  local turnBy = (turn - (markerTurn or turn) + math.pi) % (2 * math.pi) - math.pi
  markerTurn = (markerTurn or turn) + turnBy * (markerX and step or 1)
  local x, y = shownDungeon.H - west, shownDungeon.H - north
  if not markerX or abs(x - markerX) + abs(y - markerY) > PLAYER_SNAP_YARDS then
    markerX, markerY = x, y
  else
    markerX, markerY = markerX + (x - markerX) * step, markerY + (y - markerY) * step
  end
end

-- Returns where the player's arrow goes in their own instance: view units right of and below
-- the view's middle, the way it points (radians anticlockwise from north), and whether the view
-- is zoomed out so far that the arrow is easily missed; nil while there is no point, or another
-- dungeon is on show.
function Instance:GetPlayerPlace()
  if not markerX or isBrowsing or yardsPerPixel == math.huge then
    return nil
  end
  return (markerX - camX) / yardsPerPixel, (markerY - camY) / yardsPerPixel, markerTurn,
    yardsPerPixel > maxYardsPerPixel * ns.Style.Map.INSTANCE_RING_ZOOM_SHARE
end

-- Returns how far in the zoom may go: past level 0's own detail, so small dungeons zoom too.
local function GetMinYardsPerPixel()
  return shownDungeon.levels[BASE_LEVEL].ypp * ns.Style.Map.INSTANCE_ZOOM_IN_FACTOR
end

-- Lets the zoom go out until the whole dungeon fits the view, keeps the zoom within that and the
-- finest level, and places the floors for the new size.
local function OnViewSizeChanged()
  local width, height = view:GetSize()
  if not shownDungeon or width <= 0 or height <= 0 then
    return
  end
  maxYardsPerPixel = max((extent[3] - extent[1]) / width, (extent[4] - extent[2]) / height)
  local minYardsPerPixel = GetMinYardsPerPixel()
  yardsPerPixel = max(minYardsPerPixel, min(maxYardsPerPixel, yardsPerPixel))
  targetYardsPerPixel = max(minYardsPerPixel, min(maxYardsPerPixel, targetYardsPerPixel))
  isBuilding = Place()
end

-- Returns a wing's name (the instance's and the wing's, unless the wing's holds the instance's),
-- or the instance's own of one with a single wing.
local function GetWingName(dungeon, wing)
  local name = wing.name
  if #dungeon.wings < 2 or not name then
    return dungeon.name
  end
  if name:find(dungeon.name, 1, true) then
    return name
  end
  return L["%s: %s"]:format(dungeon.name, name)
end

-- Shows the wing's name, its floor and the way out over the map's bottom-left corner, where the
-- world map shows the zone and coordinates.
local function ShowCaption()
  local line = L["Right-click: world map"]
  if #shownFloors > 1 then
    -- Floors by their number within the wing, as their buttons name them.
    line = L["Floor %d of %d   %s"]:format(GetFloorNumber(shownFloor), #shownFloors, line)
  end
  ns.Coordinates:ShowText(GetWingName(shownDungeon, shownView), line)
end

-- Returns the floor of the wing on show a height (yards) is on: the one whose range holds it,
-- else the nearest.
local function GetFloorAt(dungeon, height)
  local best, bestGap = shownFloors[1] or 1, math.huge
  for _, index in ipairs(shownFloors) do
    local floor = dungeon.floors[index]
    local gap = max(floor.z_min - height, height - floor.z_max, 0)
    if gap < bestGap then
      best, bestGap = index, gap
    end
  end
  return best
end

-- Shows a marker's name, and its floor where the dungeon has several, in a tooltip.
local function OnMarkerEnter(marker)
  ns.SetTooltipOwner(marker)
  GameTooltip:SetText(marker.label)
  if #shownFloors > 1 then
    GameTooltip:AddLine(GetFloorName(marker.floor), 1, 1, 1)
  end
  if marker.bossName then
    GameTooltip:AddLine(L["Click: show its loot"],
      GREEN_FONT_COLOR:GetRGB())
    marker.glow:Show()
  end
  GameTooltip:Show()
end

-- Hides the marker's tooltip and hover glow.
local function OnMarkerLeave(marker)
  GameTooltip:Hide()
  marker.glow:Hide()
end

-- A boss marker was clicked: shows its loot on the dungeons and raids page beside the map.
local function OnMarkerMouseUp(marker, button)
  if button == "LeftButton" and marker.bossName and marker:IsMouseOver() then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    ns.dungeons:ShowBoss(ns.map, shownDungeon.id, marker.bossName)
  end
end

-- Returns the next free marker, made on first use: an icon that shows a tooltip and lets clicks
-- and drags through to the view, unless it shows its boss's loot.
local function GetMarker()
  markerCount = markerCount + 1
  local marker = markers[markerCount]
  if not marker then
    marker = CreateFrame("Frame", nil, markerLayer)
    marker.icon = marker:CreateTexture(nil, "ARTWORK")
    marker.icon:SetAllPoints()
    -- A boss's round portrait, under its ring.
    marker.portrait = marker:CreateTexture(nil, "ARTWORK")
    marker.portrait:SetPoint("CENTER")
    marker.ring = marker:CreateTexture(nil, "ARTWORK", nil, 1)
    marker.ring:SetAllPoints()
    marker.ring:SetTexture(ns.Style.Map.INSTANCE_BOSS_RING_FILE)
    marker.ring:SetTexCoord(unpack(ns.Style.Map.INSTANCE_BOSS_RING_TEXCOORD))
    -- The hover glow: the icon again, added on top, shown while the pointer is on a clickable one.
    marker.glow = marker:CreateTexture(nil, "OVERLAY")
    marker.glow:SetAllPoints()
    marker.glow:SetBlendMode("ADD")
    marker.glow:Hide()
    marker:SetMouseMotionEnabled(true)
    marker:SetScript("OnEnter", OnMarkerEnter)
    marker:SetScript("OnLeave", OnMarkerLeave)
    marker:SetScript("OnMouseUp", OnMarkerMouseUp)
    markers[markerCount] = marker
  end
  return marker
end

-- Sizes a marker for the place icon size: a boss's portrait in its ring larger than an icon.
local function SizeMarker(marker, size)
  local metrics = ns.Style.Map
  if marker.displayID then
    size = size * metrics.INSTANCE_BOSS_SCALE
    local portrait = size * metrics.INSTANCE_BOSS_PORTRAIT_SHARE
    marker.portrait:SetSize(portrait, portrait)
  end
  marker:SetSize(size, size)
end

-- Draws a boss's round portrait from its creature's model (the game renders portraits as it can,
-- and says so with PORTRAITS_UPDATED).
local function SetPortrait(marker)
  SetPortraitTextureFromCreatureDisplayID(marker.portrait, marker.displayID)
end

-- Adds a marker at a point inside the wing on show (yards north, west and height, or its floor
-- when known), with its icon and tooltip text; a boss's (bossName) shows its loot beside the map
-- when clicked, while that module runs, and its round portrait in place of the icon when its
-- model is known (displayID), in a silver ring for a rare mob (isRare).
local function AddMarker(north, west, height, floor, atlas, label, bossName, displayID, isRare)
  -- The floor maps' yards: east and south of the map data's grid corner.
  local x, y = shownDungeon.H - west, shownDungeon.H - north
  local marker = GetMarker()
  local metrics = ns.Style.Map
  marker.displayID = displayID and displayID > 0 and displayID or nil
  local isPortrait = marker.displayID ~= nil
  marker.icon:SetShown(not isPortrait)
  marker.portrait:SetShown(isPortrait)
  marker.ring:SetShown(isPortrait)
  -- The Adventure Guide's gold ring, its colour taken out for silver.
  marker.ring:SetDesaturated(isRare == true)
  marker.ringColor = isRare and metrics.INSTANCE_RARE_RING_COLOR or nil
  if isPortrait then
    SetPortrait(marker)
    marker.glow:SetTexture(metrics.INSTANCE_BOSS_RING_FILE)
    marker.glow:SetTexCoord(unpack(metrics.INSTANCE_BOSS_GLOW_TEXCOORD))
  else
    marker.icon:SetAtlas(atlas)
    marker.glow:SetAtlas(atlas)
  end
  SizeMarker(marker, ns.map.db.iconSizes.places)
  marker.label = label
  marker.bossName = bossName
  marker:SetMouseClickEnabled(marker.bossName ~= nil)
  marker.x, marker.y = x, y
  marker.floor = floor or GetFloorAt(shownDungeon, height)
  marker:Show()
end

-- Marks the wing's entrances (the map data's, where players appear) and bosses (the map data's
-- places, each with its wing), in its own order.
local function ListMarkers()
  markerCount = 0
  local places = MapGenData.places
  local atlases = ns.Style.Map
  local id = shownDungeon.id
  for _, point in ipairs(shownView.entrances or {}) do
    AddMarker(point.x, point.y, point.z or 0, point.floor, atlases.INSTANCE_ENTRANCE_ATLAS,
      L["Entrance"])
  end
  for _, row in ipairs(places and places.bosses or {}) do
    if row[1] == id and (row[8] or 1) == shownWing then
      local isRare = row[9] == 1
      local label = isRare and L["%s (Rare)"]:format(row[3]) or L["%d. %s"]:format(row[2], row[3])
      AddMarker(row[4], row[5], row[6], nil, atlases.INSTANCE_BOSS_ATLAS, label, row[3], row[7],
        isRare)
    end
  end
  for i = markerCount + 1, #markers do
    markers[i]:Hide()
  end
end

-- Dims the markers under the floor on show, as their floors are, hides those above it, and keeps
-- those on it on top.
local function StackMarkers()
  local dim = ns.Style.Map.INSTANCE_FLOOR_DIM
  local base = markerLayer:GetFrameLevel() + 1
  for i = 1, markerCount do
    local marker = markers[i]
    local isOnFloor = marker.floor == shownFloor
    local shade = isOnFloor and 1 or dim
    marker.icon:SetVertexColor(shade, shade, shade)
    marker.portrait:SetVertexColor(shade, shade, shade)
    local tint = marker.ringColor
    if tint then
      marker.ring:SetVertexColor(tint[1] * shade, tint[2] * shade, tint[3] * shade)
    else
      marker.ring:SetVertexColor(shade, shade, shade)
    end
    marker:SetFrameLevel(isOnFloor and base + 1 or base)
    marker:SetShown(marker.floor <= shownFloor)
  end
end

-- Puts a floor of the shown dungeon on top. The camera stays where it is.
local function ShowFloor(floorIndex)
  shownFloor = floorIndex
  chosenFloors[shownView] = floorIndex
  for _, canvas in pairs(canvases) do
    if canvas.view == shownView then
      for i = 1, canvas.count do
        StackPiece(canvas.pieces[i])
      end
    end
  end
  StackMarkers()
  ColorFloorButtons()
  ShowCaption()
end

-- Colours the floor buttons: the floor on show in its own colour, the others alike.
function ColorFloorButtons()
  local colors = ns.Style.Map.INSTANCE_FLOOR_BUTTON
  for _, button in ipairs(floorButtons) do
    button.rect:SetColorTexture(unpack(button.floor == shownFloor and colors.SELECTED_COLOR
      or colors.COLOR))
  end
end

-- Sizes a floor button's rectangle, grown while the pointer is on it; its glow matches it.
local function SizeFloorRect(button, isGrown)
  local metrics = ns.Style.Map.INSTANCE_FLOOR_BUTTON
  local grow = isGrown and metrics.GROW or 1
  button.rect:SetSize(metrics.WIDTH * grow, metrics.HEIGHT * grow)
end

-- Grows the rectangle under the pointer.
local function OnFloorButtonEnter(button)
  SizeFloorRect(button, true)
end

-- Gives a rectangle its own size back as the pointer leaves.
local function OnFloorButtonLeave(button)
  SizeFloorRect(button, false)
end

-- Puts the clicked button's floor on top.
local function OnFloorButtonClick(button)
  if button.floor ~= shownFloor then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    ShowFloor(button.floor)
  end
end

-- Creates one floor button: a rectangle centred in a slot with room for it to grow, its glow,
-- and the floor's name (1F, 2F...) to its right. The whole row is the button.
local function CreateFloorButton()
  local Style = ns.Style
  local metrics = Style.Map.INSTANCE_FLOOR_BUTTON
  local button = CreateFrame("Button", nil, floorPanel)
  button:SetSize(metrics.WIDTH * metrics.GROW + Style.Layout.SPACING + metrics.LABEL_WIDTH,
    metrics.HEIGHT * metrics.GROW)
  local rect = button:CreateTexture(nil, "ARTWORK")
  rect:SetPoint("CENTER", button, "LEFT", metrics.WIDTH * metrics.GROW / 2, 0)
  button.rect = rect
  local glow = button:CreateTexture(nil, "HIGHLIGHT")
  glow:SetColorTexture(unpack(metrics.HOVER_COLOR))
  glow:SetBlendMode("ADD")
  glow:SetAllPoints(rect)
  local label = Style:CreateText(button, "SMALL")
  label:SetPoint("LEFT", metrics.WIDTH * metrics.GROW + Style.Layout.SPACING, 0)
  button.label = label
  SizeFloorRect(button, false)
  button:SetScript("OnEnter", OnFloorButtonEnter)
  button:SetScript("OnLeave", OnFloorButtonLeave)
  button:SetScript("OnClick", OnFloorButtonClick)
  return button
end

-- Stacks a button per floor on show, the top floor highest, and sizes the panel round them.
local function LayOutFloorButtons()
  local Style = ns.Style
  local metrics = Style.Map.INSTANCE_FLOOR_BUTTON
  local padding = Style.Map.SEARCH_PADDING
  local count = #shownFloors
  for index = 1, max(count, #floorButtons) do
    local button = floorButtons[index]
    if index <= count then
      if not button then
        button = CreateFloorButton()
        floorButtons[index] = button
      end
      button.floor = shownFloors[index]
      button.label:SetText(GetFloorName(button.floor))
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", padding,
        -(padding + (count - index) * (button:GetHeight() + metrics.GAP)))
      button:Show()
    else
      button:Hide()
    end
  end
  local first = floorButtons[1]
  if first then
    floorPanel:SetSize(padding * 2 + first:GetWidth(),
      padding * 2 + count * first:GetHeight() + (count - 1) * metrics.GAP)
  end
  ColorFloorButtons()
end

-- Colours the wing buttons: the wing on show in gold, the others white.
local function ColorWingButtons()
  for _, button in ipairs(wingButtons) do
    local color = button.wing == shownWing and NORMAL_FONT_COLOR or HIGHLIGHT_FONT_COLOR
    button.label:SetTextColor(color:GetRGB())
  end
end

-- Lays out the wing picker, a button per wing of an instance with several, by the wing's name,
-- and sizes the panel round them; the floor buttons go under it.
local function LayOutWingButtons()
  local Style = ns.Style
  local metrics = Style.Map.INSTANCE_WING_BUTTON
  local padding = Style.Map.SEARCH_PADDING
  local wings = shownDungeon.wings
  local count = #wings > 1 and #wings or 0
  for index = 1, max(count, #wingButtons) do
    local button = wingButtons[index]
    if index <= count then
      button.wing = index
      button.label:SetText(wings[index].name or L["Wing %d"]:format(index))
      button:SetPoint("TOPLEFT", padding, -(padding + (index - 1) * (metrics.HEIGHT + metrics.GAP)))
      button:Show()
    elseif button then
      button:Hide()
    end
  end
  wingPanel:SetSize(padding * 2 + metrics.WIDTH,
    padding * 2 + count * metrics.HEIGHT + (count - 1) * metrics.GAP)
  floorPanel:ClearAllPoints()
  if count > 0 then
    floorPanel:SetPoint("TOPLEFT", wingPanel, "BOTTOMLEFT", 0, -Style.Layout.SPACING)
  else
    -- One wing: the floors take the wing picker's place, under the search box.
    floorPanel:SetPoint("TOPLEFT", wingPanel, "TOPLEFT")
  end
  ColorWingButtons()
end

-- Shows a wing of a dungeon (its index in the dungeon's wings) as a map of its own, fitted to
-- the view, with the floor last on top there this session, else its main floor, on top. The
-- same again keeps its camera.
local function ShowDungeon(dungeon, wingIndex)
  local wing = dungeon.wings[wingIndex] or dungeon.wings[1]
  if wing ~= shownView then
    if dungeon ~= shownDungeon then
      foundWing = nil
    end
    shownDungeon, shownView = dungeon, wing
    shownWing = dungeon.wings[wingIndex] and wingIndex or 1
    chosenWings[dungeon.id] = shownWing
    ListPieces(dungeon, wing)
    local mainFloor = GetLargestFloor(dungeon)
    shownFloor = chosenFloors[wing] or mainFloor
    MeasureExtent(dungeon)
    camX, camY = (extent[1] + extent[3]) / 2, (extent[2] + extent[4]) / 2
    yardsPerPixel, targetYardsPerPixel = math.huge, math.huge
    isDragging = false
    LayOutWingButtons()
    LayOutFloorButtons()
    ListMarkers()
    StackMarkers()
    OnViewSizeChanged()
  end
  wingPanel:SetShown(#dungeon.wings > 1)
  floorPanel:SetShown(#shownFloors > 1)
  ShowCaption()
end

-- Shows the clicked button's wing.
local function OnWingButtonClick(button)
  if button.wing ~= shownWing then
    C_Sound.PlaySound(ns.Style.ClickSounds.ON)
    ShowDungeon(shownDungeon, button.wing)
  end
end

-- Makes the wing picker's buttons, one per wing of the instance with the most: a row with its
-- name and a glow under the pointer.
local function CreateWingButtons()
  local Style = ns.Style
  local metrics = Style.Map.INSTANCE_WING_BUTTON
  local most = 0
  for _, dungeon in pairs(MapGenData.dungeons or {}) do
    most = max(most, #dungeon.wings)
  end
  for index = 1, most > 1 and most or 0 do
    local button = CreateFrame("Button", nil, wingPanel)
    button:SetSize(metrics.WIDTH, metrics.HEIGHT)
    local glow = button:CreateTexture(nil, "HIGHLIGHT")
    glow:SetAllPoints()
    glow:SetColorTexture(unpack(metrics.HOVER_COLOR))
    glow:SetBlendMode("ADD")
    button.label = Style:CreateText(button, "SMALL")
    button.label:SetPoint("LEFT", Style.Layout.SPACING, 0)
    button:SetScript("OnClick", OnWingButtonClick)
    button:Hide()
    wingButtons[index] = button
  end
end

-- True when a floor has ground at a point (yards north and west): its cover's cell holds it.
local function IsOnFloor(floorData, north, west)
  local cover = floorData.cover
  if not cover then
    return false
  end
  local ix = floor((north - cover.x0) / cover.cell)
  local iy = floor((west - cover.y0) / cover.cell)
  for _, run in ipairs(cover.runs) do
    if run[1] == ix and iy >= run[2] and iy < run[2] + run[3] then
      return true
    end
  end
  return false
end

-- Returns the wing of a dungeon with ground at a point (yards north, west and height): of wings
-- stacked over it (Blackrock Spire's), the one with a floor nearest the height; nil in none.
local function FindWingAt(dungeon, north, west, height)
  local best, bestGap
  for index, wing in ipairs(dungeon.wings) do
    for _, floorIndex in ipairs(wing.floors) do
      local floorData = dungeon.floors[floorIndex]
      if IsOnFloor(floorData, north, west) then
        local gap = max(floorData.z_min - height, height - floorData.z_max, 0)
        if not bestGap or gap < bestGap then
          best, bestGap = index, gap
        end
      end
    end
  end
  return best
end

-- Every WING_CHECK_SECONDS, shows the wing the player's found position lies in when it is another
-- than where it was last found (so a wing picked by hand stays until the player moves on).
-- UNVERIFIED: in game (the position's fit inside instances).
local function FollowPlayerWing(elapsed)
  wingElapsed = wingElapsed + elapsed
  if wingElapsed < WING_CHECK_SECONDS or #shownDungeon.wings < 2 then
    return
  end
  wingElapsed = 0
  local north, west, height = ns.InstancePosition:GetPosition()
  local wing = north and FindWingAt(shownDungeon, north, west, height or 0)
  if wing and wing ~= foundWing then
    foundWing = wing
    if wing ~= shownWing then
      ShowDungeon(shownDungeon, wing)
    end
  end
end

-- Returns the wing of a dungeon the player is in, by the subzone the game names (a wing's own
-- rooms), else the one last picked this session, else its first.
-- UNVERIFIED: that GetSubZoneText inside an instance names the map data's wing subzones; the
-- dungeon finder's wing (wings' lfg) is not used.
local function FindPlayerWing(dungeon)
  local subzone = GetSubZoneText()
  if subzone and subzone ~= "" then
    for index, wing in ipairs(dungeon.wings) do
      for _, name in ipairs(wing.subzones or {}) do
        if name == subzone then
          return index
        end
      end
    end
  end
  return chosenWings[dungeon.id] or 1
end

-- Returns the cursor's offset from the view's centre, in view units.
local function GetCursorOffset()
  local x, y = GetCursorPosition()
  local scale = view:GetEffectiveScale()
  local width, height = view:GetSize()
  return x / scale - view:GetLeft() - width / 2, view:GetTop() - y / scale - height / 2
end

-- Starts a zoom step towards or away from the point under the cursor.
local function OnViewWheel(_, delta)
  if not shownDungeon or not maxYardsPerPixel then
    return
  end
  local zoomStep = ns.GetZoomStep()
  local factor = delta > 0 and 1 / zoomStep or zoomStep
  targetYardsPerPixel = max(GetMinYardsPerPixel(),
    min(maxYardsPerPixel, targetYardsPerPixel * factor))
  zoomOffsetX, zoomOffsetY = GetCursorOffset()
  zoomX = camX + zoomOffsetX * yardsPerPixel
  zoomY = camY + zoomOffsetY * yardsPerPixel
end

-- Starts a pan; a drag ends any zoom glide where it is, and stops following the player.
local function OnViewMouseDown(_, mouseButton)
  if mouseButton == "LeftButton" then
    if isFollowing and onFollowStop then
      onFollowStop()
    end
    isDragging = true
    dragX, dragY = GetCursorPosition()
    targetYardsPerPixel = yardsPerPixel
  end
end

-- Ends a pan; a right-click goes back out to the world map.
local function OnViewMouseUp(_, mouseButton)
  if mouseButton == "LeftButton" then
    isDragging = false
  elseif mouseButton == "RightButton" and onExit then
    onExit()
  end
end

-- Finds the player in their own instance and places their marker; pans with a drag, glides the
-- zoom, and goes on building a level. Called from the map's update while the view shows.
function Instance:Update(elapsed)
  if not shownDungeon then
    return
  end
  -- The player's own instance: where they are (found all the while they are in it: Watch),
  -- every update (not only as the camera moves).
  if not isBrowsing then
    FollowPlayerWing(elapsed)
    if yardsPerPixel ~= math.huge then
      PlacePlayer(elapsed)
    end
  end
  local isMoved = false
  if isDragging then
    local x, y = GetCursorPosition()
    if x ~= dragX or y ~= dragY then
      local scale = view:GetEffectiveScale()
      -- Screen y grows up; the map's y grows south.
      camX = camX - (x - dragX) / scale * yardsPerPixel
      camY = camY + (y - dragY) / scale * yardsPerPixel
      dragX, dragY = x, y
      isMoved = true
    end
  elseif yardsPerPixel ~= targetYardsPerPixel then
    local step = min(1, elapsed * ns.GetZoomSpeed())
    yardsPerPixel = yardsPerPixel * (targetYardsPerPixel / yardsPerPixel) ^ step
    if abs(yardsPerPixel / targetYardsPerPixel - 1) < ns.ZOOM_SNAP then
      yardsPerPixel = targetYardsPerPixel
    end
    -- While following, the zoom keeps the player in the middle instead of the cursor's point.
    if not isFollowing then
      camX = zoomX - zoomOffsetX * yardsPerPixel
      camY = zoomY - zoomOffsetY * yardsPerPixel
    end
    isMoved = true
  end
  -- Following: the camera glides towards the player's marker, as on the world map.
  if isFollowing and not isDragging and not isBrowsing and markerX then
    local snap = ns.FOLLOW_SNAP_PIXELS * yardsPerPixel
    if abs(markerX - camX) > snap or abs(markerY - camY) > snap then
      local step = min(1, elapsed * ns.FOLLOW_SPEED)
      camX, camY = camX + (markerX - camX) * step, camY + (markerY - camY) * step
      isMoved = true
    end
  end
  if not isMoved and not isBuilding then
    return
  end
  isBuilding = Place()
end

-- True while the player is in an instance (dungeon, raid) off the world map that the map data has
-- floor maps for: the map shows its instance view there.
function Instance:IsAvailable()
  return IsInInstance() and ns.Data:GetUnitPosition("player") == nil
    and GetDungeon(select(8, GetInstanceInfo())) ~= nil
end

-- Returns where the position fit starts in a dungeon: the middle of its floors (north, west,
-- height), worked out once.
local function GetSeed(dungeon)
  local seed = seeds[dungeon]
  if not seed then
    local x0, y0, x1, y1, low, high
    for _, floor in ipairs(dungeon.floors) do
      for key in pairs(floor.tiles[BASE_LEVEL] or {}) do
        local x, y = ParseKey(key)
        x0, y0 = min(x0 or x, x), min(y0 or y, y)
        x1, y1 = max(x1 or x, x), max(y1 or y, y)
      end
      low, high = min(low or floor.z_min, floor.z_min), max(high or floor.z_max, floor.z_max)
    end
    local yards = dungeon.size * dungeon.levels[BASE_LEVEL].ypp
    seed = { dungeon.H - ((y0 or 0) + (y1 or 0) + 1) / 2 * yards,
      dungeon.H - ((x0 or 0) + (x1 or 0) + 1) / 2 * yards, ((low or 0) + (high or 0)) / 2 }
    seeds[dungeon] = seed
  end
  return seed[1], seed[2], seed[3]
end

-- Finds the player all the while they are in an instance the map has floors for, map open or
-- not, so their marker is there the moment the map opens: a frame of its own runs the finder
-- (MapInstancePosition.lua) every update there, and stops it on the way out. The player's own
-- super-tracking is the finder's for that time.
function Instance:Watch()
  local watcher = CreateFrame("Frame")
  -- The dungeon the player was in at the last check (nil for none): the game's own answer
  -- changes the moment they leave, before the next check.
  local dungeon
  local waited = WATCH_SECONDS
  watcher:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + elapsed
    if waited >= WATCH_SECONDS then
      waited = 0
      local wasInside = dungeon ~= nil
      dungeon = Instance:IsAvailable() and GetDungeon(select(8, GetInstanceInfo())) or nil
      -- On the way out only: out in the world the finder's own check may run ("/jmap probe").
      if wasInside and not dungeon then
        ns.InstancePosition:Stop()
      end
    end
    if dungeon then
      ns.InstancePosition:Update(GetSeed(dungeon))
    end
  end)
end

-- Shows the view for the player's instance, or keeps a dungeon opened from the world map.
function Instance:Show()
  if not isBrowsing then
    local dungeon = GetDungeon(select(8, GetInstanceInfo()))
    if not dungeon then
      ns:Debug("Map: no floor map for this instance")
      return
    end
    ShowDungeon(dungeon, FindPlayerWing(dungeon))
  end
  view:Show()
end

-- Hides the view (back on the world map), dropping a pan in progress.
function Instance:Hide()
  view:Hide()
  floorPanel:Hide()
  wingPanel:Hide()
  isBrowsing = false
  isDragging = false
end

-- Frees the floor pieces' images once the map has stayed closed (with the world's tiles); the
-- next update builds the shown floors again.
-- shortcut: a dungeon's images stay loaded while the map is open on the world; free them on
-- leaving the view too if that memory shows.
function Instance:Release()
  for _, canvas in pairs(canvases) do
    for _, piece in ipairs(canvas.pieces) do
      piece:SetTexture(nil)
      piece:Hide()
    end
    canvas.view, canvas.count = nil, 0
    wipe(canvas.built)
  end
  isBuilding = true
end

-- Drops a pan in progress (the window closed mid-drag).
function Instance:StopDrag()
  isDragging = false
end

-- True when the map data has floor maps for an instance (its Map table ID).
function Instance:HasMap(instanceMapID)
  return GetDungeon(instanceMapID) ~= nil
end

-- Shows a dungeon's map opened from the world map (its entrance), wherever the player is: of an
-- instance made of wings, the wing the entrance's door leads to (a door is named as its wing, a
-- second door after a comma: "East, second door"), else the one last picked this session, else
-- its first.
function Instance:Browse(instanceMapID, door)
  isBrowsing = true
  markerX = nil
  local dungeon = GetDungeon(instanceMapID)
  local wingName = door and door:match("^[^,]+")
  local wingIndex = chosenWings[instanceMapID] or 1
  for index, wing in ipairs(dungeon.wings) do
    if wingName and wing.name == wingName then
      wingIndex = index
      break
    end
  end
  ShowDungeon(dungeon, wingIndex)
  view:Show()
end

-- Returns the shown wing's door (named as its wing), or nil for an instance of one wing.
function Instance:GetWingDoor()
  return shownDungeon and #shownDungeon.wings > 1 and shownView.name or nil
end

-- True while the view shows a dungeon opened from the world map, not the player's own instance.
function Instance:IsBrowsing()
  return isBrowsing
end

-- Sizes the entrance and boss markers (the map's place icon size setting).
function Instance:SetMarkerSize(size)
  for i = 1, markerCount do
    SizeMarker(markers[i], size)
  end
end

-- Draws the bosses' portraits again once the game has rendered more of them.
local function OnPortraitsUpdated()
  for i = 1, markerCount do
    if markers[i].displayID then
      SetPortrait(markers[i])
    end
  end
end

-- Sets how bright the floor maps and their parchment are drawn (1 as made, less darker), on
-- those on show too.
function Instance:SetBrightness(value)
  brightness = value
  if not view then
    return
  end
  parchment:SetVertexColor(value, value, value)
  for _, canvas in pairs(canvases) do
    for i = 1, canvas.count do
      StackPiece(canvas.pieces[i])
    end
  end
end

-- Creates the view over parent (the map), hidden: parchment edge to edge and the floors'
-- canvases, above the world map's layers and below its controls; and the floor buttons in a panel
-- where the world map has its search box, so the map looks the same in and out of instances.
function Instance:Create(parent)
  local Style = ns.Style
  local metrics = Style.Map
  view = CreateFrame("Frame", nil, parent)
  view:SetAllPoints()
  view:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.INSTANCE)
  -- Clicks and the wheel on the view must not reach the world map below.
  view:EnableMouse(true)
  view:EnableMouseWheel(true)
  view:Hide()
  parchment = view:CreateTexture(nil, "BACKGROUND")
  parchment:SetAllPoints()
  parchment:SetColorTexture(unpack(metrics.INSTANCE_PARCHMENT))
  for _, level in ipairs({ FINE_LEVEL, BASE_LEVEL }) do
    local canvas = CreateFrame("Frame", nil, view)
    -- The fine level over the base one.
    canvas:SetFrameLevel(view:GetFrameLevel() + (level == FINE_LEVEL and 2 or 1))
    canvas:SetSize(1, 1)
    canvas.pieces, canvas.count, canvas.built = {}, 0, {}
    canvas:Hide()
    canvases[level] = canvas
  end
  -- Above every floor.
  markerLayer = CreateFrame("Frame", nil, view)
  markerLayer:SetAllPoints()
  markerLayer:SetFrameLevel(view:GetFrameLevel() + 3)
  view:SetScript("OnSizeChanged", OnViewSizeChanged)
  -- Follows the game rendering portraits only while the view shows.
  view:HookScript("OnShow", function()
    ns.map:RegisterEvent("PORTRAITS_UPDATED", OnPortraitsUpdated)
  end)
  view:HookScript("OnHide", function()
    ns.map:UnregisterEvent("PORTRAITS_UPDATED")
  end)
  view:SetScript("OnMouseWheel", OnViewWheel)
  view:SetScript("OnMouseDown", OnViewMouseDown)
  view:SetScript("OnMouseUp", OnViewMouseUp)

  -- The floor buttons and the wing picker sit under the map's search box (MapSearch.lua), which
  -- stays over the instance view.
  local panelTop = metrics.EDGE_OFFSET * 2 + metrics.SEARCH_PADDING * 2
    + Style.Toolbar.SEARCH_HEIGHT
  floorPanel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  floorPanel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -panelTop)
  floorPanel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  -- Clicks on the panel must not start a pan of the map below.
  floorPanel:EnableMouse(true)
  floorPanel:Hide()
  -- The wing picker, where the floor buttons would be; they go under it.
  wingPanel = CreateFrame("Frame", nil, parent, Style.Templates.FLOATING_PANEL)
  wingPanel:SetPoint("TOPLEFT", metrics.EDGE_OFFSET, -panelTop)
  wingPanel:SetFrameLevel(parent:GetFrameLevel() + metrics.FRAME_LEVELS.CONTROLS)
  wingPanel:EnableMouse(true)
  wingPanel:Hide()
  CreateWingButtons()
end

-- Starts or stops keeping the player in the middle of the view ("Center on me").
function Instance:SetFollowing(isOn)
  isFollowing = isOn
end

-- Sets what a drag in the view calls as it stops following the player.
function Instance:SetOnFollowStop(callback)
  onFollowStop = callback
end

-- Sets what a right-click on the view does (the map window's way back to the world map).
function Instance:SetOnExit(callback)
  onExit = callback
end
