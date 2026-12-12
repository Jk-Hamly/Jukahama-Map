local addonName, ns = ...

local debugprofilestop = debugprofilestop
local floor = math.floor

-- A layer of icons at fixed atlas points (gathering nodes, townsfolk, other addons' notes), drawn
-- from pooled buttons. Nodes are grouped in squares (buckets) so only those near the view get
-- buttons, and placing them for a new zoom goes on over frames within the map's frame budget.
-- A node keeps its button for as long as it is on show, so its fade in runs undisturbed however
-- the nodes in view change; icons fade in as they appear and out as they go.
-- A node is a table with x, y (atlas yards) and whatever the layer's callbacks need; its look
-- comes from node.atlas or node.texture (with node.texCoord), node.size and node.alpha.
local PointLayer = {}
ns.PointLayer = PointLayer

-- Nodes are grouped in squares this many yards wide.
local BUCKET_YARDS = 1000
local BUCKET_ROW = 1000

local LayerMixin = {}

-- Returns the bucket key of an atlas point.
local function GetBucketKey(x, y)
  return floor(x / BUCKET_YARDS) * BUCKET_ROW + floor(y / BUCKET_YARDS)
end

-- Adds a node to a bucket table (from PointLayer:NewBuckets), for building one over frames.
function PointLayer:AddNode(buckets, node)
  local key = GetBucketKey(node.x, node.y)
  local bucket = buckets[key]
  if not bucket then
    bucket = {}
    buckets[key] = bucket
  end
  bucket[#bucket + 1] = node
end

-- The deadline (a debugprofilestop time) of the task ResumeTask runs.
local taskDeadline = 0

-- Carries on a task (a coroutine, as for listing other addons' nodes over frames) until deadline;
-- returns it, or nil once it has finished. An error inside it is raised again here, not hidden.
function PointLayer:ResumeTask(task, deadline, ...)
  taskDeadline = deadline
  local isOk, message = coroutine.resume(task, ...)
  if not isOk then
    error(message, 0)
  end
  return coroutine.status(task) ~= "dead" and task or nil
end

-- Inside a task: pauses it until the next ResumeTask once the deadline has passed, so one zone
-- with thousands of nodes spreads over frames.
function PointLayer:PauseTask()
  if debugprofilestop() > taskDeadline then
    coroutine.yield()
  end
end

-- One zone position, reused by GetZonePoint.
local zonePoint

-- Returns the atlas point of a zone's 0-1 point (x, y), or nil off this map.
function PointLayer:GetZonePoint(uiMapID, x, y)
  zonePoint = zonePoint or CreateVector2D(0, 0)
  zonePoint:SetXY(x, y)
  return ns.Data:GetMapPositionAtlas(uiMapID, zonePoint)
end

-- Lists every zone's nodes for layer, inside a task (ResumeTask) that pauses between zones:
-- askZone(source, uiMapID, buckets) adds one zone's nodes to buckets (and may pause too). The
-- finished list replaces the layer's shown one at once.
function PointLayer:ListZones(layer, askZone, source)
  local buckets = self:NewBuckets()
  for _, uiMapID in ipairs(ns.Data:GetZoneMaps()) do
    self:PauseTask()
    askZone(source, uiMapID, buckets)
  end
  layer:SetBuckets(buckets)
end

-- Returns an empty bucket table.
function PointLayer:NewBuckets()
  return {}
end

-- A map icon's fade out ended: hides it, gives it back the alpha it shows at, and tells whoever
-- asked for the fade (a layer taking its button back).
local function OnFadeOutFinished(fade)
  local frame = fade:GetParent()
  frame:Hide()
  frame:SetAlpha(frame.fadeAlpha or 1)
  local onDone = frame.fadeOutDone
  frame.fadeOutDone = nil
  if onDone then
    onDone(frame)
  end
end

-- Returns a frame's fade animation of one direction ("fadeIn" or "fadeOut"), made on first use.
local function GetFade(frame, key)
  local fade = frame[key]
  if not fade then
    fade = frame:CreateAnimationGroup()
    fade:SetToFinalAlpha(true)
    fade.alpha = fade:CreateAnimation("Alpha")
    fade.alpha:SetDuration(ns.Style.Map.ICON_FADE_SECONDS)
    if key == "fadeOut" then
      fade.alpha:SetToAlpha(0)
      fade:SetScript("OnFinished", OnFadeOutFinished)
    else
      fade.alpha:SetFromAlpha(0)
    end
    frame[key] = fade
  end
  return fade
end

-- True while a map icon is fading out.
function PointLayer:IsFadingOut(frame)
  return frame.fadeOut ~= nil and frame.fadeOut:IsPlaying()
end

-- Shows a map icon and fades it in from clear to alpha over Style.Map.ICON_FADE_SECONDS, so it
-- does not pop in (its zoom reached, panned into view, or shown by a filter). A fade out under way
-- is called off.
function PointLayer:FadeIn(frame, alpha)
  if frame.fadeOut then
    frame.fadeOut:Stop()
    frame.fadeOutDone = nil
  end
  local fade = GetFade(frame, "fadeIn")
  fade:Stop()
  frame.fadeAlpha = alpha
  fade.alpha:SetToAlpha(alpha)
  frame:SetAlpha(0)
  frame:Show()
  -- An icon its addon keeps hidden (Questie's FakeHide makes Show only a note) gets no fade: left
  -- clear, it would stay invisible once its addon shows it again.
  if not frame:IsShown() then
    frame:SetAlpha(alpha)
    return
  end
  fade:Play()
end

-- Fades a shown map icon out to clear, then hides it (and gives it back its alpha); onDone(frame)
-- runs once it is hidden, at once for an icon already hidden.
function PointLayer:FadeOut(frame, onDone)
  if not frame:IsShown() then
    -- Hidden by its addon (Questie's FakeHide makes Hide only a note): noted as hidden, so its
    -- addon does not show it again away from its spot.
    frame:Hide()
    if onDone then
      onDone(frame)
    end
    return
  end
  frame.fadeOutDone = onDone
  if self:IsFadingOut(frame) then
    return
  end
  if frame.fadeIn and frame.fadeIn:IsPlaying() then
    frame.fadeIn:Stop()
  else
    frame.fadeAlpha = frame:GetAlpha()
  end
  local fade = GetFade(frame, "fadeOut")
  fade.alpha:SetFromAlpha(frame:GetAlpha())
  fade:Play()
end

-- Ends a map icon's fades at once, leaving it at alpha (or the alpha it shows at).
function PointLayer:StopFade(frame, alpha)
  if frame.fadeIn then
    frame.fadeIn:Stop()
  end
  if frame.fadeOut then
    frame.fadeOut:Stop()
    frame.fadeOutDone = nil
  end
  frame.fadeAlpha = alpha or frame.fadeAlpha
  frame:SetAlpha(frame.fadeAlpha or 1)
end

-- Shows a node's tooltip through the layer's onEnter.
local function OnButtonEnter(button)
  if button.layer.onEnter then
    button.layer.onEnter(button, button.node)
  end
end

-- Hides a node's tooltip through the layer's onLeave, or GameTooltip if it owns it.
local function OnButtonLeave(button)
  if button.layer.onLeave then
    button.layer.onLeave(button, button.node)
  elseif GameTooltip:IsOwned(button) then
    GameTooltip:Hide()
  end
end

-- Hands a click to the layer's onClick.
local function OnButtonClick(button, mouseButton)
  if button.layer.onClick then
    button.layer.onClick(button, button.node, mouseButton)
  end
end

-- A button's node went and its fade out ended: the button is free for another node.
local function FreeButton(button)
  button.node = nil
  button.layer.leaving[button] = nil
  local free = button.layer.free
  free[#free + 1] = button
end

-- Puts a button on its node's spot for the zoom.
local function PlaceButton(layer, button, yardsPerPixel)
  local node = button.node
  button:ClearAllPoints()
  button:SetPoint("CENTER", layer.frame, "TOPLEFT", node.x / yardsPerPixel,
    -node.y / yardsPerPixel)
end

-- Returns a free button, made when none is.
function LayerMixin:AcquireButton()
  local button = table.remove(self.free)
  if button then
    return button
  end
  button = CreateFrame("Button", nil, self.frame)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()
  button.layer = self
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnEnter", OnButtonEnter)
  button:SetScript("OnLeave", OnButtonLeave)
  button:SetScript("OnClick", OnButtonClick)
  button:Hide()
  return button
end

-- Places a node's button for the zoom: its own button while it stays on show, or a new one that
-- fades in.
function LayerMixin:PlaceNode(node, yardsPerPixel)
  local button = self.active[node]
  local isNew = button == nil
  if isNew then
    button = self:AcquireButton()
    self.active[node] = button
  end
  self.placedNodes[node] = true
  local alpha = node.alpha or 1
  if button.node ~= node or button.look ~= self.lookVersion then
    button.node, button.look = node, self.lookVersion
    if node.atlas then
      button.icon:SetAtlas(node.atlas)
    else
      button.icon:SetTexture(node.texture)
      if node.texCoord then
        button.icon:SetTexCoord(unpack(node.texCoord))
      else
        button.icon:SetTexCoord(0, 1, 0, 1)
      end
    end
    button.icon:SetVertexColor(node.r or 1, node.g or 1, node.b or 1)
    local size = node.size or self.size
    button:SetSize(size, size)
    if not isNew then
      -- A new look (its opacity) on a node already on show.
      PointLayer:StopFade(button, alpha)
    end
  end
  PlaceButton(self, button, yardsPerPixel)
  if isNew then
    PointLayer:FadeIn(button, alpha)
  end
end

-- Starts a placing of the nodes in view from the first.
function LayerMixin:RestartPlacing()
  self.placed = 0
  self.isPlacing = true
  wipe(self.placedNodes)
end

-- A placing ended: the nodes on show that it did not place fade out, and their buttons are freed.
function LayerMixin:ReleaseUnplaced()
  for node, button in pairs(self.active) do
    if not self.placedNodes[node] then
      self.active[node] = nil
      -- Kept on its spot as the map moves until it has faded out (FreeButton).
      self.leaving[button] = true
      if self.drawnYardsPerPixel then
        PlaceButton(self, button, self.drawnYardsPerPixel)
      end
      PointLayer:FadeOut(button, FreeButton)
    end
  end
  wipe(self.placedNodes)
end

-- Makes buckets (from NewBuckets and AddNode) the layer's nodes, listed again on the next Draw.
function LayerMixin:SetBuckets(buckets)
  self.buckets = buckets
  self:Refresh()
end

-- Calls fn(node) for every node the layer holds.
function LayerMixin:ForEachNode(fn)
  for _, bucket in pairs(self.buckets or {}) do
    for _, node in ipairs(bucket) do
      fn(node)
    end
  end
end

-- Lists the nodes in view again on the next Draw, after isShown's answers or the nodes' looks
-- (atlas, size) changed.
function LayerMixin:Refresh()
  self.drawnX0 = nil
  self.lookVersion = self.lookVersion + 1
end

-- Sets the most zoomed-out view (yards per pixel) the layer shows at.
function LayerMixin:SetMaxYardsPerPixel(yardsPerPixel)
  if yardsPerPixel ~= self.maxYardsPerPixel then
    self.maxYardsPerPixel = yardsPerPixel
    self:Refresh()
  end
end

-- Sets the size of nodes that have none of their own, and redraws them.
function LayerMixin:SetSize(size)
  self.size = size
  self:Refresh()
end

-- True while the nodes in view are still being placed.
function LayerMixin:IsPending()
  return self.placed < #self.inView
end

-- Fades every node out, until the next Draw shows them again.
function LayerMixin:Hide()
  wipe(self.inView)
  self:RestartPlacing()
  self:ReleaseUnplaced()
  self.isPlacing = false
  self.drawnX0 = nil
end

-- Moves the layer with the camera, and shows the nodes in view that isShown allows while the zoom
-- is within maxYardsPerPixel (a node's own, or the layer's), placing them until deadline (a
-- debugprofilestop time). Nodes are placed again only when the zoom or the squares in view change.
function LayerMixin:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  local frame = self.frame
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", frame:GetParent(), "TOPLEFT", width / 2 - camX / yardsPerPixel,
    -(height / 2 - camY / yardsPerPixel))
  -- Icons fading out stay on their spots as the map moves and zooms, rather than sliding away.
  if yardsPerPixel ~= self.drawnYardsPerPixel then
    for button in pairs(self.leaving) do
      PlaceButton(self, button, yardsPerPixel)
    end
  end
  if yardsPerPixel > self.maxYardsPerPixel then
    -- Noted first, so the icons Hide starts fading out are placed for this zoom.
    self.drawnYardsPerPixel = yardsPerPixel
    if next(self.active) or #self.inView > 0 then
      self:Hide()
    end
    return
  end
  local halfWidth, halfHeight = width / 2 * yardsPerPixel, height / 2 * yardsPerPixel
  local x0 = floor((camX - halfWidth) / BUCKET_YARDS)
  local y0 = floor((camY - halfHeight) / BUCKET_YARDS)
  local x1 = floor((camX + halfWidth) / BUCKET_YARDS)
  local y1 = floor((camY + halfHeight) / BUCKET_YARDS)
  local inView = self.inView
  if x0 ~= self.drawnX0 or y0 ~= self.drawnY0 or x1 ~= self.drawnX1 or y1 ~= self.drawnY1
      or yardsPerPixel ~= self.listedYardsPerPixel and self.hasZoomLimits then
    self.drawnX0, self.drawnY0, self.drawnX1, self.drawnY1 = x0, y0, x1, y1
    self.listedYardsPerPixel = yardsPerPixel
    wipe(inView)
    local isShown, buckets = self.isShown, self.buckets
    for bx = x0, x1 do
      for by = y0, y1 do
        local bucket = buckets[bx * BUCKET_ROW + by]
        if bucket then
          for i = 1, #bucket do
            local node = bucket[i]
            if (not node.maxYardsPerPixel or yardsPerPixel <= node.maxYardsPerPixel)
                and (not isShown or isShown(node, yardsPerPixel)) then
              inView[#inView + 1] = node
            end
          end
        end
      end
    end
    self:RestartPlacing()
  elseif yardsPerPixel ~= self.drawnYardsPerPixel then
    self:RestartPlacing()
  end
  self.drawnYardsPerPixel = yardsPerPixel
  while self.placed < #inView and debugprofilestop() <= deadline do
    self.placed = self.placed + 1
    self:PlaceNode(inView[self.placed], yardsPerPixel)
  end
  -- Once every node in view is placed, those that were on show and no longer are fade out.
  if self.placed == #inView and self.isPlacing then
    self.isPlacing = false
    self:ReleaseUnplaced()
  end
end

-- Creates a layer on parent at frameLevel above it. options: size (default icon size),
-- maxYardsPerPixel (the most zoomed-out view it shows at), isShown(node, yardsPerPixel) (a
-- filter), and onEnter(button, node), onLeave(button, node), onClick(button, node, mouseButton).
-- hasZoomLimits lists the nodes again on every zoom, for nodes with a maxYardsPerPixel of their
-- own or an isShown that depends on the zoom.
function PointLayer:Create(parent, frameLevel, options)
  local layer = Mixin({
    inView = {}, placed = 0, buckets = {}, lookVersion = 0,
    -- Node -> its button while on show; the nodes the placing under way has placed; and the
    -- buttons free for other nodes (fading out ones join once faded).
    active = {}, placedNodes = {}, free = {},
    -- The buttons fading out, still placed with the zoom until they have.
    leaving = {},
    size = options.size, maxYardsPerPixel = options.maxYardsPerPixel or math.huge,
    isShown = options.isShown, hasZoomLimits = options.hasZoomLimits,
    onEnter = options.onEnter, onLeave = options.onLeave, onClick = options.onClick,
  }, LayerMixin)
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(1, 1)
  frame:SetFrameLevel(parent:GetFrameLevel() + frameLevel)
  layer.frame = frame
  return layer
end
