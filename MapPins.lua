local addonName, ns = ...

local debugprofilestop = debugprofilestop
local floor, max, min = math.floor, math.max, math.min
local next, pairs = next, pairs

-- Shows other addons' world map icons on this map. Nearly every addon that puts icons on
-- Blizzard's map (Questie, RXPGuides, HandyNotes and its plugins, GatherMate2, TomTom and many
-- niche ones) does so through the HereBeDragons-Pins library, which keeps each icon's world
-- position. Each addon may load the shared copy (LibStub) or embed a private, changed copy, as
-- Questie does. Every copy registers a data provider on Blizzard's map, and that provider is
-- handed every icon added with its world position (HandlePin) and every icon removed. This map
-- hooks those providers, so it finds every copy without knowing any addon. While Blizzard's map
-- is closed the icons are idle, so this map takes them over: each keeps its own look, tooltip
-- and clicks. Whenever Blizzard's map opens (the quest log), the library takes them back, and
-- this map reclaims them once it closes.
-- A copy whose provider is not handed the icons (Questie's, from 12.21) is followed by the
-- library's four public calls instead (add by world or zone position, remove one, remove all):
-- the calls every addon using the library makes, so they outlive changes inside a copy. Such a
-- copy lays its icons out itself (their scale and anchor, on one shared frame), so this map
-- undoes that on the icons it holds, and puts it back as Blizzard's map opens.
local Pins = {}
ns.Pins = Pins

local LIBRARY = "HereBeDragons-Pins-2.0"
-- The library's show flags (HBD_PINS_WORLDMAP_SHOW_*): an icon for one zone, its parent zone, its
-- continent or the whole world. Each shows up to a zoom (yards per pixel) like that map's own.
local SHOW_PARENT, SHOW_CONTINENT, SHOW_WORLD = 1, 2, 3
local ZONE_MAX_YARDS_PER_PIXEL = ns.Style.Map.ADDON_ZONE_MAX_YARDS_PER_PIXEL
local PARENT_MAX_YARDS_PER_PIXEL = 12
local CONTINENT_MAX_YARDS_PER_PIXEL = 30
-- Icons are grouped in squares this many yards wide, so only those near the view are moved.
local BUCKET_YARDS = 2000
local BUCKET_ROW = 1000
-- Icons this close on screen (pixels) are one cluster: an addon's tooltip covers them all.
local TOOLTIP_CLUSTER_PIXELS = 12
-- Questie's name (its own copy of the library is a module of its loader, not on LibStub).
local QUESTIE = "Questie"
-- Addons whose library calls pass their global table (not a named AceAddon) as the icons' owner.
local KNOWN_GLOBALS = { "TomTom", "GatherMate2", "HandyNotes", "RXPGuides" }

local layer
-- icon -> its library entry ({ x = yards west, y = yards north, instanceID, worldMapShowFlag }),
-- and icon -> the provider that reported it, from the providers' HandlePin calls.
local entries, providers = {}, {}
-- Library entry -> the icon it belongs to; the library reuses entries of removed icons.
local owners = {}
-- Provider -> the library's own icon list, for the shared copy, which can be checked; and the
-- shared copy itself, whose registry says which addon added each icon.
local registries = {}
local sharedLibrary
-- The addons whose icons have been seen, for the legend's filters.
local seenAddons = {}
-- The providers already hooked, and true once Blizzard's map is watched for new ones.
local isHookedProvider = {}
local isWatching = false
-- icon -> { x, y (atlas yards), maxYardsPerPixel, bucket, isShown } for every icon taken over.
local infos = {}
-- Bucket key -> set of icons in it; the keys of the buckets near the view at the last Draw.
local buckets, nearBuckets = {}, {}
-- Near buckets whose icons are still to be placed for the current zoom, middle first.
local placeQueue, placeIndex = {}, 1
local middleColumn, middleRow = 0, 0
-- Bucket key -> its squared distance from the middle bucket, worked out once per sort.
local bucketDistance = {}
-- Icons whose library entry changed and are yet to be taken over, moved or given back.
local pending = {}
-- Icons this map is fading out: moved with every zoom step, whatever the frame's time allows.
local fading = {}
local drawnYardsPerPixel
-- The most zoomed-out view each addon's icons show at (the options' limits), by addon (false:
-- an icon whose addon cannot be told), looked up once each until the settings change.
local addonZoomLimits = {}
-- Icons whose SetParent is hooked, and true while this map itself moves an icon.
local hookedIcons = {}
local isMovingIcon = false
-- Library copies followed by their public calls, and their addon's name where it is known; and
-- icon -> the owner its addon added it for.
local isFollowedLibrary, libraryNames = {}, {}
local refs = {}
-- The library's public calls this map needs of a copy it follows that way.
local LIBRARY_CALLS = { "AddWorldMapIconWorld", "AddWorldMapIconMap", "RemoveWorldMapIcon",
  "RemoveAllWorldMapIcons" }
-- True once a copy that could not be followed has been noted in the debug log.
local isBreakNoted = false

-- Re-parents an icon without that counting as someone else taking it.
local function MoveIcon(icon, parent)
  isMovingIcon = true
  icon:SetParent(parent)
  isMovingIcon = false
end

-- Sets an icon's frame level, even one its addon fixed (Questie fixes its icons' levels so a new
-- parent does not change them), and keeps it fixed if it was.
local function SetIconLevel(icon, level)
  local isFixed = icon:HasFixedFrameLevel()
  if isFixed then
    icon:SetFixedFrameLevel(false)
  end
  icon:SetFrameLevel(level)
  if isFixed then
    icon:SetFixedFrameLevel(true)
  end
end

-- Brings an icon's frame level into this map's band for addon icons, so the player, the group
-- and the map's controls draw over it. Addons order their icons by level (Questie puts finished
-- quests in front), so the level's last digits keep that order within the band.
local function LowerIconLevel(icon, info)
  local level = icon:GetFrameLevel()
  if level == info.level then
    return
  end
  -- A fixed level is the addon's own choice, for Blizzard's map; it goes back there later.
  info.originalLevel = icon:HasFixedFrameLevel() and level or nil
  info.level = layer:GetFrameLevel() + 1
    + level % ns.Style.Map.FRAME_LEVELS.ADDON_ICON_BAND
  SetIconLevel(icon, info.level)
end

-- Gives an icon its addon's fixed frame level back as it leaves this map. Icons without one take
-- their level from their new parent.
local function RestoreIconLevel(icon, info)
  if info.originalLevel then
    SetIconLevel(icon, info.originalLevel)
    info.originalLevel, info.level = nil, nil
  end
end

-- Ends a fade this map started on an addon's icon, leaving it at its own alpha, as it goes back
-- to its library (a fade out would otherwise hide it there).
local function EndIconFade(icon)
  local PointLayer = ns.PointLayer
  if PointLayer:IsFadingOut(icon) or icon.fadeIn and icon.fadeIn:IsPlaying() then
    PointLayer:StopFade(icon)
  end
end

-- Someone else moved one of this map's icons: the library does so on every icon an addon adds,
-- even while Blizzard's map is closed, and its pins hide and return icons as they are freed.
-- Check the icon again next frame. A hook on each icon's SetParent.
local function OnIconReparented(icon)
  local info = infos[icon]
  if not isMovingIcon and info then
    -- Its hover, level and alpha belong to Blizzard's map again until this map takes it back.
    ns.QuestieTooltips:Detach(icon)
    EndIconFade(icon)
    RestoreIconLevel(icon, info)
    info.level = nil
    pending[icon] = true
  end
end

-- A library anchored one of this map's icons to its own frame again without re-parenting it (a
-- copy that lays its icons out itself does, as Blizzard's map changes): place it again next
-- frame. A hook on each icon's SetPoint; this map's own anchors are to its layer.
local function OnIconAnchored(icon, _, relativeTo)
  if not isMovingIcon and relativeTo ~= layer and infos[icon] and icon:GetParent() == layer then
    pending[icon] = true
  end
end

-- Notes where an icon's library had it on Blizzard's map (its frame there, its anchor and its
-- scale), for a copy that lays its icons out itself: it will not place such an icon again.
local function NoteHome(icon, info)
  local parent = icon:GetParent()
  if parent ~= layer then
    info.homeParent = parent ~= UIParent and parent or nil
    info.home = nil
  end
  if info.homeParent then
    local point, relativeTo, relativePoint, x, y = icon:GetPoint(1)
    if relativeTo == info.homeParent then
      info.home = { point, relativeTo, relativePoint, x, y }
      -- Its scale is already undone if only the anchor changed.
      if parent ~= layer or icon:GetScale() ~= 1 then
        info.homeScale = icon:GetScale()
      end
    end
  end
end

-- Returns the library entry for an icon still on the map, or nil once it has been removed.
local function GetIconData(icon)
  local registry = registries[providers[icon]]
  if registry then
    return registry[icon]
  end
  local data = entries[icon]
  if data and owners[data] == icon then
    return data
  end
end

-- Returns the name of the addon that owns a library icon list's owner (an AceAddon's name, an
-- addon's global table, or a name), or nil.
local function GetOwnerName(owner)
  if type(owner) == "string" then
    return owner
  end
  if type(owner) == "table" then
    if type(owner.name) == "string" then
      return owner.name
    end
    for _, name in ipairs(KNOWN_GLOBALS) do
      if _G[name] == owner then
        return name
      end
    end
  end
end

-- Returns the name the library's icon list (or Questie's copy) gives an icon's owner, or nil.
local function GetOwnerOf(icon)
  local provider = providers[icon]
  if registries[provider] and sharedLibrary
      and type(sharedLibrary.worldmapPinRegistry) == "table" then
    for owner, icons in pairs(sharedLibrary.worldmapPinRegistry) do
      if icons[icon] then
        return GetOwnerName(owner)
      end
    end
  elseif provider then
    -- A private copy serves its own addon; else the owner the icon was added for names it.
    return libraryNames[provider] or GetOwnerName(refs[icon])
  end
end

-- Returns the atlas point of a library entry (the library's world position, or the atlas point
-- worked out from an icon's zone position), or nil off this map.
local function GetEntryPosition(data)
  if data.atlasX then
    return data.atlasX, data.atlasY
  end
  -- The library stores world positions as x = yards west, y = yards north.
  return ns.Data:GetWorldAtlasPosition(data.instanceID, data.y, data.x)
end

-- Returns the installed, loaded addon an icon belongs to, as the legend's filters name it, or
-- false when that cannot be told for certain: such an icon always shows, with no filter of its
-- own, rather than under a name made up for it.
local function GetIconAddon(icon)
  local name = GetOwnerOf(icon)
  return name ~= nil and C_AddOns.IsAddOnLoaded(name) and name or false
end

-- Returns the most zoomed-out view (yards per pixel) an icon with this show flag appears at.
local function GetMaxYardsPerPixel(showFlag)
  if showFlag >= SHOW_WORLD then
    return math.huge
  elseif showFlag >= SHOW_CONTINENT then
    return CONTINENT_MAX_YARDS_PER_PIXEL
  elseif showFlag >= SHOW_PARENT then
    return PARENT_MAX_YARDS_PER_PIXEL
  end
  return ZONE_MAX_YARDS_PER_PIXEL
end

-- Returns the bucket column and row holding an atlas point.
local function GetBucket(x, y)
  return max(0, floor(x / BUCKET_YARDS)), max(0, floor(y / BUCKET_YARDS))
end

-- Returns the most zoomed-out view an addon's icons show at.
local function GetAddonZoomLimit(addon)
  addon = addon or false
  local limit = addonZoomLimits[addon]
  if not limit then
    limit = ns.map:GetAddonZoomLimit(addon)
    addonZoomLimits[addon] = limit
  end
  return limit
end

-- Shows an icon at its spot if it is near the view and the zoom allows it, else hides it; either
-- way it fades, at its addon's own alpha. Icons the library took back for Blizzard's map are left
-- alone.
local function UpdateIcon(icon, info, isNear)
  if icon:GetParent() ~= layer then
    return
  end
  local isShown = isNear and drawnYardsPerPixel <= info.maxYardsPerPixel
    and drawnYardsPerPixel <= GetAddonZoomLimit(info.addon)
    and not ns.map.db.hiddenAddons[info.addon]
  -- An icon fading out (or starting to) stays on its spot for the zoom too, rather than sliding
  -- away.
  if isShown or info.isShown or ns.PointLayer:IsFadingOut(icon) then
    icon:ClearAllPoints()
    icon:SetPoint("CENTER", layer, "TOPLEFT", info.x / drawnYardsPerPixel,
      -info.y / drawnYardsPerPixel)
  end
  if isShown then
    if not info.isShown then
      local PointLayer = ns.PointLayer
      -- Mid-fade, its own alpha is the one kept aside (a fade in starts it clear).
      local isFading = PointLayer:IsFadingOut(icon) or icon.fadeIn and icon.fadeIn:IsPlaying()
      PointLayer:FadeIn(icon, isFading and icon.fadeAlpha or icon:GetAlpha())
    end
  elseif info.isShown ~= false then
    if info.isShown == nil then
      -- Never shown here yet (just taken over): nothing to fade.
      icon:Hide()
    else
      ns.PointLayer:FadeOut(icon)
      fading[icon] = true
    end
  end
  info.isShown = isShown
end

-- Gives an icon back to the library's idle state, as its own pins do when released.
local function ReleaseIcon(icon)
  local info = infos[icon]
  if not info then
    return
  end
  buckets[info.bucket][icon] = nil
  infos[icon] = nil
  ns.QuestieTooltips:Detach(icon)
  EndIconFade(icon)
  if icon:GetParent() == layer then
    icon:Hide()
    MoveIcon(icon, UIParent)
    icon:ClearAllPoints()
    RestoreIconLevel(icon, info)
  end
end

-- Takes an icon over from the library entry data, or gives it back if this map cannot show it.
local function ClaimIcon(icon, data)
  local x, y = GetEntryPosition(data)
  if not x then
    ReleaseIcon(icon)
    return
  end
  local info = infos[icon]
  if not info then
    info = {}
    infos[icon] = info
  end
  if not hookedIcons[icon] then
    hookedIcons[icon] = true
    hooksecurefunc(icon, "SetParent", OnIconReparented)
    hooksecurefunc(icon, "SetPoint", OnIconAnchored)
  end
  if isFollowedLibrary[providers[icon]] then
    NoteHome(icon, info)
    -- The copy scales each icon for Blizzard's map; here the icon's own size is its size.
    icon:SetScale(1)
  end
  if icon:GetParent() ~= layer then
    MoveIcon(icon, layer)
  end
  -- Also after its addon set a new level while the icon was here (Questie does on every redraw).
  LowerIconLevel(icon, info)
  ns.QuestieTooltips:Attach(icon)
  -- The library may have hidden the icon while adding it again; show it afresh if it should be.
  info.isShown = nil
  local column, row = GetBucket(x, y)
  local key = row * BUCKET_ROW + column
  if info.bucket ~= key then
    if info.bucket then
      buckets[info.bucket][icon] = nil
    end
    local bucket = buckets[key]
    if not bucket then
      bucket = {}
      buckets[key] = bucket
    end
    bucket[icon] = true
    info.bucket = key
  end
  info.x, info.y = x, y
  info.addon = GetIconAddon(icon)
  if info.addon then
    seenAddons[info.addon] = true
  end
  info.maxYardsPerPixel = GetMaxYardsPerPixel(data.worldMapShowFlag or 0)
  UpdateIcon(icon, info, nearBuckets[key])
end

-- Takes over, moves or gives back the changed icons until the deadline.
local function ProcessPending(deadline)
  local icon = next(pending)
  while icon do
    if debugprofilestop() > deadline then
      return
    end
    pending[icon] = nil
    local data = GetIconData(icon)
    if data then
      ClaimIcon(icon, data)
    else
      ReleaseIcon(icon)
      entries[icon], providers[icon], refs[icon] = nil, nil, nil
    end
    icon = next(pending)
  end
end

-- Records an icon and its library entry, as reported by provider.
local function RecordIcon(provider, icon, data)
  local previous = owners[data]
  if previous and previous ~= icon then
    -- The library reused a removed icon's entry for this one: the old icon is gone.
    entries[previous] = nil
    pending[previous] = true
  end
  entries[icon], providers[icon], owners[data] = data, provider, icon
  pending[icon] = true
end

-- A library added or moved an icon. A hook on its provider's HandlePin.
local function OnHandlePin(provider, icon, data)
  if type(icon) == "table" and type(data) == "table" and type(data.x) == "number" then
    RecordIcon(provider, icon, data)
  end
end

-- A library removed an icon. A hook on its provider's RemovePinByIcon.
local function OnRemovePin(_, icon)
  if entries[icon] then
    owners[entries[icon]] = nil
    entries[icon] = nil
    pending[icon] = true
  end
end

-- A library removed all of one addon's icons. The shared copy's own list says which remain; a
-- private copy normally serves one addon, so all its icons go and return as it adds them again.
-- A hook on the provider's RemovePinsByRef.
local function OnRemovePinsByRef(provider)
  local hasRegistry = registries[provider] ~= nil
  for icon, owner in pairs(providers) do
    if owner == provider then
      if not hasRegistry then
        OnRemovePin(provider, icon)
      end
      pending[icon] = true
    end
  end
end

-- True for a HereBeDragons-Pins provider that is handed every icon: the only providers with
-- HandlePin and RemovePinByIcon (none of Blizzard's own have them).
local function IsPinProvider(provider)
  return type(provider) == "table" and type(provider.HandlePin) == "function"
    and type(provider.RemovePinByIcon) == "function"
end

-- Hooks a provider on Blizzard's map if it is a HereBeDragons-Pins one.
local function WatchProvider(provider)
  if isHookedProvider[provider] or not IsPinProvider(provider) then
    return
  end
  isHookedProvider[provider] = true
  hooksecurefunc(provider, "HandlePin", OnHandlePin)
  hooksecurefunc(provider, "RemovePinByIcon", OnRemovePin)
  if type(provider.RemovePinsByRef) == "function" then
    hooksecurefunc(provider, "RemovePinsByRef", OnRemovePinsByRef)
  end
end

-- A provider was added to Blizzard's map. A hook on WorldMapFrame:AddDataProvider.
local function OnDataProviderAdded(_, provider)
  WatchProvider(provider)
end

-- Notes that every icon may have changed: this map has been closed while the libraries went on,
-- or Blizzard's map gave the icons back.
local function QueueAllIcons()
  for icon in pairs(entries) do
    pending[icon] = true
  end
  for icon in pairs(infos) do
    pending[icon] = true
  end
end

-- An addon added or moved an icon by its world position (x = yards west, y = yards north). A
-- hook on a followed copy's AddWorldMapIconWorld.
local function OnIconAddedWorld(library, ref, icon, instanceID, x, y, showFlag)
  if type(icon) == "table" and type(instanceID) == "number" and type(x) == "number"
      and type(y) == "number" then
    refs[icon] = ref
    RecordIcon(library, icon, { instanceID = instanceID, x = x, y = y,
      worldMapShowFlag = tonumber(showFlag) })
  end
end

-- An addon added or moved an icon by its spot on a zone's map (0-1). A hook on a followed
-- copy's AddWorldMapIconMap.
local function OnIconAddedMap(library, ref, icon, uiMapID, x, y, showFlag)
  if type(icon) ~= "table" or type(uiMapID) ~= "number" or type(x) ~= "number"
      or type(y) ~= "number" then
    return
  end
  local atlasX, atlasY = ns.PointLayer:GetZonePoint(uiMapID, x, y)
  if atlasX then
    refs[icon] = ref
    RecordIcon(library, icon, { atlasX = atlasX, atlasY = atlasY,
      worldMapShowFlag = tonumber(showFlag) })
  else
    -- Moved to a zone this map does not show.
    OnRemovePin(library, icon)
  end
end

-- An addon removed an icon. A hook on a followed copy's RemoveWorldMapIcon.
local function OnIconRemoved(library, _, icon)
  OnRemovePin(library, icon)
end

-- An addon removed all its icons. A hook on a followed copy's RemoveAllWorldMapIcons.
local function OnIconsRemoved(library, ref)
  for icon, owner in pairs(providers) do
    -- An icon read from the copy's list has no owner noted: a private copy's all go.
    if owner == library and (refs[icon] == ref or refs[icon] == nil and libraryNames[library]) then
      OnRemovePin(library, icon)
    end
  end
end

-- Follows a copy of the library (name: its addon's, for a private copy). A copy whose provider
-- is handed the icons is followed there (WatchProvider); any other by its public calls, with the
-- icons it already holds read once from its list. A copy with neither is noted in the debug log.
local function FollowLibrary(library, name)
  if type(library) ~= "table" or isFollowedLibrary[library] then
    return
  end
  local provider = library.worldmapProvider
  if IsPinProvider(provider) then
    libraryNames[provider] = name
    WatchProvider(provider)
    return
  end
  for _, call in ipairs(LIBRARY_CALLS) do
    if type(library[call]) ~= "function" then
      if not isBreakNoted then
        isBreakNoted = true
        ns:Debug("Map icons: a copy of " .. LIBRARY .. " (" .. (name or "shared")
          .. ") has no " .. call .. "; its icons cannot be shown")
      end
      return
    end
  end
  isFollowedLibrary[library] = true
  libraryNames[library] = name
  hooksecurefunc(library, "AddWorldMapIconWorld", OnIconAddedWorld)
  hooksecurefunc(library, "AddWorldMapIconMap", OnIconAddedMap)
  hooksecurefunc(library, "RemoveWorldMapIcon", OnIconRemoved)
  hooksecurefunc(library, "RemoveAllWorldMapIcons", OnIconsRemoved)
  -- Icons added before the hooks: the copy's list, however this version offers it.
  local list = type(library.worldmapPins) == "table" and library.worldmapPins
  if not list and type(library.EnumerateRegisteredWorldMapIcons) == "function" then
    local _
    _, list = library.EnumerateRegisteredWorldMapIcons()
  end
  for icon, data in pairs(type(list) == "table" and list or {}) do
    if type(icon) == "table" and type(data) == "table" and not entries[icon] then
      OnIconAddedWorld(library, nil, icon, data.instanceID, data.x, data.y, data.worldMapShowFlag)
    end
  end
end

-- Follows the copies of the library that can be found by name: the shared one (LibStub) and
-- Questie's own (a module of its loader). Called as addons load, so a copy is followed before
-- its addon adds icons.
local function FollowLibraries()
  -- LibStub is the shared library loader other addons define; this addon embeds no libraries.
  local libStub = _G.LibStub
  FollowLibrary(libStub and libStub(LIBRARY, true))
  local loader = _G.QuestieLoader
  local modules = loader and loader._modules
  if type(modules) == "table" then
    FollowLibrary(modules.HBDPins, QUESTIE)
  elseif loader and not isBreakNoted and C_AddOns.IsAddOnLoaded(QUESTIE) then
    isBreakNoted = true
    ns:Debug("Map icons: Questie's copy of " .. LIBRARY .. " was not found; its icons cannot be shown")
  end
end

-- Blizzard's map opened. A copy that lays its icons out itself will not place the icons it
-- already had there again: they go back to where it had them.
local function ReturnIcons()
  for icon, info in pairs(infos) do
    if info.home and icon:GetParent() == layer then
      ns.QuestieTooltips:Detach(icon)
      EndIconFade(icon)
      RestoreIconLevel(icon, info)
      info.level = nil
      isMovingIcon = true
      icon:SetParent(info.homeParent)
      icon:SetScale(info.homeScale)
      icon:ClearAllPoints()
      icon:SetPoint(unpack(info.home))
      isMovingIcon = false
      icon:Show()
      pending[icon] = true
    end
  end
end

-- Records the icons the shared copy of the library holds, in case some were added before its
-- provider was hooked; its icon list also settles which of them remain.
local function ReadSharedLibrary()
  FollowLibraries()
  local libStub = _G.LibStub
  local library = libStub and libStub(LIBRARY, true)
  if not library or type(library.worldmapPins) ~= "table"
      or not IsPinProvider(library.worldmapProvider) then
    return
  end
  local provider = library.worldmapProvider
  sharedLibrary = library
  WatchProvider(provider)
  registries[provider] = library.worldmapPins
  for icon, data in pairs(library.worldmapPins) do
    if entries[icon] ~= data then
      RecordIcon(provider, icon, data)
    end
  end
end

-- Starts following every pin library's provider on Blizzard's map, now and as addons load. Call
-- as early as possible, so icons other addons add from login on are all seen.
function Pins:Watch()
  if isWatching then
    return
  end
  isWatching = true
  for provider in pairs(WorldMapFrame.dataProviders) do
    WatchProvider(provider)
  end
  hooksecurefunc(WorldMapFrame, "AddDataProvider", OnDataProviderAdded)
  FollowLibraries()
  ns.Events:Register(Pins, "ADDON_LOADED", FollowLibraries)
end

-- Orders bucket keys by distance from the middle of the view (bucketDistance).
local function CompareByDistance(a, b)
  return bucketDistance[a] < bucketDistance[b]
end

-- Creates the layer the icons are drawn on, between the map's tiles and the player arrow.
function Pins:Create(parent)
  layer = CreateFrame("Frame", nil, parent)
  layer:SetSize(1, 1)
  layer:SetFrameLevel(parent:GetFrameLevel() + ns.Style.Map.FRAME_LEVELS.ADDON_ICONS)
  -- Blizzard's map gives the library's icons back to it as it closes; take them over again.
  WorldMapFrame:HookScript("OnHide", QueueAllIcons)
  WorldMapFrame:HookScript("OnShow", ReturnIcons)
end

-- True while Blizzard's map is open and so has the library's icons.
local function IsBlizzardMapShown()
  return WorldMapFrame:IsShown()
end

-- Returns a new list of the shown icons from the same library as icon within
-- TOOLTIP_CLUSTER_PIXELS of it on screen, itself included: the icons an addon's tooltip for it
-- should cover.
function Pins:GetIconsNear(icon)
  local list = { icon }
  local info = infos[icon]
  if not info or not drawnYardsPerPixel then
    return list
  end
  local radius = TOOLTIP_CLUSTER_PIXELS * drawnYardsPerPixel
  local column, row = GetBucket(info.x, info.y)
  local provider = providers[icon]
  -- The radius never spans more than a bucket, so the icon's bucket and those around it do.
  for bucketRow = max(0, row - 1), row + 1 do
    for bucketColumn = max(0, column - 1), column + 1 do
      local bucket = buckets[bucketRow * BUCKET_ROW + bucketColumn]
      if bucket then
        for other in pairs(bucket) do
          local otherInfo = infos[other]
          if other ~= icon and otherInfo.isShown and providers[other] == provider
              and other:IsVisible() and math.abs(otherInfo.x - info.x) <= radius
              and math.abs(otherInfo.y - info.y) <= radius then
            list[#list + 1] = other
          end
        end
      end
    end
  end
  return list
end

-- Returns the addons whose icons have been on the map, sorted, for the legend's filters.
function Pins:GetAddons()
  local names = {}
  for name in pairs(seenAddons) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

-- Shows or hides each addon's icons as the legend's filters say.
function Pins:ApplySettings()
  wipe(addonZoomLimits)
  for icon, info in pairs(infos) do
    UpdateIcon(icon, info, nearBuckets[info.bucket])
  end
end

-- Calls fn(icon, atlasX, atlasY) for every icon an addon has on the map now, at its spot.
function Pins:ForEachIcon(fn)
  for icon in pairs(entries) do
    local data = GetIconData(icon)
    if data then
      local x, y = GetEntryPosition(data)
      if x then
        fn(icon, x, y)
      end
    end
  end
end

-- Shows or hides every icon at once. Icons can carry their addon's OnShow scripts (Questie's
-- size their glow), which all run as the icons appear, so the map keeps the layer hidden while it
-- opens and shows it on its first update, out of the opening's time.
function Pins:SetShown(isShown)
  layer:SetShown(isShown)
end

-- Checks every icon again; for when the map opens.
function Pins:Refresh()
  ReadSharedLibrary()
  QueueAllIcons()
end

-- True while icons are still to be placed for the zoom, or changed icons are waiting to be taken
-- over and Blizzard's map does not have them.
function Pins:IsPending()
  return placeIndex <= #placeQueue or (next(pending) ~= nil and not IsBlizzardMapShown())
end

-- Moves the icon layer with the camera, places the icons near the view for this zoom, and takes
-- over changed icons, until deadline (a debugprofilestop time). Icons sit in atlas yards on the
-- layer, so panning moves only the layer; a zoom moves the icons near the view, middle first, as
-- zoomed far out, addons such as Questie show thousands of icons.
function Pins:Draw(camX, camY, yardsPerPixel, width, height, deadline)
  -- Changed icons wait even with none known: one added and removed before it was drawn.
  if not next(entries) and not next(infos) and not next(pending) then
    return
  end
  layer:ClearAllPoints()
  layer:SetPoint("TOPLEFT", layer:GetParent(), "TOPLEFT", width / 2 - camX / yardsPerPixel,
    -(height / 2 - camY / yardsPerPixel))
  local isZoomChanged = yardsPerPixel ~= drawnYardsPerPixel
  drawnYardsPerPixel = yardsPerPixel
  -- Icons fading out keep their spot on the map through a zoom: not left to the place queue,
  -- which a frame's deadline can cut short (they would slide sideways).
  if isZoomChanged then
    for icon in pairs(fading) do
      local info = infos[icon]
      if info and icon:GetParent() == layer and ns.PointLayer:IsFadingOut(icon) then
        icon:ClearAllPoints()
        icon:SetPoint("CENTER", layer, "TOPLEFT", info.x / yardsPerPixel, -info.y / yardsPerPixel)
      else
        fading[icon] = nil
      end
    end
  end

  -- The buckets touching the view, and one more all round.
  local halfWidth, halfHeight = width / 2 * yardsPerPixel, height / 2 * yardsPerPixel
  local column0, row0 = GetBucket(camX - halfWidth, camY - halfHeight)
  local column1, row1 = GetBucket(camX + halfWidth, camY + halfHeight)
  column0, row0, column1, row1 = column0 - 1, row0 - 1, column1 + 1, row1 + 1
  for key in pairs(nearBuckets) do
    local column, row = key % BUCKET_ROW, floor(key / BUCKET_ROW)
    if column < column0 or column > column1 or row < row0 or row > row1 then
      nearBuckets[key] = nil
      local bucket = buckets[key]
      if bucket then
        for icon in pairs(bucket) do
          local info = infos[icon]
          -- Placed again for whatever zoom it next comes near at.
          info.placedAt = nil
          UpdateIcon(icon, info, false)
        end
      end
    end
  end

  -- A new zoom moves every near bucket's icons; a pan only places buckets that came near.
  if isZoomChanged then
    wipe(placeQueue)
    placeIndex = 1
  end
  for row = max(0, row0), row1 do
    for column = max(0, column0), min(column1, BUCKET_ROW - 1) do
      local key = row * BUCKET_ROW + column
      if isZoomChanged or not nearBuckets[key] then
        nearBuckets[key] = true
        if buckets[key] then
          placeQueue[#placeQueue + 1] = key
        end
      end
    end
  end
  if isZoomChanged then
    middleColumn, middleRow = GetBucket(camX, camY)
    for i = 1, #placeQueue do
      local key = placeQueue[i]
      local column, row = key % BUCKET_ROW - middleColumn, floor(key / BUCKET_ROW) - middleRow
      bucketDistance[key] = column * column + row * row
    end
    table.sort(placeQueue, CompareByDistance)
  end

  -- The deadline is checked per icon, as one bucket can hold hundreds (Questie's); a bucket cut
  -- short is carried on next frame, skipping the icons already placed for this zoom.
  while placeIndex <= #placeQueue and debugprofilestop() <= deadline do
    local key = placeQueue[placeIndex]
    local bucket = buckets[key]
    local isDone = true
    if bucket and nearBuckets[key] then
      for icon in pairs(bucket) do
        local info = infos[icon]
        if info.placedAt ~= drawnYardsPerPixel then
          if debugprofilestop() > deadline then
            isDone = false
            break
          end
          UpdateIcon(icon, info, true)
          info.placedAt = drawnYardsPerPixel
        end
      end
    end
    if not isDone then
      break
    end
    placeIndex = placeIndex + 1
  end
  -- A zoom step the deadline cut short (thousands of icons, as a zoom passes their limit): the
  -- shown icons not reached yet are still placed now, so they all move with the zoom and all
  -- start fading in the same frame, not in batches. Hidden ones wait for their turn.
  if isZoomChanged then
    for index = placeIndex, #placeQueue do
      for icon in pairs(buckets[placeQueue[index]] or {}) do
        local info = infos[icon]
        if info.isShown and info.placedAt ~= drawnYardsPerPixel then
          UpdateIcon(icon, info, true)
          info.placedAt = drawnYardsPerPixel
        end
      end
    end
  end
  if placeIndex > #placeQueue then
    wipe(placeQueue)
    placeIndex = 1
  end

  if next(pending) and not IsBlizzardMapShown() then
    ProcessPending(deadline)
  end
end

-- Calls add(name, addon, atlasX, atlasY, words) for every icon taken over whose name is known
-- (Questie's) and whose addon the legend shows: a quest's icon by its quest's title, found by its
-- NPC or object's name too (words); else by that name.
function Pins:AddSearchMarkers(add)
  for icon, info in pairs(infos) do
    if info.x and info.addon and not ns.map.db.hiddenAddons[info.addon] and not icon.hidden then
      local name, quest = ns.QuestieTooltips:GetIconName(icon)
      if quest then
        add(quest, info.addon, info.x, info.y, name)
      elseif name then
        add(name, info.addon, info.x, info.y)
      end
    end
  end
end
