-- ================================================================
-- MarketSync - Auctionator Provider Implementation
-- Encapsulates legacy Auctionator integration for Classic Era / TBC / Retail.
-- ================================================================

MarketSync = MarketSync or {}
local addonName = ...
local ADDON_NAME = addonName or "MarketSync"

local AuctionatorProvider = {}

local function ExtractDBKey(keyOrLink)
    if type(keyOrLink) == "number" then
        return "i:" .. keyOrLink
    elseif type(keyOrLink) == "string" then
        local itemID = keyOrLink:match("item:(%d+)")
        if itemID then
            return "i:" .. itemID
        elseif keyOrLink:match("^%d+$") then
            return "i:" .. keyOrLink
        end
        return keyOrLink
    end
    return nil
end

local function GetGuildRecord(keyOrLink)
    if not MarketSync.GetRealmDB then return nil, false end
    local db = MarketSync.GetRealmDB()
    local id, suffix
    if MarketSync.ParseItemIDFromDBKey then id, suffix = MarketSync.ParseItemIDFromDBKey(keyOrLink) end
    local key = id and (suffix and suffix ~= 0 and string.format("p:%d:%d", id, suffix) or tostring(id))
    local extKey = ExtractDBKey(keyOrLink)
    local guildData = db.GuildData
    -- Your scans are stored only in PersonalData; use the newer of the two.
    if MarketSync.PickNewestMarketEntry then
        local row = (key and MarketSync.PickNewestMarketEntry(db, key))
            or MarketSync.PickNewestMarketEntry(db, extKey)
        if row then
            local fromGuild = guildData ~= nil and ((key and row == guildData[key]) or (extKey and row == guildData[extKey]))
            return row, fromGuild
        end
    end
    local gRow = guildData and ((key and guildData[key]) or guildData[extKey])
    return gRow, gRow ~= nil
end

local function GetRecordObservedAt(record)
    if type(record) ~= "table" then return nil end
    local observed = tonumber(record.observedAt)
    if observed and observed > 0 then return observed end
    local d = tonumber(record.d)
    if d and d > 0 and MarketSync.ScanDayToTimestamp then
        return MarketSync.ScanDayToTimestamp(d)
    end
    return nil
end

local function GetLiveAuctionatorPriceAndAge(keyOrLink)
    local aPrice, aAgeDays = nil, nil
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    local isNumeric = type(keyOrLink) == "number" or (type(keyOrLink) == "string" and keyOrLink:match("^%d+$") ~= nil)
    if api then
        if isNumeric then
            local okP, p = pcall(api.GetAuctionPriceByItemID, ADDON_NAME, tonumber(keyOrLink))
            if okP and type(p) == "number" and p > 0 then aPrice = p end
            local okA, a = pcall(api.GetAuctionAgeByItemID, ADDON_NAME, tonumber(keyOrLink))
            if okA and type(a) == "number" and a >= 0 then aAgeDays = a end
        else
            local okP, p = pcall(api.GetAuctionPriceByItemLink, ADDON_NAME, tostring(keyOrLink))
            if okP and type(p) == "number" and p > 0 then aPrice = p end
            local okA, a = pcall(api.GetAuctionAgeByItemLink, ADDON_NAME, tostring(keyOrLink))
            if okA and type(a) == "number" and a >= 0 then aAgeDays = a end
        end
    elseif Auctionator and Auctionator.Database and Auctionator.Database.db then
        local db = Auctionator.Database.db
        local dbKey = ExtractDBKey(keyOrLink)
        local bareKey = dbKey and dbKey:match("^i:(%d+)$")
        local matchKey = (dbKey and db[dbKey] and dbKey) or (bareKey and db[bareKey] and bareKey) or nil
        local row = matchKey and db[matchKey]
        if type(row) == "table" and tonumber(row.m) and tonumber(row.m) > 0 then
            aPrice = tonumber(row.m)
            if type(Auctionator.Database.GetPriceAge) == "function" then
                local okA, a = pcall(Auctionator.Database.GetPriceAge, Auctionator.Database, matchKey)
                if okA and type(a) == "number" and a >= 0 then aAgeDays = a end
            end
        end
    end
    return aPrice, aAgeDays
end

local function GetLastAuctionatorScanTime()
    local mem = tonumber(MarketSync._lastAuctionatorDBUpdate) or 0
    local dbT = tonumber(MarketSyncDB and MarketSyncDB.LastAuctionatorScanTime) or 0
    return math.max(mem, dbT)
end

local function EstimateAuctionatorSeenAt(aAgeDays)
    if aAgeDays == nil then return nil end
    local now = time()
    if aAgeDays == 0 then
        local lastUpd = GetLastAuctionatorScanTime()
        if lastUpd > 0 and (now - lastUpd) < 86400 and lastUpd <= now then
            return lastUpd
        end
        -- Auctionator age 0 means "scanned sometime today" (integer day precision).
        -- Anchor to start of today UTC rather than time() so an older same-day scan
        -- never overrides a fresher minute-stamped guild sync.
        return math.floor(now / 86400) * 86400
    end
    return math.max(0, now - (aAgeDays * 86400))
end

local function ResolveBestQuote(keyOrLink)
    local record, isFromGuild = GetGuildRecord(keyOrLink)
    local recPrice = (record and tonumber(record.m) and tonumber(record.m) > 0) and tonumber(record.m) or nil
    local recTime = recPrice and GetRecordObservedAt(record) or nil
    local recAgeDays = recTime and (math.max(0, time() - recTime) / 86400) or nil

    local aPrice, aAgeDays = GetLiveAuctionatorPriceAndAge(keyOrLink)

    if recPrice and not aPrice then
        return recPrice, recAgeDays, recTime, (record.source or "guild-market"), record.available
    end
    if aPrice and not recPrice then
        return aPrice, aAgeDays, EstimateAuctionatorSeenAt(aAgeDays), "Auctionator", nil
    end
    if not recPrice and not aPrice then
        return nil, nil, nil, nil, nil
    end

    -- Both MarketSync's record and Auctionator's live DB have prices: pick the fresher source.
    local useAuctionator = false
    if aAgeDays ~= nil and recAgeDays ~= nil then
        local aWhole = math.floor(aAgeDays)
        local recWhole = math.floor(recAgeDays)
        if aWhole < recWhole then
            useAuctionator = true
        elseif aWhole == recWhole and aWhole == 0 then
            -- Both scanned today: Auctionator wins over Data Pack rows, over local personal
            -- rows when Auctionator is the active scanner, or when Auctionator updated at/after
            -- the MarketSync record. A strictly newer Guild Sync received after Auctionator's
            -- last DB update still wins.
            local lastAuct = GetLastAuctionatorScanTime()
            local isGuildPeer = isFromGuild or (record.source ~= nil and record.source ~= "Data Pack")
            if record.source == "Data Pack" then
                useAuctionator = true
            elseif lastAuct > 0 and (recTime or 0) <= lastAuct then
                useAuctionator = true
            elseif (not isGuildPeer) and (MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true) then
                useAuctionator = true
            end
        end
    elseif recTime == nil then
        useAuctionator = true
    elseif aAgeDays == nil and MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true and not isFromGuild and record.source == nil then
        useAuctionator = true
    end

    if useAuctionator then
        return aPrice, aAgeDays, EstimateAuctionatorSeenAt(aAgeDays), "Auctionator", nil
    end
    return recPrice, recAgeDays, recTime, (record.source or "guild-market"), record.available
end

function AuctionatorProvider.GetPrice(keyOrLink)
    local price = ResolveBestQuote(keyOrLink)
    return price
end

function AuctionatorProvider.GetPriceAge(keyOrLink)
    local _, ageDays = ResolveBestQuote(keyOrLink)
    return ageDays
end

function AuctionatorProvider.GetSnapshot(keyOrLink)
    local price, _, seenAt, source, available = ResolveBestQuote(keyOrLink)
    if not price then return nil end
    return {
        minUnitPrice = price,
        available = available,
        seenAt = seenAt,
        complete = true,
        source = source,
        coverage = "full",
    }
end

function AuctionatorProvider.GetCurrentBucket()
    local dayZero = (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0)
        or MarketSync.SCAN_DAY_0
        or 1577836800
    return math.floor((time() - dayZero) / 1800)
end

function AuctionatorProvider.GetMarketID()
    local realm = GetRealmName and GetRealmName() or "UnknownRealm"
    local faction = UnitFactionGroup and UnitFactionGroup("player") or "Neutral"
    return realm .. "-" .. faction
end

function AuctionatorProvider.GetLiveStore()
    return Auctionator and Auctionator.Database and Auctionator.Database.db or nil
end

function AuctionatorProvider.IsWatchSupported()
    return false
end

function AuctionatorProvider.ToggleWatch()
    return false
end

function AuctionatorProvider.IsWatched()
    return false
end

function AuctionatorProvider.CanExportShoppingList()
    return Auctionator ~= nil
end

function AuctionatorProvider.ExportShoppingList(listName, items)
    if MarketSync.ExportCraftMatsToAuctionator then
        return MarketSync.ExportCraftMatsToAuctionator(items)
    end
    return false, "Export function unavailable"
end

function AuctionatorProvider.IsScanActive()
    return MarketSync._auctionatorScanActive == true
end

function AuctionatorProvider.StartScan()
    if not (Auctionator and Auctionator.State) then return false end
    local frame = Auctionator.State.FullScanFrameRef
    local config = Auctionator.Config
    local options = config and config.Options
    local replicateOption = options and options.REPLICATE_SCAN
    if replicateOption and config.Get and not config.Get(replicateOption) then
        frame = Auctionator.State.IncrementalScanFrameRef or frame
    end
    if not frame or type(frame.InitiateScan) ~= "function" then
        return false, "Open the Auction House and load Auctionator's scan controls first"
    end
    if type(frame.CanInitiate) == "function" and not frame:CanInitiate() then
        return false, "Auctionator's scan is already running or still on cooldown"
    end
    if AuctionatorProvider.IsScanActive() then return false, "Auctionator scan is already running" end
    local ok, err = pcall(frame.InitiateScan, frame)
    if not ok then return false, tostring(err) end
    return true
end

function AuctionatorProvider.StopScan()
    local state = Auctionator and Auctionator.State
    local frame = state and (state.FullScanFrameRef or state.IncrementalScanFrameRef)
    if frame and type(frame.CancelScan) == "function" then
        local ok = pcall(frame.CancelScan, frame)
        return ok
    end
    return false
end

function AuctionatorProvider.Initialize()
    -- Hook Auctionator when ready
    if MarketSync.RegisterAuctionatorHooks then
        MarketSync.RegisterAuctionatorHooks()
    end
end

if MarketSync.Provider and MarketSync.Provider.Register then
    MarketSync.Provider.Register("auctionator", AuctionatorProvider)
end
