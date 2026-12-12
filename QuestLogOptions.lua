local addonName, ns = ...

local L = ns.L
local Module = ns.questLog

-- Registers the quest log's page with the core options window.
function Module:RegisterOptionsPage()
  local Options = ns.Options

  -- Builds the page the first time it is shown.
  local function BuildPage(panel)
    local layout = Options:CreateLayout(panel)
    Options:AddHeading(layout, L["Quest Log"], "HEADING")
    Options:AddDescription(layout, L["Your quests grouped by zone, with a map of where each one "
      .. "takes you. It opens with the quest log key."])
    Options:AddHeading(layout, L["Opening"], "HEADER")
    Options:AddCheckbox(layout, L["Show only my zone's quests as it opens"], function()
      return self.db.collapseToZone
    end, function(checkbox)
      self.db.collapseToZone = checkbox:GetChecked()
    end, L["As the quest log opens, and as you enter a new zone with it open, every zone folds "
      .. "but the one you are in. Off, the zones stay as you left them."])
    Options:AddCheckbox(layout, L["Open beside the map while the map is open"], function()
      return self.db.dockBesideMap
    end, function(checkbox)
      self.db.dockBesideMap = checkbox:GetChecked()
    end, L["With the map open, the quest log key and the quest tracker open the log on a page "
      .. "beside the map. Off, they open its own window; the map's quest log button still "
      .. "opens it beside the map."])
    Options:AddHeading(layout, L["Position"], "HEADER")
    Options:AddButton(layout, L["Reset window position"], function()
      self:ResetLayout()
    end, L["Puts the window back in the middle of the screen at its first size."])
  end

  Options:RegisterPage(self.name, L["Quest Log"], BuildPage,
    ns.Style.Options.NAV_ICONS.questLog)
end
