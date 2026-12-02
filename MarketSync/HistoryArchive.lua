-- =============================================================
-- MarketSync - History archive (load-on-demand MarketSyncHistory addon)
--
-- Price history older than the recent-detail window ("History kept" hot days)
-- is only read by Analytics. Keeping it in MarketSync's own saved data meant it
-- loaded every login. It now lives in the MarketSyncHistory addon, which loads
-- when Analytics opens and otherwise stays out of memory until /reload.
--
-- Recent days, latest prices and sync history stay in MarketSync's saved data:
-- tooltips, crafting, Processing and guild sync need them every session.
-- =============================================================

MarketSync.HISTORY_ADDON = "MarketSyncHistory"
local ARCHIVED_STORES = { "PersonalData", "GuildData" }
local archiveDB = nil
local moveState = nil

-- Called by the MarketSyncHistory addon once its saved data is available.
function MarketSync.AttachHistoryArchive(db)
    archiveDB = db
end

function MarketSync.IsHistoryArchiveLoaded()
    return archiveDB ~= nil
end

local function RealmKey()
    return MarketSync.GetFactionRealmKey and MarketSync.GetFactionRealmKey() or nil
end

local function ArchiveStore(storeName, create)
    local realm = RealmKey()
    if not archiveDB or not realm then return nil end
    local realms = archiveDB.realms
    if not realms[realm] then
        if not create then return nil end
        realms[realm] = {}
    end
    if not realms[realm][storeName] then
        if not create then return nil end
        realms[realm][storeName] = {}
    end
    return realms[realm][storeName]
end

-- The archived rows for this market, for retention passes. Each row is { h = {...} }.
function MarketSync.GetArchivedStores()
    local stores = {}
    for _, storeName in ipairs(ARCHIVED_STORES) do
        local store = ArchiveStore(storeName, false)
        if store then stores[#stores + 1] = store end
    end
    return stores
end

-- A history day is archived when it is older than the recent-detail window.
-- Weekly summaries (W_ keys) are always older than that.
local function IsOlderDay(dayKey, cutoff)
    if type(dayKey) == "string" and dayKey:sub(1, 2) == "W_" then return true end
    local day = tonumber(dayKey)
    return day ~= nil and day < cutoff
end

local function HotCutoff()
    local hot = MarketSync.GetRetentionDays and select(1, MarketSync.GetRetentionDays())
        or MarketSync.RETENTION_HOT_DAYS or 7
    local today = MarketSync.GetCurrentScanDay and MarketSync.GetCurrentScanDay() or math.floor(time() / 86400)
    return today - hot
end

-- Moves older history days from saved data into the archive, maxRows rows at a
-- time. Sync history (vh) is never moved: sync only sends recent days.
-- Returns true when every row has been checked.
function MarketSync.ArchiveOlderHistory(maxRows)
    if not archiveDB then return true end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB then return true end
    if not moveState or moveState.realmDB ~= realmDB then
        local queue = {}
        for _, storeName in ipairs(ARCHIVED_STORES) do
            for key in pairs(realmDB[storeName] or {}) do queue[#queue + 1] = { storeName, key } end
        end
        moveState = { realmDB = realmDB, queue = queue, index = 0, cutoff = HotCutoff(), moved = 0 }
    end
    local state = moveState
    local budget = tonumber(maxRows) or math.huge
    local processed = 0
    while processed < budget and state.index < #state.queue do
        state.index = state.index + 1
        local storeName, key = state.queue[state.index][1], state.queue[state.index][2]
        local row = realmDB[storeName] and realmDB[storeName][key]
        if type(row) == "table" and type(row.h) == "table" then
            local archived
            for dayKey, text in pairs(row.h) do
                if IsOlderDay(dayKey, state.cutoff) then
                    if not archived then
                        local store = ArchiveStore(storeName, true)
                        archived = store[key] or { h = {} }
                        store[key] = archived
                    end
                    archived.h[dayKey] = text
                    row.h[dayKey] = nil
                    state.moved = state.moved + 1
                end
            end
        end
        processed = processed + 1
    end
    if state.index >= #state.queue then
        moveState = nil
        if state.moved > 0 and MarketSync.LogCacheEvent then
            MarketSync.LogCacheEvent(string.format(
                "|cffffff00[History]|r Moved %d older history days out of the main saved data.", state.moved))
        end
        return true, state.moved
    end
    return false
end

-- Loads the archive addon if needed, then moves older days into it in small
-- steps. Returns true when the archive is available.
function MarketSync.LoadHistoryArchive()
    if archiveDB then return true end
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if type(load) ~= "function" then return false end
    local ok = pcall(load, MarketSync.HISTORY_ADDON)
    if not ok or not archiveDB then return false end
    local function Step()
        local stepOK, done = pcall(MarketSync.ArchiveOlderHistory, 400)
        if stepOK and not done and C_Timer and C_Timer.After then C_Timer.After(0.05, Step) end
    end
    Step()
    return true
end

-- A history row for one item with archived older days added, for readers such
-- as Analytics. Returns the row unchanged when nothing is archived for it.
function MarketSync.WithArchivedHistory(row, storeName, dbKey)
    local store = ArchiveStore(storeName or "PersonalData", false)
    local archived = store and store[dbKey]
    if not (archived and type(archived.h) == "table" and next(archived.h)) then return row end
    local merged = {}
    for dayKey, text in pairs(archived.h) do merged[dayKey] = text end
    for dayKey, text in pairs((type(row) == "table" and row.h) or {}) do merged[dayKey] = text end
    return setmetatable({ h = merged }, { __index = type(row) == "table" and row or nil })
end
