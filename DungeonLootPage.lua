local addonName, ns = ...

local L = ns.L
local Style = ns.Style
local Spellbook = Style.Spellbook
local GameTooltip = GameTooltip

-- One page of an instance's loot, in the spellbook style: the instance's name, its entrance card
-- (the map's location card) and each boss with its own drops, scrolling. The
-- dungeon page's right half is one; the page beside the map that a boss marker opens is another.
local LootPage = {}
ns.LootPage = LootPage

-- Bosses the map data names otherwise than the loot data (lower case): the map's name -> the
-- journal's, for the map's boss markers that open a page on their boss.
local MAP_BOSS_NAMES = {
  ["gelihast"] = "geilhast",
  ["baelog"] = "the lost dwarves",
  ["anger'rel"] = "the seven",
  ["ras frostwhisper"] = "ras frostwhisperer",
  ["vem"] = "silithid royalty",
  ["emperor vek'nilash"] = "twin emperors",
}

-- Items the game could not load (asked no more), the pages made, how many of them show, and a
-- function told of every item that arrives (the dungeon page's search), if any.
local failed = {}
local pages = {}
local shownCount = 0
local itemListener

-- Item ID -> its filter category (see GetCategory), or false when the game knows no class for it.
local categories = {}

-- Returns an item's filter category, its class and its subclass: an armor or weapon type as
-- "class:subclass", any other item as its class, "class"; nil when the game has no class for it.
-- The game's instant item data, so it works for items not loaded yet.
local function GetCategory(itemID)
  local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
  if not classID then
    return nil
  end
  if classID == Enum.ItemClass.Armor or classID == Enum.ItemClass.Weapon then
    return classID .. ":" .. subClassID, classID, subClassID
  end
  return tostring(classID), classID
end

-- True when the filter lets an item show.
local function IsItemShown(itemID)
  local key = categories[itemID]
  if key == nil then
    key = GetCategory(itemID) or false
    categories[itemID] = key
  end
  return not key or not ns.dungeons.db.lootFilter.hidden[key]
end

-- Returns the loot list's rows for one instance: its entrance card first when it has one
-- (hasCard), then each boss and the items the filter lets show.
local function BuildLootEntries(instance, hasCard)
  local entries = {}
  if hasCard then
    entries[1] = { isCard = true }
  end
  local showRares = ns.dungeons.db.showRares
  for _, boss in ipairs(instance.bosses) do
    if showRares or not boss.rare then
      entries[#entries + 1] = { boss = boss.name, portrait = boss.portrait, rare = boss.rare }
      local count, shown = 0, 0
      for itemID, chance in boss.loot:gmatch("(%d+):([%d%.]+)") do
        count = count + 1
        itemID = tonumber(itemID)
        if IsItemShown(itemID) then
          shown = shown + 1
          entries[#entries + 1] = { itemID = itemID, chance = tonumber(chance) }
        end
      end
      if count == 0 then
        entries[#entries + 1] = { note = L["No drops of its own recorded."], owner = boss.name }
      elseif shown == 0 then
        entries[#entries + 1] = { note = L["No drops match the filter."], owner = boss.name }
      end
    end
  end
  return entries
end

-- Returns the Filter menu's text: every item, or how many categories are hidden.
local function GetFilterText()
  local hidden = 0
  for _ in pairs(ns.dungeons.db.lootFilter.hidden) do
    hidden = hidden + 1
  end
  return hidden == 0 and L["All items"] or L["Filter: %d hidden"]:format(hidden)
end

-- Returns what a loot row shows, the same thing across a filter change: the card, a boss, an
-- item, or a boss's note.
local function GetRowKey(entry)
  if entry.isCard then
    return "card"
  elseif entry.boss then
    return "boss:" .. entry.boss
  elseif entry.itemID then
    return entry.itemID
  end
  return "note:" .. tostring(entry.owner)
end

-- Glides a row from distance (its old place, above it when positive) to where it is now: the
-- group jumps it back at once, then eases it home, so it ends where the list put it.
local function PlaySlide(row, distance)
  local slide = row.slide
  if not slide then
    slide = row:CreateAnimationGroup()
    slide.jump = slide:CreateAnimation("Translation")
    slide.jump:SetDuration(0)
    slide.jump:SetOrder(1)
    slide.glide = slide:CreateAnimation("Translation")
    slide.glide:SetDuration(ns.Style.Dungeons.LOOT_SLIDE_SECONDS)
    slide.glide:SetSmoothing("OUT")
    slide.glide:SetOrder(2)
    row.slide = slide
  end
  slide:Stop()
  slide.jump:SetOffset(0, distance)
  slide.glide:SetOffset(0, -distance)
  slide:Play()
end

-- Fades in a row new to the view.
local function PlayFadeIn(row)
  local fade = row.fadeIn
  if not fade then
    fade = row:CreateAnimationGroup()
    local alpha = fade:CreateAnimation("Alpha")
    alpha:SetFromAlpha(0)
    alpha:SetToAlpha(1)
    alpha:SetDuration(ns.Style.Dungeons.LOOT_SLIDE_SECONDS)
    row.fadeIn = fade
  end
  fade:Stop()
  fade:Play()
end

-- Each shown row's place before a filter change, by what it shows (GetRowKey).
local rowTops = {}

-- Notes a shown row's place before the change.
local function NoteRowTop(row, entry)
  rowTops[GetRowKey(entry)] = row:GetTop()
end

-- Moves a shown row smoothly from its place before the change, or fades it in if it was not on
-- show then.
local function AnimateRow(row, entry)
  local before, now = rowTops[GetRowKey(entry)], row:GetTop()
  if not before then
    PlayFadeIn(row)
  elseif now and before ~= now then
    PlaySlide(row, before - now)
  end
end

-- Shows a page's loot for the filter as it is now, keeping its list's place; the rows still
-- shown glide to their new places instead of jumping.
local function RefreshPage(page)
  wipe(rowTops)
  page.list:ForEachFrame(NoteRowTop)
  Style:SetListEntries(page.list, BuildLootEntries(page.instance, page.hasCard))
  page.list:ForEachFrame(AnimateRow)
end

-- Shows every page's loot again for the filter as it is now.
local function RefreshPages()
  for _, page in ipairs(pages) do
    page.filter:SetDefaultText(GetFilterText())
    if page.instance and page.area:IsVisible() then
      RefreshPage(page)
    end
  end
end

-- True while a category shows (its Filter menu box is ticked).
local function IsCategoryShown(key)
  return not ns.dungeons.db.lootFilter.hidden[key]
end

-- Hides or shows a category, and the pages' loot with it.
local function ToggleCategory(key)
  local hidden = ns.dungeons.db.lootFilter.hidden
  hidden[key] = not hidden[key] or nil
  RefreshPages()
end

-- Sorts menu entries ({ key, name }) by name.
local function ByName(a, b)
  return a.name < b.name
end

-- Builds a page's Filter menu: Show all, Hide all (every category the shown instance drops, to
-- tick back the ones wanted), then a submenu each for the armor types, the weapon types and the
-- other item classes it drops, a box per category.
local function BuildFilterMenu(page, root)
  root:CreateButton(L["Show all"], function()
    wipe(ns.dungeons.db.lootFilter.hidden)
    RefreshPages()
  end)
  if not page.instance then
    return
  end
  local armor, weapon = Enum.ItemClass.Armor, Enum.ItemClass.Weapon
  local armorTypes, weaponTypes, others, seen = {}, {}, {}, {}
  for _, boss in ipairs(page.instance.bosses) do
    for itemID in boss.loot:gmatch("(%d+):") do
      local key, classID, subClassID = GetCategory(tonumber(itemID))
      if key and not seen[key] then
        seen[key] = true
        local name
        if subClassID then
          name = C_Item.GetItemSubClassInfo(classID, subClassID)
        else
          name = C_Item.GetItemClassInfo(classID)
        end
        local list = classID == armor and armorTypes or classID == weapon and weaponTypes
          or others
        list[#list + 1] = { key = key, name = name or key }
      end
    end
  end
  root:CreateButton(L["Hide all"], function()
    local hidden = ns.dungeons.db.lootFilter.hidden
    for key in pairs(seen) do
      hidden[key] = true
    end
    RefreshPages()
  end)
  for _, group in ipairs({
    { C_Item.GetItemClassInfo(armor), armorTypes },
    { C_Item.GetItemClassInfo(weapon), weaponTypes },
    { L["Other"], others },
  }) do
    local list = group[2]
    if #list > 0 then
      table.sort(list, ByName)
      local submenu = root:CreateButton(group[1])
      for _, category in ipairs(list) do
        submenu:CreateCheckbox(category.name, IsCategoryShown, ToggleCategory, category.key)
      end
    end
  end
end

-- Draws the instance's entrance on the page's card; returns whether there is one to show (no
-- card without the Map module, no entrance for some instances). The card shows in the loot list's
-- first row, so it scrolls with the loot. A wing's page shows its own door (its name after the
-- colon).
local function ShowEntrance(page, instance)
  local card = page.card
  if not card or not card.preview:ShowDungeon(instance.id, ns.Style.Dungeons.CARD_MAP_LEVEL,
      instance.name:match(": (.+)$")) then
    return false
  end
  local mapInfo = card.preview.uiMapID and C_Map.GetMapInfo(card.preview.uiMapID)
  local location = card.preview.locationName or (mapInfo and mapInfo.name)
  card.label:SetText(location and L["Entrance: %s"]:format(location) or L["Entrance"])
  return true
end

-- Returns the loot list row of a boss named as the journal or the map data names it, or nil.
local function FindBossRow(entries, bossName)
  local name = bossName:lower()
  name = MAP_BOSS_NAMES[name] or name
  for index, entry in ipairs(entries) do
    if entry.boss and entry.boss:lower() == name then
      return index
    end
  end
  return nil
end

-- Item ID -> its type as its tooltip names it (see GetEquipTypeText), or false for none.
local equipTypes = {}

-- Returns the type an equippable item's tooltip names beside its slot, singular as the tooltip
-- writes it (Sword, Crossbow, Plate), or nil (none, or the item not loaded yet: asked again then).
local function GetEquipTypeText(itemID)
  local known = equipTypes[itemID]
  if known ~= nil then
    return known or nil
  end
  local data = C_TooltipInfo.GetItemByID(itemID)
  if not data or not data.lines then
    return nil
  end
  local text = false
  for _, line in ipairs(data.lines) do
    if line.type == Enum.TooltipDataLineType.EquipSlot then
      text = line.rightText and line.rightText ~= "" and line.rightText or false
      break
    end
  end
  equipTypes[itemID] = text
  return text or nil
end

-- How a melee weapon is held, by its slot: the words put before its type (One-Handed Axe).
local HAND_WORDS = {
  INVTYPE_WEAPON = L["One-Handed %s"],
  INVTYPE_WEAPONMAINHAND = L["One-Handed %s"],
  INVTYPE_WEAPONOFFHAND = L["One-Handed %s"],
  INVTYPE_2HWEAPON = L["Two-Handed %s"],
}

-- Returns an item's type as its row names it: an equippable item's as its tooltip writes it
-- (singular: Crossbow, Plate), a melee weapon's after how it is held (One-Handed Axe,
-- Two-Handed Sword), a recipe's after its profession (Enchanting Recipe), its slot for the
-- jewellery and trinkets the game files as generic armor (Finger, Neck, Trinket), else its
-- subclass; nil when the game has none.
local function GetItemTypeText(itemID)
  local _, itemType, itemSubType, equipLoc, _, classID, subClassID =
    C_Item.GetItemInfoInstant(itemID)
  local equipType = GetEquipTypeText(itemID)
  if equipType then
    local hand = HAND_WORDS[equipLoc]
    return hand and hand:format(equipType) or equipType
  end
  if classID == Enum.ItemClass.Recipe and itemSubType and itemType then
    return L["%s %s"]:format(itemSubType, itemType)
  end
  if classID == Enum.ItemClass.Armor and subClassID == Enum.ItemArmorSubclass.Generic
      and equipLoc and _G[equipLoc] then
    return _G[equipLoc]
  end
  return itemSubType or itemType
end

-- Writes an item's type just after its name, a step smaller and lighter than it: the name
-- keeps only its own text's width (cut short, never under the type, when the row is too narrow).
local function ShowItemType(row, itemID, hasName)
  local Look = ns.Style.Dungeons
  local text = hasName and GetItemTypeText(itemID) or ""
  if not row.itemType then
    row.itemType = row:CreateFontString(nil, "ARTWORK", Look.LOOT_TYPE_FONT)
    row.itemType:SetWordWrap(false)
    row.itemType:SetPoint("BOTTOMLEFT", row.name, "BOTTOMRIGHT", Spellbook.HEADING_GAP, 0)
  end
  row.itemType:SetTextColor(unpack(Look.LOOT_TYPE_COLOR))
  row.itemType:SetText(text)
  row.itemType:SetShown(text ~= "")
  -- The entry's left anchor stays (found by name: the points come back in no set order), raised
  -- to leave room between the name and the drop chance; its right one stays only without a type,
  -- else it would stretch the name across the row, under the type.
  local left
  for index = 1, row.name:GetNumPoints() do
    local point, relativeTo, relativePoint, x, y = row.name:GetPoint(index)
    if point:find("LEFT") then
      left = { point, relativeTo, relativePoint, x, y + Look.LOOT_LINE_GAP / 2 }
    end
  end
  if not left then
    return
  end
  row.name:ClearAllPoints()
  row.name:SetPoint(unpack(left))
  if text == "" then
    row.name:SetPoint("RIGHT")
    return
  end
  local nameLeft = Spellbook.ENTRY_TEXT_GAP * 1.5 + Spellbook.ENTRY_ICON_SIZE
  local room = row:GetWidth() - nameLeft - row.itemType:GetUnboundedStringWidth()
    - Spellbook.HEADING_GAP
  local width = row.name:GetUnboundedStringWidth()
  row.name:SetWidth(room > 0 and math.min(width, room) or width)
end

-- Shows one boss (its portrait and name, which stand on a line across the page), an item with
-- its type and drop chance, or a note; waiting holds the items still loading.
local function InitLootRow(row, entry, waiting)
  local Look = ns.Style.Dungeons
  if not row.boss then
    row.bossLine = row:CreateTexture(nil, "ARTWORK")
    row.bossLine:SetAtlas(Spellbook.DIVIDER_ATLAS)
    row.bossLine:SetHeight(Spellbook.DIVIDER_HEIGHT)
    row.bossLine:SetPoint("BOTTOMLEFT", 0, Spellbook.HEADING_GAP)
    row.bossLine:SetPoint("RIGHT")
    row.portrait = row:CreateTexture(nil, "ARTWORK")
    row.portrait:SetSize(Look.BOSS_PORTRAIT_SIZE[1], Look.BOSS_PORTRAIT_SIZE[2])
    -- Stands on the line's stroke, which runs through the middle of its art.
    row.portrait:SetPoint("BOTTOMLEFT", row.bossLine, "TOPLEFT", Spellbook.ENTRY_TEXT_GAP,
      Look.BOSS_PORTRAIT_RAISE - Spellbook.DIVIDER_HEIGHT / 2)
    row.boss = Style:CreateSpellbookText(row, Spellbook.FONT_NAME)
    row.boss:SetPoint("BOTTOMLEFT", row.bossLine, "TOPLEFT", Spellbook.ENTRY_TEXT_GAP
      + Look.BOSS_PORTRAIT_SIZE[1], Look.BOSS_NAME_RAISE)
    row.boss:SetWordWrap(false)
    row.rare = Style:CreateSpellbookText(row, Spellbook.FONT_DETAIL)
    row.rare:SetPoint("BOTTOMLEFT", row.boss, "BOTTOMRIGHT", Spellbook.HEADING_GAP, 0)
    row.rare:SetText(L["(Rare)"])
    row.note = Style:CreateSpellbookText(row, Spellbook.FONT_DETAIL)
    row.note:SetPoint("LEFT", Spellbook.ENTRY_TEXT_GAP / 2, 0)
  end
  local itemID = entry.itemID
  row.itemID = itemID
  row.boss:SetShown(entry.boss ~= nil)
  row.bossLine:SetShown(entry.boss ~= nil)
  row.portrait:SetShown(entry.boss ~= nil)
  row.rare:SetShown(entry.rare == true)
  if entry.boss then
    -- The Adventure Guide's own portrait, or its question mark for a boss it has none of.
    row.portrait:SetTexture(entry.portrait or Look.BOSS_PORTRAIT_DEFAULT)
  end
  row.note:SetShown(entry.note ~= nil)
  row.boss:SetText(entry.boss or "")
  row.note:SetText(entry.note or "")
  if not itemID then
    if row.icon then
      row.icon:Hide()
      row.iconFrame:Hide()
      row.name:Hide()
      row.detail:Hide()
      row.itemType:Hide()
      row:SetAlpha(1)
    end
    return
  end
  local name = C_Item.GetItemNameByID(itemID)
  if not name and not failed[itemID] then
    waiting[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
  local chance = ""
  if ns.dungeons.db.showDropChance then
    chance = entry.chance > 0 and L["%s%% drop chance"]:format(entry.chance)
      or L["Drop chance unknown"]
  end
  Style:SetSpellbookEntry(row, C_Item.GetItemIconByID(itemID),
    name or (failed[itemID] and L["Unknown item"]) or L["Loading..."], chance, true)
  row.icon:Show()
  row.iconFrame:Show()
  row.name:Show()
  row.detail:Show()
  -- Loot reads a step smaller than the spellbook's entries; set once per row, the ink again after
  -- (a font object brings its own colour; the name's is set below).
  if not row.hasLootFonts then
    row.hasLootFonts = true
    row.name:SetFontObject(Look.LOOT_ITEM_FONT)
    row.name:SetShadowOffset(unpack(Look.LOOT_NAME_SHADOW_OFFSET))
    row.name:SetShadowColor(unpack(Look.LOOT_NAME_SHADOW_COLOR))
    row.detail:SetFontObject(Look.LOOT_FONT_DETAIL)
    Style:ApplySpellbookTextColor(row.detail)
    -- Lowered as the name is raised (ShowItemType), so the two lines sit further apart.
    row.detail:ClearAllPoints()
    row.detail:SetPoint("TOPLEFT", row.icon, "RIGHT", Spellbook.ENTRY_TEXT_GAP,
      -(Spellbook.ENTRY_LINE_GAP + Look.LOOT_LINE_GAP) / 2 - Spellbook.ENTRY_TEXT_DROP)
    row.detail:SetPoint("RIGHT")
  end
  -- Quality colours are made for dark panels: the plain grades keep the book's ink.
  local quality = C_Item.GetItemQualityByID(itemID)
  if quality and quality >= Enum.ItemQuality.Uncommon then
    -- Its fourth return is the quality's name, not an alpha.
    local r, g, b = C_Item.GetItemQualityColor(quality)
    local shade = Look.LOOT_QUALITY_SHADE
    row.name:SetTextColor(r * shade, g * shade, b * shade)
  else
    Style:ApplySpellbookTextColor(row.name)
  end
  ShowItemType(row, itemID, name ~= nil)
end

-- Shows an item's tooltip beside the row, on its left.
local function OnLootEnter(row)
  if row.itemID then
    GameTooltip:SetOwner(row, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOPRIGHT", row, "TOPLEFT")
    GameTooltip:SetItemByID(row.itemID)
    GameTooltip:Show()
  end
end

-- Hides the item's tooltip.
local function OnLootLeave(row)
  if GameTooltip:IsOwned(row) then
    GameTooltip:Hide()
  end
end

-- Links or previews an item on a modified click (shift to link it in chat, ctrl to try it on).
local function OnLootClick(row)
  if row.itemID then
    local _, link = C_Item.GetItemInfo(row.itemID)
    if link then
      HandleModifiedItemClick(link)
    end
  end
end

-- The pulse ran its course: its entry pulses no more.
local function OnPulseFinished(animation)
  local row = animation:GetParent():GetParent()
  if row.pulseEntry then
    row.pulseEntry.isPulsing = nil
    row.pulseEntry = nil
  end
  row.pulse:SetAlpha(0)
end

-- Gives a row its pulse: the selected row's glow, brightening and fading a few times.
local function CreatePulse(row)
  local Look = ns.Style.Dungeons
  local pulse = row:CreateTexture(nil, "BACKGROUND", nil, 3)
  pulse:SetAtlas(Style.Atlases.ROW_SELECTED)
  pulse:SetBlendMode("ADD")
  pulse:SetAllPoints()
  pulse:SetAlpha(0)
  local animation = pulse:CreateAnimationGroup()
  for beat = 1, Look.PULSE_COUNT do
    local rise = animation:CreateAnimation("Alpha")
    rise:SetFromAlpha(0)
    rise:SetToAlpha(Look.PULSE_ALPHA)
    rise:SetDuration(Look.PULSE_SECONDS)
    rise:SetSmoothing("IN_OUT")
    rise:SetOrder(beat * 2 - 1)
    local fall = animation:CreateAnimation("Alpha")
    fall:SetFromAlpha(Look.PULSE_ALPHA)
    fall:SetToAlpha(0)
    fall:SetDuration(Look.PULSE_SECONDS)
    fall:SetSmoothing("IN_OUT")
    fall:SetOrder(beat * 2)
  end
  animation:SetScript("OnFinished", OnPulseFinished)
  row.pulse, row.pulseAnimation = pulse, animation
end

-- Plays the row's pulse while its entry is marked to pulse, and stops it for any other entry
-- (rows are reused as the list scrolls).
local function UpdatePulse(row, entry)
  if entry.isPulsing then
    if row.pulseEntry ~= entry then
      row.pulseEntry = entry
      row.pulseAnimation:Stop()
      row.pulseAnimation:Play()
    end
  elseif row.pulseEntry then
    row.pulseEntry = nil
    row.pulseAnimation:Stop()
    row.pulse:SetAlpha(0)
  end
end

-- Shows one entry in a page's loot list, setting up the row's mouse handling the first time.
local function InitLootButton(page, row, entry)
  if not row.isSetUp then
    row.isSetUp = true
    row:SetScript("OnEnter", OnLootEnter)
    row:SetScript("OnLeave", OnLootLeave)
    row:SetScript("OnClick", OnLootClick)
    Style:SetUpRowHighlight(row)
    CreatePulse(row)
  end
  InitLootRow(row, entry, page.waiting)
  UpdatePulse(row, entry)
  -- The card sits in the row holding its entry, and leaves a row given another entry.
  local card = page.card
  if entry.isCard then
    card:SetParent(row)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT")
    card:SetPoint("TOPRIGHT")
    card:Show()
  elseif card and card:GetParent() == row then
    card:Hide()
  end
  -- Only items react to the pointer; a row turned header drops a hover it had as an item.
  row:EnableMouse(entry.itemID ~= nil)
  if not entry.itemID then
    row.hoverHighlight:Hide()
  end
  Style:SetRowSelected(row, false)
end

-- Redraws a page's loot rows on show, once the game has sent the items they wait for.
local function Redraw(page)
  page.isRedrawQueued = false
  page.list:ForEachFrame(page.initRow)
end

-- An item's data arrived (or the game could not load it): redraws next frame each page that was
-- waiting for it, and tells the listener.
local function OnItemDataLoaded(_, _, itemID, success)
  if itemListener then
    itemListener(itemID, success)
  end
  for _, page in ipairs(pages) do
    if page.waiting[itemID] then
      page.waiting[itemID] = nil
      if not success and not failed[itemID] then
        failed[itemID] = true
        ns:Debug("Dungeons: the game could not load item", itemID)
      end
      if not page.isRedrawQueued then
        page.isRedrawQueued = true
        C_Timer.After(0, page.redraw)
      end
    end
  end
end

-- Follows item data while any page (or other frame following it) shows (the event
-- C_Item.RequestLoadItemDataByID answers with), and stops when none does.
local function OnPageShown()
  shownCount = shownCount + 1
  if shownCount == 1 then
    ns.dungeons:RegisterEvent("ITEM_DATA_LOAD_RESULT", OnItemDataLoaded)
  end
end

local function StopFollowingItems()
  shownCount = shownCount - 1
  if shownCount == 0 then
    ns.dungeons:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
  end
end

local function OnPageHidden(area)
  -- Hidden until the page is filled again, so the menu is built then (CLAUDE.md section 9).
  area.lootPage.filter:Hide()
  StopFollowingItems()
end

-- Follows item data while frame shows too, for the item listener (an instance list's search).
function LootPage:FollowItemsWhileShown(frame)
  frame:HookScript("OnShow", OnPageShown)
  frame:HookScript("OnHide", StopFollowingItems)
  if frame:IsVisible() then
    OnPageShown()
  end
end

-- Applies the loot filter again (after a profile change).
function LootPage:ApplyFilter()
  RefreshPages()
end

-- Sets the function told of every item that arrives (itemID, success) while a page shows.
function LootPage:SetItemListener(listener)
  itemListener = listener
end

-- Builds a loot page in area (a spellbook page's writing area): its heading (the instance's
-- name), entrance card and scrolling list. Returns the page.
function LootPage:Create(area)
  local Look = ns.Style.Dungeons
  local page = setmetatable({ area = area, waiting = {}, isRedrawQueued = false },
    { __index = LootPage })
  page.redraw = function()
    Redraw(page)
  end
  page.initRow = function(row, entry)
    InitLootRow(row, entry, page.waiting)
  end
  local line
  page.heading, line = Style:AddSpellbookHeading(area, "")
  -- The Filter menu by the heading, on the page's corner (the heading's line hangs from its
  -- title, so anchoring the menu to that line would make a loop).
  page.filter = Style:CreateDropdown(area, Look.LOOT_FILTER_WIDTH)
  page.filter:SetPoint("TOPRIGHT")
  page.filter:SetSelectionText(GetFilterText)
  page.filter:SetDefaultText(GetFilterText())
  page.filter:SetupMenu(function(_, root)
    BuildFilterMenu(page, root)
  end)
  page.filter:Hide()
  page.heading:SetPoint("RIGHT", page.filter, "LEFT", -Spellbook.HEADING_GAP, 0)
  area.lootPage = page
  -- The entrance card: the map's location card.
  page.card = ns.map:CreateLocationCard(area)
  page.card:SetHeight(Look.CARD_HEIGHT)
  local list, view = Style:CreateScrollList(area, Spellbook.ENTRY_HEIGHT)
  list:SetPoint("TOPLEFT", line, "BOTTOMLEFT", 0, -Spellbook.HEADING_GAP)
  list:SetPoint("BOTTOMRIGHT", -Style.Layout.SCROLLBAR_GAP + Spellbook.SCROLLBAR_SHIFT, 0)
  view:SetElementInitializer("Button", function(row, entry)
    InitLootButton(page, row, entry)
  end)
  -- The card's row fits the card and a gap under it; a boss's row is taller than an item's, to
  -- fit its portrait.
  view:SetElementExtentCalculator(function(_, entry)
    if entry.isCard then
      return Look.CARD_HEIGHT + Spellbook.HEADING_GAP
    end
    return entry.boss and Look.BOSS_ROW_HEIGHT or Spellbook.ENTRY_HEIGHT
  end)
  page.list = list
  area:HookScript("OnShow", OnPageShown)
  area:HookScript("OnHide", OnPageHidden)
  if area:IsVisible() then
    OnPageShown()
  end
  pages[#pages + 1] = page
  return page
end

-- Returns the loot list row of an item, or nil.
local function FindItemRow(entries, itemID)
  for index, entry in ipairs(entries) do
    if entry.itemID == itemID then
      return index
    end
  end
  return nil
end

-- Shows an instance's entrance, bosses and their loot. Given an item (itemID) the list scrolls to
-- it, centred, else given a boss (bossName, as the journal or the map data names it) to its
-- header, and that row pulses softly; with neither, or neither found, the list starts at the top.
function LootPage:ShowInstance(instance, bossName, itemID)
  wipe(self.waiting)
  self.heading:SetText(instance.name)
  self.instance, self.hasCard = instance, ShowEntrance(self, instance)
  self.filter:Show()
  local entries = BuildLootEntries(instance, self.hasCard)
  local row = itemID and FindItemRow(entries, itemID)
  local alignment = ScrollBoxConstants.AlignCenter
  if not row and bossName then
    row = FindBossRow(entries, bossName)
    alignment = ScrollBoxConstants.AlignBegin
  end
  if row then
    entries[row].isPulsing = true
  end
  Style:SetListEntries(self.list, entries)
  if row then
    self.list:ScrollToElementDataIndex(row, alignment, 0, true)
  else
    if bossName or itemID then
      ns:Debug(("Dungeons: %s not found in %s"):format(
        tostring(bossName or itemID), instance.name))
    end
    self.list:ScrollToBegin()
  end
end

-- Shows the page's instance again after the page was hidden (another tab was up): hiding took
-- the Filter menu away and stopped following item data, so the menu comes back and the rows are
-- made again, for the filter as it is now, keeping the list's place.
function LootPage:ShowAgain()
  if self.instance then
    self.filter:Show()
    Style:SetListEntries(self.list, BuildLootEntries(self.instance, self.hasCard))
  end
end

-- Returns the instance (an ns.BOSS_LOOT entry) whose map table ID is instanceID, and its index:
-- of an instance split into wings sharing that ID (Scarlet Monastery), the wing with bossName
-- (as the journal or the map data names it), else the first.
function LootPage:FindInstance(instanceID, bossName)
  local name = bossName and bossName:lower()
  name = name and MAP_BOSS_NAMES[name] or name
  local first, firstIndex
  for index, instance in ipairs(ns.BOSS_LOOT) do
    if instance.id == instanceID then
      if not name then
        return instance, index
      end
      for _, boss in ipairs(instance.bosses) do
        if boss.name:lower() == name then
          return instance, index
        end
      end
      if not first then
        first, firstIndex = instance, index
      end
    end
  end
  return first, firstIndex
end
