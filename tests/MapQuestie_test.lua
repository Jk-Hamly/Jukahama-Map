-- Checks the Map module's Questie path layer (MapQuestie.lua) outside the game, against a
-- stand-in for Questie's path registry and line renderer: a path in view is drawn once in atlas
-- yards, one out of view or hidden is not, and the layer stops asking for redraws once drawn.
-- Run from C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

local function NewFrame(parent)
  local frame = { level = 0, parent = parent }
  function frame:SetSize() end
  function frame:SetScale(scale) self.scale = scale end
  function frame:ClearAllPoints() end
  function frame:SetPoint() end
  function frame:SetFrameLevel(level) self.level = level end
  function frame:GetFrameLevel() return self.level end
  function frame:GetParent() return self.parent end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  function frame:IsShown() return self.shown end
  function frame:SetScript() end
  return frame
end
CreateFrame = function(_, _, parent) return NewFrame(parent) end
GameTooltip = {}
wipe = function(list) for key in pairs(list) do list[key] = nil end end
hooksecurefunc = function(object, name, hook)
  local original = object[name]
  object[name] = function(...) original(...) hook(...) end
end

-- Questie: two icons own the same patrol in view (one faded), one path lies far away.
local draws, releases, restyles = {}, 0, 0
local function Path(route, x, alpha)
  return { uiMapId = 1, route = route, alpha = alpha, owner = "icon " .. route,
    points = { { x = x, y = 10 }, { x = x + 10, y = 20 } } }
end
local near, faded, far = Path("a", 10, 1), Path("a", 10, 0.5), Path("b", 90, 1)
local waypoints = { paths = { [near] = true, [faded] = true, [far] = true },
  WorldMapAlpha = function(path) return path.alpha end,
  Color = function() return { 1, 1, 1, 1 } end }
local lines = { New = function()
  return {
    Draw = function(_, view, runs, style)
      draws[#draws + 1] = { runs = runs, style = style }
      return view or NewFrame()
    end,
    Restyle = function() restyles = restyles + 1 end,
    Release = function() releases = releases + 1 end,
  }
end }
local waypointMap = { Invalidate = function() end }
-- Questie's hover: the path last set, the reach asked for, and the frame under the cursor.
local hoveredPath, hoveredIcon, reach, focus
local hover = { Radius = function() return 2.5 end,
  Set = function(_, path, icon) hoveredPath, hoveredIcon = path, icon end }
local geometry = { Nearest = function(targets, x, y, radius)
  reach = radius
  for _, target in ipairs(targets) do
    local bounds = target.bounds
    if x >= bounds[1] - radius and x <= bounds[3] + radius
        and y >= bounds[2] - radius and y <= bounds[4] + radius then
      return target
    end
  end
end }
QuestieLoader = { _modules = { QuestieWaypoints = waypoints, WaypointRenderer = lines,
  WaypointMap = waypointMap, WaypointHover = hover, WaypointGeometry = geometry,
  QuestieCompat = { GetMouseFocus = function() return focus end } } }
Questie = { db = { profile = { waypointWidth = 3 } } }

local zoomLimit = 100
local ns = {
  Style = { Map = { FRAME_LEVELS = { PLACES = 6 } } },
  -- Zone 1 spans atlas 1000..2000 both ways.
  PointLayer = { GetZonePoint = function(_, _, x, y) return 1000 + x * 1000, 1000 + y * 1000 end },
  map = { db = { hiddenAddons = {} }, GetAddonZoomLimit = function() return zoomLimit end },
}
assert(loadfile("Jukahama_Map/MapQuestie.lua"))("Jukahama_Map", ns)
local Paths = ns.QuestiePaths
local mapFrame = NewFrame()
Paths:Create(mapFrame)

-- A 400 x 400 yard view around the near patrol.
Check(Paths:IsPending(), "not pending before the first draw")
Paths:Draw(1150, 1150, 2, 200, 200)
Check(#draws == 1, "the patrol in view was not drawn exactly once: " .. #draws)
local point = draws[1].runs[1][1]
Check(point.x == 1100 and point.y == 1100, "the path is not in atlas yards")
Check(draws[1].style.alpha == 1, "the faded copy was drawn instead of the visible one")
Check(draws[1].style.thickness == 6, "the line is not 3 pixels wide at this zoom")
Paths:Draw(1150, 1150, 2, 200, 200)
Check(not Paths:IsPending(), "still pending once drawn and settled")
Check(#draws == 1, "drawn again with nothing changed")

-- Questie changes something: redrawn in place, not from scratch.
waypointMap.Invalidate()
Check(Paths:IsPending(), "a change in Questie does not ask for a redraw")
Paths:Draw(1150, 1150, 2, 200, 200)
Check(#draws == 1 and restyles == 1, "a change redraws the lines instead of restyling them")

-- The cursor on the path over the bare map hovers it; over another frame, or away, it does not.
focus = mapFrame
Paths:Hover(1150, 1150, 2)
Check(hoveredPath == near and hoveredIcon == "icon a", "the path under the cursor is not hovered")
Check(reach == 5, "the hover reach is not Questie's pixels at this zoom")
focus = "an icon"
Paths:Hover(1151, 1150, 2)
Check(hoveredPath == nil, "a path under another frame is hovered")
focus = mapFrame
Paths:Hover(1500, 1500, 2)
Check(hoveredPath == nil, "a path far from the cursor is hovered")
Paths:Hover(nil, nil, 2)
Check(hoveredPath == nil, "a path is hovered with the cursor off the map")

-- Panned away, hidden by its icon, and past the zoom limit: the path goes.
Paths:Draw(5000, 5000, 2, 200, 200)
Check(releases == 1, "a path out of view stays drawn")
Paths:Draw(1150, 1150, 2, 200, 200)
near.alpha, faded.alpha = nil, nil
Paths:Draw(1150, 1150, 2, 200, 200)
Check(releases == 2, "a path whose icon is hidden stays drawn")
near.alpha = 1
Paths:Draw(1150, 1150, 2, 200, 200)
zoomLimit = 1
Paths:Draw(1150, 1150, 2, 200, 200)
Check(releases == 3 and not Paths:IsPending(), "paths past the zoom limit stay, or stay pending")

print("MapQuestie test: all checks passed")
