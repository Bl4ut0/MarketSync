-- =============================================================
-- MarketSync - Browse Panel
-- Shared browse panel for Personal Scan and Guild Sync tabs
-- =============================================================

local NUM_RESULTS_TO_DISPLAY = 8
local RESULT_HEIGHT = 37
local FILTER_HEIGHT = 21

local function BrowseL(key, fallback, ...)
    if MarketSync and MarketSync.L then
        local text = MarketSync.L(key, ...)
        if text ~= key then return text end
    end
    if select("#", ...) > 0 then
        return string.format(fallback, ...)
    end
    return fallback
end

-- UTF-8 aware case folding for Lua 5.1 (folds ASCII + Latin-1/French/German accents + Cyrillic)
local function FoldSearchText(text)
    if type(text) ~= "string" then return "" end
    local s = text:gsub("^%s*(.-)%s*$", "%1"):lower()
    -- Fold UTF-8 Latin-1 uppercase À-Ö (C3 80..96) & Ø-Þ (C3 98..9E) -> lowercase a0..be
    s = s:gsub("\195([\128-\150\152-\158])", function(b)
        return "\195" .. string.char(string.byte(b) + 32)
    end)
    -- Fold French Œ -> œ (C5 92 -> C5 93)
    s = s:gsub("\197\146", "\197\147")
    -- Fold Cyrillic А-П (D0 90..9F -> D0 B0..BF), Р-Я (D0 A0..AF -> D1 80..8F), Ё -> ё
    s = s:gsub("\208([\144-\159])", function(b)
        return "\208" .. string.char(string.byte(b) + 32)
    end)
    s = s:gsub("\208([\160-\175])", function(b)
        return "\209" .. string.char(string.byte(b) - 32)
    end)
    s = s:gsub("\208\129", "\209\145")
    return s
end

local function NativeClassLabel(classID, lKey, fallback)
    local fn = (C_Item and C_Item.GetItemClassInfo) or GetItemClassInfo
    if type(fn) == "function" and classID ~= nil then
        local ok, label = pcall(fn, classID)
        if ok and type(label) == "string" and label ~= "" then return label end
    end
    return BrowseL(lKey, fallback)
end

local function NativeSubClassLabel(classID, subClassID, fallback)
    local fn = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
    if type(fn) == "function" and classID ~= nil and subClassID ~= nil then
        local ok, label = pcall(fn, classID, subClassID)
        if ok and type(label) == "string" and label ~= "" then return label end
    end
    return fallback
end

local function WeaponSubCategory(name, subIDs)
    local weaponNames = {
        [0] = "One-Handed Axes", [1] = "Two-Handed Axes", [2] = "Bows", [3] = "Guns",
        [4] = "One-Handed Maces", [5] = "Two-Handed Maces", [6] = "Polearms",
        [7] = "One-Handed Swords", [8] = "Two-Handed Swords", [10] = "Staves",
        [13] = "Fist Weapons", [14] = "Miscellaneous", [15] = "Daggers", [16] = "Thrown",
        [18] = "Crossbows", [19] = "Wands", [20] = "Fishing Poles",
    }
    local children = {}
    for _, subID in ipairs(subIDs) do
        children[#children + 1] = {
            nativeSubID = subID,
            subID = subID,
            fallback = weaponNames[subID] or ("Weapon " .. subID),
        }
    end
    return { name = name, subIDs = subIDs, children = children }
end

-- ---- Money Formatter (colorized with g/s/c) ----
local function FormatMoney(copper)
    if not copper or copper == 0 then return "|cff888888N/A|r" end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local str = ""
    if g > 0 then str = str .. "|cffffd700" .. g .. "|r|cffffd700g|r " end
    if s > 0 or g > 0 then str = str .. "|cffc0c0c0" .. s .. "|r|cffc0c0c0s|r " end
    str = str .. "|cffeda55f" .. c .. "|r|cffeda55fc|r"
    return str
end

-- ---- WoW Item Categories (matches native Auction House client) ----
local CATEGORIES = {
    { name = "Weapons", locKey = "BROWSE_CAT_WEAPONS", classID = 2, subs = {
        WeaponSubCategory("One-Handed", { 0, 4, 7, 13, 15 }),
        WeaponSubCategory("Two-Handed", { 1, 5, 6, 8, 10 }),
        WeaponSubCategory("Ranged", { 2, 3, 16, 18, 19 }),
        WeaponSubCategory("Miscellaneous", { 14, 20 }),
    }},
    { name = "Armor", locKey = "BROWSE_CAT_ARMOR", classID = 4, subs = {
        { name = "Plate",         nativeSubID = 4, subIDs = { 4 } },
        { name = "Mail",          nativeSubID = 3, subIDs = { 3 } },
        { name = "Leather",       nativeSubID = 2, subIDs = { 2 } },
        { name = "Cloth",         nativeSubID = 1, subIDs = { 1 } },
        { name = "Relic",         nativeSubID = 11, subIDs = { 7, 8, 9, 10, 11 } },
        { name = "Miscellaneous", nativeSubID = 0, subIDs = { 0, 6 } },
    }},
    { name = "Containers", locKey = "BROWSE_CAT_CONTAINERS", classID = 1, subs = {
        { name = "Regular Bags",  nativeSubID = 0, subIDs = { 0 } },
        { name = "Ammo",          subIDs = { 10 }, extraClassID = 11 },
        { name = "Trade Bags",    subIDs = { 1, 2, 3, 4, 5, 6, 7, 8, 9 } },
    }},
    { name = "Consumables", locKey = "BROWSE_CAT_CONSUMABLES", classID = 0, subs = {
        { name = "Potion",           nativeSubID = 1, subIDs = { 1 } },
        { name = "Elixir",           nativeSubID = 2, subIDs = { 2 } },
        { name = "Flask",            nativeSubID = 3, subIDs = { 3 } },
        { name = "Scroll",           nativeSubID = 4, subIDs = { 4 } },
        { name = "Food & Drink",     nativeSubID = 5, subIDs = { 5 } },
        { name = "Item Enhancement", nativeSubID = 6, subIDs = { 6 } },
        { name = "Bandage",          nativeSubID = 7, subIDs = { 7 } },
        { name = "Other",            nativeSubID = 0, subIDs = { 0 } },
    }},
    { name = "Trade Goods", locKey = "BROWSE_CAT_TRADE_GOODS", classID = 7, subs = {
        { name = "Parts",         nativeSubID = 1, subIDs = { 1 } },
        { name = "Explosives",    nativeSubID = 2, subIDs = { 2 } },
        { name = "Devices",       nativeSubID = 3, subIDs = { 3 } },
        { name = "Jewelcrafting", nativeSubID = 4, subIDs = { 4 } },
        { name = "Cloth",         nativeSubID = 5, subIDs = { 5 } },
        { name = "Leather",       nativeSubID = 6, subIDs = { 6 } },
        { name = "Metal & Stone", nativeSubID = 7, subIDs = { 7 } },
        { name = "Meat",          nativeSubID = 8, subIDs = { 8 } },
        { name = "Herb",          nativeSubID = 9, subIDs = { 9 } },
        { name = "Elemental",     nativeSubID = 10, subIDs = { 10 } },
        { name = "Enchanting",    nativeSubID = 12, subIDs = { 12 } },
        { name = "Other",         nativeSubID = 0, subIDs = { 0, 11 } },
    }},
    { name = "Ammo", locKey = "BROWSE_CAT_AMMO", classID = 6, subs = {
        { name = "Arrow",  nativeSubID = 2, subIDs = { 2 } },
        { name = "Bullet", nativeSubID = 3, subIDs = { 3 } },
    }},
    { name = "Recipes", locKey = "BROWSE_CAT_RECIPES", classID = 9, subs = {
        { name = "Book",                 nativeSubID = 0, subIDs = { 0 } },
        { name = "Leatherworking",       nativeSubID = 1, subIDs = { 1 } },
        { name = "Tailoring",            nativeSubID = 2, subIDs = { 2 } },
        { name = "Engineering",          nativeSubID = 3, subIDs = { 3 } },
        { name = "Blacksmithing",        nativeSubID = 4, subIDs = { 4 } },
        { name = "Cooking",              nativeSubID = 5, subIDs = { 5 } },
        { name = "Alchemy",              nativeSubID = 6, subIDs = { 6 } },
        { name = "First Aid (Health)",   nativeSubID = 7, subIDs = { 7 } },
        { name = "Enchanting",           nativeSubID = 8, subIDs = { 8 } },
        { name = "Fishing",              nativeSubID = 9, subIDs = { 9 } },
        { name = "Jewelcrafting",        nativeSubID = 10, subIDs = { 10 } },
    }},
    { name = "Quest Items",   locKey = "BROWSE_CAT_QUEST_ITEMS", classID = 12 },
    { name = "Miscellaneous", locKey = "BROWSE_CAT_MISC", classID = 15, subs = {
        { name = "Junk",           nativeSubID = 0, subIDs = { 0 } },
        { name = "Reagent",        nativeSubID = 1, subIDs = { 1 } },
        { name = "Companion Pets", nativeSubID = 2, subIDs = { 2 } },
        { name = "Holiday",        nativeSubID = 3, subIDs = { 3 } },
        { name = "Mount",          nativeSubID = 5, subIDs = { 5 } },
        { name = "Other",          nativeSubID = 4, subIDs = { 4 } },
    }},
}

-- ---- Rarity Colors ----
local RARITY_COLORS = {
    [0] = {0.62, 0.62, 0.62}, -- Poor
    [1] = {1.00, 1.00, 1.00}, -- Common
    [2] = {0.12, 1.00, 0.00}, -- Uncommon
    [3] = {0.00, 0.44, 0.87}, -- Rare
    [4] = {0.64, 0.21, 0.93}, -- Epic
    [5] = {1.00, 0.50, 0.00}, -- Legendary
}

-- ================================================================
-- SEARCH INDEX CACHES (three separate indices)
-- ================================================================
-- 1. PersonalIndex: All items from Auctionator.Database.db (Personal Scan tab)
-- 2. GuildIndex:    Only synced items with metadata (Guild Sync tab - stable)
-- 3. GuildIncoming: Staging buffer for new sync data (merged when ready)
-- ================================================================

local PersonalIndex = {}
local GuildIndex = {}
local NeutralIndex = {}
local GuildIncomingBuffer = {}
local NeutralIncomingBuffer = {}

local PersonalIndexReady = false
local PersonalIndexBuilding = false
local GuildIndexReady = false
local latestDirectBuilding = false
local latestDirectTicker = nil
local latestDirectCallbacks = {}
local NeutralIndexReady = false

-- Low RAM Latest cache (phase 2c). When Personal and Guild are released, this
-- merged table is all that stays resident for the Latest source. nil means it
-- must be rebuilt from both indexes.
local LatestCache = nil
local function MarkLatestStale()
    LatestCache = nil
end
local function LatestIsReady()
    return LatestCache ~= nil or (PersonalIndexReady and GuildIndexReady)
end
local function GetLatestIndex()
    if not LatestCache then
        LatestCache = MarketSync.MergeLatestIndex(PersonalIndex, GuildIndex)
    end
    return LatestCache
end
-- O(1) read-only lookup for tooltips and price queries. Never builds Latest
-- or loads any source index; returns nil when Latest is not resident.
function MarketSync.GetLatestCachedEntry(dbKey)
    if not LatestCache or dbKey == nil then return nil end
    local entry = LatestCache[dbKey]
    if type(entry) == "table" and (entry.price or 0) > 0 then
        return entry
    end
    return nil
end
-- Declared before the release function, which wipes it. A later "local" would
-- leave the release function writing to a global that is nil.
local PersonalDirtyKeys = {}
-- True while a source was freed after building Latest (Low RAM); its rows live on in Latest.
local PersonalReleasedForLatest, GuildReleasedForLatest = false, false
-- Background resolution tracking. Declared here, before the release
-- function, for the same reason as PersonalDirtyKeys.
local PersonalPending = {}    -- { dbKey = itemID }
local GuildPending = {}       -- { dbKey = itemID }
local NeutralPending = {}     -- { dbKey = itemID }
local PersonalTotal, PersonalResolved = 0, 0
local GuildTotal, GuildResolved = 0, 0
local NeutralTotal, NeutralResolved = 0, 0

-- While Personal or Guild is released for Latest (Low RAM), Latest is the only
-- copy of their rows in memory. New scan and sync rows are merged into it
-- directly instead of discarding it: a rebuild from the released (empty)
-- indexes would leave Latest empty.
local function LatestHoldsReleased()
    return LatestCache ~= nil and (PersonalReleasedForLatest or GuildReleasedForLatest)
end
local function MergeIntoLatest(dbKey, entry, allowEqual)
    if not (LatestCache and dbKey) then return end
    if type(entry) ~= "table" or (entry.price or 0) <= 0 then return end
    local current = LatestCache[dbKey]
    local newer = MarketSync.IsLatestEntryNewer
    if not current or (newer and newer(entry, current)) or not newer
        or (allowEqual and entry.exactTime and current.exactTime and entry.exactTime == current.exactTime) then
        LatestCache[dbKey] = entry
    end
end
local LatestPersonalQueue = {}
local latestQueueScheduled = false

-- Low RAM mode with "keep Main tab source loaded": the source the Main tab
-- shows (latest, personal or guild) stays built; everything else stays
-- on demand. Returns the kept source, or nil.
function MarketSync.LowRamKeptSource()
    if not (MarketSyncDB and MarketSyncDB.LowRamMode and MarketSyncDB.LowRamKeepMain) then return nil end
    local source = MarketSyncDB.MainSource or "latest"
    if source ~= "personal" and source ~= "guild" then source = "latest" end
    return source
end

-- True when Low RAM mode should leave this index unbuilt until it is needed.
-- Building Latest needs Personal and Guild, so keeping Latest builds both.
-- Low RAM option: keep the Guild index loaded on its own, separate from the
-- Main tab source. Guild sync reads saved guild data directly and never needs
-- this index; the option only makes the Guild page open instantly.
function MarketSync.LowRamKeepsGuild()
    return MarketSyncDB and MarketSyncDB.LowRamMode and MarketSyncDB.LowRamKeepGuild == true or false
end

function MarketSync.IsLowRamDeferred(source)
    if not (MarketSyncDB and MarketSyncDB.LowRamMode) then return false end
    if source == "guild" and MarketSync.LowRamKeepsGuild and MarketSync.LowRamKeepsGuild() then return false end
    local kept = MarketSync.LowRamKeptSource()
    if kept == source then return false end
    if kept == "latest" and (source == "personal" or source == "guild") then return false end
    return true
end

-- Low RAM: keep only the merged Latest index. Personal and Guild are released
-- and load again on demand when a source needs them, except a source kept
-- loaded for the Main tab. Returns true if released.
function MarketSync.ReleaseSourceIndexesForLowRam()
    if not (MarketSyncDB and MarketSyncDB.LowRamMode) then return false end
    if not (PersonalIndexReady and GuildIndexReady) then return false end
    local kept = MarketSync.LowRamKeptSource()
    GetLatestIndex()
    -- New tables, not wipe(): a wiped Lua table keeps its allocated slots, so
    -- the memory would never come back. Latest keeps the entries it uses.
    if kept ~= "personal" then
        PersonalIndex, PersonalDirtyKeys, PersonalPending = {}, {}, {}
        PersonalIndexReady, PersonalTotal, PersonalResolved = false, 0, 0
        PersonalReleasedForLatest = true
    end
    if kept ~= "guild" and not (MarketSync.LowRamKeepsGuild and MarketSync.LowRamKeepsGuild()) then
        GuildIndex, GuildPending = {}, {}
        GuildIndexReady, GuildTotal, GuildResolved = false, 0, 0
        GuildReleasedForLatest = true
    end
    MarketSync.CollectFreedMemory()
    return true
end

-- A full collection over a large heap can stall a frame, so during combat only
-- an incremental step runs; the normal collector finishes the work later.
function MarketSync.CollectFreedMemory()
    if InCombatLockdown and InCombatLockdown() then
        collectgarbage("step", 0)
        return false
    end
    collectgarbage("collect")
    return true
end
local IndexCallbacks = {}

-- Tracking for background resolution
local personalRefreshScheduled = false
local browsePanels = setmetatable({}, { __mode = "k" })
local unresolvedBrowseEntries = {}
local GuildIncomingCount = 0
local NeutralIncomingCount = 0
local GuildSyncActive = false
local NeutralSyncActive = false

-- Global trackers for cache rebuilding so they can be safely cancelled
local activeBuildTicker = nil
local activePeriodicRetry = nil
local activeRetryFrame = nil

-- ================================================================
-- RARITY HEX COLORS (for reconstructing item links from cache)
-- ================================================================
local RARITY_HEX = {
    [0] = "ff9d9d9d", -- Poor
    [1] = "ffffffff", -- Common
    [2] = "ff1eff00", -- Uncommon
    [3] = "ff0070dd", -- Rare
    [4] = "ffa335ee", -- Epic
    [5] = "ffff8000", -- Legendary
}

-- ================================================================
-- HELPER: Build an index entry from a dbKey + itemID
-- Returns the entry table or nil if item data isn't cached yet
-- Uses persistent ItemInfoCache to avoid repeated server requests
-- ================================================================
local function BuildIndexEntry(dbKey, itemID, data, sourceMode, allowFallback)
    local name, link, rarity, ilvl, minLevel, icon, classID, subClassID
    local isPlaceholder = false
    local suffixText
    local suffixID = type(dbKey) == "string" and tonumber(dbKey:match("^p:%d+:(%-?%d+)$")) or nil
    if type(dbKey) == "string" then
        suffixText = dbKey:match("^gr:%d+:(.+)$")
            or dbKey:match("^g:%d+:(.+)$")
            or dbKey:match("/([%w%s%-%'\"]+)$")
    end

    -- 1. Try in-memory / SavedVariables cache first (instant, zero lag)
    local cached
    if MarketSync.GetValidatedItemInfoCacheEntry then
        cached = MarketSync.GetValidatedItemInfoCacheEntry(itemID)
    elseif MarketSyncDB and type(MarketSyncDB.ItemInfoCache) == "table" then
        cached = MarketSyncDB.ItemInfoCache[itemID]
    end
    if cached and cached.n then
        name = cached.n
        rarity = cached.r or 1
        ilvl = cached.i or 0
        minLevel = cached.m or 0
        icon = cached.ic
        classID = cached.c
        subClassID = cached.s
        -- Reconstruct item link from cached data
        local hex = RARITY_HEX[rarity] or RARITY_HEX[1]
        link = "|c" .. hex .. "|Hitem:" .. itemID .. ":0:0:0:0:0:0:0:0:0:0:0:0|h[" .. name .. "]|h|r"
    else
        -- 2. Fall back to WoW API (may trigger server request)
        local itemType, itemSubType
        name, link, rarity, ilvl, minLevel, itemType, itemSubType, _, _, icon, _, classID, subClassID = MarketSync.GetItemInfo(itemID)
        if not name then
            if allowFallback then
                isPlaceholder = true
                name = "Item #" .. itemID
                rarity = 1
                ilvl = 0
                minLevel = 0
                icon = 134400
                classID = 0
                subClassID = 0
            else
                return nil
            end
        end

        -- 3. Write through to persistent cache for future sessions
        if MarketSyncDB and name and not isPlaceholder then
            if not MarketSyncDB.ItemInfoCache then
                MarketSyncDB.ItemInfoCache = {}
            end
            local cacheEntry = {
                n = name, r = rarity, i = ilvl, m = minLevel,
                ic = icon, c = classID, s = subClassID,
            }
            if not MarketSync.IsValidItemInfoCacheEntry or MarketSync.IsValidItemInfoCacheEntry(cacheEntry) then
                MarketSyncDB.ItemInfoCache[itemID] = cacheEntry
            end
        end
    end

    if not name then return nil end

    local itemLinkString = "item:" .. itemID
    if suffixID and suffixID ~= 0 then
        itemLinkString = string.format("item:%d:0:0:0:0:0:%d:0", itemID, suffixID)
        local variantName, variantLink, variantRarity, variantIlvl = MarketSync.GetItemInfo(itemLinkString)
        if variantName then
            name = variantName
            link = variantLink or link
            rarity = variantRarity or rarity
            ilvl = variantIlvl or ilvl
        else
            suffixText = "Variant " .. tostring(suffixID)
        end
    end

    -- Keep random-enchant suffixes searchable/visible in Personal+Guild browse results.
    local displayName = name
    if suffixText and suffixText ~= "" then
        local lowerName = name:lower()
        local lowerSuffix = suffixText:lower()
        if not lowerName:find(lowerSuffix, 1, true) then
            displayName = name .. " " .. suffixText
        end
    end

    local hex = RARITY_HEX[rarity] or RARITY_HEX[1]
    local validLink = link
    if not isPlaceholder and (not validLink or not validLink:find("item:%d+:")) then
        local _, realLink = MarketSync.GetItemInfo(itemID)
        if realLink and realLink:find("item:%d+:") then
            validLink = realLink
        end
    end
    if not validLink then
        local fullItemString = suffixID and suffixID ~= 0
            and string.format("item:%d:0:0:0:0:0:%d:0:0:0:0:0:0", itemID, suffixID)
            or string.format("item:%d:0:0:0:0:0:0:0:0:0:0:0:0", itemID)
        validLink = "|c" .. hex .. "|H" .. fullItemString .. "|h[" .. displayName .. "]|h|r"
    end
    link = validLink

    local price = 0
    local dbDay = MarketSync.GetCurrentScanDay()
    if type(data) == "table" then
        price = data.m or 0
        dbDay = data.d or dbDay
    elseif type(data) == "number" then
        price = data
    end

    local age = nil
    local meta = MarketSyncDB and MarketSync.GetRealmDB().ItemMetadata and MarketSync.GetRealmDB().ItemMetadata[dbKey]
    local source = "Personal"
    local exactTime = nil

    local dayStr = tostring(dbDay)
    if sourceMode == "personal" then
        -- Offline mirrored personal data { m, d }
        local currentDay = MarketSync.GetCurrentScanDay()
        age = math.max(0, currentDay - dbDay)
        if age == 0 or (type(age) == "number" and age < 1) then
            exactTime = tonumber(data.observedAt)
        end
    elseif sourceMode == "neutral" then
        local currentDay = MarketSync.GetCurrentScanDay()
        age = math.max(0, currentDay - dbDay)
        local nmeta = MarketSyncDB and MarketSync.GetRealmDB().NeutralMeta and MarketSync.GetRealmDB().NeutralMeta[dbKey]
        source = (nmeta and nmeta.source) or "Neutral"
        exactTime = (nmeta and nmeta.time) or (MarketSyncDB and MarketSync.GetRealmDB().NeutralScanTime)
    else
        -- Active live database (Provider or Auctionator)
        age = MarketSync.GetAuctionAge and MarketSync.GetAuctionAge(dbKey)
        if age == nil and Auctionator and Auctionator.Database and Auctionator.Database.GetPriceAge then
            age = Auctionator.Database:GetPriceAge(dbKey)
        end
        
        -- Check snapshot from Provider if available
        if MarketSync.Provider and MarketSync.Provider.GetSnapshot then
            local snap = MarketSync.Provider.GetSnapshot(dbKey)
            if snap and snap.seenAt then
                exactTime = snap.seenAt
            end
        end

        local isToday = (age == 0) or (type(age) == "number" and (age < 1 or math.floor(age) == 0))

        -- Determine source by checking per-day metadata first
        if meta and meta.days and meta.days[dayStr] then
            local daySource, dayTime = MarketSync.UnpackMetaDay and MarketSync.UnpackMetaDay(meta.days[dayStr])
            source = daySource or "Guild"
            exactTime = dayTime or exactTime
        elseif isToday then
            -- If it was scanned today and we have NO sync metadata for today, it must be personal.
            source = "Personal"
            if not exactTime and MarketSyncDB and MarketSync.GetRealmDB().PersonalScanTime then
                exactTime = MarketSync.GetRealmDB().PersonalScanTime
            end
        elseif meta then
            -- Fallback for older sync data that might only have top-level metadata
            source = meta.lastSource or meta.source or "Guild"
            exactTime = meta.lastTime or meta.time or exactTime
        end
        
        -- Final override for Personal scans today even if meta exists (belt and suspenders)
        if source == "Personal" and isToday and MarketSyncDB and MarketSync.GetRealmDB().PersonalScanTime then
            if not exactTime then
                exactTime = MarketSync.GetRealmDB().PersonalScanTime
            end
        end
    end

    if sourceMode ~= "neutral" then
        local record = type(data) == "table" and data or {}
        if MarketSync.IsWebAuctionRecord and MarketSync.IsWebAuctionRecord(record) then
            source = "Web"
            exactTime = tonumber(record.t) or exactTime
        elseif sourceMode ~= "personal" and record.source then
            source = record.source
        end
        exactTime = tonumber(record.observedAt)
            or (record.latestBucket and MarketSync.ScanDayToTimestamp
                and (MarketSync.ScanDayToTimestamp(math.floor(record.latestBucket / 48)) + record.latestBucket % 48 * 1800))
            or exactTime
        if exactTime then age = math.max(0, time() - exactTime) / 86400 end
    end
    local entry = {
        name = displayName, nameLower = FoldSearchText(displayName), link = link,
        rarity = rarity or 1, ilvl = ilvl or 0, minLevel = minLevel or 0,
        icon = icon, classID = classID, subClassID = subClassID,
        price = price, age = age, dbKey = dbKey, itemID = itemID,
        source = source, exactTime = exactTime,
        hasMeta = (source ~= "Personal"),
        isPlaceholder = isPlaceholder,
    }
    if isPlaceholder then
        local entries = unresolvedBrowseEntries[itemID]
        if not entries then
            entries = setmetatable({}, { __mode = "k" })
            unresolvedBrowseEntries[itemID] = entries
        end
        entries[entry] = true
    end
    return entry
end

-- LATE BROWSE ITEM RESOLUTION: placeholders remain eligible after bulk retries stop.
-- Only process IDs reported loaded or explicitly hovered, never the whole DB.
local loadedBrowseIDs = {}
local browseResolveScheduled = false
local function ScheduleBrowseItemResolution(itemID)
    itemID = tonumber(itemID)
    if not itemID or not unresolvedBrowseEntries[itemID] then return end
    loadedBrowseIDs[itemID] = true
    if browseResolveScheduled or not C_Timer or not C_Timer.After then return end
    browseResolveScheduled = true
    local function Step()
        local checked, changed = 0, false
        while checked < 20 do
            local id = next(loadedBrowseIDs)
            if not id then break end
            local entries = unresolvedBrowseEntries[id]
            local entry = entries and next(entries)
            if not entry then
                loadedBrowseIDs[id] = nil
                unresolvedBrowseEntries[id] = nil
            else
                entries[entry] = nil
                checked = checked + 1
                local resolved = BuildIndexEntry(entry.dbKey, id, { m = entry.price }, "personal", false)
                if resolved then
                    -- Mutate in place so index and existing result references both update.
                    for _, key in ipairs({ "name", "nameLower", "link", "rarity", "ilvl",
                        "minLevel", "icon", "classID", "subClassID" }) do
                        entry[key] = resolved[key]
                    end
                    entry.isPlaceholder = false
                    changed = true
                else
                    -- No immediate retry loop for invalid or still-unavailable IDs.
                    entries[entry] = true
                    loadedBrowseIDs[id] = nil
                end
            end
        end
        if changed then
            for panel in pairs(browsePanels) do
                if panel:IsShown() and panel.UpdateResults then panel:UpdateResults() end
            end
        end
        if next(loadedBrowseIDs) then C_Timer.After(0.1, Step)
        else browseResolveScheduled = false end
    end
    C_Timer.After(0.1, Step)
end

local browseItemEvents = CreateFrame("Frame")
browseItemEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
pcall(browseItemEvents.RegisterEvent, browseItemEvents, "ITEM_DATA_LOAD_RESULT")
browseItemEvents:SetScript("OnEvent", function(_, _, itemID, success)
    if success ~= false then ScheduleBrowseItemResolution(itemID) end
end)

-- ================================================================
-- PARSE ITEM ID from a dbKey
-- ================================================================
local function ParseItemID(dbKey)
    if MarketSync.ParseItemIDFromDBKey then
        return MarketSync.ParseItemIDFromDBKey(dbKey)
    end
    return tonumber((tostring(dbKey)):match("(%d+)"))
end

-- ================================================================
function MarketSync.InvalidateIndexCache()
    if MarketSync.LowRamKeptSource and MarketSync.LowRamKeptSource() and C_Timer and C_Timer.After then
        C_Timer.After(2, function() MarketSync.PreloadKeptSource() end)
    end
    MarkLatestStale()
    wipe(unresolvedBrowseEntries)
    wipe(loadedBrowseIDs)
    PersonalIndexReady = false
    GuildIndexReady = false
    NeutralIndexReady = false
    PersonalIndexBuilding = false
    latestDirectBuilding = false
    wipe(latestDirectCallbacks)
    if latestDirectTicker then latestDirectTicker:Cancel(); latestDirectTicker = nil end
    -- New tables, not wipe(): a wiped Lua table keeps its allocated slots.
    PersonalIndex, GuildIndex, NeutralIndex = {}, {}, {}
    wipe(GuildIncomingBuffer)
    wipe(NeutralIncomingBuffer)
    PersonalPending = {}
    PersonalDirtyKeys = {}
    personalRefreshScheduled = false
    GuildPending, NeutralPending = {}, {}
    PersonalReleasedForLatest, GuildReleasedForLatest = false, false
    PersonalTotal = 0
    GuildTotal = 0
    NeutralTotal = 0
    PersonalResolved = 0
    GuildResolved = 0
    NeutralResolved = 0
    GuildIncomingCount = 0
    NeutralIncomingCount = 0
    GuildSyncActive = false
    NeutralSyncActive = false

    -- Cancel any active background build processes
    if activeBuildTicker then activeBuildTicker:Cancel(); activeBuildTicker = nil end
    if activePeriodicRetry then activePeriodicRetry:Cancel(); activePeriodicRetry = nil end
    if activeRetryFrame then
        activeRetryFrame:UnregisterAllEvents()
        activeRetryFrame:SetScript("OnEvent", nil)
        activeRetryFrame = nil
    end
end

-- The row the Guild page shows for one item: your scan when it is newer than
-- the guild sync data (ties keep your scan), otherwise the guild row. Data Pack
-- rows never show on the Guild page. Returns the row and the index mode.
function MarketSync.GetGuildViewRow(dbKey)
    local realmDB = MarketSync.GetRealmDB()
    local guild = realmDB.GuildData and realmDB.GuildData[dbKey]
    local personal = realmDB.PersonalData and realmDB.PersonalData[dbKey]
    if type(personal) ~= "table" or personal.source == "Data Pack" or not ((tonumber(personal.m) or 0) > 0) then
        personal = nil
    end
    if type(guild) ~= "table" or not ((tonumber(guild.m) or 0) > 0) then
        if guild and not personal then return guild, "guild" end
        guild = nil
    end
    if personal and guild then
        local timeOf = MarketSync.GetEntryObservedTime
        if (timeOf(guild) or 0) > (timeOf(personal) or 0) then return guild, "guild" end
        return personal, "personal"
    end
    if personal then return personal, "personal" end
    return guild, "guild"
end

-- Auctionator provides the exact keys changed by a scan. Refresh only those
-- personal rows; guild and neutral indices are independent of that source.
local function ProcessPersonalDirtyKeys()
    if PersonalIndexBuilding then
        personalRefreshScheduled = false
        return
    end
    local store = MarketSync.GetRealmDB() and MarketSync.GetRealmDB().PersonalData or {}
    local processed = 0
    while processed < 50 do
        local dbKey = next(PersonalDirtyKeys)
        if not dbKey then break end
        PersonalDirtyKeys[dbKey] = nil
        local itemID = ParseItemID(dbKey)
        local wasKnown = PersonalIndex[dbKey] ~= nil or PersonalPending[dbKey] ~= nil
        local wasResolved = PersonalIndex[dbKey] ~= nil
        local data = store[dbKey]
        local entry = data and itemID and BuildIndexEntry(dbKey, itemID, data, "personal") or nil
        PersonalIndex[dbKey] = entry
        PersonalPending[dbKey] = data and itemID and not entry and itemID or nil
        local isKnown = PersonalIndex[dbKey] ~= nil or PersonalPending[dbKey] ~= nil
        if isKnown ~= wasKnown then PersonalTotal = PersonalTotal + (isKnown and 1 or -1) end
        if (entry ~= nil) ~= wasResolved then PersonalResolved = PersonalResolved + (entry and 1 or -1) end
        -- Patch Latest in place instead of discarding it for a full rebuild.
        if LatestCache and data and itemID then
            MergeIntoLatest(dbKey, entry or BuildLatestEntry(dbKey, itemID, data, "personal"), true)
        end
        -- A new scan can make your row the newest on the Guild page too.
        if GuildIndexReady and itemID then
            local row, viewMode = MarketSync.GetGuildViewRow(dbKey)
            if row then
                local guildEntry = BuildIndexEntry(dbKey, itemID, row, viewMode)
                if guildEntry then
                    if not GuildIndex[dbKey] then GuildTotal, GuildResolved = GuildTotal + 1, GuildResolved + 1 end
                    GuildIndex[dbKey] = guildEntry
                end
            end
        end
        processed = processed + 1
    end
    if next(PersonalDirtyKeys) then
        if C_Timer and C_Timer.After then C_Timer.After(0, ProcessPersonalDirtyKeys)
        else ProcessPersonalDirtyKeys() end
        return
    end
    personalRefreshScheduled = false
    for panel in pairs(browsePanels) do
        if panel.dataSource == "personal" and panel.IsShown and panel:IsShown() and panel.RunSearch then
            panel:RunSearch()
        end
    end
end

-- An entry for Latest. Like the full build's last pass, an item the client
-- has not cached yet gets a placeholder name now and is requested for later.
local function BuildLatestEntry(dbKey, itemID, data, mode)
    local entry = BuildIndexEntry(dbKey, itemID, data, mode)
    if entry then return entry end
    if MarketSync.RequestItemData then MarketSync.RequestItemData(itemID) end
    return BuildIndexEntry(dbKey, itemID, data, mode, true)
end

-- Builds queued personal rows into Latest in small batches (Low RAM, Personal released).
local function ProcessLatestPersonalQueue()
    local store = MarketSync.GetRealmDB() and MarketSync.GetRealmDB().PersonalData or {}
    local processed = 0
    while processed < 50 do
        local dbKey = next(LatestPersonalQueue)
        if not dbKey then break end
        LatestPersonalQueue[dbKey] = nil
        local itemID = ParseItemID(dbKey)
        local data = store[dbKey]
        if data and itemID then
            MergeIntoLatest(dbKey, BuildLatestEntry(dbKey, itemID, data, "personal"), true)
        end
        processed = processed + 1
    end
    if next(LatestPersonalQueue) then
        if C_Timer and C_Timer.After then C_Timer.After(0, ProcessLatestPersonalQueue)
        else ProcessLatestPersonalQueue() end
        return
    end
    latestQueueScheduled = false
    for panel in pairs(browsePanels) do
        if panel.dataSource == "latest" and panel.IsShown and panel:IsShown() and panel.RunSearch then
            panel:RunSearch()
        end
    end
end

function MarketSync.RefreshPersonalBrowseIndexKeys(keys)
    if type(keys) == "table" and LatestCache ~= nil and not PersonalIndexBuilding then
        -- Update Latest in place so a single-item scan refreshes tooltips and
        -- the Latest tab without discarding Latest or rebuilding source indexes.
        for dbKey in pairs(keys) do LatestPersonalQueue[dbKey] = true end
        if not latestQueueScheduled and next(LatestPersonalQueue) then
            latestQueueScheduled = true
            if C_Timer and C_Timer.After then C_Timer.After(0, ProcessLatestPersonalQueue)
            else ProcessLatestPersonalQueue() end
        end
        if not PersonalIndexReady then return true end
    end
    if type(keys) ~= "table" then return false end
    if not PersonalIndexReady and not PersonalIndexBuilding then
        MarkLatestStale()
        return true
    end
    for dbKey in pairs(keys) do PersonalDirtyKeys[dbKey] = true end
    if PersonalIndexReady and not PersonalIndexBuilding and not personalRefreshScheduled and next(PersonalDirtyKeys) then
        personalRefreshScheduled = true
        if C_Timer and C_Timer.After then C_Timer.After(0, ProcessPersonalDirtyKeys)
        else ProcessPersonalDirtyKeys() end
    end
    return true
end

-- ================================================================
-- CACHE SUSPENSION LOGIC
-- ================================================================
function MarketSync.CanBuildCache()
    if not MarketSyncDB then return true end
    if not MarketSyncDB.AllowCacheInCombat and InCombatLockdown and InCombatLockdown() then return false end

    if IsInInstance then
        local inInstance, instanceType = IsInInstance()
        if inInstance then
            if instanceType == "raid" and not MarketSyncDB.AllowCacheInRaid then return false end
            if instanceType == "party" and not MarketSyncDB.AllowCacheInDungeon then return false end
            if instanceType == "pvp" and not MarketSyncDB.AllowCacheInPvP then return false end
            if instanceType == "arena" and not MarketSyncDB.AllowCacheInArena then return false end
        end
    end
    return true
end

-- ================================================================
-- BUILD ALL INDICES (runs once, populates Personal + Guild)
-- ================================================================
local function BuildSearchIndex(callback)
    if PersonalIndexReady and GuildIndexReady and NeutralIndexReady then
        if callback then callback() end
        return
    end
    -- Low RAM leaves sources deferred on purpose. When nothing is requested and
    -- nothing else needs building, do not start a new build pass.
    if not PersonalIndexBuilding then
        local function Needed(ready, source, forced)
            return (not ready) and (forced or not MarketSync.IsLowRamDeferred(source))
        end
        local needed = Needed(PersonalIndexReady, "personal", MarketSync.ForcePersonal)
            or Needed(GuildIndexReady, "guild", MarketSync.ForceGuild)
            or Needed(NeutralIndexReady, "neutral", MarketSync.ForceNeutral)
        if not needed then
            if callback then callback() end
            return
        end
    end
    if callback then table.insert(IndexCallbacks, callback) end
    if PersonalIndexBuilding then return end
    PersonalIndexBuilding = true

    -- Read cache speed preset
    local speedLevel = (MarketSyncDB and MarketSyncDB.CacheSpeed) or 2
    local preset = MarketSync.CacheSpeedPresets[speedLevel] or MarketSync.CacheSpeedPresets[2]

    PersonalTotal = 0
    PersonalResolved = 0
    GuildTotal = 0
    GuildResolved = 0
    NeutralTotal = 0
    NeutralResolved = 0

    local co = coroutine.create(function()
        local liveStore = MarketSync.GetRealmDB().GuildData
            or (Auctionator and Auctionator.Database and Auctionator.Database.db)
        if not liveStore and not (MarketSyncDB and MarketSync.GetRealmDB().PersonalData) then
            PersonalIndexReady = true; GuildIndexReady = true; NeutralIndexReady = true
            PersonalIndexBuilding = false
            return
        end
        local count = 0
        local totalProcessed = 0
        local currentYieldLimit = 5 -- Start very slow to let UI render first frame instantly
        if MarketSync.LogCacheEvent then
            MarketSync.LogCacheEvent("|cff00ff00[Start]|r Index build started. Personal + Guild + Neutral caches queued.")
        end

        -- 1. BUILD PERSONAL CACHE
        if MarketSyncDB and MarketSync.GetRealmDB().PersonalData then
            if MarketSync.IsLowRamDeferred("personal") and not PersonalIndexReady and not MarketSync.ForcePersonal then
                if MarketSync.LogCacheEvent then
                    MarketSync.LogCacheEvent("|cffffff00[Personal]|r On-Demand enabled (Low RAM). Skipping Personal index build.")
                end
            elseif not PersonalIndexReady then
                for dbKey, data in pairs(MarketSync.GetRealmDB().PersonalData) do
                    local itemID = ParseItemID(dbKey)
                    if itemID then
                        PersonalTotal = PersonalTotal + 1
                        local entry = BuildIndexEntry(dbKey, itemID, data, "personal")
                        if entry then
                            PersonalIndex[dbKey] = entry
                            PersonalResolved = PersonalResolved + 1
                        else
                            PersonalPending[dbKey] = itemID
                        end
                    end
                    count = count + 1
                    totalProcessed = totalProcessed + 1
                    if count >= currentYieldLimit then
                        if MarketSync.LogCacheEvent then
                            MarketSync.LogCacheEvent(string.format("|cffff8800[Personal]|r Processed %d / ~%d entries (%d resolved, %d pending)", totalProcessed, PersonalTotal, PersonalResolved, PersonalTotal - PersonalResolved))
                        end
                        coroutine.yield()
                        count = 0
                        currentYieldLimit = preset.yieldEvery
                    end
                end
                PersonalIndexReady = true
                MarketSync.ForcePersonal = nil
            end
        else
            PersonalIndexReady = true
        end

        if MarketSync.LogCacheEvent then
            MarketSync.LogCacheEvent(string.format("|cff00ff00[Personal Done]|r %d items resolved, %d pending item data loads.", PersonalResolved, PersonalTotal - PersonalResolved))
        end

        -- 2. BUILD GUILD SYNC CACHE
        if MarketSync.IsLowRamDeferred("guild") and not GuildIndexReady and not MarketSync.ForceGuild then
            if MarketSync.LogCacheEvent then
                MarketSync.LogCacheEvent("|cff88aaff[Guild]|r On-Demand enabled (Low RAM). Skipping Guild index build.")
            end
        elseif liveStore and not GuildIndexReady then
            -- Guild page: each item shows your scan when it is newer than the
            -- guild sync data, otherwise the guild data. Your scans are no longer
            -- copied into GuildData, so items only you scanned come from Personal.
            local realmGuild = MarketSync.GetRealmDB().GuildData
            local guildKeys = {}
            for dbKey in pairs(liveStore) do guildKeys[#guildKeys + 1] = dbKey end
            if liveStore == realmGuild then
                for dbKey, row in pairs(MarketSync.GetRealmDB().PersonalData or {}) do
                    if liveStore[dbKey] == nil and type(row) == "table" and row.source ~= "Data Pack" then
                        guildKeys[#guildKeys + 1] = dbKey
                    end
                end
            end
            for _, dbKey in ipairs(guildKeys) do
                local data, viewMode = liveStore[dbKey], "guild"
                if liveStore == realmGuild then data, viewMode = MarketSync.GetGuildViewRow(dbKey) end
                local price = (type(data) == "table" and data.m) or (data and data.latest and data.latest.minUnitPrice)
                if price and price > 0 then
                    local itemID = ParseItemID(dbKey) or (data.key and data.key.itemID)
                    if itemID then
                        GuildTotal = GuildTotal + 1
                        local entry = BuildIndexEntry(dbKey, itemID, data, viewMode)
                        if entry then
                            GuildIndex[dbKey] = entry
                            GuildResolved = GuildResolved + 1
                        else
                            GuildPending[dbKey] = itemID
                        end
                    end
                end
                count = count + 1
                totalProcessed = totalProcessed + 1
                if count >= currentYieldLimit then
                    if MarketSync.LogCacheEvent then
                        MarketSync.LogCacheEvent(string.format("|cff88aaff[Guild]|r Processed %d entries so far (%d resolved).", totalProcessed, GuildResolved))
                    end
                    coroutine.yield()
                    count = 0
                    currentYieldLimit = preset.yieldEvery
                end
            end
            GuildIndexReady = true
            MarketSync.ForceGuild = nil
        end

        -- 3. BUILD NEUTRAL CACHE
        if MarketSync.IsLowRamDeferred("neutral") and not NeutralIndexReady and not MarketSync.ForceNeutral then
            if MarketSync.LogCacheEvent then
                MarketSync.LogCacheEvent("|cff00ccff[Neutral]|r On-Demand enabled (Low RAM). Skipping Neutral index build.")
            end
        elseif not NeutralIndexReady then
            if MarketSyncDB and MarketSync.GetRealmDB().NeutralData then
                for dbKey, data in pairs(MarketSync.GetRealmDB().NeutralData) do
                    local itemID = ParseItemID(dbKey)
                    if itemID then
                        NeutralTotal = NeutralTotal + 1
                        local entry = BuildIndexEntry(dbKey, itemID, data, "neutral")
                        if entry then
                            NeutralIndex[dbKey] = entry
                            NeutralResolved = NeutralResolved + 1
                        else
                            NeutralPending[dbKey] = itemID
                        end
                    end
                    count = count + 1
                    totalProcessed = totalProcessed + 1
                    if count >= currentYieldLimit then
                        if MarketSync.LogCacheEvent then
                            MarketSync.LogCacheEvent(string.format("|cff00ccff[Neutral]|r Processed %d entries so far (%d resolved).", totalProcessed, NeutralResolved))
                        end
                        coroutine.yield()
                        count = 0
                        currentYieldLimit = preset.yieldEvery
                    end
                end
            end
            NeutralIndexReady = true
            MarketSync.ForceNeutral = nil
        end

        -- Final pass complete
        PersonalIndexBuilding = false
        if PersonalIndexReady and next(PersonalDirtyKeys) and not personalRefreshScheduled then
            personalRefreshScheduled = true
            C_Timer.After(0, ProcessPersonalDirtyKeys)
        end
        local pPending, gPending, nPending = 0, 0, 0
        for _ in pairs(PersonalPending) do pPending = pPending + 1 end
        for _ in pairs(GuildPending) do gPending = gPending + 1 end
        for _ in pairs(NeutralPending) do nPending = nPending + 1 end
        if MarketSync.LogCacheEvent then
            if pPending + gPending + nPending > 0 then
                MarketSync.LogCacheEvent(string.format("|cff00ff00[Pass 1 Done]|r Personal: %d/%d (%d pending). Guild: %d/%d (%d pending). Neutral: %d/%d (%d pending).", PersonalResolved, PersonalTotal, pPending, GuildResolved, GuildTotal, gPending, NeutralResolved, NeutralTotal, nPending))
            else
                MarketSync.LogCacheEvent(string.format("|cff00ff00[Done]|r Index build complete. Personal: %d items. Guild: %d items. Neutral: %d items.", PersonalResolved, GuildResolved, NeutralResolved))
            end
        end
        MarkLatestStale()
        -- A source requested while this pass was already running was passed by
        -- the pass. Run one more pass for it and keep the callbacks waiting, so
        -- they only fire once the requested source is actually ready.
        local pendingForce = (MarketSync.ForcePersonal and not PersonalIndexReady)
            or (MarketSync.ForceGuild and not GuildIndexReady)
            or (MarketSync.ForceNeutral and not NeutralIndexReady)
        if pendingForce then
            C_Timer.After(0, function() BuildSearchIndex() end)
            return
        end
        for _, cb in ipairs(IndexCallbacks) do cb() end
        wipe(IndexCallbacks)
    end)

    -- Build ticker runs fast (0.01s) so items resolve quickly during first pass.
    -- CPU load per tick is controlled by preset.yieldEvery, not ticker speed.
    -- Cancel the previous pass's ticker first. Each ticker must cancel itself
    -- (not whichever ticker is current), or a finished pass can stop the next one.
    if activeBuildTicker then activeBuildTicker:Cancel() end
    local ticker
    ticker = C_Timer.NewTicker(0.01, function()
        if not MarketSync.CanBuildCache() then return end
        if coroutine.status(co) == "dead" then
            ticker:Cancel()
            if activeBuildTicker == ticker then activeBuildTicker = nil end
            return
        end
        local ok, err = coroutine.resume(co)
        if not ok then
            print("|cffff0000[MarketSync] Index error:|r", err)
            ticker:Cancel()
            if activeBuildTicker == ticker then activeBuildTicker = nil end
            -- Reopen the build. Left set, PersonalIndexBuilding would make every
            -- later load return early (so its callbacks never fire) and would stop
            -- the Low RAM idle purge until /reload. Waiting callbacks are dropped
            -- rather than run, so a repeating error cannot loop; the next load retries.
            PersonalIndexBuilding = false
            MarketSync.ForcePersonal, MarketSync.ForceGuild, MarketSync.ForceNeutral = nil, nil, nil
            wipe(IndexCallbacks)
        end
    end)
    activeBuildTicker = ticker

    -- ================================================================
    -- BACKGROUND RETRY: Resolve pending items from both caches
    -- ================================================================
    -- BACKGROUND RETRY: Resolve pending items from all caches
    -- ================================================================
    if activeRetryFrame then activeRetryFrame:UnregisterAllEvents() end
    activeRetryFrame = CreateFrame("Frame")
    local retryBatchSize = preset.batchSize
    local retryTimer = nil
    local pendingRetryAttempts = {}

    local function ProcessPendingBatch(forceFallback)
        local processed = 0
        local personalRemove = {}
        local guildRemove = {}
        local neutralRemove = {}
        local pStore = MarketSyncDB and MarketSync.GetRealmDB().PersonalData
        local nStore = MarketSyncDB and MarketSync.GetRealmDB().NeutralData
        local gStore = MarketSync.GetRealmDB().GuildData
            or (Auctionator and Auctionator.Database and Auctionator.Database.db)

        -- Resolve Personal pending
        for dbKey, itemID in pairs(PersonalPending) do
            if processed >= retryBatchSize then break end
            local data = (pStore and pStore[dbKey]) or (gStore and gStore[dbKey])
            if data then
                pendingRetryAttempts[dbKey] = (pendingRetryAttempts[dbKey] or 0) + 1
                local allowFallback = forceFallback or (pendingRetryAttempts[dbKey] > 8)
                local entry = BuildIndexEntry(dbKey, itemID, data, "personal", allowFallback)
                if entry then
                    PersonalIndex[dbKey] = entry
                    PersonalResolved = PersonalResolved + 1
                    table.insert(personalRemove, dbKey)

                    -- Also resolve guild if pending
                    if GuildPending[dbKey] then
                        GuildIndex[dbKey] = entry
                        GuildResolved = GuildResolved + 1
                        table.insert(guildRemove, dbKey)
                    end
                end
            else
                table.insert(personalRemove, dbKey)
            end
            processed = processed + 1
        end

        -- Resolve Guild pending (for items not in Personal)
        for dbKey, itemID in pairs(GuildPending) do
            if processed >= retryBatchSize then break end
            if not PersonalPending[dbKey] then -- Skip if already checked above
                local data = (gStore and gStore[dbKey]) or (pStore and pStore[dbKey])
                if data then
                    pendingRetryAttempts[dbKey] = (pendingRetryAttempts[dbKey] or 0) + 1
                    local allowFallback = forceFallback or (pendingRetryAttempts[dbKey] > 8)
                    local entry = BuildIndexEntry(dbKey, itemID, data, "guild", allowFallback)
                    if entry then
                        GuildIndex[dbKey] = entry
                        GuildResolved = GuildResolved + 1
                        table.insert(guildRemove, dbKey)
                    end
                else
                    table.insert(guildRemove, dbKey)
                end
                processed = processed + 1
            end
        end

        -- Resolve Neutral pending from isolated neutral store
        for dbKey, itemID in pairs(NeutralPending) do
            if processed >= retryBatchSize then break end
            local data = nStore and nStore[dbKey]
            if data then
                pendingRetryAttempts[dbKey] = (pendingRetryAttempts[dbKey] or 0) + 1
                local allowFallback = forceFallback or (pendingRetryAttempts[dbKey] > 8)
                local entry = BuildIndexEntry(dbKey, itemID, data, "neutral", allowFallback)
                if entry then
                    NeutralIndex[dbKey] = entry
                    NeutralResolved = NeutralResolved + 1
                    table.insert(neutralRemove, dbKey)
                end
            else
                table.insert(neutralRemove, dbKey)
            end
            processed = processed + 1
        end

        for _, key in ipairs(personalRemove) do PersonalPending[key] = nil; pendingRetryAttempts[key] = nil end
        for _, key in ipairs(guildRemove) do GuildPending[key] = nil; pendingRetryAttempts[key] = nil end
        for _, key in ipairs(neutralRemove) do NeutralPending[key] = nil; pendingRetryAttempts[key] = nil end

        return processed, #personalRemove + #guildRemove + #neutralRemove
    end

    local resolveDelay = preset.resolveDelay or 0.5
    activeRetryFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    activeRetryFrame:SetScript("OnEvent", function(self, event, itemID, success)
        if not MarketSync.CanBuildCache() then return end
        if retryTimer then return end
        retryTimer = C_Timer.NewTimer(resolveDelay, function()
            retryTimer = nil
            if not MarketSync.CanBuildCache() then return end
            local checked, resolved = ProcessPendingBatch(false)

            if resolved > 0 and MarketSync.LogCacheEvent then
                MarketSync.LogCacheEvent(string.format("|cff88aaff[Async Resolve]|r Fetched %d items from WoW server.", resolved))
            end

            -- Check if all items are resolved
            local pRemaining, gRemaining, nRemaining = 0, 0, 0
            for _ in pairs(PersonalPending) do pRemaining = pRemaining + 1 end
            for _ in pairs(GuildPending) do gRemaining = gRemaining + 1 end
            for _ in pairs(NeutralPending) do nRemaining = nRemaining + 1 end
            if pRemaining == 0 and gRemaining == 0 and nRemaining == 0 then
                self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
                if MarketSyncDB and MarketSyncDB.DebugMode then
                    print("|cFF00FF00[MarketSync]|r Index complete: Personal " .. PersonalResolved .. "/" .. PersonalTotal ..
                        ", Guild " .. GuildResolved .. "/" .. GuildTotal ..
                        ", Neutral " .. NeutralResolved .. "/" .. NeutralTotal)
                end
                if MarketSync.LogCacheEvent then
                    MarketSync.LogCacheEvent("|cff00ff00[Done]|r All pending items resolved successfully.")
                end
            end
        end)
    end)

    -- Periodic retry for missed events
    local periodicCycleCount = 0
    if activePeriodicRetry then activePeriodicRetry:Cancel() end
    activePeriodicRetry = C_Timer.NewTicker(preset.interval, function()
        if not MarketSync.CanBuildCache() then return end
        local pRemaining, gRemaining, nRemaining = 0, 0, 0
        for _ in pairs(PersonalPending) do pRemaining = pRemaining + 1 end
        for _ in pairs(GuildPending) do gRemaining = gRemaining + 1 end
        for _ in pairs(NeutralPending) do nRemaining = nRemaining + 1 end

        if pRemaining == 0 and gRemaining == 0 and nRemaining == 0 then
            activePeriodicRetry:Cancel()
            activePeriodicRetry = nil
            return
        end

        periodicCycleCount = periodicCycleCount + 1
        local forceFallback = (periodicCycleCount >= 6)

        local requested = 0
        for dbKey, itemID in pairs(PersonalPending) do
            if requested >= preset.requests then break end
            MarketSync.RequestItemData(itemID)
            requested = requested + 1
        end
        for dbKey, itemID in pairs(GuildPending) do
            if requested >= preset.requests then break end
            if not PersonalPending[dbKey] then
                MarketSync.RequestItemData(itemID)
                requested = requested + 1
            end
        end
        for dbKey, itemID in pairs(NeutralPending) do
            if requested >= preset.requests then break end
            MarketSync.RequestItemData(itemID)
            requested = requested + 1
        end

        ProcessPendingBatch(forceFallback)
    end)
end

-- ================================================================
-- GUILD INCOMING BUFFER: Staging area for active sync data
-- New items from sync land here, not in GuildIndex directly
-- ================================================================

-- Called by sync module when a new sync session starts
function MarketSync.BeginGuildSync()
    GuildSyncActive = true
    GuildIncomingCount = 0
    wipe(GuildIncomingBuffer)
    if MarketSyncDB and MarketSyncDB.DebugMode then
        print("|cFF00FF00[MarketSync]|r Guild sync started - buffering incoming data")
    end
end

-- Called by sync module for each item received during sync
function MarketSync.AddToGuildIncoming(dbKey)
    if not GuildIndexReady then
        -- Guild released for Latest (Low RAM): put the synced row straight into Latest.
        if GuildReleasedForLatest and LatestHoldsReleased() then
            local data = MarketSync.GetRealmDB().GuildData and MarketSync.GetRealmDB().GuildData[dbKey]
            local itemID = ParseItemID(dbKey)
            if data and itemID then
                MergeIntoLatest(dbKey, BuildLatestEntry(dbKey, itemID, data, "guild"))
            end
        end
        return  -- Index hasn't been built yet
    end
    local liveStore = MarketSync.GetRealmDB().GuildData
        or (Auctionator and Auctionator.Database and Auctionator.Database.db)
    if not liveStore then return end

    local data, viewMode = liveStore[dbKey], "guild"
    -- A synced row only replaces your scan on the Guild page when it is newer.
    if liveStore == MarketSync.GetRealmDB().GuildData then data, viewMode = MarketSync.GetGuildViewRow(dbKey) end
    if not data then return end

    local itemID = ParseItemID(dbKey)
    if not itemID then return end

    local entry = BuildIndexEntry(dbKey, itemID, data, viewMode)
    if entry then
        if GuildSyncActive then
            -- Route to incoming buffer
            GuildIncomingBuffer[dbKey] = entry
            GuildIncomingCount = GuildIncomingCount + 1
        else
            -- No active sync, update guild index directly
            local isNewGuild = not GuildIndex[dbKey]
            GuildIndex[dbKey] = entry
            if isNewGuild then
                GuildTotal = GuildTotal + 1
                GuildResolved = GuildResolved + 1
            end
        end
    else
        -- Not cached yet, request it
        if GuildSyncActive then
            -- Mark for incoming resolution
            GuildPending[dbKey] = itemID
        end
        MarketSync.RequestItemData(itemID)
    end
end

-- Called when sync session ends â€” merge incoming buffer into live Guild index
function MarketSync.CommitGuildSync()
    -- A released Guild index merged its sync rows into Latest as they arrived.
    if not (GuildReleasedForLatest and LatestHoldsReleased()) then MarkLatestStale() end
    local merged = 0
    local removed = 0
    for dbKey, entry in pairs(GuildIncomingBuffer) do
        if entry then
            GuildIndex[dbKey] = entry
            merged = merged + 1
        else
            -- entry is false -> Removal
            if GuildIndex[dbKey] then
                GuildIndex[dbKey] = nil
                removed = removed + 1
            end
        end
    end

    -- Recount guild totals
    GuildTotal = 0
    GuildResolved = 0
    for _ in pairs(GuildIndex) do
        GuildTotal = GuildTotal + 1
        GuildResolved = GuildResolved + 1
    end

    GuildSyncActive = false
    GuildIncomingCount = 0
    wipe(GuildIncomingBuffer)

    -- Invalidate CachedScanStats so the next ADV re-counts from the live database.
    -- This is the critical handoff point: new items are now in the Auctionator DB,
    -- so any pre-sync cached count is definitively stale.
    if MarketSyncDB then MarketSync.GetRealmDB().CachedScanStats = nil end

    if MarketSync.LogCacheEvent then
        MarketSync.LogCacheEvent(string.format("|cff88aaff[Guild Commit]|r Merged %d items, removed %d. Guild index now %d items total.", merged, removed, GuildTotal))
    end

    if MarketSyncDB and MarketSyncDB.DebugMode then
        print("|cFF00FF00[MarketSync]|r Guild sync committed: " .. merged .. " items merged, " .. removed .. " items removed, " .. GuildTotal .. " total guild items")
    end
end

function MarketSync.BeginNeutralSync()
    NeutralSyncActive = true
    NeutralIncomingCount = 0
    wipe(NeutralIncomingBuffer)
    if MarketSync.LogCacheEvent then
        MarketSync.LogCacheEvent("|cff00ccff[Neutral]|r Neutral sync started - buffering incoming data.")
    end
end

function MarketSync.AddToNeutralIncoming(dbKey)
    if not NeutralIndexReady then return end
    local ndata = MarketSync.GetRealmDB().NeutralData and MarketSync.GetRealmDB().NeutralData[dbKey]
    if not ndata then return end

    local itemID = ParseItemID(dbKey)
    if not itemID then return end

    local entry = BuildIndexEntry(dbKey, itemID, ndata, "neutral")
    if entry then
        if NeutralSyncActive then
            NeutralIncomingBuffer[dbKey] = entry
            NeutralIncomingCount = NeutralIncomingCount + 1
        else
            local isNew = not NeutralIndex[dbKey]
            NeutralIndex[dbKey] = entry
            if isNew then
                NeutralTotal = NeutralTotal + 1
                NeutralResolved = NeutralResolved + 1
            end
        end
    else
        NeutralPending[dbKey] = itemID
        MarketSync.RequestItemData(itemID)
    end
end

function MarketSync.CommitNeutralSync()
    local merged = 0
    local removed = 0
    for dbKey, entry in pairs(NeutralIncomingBuffer) do
        if entry then
            NeutralIndex[dbKey] = entry
            merged = merged + 1
        else
            if NeutralIndex[dbKey] then
                NeutralIndex[dbKey] = nil
                removed = removed + 1
            end
        end
    end

    NeutralTotal = 0
    NeutralResolved = 0
    for _ in pairs(NeutralIndex) do
        NeutralTotal = NeutralTotal + 1
        NeutralResolved = NeutralResolved + 1
    end

    NeutralSyncActive = false
    NeutralIncomingCount = 0
    wipe(NeutralIncomingBuffer)

    if MarketSync.LogCacheEvent then
        MarketSync.LogCacheEvent(string.format("|cff00ccff[Neutral Commit]|r Merged %d items, removed %d. Neutral index now %d items.", merged, removed, NeutralTotal))
    end
end

-- ================================================================
-- STATUS API for UI
-- ================================================================
MarketSync.GetIndexStatus = function()
    local pPending, gPending, nPending = 0, 0, 0
    local latestCount = 0
    if LatestCache then for _ in pairs(LatestCache) do latestCount = latestCount + 1 end end
    for _ in pairs(PersonalPending) do pPending = pPending + 1 end
    for _ in pairs(GuildPending) do gPending = gPending + 1 end
    for _ in pairs(NeutralPending) do nPending = nPending + 1 end
    return {
        personalReady = PersonalIndexReady,
        personalBuilding = PersonalIndexBuilding,
        personalTotal = PersonalTotal,
        personalResolved = PersonalResolved,
        personalPending = pPending,
        guildReady = GuildIndexReady,
        guildBuilding = PersonalIndexBuilding, -- single build pipeline drives both caches
        guildTotal = GuildTotal,
        guildResolved = GuildResolved,
        guildPending = gPending,
        guildSyncActive = GuildSyncActive,
        guildIncoming = GuildIncomingCount,
        neutralReady = NeutralIndexReady,
        neutralBuilding = PersonalIndexBuilding,
        neutralTotal = NeutralTotal,
        neutralResolved = NeutralResolved,
        neutralPending = nPending,
        neutralSyncActive = NeutralSyncActive,
        neutralIncoming = NeutralIncomingCount,
        latestReady = LatestCache ~= nil,
        latestBuilding = latestDirectBuilding,
        latestCount = latestCount,
        personalReleased = PersonalReleasedForLatest and not PersonalIndexReady,
        guildReleased = GuildReleasedForLatest and not GuildIndexReady,
        lowRam = (MarketSyncDB and MarketSyncDB.LowRamMode) == true,
    }
end

-- Processing consumes only rows already resolved by the throttled Browse
-- index build. Never hand it the raw Auctionator DB or pending item IDs.
MarketSync.GetProcessingIndexSources = function()
    -- Low RAM keeps only the merged Latest index once it is built. It already
    -- holds the newest Personal or Guild row per item, so Processing reads it.
    if LatestCache ~= nil and not (PersonalIndexReady and GuildIndexReady) then
        return LatestCache, nil
    end
    if PersonalIndexBuilding or latestDirectBuilding or (not PersonalIndexReady and not GuildIndexReady) then return nil end
    return PersonalIndexReady and PersonalIndex or {}, GuildIndexReady and GuildIndex or nil
end

-- Expose for use by Frame module and startup trigger
MarketSync.BuildSearchIndex = BuildSearchIndex

local function StyleModernPillButton(btn, text, isGold)
    if not btn then return btn end
    if type(text) == "boolean" and isGold == nil then
        isGold = text
        text = nil
    end
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        if isGold then
            btn:SetBackdropColor(MarketSync.GetThemeColor("hover"))
            btn:SetBackdropBorderColor(0.85, 0.70, 0.20, 0.95)
        else
            btn:SetBackdropColor(MarketSync.GetThemeColor("header"))
            btn:SetBackdropBorderColor(MarketSync.GetThemeColor("headerBorder"))
        end
    end
    local fs = btn.GetFontString and btn:GetFontString()
    if not fs and btn.CreateFontString and btn.SetFontString then
        fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER", 0, 0)
        btn:SetFontString(fs)
    end
    if fs and fs.SetTextColor then
        if isGold then
            fs:SetTextColor(1.0, 0.88, 0.35)
        else
            fs:SetTextColor(0.90, 0.85, 0.75)
        end
    end
    if (type(text) == "string" or type(text) == "number") and btn.SetText then btn:SetText(text) end
    if btn.HookScript then
        btn:HookScript("OnEnter", function(self)
            if self.SetBackdropColor then
                if isGold then
                    self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    self:SetBackdropBorderColor(1.0, 0.88, 0.30, 1.0)
                else
                    self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    self:SetBackdropBorderColor(0.95, 0.78, 0.25, 0.95)
                end
            end
            local s = self.GetFontString and self:GetFontString()
            if s and s.SetTextColor then s:SetTextColor(1.0, 0.90, 0.40) end
        end)
        btn:HookScript("OnLeave", function(self)
            if self.SetBackdropColor then
                if isGold then
                    self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    self:SetBackdropBorderColor(0.85, 0.70, 0.20, 0.95)
                else
                    self:SetBackdropColor(MarketSync.GetThemeColor("header"))
                    self:SetBackdropBorderColor(MarketSync.GetThemeColor("headerBorder"))
                end
            end
            local s = self.GetFontString and self:GetFontString()
            if s and s.SetTextColor then
                if isGold then
                    s:SetTextColor(1.0, 0.88, 0.35)
                else
                    s:SetTextColor(0.90, 0.85, 0.75)
                end
            end
        end)
    end
    return btn
end

-- ================================================================
-- CREATE BROWSE PANEL
-- ================================================================
function MarketSync.CreateBrowsePanel(parent, dataSourceName)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints(parent)
    panel.dataSource = dataSourceName
    browsePanels[panel] = true
    local nativeStyle = MarketSync.IsForeverAuctionStyle and MarketSync.IsForeverAuctionStyle()
    local isLegacyBrowse = MarketSync.IsLegacyUITheme and MarketSync.IsLegacyUITheme()
    local createNativeControl = MarketSync.CreateForeverAuctionControl

    -- --- Search Bar (matches native AH search bar alignment) ---
    if isLegacyBrowse then
        local nameLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 80, -38)
        nameLabel:SetText("Name")
        panel.nameLabel = nameLabel
    end

    local searchBox = (createNativeControl and createNativeControl("EditBox", panel, "SearchBoxTemplate"))
        or CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    searchBox:SetSize(isLegacyBrowse and 180 or 220, isLegacyBrowse and 18 or 20)
    searchBox:SetPoint("TOPLEFT", panel, "TOPLEFT", 80, isLegacyBrowse and -52 or -46)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        panel:RunSearch()
    end)
    panel.searchBox = searchBox

    if MarketSync.RegisterLinkAwareEditBox then
        MarketSync.RegisterLinkAwareEditBox(searchBox, {
            onInsertLink = function(box, text)
                local itemName = text and text:match("%[(.-)%]")
                if itemName and itemName ~= "" then
                    box:SetText(itemName)
                    box:ClearFocus()
                    panel:RunSearch()
                    return true
                end
                return false
            end
        })
    end

    -- Search Button (right side on Classic to match BrowseSearchButton)
    local searchBtn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    searchBtn:SetSize(isLegacyBrowse and 80 or 84, isLegacyBrowse and 21 or 22)
    if isLegacyBrowse then
        searchBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -44, -38)
    else
        searchBtn:SetPoint("LEFT", searchBox, "RIGHT", 8, 0)
    end
    searchBtn:SetText("Search")
    searchBtn:SetScript("OnClick", function() panel:RunSearch() end)

    -- Reset Button (above category sidebar on Classic to match BrowseResetButton)
    local resetBtn = (createNativeControl and createNativeControl("Button", panel, "UIMenuButtonStretchTemplate"))
        or CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    resetBtn:SetSize(isLegacyBrowse and 82 or 74, 22)
    if isLegacyBrowse then
        resetBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 37, -79)
    else
        resetBtn:SetPoint("LEFT", searchBtn, "RIGHT", 6, 0)
    end
    resetBtn:SetText("Reset")
    resetBtn:SetScript("OnClick", function()
        searchBox:SetText("")
        panel.activeCategory = nil
        panel.activeSubCategory = nil
        panel.activeSubClassID = nil
        panel.activeSubIDs = nil
        panel.expandedCategory = nil
        panel.expandedSubCategory = nil
        panel.minLevelFilter = nil
        panel.maxLevelFilter = nil
        panel.rarityFilter = nil
        panel.groupByCategory = false
        if panel.RefreshAdvancedFilters then panel:RefreshAdvancedFilters() end
        panel:RebuildFilters()
        panel:RunSearch()
    end)

    -- These filters operate on cached item metadata, so they work for personal,
    -- guild, and neutral results without issuing extra AH or item-info queries.
    local nativeFilter = createNativeControl and createNativeControl("Button", panel, "UIMenuButtonStretchTemplate")
    local filterBtn = nativeFilter or CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    filterBtn:SetSize(isLegacyBrowse and 80 or 76, 22)
    if isLegacyBrowse then
        filterBtn:SetPoint("LEFT", searchBox, "RIGHT", 14, 0)
    else
        filterBtn:SetPoint("LEFT", resetBtn, "RIGHT", 6, 0)
    end
    filterBtn:SetText("Filter")
    if nativeFilter then
        if filterBtn.SetNormalFontObject then filterBtn:SetNormalFontObject(GameFontNormalSmall) end
        local arrow = filterBtn:CreateTexture(nil, "ARTWORK")
        arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        arrow:SetSize(10, 12)
        arrow:SetPoint("RIGHT", -5, 0)
    end

    local filterPopup = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    filterPopup:SetSize(205, 269)
    filterPopup:SetPoint("TOPLEFT", filterBtn, "BOTTOMLEFT", 0, -3)
    filterPopup:SetFrameStrata("DIALOG")
    filterPopup:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    filterPopup:SetBackdropColor(MarketSync.GetThemeColor("dialog"))
    filterPopup:SetBackdropBorderColor(MarketSync.GetThemeColor("border"))
    filterPopup:Hide()
    filterBtn:SetScript("OnClick", function()
        if filterPopup:IsShown() then filterPopup:Hide() else filterPopup:Show() end
    end)

    local levelLabel = filterPopup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    levelLabel:SetPoint("TOPLEFT", 12, -12)
    levelLabel:SetText("Required level")
    local function MakeLevelBox(x)
        local box = CreateFrame("EditBox", nil, filterPopup, "InputBoxTemplate")
        box:SetSize(52, 19)
        box:SetPoint("TOPLEFT", x, -30)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        return box
    end
    local minBox = MakeLevelBox(14)
    local maxBox = MakeLevelBox(91)
    local levelDash = filterPopup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    levelDash:SetPoint("LEFT", minBox, "RIGHT", 8, 0)
    levelDash:SetText("-")

    local rarityLabel = filterPopup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rarityLabel:SetPoint("TOPLEFT", 12, -59)
    rarityLabel:SetText(BrowseL("BROWSE_RARITY", "Rarity"))
    local rarityNames = { "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary", "Artifact" }
    local rarityChecks = {}
    local function ApplyAdvancedFilters()
        panel.minLevelFilter = tonumber(minBox:GetText())
        panel.maxLevelFilter = tonumber(maxBox:GetText())
        panel.rarityFilter = {}
        local selected = 0
        for quality, check in ipairs(rarityChecks) do
            if check:GetChecked() then
                panel.rarityFilter[quality - 1] = true
                selected = selected + 1
            end
        end
        if selected == #rarityChecks then panel.rarityFilter = nil end
        panel:RunSearch()
    end
    minBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    maxBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    minBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); ApplyAdvancedFilters() end)
    maxBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); ApplyAdvancedFilters() end)
    minBox:SetScript("OnEditFocusLost", ApplyAdvancedFilters)
    maxBox:SetScript("OnEditFocusLost", ApplyAdvancedFilters)
    for quality, name in ipairs(rarityNames) do
        local check = CreateFrame("CheckButton", nil, filterPopup, "UICheckButtonTemplate")
        check:SetSize(20, 20)
        check:SetPoint("TOPLEFT", 9, -75 - (quality - 1) * 23)
        check:SetChecked(true)
        local label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", check, "RIGHT", 3, 0)
        local nativeQName = _G["ITEM_QUALITY" .. (quality - 1) .. "_DESC"]
        label:SetText((type(nativeQName) == "string" and nativeQName ~= "") and nativeQName or name)
        local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality - 1]
        if color then label:SetTextColor(color.r, color.g, color.b) end
        check:SetScript("OnClick", ApplyAdvancedFilters)
        rarityChecks[quality] = check
    end
    local groupCheck = CreateFrame("CheckButton", nil, filterPopup, "UICheckButtonTemplate")
    groupCheck:SetSize(20, 20)
    groupCheck:SetPoint("TOPLEFT", 9, -239)
    local groupLabel = groupCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    groupLabel:SetPoint("LEFT", groupCheck, "RIGHT", 3, 0)
    groupLabel:SetText(BrowseL("BROWSE_GROUP_CATEGORY", "Group by category"))
    groupCheck:SetScript("OnClick", function(self)
        panel.groupByCategory = self:GetChecked() == true
        panel:RunSearch()
    end)
    function panel:RefreshAdvancedFilters()
        minBox:SetText(self.minLevelFilter and tostring(self.minLevelFilter) or "")
        maxBox:SetText(self.maxLevelFilter and tostring(self.maxLevelFilter) or "")
        for quality, check in ipairs(rarityChecks) do
            check:SetChecked(not self.rarityFilter or self.rarityFilter[quality - 1] == true)
        end
        groupCheck:SetChecked(self.groupByCategory == true)
    end

    -- --- CATEGORY SIDEBAR & RESULTS INSETS ---
    local isLegacyFilters = isLegacyBrowse
    local filterBtnHeight = isLegacyFilters and 20 or FILTER_HEIGHT
    local SIDEBAR_WIDTH = isLegacyFilters and 159 or 156
    local SIDEBAR_HEIGHT = isLegacyFilters and 306 or 335
    local filterStride = filterBtnHeight + ((nativeStyle or isLegacyFilters) and 0 or 2)
    local categoryInset = MarketSync.CreateModernInset and MarketSync.CreateModernInset(
        panel, isLegacyFilters and 21 or 20, isLegacyFilters and -103 or -75, SIDEBAR_WIDTH, SIDEBAR_HEIGHT, "controls")
    panel.categoryInset = categoryInset

    local tableInset = MarketSync.CreateModernInset and MarketSync.CreateModernInset(
        panel, isLegacyFilters and 186 or 182, isLegacyFilters and -103 or -75, isLegacyFilters and 624 or 630, isLegacyFilters and 306 or 335, "results")
    panel.tableInset = tableInset

    if isLegacyFilters then
        -- Let the native Classic UI-AuctionFrame-Browse-* stone wells frame the
        -- category list and results table directly without extra inset borders.
        for _, ins in ipairs({ categoryInset, tableInset }) do
            if ins then
                ins._marketSyncSkipTheme = true
                if ins.SetBackdropColor then ins:SetBackdropColor(0, 0, 0, 0) end
                if ins.SetBackdropBorderColor then ins:SetBackdropBorderColor(0, 0, 0, 0) end
                if ins.topHighlight and ins.topHighlight.Hide then ins.topHighlight:Hide() end
            end
        end
    end

    -- Modern vertical scrollbar for results table matching native AH
    local tableScrollBar
    if MarketSync.CreateModernTableScrollBar and tableInset then
        tableScrollBar = MarketSync.CreateModernTableScrollBar(panel, tableInset, function(newPage)
            panel.page = newPage
            panel:UpdateResults()
        end, 8, isLegacyFilters and -2 or -24, isLegacyFilters and 2 or 10)
        panel.tableScrollBar = tableScrollBar
        tableScrollBar:AttachMouseWheel(tableInset)
    end

    -- Modern slim scrollbar matching native Auction House client
    local scrollName = "MarketSyncBrowse" .. tostring(dataSourceName or "Scan") .. "FilterScroll"
    local filterScroll = CreateFrame("ScrollFrame", scrollName, panel, "UIPanelScrollFrameTemplate")
    filterScroll:SetPoint("TOPLEFT", categoryInset or panel, "TOPLEFT", isLegacyFilters and 0 or 2, isLegacyFilters and -2 or -3)
    filterScroll:SetSize(isLegacyFilters and 138 or (SIDEBAR_WIDTH - 22), isLegacyFilters and 302 or (SIDEBAR_HEIGHT - 8))
    local filterChild = CreateFrame("Frame")
    filterChild:SetSize(isLegacyFilters and 138 or (SIDEBAR_WIDTH - 22), 800)
    filterScroll:SetScrollChild(filterChild)
    if MarketSync.SkinModernScrollBar then
        MarketSync.SkinModernScrollBar(filterScroll, 8, isLegacyFilters and 2 or 4)
    end
    filterScroll:EnableMouseWheel(true)
    filterScroll:SetScript("OnMouseWheel", function(self, delta)
        local step = filterStride * 3
        local current = self:GetVerticalScroll()
        local maxScroll = self:GetVerticalScrollRange()
        local newVal = current - (delta * step)
        newVal = math.max(0, math.min(newVal, maxScroll))
        self:SetVerticalScroll(newVal)
    end)
    panel.filterScroll = filterScroll
    panel.filterChild = filterChild
    panel.filterButtons = {}
    panel.expandedCategory = nil
    panel.expandedSubCategory = nil
    panel.activeSubCategory = nil
    panel.activeSubClassID = nil
    local nativeCategoryButtons = {}

    local function MakeFilterButton(parentFrame, labelText, indent, yOff, btnWidth)
        local isSub = indent > 0
        if nativeStyle and createNativeControl and type(AuctionHouseFilterButton_SetUp) == "function" then
            local index = #panel.filterButtons + 1
            local native = nativeCategoryButtons[index]
                or createNativeControl("Button", parentFrame, "AuctionCategoryButtonTemplate")
            if native then
                nativeCategoryButtons[index] = native
                local ok = pcall(AuctionHouseFilterButton_SetUp, native, {
                    type = isSub and "subCategory" or "category", name = labelText, selected = false,
                })
                if ok then
                    native:SetSize(math.max(80, (btnWidth or 132) - indent), FILTER_HEIGHT)
                    native:ClearAllPoints()
                    native:SetPoint("TOPLEFT", 2 + indent, -yOff)
                    function native:SetSelected(selected)
                        self.isSelected = selected
                        self.SelectedTexture:SetShown(selected)
                    end
                    native:Show()
                    return native
                end
                native:Hide()
            end
        end

        local w = (btnWidth or 132)
        if indent > 0 and not isLegacyFilters then
            w = w - indent
        end
        local btn = CreateFrame("Button", nil, parentFrame)
        btn:SetSize(w, filterBtnHeight)
        btn:SetPoint("TOPLEFT", (indent > 0 and not isLegacyFilters) and (indent + 2) or 2, -yOff)

        local normalTex = btn:CreateTexture(nil, "BACKGROUND")
        local selectedTex = btn:CreateTexture(nil, "ARTWORK")
        local highlightTex = btn:CreateTexture(nil, "HIGHLIGHT")

        local selectionAtlas = isSub and "auctionhouse-nav-button-secondary-select" or "auctionhouse-nav-button-select"
        if nativeStyle then
            normalTex:SetTexture("Interface\\AuctionFrame\\UI-AuctionFrame-FilterBg")
            normalTex:SetTexCoord(0, 0.53125, 0, 0.625)
            if selectedTex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(selectionAtlas) then
                selectedTex:SetAtlas(selectionAtlas, false)
                selectedTex:SetBlendMode("ADD")
            else
                selectedTex:SetColorTexture(MarketSync.GetThemeColor("hover", 0.35))
            end
            highlightTex:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight")
            highlightTex:SetBlendMode("ADD")
            normalTex:SetAllPoints()
            selectedTex:SetAllPoints()
            highlightTex:SetAllPoints()
        elseif not isLegacyFilters and normalTex.SetAtlas
            and pcall(normalTex.SetAtlas, normalTex, isSub and "auctionhouse-nav-button-secondary" or "auctionhouse-nav-button") then
            normalTex:SetAllPoints()
            selectedTex:SetAtlas(selectionAtlas)
            selectedTex:SetAllPoints()
            highlightTex:SetAtlas(isSub and "auctionhouse-nav-button-secondary-highlight" or "auctionhouse-nav-button-highlight")
            highlightTex:SetAllPoints()
        else
            -- Authentic Classic Auction House category & subcategory artwork:
            -- Keep UI-AuctionFrame-FilterBg visible (0.45 alpha for subcategories)
            -- and use UI-Character-Tab-Highlight (ADD) for blue selection & hover.
            normalTex:SetTexture("Interface\\AuctionFrame\\UI-AuctionFrame-FilterBg")
            normalTex:SetTexCoord(0, 0.53125, 0, 0.625)
            if normalTex.SetAlpha then normalTex:SetAlpha(isSub and 0.45 or 1.0) end
            normalTex:SetAllPoints()

            selectedTex:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight")
            if selectedTex.SetBlendMode then selectedTex:SetBlendMode("ADD") end
            selectedTex:SetAllPoints()

            highlightTex:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight")
            if highlightTex.SetBlendMode then highlightTex:SetBlendMode("ADD") end
            highlightTex:SetAllPoints()
        end
        selectedTex:Hide()

        btn.NormalTexture = normalTex
        btn.SelectedTexture = selectedTex
        btn.HighlightTexture = highlightTex

        local text = btn:CreateFontString(nil, "OVERLAY", isSub and "GameFontHighlightSmall" or "GameFontNormalSmall")
        text:SetPoint("LEFT", btn, "LEFT", isSub and 14 or 8, 0)
        text:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        text:SetJustifyH("LEFT")
        if text.SetWordWrap then text:SetWordWrap(false) end
        text:SetText(labelText)
        btn.Text = text
        btn.text = text

        btn.SetSelected = function(self, isSelected)
            if isSelected then
                if self.SelectedTexture then self.SelectedTexture:Show() end
                if self.NormalTexture then
                    if nativeStyle or isLegacyFilters then
                        self.NormalTexture:Show()
                    else
                        self.NormalTexture:Hide()
                    end
                end
                local t = self.Text or self.text
                if t and t.SetTextColor then t:SetTextColor(1.0, 1.0, 1.0) end
            else
                if self.SelectedTexture then self.SelectedTexture:Hide() end
                if self.NormalTexture then self.NormalTexture:Show() end
                local t = self.Text or self.text
                if t and t.SetTextColor then
                    if isSub then
                        t:SetTextColor(0.85, 0.85, 0.85)
                    else
                        t:SetTextColor(1.0, 0.82, 0.0)
                    end
                end
            end
        end

        return btn
    end

    function panel:RebuildFilters()
        for _, b in ipairs(self.filterButtons) do b:Hide() end
        wipe(self.filterButtons)

        local btnWidth = isLegacyFilters and 136 or 132
        local y = isLegacyFilters and 0 or 2
        for _, cat in ipairs(CATEGORIES) do
            local catLabel = NativeClassLabel(cat.classID, cat.locKey, cat.name)
            local btn = MakeFilterButton(self.filterChild, catLabel, 0, y, btnWidth)
            btn.classID = cat.classID
            btn.isCategory = true
            local isCatSelected = (self.activeCategory == cat.classID and not self.activeSubCategory)
            btn:SetSelected(isCatSelected)

            btn:SetScript("OnClick", function()
                if self.activeCategory == cat.classID and self.activeSubCategory == nil then
                    -- Toggle OFF: Clear filter and collapse
                    self.activeCategory = nil
                    self.expandedCategory = nil
                    self.expandedSubCategory = nil
                    self.activeSubCategory = nil
                    self.activeSubClassID = nil
                    self.activeSubIDs = nil
                else
                    -- Toggle ON: Select and Expand
                    self.activeCategory = cat.classID
                    self.activeSubCategory = nil
                    self.activeSubClassID = nil
                    self.activeSubIDs = nil
                    self.expandedCategory = cat.classID
                    self.expandedSubCategory = nil
                end
                self:RebuildFilters()
                self:RunSearch()
            end)
            table.insert(self.filterButtons, btn)
            y = y + filterStride

            if self.expandedCategory == cat.classID and cat.subs then
                for _, sub in ipairs(cat.subs) do
                    local subLabel = (sub.nativeSubID ~= nil)
                        and NativeSubClassLabel(cat.classID, sub.nativeSubID, sub.name)
                        or sub.name
                    local sbtn = MakeFilterButton(self.filterChild, subLabel, 12, y, btnWidth)
                    sbtn.classID = cat.classID
                    sbtn.subIDs = sub.subIDs
                    local isSubSelected = (self.activeSubCategory == sub.name and self.activeCategory == cat.classID
                        and self.activeSubClassID == nil)
                    if not isSubSelected and sub.children and self.activeSubCategory == sub.name
                        and self.activeCategory == cat.classID then
                        for _, child in ipairs(sub.children) do
                            if child.subID == self.activeSubClassID then
                                isSubSelected = true
                                break
                            end
                        end
                    end
                    sbtn:SetSelected(isSubSelected)

                    sbtn:SetScript("OnClick", function()
                        if self.activeCategory == cat.classID and self.activeSubCategory == sub.name then
                            self.activeSubCategory = nil -- Toggle OFF (Revert to Parent)
                            self.activeSubClassID = nil
                            self.activeSubIDs = nil
                            self.expandedSubCategory = nil
                        else
                            self.activeCategory = cat.classID
                            self.activeSubCategory = sub.name
                            self.activeSubClassID = nil
                            self.activeSubIDs = sub.subIDs
                            self.expandedSubCategory = sub.children and sub.name or nil
                        end
                        self:RebuildFilters()
                        self:RunSearch()
                    end)
                    table.insert(self.filterButtons, sbtn)
                    y = y + filterStride

                    if sub.children and self.expandedSubCategory == sub.name then
                        for _, child in ipairs(sub.children) do
                            local childLabel = NativeSubClassLabel(cat.classID, child.nativeSubID, child.fallback)
                            local cbtn = MakeFilterButton(self.filterChild, childLabel, 24, y, btnWidth)
                            cbtn.classID = cat.classID
                            cbtn.subClassID = child.subID
                            cbtn:SetSelected(self.activeSubClassID == child.subID and self.activeCategory == cat.classID)
                            cbtn:SetScript("OnClick", function()
                                self.activeCategory = cat.classID
                                self.activeSubCategory = sub.name
                                self.activeSubClassID = child.subID
                                self.activeSubIDs = nil
                                self.expandedSubCategory = sub.name
                                self:RebuildFilters()
                                self:RunSearch()
                            end)
                            table.insert(self.filterButtons, cbtn)
                            y = y + filterStride
                        end
                    end
                end
            end
        end
        self.filterChild:SetHeight(math.max(y + 8, SIDEBAR_HEIGHT))
    end
    panel:RebuildFilters()

    -- --- SORTING STATE ---
    panel.sortField = "price"
    panel.sortAscending = true

    local function SortResults(field)
        if panel.sortField == field then
            panel.sortAscending = not panel.sortAscending
        else
            panel.sortField = field
            panel.sortAscending = true
        end
        panel:ApplySort()
        panel.page = 0
        panel:UpdateResults()
        for _, h in ipairs(panel.headerButtons) do
            if h.sortKey == field then
                if h.arrow then h.arrow:Show() end
                if h.label then h.label:SetTextColor(1, 0.82, 0) end
                if panel.sortAscending then
                    if h.arrow then h.arrow:SetTexCoord(0, 0.5625, 1.0, 0) end
                else
                    if h.arrow then h.arrow:SetTexCoord(0, 0.5625, 0, 1.0) end
                end
            else
                if h.arrow then h.arrow:Hide() end
                if h.label then h.label:SetTextColor(0.85, 0.85, 0.85) end
            end
        end
    end

    -- --- COLUMN HEADERS (matches Blizzard AH dark charcoal headers) ---
    local colDefs = {
        {name = "Item",    width = 275, sortKey = "rarity"},
        {name = "Lvl",     width = 42,  sortKey = "minLevel"},
        {name = "Price",   width = 100, sortKey = "price"},
        {name = "Age",     width = 58,  sortKey = nil},
        {name = "Src",     width = 55,  sortKey = nil},
        {name = "Seen",    width = 60,  sortKey = nil},
        {name = "",        width = isLegacyBrowse and 32 or 40, sortKey = nil},
    }
    local colX = isLegacyBrowse and 186 or 184
    local hdrH = isLegacyBrowse and 19 or 20
    local hdrY = isLegacyBrowse and -82 or -75
    panel.headerButtons = {}
    for i, col in ipairs(colDefs) do
        local hdr = MarketSync.CreateAHColumnHeader and MarketSync.CreateAHColumnHeader(panel, col.width, hdrH, col.name, col.sortKey, true)
        if not hdr then
            hdr = CreateFrame("Button", nil, panel, "BackdropTemplate")
            hdr:SetSize(col.width, hdrH)
            hdr.label = hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            hdr.label:SetPoint("LEFT", 6, 0)
            hdr.label:SetText(col.name)
        end
        hdr:SetPoint("TOPLEFT", panel, "TOPLEFT", colX, hdrY)
        hdr.sortKey = col.sortKey

        if col.sortKey == "price" then
            if hdr.arrow then
                hdr.arrow:Show()
                hdr.arrow:SetTexCoord(0, 0.5625, 1.0, 0)
            end
            if hdr.label then
                hdr.label:SetTextColor(1, 0.82, 0)
            end
        end

        if col.sortKey then
            hdr:SetScript("OnClick", function() SortResults(col.sortKey) end)
        end

        panel.headerButtons[i] = hdr
        colX = colX + col.width
    end

    -- --- Prev/Next Buttons (top-right on Classic matching BrowsePrev/NextPageButton, bottom-right on modern) ---
    panel.page = 0
    panel.currentResults = {}

    local prevBtn = CreateFrame("Button", nil, panel)
    prevBtn:SetSize(20, 20)
    if isLegacyBrowse then
        prevBtn:SetPoint("TOPLEFT", panel, "TOPLEFT", 660, -60)
        prevBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
        prevBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
        prevBtn:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled")
        prevBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        local prevLbl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        prevLbl:SetPoint("LEFT", prevBtn, "RIGHT", 2, 0)
        prevLbl:SetText("Prev")
        panel.prevLabel = prevLbl
    else
        prevBtn:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -48, 14)
        prevBtn:SetNormalTexture("Interface\\Buttons\\Arrow-Left-Up")
        prevBtn:SetPushedTexture("Interface\\Buttons\\Arrow-Left-Down")
        prevBtn:SetDisabledTexture("Interface\\Buttons\\Arrow-Left-Disabled")
        local pnt = prevBtn.GetNormalTexture and prevBtn:GetNormalTexture()
        if pnt and pnt.SetVertexColor then pnt:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
    end
    prevBtn:SetScript("OnClick", function()
        if panel.page > 0 then
            panel.page = panel.page - 1
            panel:UpdateResults()
        end
    end)
    panel.prevBtn = prevBtn

    local nextBtn = CreateFrame("Button", nil, panel)
    nextBtn:SetSize(20, 20)
    if isLegacyBrowse then
        nextBtn:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -60)
        nextBtn:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
        nextBtn:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
        nextBtn:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
        nextBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        local nextLbl = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nextLbl:SetPoint("RIGHT", nextBtn, "LEFT", -2, 0)
        nextLbl:SetText("Next")
        panel.nextLabel = nextLbl
    else
        nextBtn:SetPoint("LEFT", prevBtn, "RIGHT", 4, 0)
        nextBtn:SetNormalTexture("Interface\\Buttons\\Arrow-Right-Up")
        nextBtn:SetPushedTexture("Interface\\Buttons\\Arrow-Right-Down")
        nextBtn:SetDisabledTexture("Interface\\Buttons\\Arrow-Right-Disabled")
        local nnt = nextBtn.GetNormalTexture and nextBtn:GetNormalTexture()
        if nnt and nnt.SetVertexColor then nnt:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
    end
    nextBtn:SetScript("OnClick", function()
        local maxPage = math.floor(#panel.currentResults / NUM_RESULTS_TO_DISPLAY)
        if panel.page < maxPage then
            panel.page = panel.page + 1
            panel:UpdateResults()
        end
    end)
    panel.nextBtn = nextBtn

    -- Page text (in bottom bar)
    panel.pageText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    if isLegacyBrowse then
        panel.pageText:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -22, 17)
    else
        panel.pageText:SetPoint("RIGHT", prevBtn, "LEFT", -8, 0)
    end

    -- No results text
    panel.noResultsText = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    panel.noResultsText:SetPoint("TOP", panel, "TOP", 115, -200)
    panel.noResultsText:SetText("Search for items using the box above.")
    panel.noResultsText:Show()

    -- Low RAM notice card: shown in place of results while this tab's search
    -- list is not in memory. Load builds it; Memory Settings opens the options.
    local lowRamNotice = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    lowRamNotice:SetSize(440, 172)
    lowRamNotice:SetPoint("TOP", panel, "TOP", 115, -128)
    if lowRamNotice.SetBackdrop then
        lowRamNotice:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        if lowRamNotice.SetBackdropColor then
            lowRamNotice:SetBackdropColor(MarketSync.GetThemeColor("dialog"))
        end
        if lowRamNotice.SetBackdropBorderColor then
            lowRamNotice:SetBackdropBorderColor(MarketSync.GetThemeColor("border"))
        end
    end

    local lowRamIcon = lowRamNotice:CreateTexture(nil, "ARTWORK")
    lowRamIcon:SetSize(36, 36)
    lowRamIcon:SetPoint("TOPLEFT", lowRamNotice, "TOPLEFT", 20, -18)
    lowRamIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    if lowRamIcon.SetTexCoord then lowRamIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
    lowRamNotice.icon = lowRamIcon

    local lowRamTitle = lowRamNotice:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    lowRamTitle:SetPoint("TOPLEFT", lowRamIcon, "TOPRIGHT", 12, -1)
    lowRamTitle:SetPoint("RIGHT", lowRamNotice, "RIGHT", -20, 0)
    lowRamTitle:SetJustifyH("LEFT")
    lowRamTitle:SetText("Search list not loaded")
    lowRamNotice.title = lowRamTitle

    local lowRamText = lowRamNotice:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    lowRamText:SetPoint("TOPLEFT", lowRamTitle, "BOTTOMLEFT", 0, -5)
    lowRamText:SetPoint("RIGHT", lowRamNotice, "RIGHT", -20, 0)
    lowRamText:SetJustifyH("LEFT")
    lowRamText:SetTextColor(0.85, 0.82, 0.75)
    lowRamNotice.text = lowRamText
    lowRamNotice.desc = lowRamText

    local divider = lowRamNotice:CreateTexture(nil, "ARTWORK")
    divider:SetHeight(1)
    divider:SetPoint("TOPLEFT", lowRamNotice, "TOPLEFT", 20, -72)
    divider:SetPoint("TOPRIGHT", lowRamNotice, "TOPRIGHT", -20, -72)
    divider:SetColorTexture(MarketSync.GetThemeColor("headerBorder", 0.8))

    local lowRamStats = lowRamNotice:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    lowRamStats:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -9)
    lowRamStats:SetPoint("RIGHT", lowRamNotice, "RIGHT", -20, 0)
    lowRamStats:SetJustifyH("LEFT")
    lowRamNotice.stats = lowRamStats

    local lowRamHint = lowRamNotice:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    lowRamHint:SetPoint("TOPLEFT", lowRamStats, "BOTTOMLEFT", 0, -5)
    lowRamHint:SetPoint("RIGHT", lowRamNotice, "RIGHT", -20, 0)
    lowRamHint:SetJustifyH("LEFT")
    lowRamHint:SetText("Tooltips, scanning and Analytics work without loading. Loaded data is freed after 5 minutes unused.")
    lowRamNotice.hint = lowRamHint

    local BUTTON_W, BUTTON_H = 160, 24
    local btnLoad = CreateFrame("Button", nil, lowRamNotice, "UIPanelButtonTemplate")
    btnLoad:SetSize(BUTTON_W, BUTTON_H)
    btnLoad:SetPoint("BOTTOMRIGHT", lowRamNotice, "BOTTOM", -5, 16)
    btnLoad:SetText("Load Scan Data")
    if StyleModernPillButton then StyleModernPillButton(btnLoad, "Load Scan Data", true) end
    btnLoad:SetScript("OnClick", function()
        btnLoad:SetText("Loading...")
        if btnLoad.SetEnabled then btnLoad:SetEnabled(false) end
        lowRamTitle:SetText("Loading scan data...")
        lowRamText:SetText("Building this tab's search list. Results appear when it is ready.")
        local onDone = function()
            btnLoad:SetText("Load Scan Data")
            if btnLoad.SetEnabled then btnLoad:SetEnabled(true) end
            panel:RunSearch()
        end
        if panel.dataSource == "guild" then
            MarketSync.LoadGuildCache(onDone)
        elseif panel.dataSource == "neutral" then
            MarketSync.LoadNeutralCache(onDone)
        elseif panel.dataSource == "latest" then
            if MarketSync.BuildLatestIndexDirect then
                MarketSync.BuildLatestIndexDirect(onDone)
            else
                MarketSync.LoadPersonalCache(function() MarketSync.LoadGuildCache(onDone) end)
            end
        else
            MarketSync.LoadPersonalCache(onDone)
        end
    end)
    btnLoad:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Load Scan Data", 1, 0.82, 0)
            GameTooltip:AddLine("Loads this tab's scan data into memory so you can search and browse it.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    btnLoad:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    lowRamNotice.btnLoad = btnLoad

    local btnLowRamSettings = CreateFrame("Button", nil, lowRamNotice, "UIPanelButtonTemplate")
    btnLowRamSettings:SetSize(BUTTON_W, BUTTON_H)
    btnLowRamSettings:SetPoint("BOTTOMLEFT", lowRamNotice, "BOTTOM", 5, 16)
    btnLowRamSettings:SetText("Memory Settings")
    if StyleModernPillButton then StyleModernPillButton(btnLowRamSettings, "Memory Settings", false) end
    btnLowRamSettings:SetScript("OnClick", function()
        if MarketSync.OpenSettings then
            MarketSync.OpenSettings()
        end
    end)
    btnLowRamSettings:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Memory Settings", 1, 0.82, 0)
            GameTooltip:AddLine("Turn Low RAM mode off, or keep the Main tab's source loaded.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    btnLowRamSettings:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    lowRamNotice.btnSettings = btnLowRamSettings
    lowRamNotice:Hide()
    panel.lowRamNotice = lowRamNotice

    -- --- STATUS TEXT (inside the bottom gold bar, left side, centered vertically) ---
    local statusBarY = isLegacyBrowse and 17 or 16
    panel.statusText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.statusText:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", isLegacyBrowse and 26 or 28, statusBarY)
    panel.statusText:SetWidth(isLegacyBrowse and 150 or 152)
    panel.statusText:SetHeight(16)
    panel.statusText:SetJustifyH("LEFT")
    if panel.statusText.SetWordWrap then panel.statusText:SetWordWrap(false) end

    -- --- "Last Guild Sync" LABEL (aligned with Rarity column area) ---
    panel.syncLabel = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.syncLabel:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", isLegacyBrowse and 194 or 198, statusBarY)
    panel.syncLabel:SetWidth(165)
    panel.syncLabel:SetHeight(16)
    panel.syncLabel:SetJustifyH("LEFT")
    if panel.syncLabel.SetWordWrap then panel.syncLabel:SetWordWrap(false) end

    -- --- ITEM COUNT TEXT (center-right of gold bar, clear of syncLabel & pageText) ---
    panel.itemCountText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    panel.itemCountText:SetPoint("BOTTOM", panel, "BOTTOM", 36, statusBarY)
    panel.itemCountText:SetWidth(150)
    panel.itemCountText:SetHeight(16)
    panel.itemCountText:SetJustifyH("CENTER")
    if panel.itemCountText.SetWordWrap then panel.itemCountText:SetWordWrap(false) end

    -- --- OnShow: Update status bar and run initial search ---
    panel:SetScript("OnShow", function(self)
        self:RunSearch()
        local status, label = MarketSync.FormatAuctionScanStatus(self.dataSource)
        self.statusText:SetText(status)
        self.syncLabel:SetText(label)
        if self.dataSource == "personal" then
            local totalItems = 0
            if MarketSyncDB and MarketSync.GetRealmDB().PersonalData then
                for _ in pairs(MarketSync.GetRealmDB().PersonalData) do
                    totalItems = totalItems + 1
                end
            end

            self.itemCountText:SetText("|cffffd700" .. totalItems .. "|r items")

        elseif self.dataSource == "guild" then
            self.itemCountText:SetText("|cffffd700" .. GuildResolved .. "|r items")
        elseif self.dataSource == "neutral" then
            local nCount = 0
            for _ in pairs(MarketSync.GetRealmDB().NeutralData or {}) do
                nCount = nCount + 1
            end
            self.itemCountText:SetText("|cffffd700" .. nCount .. "|r items")
        end
    end)

    -- --- RESULT ROWS ---
    local browseRowWidth = isLegacyBrowse and 598 or 612
    local browseRowLeft = isLegacyBrowse and 188 or 184
    local browseRowTop = isLegacyBrowse and -106 or -97
    panel.resultRows = {}
    for i = 1, NUM_RESULTS_TO_DISPLAY do
        local row = CreateFrame("Button", nil, panel)
        row:SetSize(browseRowWidth, RESULT_HEIGHT)
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", browseRowLeft, browseRowTop - (i-1) * RESULT_HEIGHT)

        -- Item Icon
        local iconBtn = CreateFrame("Button", nil, row)
        iconBtn:SetSize(32, 32)
        iconBtn:SetPoint("TOPLEFT", 0, -3)
        local iconTex = iconBtn:CreateTexture(nil, "BORDER")
        iconTex:SetAllPoints()
        row.iconTex = iconTex

        local iconNorm = iconBtn:CreateTexture(nil, "ARTWORK")
        iconNorm:SetTexture("Interface\\Buttons\\UI-Quickslot2")
        iconNorm:SetSize(60, 60)
        iconNorm:SetPoint("CENTER")

        -- Count
        local countText = row:CreateFontString(nil, "ARTWORK", "NumberFontNormal")
        countText:SetPoint("BOTTOMRIGHT", iconBtn, -5, 2)
        countText:SetJustifyH("RIGHT")
        row.countText = countText

        -- Subtle 1px row border + clean row background matching native AH
        local rowBorder = row:CreateTexture(nil, "BACKGROUND")
        rowBorder:SetPoint("TOPLEFT", 35, -2)
        rowBorder:SetPoint("BOTTOMRIGHT", 0, 1)
        rowBorder:SetColorTexture(MarketSync.GetThemeColor("headerBorder", 0.35))

        local rowBg = row:CreateTexture(nil, "BORDER")
        rowBg:SetPoint("TOPLEFT", 36, -3)
        rowBg:SetPoint("BOTTOMRIGHT", -1, 2)
        if i % 2 == 0 then
            rowBg:SetColorTexture(MarketSync.GetThemeColor("rowEven"))
        else
            rowBg:SetColorTexture(MarketSync.GetThemeColor("rowOdd"))
        end
        row.rowBg = rowBg

        -- Name text
        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        nameText:SetSize(228, 32)
        nameText:SetPoint("TOPLEFT", 43, -3)
        nameText:SetJustifyH("LEFT")
        if nameText.SetWordWrap then nameText:SetWordWrap(false) end
        row.nameText = nameText

        -- Level
        local lvlText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lvlText:SetSize(38, 32)
        lvlText:SetPoint("TOPLEFT", 275, -3)
        if lvlText.SetWordWrap then lvlText:SetWordWrap(false) end
        row.lvlText = lvlText

        -- Price (moved before Age/Source)
        local priceText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        priceText:SetPoint("TOPLEFT", 315, -3)
        priceText:SetSize(96, 32)
        priceText:SetJustifyH("RIGHT")
        if priceText.SetWordWrap then priceText:SetWordWrap(false) end
        row.priceText = priceText

        -- Age (auction age)
        local ageText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ageText:SetSize(56, 32)
        ageText:SetPoint("TOPLEFT", 418, -3)
        if ageText.SetWordWrap then ageText:SetWordWrap(false) end
        row.ageText = ageText

        -- Source
        local srcText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        srcText:SetSize(53, 32)
        srcText:SetPoint("TOPLEFT", 476, -3)
        if srcText.SetWordWrap then srcText:SetWordWrap(false) end
        row.srcText = srcText

        -- Source Age (when the source scanned it)
        local srcAgeText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        srcAgeText:SetSize(58, 32)
        srcAgeText:SetPoint("TOPLEFT", 531, -3)
        if srcAgeText.SetWordWrap then srcAgeText:SetWordWrap(false) end
        row.srcAgeText = srcAgeText

        if not MarketSync.CreateForeverAuctionRowHighlight(row) then
            local highlight = row:CreateTexture(nil, "HIGHLIGHT")
            highlight:SetTexture("Interface\\HelpFrame\\HelpFrameButton-Highlight")
            highlight:SetBlendMode("ADD")
            if highlight.SetAlpha then highlight:SetAlpha(0.38) end
            highlight:SetPoint("TOPLEFT", 35, -2)
            highlight:SetPoint("BOTTOMRIGHT", 0, 1)
            highlight:SetTexCoord(0, 1.0, 0, 0.578125)
        end

        -- Tooltip & Click
        iconBtn:SetScript("OnEnter", function(self)
            row:LockHighlight()
            if row.link then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(row.link)
                if row.itemData then ScheduleBrowseItemResolution(row.itemData.itemID) end
                GameTooltip:AddLine(" ")
                if panel.dataSource == "neutral" then
                    GameTooltip:AddLine("|cff00ccffNeutral cache item|r", 1, 1, 1)
                else
                    GameTooltip:AddLine("|cff00ff00Click to view price history|r", 1, 1, 1)
                end
                GameTooltip:Show()
            end
        end)
        iconBtn:SetScript("OnLeave", function()
            row:UnlockHighlight()
            GameTooltip:Hide()
        end)
        iconBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        iconBtn:SetScript("OnClick", function(self, button)
            if button == "RightButton" and row.itemData and MarketSync.ShowItemContextMenu then
                MarketSync.ShowItemContextMenu(row, {
                    itemID = row.itemData.itemID,
                    itemLink = row.itemData.link,
                    itemName = row.itemData.name,
                    icon = row.itemData.icon,
                    price = row.itemData.price,
                    dbKey = row.itemData.dbKey,
                })
            elseif row.link and (HandleModifiedItemClick(row.link) or (IsModifiedClick("CHATLINK") and ChatEdit_InsertLink and ChatEdit_InsertLink(row.link))) then
            elseif panel.dataSource ~= "neutral" and row.itemData and MarketSync.ShowItemHistory then
                MarketSync.ShowItemHistory(
                    row.itemData.dbKey,
                    row.itemData.link,
                    row.itemData.name,
                    row.itemData.icon,
                    row.itemData.price
                )
            end
        end)

        -- Row click (non-icon area) also opens history or context menu
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(self, button)
            if button == "RightButton" and self.itemData and MarketSync.ShowItemContextMenu then
                MarketSync.ShowItemContextMenu(self, {
                    itemID = self.itemData.itemID,
                    itemLink = self.itemData.link,
                    itemName = self.itemData.name,
                    icon = self.itemData.icon,
                    price = self.itemData.price,
                    dbKey = self.itemData.dbKey,
                })
            elseif self.link and (HandleModifiedItemClick(self.link) or (IsModifiedClick("CHATLINK") and ChatEdit_InsertLink and ChatEdit_InsertLink(self.link))) then
            elseif panel.dataSource ~= "neutral" and self.itemData and MarketSync.ShowItemHistory then
                MarketSync.ShowItemHistory(
                    self.itemData.dbKey,
                    self.itemData.link,
                    self.itemData.name,
                    self.itemData.icon,
                    self.itemData.price
                )
            end
        end)

        -- Row hover tooltip
        row:SetScript("OnEnter", function(self)
            self:LockHighlight()
            if self.link then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetHyperlink(self.link)
                if self.itemData then ScheduleBrowseItemResolution(self.itemData.itemID) end
                GameTooltip:AddLine(" ")
                if panel.dataSource == "neutral" then
                    GameTooltip:AddLine("|cff00ccffNeutral cache item|r", 1, 1, 1)
                else
                    GameTooltip:AddLine("|cff00ff00Click to view price history|r", 1, 1, 1)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(self)
            self:UnlockHighlight()
            GameTooltip:Hide()
        end)

        row:Hide()
        if tableScrollBar then
            tableScrollBar:AttachMouseWheel(row)
        end
        panel.resultRows[i] = row
    end

    -- Mousewheel scrolling for result pagination
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(self, delta)
        if delta > 0 then
            if self.page > 0 then
                self.page = self.page - 1
                self:UpdateResults()
            end
        else
            local maxPage = math.max(0, math.ceil(#self.currentResults / NUM_RESULTS_TO_DISPLAY) - 1)
            if self.page < maxPage then
                self.page = self.page + 1
                self:UpdateResults()
            end
        end
    end)

    -- --- SEARCH LOGIC ---
    function panel:RunSearch()
        if MarketSync.TouchLowRamSource then MarketSync.TouchLowRamSource(self.dataSource) end
        local rawQuery = (self.searchBox and self.searchBox:GetText()) or ""
        local query = FoldSearchText(rawQuery)
        self.currentResults = {}
        self.page = 0

        local isGuild = self.dataSource == "guild"
        local isNeutral = self.dataSource == "neutral"
        local isReady = (isGuild and GuildIndexReady) or (isNeutral and NeutralIndexReady)
            or (self.dataSource == "latest" and LatestIsReady())
            or (not isGuild and not isNeutral and self.dataSource ~= "latest" and PersonalIndexReady)

        if not isReady then
            local lowRam = MarketSyncDB and MarketSyncDB.LowRamMode
            if lowRam then
                if self.noResultsText then self.noResultsText:Hide() end
                self:UpdateResults()
                return
            end
            self.noResultsText:SetText(BrowseL("BROWSE_BUILDING_INDEX", "Building index, please wait..."))
            self.noResultsText:Show()
            self:UpdateResults()
            if self.dataSource == "latest" and MarketSync.BuildLatestIndexDirect then
                MarketSync.BuildLatestIndexDirect(function() self:RunSearch() end)
            else
                BuildSearchIndex(function() self:RunSearch() end)
            end
            return
        end

        local activeCat = self.activeCategory
        local activeSub = self.activeSubCategory
        local isGuild = self.dataSource == "guild"
        local isNeutral = self.dataSource == "neutral"
        local exactQuery = query:match('^"(.-)"$')
        local isExact = exactQuery ~= nil
        if isExact then
            query = FoldSearchText(exactQuery)
        end

        local numericIDQuery = query:match("^#?(%d+)$") or query:match("item:(%d+)")
        local minQueryLen = isExact and 1 or 2

        -- Use the appropriate index for this tab
        local index = PersonalIndex
        if isGuild then
            index = GuildIndex
        elseif isNeutral then
            index = NeutralIndex
        elseif self.dataSource == "latest" and MarketSync.MergeLatestIndex then
            -- Newest entry per item across Personal and Guild (phases 2a and 2c)
            index = GetLatestIndex()
            if MarketSyncDB and MarketSyncDB.LowRamMode then
                MarketSync.ReleaseSourceIndexesForLowRam()
            end
        end

        local uniqueResults = {}
        for _, item in pairs(index) do
            local foldedName = item.nameLower or FoldSearchText(item.name)
            local matchesQuery = false
            if numericIDQuery and item.itemID and tostring(item.itemID) == numericIDQuery then
                matchesQuery = true
            elseif not isExact and #query < minQueryLen and not numericIDQuery then
                matchesQuery = true
            elseif isExact then
                matchesQuery = (foldedName == query)
            else
                matchesQuery = (foldedName:find(query, 1, true) ~= nil)
            end

            local level = tonumber(item.minLevel) or 0
            local matchesLevel = (not self.minLevelFilter or level >= self.minLevelFilter)
                and (not self.maxLevelFilter or level <= self.maxLevelFilter)
            local matchesRarity = not self.rarityFilter or self.rarityFilter[item.rarity or 1] == true
            if matchesQuery and matchesLevel and matchesRarity then
                local matchesCat = (not activeCat) or (item.classID == activeCat)
                if not matchesCat and activeCat == 1 and item.classID == 11 then
                    matchesCat = true
                end
                if matchesCat then
                    local matchesSub = true
                    if self.activeSubClassID ~= nil then
                        matchesSub = (item.subClassID == self.activeSubClassID)
                    elseif self.activeSubIDs then
                        matchesSub = false
                        for _, sid in ipairs(self.activeSubIDs) do
                            if item.subClassID == sid then
                                matchesSub = true
                                break
                            end
                        end
                    elseif activeSub then
                        matchesSub = (item.subClassID == activeSub)
                    end
                    if matchesSub then
                        local existing = uniqueResults[item.dbKey]
                        if not existing or item.price < existing.price then
                            uniqueResults[item.dbKey] = item
                        end
                    end
                end
            end
        end

        for _, item in pairs(uniqueResults) do
            table.insert(self.currentResults, item)
        end

        self:ApplySort()

        if #self.currentResults == 0 then
            if isGuild and GuildSyncActive then
                self.noResultsText:SetText(BrowseL("BROWSE_SYNC_GUILD", "Guild sync in progress... browsing available data."))
            elseif isNeutral and NeutralSyncActive then
                self.noResultsText:SetText(BrowseL("BROWSE_SYNC_NEUTRAL", "Neutral sync in progress... browsing available data."))
            elseif isNeutral and NeutralTotal == 0 then
                self.noResultsText:SetText(BrowseL("BROWSE_NO_NEUTRAL", "No neutral scan data found. Visit a neutral auction house and run a scan."))
            elseif not isGuild and PersonalTotal == 0 then
                self.noResultsText:SetText(BrowseL("BROWSE_NO_PERSONAL", "No personal scan data found. Please run an Auction House scan to build your offline cache."))
            else
                self.noResultsText:SetText(BrowseL("BROWSE_NO_RESULTS", "No results found."))
            end
            self.noResultsText:Show()
        else
            self.noResultsText:Hide()
        end

        self:UpdateResults()
    end

    function panel:UpdateResults()
        if MarketSync.TouchLowRamSource then MarketSync.TouchLowRamSource(self.dataSource) end
        local offset = self.page * NUM_RESULTS_TO_DISPLAY
        local total = #self.currentResults

        for i = 1, NUM_RESULTS_TO_DISPLAY do
            local row = self.resultRows[i]
            local idx = offset + i
            if idx <= total then
                local d = self.currentResults[idx]
                row.iconTex:SetTexture(d.icon)
                row.nameText:SetText(d.link or d.name)
                row.lvlText:SetText(d.minLevel > 0 and d.minLevel or "")

                -- Auction Age (how old the listing data is)
                local ageStr = "N/A"
                if d.age or d.exactTime then
                    ageStr = MarketSync.FormatAuctionAge and MarketSync.FormatAuctionAge(d.age, d.exactTime, false) or "N/A"
                end

                -- Source Age (when the source scanned it)
                local srcAgeStr = ""
                if d.exactTime then
                    srcAgeStr = MarketSync.FormatRealmTime(d.exactTime, "%H:%M RT")
                end

                row.ageText:SetText(ageStr)
                row.srcText:SetText(d.source or "")
                row.srcAgeText:SetText(srcAgeStr)
                row.priceText:SetText(FormatMoney(d.price))
                row.countText:SetText("")
                row.link = d.link
                row.itemData = d  -- Store full data for history click
                local rc = RARITY_COLORS[d.rarity]
                if rc then row.nameText:SetTextColor(rc[1], rc[2], rc[3]) end
                row:Show()
            else
                row:Hide()
                row.itemData = nil
            end
        end

        local maxPage = math.max(0, math.ceil(total / NUM_RESULTS_TO_DISPLAY) - 1)
        local fmtNum = MarketSync.FormatLargeNumber or tostring
        local statusStr = BrowseL("BROWSE_STATUS_RESULTS", "%s results (Page %d/%d)", fmtNum(total), self.page + 1, maxPage + 1)
        -- Show background index progress
        local idxStatus = MarketSync.GetIndexStatus and MarketSync.GetIndexStatus()
        if idxStatus then
            local isGuild = self.dataSource == "guild"
            local isNeutral = self.dataSource == "neutral"
            local pending = idxStatus.personalPending
            if isGuild then
                pending = idxStatus.guildPending
            elseif isNeutral then
                pending = idxStatus.neutralPending
            end
            if pending > 0 then
                statusStr = statusStr .. " |cffff8800(" .. BrowseL("BROWSE_STATUS_RESOLVING", "%s resolving...", fmtNum(pending)) .. ")|r"
            end
            if isGuild and idxStatus.guildSyncActive and idxStatus.guildIncoming > 0 then
                statusStr = statusStr .. " |cff00ff00(" .. BrowseL("BROWSE_STATUS_INCOMING", "%s incoming", fmtNum(idxStatus.guildIncoming)) .. ")|r"
            elseif isNeutral and idxStatus.neutralSyncActive and idxStatus.neutralIncoming > 0 then
                statusStr = statusStr .. " |cff00ccff(" .. BrowseL("BROWSE_STATUS_INCOMING", "%s incoming", fmtNum(idxStatus.neutralIncoming)) .. ")|r"
            end
        end
        self.pageText:SetText(statusStr)
        local hasPrev = self.page > 0
        local hasNext = self.page < maxPage
        self.prevBtn:SetEnabled(hasPrev)
        self.nextBtn:SetEnabled(hasNext)
        local pnt = self.prevBtn.GetNormalTexture and self.prevBtn:GetNormalTexture()
        if pnt and pnt.SetVertexColor then
            if hasPrev then pnt:SetVertexColor(MarketSync.GetThemeColor("arrow")) else pnt:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
        end
        local nnt = self.nextBtn.GetNormalTexture and self.nextBtn:GetNormalTexture()
        if nnt and nnt.SetVertexColor then
            if hasNext then nnt:SetVertexColor(MarketSync.GetThemeColor("arrow")) else nnt:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
        end
        if self.tableScrollBar then
            self.tableScrollBar:Update(self.page, maxPage)
        end
        local isGuild = self.dataSource == "guild"
        local isNeutral = self.dataSource == "neutral"
        local isReady = (isGuild and GuildIndexReady) or (isNeutral and NeutralIndexReady)
            or (self.dataSource == "latest" and LatestIsReady())
            or (not isGuild and not isNeutral and self.dataSource ~= "latest" and PersonalIndexReady)

        if self.lowRamNotice then
            if not isReady and MarketSyncDB and MarketSyncDB.LowRamMode then
                local estMB, totalStored = 0, 0
                if MarketSync.GetEstimatedRAMUsage then
                    estMB, totalStored = MarketSync.GetEstimatedRAMUsage()
                end

                local notice = self.lowRamNotice
                local fmtNum = MarketSync.FormatLargeNumber or tostring
                if notice.stats then
                    notice.stats:SetText(BrowseL("BROWSE_LOW_RAM_STATS", "|cffffd100%s|r items stored   |cff888888-|r   about |cffffd100%.1f MB|r saved",
                        fmtNum(totalStored), estMB))
                end
                -- Show "loading" only when this tab's own source was requested and a build is running.
                -- A build for another source must not make this tab look loaded or loading.
                local requested = (self.dataSource == "neutral" and MarketSync.ForceNeutral)
                    or (self.dataSource == "guild" and MarketSync.ForceGuild)
                    or (self.dataSource == "personal" and MarketSync.ForcePersonal)
                local isLoading = (self.dataSource == "latest" and latestDirectBuilding)
                    or (PersonalIndexBuilding and requested)
                if isLoading then
                    if notice.title then notice.title:SetText(BrowseL("BROWSE_LOW_RAM_LOADING_TITLE", "Loading scan data...")) end
                    notice.text:SetText(BrowseL("BROWSE_LOW_RAM_LOADING_DESC", "Building this tab's search list. Results appear when it is ready."))
                    if notice.btnLoad then
                        notice.btnLoad:SetText(BrowseL("BROWSE_LOADING_BTN", "Loading..."))
                        if notice.btnLoad.SetEnabled then notice.btnLoad:SetEnabled(false) end
                    end
                else
                    if notice.title then notice.title:SetText(BrowseL("BROWSE_LOW_RAM_TITLE", "Search list not loaded")) end
                    notice.text:SetText(BrowseL("BROWSE_LOW_RAM_DESC", "Low RAM mode keeps this tab's scan data out of memory until you need it."))
                    if notice.btnLoad then
                        notice.btnLoad:SetText(BrowseL("BROWSE_LOAD_BTN", "Load Scan Data"))
                        if notice.btnLoad.SetEnabled then notice.btnLoad:SetEnabled(true) end
                    end
                end
                self.lowRamNotice:Show()
                if self.noResultsText then self.noResultsText:Hide() end
            else
                self.lowRamNotice:Hide()
            end
        end
    end

    function panel:ApplySort()
        local field = self.sortField
        local asc = self.sortAscending
        table.sort(self.currentResults, function(a, b)
            if self.groupByCategory then
                local classA, classB = a.classID or -1, b.classID or -1
                if classA ~= classB then return classA < classB end
                local subA, subB = a.subClassID or -1, b.subClassID or -1
                if subA ~= subB then return subA < subB end
            end
            local va, vb = a[field], b[field]
            if va == nil then va = 0 end
            if vb == nil then vb = 0 end

            if va == vb then
                if field == "minLevel" then
                    -- Secondary Sort: Best rarity first (highest rarity ID)
                    local ra = a.rarity or 0
                    local rb = b.rarity or 0
                    if ra ~= rb then
                        return ra > rb
                    end
                end

                -- Fallback / Tertiary Sort: Alphabetical order (Name string)
                local nameA = (a.nameLower or a.name or "")
                local nameB = (b.nameLower or b.name or "")
                return nameA < nameB
            end

            if asc then return va < vb else return va > vb end
        end)
    end

    if MarketSync.Theme then MarketSync.Theme.Register(panel) end
    return panel
end
-- Force load specific caches on demand
function MarketSync.LoadPersonalCache(callback)
    -- A source loaded on request gets a full Low RAM idle window: mark it used
    -- now and again once it is built, so the purge does not free it first.
    MarketSync.TouchLowRamSource("personal")
    if not PersonalIndexReady then
        MarketSync.ForcePersonal = true
        BuildSearchIndex(function()
            MarketSync.TouchLowRamSource("personal")
            if callback then callback() end
        end)
    elseif callback then
        callback()
    end
end

function MarketSync.LoadGuildCache(callback)
    -- A source loaded on request gets a full Low RAM idle window: mark it used
    -- now and again once it is built, so the purge does not free it first.
    MarketSync.TouchLowRamSource("guild")
    if not GuildIndexReady then
        MarketSync.ForceGuild = true
        BuildSearchIndex(function()
            MarketSync.TouchLowRamSource("guild")
            if callback then callback() end
        end)
    elseif callback then
        callback()
    end
end

-- Builds LatestCache directly from raw PersonalData + GuildData in a single
-- yielded pass, avoiding the 3x peak of building PersonalIndex and GuildIndex
-- only to merge and discard them in Low RAM mode.
function MarketSync.BuildLatestIndexDirect(callback)
    if LatestCache ~= nil then
        if callback then callback() end
        return
    end
    if callback then latestDirectCallbacks[#latestDirectCallbacks + 1] = callback end
    if latestDirectBuilding then return end
    latestDirectBuilding = true
    MarketSync.TouchLowRamSource("latest")

    local speedLevel = (MarketSyncDB and MarketSyncDB.CacheSpeed) or 2
    local preset = MarketSync.CacheSpeedPresets and (MarketSync.CacheSpeedPresets[speedLevel] or MarketSync.CacheSpeedPresets[2])
    local yieldEvery = (preset and preset.yieldEvery) or 250

    local co = coroutine.create(function()
        local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or {}
        local personal = realmDB.PersonalData
        local guild = realmDB.GuildData
        local merged = {}
        local seen = {}
        local processed = 0
        local yieldLimit = 5
        local timeOf = MarketSync.GetEntryObservedTime

        local function PickAndBuild(dbKey)
            if seen[dbKey] then return end
            seen[dbKey] = true
            local pRow = personal and personal[dbKey]
            local gRow = guild and guild[dbKey]
            local pOK = type(pRow) == "table" and ((tonumber(pRow.m) or 0) > 0)
            local gOK = type(gRow) == "table" and ((tonumber(gRow.m) or 0) > 0)
            if not pOK and not gOK then return end
            local row, mode
            if pOK and gOK then
                local gt = timeOf and (timeOf(gRow) or 0) or 0
                local pt = timeOf and (timeOf(pRow) or 0) or 0
                if gt > pt then
                    row, mode = gRow, "guild"
                else
                    row, mode = pRow, "personal"
                end
            elseif pOK then
                row, mode = pRow, "personal"
            else
                row, mode = gRow, "guild"
            end
            local itemID = ParseItemID(dbKey)
            if itemID then
                local entry = BuildLatestEntry(dbKey, itemID, row, mode)
                if entry and (entry.price or 0) > 0 then
                    merged[dbKey] = entry
                end
            end
        end

        if type(personal) == "table" then
            for dbKey in pairs(personal) do
                PickAndBuild(dbKey)
                processed = processed + 1
                if processed >= yieldLimit then
                    coroutine.yield()
                    processed = 0
                    yieldLimit = yieldEvery
                end
            end
        end
        if type(guild) == "table" then
            for dbKey in pairs(guild) do
                PickAndBuild(dbKey)
                processed = processed + 1
                if processed >= yieldLimit then
                    coroutine.yield()
                    processed = 0
                    yieldLimit = yieldEvery
                end
            end
        end

        LatestCache = merged
        if MarketSyncDB and MarketSyncDB.LowRamMode then
            local kept = MarketSync.LowRamKeptSource and MarketSync.LowRamKeptSource()
            if kept ~= "personal" and PersonalIndexReady then
                PersonalIndex, PersonalDirtyKeys, PersonalPending = {}, {}, {}
                PersonalIndexReady, PersonalTotal, PersonalResolved = false, 0, 0
            end
            if kept ~= "guild" and not (MarketSync.LowRamKeepsGuild and MarketSync.LowRamKeepsGuild()) and GuildIndexReady then
                GuildIndex, GuildPending = {}, {}
                GuildIndexReady, GuildTotal, GuildResolved = false, 0, 0
            end
        end
        PersonalReleasedForLatest = not PersonalIndexReady
        GuildReleasedForLatest = not GuildIndexReady
        latestDirectBuilding = false
        latestDirectTicker = nil
        MarketSync.TouchLowRamSource("latest")
        if MarketSync.LogCacheEvent then
            local count = 0
            for _ in pairs(merged) do count = count + 1 end
            MarketSync.LogCacheEvent(string.format("|cff00ff00[Latest]|r Built directly with %d items (no duplicate source indexes).", count))
        end
        local cbs = latestDirectCallbacks
        latestDirectCallbacks = {}
        for _, cb in ipairs(cbs) do cb() end
    end)

    if latestDirectTicker then latestDirectTicker:Cancel(); latestDirectTicker = nil end
    local ticker
    ticker = C_Timer.NewTicker(0.01, function()
        if not MarketSync.CanBuildCache() then return end
        if coroutine.status(co) == "dead" then
            ticker:Cancel()
            if latestDirectTicker == ticker then latestDirectTicker = nil end
            return
        end
        local ok, err = coroutine.resume(co)
        if not ok then
            ticker:Cancel()
            if latestDirectTicker == ticker then latestDirectTicker = nil end
            latestDirectBuilding = false
            wipe(latestDirectCallbacks)
            print("|cffff0000[MarketSync] Latest index error:|r", err)
        end
    end)
    latestDirectTicker = ticker
end

-- Builds the source kept loaded for the Main tab (Low RAM "keep Main tab
-- source loaded"). Latest builds directly from raw saved data when Guild
-- isn't separately pinned, avoiding temporary Personal and Guild indexes.
function MarketSync.PreloadKeptSource()
    local kept = MarketSync.LowRamKeptSource()
    if kept == "personal" then
        MarketSync.LoadPersonalCache()
    elseif kept == "guild" then
        MarketSync.LoadGuildCache()
    elseif kept == "latest" then
        if MarketSync.LowRamKeepsGuild and MarketSync.LowRamKeepsGuild() then
            MarketSync.LoadGuildCache(function()
                MarketSync.BuildLatestIndexDirect()
            end)
        else
            MarketSync.BuildLatestIndexDirect()
        end
    end
    return kept ~= nil
end

function MarketSync.LoadNeutralCache(callback)
    -- A source loaded on request gets a full Low RAM idle window: mark it used
    -- now and again once it is built, so the purge does not free it first.
    MarketSync.TouchLowRamSource("neutral")
    if not NeutralIndexReady then
        MarketSync.ForceNeutral = true
        BuildSearchIndex(function()
            MarketSync.TouchLowRamSource("neutral")
            if callback then callback() end
        end)
    elseif callback then
        callback()
    end
end

-- ================================================================
-- Low RAM idle purge
-- In Low RAM mode a source loaded with the Load button stays in memory while it
-- is used, then is freed once it has not been used for LOW_RAM_IDLE_SECONDS
-- and is not on screen. The source kept loaded for the Main tab is never freed.
-- Analytics reads saved history directly, so it needs none of these indexes.
-- ================================================================
local LOW_RAM_IDLE_SECONDS = 300
local lowRamLastUsed = {}

local function LowRamNow()
    return (GetTime and GetTime()) or time()
end

-- Which search indexes are in memory right now.
function MarketSync.GetLoadedSources()
    return { personal = PersonalIndexReady == true, guild = GuildIndexReady == true,
        neutral = NeutralIndexReady == true, latest = LatestCache ~= nil }
end

function MarketSync.TouchLowRamSource(source)
    if source then lowRamLastUsed[source] = LowRamNow() end
end

local function SourceOnScreen(source)
    for browsePanel in pairs(browsePanels) do
        if browsePanel.dataSource == source and browsePanel.IsVisible and browsePanel:IsVisible() then
            return true
        end
    end
    return false
end

local function ReleaseSourceIndex(source)
    if source == "personal" and PersonalIndexReady then
        PersonalIndex, PersonalPending, PersonalDirtyKeys = {}, {}, {}
        PersonalIndexReady, PersonalTotal, PersonalResolved = false, 0, 0
        return true
    elseif source == "guild" and GuildIndexReady then
        GuildIndex, GuildPending = {}, {}
        GuildIndexReady, GuildTotal, GuildResolved = false, 0, 0
        return true
    elseif source == "neutral" and NeutralIndexReady then
        NeutralIndex, NeutralPending = {}, {}
        NeutralIndexReady, NeutralTotal, NeutralResolved = false, 0, 0
        return true
    elseif source == "latest" and LatestCache ~= nil then
        MarkLatestStale()
        PersonalReleasedForLatest, GuildReleasedForLatest = false, false
        return true
    end
    return false
end

-- Frees every Low RAM source that has been idle long enough. Returns the freed sources.
function MarketSync.PurgeIdleLowRamSources(now)
    local freed = {}
    if not (MarketSyncDB and MarketSyncDB.LowRamMode) or PersonalIndexBuilding or latestDirectBuilding then return freed end
    now = now or LowRamNow()
    local kept = MarketSync.LowRamKeptSource and MarketSync.LowRamKeptSource()
    for _, source in ipairs({ "personal", "guild", "neutral", "latest" }) do
        local keep = source == kept
            or (kept == "latest" and source == "latest")
            or (source == "guild" and MarketSync.LowRamKeepsGuild and MarketSync.LowRamKeepsGuild())
        local lastUsed = lowRamLastUsed[source]
        if not keep and not SourceOnScreen(source)
            and (not lastUsed or now - lastUsed >= LOW_RAM_IDLE_SECONDS)
            and ReleaseSourceIndex(source) then
            freed[#freed + 1] = source
        end
    end
    if #freed > 0 then
        if MarketSync.LogCacheEvent then
            MarketSync.LogCacheEvent("|cffffff00[Low RAM]|r Freed idle data: " .. table.concat(freed, ", "))
        end
        MarketSync.CollectFreedMemory()
    end
    return freed
end

if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(60, function() MarketSync.PurgeIdleLowRamSources() end)
end
