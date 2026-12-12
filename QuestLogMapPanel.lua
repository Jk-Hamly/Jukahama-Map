local addonName, ns = ...

local L = ns.L
local Module = ns.questLog

-- The quest log docked beside the map (the map's quest button opens it, and the quest log key
-- or a quest picked from the tracker while the map is open), on a spellbook page like the
-- dungeons' boss loot (the list in the spellbook's ink): the quest list, and a
-- quest's details in its place when one is clicked, with a back button to the list. It shows the
-- window's own list and details (QuestLogWindow.lua), moved here, so opening it closes the quest
-- log window and the other way round; the details keep the location card on top, as in the
-- window. The map docks it (the map's DockPanel), closing whatever was docked
-- there before (the dungeons' boss loot), and it closes with the map.
local MapPanel = {}
ns.QuestMapPanel = MapPanel

local panel, content, backButton
-- The page's heading line, under which the back button and the list or details sit.
local headingLine
-- Which pane shows: "list" or "details".
local view = "list"

-- Shows the list or the details, and the back button with the details: under the page's
-- heading, the details below the back button's bar, the list (its search at the top) right
-- under the heading.
local function ShowView()
  local listPane, detailsPane = Module:GetPanes(content)
  local isDetails = view == "details"
  listPane:SetShown(not isDetails)
  detailsPane:SetShown(isDetails)
  backButton:SetShown(isDetails)
  local gap = ns.Style.Spellbook.HEADING_GAP
  content:SetPoint("TOPLEFT", headingLine, "BOTTOMLEFT", 0,
    -gap - (isDetails and ns.Style.DockedPage.BAR_HEIGHT or 0))
end

-- Moves the list and details into the panel, each filling it, the details on the page itself.
local function PlacePanes()
  for _, pane in ipairs({ Module:GetPanes(content) }) do
    pane:SetParent(content)
    pane:ClearAllPoints()
    pane:SetAllPoints(content)
  end
  ns.QuestDetails:SetOnPage(true)
  ns.QuestList:SetInk(true)
  ShowView()
end

-- Back to the list, turning the page.
local function OnBackClick()
  C_Sound.PlaySound(ns.Style.ClickSounds.PAGE_TURN)
  view = "list"
  ShowView()
  Module:QueueRefresh()
end

-- Fills the panel on its first update after showing: still before that frame is drawn, but
-- outside the click that opened it.
local function FinishShowing()
  panel:SetScript("OnUpdate", nil)
  local start = debugprofilestop()
  Module:CollapseToPlayerZone()
  Module:RefreshNow()
  ns:Debug(("Quest Log beside the map: finished opening on its first update in %.1f ms")
    :format(debugprofilestop() - start))
end

-- Follows the quest log while shown, and fills the panel on its first update.
local function OnPanelShow()
  Module:StartFollowing()
  panel:SetScript("OnUpdate", FinishShowing)
end

local function OnPanelHide()
  Module:StopFollowing()
end

-- Builds the panel the first time, hidden: a spellbook page with its close button in the
-- page's margin, the page's heading (Quest Log), a bar under it (the back button) and the list
-- or details under that.
local function CreatePanel()
  local Style = ns.Style
  local area
  -- Blizzard's close button asks this before hiding the panel: the map slides it in instead
  -- while its window is open.
  panel, area, backButton = Style:CreateDockedPage(function()
    local map = Module:GetShownMap()
    if map then
      map:ClosePanel(panel)
      return false
    end
    return true
  end, OnBackClick)
  local _
  _, headingLine = Style:AddSpellbookHeading(area, L["Quest Log"])
  backButton:SetPoint("TOPLEFT", headingLine, "BOTTOMLEFT", 0, -Style.Spellbook.HEADING_GAP)
  content = CreateFrame("Frame", nil, area)
  content:SetPoint("TOPLEFT", headingLine, "BOTTOMLEFT", 0, -Style.Spellbook.HEADING_GAP)
  content:SetPoint("BOTTOMRIGHT")
  panel:SetScript("OnShow", OnPanelShow)
  panel:SetScript("OnHide", OnPanelHide)
  -- Opens and closes with the quest log window's sounds.
  Style:AddWindowSounds(panel, "QUEST_LOG")
end

-- Returns the map the log opens beside: the map while its window is open and the log is set to
-- dock beside it, else nil (the log opens in its own window).
function Module:GetDockMap()
  return self.db.dockBesideMap and self:GetShownMap() or nil
end

-- Returns the map while its window is open, else nil.
function Module:GetShownMap()
  local map = ns.map
  if map.window and map.window:IsShown() then
    return map
  end
  return nil
end

-- Opens the quest log beside the map (map: the Map module, which docks it), closing the quest
-- log window: on questID's details when given, else on its list. Already open, it shows that
-- quest's details (or stays as it is).
function Module:OpenMapPanel(map, questID)
  if questID then
    self:SetQuestToShow(questID)
  end
  if panel and panel:IsShown() then
    -- Sliding away to close: it slides out again.
    if map:IsPanelClosing(panel) then
      map:DockPanel(panel)
    end
    if questID then
      MapPanel:ShowDetails()
      self:QueueRefresh()
    end
    return
  end
  local start = debugprofilestop()
  local isFirst = not panel
  if isFirst then
    CreatePanel()
  end
  if self.window and self.window:IsShown() then
    self.window:Hide()
  end
  view = questID and "details" or "list"
  PlacePanes()
  map:DockPanel(panel)
  ns:Debug(("Quest Log beside the map: opened in %.1f ms%s"):format(
    debugprofilestop() - start, isFirst and " (built the window)" or ""))
end

-- Opens the quest log beside the map on its list, or closes it when open. Returns whether it is
-- open now.
function Module:ToggleMapPanel(map)
  if panel and panel:IsShown() and not map:IsPanelClosing(panel) then
    -- The map slides it back in under itself before it hides.
    map:ClosePanel(panel)
    return false
  end
  self:OpenMapPanel(map)
  return true
end

-- True while the panel shows.
function MapPanel:IsShown()
  return panel ~= nil and panel:IsShown()
end

-- Closes the panel (the quest log window is opening).
function MapPanel:Close()
  if panel and panel:IsShown() then
    panel:Hide()
  end
end

-- The quest shown left the log (abandoned, handed in): the panel goes back to the list instead
-- of showing another quest's details in its place.
function MapPanel:ShowList()
  if self:IsShown() and view == "details" then
    view = "list"
    ShowView()
  end
end

-- A quest was picked: the panel turns its page to the quest's details, in the list's place.
-- Returns true when it did.
function MapPanel:ShowDetails()
  if self:IsShown() and view ~= "details" then
    C_Sound.PlaySound(ns.Style.ClickSounds.PAGE_TURN)
    view = "details"
    ShowView()
    return true
  end
  return false
end
