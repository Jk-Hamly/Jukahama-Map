-- Checks the Map module's icon fades (MapPointLayer.lua) outside the game: an addon's icon its
-- addon keeps hidden the way Questie does (FakeHide turns Show and Hide into notes) is never left
-- clear by a fade, and a fade out of such an icon notes it as hidden. Run from C:\Projects\Addons
-- with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

local Jukahama = { Style = { Map = { ICON_FADE_SECONDS = 0.2 } } }
GameTooltip = {}

-- A frame with the parts the fades use; animations play only on shown frames, as in the game.
local function NewFrame()
  local frame = { alpha = 1, shown = true }
  function frame:SetAlpha(alpha) self.alpha = alpha end
  function frame:GetAlpha() return self.alpha end
  function frame:Show() self.shown = true end
  function frame:Hide() self.shown = false end
  function frame:IsShown() return self.shown end
  function frame:CreateAnimationGroup()
    local group = { playing = false }
    function group:SetToFinalAlpha() end
    function group:CreateAnimation()
      local animation = {}
      function animation:SetDuration() end
      function animation:SetToAlpha(alpha) group.toAlpha = alpha end
      function animation:SetFromAlpha() end
      return animation
    end
    function group:SetScript(_, fn) group.onFinished = fn end
    function group:GetParent() return frame end
    function group:Play() group.playing = frame.shown end
    function group:Stop() group.playing = false end
    function group:IsPlaying() return group.playing end
    return group
  end
  return frame
end

-- Questie's FakeHide and FakeShow, as its frame pool has them.
local function FakeHide(frame)
  frame.shouldBeShowing = frame:IsShown()
  frame._show, frame._hide = frame.Show, frame.Hide
  frame.Show = function() frame.shouldBeShowing = true end
  frame._hide(frame)
  frame.Hide = function() frame.shouldBeShowing = false end
end
local function FakeShow(frame)
  frame.Show, frame.Hide = frame._show, frame._hide
  if frame.shouldBeShowing then
    frame:Show()
  end
end

local ns = {}
-- What the files read from the addon's namespace.
for key, value in pairs(Jukahama) do
  ns[key] = value
end
assert(loadfile("Jukahama_Map/MapPointLayer.lua"))("Jukahama_Map", ns)
local PointLayer = ns.PointLayer

-- Faded in while its addon hides it: once shown again it is at its own alpha, not clear.
local icon = NewFrame()
FakeHide(icon)
PointLayer:FadeIn(icon, 1)
FakeShow(icon)
Check(icon:IsShown(), "a hidden icon faded in is not shown once its addon shows it")
Check(icon:GetAlpha() == 1, "a hidden icon faded in is left clear")

-- Faded out (out of view) while its addon hides it: it stays hidden once its addon shows it.
icon = NewFrame()
FakeHide(icon)
PointLayer:FadeOut(icon)
FakeShow(icon)
Check(not icon:IsShown(), "an icon faded out while hidden shows again away from its spot")

-- A shown icon fades in as before.
icon = NewFrame()
icon:Hide()
PointLayer:FadeIn(icon, 1)
Check(icon:IsShown() and icon.fadeIn:IsPlaying() and icon.fadeIn.toAlpha == 1,
  "a shown icon does not fade in")

print("MapPointLayer test: all checks passed")
