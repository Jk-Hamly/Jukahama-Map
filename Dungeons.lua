local addonName, ns = ...

-- The dungeons and raids, beside the map (its dungeons button, a boss marker inside an
-- instance): every dungeon and raid in a list with a search (DungeonList.lua), and the one picked
-- on a loot page (DungeonLootPage.lua, its bosses' drops from DungeonLoot.lua) with a side tab
-- for its quests (DungeonQuestsPage.lua, from DungeonQuests.lua). The panel itself is
-- DungeonPanel.lua.
local Module = ns:RegisterPart("Dungeons", {
  defaults = {
    -- The loot pages' item filter: the categories hidden (an armor or weapon type as
    -- "class:subclass", any other item class as "class") -> true. Set from the pages' Filter menu.
    lootFilter = {
      hidden = {},
    },
    -- The loot pages list rare mobs (no encounter of their own) among an instance's bosses.
    showRares = true,
    -- Each item's row says how often it drops.
    showDropChance = true,
  },
})
ns.dungeons = Module
local L = ns.L

-- Registers this part's settings page: what the loot pages show.
function Module:OnInitialize()
  local Options = ns.Options
  -- Returns a checkbox's value and onClick for one setting; the loot pages on show follow.
  local function Get(key)
    return function()
      return self.db[key]
    end
  end
  local function Set(key)
    return function(checkbox)
      self.db[key] = checkbox:GetChecked()
      ns.LootPage:ApplyFilter()
    end
  end
  Options:RegisterPage(self.name, L["Dungeons and Raids"], function(panel)
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Dungeons and Raids"], "HEADING")
    Options:AddDescription(layout, L["Every dungeon and raid with its bosses, their drops and "
      .. "its quests, beside the map: the map's dungeons button opens the list, a boss marker "
      .. "inside an instance opens that boss's drops."])
    Options:AddHeading(layout, L["Loot"], "HEADER")
    Options:AddCheckbox(layout, L["Show rare mobs"], Get("showRares"), Set("showRares"),
      L["Lists an instance's rare mobs and their drops among its bosses."])
    Options:AddCheckbox(layout, L["Show drop chances"], Get("showDropChance"),
      Set("showDropChance"), L["Each item's row says how often it drops, where that is known."])
    Options:AddButton(layout, L["Show every kind of item"], function()
      wipe(self.db.lootFilter.hidden)
      ns.LootPage:ApplyFilter()
    end, L["Clears the loot pages' Filter menu, so armor, weapons and every other kind of "
      .. "item show again."])
  end, ns.Style.Options.NAV_ICONS.dungeons)
end

-- Re-applies the settings after the profile changed: the loot filter.
function Module:OnProfileChanged()
  ns.LootPage:ApplyFilter()
end
