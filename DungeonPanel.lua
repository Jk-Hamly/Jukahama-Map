local addonName, ns = ...

local L = ns.L
local Module = ns.dungeons

-- The dungeons and raids beside the map (the map's dungeons button opens it), on one spellbook
-- page like the quest log beside the map: the list of every dungeon and raid under its search
-- (ns.InstanceList, as on the journal's dungeon page), and an instance's loot page
-- (ns.LootPage) in its place when one is clicked or a search's suggestion picked, at the boss or
-- item it leads to, with a back button to the list. The map docks it (the map's DockPanel),
-- closing whatever was docked there before (the quest log, a boss's loot), and it closes with the
-- map. The map's boss markers open it at their boss's loot (ShowBoss). An instance's pages are
-- chosen by side tabs that slide out of the book's right edge as it
-- opens: its gear (the loot page, chosen at first) and its quests (ns.QuestsPage).
local panel, listArea, lootArea, questsArea, backButton, instanceList, lootPage
-- The Map module that docks the panel (it slides the panel back in as it closes).
local dockMap

-- Closes the panel, sliding it back in under the map.
local function ClosePanel()
  if dockMap and dockMap.ClosePanel then
    dockMap:ClosePanel(panel)
  else
    panel:Hide()
  end
end
-- Which view shows ("list" or "loot"), and the instance chosen (its index in ns.BOSS_LOOT), with
-- the boss and item to start its loot at.
local view = "list"
local selected, selectedBoss, selectedItem

-- The side tabs, top to bottom: a key of Look.SIDE_TAB_FILES and its name.
local TABS = { { key = "gear", label = L["Gear"] }, { key = "quests", label = L["Quests"] } }
-- The tab buttons, in TABS' order; the chosen tab's key; the frame that hides them left of the
-- page's seam (and runs their glide); and whether they are out of the book.
local tabButtons = {}
local selectedTab = "gear"
local tabClip
local isTabsOut = false

-- Returns how far out of the seam a tab goes: none while the tabs are in the book, the chosen
-- tab further than the other.
local function GetTabGoal(tab)
  if not isTabsOut then
    return 0
  end
  local Look = ns.Style.Dungeons
  return tab.key == selectedTab and Look.SIDE_TAB_SELECTED_OUT or Look.SIDE_TAB_OUT
end

-- Places a tab standing its offset out of the seam (its rest hidden in the book).
local function PlaceTab(tab, index)
  local Look = ns.Style.Dungeons
  tab:SetPoint("TOPLEFT", tabClip, "TOPLEFT", tab.offset - Look.SIDE_TAB_SIZE[1],
    -(Look.SIDE_TAB_TOP + (index - 1) * (Look.SIDE_TAB_SIZE[2] + Look.SIDE_TAB_GAP)))
end

-- Glides each tab a frame's worth towards where it goes, easing in as it nears it; stops once all
-- are there, hiding them when back in the book.
local function OnTabGlideUpdate(_, elapsed)
  local Look = ns.Style.Dungeons
  local share = math.min(1, elapsed * Look.SIDE_TAB_SPEED)
  local isMoving = false
  for index, tab in ipairs(tabButtons) do
    local goal = GetTabGoal(tab)
    local offset = tab.offset + (goal - tab.offset) * share
    if math.abs(goal - offset) < Look.SIDE_TAB_SNAP then
      offset = goal
    else
      isMoving = true
    end
    tab.offset = offset
    PlaceTab(tab, index)
  end
  if not isMoving then
    tabClip:SetScript("OnUpdate", nil)
    for _, tab in ipairs(tabButtons) do
      tab:SetShown(isTabsOut)
    end
    -- Back in the book after the page closed (OnPanelHide): the page holds them again.
    if tabClip:GetParent() ~= panel then
      tabClip:SetParent(panel)
    end
  end
end

-- Slides the tabs out of the book's seam (isOut) or back in, and moves the chosen one out further.
local function GlideTabs(isOut)
  isTabsOut = isOut
  if isOut and tabClip:GetParent() ~= panel then
    -- Shown again while still sliding in from the last closing.
    tabClip:SetParent(panel)
  end
  if isOut then
    for _, tab in ipairs(tabButtons) do
      tab:Show()
    end
  end
  tabClip:SetScript("OnUpdate", OnTabGlideUpdate)
end

-- The page closed while the map stays open (another page docked in its place): the tabs slide
-- back into the seam where it was, held by the map until they are in; closed by sliding under the
-- map, they went in with it. Closing with
-- the map leaves them as they are, for the next opening.
local function OnPanelHide()
  -- The map's frame holding docked panels, which starts at the map window's right edge.
  local map = panel:GetParent()
  if not isTabsOut or not map:IsVisible() then
    return
  end
  -- Slid back in under the map before hiding: the tabs went in with it.
  if (panel:GetRight() or 0) <= (map:GetLeft() or 0) then
    isTabsOut = false
    for _, tab in ipairs(tabButtons) do
      tab.offset = 0
      tab:Hide()
    end
    return
  end
  tabClip:SetParent(map)
  tabClip:SetFrameLevel(panel:GetFrameLevel() + 1)
  GlideTabs(false)
end

-- Shows the list, or an instance's page for the chosen tab with the back button, and slides the
-- tabs out with an instance's pages.
local function ShowView()
  local isLoot = view == "loot"
  listArea:SetShown(not isLoot)
  lootArea:SetShown(isLoot and selectedTab == "gear")
  questsArea:SetShown(isLoot and selectedTab == "quests")
  backButton:SetShown(isLoot)
  GlideTabs(isLoot)
end

-- A side tab was clicked: turns to its page, pulling it out of the book.
local function OnTabClick(tab)
  if tab.key == selectedTab then
    return
  end
  C_Sound.PlaySound(ns.Style.ClickSounds.PAGE_TURN)
  selectedTab = tab.key
  ShowView()
  if selectedTab == "gear" then
    lootPage:ShowAgain()
  end
end

-- Names a side tab in a tooltip.
local function OnTabEnter(tab)
  GameTooltip:SetOwner(tab, "ANCHOR_RIGHT")
  GameTooltip:SetText(tab.label)
  GameTooltip:Show()
end

-- Hides a side tab's tooltip.
local function OnTabLeave(tab)
  if GameTooltip:IsOwned(tab) then
    GameTooltip:Hide()
  end
end

-- Creates the side tabs, hidden inside the book, with a hover light in their own shape, on a frame
-- that shows only what is right of the page's seam, above the page, so they come out of it.
local function CreateTabs()
  local Look = ns.Style.Dungeons
  tabClip = CreateFrame("Frame", nil, panel)
  tabClip:SetClipsChildren(true)
  tabClip:SetPoint("TOPLEFT", panel, "TOPRIGHT", -Look.SIDE_TAB_SEAM_INSET, 0)
  tabClip:SetPoint("BOTTOMLEFT", panel, "BOTTOMRIGHT", -Look.SIDE_TAB_SEAM_INSET, 0)
  tabClip:SetWidth(Look.SIDE_TAB_SELECTED_OUT)
  for index, info in ipairs(TABS) do
    local tab = CreateFrame("Button", nil, tabClip)
    tab:SetSize(Look.SIDE_TAB_SIZE[1], Look.SIDE_TAB_SIZE[2])
    tab.key, tab.label = info.key, info.label
    local file = Look.SIDE_TAB_FILES[info.key]
    local art = tab:CreateTexture(nil, "ARTWORK")
    art:SetAllPoints()
    art:SetTexture(file)
    art:SetTexCoord(unpack(Look.SIDE_TAB_TEXCOORD))
    tab:SetHighlightTexture(file, "ADD")
    local highlight = tab:GetHighlightTexture()
    highlight:SetTexCoord(unpack(Look.SIDE_TAB_TEXCOORD))
    highlight:SetAlpha(Look.SIDE_TAB_HIGHLIGHT_ALPHA)
    tab:SetScript("OnClick", OnTabClick)
    tab:SetScript("OnEnter", OnTabEnter)
    tab:SetScript("OnLeave", OnTabLeave)
    tab:Hide()
    tab.offset = 0
    PlaceTab(tab, index)
    tabButtons[index] = tab
  end
end

-- Turns the page to an instance's loot, at the boss or item given.
local function OnPick(_, index, bossName, itemID)
  C_Sound.PlaySound(ns.Style.ClickSounds.PAGE_TURN)
  selected, selectedBoss, selectedItem = index, bossName, itemID
  -- A row clicked with suggestions open: they would wait under the loot page until Back.
  instanceList:CloseSuggestions()
  view, selectedTab = "loot", "gear"
  ShowView()
  lootPage:ShowInstance(ns.BOSS_LOOT[selected], bossName, itemID)
end

-- Back to the list, turning the page.
local function OnBackClick()
  C_Sound.PlaySound(ns.Style.ClickSounds.PAGE_TURN)
  view = "list"
  ShowView()
end

-- Fills the panel on its first update after showing: still before that frame is drawn, but
-- outside the click that opened it.
local function FinishShowing()
  panel:SetScript("OnUpdate", nil)
  local start = debugprofilestop()
  instanceList:Refresh()
  if view == "loot" then
    lootPage:ShowInstance(ns.BOSS_LOOT[selected], selectedBoss, selectedItem)
    -- Out of the book again, if closing the page slid them in.
    GlideTabs(true)
  end
  ns:Debug(("Dungeons beside the map: finished opening on its first update in %.1f ms")
    :format(debugprofilestop() - start))
end

-- Builds the panel the first time, hidden: a spellbook page with its close button in the page's
-- margin, holding the list and, in its place, the loot page under a bar with the back button.
local function CreatePanel()
  local Style = ns.Style
  local area
  -- Blizzard's close button asks this before hiding the panel: the map slides it in instead.
  panel, area, backButton = Style:CreateDockedPage(function()
    ClosePanel()
    return false
  end, OnBackClick)
  backButton:SetPoint("TOPLEFT")
  listArea = CreateFrame("Frame", nil, area)
  listArea:SetAllPoints()
  instanceList = ns.InstanceList:Create(listArea, OnPick)
  lootArea = CreateFrame("Frame", nil, area)
  lootArea:SetPoint("TOPLEFT", 0, -Style.DockedPage.BAR_HEIGHT)
  lootArea:SetPoint("BOTTOMRIGHT")
  -- Hidden before the loot page follows its showing, so the list view starts with no count.
  lootArea:Hide()
  lootPage = ns.LootPage:Create(lootArea)
  -- An instance's quests: its attunement and quests, with how far the player is in each.
  questsArea = CreateFrame("Frame", nil, area)
  questsArea:SetPoint("TOPLEFT", 0, -Style.DockedPage.BAR_HEIGHT)
  questsArea:SetPoint("BOTTOMRIGHT")
  questsArea:Hide()
  ns.QuestsPage:Create(questsArea, function()
    return ns.BOSS_LOOT[selected]
  end)
  CreateTabs()
  ShowView()
  panel:SetScript("OnHide", function()
    instanceList:CloseSuggestions()
    OnPanelHide()
  end)
  -- Opens and closes with the journal window's sounds.
  Style:AddWindowSounds(panel, "CHARACTER")
end

-- True while the panel shows beside map and is not sliding away to close.
local function IsOpen(map)
  return panel ~= nil and panel:IsShown() and not map:IsPanelClosing(panel)
end

-- Builds the panel on first use and docks it beside the map, to be filled on its next update;
-- returns whether this built it.
local function OpenPanel(map)
  dockMap = map
  local isFirst = not panel
  if isFirst then
    CreatePanel()
  end
  -- Sliding away to close, it slides out again.
  if not IsOpen(map) then
    map:DockPanel(panel)
  end
  panel:SetScript("OnUpdate", FinishShowing)
  return isFirst
end

-- Opens the dungeons and raids beside the map at an instance's loot from one boss on (the map's
-- boss markers); the same boss again closes it. instanceID is the instance's map table ID,
-- bossName as the journal or the map data names the boss. Returns false when the journal has no
-- such instance.
function Module:ShowBoss(map, instanceID, bossName)
  local start = debugprofilestop()
  local _, index = ns.LootPage:FindInstance(instanceID, bossName)
  if not index then
    ns:Debug(("Dungeons beside the map: no instance %d"):format(instanceID))
    return false
  end
  if IsOpen(map) and view == "loot" and selected == index
    and selectedBoss == bossName then
    ClosePanel()
    return true
  end
  local isFirst = OpenPanel(map)
  selected, selectedBoss, selectedItem = index, bossName, nil
  view, selectedTab = "loot", "gear"
  ShowView()
  ns:Debug(("Dungeons beside the map: opened in %.1f ms%s"):format(
    debugprofilestop() - start, isFirst and " (built the window)" or ""))
  return true
end

-- Opens the dungeons and raids beside the map (map: the Map module, which docks it), as it was
-- left, or closes it when open. Returns whether it is open now.
function Module:ToggleMapPanel(map)
  if IsOpen(map) then
    ClosePanel()
    return false
  end
  local start = debugprofilestop()
  local isFirst = OpenPanel(map)
  ns:Debug(("Dungeons beside the map: opened in %.1f ms%s"):format(
    debugprofilestop() - start, isFirst and " (built the window)" or ""))
  return true
end
