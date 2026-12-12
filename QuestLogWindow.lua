local addonName, ns = ...

local L = ns.L
local Module = ns.questLog

-- The quest log window: the quest list on the left, the selected quest's details on the right.
-- A quest's actions (track, focus, share, abandon) are on its right-click menu in the list.
-- The list and details are one pair of panes, shown either here or in the quest log docked beside
-- the map (QuestLogMapPanel.lua): Blizzard's quest text (QuestInfo) can be drawn in one place
-- only, so opening one closes the other.
local window
local listPane, detailsPane
-- How many of the window and the map panel show, while the log follows the game's quest events.
local viewers = 0
local selectedQuestID
-- A quest chosen from outside the list (the tracker, a link), whose row the list scrolls to.
local scrollToQuestID
local isRefreshQueued = false
-- The quest whose giver the portrait shows (nil: none loaded), so updates to the same quest do
-- not load its model again; and the window's width its details were last laid out for.
local portraitQuestID
local laidOutWidth
local isRefitQueued = false

-- The events that change what the log shows, followed while it is open.
local WINDOW_EVENTS = {
  "QUEST_LOG_UPDATE",
  "GROUP_ROSTER_UPDATE",
  "QUEST_POI_UPDATE",
}

-- Returns the selected quest's ID if it is still in the log, else the quest the game last had
-- selected (the log reopens on it, as Blizzard's does), else the first quest listed.
local function ResolveSelection(entries)
  if selectedQuestID and C_QuestLog.GetLogIndexForQuestID(selectedQuestID) then
    return selectedQuestID
  end
  local lastSelected = C_QuestLog.GetSelectedQuest()
  if lastSelected and lastSelected ~= 0 and C_QuestLog.GetLogIndexForQuestID(lastSelected) then
    return lastSelected
  end
  for _, entry in ipairs(entries) do
    if not entry.isHeader then
      return entry.questID
    end
  end
end

-- Shows Blizzard's model of the selected quest's giver beside the window, as its quest windows
-- do, when the quest has one and the game's settings show portraits.
local function UpdatePortrait()
  if selectedQuestID == portraitQuestID then
    return
  end
  portraitQuestID = selectedQuestID
  local metrics = ns.Style.QuestLog
  local portrait, text, name, mount, modelSceneID = C_QuestLog.GetQuestLogPortraitGiver()
  if selectedQuestID and portrait and portrait ~= 0 and QuestLogShouldShowPortrait() then
    QuestFrame_ShowQuestPortrait(window, portrait, mount, modelSceneID, text, name,
      metrics.PORTRAIT_OFFSET_X, metrics.PORTRAIT_OFFSET_Y, true)
  else
    QuestFrame_HideQuestPortrait(window)
  end
end

-- True while the log shows, in its window or beside the map.
local function IsLogShown()
  return (window ~= nil and window:IsShown()) or ns.QuestMapPanel:IsShown()
end

-- Rebuilds the list and the details from the quest log.
local function Refresh()
  isRefreshQueued = false
  if not IsLogShown() then
    return
  end
  -- A quest chosen from outside may sit under a folded heading (the log folds to the player's
  -- zone as it opens): that heading opens, so its row can show.
  if scrollToQuestID then
    ns.QuestData:ExpandQuestHeading(scrollToQuestID)
  end
  local entries = ns.QuestData:Collect()
  local shownQuestID = selectedQuestID
  selectedQuestID = ResolveSelection(entries)
  if shownQuestID and selectedQuestID ~= shownQuestID then
    ns.QuestMapPanel:ShowList()
  end
  ns.QuestList:SetEntries(entries, selectedQuestID)
  if scrollToQuestID then
    ns.QuestList:ScrollToQuest(scrollToQuestID)
    scrollToQuestID = nil
  end
  -- The quest giver window (QuestFrame) shows Blizzard's quest text and portrait, the frames the
  -- details borrow: they are left to it until it closes (QuestLog.lua refreshes then).
  if QuestFrame:IsShown() then
    portraitQuestID = nil
  elseif detailsPane:IsVisible() then
    -- Only while the details show: beside the map the list alone is up most of the time, and
    -- every way to the details refreshes as it turns to them.
    ns.QuestDetails:ShowQuest(selectedQuestID)
    if window and window:IsShown() then
      UpdatePortrait()
    end
  end
  ns.QuestList:SetQuestCount(ns.QuestData:GetQuestCount())
end

-- Refreshes now (the map panel's first update fills it, as the window's does).
function Module:RefreshNow()
  Refresh()
end

-- Refreshes once on the next frame, however many changes arrive in this one.
function Module:QueueRefresh()
  if not isRefreshQueued and IsLogShown() then
    isRefreshQueued = true
    C_Timer.After(0, Refresh)
  end
end

-- Shows a quest's details (beside the map, in place of the list); returns true when that turned
-- the page there (with its sound).
function Module:SelectQuest(questID)
  selectedQuestID = questID
  self:QueueRefresh()
  return ns.QuestMapPanel:ShowDetails()
end

-- Follows the quest log's events while the window or the map panel shows (each calls this as it
-- shows, and StopFollowing as it hides).
function Module:StartFollowing()
  viewers = viewers + 1
  if viewers == 1 then
    for _, event in ipairs(WINDOW_EVENTS) do
      self:RegisterEvent(event, "QueueRefresh")
    end
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA", "OnZoneChanged")
    self:RegisterEvent("SUPER_TRACKING_CHANGED", "OnSuperTrackingChanged")
  end
end

-- The tracked quest changed: the log shows it, unless the map's instance position finder made
-- the change (it points at flight masters several times a second, and gives the player's back).
function Module:OnSuperTrackingChanged()
  if not ns.InstancePosition:IsRunning() then
    self:QueueRefresh()
  end
end

function Module:StopFollowing()
  viewers = viewers - 1
  if viewers == 0 then
    for _, event in ipairs(WINDOW_EVENTS) do
      self:UnregisterEvent(event)
    end
    self:UnregisterEvent("ZONE_CHANGED_NEW_AREA")
    self:UnregisterEvent("SUPER_TRACKING_CHANGED")
  end
end

-- Shows only the player's zone's quests: every zone heading collapsed but the one the player is
-- in (as the log opens, in its window or beside the map, and as the player enters a new zone).
function Module:CollapseToPlayerZone()
  if not self.db.collapseToZone then
    return
  end
  ns.QuestData:CollapseToZone(GetRealZoneText())
end

-- The player entered a new zone while the log shows: its quests open, the others close.
function Module:OnZoneChanged()
  self:CollapseToPlayerZone()
  self:QueueRefresh()
end

-- Returns the list's and the details' panes, made the first time in parent.
function Module:GetPanes(parent)
  if not listPane then
    -- The list's menus call Blizzard's quest log functions, which its map addon holds.
    ns:LoadBlizzardMap()
    listPane = CreateFrame("Frame", nil, parent)
    ns.QuestList:Create(listPane)
    detailsPane = CreateFrame("Frame", nil, parent)
    ns.QuestDetails:Create(detailsPane)
  end
  return listPane, detailsPane
end

-- Puts the list and details in the window, side by side, the card above the details.
local function PlacePanesInWindow()
  local Style = ns.Style
  Module:GetPanes(window.content)
  listPane:SetParent(window.content)
  listPane:ClearAllPoints()
  listPane:SetPoint("TOPLEFT")
  listPane:SetPoint("BOTTOMLEFT")
  listPane:SetWidth(Style.QuestLog.LIST_WIDTH)
  listPane:Show()
  detailsPane:SetParent(window.content)
  detailsPane:ClearAllPoints()
  detailsPane:SetPoint("TOPLEFT", listPane, "TOPRIGHT", Style.Window.PADDING, 0)
  detailsPane:SetPoint("BOTTOMRIGHT")
  detailsPane:Show()
  ns.QuestDetails:SetOnPage(false)
  ns.QuestList:SetInk(false)
end

-- Makes questID the quest shown next, its row scrolled to.
function Module:SetQuestToShow(questID)
  selectedQuestID, scrollToQuestID = questID, questID
end

-- Fills the window on its first update after opening: still before that frame is drawn, so it
-- never shows empty, but outside the key press or click that opened it.
local function FinishOpening()
  window:SetScript("OnUpdate", nil)
  local start = debugprofilestop()
  Module:CollapseToPlayerZone()
  Refresh()
  ns:Debug(("Quest Log: finished opening on its first update in %.1f ms"):format(
    debugprofilestop() - start))
end

-- Takes the list and details from the map panel (closing it), follows the quest log while the
-- window is open, and fills it on its first update.
local function OnWindowShow()
  ns.QuestMapPanel:Close()
  PlacePanesInWindow()
  Module:StartFollowing()
  window:SetScript("OnUpdate", FinishOpening)
end

-- Stops following the quest log while the window is closed.
local function OnWindowHide()
  Module:StopFollowing()
  QuestFrame_HideQuestPortrait(window)
  portraitQuestID = nil
end

-- Lays the details out again for the window's new width, once per frame however many size
-- changes a resize drag sends; the list keeps its fixed width, so it stays as it is.
local function RefitDetails()
  isRefitQueued = false
  if window:IsShown() and not QuestFrame:IsShown() then
    ns.QuestDetails:ShowQuest(selectedQuestID)
  end
end

local function OnWindowSizeChanged(_, width)
  if width ~= laidOutWidth then
    laidOutWidth = width
    if not isRefitQueued then
      isRefitQueued = true
      C_Timer.After(0, RefitDetails)
    end
  end
end

-- Builds the window on first open.
local function CreateQuestLogWindow()
  local Style = ns.Style
  local metrics = Style.QuestLog
  window = Style:CreateWindow("JukahamaMap_QuestLogFrame", L["Quest Log"], nil, "QUEST_LOG")
  window:SetResizeBounds(metrics.MIN_WIDTH, metrics.MIN_HEIGHT, Style.Window.MAX_WIDTH,
    Style.Window.MAX_HEIGHT)
  Module.window = window

  ns.Movers:Register(window, Module.db.layout)
  ns.Movers:AttachDragHandle(window, window.titleBar)
  ns.Movers:AttachResizeGrip(window, Style:CreateResizeGrip(window))
  window:HookScript("OnShow", OnWindowShow)
  window:HookScript("OnHide", OnWindowHide)
  -- The details' text widths follow the window's.
  window:HookScript("OnSizeChanged", OnWindowSizeChanged)
  -- Appending (not replacing) lets Escape close the window like Blizzard panels.
  table.insert(UISpecialFrames, window:GetName())
end

-- Opens the quest log, on questID's details if given, building it the first time; beside the
-- map instead while the map is open.
function Module:OpenWindow(questID)
  -- With the map open, the quest log opens beside it instead (unless set not to).
  local map = self:GetDockMap()
  if map then
    self:OpenMapPanel(map, questID)
    return
  end
  local start = debugprofilestop()
  local isFirst = not window
  if isFirst then
    CreateQuestLogWindow()
  end
  if questID then
    selectedQuestID, scrollToQuestID = questID, questID
  end
  -- Already open (a quest chosen from outside): show it on the next frame, with the rest.
  if window:IsShown() then
    self:QueueRefresh()
  else
    window:Show()
  end
  -- /jmap debug shows what each opening took, list and details included.
  ns:Debug(("Quest Log: opened in %.1f ms%s"):format(debugprofilestop() - start,
    isFirst and " (built the window)" or ""))
end

-- Moves and sizes the window to its saved layout again (after a profile change).
function Module:ApplyLayout()
  if window then
    ns.Movers:Apply(window)
  end
end

-- Puts the window back where it opens by default.
function Module:ResetLayout()
  if window then
    ns.Movers:Reset(window, self.defaults.layout)
  else
    for key, value in pairs(self.defaults.layout) do
      self.db.layout[key] = value
    end
  end
end
