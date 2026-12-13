-- Checks the quests page's marker lookup (DungeonQuestsPage.lua) outside the game: a quest's
-- spot is Questie's icon for it first (the nearest to the data's spot), else a marker named
-- after it, else none. Run from C:\Projects\Addons with Lua 5.1.

local function Check(condition, message)
  if not condition then
    error("FAIL: " .. message, 2)
  end
end

C_QuestLog = { GetTitleForQuestID = function() return nil end }
local icons, named = {}, {}
local ns = {
  L = setmetatable({}, { __index = function(_, key) return key end }),
  Pins = {
    ForEachIcon = function(_, fn)
      for _, icon in ipairs(icons) do
        fn(icon, icon.x, icon.y)
      end
    end,
    AddSearchMarkers = function(_, add)
      for _, marker in ipairs(named) do
        add(marker.name, "Addon", marker.x, marker.y)
      end
    end,
  },
  RareScanner = { AddSearchMarkers = function() end },
  Gather = { AddSearchMarkers = function() end },
  QuestieTooltips = { IsQuestIcon = function(_, icon, questID) return icon.quest == questID end },
}
assert(loadfile("Jukahama_Map/DungeonQuestsPage.lua"))("Jukahama_Map", ns)
local Page = ns.QuestsPage
local quest = { ids = { 7, 8 }, title = "The Lost Tablets" }

Check(Page:FindMarker(quest) == nil, "a marker was found with none on the map")
named[1] = { name = "the lost tablets of Will", x = 5, y = 6 }
named[2] = { name = "Lost Dog", x = 1, y = 1 }
local x, y = Page:FindMarker(quest)
Check(x == 5 and y == 6, "the marker named after the quest was not found")
icons[1] = { quest = 8, x = 100, y = 100 }
icons[2] = { quest = 7, x = 10, y = 10 }
icons[3] = { quest = 99, x = 11, y = 11 }
x, y = Page:FindMarker(quest, 12, 12)
Check(x == 10 and y == 10, "Questie's icon nearest the data's spot did not win")
x, y = Page:FindMarker(quest, 90, 90)
Check(x == 100 and y == 100, "the quest's second ID's icon was not considered")

-- A quest's rewards in one line: experience, money, what it gives, what it lets the player pick;
-- an item the game has not loaded yet is asked for and left out.
local asked = {}
C_Item = {
  GetItemNameByID = function(itemID) return itemID ~= 3 and "Item " .. itemID or nil end,
  GetItemQualityByID = function() return 2 end,
  RequestLoadItemDataByID = function(itemID) asked[itemID] = true end,
}
ITEM_QUALITY_COLORS = { [2] = { hex = "<g>" } }
BreakUpLargeNumbers = function(number) return tostring(number) end
GetCoinTextureString = function(copper) return copper .. "c" end
Check(Page:GetRewardText({}) == nil, "a quest with no rewards has a rewards line")
local text = Page:GetRewardText({ xp = 3300, money = 1800, items = { 1 }, choice = { 2, 3 } })
Check(text == "3300 XP  1800c  <g>Item 1|r  one of: <g>Item 2|r", "the rewards line is " .. text)
Check(asked[3], "an item with no name yet was not asked for")

-- Where it starts: its giver's place, "inside" for one given in the instance, none when the
-- data's spot is who takes it.
ns.Data = {
  GetWorldAtlasPosition = function() return 1, 2 end,
  GetAreaAt = function() return 40, "map" end,
  GetAreaName = function() return "Silverpine Forest, The Sepulcher" end,
}
Check(Page:GetStartText({ at = { 0, 1, 2 } }) == "Silverpine Forest, The Sepulcher",
  "a quest's start is not its giver's place")
Check(Page:GetStartText({ start = "inside" }) == "Inside the instance", "no start for one given inside")
Check(Page:GetStartText({ at = { 0, 1, 2 }, start = "ender" }) == nil,
  "the place a quest is handed in is shown as its start")
Check(Page:GetStartText({}) == nil, "a start is shown for a quest with no spot")

print("DungeonQuestsPage test: all checks passed")
