-- =============================================================
-- MarketSync - Core Module
-- Shared globals, database, and helper functions
-- =============================================================

MarketSync = MarketSync or {}

-- Escape handling: Registers frame with Blizzard's UISpecialFrames table
-- and attaches a key listener with keyboard propagation to guarantee Escape
-- closes the window reliably without tainting protected game paths.
function MarketSync.RegisterEscapeFrame(frame)
    if not frame then return end
    if MarketSync.Theme then MarketSync.Theme.Register(frame) end
    local name = frame.GetName and frame:GetName()

    -- Register with Blizzard UISpecialFrames (standard engine Esc-to-close)
    -- This allows Escape to close the window without capturing keyboard input,
    -- allowing full player movement, hotkeys, and normal chat typing.
    if name and UISpecialFrames then
        local found = false
        for _, n in ipairs(UISpecialFrames) do
            if n == name then
                found = true
                break
            end
        end
        if not found then
            table.insert(UISpecialFrames, name)
        end
    end
end

local ADDON_NAME = "MarketSync"
local PREFIX = "MarketSync"

MarketSync.ADDON_NAME = ADDON_NAME
MarketSync.PREFIX = PREFIX
MarketSync.ICON_COIN = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"

-- ================================================================
-- RESTRICTED / SECRET STRING DETECTION (WoW 11.0+ / 12.0+)
-- Prevents access violations and crashes when execution is tainted
-- and Blizzard passes protected / secret string values to chat handlers.
-- ================================================================
function MarketSync.IsSecretValue(val)
    if type(val) == "nil" then return false end
    if type(issecretvalue) == "function" then
        local ok, isSecret = pcall(issecretvalue, val)
        if ok and isSecret then return true end
    end
    if type(val) == "string" then
        local okFind = pcall(function() local _ = string.find(val, "") end)
        if not okFind then return true end
        local okEq = pcall(function() local _ = (val == "") end)
        if not okEq then return true end
    end
    return false
end

function MarketSync.IsSafeString(val)
    if type(val) ~= "string" then return false end
    if MarketSync.IsSecretValue(val) then return false end
    return true
end

-- Forever distributes one playset across numbered backend realms (e.g. 0 through 100,
-- such as "English 52", "English52", "English-52", "English 0", "English 100", "ClassicBetaPvP2").
-- Only the sync market comparison folds that suffix; character/routing identities and
-- existing saved realm partitions keep the original realm unchanged.
function MarketSync.NormalizeSyncRealm(realm)
    if type(realm) ~= "string" or realm == "" then return nil end
    local interface = GetBuildInfo and select(4, GetBuildInfo())
    local isForever = (tonumber(interface) == 16001)
        or (interface == nil and MarketSyncForeverScanner ~= nil)
    if isForever then
        -- Only strip trailing realm shard numbers (0-100+) if there is an alphabetical prefix
        if realm:match("%a") then
            -- Strip trailing number (0-100+) along with any preceding delimiter:
            -- spaces, hyphens, underscores, or hash symbols (e.g. "English 52", "English52", "English-52", "English_52", "English#52", "English 0", "English 100")
            local base = realm:gsub("[%s%-_#]*%d+$", "")
            -- Fold out spaces/hyphens/underscores and lowercase so "English 52", "English52", and "English" match identically
            local folded = string.lower(base):gsub("[%s%-_#]+", "")
            if folded ~= "" then
                return folded
            end
        end
    end
    return realm
end

function MarketSync.IsSameSyncRealm(left, right)
    local normLeft = MarketSync.NormalizeSyncRealm(left)
    local normRight = MarketSync.NormalizeSyncRealm(right)
    if not normLeft or normLeft == "" or not normRight or normRight == "" then
        return false
    end
    if normLeft == normRight then return true end
    -- Fallback for case-insensitive and whitespace-stripped equality
    return string.lower(tostring(normLeft)):gsub("[%s%-_]+", "") == string.lower(tostring(normRight)):gsub("[%s%-_]+", "")
end

function MarketSync.GetPlayerMarketFaction()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    if faction == "Horde" or faction == "Alliance" then return faction end
    return "Unknown"
end

local ANNIVERSARY_REALMS = {
    dreamscythe = true,
    nightslayer = true,
    maladath = true,
    doomhowl = true,
}

function MarketSync.GetClientFlavor()
    local interface = GetBuildInfo and select(4, GetBuildInfo())
    local toc = tonumber(interface) or 0
    if toc == 16001 or (interface == nil and MarketSyncForeverScanner ~= nil) or MarketSyncForeverScanner ~= nil or WOW_PROJECT_ID == 91 then
        return "forever"
    end
    if toc >= 100000 then
        return "retail"
    end
    local realm = (GetNormalizedRealmName and GetNormalizedRealmName())
        or (GetRealmName and GetRealmName())
        or ""
    local realmKey = string.lower(tostring(realm)):gsub("[%s%-_']+", "")
    if ANNIVERSARY_REALMS[realmKey] then
        return "anniversary"
    end
    if toc > 0 and toc < 20000 then
        return "classicEra"
    end
    if toc >= 20000 and toc < 100000 then
        return "classic"
    end
    return "classicEra"
end

local function GetAuctionRealmName()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if MarketSync.IsSafeString(realm) and realm ~= "" then return realm end
    realm = GetRealmName and GetRealmName()
    if MarketSync.IsSafeString(realm) and realm ~= "" then return realm end
end

function MarketSync.GetForeverRulesetForRealm(realm)
    local name = realm:lower():gsub("[^%a]", "")
    if name:match("roleplaypvp$") or name:match("rppvp$") then return "roleplaypvp" end
    if name:match("roleplay$") or name:match("rp$") then return "roleplay" end
    if name:match("hardcore$") or name:match("hc$") then return "hardcore" end
    if name:match("pvp$") then return "pvp" end
    if name:match("pve$") or name:match("normal$") then return "normal" end
end

function MarketSync.GetForeverAuctionRuleset()
    if MarketSync.GetClientFlavor() ~= "forever" then return end
    local rules = Enum and Enum.GameRule
    local active = C_GameRules and C_GameRules.IsGameRuleActive
    -- These flags describe the playset. Forever no longer exposes a layer's realm name.
    if active and rules and rules.PvPRuleset and rules.RPRuleset then
        local pvp = active(rules.PvPRuleset)
        local rp = active(rules.RPRuleset)
        if pvp then return rp and "roleplaypvp" or "pvp" end
        if rp then return "roleplay" end
        if rules.HardcoreRuleset and active(rules.HardcoreRuleset) then return "hardcore" end
        return "normal"
    end
    local realm = GetAuctionRealmName()
    return realm and MarketSync.GetForeverRulesetForRealm(realm)
end

function MarketSync.GetAuctionRealm()
    return GetAuctionRealmName() or MarketSync.GetForeverAuctionRuleset()
end

function MarketSync.GetPlayerScanName()
    if type(UnitName) ~= "function" then return end
    local name, surname = UnitName("player")
    if not MarketSync.IsSafeString(name) or name == "" then return end
    if MarketSync.GetClientFlavor() ~= "forever" then return name end
    if (not MarketSync.IsSafeString(surname) or surname == "") and type(UnitFullName) == "function" then
        local _, second = UnitFullName("player")
        surname = second
    end
    if MarketSync.IsSafeString(surname) and surname ~= "" then
        local realm = GetAuctionRealmName()
        local suffix = " " .. surname
        if not MarketSync.IsSameSyncRealm(surname, realm) and name:sub(-#suffix) ~= suffix then
            return name .. suffix
        end
    end
    return name
end

function MarketSync.RecordPersonalScan(realmDB, timestamp)
    realmDB.PersonalScanTime = timestamp
    realmDB.PersonalScanCharacter = MarketSync.GetPlayerScanName()
end

-- Removes rows the old MarketSyncData loader copied into GuildData (tagged
-- src = "DataPack" with no source of their own). They are not scans, so they
-- must not be synced or uploaded; tooltips read the pack directly instead.
-- Returns the number removed.
function MarketSync.PurgeDataPackRowsFromGuildData(realmDB)
    realmDB = realmDB or (MarketSync.GetRealmDB and MarketSync.GetRealmDB())
    local guildData = realmDB and realmDB.GuildData
    if type(guildData) ~= "table" then return 0 end
    local removed = 0
    for key, row in pairs(guildData) do
        if type(row) == "table" and row.src == "DataPack" and (row.source == nil or row.source == "DataPack") then
            guildData[key] = nil
            removed = removed + 1
        end
    end
    if removed > 0 and MarketSync.InvalidateIndexCache then MarketSync.InvalidateIndexCache() end
    return removed
end

-- Eliminates parallel copies of the same item between PersonalData and
-- GuildData. Each item stays only in whichever table holds the newest
-- observation (preserving any older history days from the dropped row).
-- Safe for sync: Data Pack rows are never moved into GuildData, and real
-- personal scans are kept whenever they are equal or newer.
function MarketSync.DeduplicateRealmStores(realmDB)
    realmDB = realmDB or (MarketSync.GetRealmDB and MarketSync.GetRealmDB())
    if type(realmDB) ~= "table" then return 0, 0 end
    local personal = realmDB.PersonalData
    local guild = realmDB.GuildData
    if type(personal) ~= "table" or type(guild) ~= "table" then return 0, 0 end

    local timeOf = MarketSync.GetEntryObservedTime
    local droppedPersonal, droppedGuild = 0, 0
    local function CopyMissingDays(dst, src, field)
        if type(src[field]) ~= "table" then return end
        if type(dst[field]) ~= "table" then dst[field] = {} end
        for dayKey, val in pairs(src[field]) do
            if dst[field][dayKey] == nil then dst[field][dayKey] = val end
        end
    end

    local sharedKeys = {}
    for dbKey in pairs(guild) do
        if personal[dbKey] ~= nil then
            sharedKeys[#sharedKeys + 1] = dbKey
        end
    end

    for _, dbKey in ipairs(sharedKeys) do
        local pRow = personal[dbKey]
        local gRow = guild[dbKey]
        if type(pRow) == "table" and type(gRow) == "table" then
            local pTime = (timeOf and timeOf(pRow)) or 0
            local gTime = (timeOf and timeOf(gRow)) or 0
            local pBucket = tonumber(pRow.latestBucket) or 0
            local gBucket = tonumber(gRow.latestBucket) or 0
            local guildNewer = (gTime > pTime) or (gTime == pTime and gBucket > pBucket)

            if guildNewer then
                -- Keep only the newer Guild row; preserve any history days missing from Guild.
                CopyMissingDays(gRow, pRow, "h")
                if pRow.source ~= "Data Pack" then
                    CopyMissingDays(gRow, pRow, "vh")
                end
                personal[dbKey] = nil
                droppedPersonal = droppedPersonal + 1
            elseif pRow.source ~= "Data Pack" then
                -- Personal scan is equal or newer: drop the superseded Guild copy.
                CopyMissingDays(pRow, gRow, "h")
                CopyMissingDays(pRow, gRow, "vh")
                guild[dbKey] = nil
                droppedGuild = droppedGuild + 1
            end
        end
    end

    if (droppedPersonal + droppedGuild) > 0 then
        if MarketSync.InvalidateSyncCounts then MarketSync.InvalidateSyncCounts() end
        if MarketSync.LogCacheEvent then
            MarketSync.LogCacheEvent(string.format(
                "|cff00ff00[Dedupe]|r Unified %d duplicate items (dropped %d stale personal, %d stale guild).",
                droppedPersonal + droppedGuild, droppedPersonal, droppedGuild))
        end
    end
    return droppedPersonal, droppedGuild
end

function MarketSync.IsWebAuctionRecord(record)
    return type(record) == "table" and (record.source == "Web" or record.source == "DataPack"
        or (record.src == "DataPack" and not record.source))
end

local recoveredAuctionKeys = {}

function MarketSync.GetFactionRealmKey()
    local faction = MarketSync.GetPlayerMarketFaction()
    local realm = GetAuctionRealmName()
    if realm then return realm .. "@" .. faction end
    if faction == "Unknown" then return nil end
    local ruleset = MarketSync.GetForeverAuctionRuleset()
    if not ruleset then return nil end
    local market = ruleset .. "@" .. faction
    local partitions = MarketSyncDB and MarketSyncDB.RealmData
    if not partitions or partitions[market] then return market end
    if recoveredAuctionKeys[market] and partitions[recoveredAuctionKeys[market]] then
        return recoveredAuctionKeys[market]
    end

    -- Reopen an unambiguous existing market. Do not adopt unqualified or blank-realm data.
    local recovered
    for key, partition in pairs(partitions) do
        local oldRealm, oldFaction = key:match("^(.+)@([^@]+)$")
        if oldFaction == faction and MarketSync.GetForeverRulesetForRealm(oldRealm) == ruleset
            and type(partition.PersonalData) == "table" and next(partition.PersonalData) then
            if recovered then return market end
            recovered = key
        end
    end
    recoveredAuctionKeys[market] = recovered
    return recovered or market
end

-- Use the existing realm wire field for a fail-closed faction boundary. Older
-- clients reject the qualified realm rather than importing the wrong market.
-- The realm part of the sync market. Forever does not expose a realm name, so
-- this is the ruleset there (pvp, normal, ...), the same market the saved data
-- is keyed by. nil means the market is not known yet (early login).
function MarketSync.GetSyncRealmName()
    return MarketSync.myRealm or MarketSync.GetAuctionRealm()
end

function MarketSync.GetSyncMarketRealm()
    local realm = MarketSync.GetSyncRealmName()
    return tostring(realm or "Unknown") .. "@" .. MarketSync.GetPlayerMarketFaction()
end

-- True when this client knows its sync market. A client that does not must stay
-- quiet instead of advertising "Unknown@..." to peers.
function MarketSync.HasSyncMarket()
    return MarketSync.GetSyncRealmName() ~= nil and MarketSync.GetPlayerMarketFaction() ~= "Unknown"
end

function MarketSync.IsSameSyncMarketRealm(remote, localRealm)
    if type(remote) ~= "string" or remote == "" then return false end
    local realm, faction = remote:match("^(.+)@([^@]+)$")
    -- An "Unknown" market never matches anyone.
    if not realm or string.lower(realm) == "unknown" then return false end
    localRealm = localRealm or MarketSync.GetSyncRealmName()
    local localFaction = MarketSync.GetPlayerMarketFaction()
    return localFaction ~= "Unknown" and faction == localFaction
        and MarketSync.IsSameSyncRealm(realm, localRealm)
end

-- Robust helper to get addon metadata across different WoW versions
function MarketSync.GetAddOnMetadata(addon, field)
    -- Modern WoW (10.0+)
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        return C_AddOns.GetAddOnMetadata(addon, field)
    -- Legacy WoW
    elseif GetAddOnMetadata then
        return GetAddOnMetadata(addon, field)
    end
    return nil
end

-- Cross-version item information helpers (Modern C_Item vs Legacy global)
function MarketSync.GetItemInfo(item)
    if not item then return nil end
    if C_Item and C_Item.GetItemInfo then
        return C_Item.GetItemInfo(item)
    elseif GetItemInfo then
        return GetItemInfo(item)
    end
    return nil
end

function MarketSync.GetItemInfoInstant(item)
    if not item then return nil end
    if C_Item and C_Item.GetItemInfoInstant then
        return C_Item.GetItemInfoInstant(item)
    elseif GetItemInfoInstant then
        return GetItemInfoInstant(item)
    end
    return nil
end

function MarketSync.GetDetailedItemLevelInfo(item)
    if not item then return 0 end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        return C_Item.GetDetailedItemLevelInfo(item)
    elseif GetDetailedItemLevelInfo then
        return GetDetailedItemLevelInfo(item)
    end
    return 0
end

function MarketSync.GetItemIcon(item)
    if not item then return nil end
    if C_Item and C_Item.GetItemIconByID then
        return C_Item.GetItemIconByID(item)
    elseif GetItemIcon then
        return GetItemIcon(item)
    end
    return nil
end

function MarketSync.RequestItemData(itemID)
    if C_Item and C_Item.RequestLoadItemDataByID then
        return C_Item.RequestLoadItemDataByID(itemID)
    elseif GetItemInfo then
        -- Legacy GetItemInfo starts an asynchronous cache lookup if needed.
        return GetItemInfo(itemID)
    end
end

function MarketSync.RegisterAddonPrefix(prefix)
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    if register then return register(prefix) end
    return false
end

function MarketSync.SendAddonMessage(prefix, text, channel, target)
    local send = C_ChatInfo and C_ChatInfo.SendAddonMessage or SendAddonMessage
    if send then return send(prefix, text, channel, target) end
    return false
end

-- A post-call hook cannot see return values. Only our own sends can report
-- acceptance/refusal without replacing another addon's API. Acceptance is local
-- API acceptance, not a delivery acknowledgment. Old clients return nil/true.
function MarketSync.SendAddonMessageChecked(prefix, text, channel, target)
    local ok, result = pcall(MarketSync.SendAddonMessage, prefix, text, channel, target)
    local accepted = ok and (result == nil or result == true or result == 0)
    local stats = MarketSync.SyncSendStats
    if not stats then
        stats = { attempts = 0, accepted = 0, refused = 0, errors = 0,
            attemptedBytes = 0, acceptedBytes = 0, refusedBytes = 0, byTransport = {} }
        MarketSync.SyncSendStats = stats
    end
    local bytes = type(text) == "string" and #text or 0
    stats.attempts = stats.attempts + 1
    stats.attemptedBytes = stats.attemptedBytes + bytes
    local kind = accepted and "accepted" or "refused"
    stats[kind] = stats[kind] + 1
    stats[kind .. "Bytes"] = stats[kind .. "Bytes"] + bytes
    if not ok then stats.errors = stats.errors + 1 end
    stats.lastResult = ok and tostring(result) or "API error"
    stats.lastAttemptAt = GetTime and GetTime() or time()
    if not accepted then stats.lastRefusalAt = stats.lastAttemptAt end
    local transport = tostring(channel or "UNKNOWN")
    local row = stats.byTransport[transport] or { attempts = 0, accepted = 0, refused = 0 }
    stats.byTransport[transport] = row
    row.attempts = row.attempts + 1; row[kind] = row[kind] + 1
    return accepted, ok and result or "API error"
end

-- ================================================================
-- BASE-36 ENCODING / DECODING
-- Compresses numeric payloads by ~30% (e.g. "50000" -> "11cg")
-- ================================================================
local B36_CHARS = "0123456789abcdefghijklmnopqrstuvwxyz"

function MarketSync.ToBase36(n)
    n = math.floor(tonumber(n) or 0)
    if n == 0 then return "0" end
    local result = ""
    local neg = n < 0
    if neg then n = -n end
    while n > 0 do
        local rem = n % 36
        result = string.sub(B36_CHARS, rem + 1, rem + 1) .. result
        n = math.floor(n / 36)
    end
    return neg and ("-" .. result) or result
end

function MarketSync.FromBase36(s)
    if not s or s == "" then return 0 end
    return tonumber(s, 36) or 0
end

-- Delimiter-safe and WoW-escape-safe printable Base-82 codec for Protocol 3
-- compact wire frames. Excludes ; , . : _ @ ~ | \ " ' whitespace and controls.
local B82_CHARS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!#$%&()*+-/<=>?[]^{}"
local B82_BASE = #B82_CHARS
local B82_MAP = {}
for i = 1, B82_BASE do
    B82_MAP[string.byte(B82_CHARS, i)] = i - 1
end

function MarketSync.ToBase82(n)
    n = math.floor(tonumber(n) or 0)
    if n < 0 then return nil end
    if n == 0 then return "0" end
    local chars = {}
    local idx = 0
    while n > 0 do
        local rem = n % B82_BASE
        idx = idx + 1
        chars[idx] = string.sub(B82_CHARS, rem + 1, rem + 1)
        n = math.floor(n / B82_BASE)
    end
    local rev = {}
    for i = 1, idx do rev[i] = chars[idx - i + 1] end
    return table.concat(rev)
end

function MarketSync.FromBase82(s)
    if type(s) ~= "string" or s == "" then return nil end
    local value = 0
    for i = 1, #s do
        local digit = B82_MAP[string.byte(s, i)]
        if digit == nil then return nil end
        value = value * B82_BASE + digit
    end
    return value
end

function MarketSync.GetServerTime()
    if GetServerTime then
        local st = GetServerTime()
        if st and st > 0 then return st end
    end
    return time()
end

-- ================================================================
-- GRANULAR TIME-SERIES
-- Maps the current UNIX time into a 30-minute tracking bucket
-- ================================================================
function MarketSync.GetCurrentBucket()
    -- Delegate to active provider (e.g. Unix 30-min bucket on Forever, Auctionator epoch on legacy)
    if MarketSync.Provider and MarketSync.Provider.GetCurrentBucket then
        return MarketSync.Provider.GetCurrentBucket()
    end
    local dayZero = Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0 or 1600000000
    local now = MarketSync.GetServerTime and MarketSync.GetServerTime() or time()
    return math.floor((now - dayZero) / 1800)
end

-- Main prefix for control messages (ADV, PULL, ACCEPT, REQ, RES, ERR)
MarketSync.RegisterAddonPrefix(PREFIX)

-- Data channel prefixes for parallel BRES bulk transfers.
-- Each prefix gets its own token bucket (10 burst, 1/sec regen).
-- 5 channels = 5 msg/sec sustained = ~80 items/sec with base-36 encoding.
MarketSync.DATA_PREFIXES = { "MSyncD1", "MSyncD2", "MSyncD3", "MSyncD4", "MSyncD5" }
for _, dp in ipairs(MarketSync.DATA_PREFIXES) do
    MarketSync.RegisterAddonPrefix(dp)
end

-- Dedicated update-notification backend prefix (GUILD / PARTY / RAID / INSTANCE_CHAT).
-- Broadcasts each client's addon version so stable releases can notify outdated users
-- without ever alerting on beta/RC prerelease builds.
MarketSync.VERSION_PREFIX = "MSyncVer"
MarketSync.RegisterAddonPrefix(MarketSync.VERSION_PREFIX)

-- ================================================================
-- DEBUG
-- ================================================================
function MarketSync.Debug(msg)
    if MarketSyncDB and MarketSyncDB.DebugMode then
        print("|cFF00FF00[MarketSync Debug]|r", msg)
    end
end

-- ================================================================
-- LINK-AWARE EDITBOX SUPPORT
-- Shift-click item links into focused addon editboxes without hijacking chat.
-- ================================================================
local _msLinkAware = {
    installed = false,
    activeEditBox = nil,
    registry = setmetatable({}, { __mode = "k" }),
}

local function InstallLinkAwareInsertHook()
    if _msLinkAware.installed then return end
    _msLinkAware.installed = true

    -- Hook HandleModifiedItemClick securely without overwriting ChatEdit_InsertLink.
    -- Overwriting ChatEdit_InsertLink causes taint on the chat edit box and prevents
    -- messages from being sent.
    if type(hooksecurefunc) == "function" and type(HandleModifiedItemClick) == "function" then
        hooksecurefunc("HandleModifiedItemClick", function(link)
            local editBox = _msLinkAware.activeEditBox
            if editBox and editBox:IsShown() and editBox:HasFocus() and link then
                local opts = _msLinkAware.registry[editBox]
                if opts and type(opts.onInsertLink) == "function" then
                    pcall(opts.onInsertLink, editBox, link)
                elseif editBox.Insert then
                    editBox:Insert(link)
                end
            end
        end)
    end
end

function MarketSync.RegisterLinkAwareEditBox(editBox, opts)
    if not editBox then return end
    InstallLinkAwareInsertHook()
    _msLinkAware.registry[editBox] = opts or {}

    editBox:HookScript("OnEditFocusGained", function(self)
        _msLinkAware.activeEditBox = self
    end)
    editBox:HookScript("OnEditFocusLost", function(self)
        if _msLinkAware.activeEditBox == self then
            _msLinkAware.activeEditBox = nil
        end
    end)
    editBox:HookScript("OnHide", function(self)
        if _msLinkAware.activeEditBox == self then
            _msLinkAware.activeEditBox = nil
        end
    end)
    if editBox.HookScript then
        editBox:HookScript("OnEscapePressed", function(self)
            self:ClearFocus()
        end)
    elseif editBox.SetScript and not editBox:GetScript("OnEscapePressed") then
        editBox:SetScript("OnEscapePressed", function(self)
            self:ClearFocus()
        end)
    end
end

-- ================================================================
-- DATABASE INITIALIZATION
-- ================================================================
local ITEM_INFO_CACHE_SCHEMA = 1
local itemInfoValidationRunning = false

function MarketSync.IsValidItemInfoCacheEntry(entry)
    return type(entry) == "table"
        and type(entry.n) == "string" and entry.n ~= ""
        and type(entry.r) == "number" and entry.r >= 0 and entry.r <= 8
        and type(entry.i) == "number" and entry.i >= 0
        and type(entry.m) == "number" and entry.m >= 0
        and type(entry.ic) == "number" and entry.ic > 0
        and type(entry.c) == "number" and entry.c >= 0
        and type(entry.s) == "number" and entry.s >= 0
end

function MarketSync.GetValidatedItemInfoCacheEntry(itemID)
    local cache = MarketSyncDB and MarketSyncDB.ItemInfoCache
    if type(cache) ~= "table" then return nil end
    local entry = cache[itemID]
    if entry and not MarketSync.IsValidItemInfoCacheEntry(entry) then
        cache[itemID] = nil
        return nil
    end
    return entry
end

-- Validate the existing metadata cache in bounded slices. Invalid rows are
-- refetched on demand; price snapshots and history are never touched.
function MarketSync.ValidateItemInfoCacheAsync()
    local cache = MarketSyncDB and MarketSyncDB.ItemInfoCache
    if type(cache) ~= "table" or itemInfoValidationRunning
        or MarketSyncDB.ItemInfoCacheSchema == ITEM_INFO_CACHE_SCHEMA then return end
    itemInfoValidationRunning = true
    local cursor, removed = next(cache), 0
    local function Step()
        local processed = 0
        while processed < 200 do
            if cursor == nil then
                itemInfoValidationRunning = false
                MarketSyncDB.ItemInfoCacheSchema = ITEM_INFO_CACHE_SCHEMA
                if removed > 0 and MarketSync.Debug then
                    MarketSync.Debug("Removed " .. removed .. " invalid item-info cache rows; they will be refetched as needed")
                end
                return
            end
            local itemID = cursor
            local entry = cache[itemID]
            cursor = next(cache, itemID)
            if type(itemID) ~= "number" or itemID <= 0 or not MarketSync.IsValidItemInfoCacheEntry(entry) then
                cache[itemID] = nil
                removed = removed + 1
            end
            processed = processed + 1
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0, Step)
        else
            itemInfoValidationRunning = false
        end
    end
    Step()
end

local function SafeL(key, fallback, ...)
    if MarketSync and MarketSync.L then
        local text = MarketSync.L(key, ...)
        if text ~= key then return text end
    end
    if select("#", ...) > 0 then
        return string.format(fallback, ...)
    end
    return fallback
end

function MarketSync.FormatLargeNumber(n)
    local num = math.floor(tonumber(n) or 0)
    if type(BreakUpLargeNumbers) == "function" then
        return BreakUpLargeNumbers(num)
    end
    return tostring(num)
end

function MarketSync.ResolveLiveOrCachedItem(itemID)
    local id = tonumber(itemID)
    if not id or id <= 0 then return nil end
    local name, link, quality, ilvl, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID
    if MarketSync.GetItemInfo then
        name, link, quality, ilvl, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID = MarketSync.GetItemInfo(id)
    elseif C_Item and C_Item.GetItemInfo then
        name, link, quality, ilvl, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID = C_Item.GetItemInfo(id)
    elseif GetItemInfo then
        name, link, quality, ilvl, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, sellPrice, classID, subClassID = GetItemInfo(id)
    end
    if name and name ~= "" then
        if MarketSyncDB then
            if type(MarketSyncDB.ItemInfoCache) ~= "table" then MarketSyncDB.ItemInfoCache = {} end
            local entry = MarketSyncDB.ItemInfoCache[id] or {}
            entry.n = name
            if quality ~= nil then entry.r = quality end
            if ilvl ~= nil then entry.i = ilvl end
            if minLevel ~= nil then entry.m = minLevel end
            if icon ~= nil then entry.ic = icon end
            if classID ~= nil then entry.c = classID end
            if subClassID ~= nil then entry.s = subClassID end
            if sellPrice ~= nil then entry.sp = tonumber(sellPrice) or entry.sp end
            MarketSyncDB.ItemInfoCache[id] = entry
        end
        return name, link, quality, icon, classID, subClassID, sellPrice
    end
    local cached = MarketSyncDB and type(MarketSyncDB.ItemInfoCache) == "table" and MarketSyncDB.ItemInfoCache[id]
    if cached and cached.n then
        return cached.n, nil, cached.r, cached.ic, cached.c, cached.s, cached.sp
    end
    return nil
end

function MarketSync.SyncItemInfoCacheLocale()
    if not MarketSyncDB then return end
    if type(MarketSyncDB.ItemInfoCache) ~= "table" then MarketSyncDB.ItemInfoCache = {} end
    local currentLocale = (type(GetLocale) == "function" and GetLocale()) or "enUS"
    if currentLocale == "enGB" then currentLocale = "enUS" end
    local prevLocale = MarketSyncDB.ItemInfoCacheLocale
    if (prevLocale ~= nil and prevLocale ~= currentLocale)
        or (prevLocale == nil and next(MarketSyncDB.ItemInfoCache) ~= nil) then
        MarketSyncDB.ItemInfoCache = {}
        MarketSyncDB.ItemInfoCacheSchema = nil
    end
    MarketSyncDB.ItemInfoCacheLocale = currentLocale
end

function MarketSync.InitializeDB()
    if not MarketSyncDB then
        MarketSyncDB = {
            BlockedUsers = {},
            PassiveSync = true,
            DebugMode = false,
            EnableDebuggingTab = true,
            EnableChatPriceCheck = true,
            EnableNotificationSounds = true,
            BuildCacheOnStartup = false,
            LowRamMode = true,
            OnDemandPersonal = true,
            OnDemandGuild = true,
            OnDemandNeutral = true,
            CacheSpeed = 2,
            ItemMetadata = {},
            HistoryLog = {},
            MinimapIcon = { hide = false, angle = 3.75 },
            PersonalData = {},
            NotificationSoundID = 8959, -- Raid Warning
            NotificationVolume = 1.0,
            NotificationMode = "on_scan",
            PerNotificationSounds = {},
        }
    end
    if not MarketSyncDB.HistoryLog then MarketSyncDB.HistoryLog = {} end
    if not MarketSyncDB.BlockedUsers then MarketSyncDB.BlockedUsers = {} end
    if MarketSyncDB.PassiveSync == nil then MarketSyncDB.PassiveSync = true end
    if MarketSyncDB.EnableNeutralSync == nil then MarketSyncDB.EnableNeutralSync = true end
    if MarketSyncDB.DebugMode == nil then MarketSyncDB.DebugMode = false end
    if MarketSyncDB.EnableDebuggingTab == nil then MarketSyncDB.EnableDebuggingTab = true end
    -- The first theme build stored Forever as its implicit default. Migrate that
    -- default once so older clients pick their native look automatically.
    if not MarketSyncDB.UIThemeAutoMigrated then
        if MarketSyncDB.UITheme == nil or MarketSyncDB.UITheme == "forever" then
            MarketSyncDB.UITheme = "auto"
        end
        MarketSyncDB.UIThemeAutoMigrated = true
    end
    if MarketSyncDB.UITheme ~= "legacy" and MarketSyncDB.UITheme ~= "forever" then
        MarketSyncDB.UITheme = "auto"
    end
    if MarketSyncDB.EnableChatPriceCheck == nil then MarketSyncDB.EnableChatPriceCheck = true end
    if MarketSyncDB.EnableTooltipProb == nil then MarketSyncDB.EnableTooltipProb = true end
    if MarketSyncDB.EnableTooltipAuctionPrice == nil then MarketSyncDB.EnableTooltipAuctionPrice = true end
    if MarketSyncDB.EnableTooltipNodePrice == nil then MarketSyncDB.EnableTooltipNodePrice = true end
    if MarketSyncDB.EnableProfessionCraftInfo == nil then MarketSyncDB.EnableProfessionCraftInfo = true end
    if MarketSyncDB.ShowRecipeListArrows == nil then MarketSyncDB.ShowRecipeListArrows = true end
    if MarketSyncDB.ShowRecipeListGold == nil then MarketSyncDB.ShowRecipeListGold = false end
    if MarketSyncDB.ShowRecipeListROI == nil then MarketSyncDB.ShowRecipeListROI = false end
    if MarketSyncDB.ColorblindMode == nil then MarketSyncDB.ColorblindMode = "off" end
    if MarketSyncDB.EnableTooltipCraftCost == nil then MarketSyncDB.EnableTooltipCraftCost = true end
    if MarketSyncDB.ShowItemsOnOtherCharacters == nil then MarketSyncDB.ShowItemsOnOtherCharacters = true end
    if MarketSyncDB.TooltipModifier == nil then MarketSyncDB.TooltipModifier = "SHIFT" end
    if MarketSyncDB.EnableProcessingTab == nil then MarketSyncDB.EnableProcessingTab = true end
    if MarketSyncDB.EnableAlertsTab == nil then MarketSyncDB.EnableAlertsTab = false end
    if MarketSyncDB.EnableForeverDisenchantBeta == nil then MarketSyncDB.EnableForeverDisenchantBeta = false end
    if MarketSyncDB.EnableAnalyticsTab == nil then MarketSyncDB.EnableAnalyticsTab = true end
    if MarketSyncDB.UseAuctionatorScanner == nil then
        MarketSyncDB.UseAuctionatorScanner = Auctionator ~= nil and Auctionator.Database ~= nil
    end
    if MarketSyncDB.EnableNotificationSounds == nil then MarketSyncDB.EnableNotificationSounds = true end
    if MarketSyncDB.LowRamMode == nil then MarketSyncDB.LowRamMode = true end
    if MarketSyncDB.LowRamKeepMain == nil then MarketSyncDB.LowRamKeepMain = false end
    if MarketSyncDB.OnDemandPersonal == nil then MarketSyncDB.OnDemandPersonal = true end
    if MarketSyncDB.OnDemandGuild == nil then MarketSyncDB.OnDemandGuild = true end
    if MarketSyncDB.OnDemandNeutral == nil then MarketSyncDB.OnDemandNeutral = true end
    if MarketSyncDB.BuildCacheOnStartup == nil then MarketSyncDB.BuildCacheOnStartup = false end
    if not MarketSyncDB.CacheSpeed then MarketSyncDB.CacheSpeed = 2 end
    if not MarketSyncDB.MinimapIcon then MarketSyncDB.MinimapIcon = { hide = false, angle = 3.75 } end
    if MarketSyncDB.MinimapIcon.lock == nil and MarketSyncDB.MinimapIcon.locked ~= nil then
        MarketSyncDB.MinimapIcon.lock = MarketSyncDB.MinimapIcon.locked == true
    end
    MarketSyncDB.MinimapIcon.locked = nil
    if not MarketSyncDB.NotificationSoundID then MarketSyncDB.NotificationSoundID = 8959 end
    if not MarketSyncDB.NotificationVolume then MarketSyncDB.NotificationVolume = 1.0 end
    if not MarketSyncDB.NotificationMode then MarketSyncDB.NotificationMode = "on_scan" end
    if not MarketSyncDB.AlertUndercutPct then MarketSyncDB.AlertUndercutPct = 10 end
    if MarketSync.MigrateNotificationSounds then MarketSync.MigrateNotificationSounds() end
    -- Legacy PurgeCycleDays is superseded by tiered retention (Hot/Warm/Cold/Purge).
    -- Default to 180 days (6 months of weekly macro-history) if not set.
    if MarketSyncDB.PurgeCycleDays == nil then MarketSyncDB.PurgeCycleDays = 180 end
    if MarketSyncDB.RetentionVersion == nil then MarketSyncDB.RetentionVersion = 1 end
    -- Persistent item info cache (global, not per-realm — item metadata is universal,
    -- but invalidates automatically if the player switches WoW client language)
    MarketSync.SyncItemInfoCacheLocale()

    if MarketSyncDB.AllowSyncInCombat == nil then MarketSyncDB.AllowSyncInCombat = true end
    if MarketSyncDB.AllowSyncInRaid == nil then MarketSyncDB.AllowSyncInRaid = false end
    if MarketSyncDB.AllowSyncInDungeon == nil then MarketSyncDB.AllowSyncInDungeon = false end
    if MarketSyncDB.AllowSyncInPvP == nil then MarketSyncDB.AllowSyncInPvP = false end
    if MarketSyncDB.AllowSyncInArena == nil then MarketSyncDB.AllowSyncInArena = false end

    if MarketSyncDB.AllowCacheInCombat == nil then MarketSyncDB.AllowCacheInCombat = true end
    if MarketSyncDB.AllowCacheInRaid == nil then MarketSyncDB.AllowCacheInRaid = false end
    if MarketSyncDB.AllowCacheInDungeon == nil then MarketSyncDB.AllowCacheInDungeon = false end
    if MarketSyncDB.AllowCacheInPvP == nil then MarketSyncDB.AllowCacheInPvP = false end
    if MarketSyncDB.AllowCacheInArena == nil then MarketSyncDB.AllowCacheInArena = false end
    
    if not MarketSyncDB.RealmData then MarketSyncDB.RealmData = {} end

    -- MIGRATION: Move old global data to the current realm's partition on first load
    local realm = GetAuctionRealmName()
    if realm and not MarketSyncDB.RealmData[realm] then
        MarketSyncDB.RealmData[realm] = {
            PersonalData = MarketSyncDB.PersonalData or {},
            ItemMetadata = MarketSyncDB.ItemMetadata or {},
            HistoryLog = MarketSyncDB.HistoryLog or {},
            PersonalScanTime = MarketSyncDB.PersonalScanTime,
            NeutralData = {},
            NeutralMeta = {},
            NeutralSync = {},
            NeutralScanTime = nil,
            NeutralSwarmTSF = nil,
            KnownCraftingRecipesByCharacter = {},
            KnownProfessionsByCharacter = {},
            NotificationRequests = {},
            NotificationState = {},
            NotificationSettings = {
                rearmBufferPct = 5,
                rearmAfterSec = 1800,
                defaultCooldownSec = 300,
            },
        }
    end
    
    -- Cleanup old global data
    MarketSyncDB.PersonalData = nil
    MarketSyncDB.ItemMetadata = nil
    MarketSyncDB.HistoryLog = nil
    MarketSyncDB.SyncStats = nil
    MarketSyncDB.WeeklySyncStats = nil
    MarketSyncDB.PersonalScanTime = nil

    -- MIGRATION (v0.5.2 → v0.5.3): Seed SwarmTSF from PersonalScanTime if missing.
    -- Without this, the first ADV after upgrade would broadcast TSF=0, making other
    -- clients think we have no freshness data and triggering an unnecessary PULL.
    local realmDB = MarketSyncDB.RealmData[realm]
    if realmDB and realmDB.PersonalScanTime and not realmDB.SwarmTSF then
        realmDB.SwarmTSF = realmDB.PersonalScanTime
    end

    if realmDB then
        if not realmDB.NeutralData then realmDB.NeutralData = {} end
        if not realmDB.NeutralMeta then realmDB.NeutralMeta = {} end
        if not realmDB.NeutralSync then realmDB.NeutralSync = {} end
        if not realmDB.KnownCraftingRecipesByCharacter then realmDB.KnownCraftingRecipesByCharacter = {} end
        if not realmDB.KnownProfessionsByCharacter then realmDB.KnownProfessionsByCharacter = {} end
        if not realmDB.NotificationRequests then realmDB.NotificationRequests = {} end
        if not realmDB.NotificationState then realmDB.NotificationState = {} end
        realmDB.SyncStats = nil
        realmDB.WeeklySyncStats = nil
        if not realmDB.NotificationSettings then
            realmDB.NotificationSettings = {
                rearmBufferPct = 5,
                rearmAfterSec = 1800,
                defaultCooldownSec = 300,
            }
        end
    end

    if MarketSync.Favorites and MarketSync.Favorites.Initialize then
        MarketSync.Favorites.Initialize()
    end
end

-- Auction records belong to a faction as well as a realm. Old unqualified
-- partitions stay intact as an archive: their prices may already contain both
-- factions, so assigning them to the first character to log in is unsafe.
local realmDBFallbackLogged = false
function MarketSync.GetRealmDB()
    local realm = MarketSync.GetFactionRealmKey()
    if not realm or not MarketSyncDB or not MarketSyncDB.RealmData then
        -- Callers index the result directly, so a temporary table is returned. Writes to it are lost.
        if MarketSyncDB and MarketSyncDB.DebugMode and not realmDBFallbackLogged then
            realmDBFallbackLogged = true
            MarketSync.Debug("GetRealmDB: no realm partition available; returning a temporary table, so writes are discarded.")
        end
        return {}
    end
    if not MarketSyncDB.RealmData[realm] then
        MarketSyncDB.RealmData[realm] = {
            PersonalData = {},
            ItemMetadata = {},
            HistoryLog = {},
            NeutralData = {},
            NeutralMeta = {},
            NeutralSync = {},
            NeutralScanTime = nil,
            NeutralSwarmTSF = nil,
            KnownCraftingRecipesByCharacter = {},
            KnownProfessionsByCharacter = {},
            NotificationRequests = {},
            NotificationState = {},
            NotificationSettings = {
                rearmBufferPct = 5,
                rearmAfterSec = 1800,
                defaultCooldownSec = 300,
            },
        }
        -- Profession knowledge is not an auction quote. Retain existing saved
        -- character recipes while starting fresh, separate price histories.
        local oldRealm = GetAuctionRealmName()
        local archived = MarketSyncDB.RealmData[oldRealm]
        if archived then
            MarketSyncDB.RealmData[realm].KnownCraftingRecipesByCharacter = archived.KnownCraftingRecipesByCharacter or {}
            MarketSyncDB.RealmData[realm].KnownProfessionsByCharacter = archived.KnownProfessionsByCharacter or {}
        end
    end
    local realmDB = MarketSyncDB.RealmData[realm]
    if not realmDB.GuildData then
        realmDB.GuildData = {}
        -- Earlier versions mixed received records into PersonalData. Preserve
        -- that cumulative history, separating records known to be received.
        for key, entry in pairs(realmDB.PersonalData or {}) do
            local copy = {}
            for field, value in pairs(entry) do
                if type(value) == "table" then
                    local history = {}
                    for day, point in pairs(value) do history[day] = point end
                    copy[field] = history
                else copy[field] = value end
            end
            realmDB.GuildData[key] = copy
            local meta = realmDB.ItemMetadata and realmDB.ItemMetadata[key]
            local receivedLatest = meta and meta.lastSource and meta.lastSource ~= "Self"
                and (not entry.observedAt or (tonumber(meta.lastTime) or 0) >= (tonumber(entry.observedAt) or 0))
            if receivedLatest then
                copy.source = meta.lastSource
                if tonumber(copy.latestBucket) and copy.latestBucket > 0 then
                    copy.observedAt = MarketSync.ScanDayToTimestamp(math.floor(copy.latestBucket / 48))
                        + copy.latestBucket % 48 * 1800
                else copy.observedAt = nil end
                realmDB.PersonalData[key] = nil
            else copy.source = "Personal"
            end
        end
    end
    if not realmDB.NeutralData then realmDB.NeutralData = {} end
    if not realmDB.NeutralMeta then realmDB.NeutralMeta = {} end
    if not realmDB.NeutralSync then realmDB.NeutralSync = {} end
    if not realmDB.KnownCraftingRecipesByCharacter then realmDB.KnownCraftingRecipesByCharacter = {} end
    if not realmDB.KnownProfessionsByCharacter then realmDB.KnownProfessionsByCharacter = {} end
    if not realmDB.NotificationRequests then realmDB.NotificationRequests = {} end
    if not realmDB.NotificationState then realmDB.NotificationState = {} end
    realmDB.SyncStats = nil
    realmDB.WeeklySyncStats = nil
    if not realmDB.NotificationSettings then
        realmDB.NotificationSettings = {
            rearmBufferPct = 5,
            rearmAfterSec = 1800,
            defaultCooldownSec = 300,
        }
    end
    return realmDB
end

-- ================================================================
-- CACHE SPEED PRESETS
-- ================================================================
-- Each level controls: batch size per tick, retry interval, re-request count, coroutine yield frequency, resolve debounce
MarketSync.CacheSpeedPresets = {
    [1] = { name = "Conservative",  batchSize = 25,  interval = 1.5,  requests = 5,    yieldEvery = 20,  resolveDelay = 1.0,  desc = "|cff888888Minimal CPU impact. Best for older hardware.\\nVery smooth but slower indexing.|r" },
    [2] = { name = "Balanced",      batchSize = 50,  interval = 0.8,  requests = 8,    yieldEvery = 50,  resolveDelay = 0.5,  desc = "|cff888888Good balance. Smooth performance for most PCs.\\nRecommended default.|r" },
    [3] = { name = "Aggressive",    batchSize = 100, interval = 0.5,  requests = 12,   yieldEvery = 100, resolveDelay = 0.3,  desc = "|cff888888Faster indexing with potential minor stutter.\\nUse if you have a high-end CPU.|r" },
    [4] = { name = "Maximum",       batchSize = 200, interval = 0.25, requests = 20,   yieldEvery = 200, resolveDelay = 0.1,  desc = "|cffff8800Fastest possible. Will likely cause frame drops.\\nOnly use if you want it done NOW.|r" },
}

-- ================================================================
-- ESTIMATED RAM USAGE
-- ================================================================
function MarketSync.GetEstimatedRAMUsage()
    local personalCount = 0
    local guildCount = 0
    local neutralCount = 0
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if realmDB and realmDB.PersonalData then
        for _ in pairs(realmDB.PersonalData) do personalCount = personalCount + 1 end
    end
    local liveStore = MarketSync.Provider and MarketSync.Provider.GetLiveStore()
        or (Auctionator and Auctionator.Database and Auctionator.Database.db)
    if liveStore then
        for _ in pairs(liveStore) do guildCount = guildCount + 1 end
    end
    if realmDB and realmDB.NeutralData then
        for _ in pairs(realmDB.NeutralData) do neutralCount = neutralCount + 1 end
    end
    local totalItems = personalCount + guildCount + neutralCount
    -- Lua search index overhead is ~0.95 KB per resolved entry. Count only the
    -- index rows actually in memory: Low RAM frees Personal and Guild once
    -- Latest is built, and Latest shares its entries with them while loaded.
    local loadedRows = 0
    local status = MarketSync.GetIndexStatus and MarketSync.GetIndexStatus()
    if status then
        if status.personalReady then loadedRows = loadedRows + (tonumber(status.personalResolved) or 0) end
        if status.guildReady then loadedRows = loadedRows + (tonumber(status.guildResolved) or 0) end
        if status.neutralReady then loadedRows = loadedRows + (tonumber(status.neutralResolved) or 0) end
        if status.latestReady and not (status.personalReady and status.guildReady) then
            loadedRows = loadedRows + (tonumber(status.latestCount) or 0)
        end
    else
        loadedRows = totalItems
    end
    local estMB = (loadedRows * 0.95) / 1024
    return estMB, totalItems, personalCount, guildCount, neutralCount, loadedRows
end

-- Diagnostic sizes are sampled Lua-table footprint estimates, not allocator
-- measurements. WoW only exposes whole-add-on memory; individual SavedVariables
-- and search indexes cannot be measured independently by the client API.
local function EstimateDiagnosticValue(value, depth, seen, budget)
    if budget.left <= 0 then return 0 end
    budget.left = budget.left - 1
    local kind = type(value)
    if kind == "string" then return #value + 24 end
    if kind == "number" or kind == "boolean" then return 8 end
    if kind ~= "table" or depth <= 0 or seen[value] then return 0 end
    seen[value] = true
    local bytes = 56
    for key, child in pairs(value) do
        bytes = bytes + 24 + EstimateDiagnosticValue(key, depth - 1, seen, budget)
            + EstimateDiagnosticValue(child, depth - 1, seen, budget)
        if budget.left <= 0 then break end
    end
    return bytes
end

local diagnosticTableCache = setmetatable({}, { __mode = "k" })
local function SampleDiagnosticTable(value, maxSamples, force)
    if type(value) ~= "table" then return { count = 0, estimatedKB = 0 } end
    local now = type(GetTime) == "function" and GetTime()
        or (type(time) == "function" and time() or 0)
    local cached = diagnosticTableCache[value]
    if not force and cached and now >= cached.at and now - cached.at < 15 then
        return cached.result
    end
    local count, samples, sampleBytes = 0, 0, 0
    for key, row in pairs(value) do
        count = count + 1
        if samples < maxSamples then
            samples = samples + 1
            local budget = { left = 300 }
            sampleBytes = sampleBytes + 24 + EstimateDiagnosticValue(key, 2, {}, budget)
                + EstimateDiagnosticValue(row, 5, {}, budget)
        end
    end
    local estimatedBytes = 56 + (samples > 0 and sampleBytes * count / samples or 0)
    local result = { count = count, estimatedKB = estimatedBytes / 1024, sampled = samples }
    diagnosticTableCache[value] = { at = now, result = result }
    return result
end

local function SampleGuildAndPackSplit(guildData, maxSamples)
    if type(guildData) ~= "table" then
        return { count = 0, estimatedKB = 0 }, { count = 0, estimatedKB = 0 }
    end
    local gCount, gSamples, gBytes = 0, 0, 0
    local pCount, pSamples, pBytes = 0, 0, 0
    for key, row in pairs(guildData) do
        local isPack = type(row) == "table" and row.src == "DataPack"
        if isPack then
            pCount = pCount + 1
            if pSamples < maxSamples then
                pSamples = pSamples + 1
                local budget = { left = 200 }
                pBytes = pBytes + 24 + EstimateDiagnosticValue(key, 2, {}, budget)
                    + EstimateDiagnosticValue(row, 4, {}, budget)
            end
        else
            gCount = gCount + 1
            if gSamples < maxSamples then
                gSamples = gSamples + 1
                local budget = { left = 200 }
                gBytes = gBytes + 24 + EstimateDiagnosticValue(key, 2, {}, budget)
                    + EstimateDiagnosticValue(row, 4, {}, budget)
            end
        end
    end
    local guildEst = (gCount > 0 and (56 + gBytes * gCount / math.max(1, gSamples)) or 0) / 1024
    local packEst = (pCount > 0 and (56 + pBytes * pCount / math.max(1, pSamples)) or 0) / 1024
    return { count = gCount, estimatedKB = guildEst }, { count = pCount, estimatedKB = packEst }
end

local function MeasureAddOnKB(addonName)
    if type(GetAddOnMemoryUsage) ~= "function" then return nil end
    if C_AddOns and C_AddOns.IsAddOnLoaded and addonName ~= "MarketSync" and not C_AddOns.IsAddOnLoaded(addonName) then
        return nil
    elseif type(IsAddOnLoaded) == "function" and addonName ~= "MarketSync" and not IsAddOnLoaded(addonName) then
        return nil
    end
    local ok, amount = pcall(GetAddOnMemoryUsage, addonName)
    if ok and type(amount) == "number" and amount >= 0 then
        return amount
    end
    return nil
end

-- Measured memory per MarketSync add-on (KB), including each loaded data
-- pack. The game charges memory to the add-on whose code allocated it, so
-- pack tables count under the pack, and rows the loader copies into
-- MarketSync's saved data count under MarketSyncData.
function MarketSync.GetMemoryBreakdown()
    if type(UpdateAddOnMemoryUsage) == "function" then pcall(UpdateAddOnMemoryUsage) end
    local out = {
        marketSync = MeasureAddOnKB("MarketSync") or 0,
        dataLoader = MeasureAddOnKB("MarketSyncData") or 0,
        ledger = MeasureAddOnKB("MarketSyncLedger") or 0,
        packs = {},
        packTotal = 0,
    }
    local count = (C_AddOns and C_AddOns.GetNumAddOns and C_AddOns.GetNumAddOns())
        or (type(GetNumAddOns) == "function" and GetNumAddOns()) or 0
    local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    for i = 1, count do
        local name = getInfo and getInfo(i)
        if type(name) == "string" and name:find("^MarketSyncData_") then
            local kb = MeasureAddOnKB(name)
            if kb and kb > 0 then
                out.packs[#out.packs + 1] = { name = name, kb = kb }
                out.packTotal = out.packTotal + kb
            end
        end
    end
    out.total = out.marketSync + out.dataLoader + out.ledger + out.packTotal
    return out
end

function MarketSync.GetDiagnosticsSnapshot(force)
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or {}
    local db = MarketSyncDB or {}
    local sampleLimit = 80
    local liveStore = MarketSync.Provider and MarketSync.Provider.GetLiveStore
        and MarketSync.Provider.GetLiveStore() or nil
    local guildPrices, dataPackActive = SampleGuildAndPackSplit(realmDB.GuildData, sampleLimit)
    local storage = {
        personal = SampleDiagnosticTable(realmDB.PersonalData, sampleLimit, force),
        guildPrices = guildPrices,
        dataPackActive = dataPackActive,
        guild = SampleDiagnosticTable(realmDB.ItemMetadata, sampleLimit, force),
        provider = SampleDiagnosticTable(liveStore, sampleLimit, force),
        neutral = SampleDiagnosticTable(realmDB.NeutralData, sampleLimit, force),
        history = SampleDiagnosticTable(realmDB.HistoryLog, sampleLimit, force),
        itemInfo = SampleDiagnosticTable(db.ItemInfoCache, sampleLimit, force),
        inventory = SampleDiagnosticTable(db.InventoryTracking, sampleLimit, force),
        recipes = SampleDiagnosticTable(realmDB.KnownCraftingRecipesByCharacter, sampleLimit, force),
        alerts = SampleDiagnosticTable(realmDB.NotificationRequests, sampleLimit, force),
    }
    local storedKB = 0
    for name, part in pairs(storage) do
        -- The provider store can be shared with Auctionator and may alias
        -- personal data. Report it separately, not as MarketSync-owned storage.
        if name ~= "provider" then storedKB = storedKB + part.estimatedKB end
    end

    local dataAddon = _G.MarketSyncData
    local packDB = _G.MarketSyncDataDB
    local dataPack = {
        loaded = type(dataAddon) == "table",
        flavor = type(dataAddon) == "table" and tostring(dataAddon.flavor or dataAddon.Flavor or "—") or "—",
        version = type(dataAddon) == "table" and tostring(dataAddon.version or dataAddon.Version or "—") or "—",
        importedMarket = type(dataAddon) == "table" and dataAddon.importedMarket or nil,
        partitionCount = 0,
        totalRecords = 0,
        estimatedKB = 0,
        partitions = {},
    }
    if type(dataAddon) == "table" then
        local dates = dataAddon.dates or dataAddon.Dates
        local compiled = dataAddon.compiledAt or dataAddon.date or dataAddon.Date
        if type(dates) == "table" and #dates > 0 then
            dataPack.dataDate = #dates == 1 and tostring(dates[1]) or string.format("%s to %s", dates[1], dates[#dates])
        elseif compiled then
            dataPack.dataDate = tostring(compiled)
        elseif type(dataAddon.generatedAt) == "number" and dataAddon.generatedAt > 0 then
            dataPack.dataDate = date("%Y-%m-%d", dataAddon.generatedAt)
        else
            dataPack.dataDate = "—"
        end
    end
    if type(packDB) == "table" then
        local currentPrices, currentLabel
        if type(dataAddon) == "table" and type(dataAddon.GetCurrentMarketPrices) == "function" then
            local okP, pTable, pLabel = pcall(dataAddon.GetCurrentMarketPrices)
            if okP then currentPrices, currentLabel = pTable, pLabel end
        end
        dataPack.currentMarketLabel = currentLabel or dataPack.importedMarket
        for partKey, partTable in pairs(packDB) do
            if type(partTable) == "table" then
                local sampled = SampleDiagnosticTable(partTable, sampleLimit, force)
                dataPack.partitionCount = dataPack.partitionCount + 1
                dataPack.totalRecords = dataPack.totalRecords + (sampled.count or 0)
                dataPack.estimatedKB = dataPack.estimatedKB + (sampled.estimatedKB or 0)
                table.insert(dataPack.partitions, {
                    key = tostring(partKey),
                    count = sampled.count or 0,
                    estimatedKB = sampled.estimatedKB or 0,
                    active = (currentPrices ~= nil and partTable == currentPrices),
                })
            end
        end
        table.sort(dataPack.partitions, function(a, b)
            if a.active ~= b.active then return a.active end
            if a.estimatedKB ~= b.estimatedKB then return a.estimatedKB > b.estimatedKB end
            return a.key < b.key
        end)
    end

    local indexes = MarketSync.GetIndexStatus and MarketSync.GetIndexStatus() or {}
    -- Rows actually in memory: a released index holds none, and Latest only
    -- adds rows of its own once Personal and Guild are released.
    local indexRows = (indexes.personalReady and tonumber(indexes.personalResolved) or 0)
        + (indexes.guildReady and tonumber(indexes.guildResolved) or 0)
        + (indexes.neutralReady and tonumber(indexes.neutralResolved) or 0)
    if indexes.latestReady and not (indexes.personalReady and indexes.guildReady) then
        indexRows = indexRows + (tonumber(indexes.latestCount) or 0)
    end
    local scanner = MarketSync.Scanner or {}
    local runtime = {
        indexRows = indexRows,
        indexEstimatedKB = indexRows * 0.95,
        recentResults = #(scanner.RecentResults or {}),
        scanQueue = #(scanner.Queue or {}),
        peers = SampleDiagnosticTable(MarketSync.SwarmPeers, sampleLimit).count,
    }

    if type(UpdateAddOnMemoryUsage) == "function" then pcall(UpdateAddOnMemoryUsage) end
    local addonKB = MeasureAddOnKB("MarketSync")
    local dataPackAddonKB = MeasureAddOnKB("MarketSyncData")
    local ledgerAddonKB = MeasureAddOnKB("MarketSyncLedger")
    local luaHeapKB
    if type(collectgarbage) == "function" then
        local ok, amount = pcall(collectgarbage, "count")
        if ok and type(amount) == "number" then luaHeapKB = amount end
    end

    return {
        addonKB = addonKB,
        dataPackAddonKB = dataPackAddonKB,
        memory = MarketSync.GetMemoryBreakdown and MarketSync.GetMemoryBreakdown() or nil,
        ledgerAddonKB = ledgerAddonKB,
        luaHeapKB = luaHeapKB,
        storage = storage,
        dataPack = dataPack,
        storedEstimatedKB = storedKB,
        runtime = runtime,
        indexes = indexes,
        scanner = {
            active = scanner.Active == true,
            full = scanner.FullScanMode == true,
            scope = scanner.ScanScope or "main",
            status = tostring(scanner.Status or "Idle"),
            current = tonumber(scanner.Progress and scanner.Progress.current) or 0,
            total = tonumber(scanner.Progress and scanner.Progress.total) or 0,
        },
        sync = MarketSync.GetSyncTaskStatus and MarketSync.GetSyncTaskStatus() or {},
        scanTimes = {
            personal = tonumber(realmDB.PersonalScanTime) or 0,
            full = tonumber(realmDB.FullScanTime) or 0,
            partial = tonumber(realmDB.PartialScanTime) or 0,
            neutral = tonumber(realmDB.NeutralScanTime) or 0,
        },
        network = {
            txRate = tonumber(MarketSync.TxRate) or 0,
            rxRate = tonumber(MarketSync.RxRate) or 0,
            otherBytes = tonumber(MarketSync.OtherTxBytesRate) or 0,
            otherAPIs = tonumber(MarketSync.OtherTxAPIRate) or 0,
            ownResults = MarketSync.SyncSendRates or {},
            otherTransports = MarketSync.OtherTransportRates or {},
        },
    }
end

function MarketSync.PrintDiagnosticsSnapshot()
    local snapshot = MarketSync.GetDiagnosticsSnapshot(true)
    local storage, runtime, index, pack = snapshot.storage, snapshot.runtime, snapshot.indexes, snapshot.dataPack or {}
    local scanner, sync, network = snapshot.scanner, snapshot.sync, snapshot.network
    local function DescribePart(label, part)
        if not part then return end
        print(string.format("[MarketSync diagnostics] %s: %d records, ~%.1f KB sampled footprint",
            label, part.count or 0, part.estimatedKB or 0))
    end
    print("|cffffd700[MarketSync diagnostics]|r Current in-memory snapshot; nothing was saved.")
    print(string.format("[MarketSync diagnostics] Add-on memory — MarketSync: %s; MarketSyncData: %s; MarketSyncLedger: %s; Lua memory for all addons: %s",
        snapshot.addonKB and string.format("%.1f KB", snapshot.addonKB) or "unavailable",
        snapshot.dataPackAddonKB and string.format("%.1f KB", snapshot.dataPackAddonKB) or (pack.loaded and "unavailable" or "not loaded"),
        snapshot.ledgerAddonKB and string.format("%.1f KB", snapshot.ledgerAddonKB) or "not loaded",
        snapshot.luaHeapKB and string.format("%.1f KB", snapshot.luaHeapKB) or "unavailable"))
    local memory = snapshot.memory
    if memory then
        print(string.format("[MarketSync diagnostics] Measured memory, all MarketSync add-ons: %.1f MB (MarketSync %.1f MB, MarketSyncData loader %.1f MB, data packs %.1f MB, Ledger %.1f MB)",
            (memory.total or 0) / 1024, (memory.marketSync or 0) / 1024, (memory.dataLoader or 0) / 1024,
            (memory.packTotal or 0) / 1024, (memory.ledger or 0) / 1024))
        for _, packInfo in ipairs(memory.packs or {}) do
            print(string.format("[MarketSync diagnostics]   %s: %.1f MB", packInfo.name, packInfo.kb / 1024))
        end
    end
    DescribePart("Personal", storage.personal)
    DescribePart("Guild sync prices", storage.guildPrices)
    DescribePart("DataPack active (in GuildData)", storage.dataPackActive)
    DescribePart("Guild metadata", storage.guild)
    DescribePart("Provider live store (shared, excluded from subtotal)", storage.provider)
    DescribePart("Neutral", storage.neutral)
    DescribePart("Item info cache", storage.itemInfo)
    DescribePart("Inventory tracking", storage.inventory)
    DescribePart("History", storage.history)
    DescribePart("Recipes", storage.recipes)
    DescribePart("Alerts", storage.alerts)
    if pack.loaded then
        print(string.format("[MarketSync diagnostics] MarketSyncData (%s v%s, %s): %d partitions, %d records, ~%.1f KB sampled",
            tostring(pack.flavor), tostring(pack.version), tostring(pack.dataDate or "—"),
            pack.partitionCount or 0, pack.totalRecords or 0, pack.estimatedKB or 0))
    end
    local function IndexState(ready, released, resolved, total, pending)
        if ready then return string.format("loaded %d/%d (%d pending)", resolved or 0, total or 0, pending or 0) end
        if released then return "released (rows kept in Latest)" end
        return "not loaded"
    end
    print(string.format("[MarketSync diagnostics] Indexes: personal %s; guild %s; neutral %s; latest %s; ~%.1f KB estimated in memory",
        IndexState(index.personalReady, index.personalReleased, index.personalResolved, index.personalTotal, index.personalPending),
        IndexState(index.guildReady, index.guildReleased, index.guildResolved, index.guildTotal, index.guildPending),
        IndexState(index.neutralReady, false, index.neutralResolved, index.neutralTotal, index.neutralPending),
        index.latestReady and string.format("loaded (%d items)", index.latestCount or 0) or "not loaded",
        runtime.indexEstimatedKB or 0))
    print(string.format("[MarketSync diagnostics] Scanner: %s; %d/%d; scope=%s; %s",
        scanner.active and "active" or "idle", scanner.current, scanner.total,
        scanner.scope, scanner.status))
    print(string.format("[MarketSync diagnostics] Sync: %s; scope=%s; control messages queued=%d (%d B); frozen (held back)=%d entries; pending=%d B (waiting to send); received=%d; sent=%d; throttled=%s",
        tostring(sync.phase or "unknown"), tostring(sync.scope or "unknown"), sync.controlQueued or 0,
        sync.queuedControlBytes or 0, sync.frozenEntryCount or 0, sync.pendingFrameBytes or 0,
        sync.receivedItems or 0, sync.sentItems or 0, tostring(sync.throttled == true)))
    print(string.format("[MarketSync diagnostics] Traffic: Tx %.1f items/s, Rx %.1f items/s; other-addon attempts %.0f B/s, %.1f API/s",
        network.txRate, network.rxRate, network.otherBytes, network.otherAPIs))
    local sends, queues = sync.sendStats or {}, sync.queueStats or {}
    print(string.format("[MarketSync diagnostics] Local API sends: %d accepted, %d refused; retries=%d, expired controls=%d, dropped controls=%d, aborted=%d",
        sends.accepted or 0, sends.refused or 0, queues.retries or 0, queues.expired or 0, queues.dropped or 0, queues.aborted or 0))
    print(string.format("[MarketSync diagnostics] Wait: %s; frame attempts=%d; next retry=%.1fs; oldest control=%.1fs",
        tostring(sync.waitReason or "none"), sync.frameAttempts or 0, sync.retryIn or 0, sync.oldestControlAge or 0))
    if sync.lastFailure then print("[MarketSync diagnostics] Last sender failure: " .. sync.lastFailure.reason) end
    for kind, rate in pairs(network.otherTransports or {}) do
        print(string.format("[MarketSync diagnostics] External %s attempts: %.1f API/s, %.0f payload B/s (WoW did not report whether they were accepted)", kind, rate.apiRate, rate.rate))
    end
end

-- ================================================================
-- SETTINGS NAVIGATION HELPER
-- ================================================================
function MarketSync.OpenSettings()
    local opened = false
    if Settings and Settings.OpenToCategory and MarketSync.SettingsCategory then
        local id = type(MarketSync.SettingsCategory) == "table" and MarketSync.SettingsCategory.GetID and MarketSync.SettingsCategory:GetID() or MarketSync.SettingsCategory
        local ok = pcall(Settings.OpenToCategory, id)
        if ok then opened = true end
    end
    if not opened and InterfaceOptionsFrame_OpenToCategory then
        local ok = pcall(InterfaceOptionsFrame_OpenToCategory, "MarketSync")
        if not ok and MarketSync.SettingsPanel then
            pcall(InterfaceOptionsFrame_OpenToCategory, MarketSync.SettingsPanel)
        else
            pcall(InterfaceOptionsFrame_OpenToCategory, "MarketSync")
        end
        opened = true
    end
    -- Configuration is no longer duplicated in the portable window.
    if not opened then
        print("|cFFFF8800[MarketSync]|r Unable to open AddOns settings right now. Try again outside combat.")
    end
end

-- ================================================================
-- BLOCK / TRACK FUNCTIONS
-- ================================================================
function MarketSync.IsBlocked(user)
    return MarketSyncDB and MarketSyncDB.BlockedUsers and MarketSyncDB.BlockedUsers[user]
end

-- mode "block" or "unblock" makes the change explicit and reports when nothing would change.
-- Without a mode it flips the current state (used by the UI buttons).
function MarketSync.ToggleBlock(user, mode)
    if not MarketSyncDB then MarketSync.InitializeDB() end
    local blocked = MarketSyncDB.BlockedUsers[user] and true or false
    if mode == "block" and blocked then
        print(string.format("|cFF00FF00[MarketSync]|r %s is already blocked.", user))
        return
    elseif mode == "unblock" and not blocked then
        print(string.format("|cFF00FF00[MarketSync]|r %s is not blocked.", user))
        return
    end
    if blocked then
        MarketSyncDB.BlockedUsers[user] = nil
        print(string.format("|cFF00FF00[MarketSync]|r Unblocked %s.", user))
    else
        MarketSyncDB.BlockedUsers[user] = true
        print(string.format("|cFFFF0000[MarketSync]|r Blocked %s.", user))
    end
end

function MarketSync.TrackSync(sender, count)
    return
end

local SyncContributorCache = {
    builtAt = 0,
    list = {},
    latestUser = nil,
    latestTime = 0,
}

local function NormalizeContributor(source)
    if not source or source == "" then return nil end
    if source == "Personal" or source == "Unknown" then return nil end
    return tostring(source)
end

local function BuildSyncContributorCache()
    local realmDB = MarketSync.GetRealmDB()
    local seen = {}
    local list = {}
    local latestUser, latestTime = nil, 0

    if realmDB and realmDB.ItemMetadata then
        for _, meta in pairs(realmDB.ItemMetadata) do
            if type(meta) == "table" then
                local source = NormalizeContributor(meta.lastSource or meta.source)
                local stamp = tonumber(meta.lastTime or meta.time) or 0
                if source and not seen[source] then
                    seen[source] = true
                    table.insert(list, source)
                end
                if source and stamp > latestTime then
                    latestTime = stamp
                    latestUser = source
                end
            end
        end
    end

    if realmDB and realmDB.NeutralMeta then
        for _, meta in pairs(realmDB.NeutralMeta) do
            if type(meta) == "table" then
                local source = NormalizeContributor(meta.source)
                local stamp = tonumber(meta.time) or 0
                if source and not seen[source] then
                    seen[source] = true
                    table.insert(list, source)
                end
                if source and stamp > latestTime then
                    latestTime = stamp
                    latestUser = source
                end
            end
        end
    end

    table.sort(list, function(a, b)
        return string.lower(a) < string.lower(b)
    end)

    SyncContributorCache.builtAt = time()
    SyncContributorCache.list = list
    SyncContributorCache.latestUser = latestUser
    SyncContributorCache.latestTime = latestTime
end

function MarketSync.InvalidateSyncContributorCache()
    SyncContributorCache.builtAt = 0
    SyncContributorCache.list = {}
    SyncContributorCache.latestUser = nil
    SyncContributorCache.latestTime = 0
end

function MarketSync.GetSyncContributorSnapshot(forceRebuild)
    local now = time()
    if forceRebuild or (now - (SyncContributorCache.builtAt or 0)) >= 10 then
        BuildSyncContributorCache()
    end

    local out = {}
    for i, name in ipairs(SyncContributorCache.list or {}) do
        out[i] = name
    end

    return out, SyncContributorCache.latestUser, SyncContributorCache.latestTime
end

function MarketSync.GetLatestSyncContributor(forceRebuild)
    local _, latestUser, latestTime = MarketSync.GetSyncContributorSnapshot(forceRebuild)
    return latestUser, latestTime
end

function MarketSync.GetLatestAuctionScan(scope)
    local realmDB = MarketSync.GetRealmDB()
    if scope == "neutral" then
        return realmDB.NeutralScanCharacter or "Neutral", tonumber(realmDB.NeutralScanTime) or 0, "neutral"
    end

    local source = realmDB.PersonalScanCharacter or "Personal"
    local latest = tonumber(realmDB.PersonalScanTime) or 0
    local kind = "personal"
    if scope ~= "guild" then return source, latest, kind end

    local metadata = realmDB.ItemMetadata or {}
    for key, record in pairs(realmDB.GuildData or {}) do
        if MarketSync.IsWebAuctionRecord(record) and (tonumber(record.m) or 0) > 0 then
            local timestamp = tonumber(record.t or record.observedAt) or 0
            if timestamp > latest then source, latest, kind = "Web", timestamp, "web" end
        elseif type(record) == "table" and record.source ~= "Personal" and record.source ~= "Self" then
            local meta = metadata[key]
            local character = record.source or (meta and (meta.lastSource or meta.source))
            if MarketSync.IsSafeString(character) and character ~= "" and character ~= "Self" and character ~= "Personal" then
                local timestamp = tonumber(record.observedAt) or tonumber(meta and (meta.lastTime or meta.time)) or 0
                if timestamp > latest or (timestamp > 0 and timestamp == latest and (kind == "web"
                    or (kind == "guild" and character < source))) then
                    source, latest, kind = character, timestamp, "guild"
                end
            end
        end
    end
    if kind == "guild" and MarketSync.StripKnownRealmSuffix then
        source = MarketSync.StripKnownRealmSuffix(source)
    end
    return source, latest, kind
end

function MarketSync.FormatAuctionScanStatus(scope)
    local source, timestamp, kind = MarketSync.GetLatestAuctionScan(scope)
    if timestamp <= 0 then
        local empty = scope == "personal" and "No personal scan data"
            or (scope == "neutral" and "No neutral data yet" or "No sync data yet")
        return "|cffff8800" .. empty .. "|r", ""
    end
    local label = kind == "neutral" and "|cff00ccffLast Neutral Scan|r"
        or (kind == "guild" and "|cff00ff00Last Guild Sync|r"
        or (scope == "personal" and "|cff00ff00Last Personal Scan|r" or "|cff00ff00Latest Data|r"))
    return "|cffffd700" .. MarketSync.FormatRealmTime(timestamp) .. " " .. source .. "|r", label
end

-- ================================================================
-- TIERED RETENTION: Compact Record Helpers
-- ================================================================
-- Compact format uses prefix markers to distinguish from raw bucket strings:
--   Raw:    "5:b4:a,11:b2:c,23:b6:8"   (bucketOffset:b36price:b36qty, ...)
--   Daily:  "D:b36min:b36max:b36avg:b36vol"   (D = daily summary)
--   Weekly: "W:b36min:b36max:b36avg:b36vol"   (W = weekly summary)

-- Tier boundaries (days from current scan day)
MarketSync.RETENTION_HOT_DAYS  = 7    -- Full 30-min resolution (synced)
MarketSync.RETENTION_WARM_DAYS = 30   -- Daily summaries (local)
MarketSync.RETENTION_COLD_DAYS = 180  -- Weekly summaries (local, 6 months)

-- "History kept" preference (MarketSyncDB.HistoryKept). Full matches the
-- constants above. Smaller presets keep less saved data: the tiers shrink and a
-- Data Pack import carries fewer days of history (importDays; 0 = latest price only).
MarketSync.HISTORY_PRESETS = {
    light    = { label = "Light",    hot = 1,  warm = 7,  cold = 30,  importDays = 0,
                 desc = "Smallest saved data: 1 day of detail, daily summaries to 7 days, weekly to 30 days. Data Pack imports keep the latest price only." },
    standard = { label = "Standard", hot = 7,  warm = 30, cold = 90,  importDays = 1,
                 desc = "7 days of detail, daily summaries to 30 days, weekly to 90 days. Data Pack imports keep the latest price and its day." },
    full     = { label = "Full",     hot = 14, warm = 30, cold = 180, importDays = 3,
                 desc = "14 days of detail, daily summaries to 30 days, weekly to 180 days. Data Pack imports keep the latest price and 3 days of history." },
}
MarketSync.HISTORY_PRESET_ORDER = { "light", "standard", "full" }

function MarketSync.GetHistoryKept()
    local key = MarketSyncDB and MarketSyncDB.HistoryKept
    if type(key) == "string" and MarketSync.HISTORY_PRESETS[key] then return key end
    return "standard"
end

function MarketSync.GetRetentionDays()
    local preset = MarketSync.HISTORY_PRESETS[MarketSync.GetHistoryKept()]
    return preset.hot, preset.warm, preset.cold, preset.importDays
end

-- Applies a preset. Shrinking takes effect on the next retention pass, which
-- is started here so saved data trims without waiting for the timer.
function MarketSync.SetHistoryKept(key)
    if not MarketSync.HISTORY_PRESETS[key] or not MarketSyncDB then return false end
    MarketSyncDB.HistoryKept = key
    if MarketSync.DownsampleRetention then MarketSync.DownsampleRetention() end
    return true
end

-- Each price key (including p:itemID:suffix) has at most one observation per
-- half-hour bucket. Replacing a repeat scan prevents unbounded hot histories.
function MarketSync.UpsertScanBucket(histStr, bucketOffset, price, quantity)
    local offset = tonumber(bucketOffset)
    if not offset or offset < 0 or offset >= 48 then return histStr end
    local point = string.format("%d:%s:%s", offset,
        MarketSync.ToBase36(price), MarketSync.ToBase36(quantity))
    if not histStr or histStr == "" or MarketSync.IsCompactRecord(histStr) then return point end

    local lastOffset = tonumber(histStr:match("(%d+):[%w%-]+:[%w%-]+$"))
    if lastOffset == offset then
        local beforeLast = histStr:match("^(.*),[^,]+$")
        if not beforeLast then return point end
        if not beforeLast:match("^" .. offset .. ":")
            and not beforeLast:find("," .. offset .. ":", 1, true) then
            return beforeLast .. "," .. point
        end
    end
    if lastOffset and lastOffset < offset then
        local token = "," .. offset .. ":"
        if not histStr:match("^" .. offset .. ":") and not histStr:find(token, 1, true) then
            return histStr .. "," .. point
        end
    end

    local byOffset = {}
    for oldOffset, oldPrice, oldQuantity in histStr:gmatch("(%d+):([%w%-]+):([%w%-]+)") do
        local number = tonumber(oldOffset)
        if number and number >= 0 and number < 48 then
            byOffset[number] = oldOffset .. ":" .. oldPrice .. ":" .. oldQuantity
        end
    end
    byOffset[offset] = point
    local ordered = {}
    for number = 0, 47 do
        if byOffset[number] then ordered[#ordered + 1] = byOffset[number] end
    end
    return table.concat(ordered, ",")
end

-- Repair histories written before bucket upserts. Last observation wins.
function MarketSync.DeduplicateScanBuckets(histStr)
    if type(histStr) ~= "string" or histStr == "" or MarketSync.IsCompactRecord(histStr) then return histStr end
    local byOffset, count, valid = {}, 0, 0
    for offset, price, quantity in histStr:gmatch("(%d+):([%w%-]+):([%w%-]+)") do
        count = count + 1
        local number = tonumber(offset)
        if number and number >= 0 and number < 48 then
            if not byOffset[number] then valid = valid + 1 end
            byOffset[number] = offset .. ":" .. price .. ":" .. quantity
        end
    end
    if count == valid then return histStr end
    local ordered = {}
    for number = 0, 47 do
        if byOffset[number] then ordered[#ordered + 1] = byOffset[number] end
    end
    return table.concat(ordered, ",")
end

function MarketSync.IsCompactRecord(str)
    if not str or type(str) ~= "string" or #str < 2 then return false end
    local prefix = str:sub(1, 2)
    return prefix == "D:" or prefix == "W:"
end

-- Compacts a raw 30-min bucket string into a daily summary "D:min:max:avg:vol"
function MarketSync.CompactDayString(histStr)
    if not histStr or histStr == "" then return nil end
    if MarketSync.IsCompactRecord(histStr) then return histStr end

    local minPrice, maxPrice, sumPrice, totalVol, count = math.huge, 0, 0, 0, 0
    for _, p_b36, q_b36 in string.gmatch(histStr, "(%d+):([%w%-]+):([%w%-]+)") do
        local price = MarketSync.FromBase36(p_b36)
        local qty = MarketSync.FromBase36(q_b36)
        if price > 0 then
            if price < minPrice then minPrice = price end
            if price > maxPrice then maxPrice = price end
            sumPrice = sumPrice + price
            totalVol = totalVol + qty
            count = count + 1
        end
    end
    if count == 0 then return nil end
    local avg = math.floor(sumPrice / count)
    return string.format("D:%s:%s:%s:%s",
        MarketSync.ToBase36(minPrice), MarketSync.ToBase36(maxPrice),
        MarketSync.ToBase36(avg), MarketSync.ToBase36(totalVol))
end

-- Parses a compact record string. Returns nil if not compact.
-- Returns: { type="daily"|"weekly", min=N, max=N, avg=N, volume=N }
function MarketSync.ParseCompactRecord(str)
    if not str or type(str) ~= "string" or #str < 2 then return nil end
    local prefix = str:sub(1, 1)
    if prefix ~= "D" and prefix ~= "W" then return nil end
    local minB36, maxB36, avgB36, volB36 = str:match("^[DW]:([%w%-]+):([%w%-]+):([%w%-]+):([%w%-]+)$")
    if not minB36 then return nil end
    return {
        type = (prefix == "D") and "daily" or "weekly",
        min = MarketSync.FromBase36(minB36),
        max = MarketSync.FromBase36(maxB36),
        avg = MarketSync.FromBase36(avgB36),
        volume = MarketSync.FromBase36(volB36),
    }
end

-- Merges two compact records into one combined weekly summary.
-- Used when aggregating daily compacts into weekly summaries.
function MarketSync.MergeCompactRecords(a, b)
    if not a then return b end
    if not b then return a end
    local aVol = a.volume or 1
    local bVol = b.volume or 1
    local totalVol = aVol + bVol
    local aWeight = (a.avg or 0) * aVol
    local bWeight = (b.avg or 0) * bVol
    local mergedAvg = totalVol > 0 and math.floor((aWeight + bWeight) / totalVol) or math.floor(((a.avg or 0) + (b.avg or 0)) / 2)
    return {
        type = "weekly",
        min = math.min(a.min or math.huge, b.min or math.huge),
        max = math.max(a.max or 0, b.max or 0),
        avg = mergedAvg,
        volume = totalVol,
    }
end

-- ================================================================
-- METADATA PRUNING (Hybrid Retention Policy)
-- ================================================================
-- Prevents unbounded RAM growth from ItemMetadata accumulation.
-- Tier 1: Cap per-item `days` sub-tables to the N most recent scan days, and
--         pack `{ source, time }` tables into compact "source|time" strings.
-- Tier 2: Remove entire metadata entries for items not seen in 30 days.
-- Designed to run once per login (deferred, low-priority).
local MAX_DAYS_PER_ITEM = 2          -- Keep only the 2 most recent day entries per item
local STALE_THRESHOLD_SECONDS = 30 * 86400  -- 30 days in seconds

function MarketSync.PackMetaDay(source, timestamp)
    local s = type(source) == "string" and source or ""
    local t = tonumber(timestamp)
    if t and t > 0 then
        return s .. "|" .. math.floor(t)
    end
    return s
end

function MarketSync.UnpackMetaDay(value)
    if type(value) == "table" then
        return value.source, tonumber(value.time)
    elseif type(value) == "string" then
        local src, ts = value:match("^(.*)|(%d+)$")
        if src ~= nil then
            return (src ~= "" and src or nil), tonumber(ts)
        end
        return (value ~= "" and value or nil), nil
    end
    return nil, nil
end

function MarketSync.PruneMetadata()
    local realmDB = MarketSync.GetRealmDB()
    if not realmDB or not realmDB.ItemMetadata then return end

    local now = time()
    local prunedItems = 0      -- Entire entries removed (stale)
    local trimmedDays = 0      -- Individual day sub-entries trimmed
    local packedDays = 0       -- Legacy table entries compacted to strings
    local totalItems = 0

    for key, meta in pairs(realmDB.ItemMetadata) do
        totalItems = totalItems + 1

        -- TIER 2: Remove entire entry if lastTime is older than 30 days
        local lastTime = meta.lastTime or meta.time or 0
        if lastTime > 0 and (now - lastTime) > STALE_THRESHOLD_SECONDS then
            realmDB.ItemMetadata[key] = nil
            prunedItems = prunedItems + 1
        else
            -- TIER 1: Cap days sub-table to MAX_DAYS_PER_ITEM most recent entries
            if meta.days then
                -- Collect all day keys and sort descending (most recent first)
                local dayKeys = {}
                for dayStr in pairs(meta.days) do
                    dayKeys[#dayKeys + 1] = dayStr
                end

                if #dayKeys > MAX_DAYS_PER_ITEM then
                    table.sort(dayKeys, function(a, b)
                        return (tonumber(a) or 0) > (tonumber(b) or 0)
                    end)

                    -- Remove entries beyond the cap
                    for i = MAX_DAYS_PER_ITEM + 1, #dayKeys do
                        meta.days[dayKeys[i]] = nil
                        trimmedDays = trimmedDays + 1
                    end
                end

                -- Migrate remaining legacy { source, time } tables into packed strings
                for dayStr, entry in pairs(meta.days) do
                    if type(entry) == "table" then
                        meta.days[dayStr] = MarketSync.PackMetaDay(entry.source, entry.time)
                        packedDays = packedDays + 1
                    end
                end
            end
        end
    end

    if prunedItems > 0 or trimmedDays > 0 or packedDays > 0 then
        MarketSync.Debug(string.format(
            "PruneMetadata: %d/%d stale items removed, %d day-entries trimmed, %d packed (cap: %d days/item, stale: %dd)",
            prunedItems, totalItems, trimmedDays, packedDays, MAX_DAYS_PER_ITEM, STALE_THRESHOLD_SECONDS / 86400
        ))
        if MarketSyncDB and MarketSyncDB.DebugMode then
            print(string.format(
                "|cFF00FF00[MarketSync]|r Pruned metadata: %d stale items removed, %d day-entries trimmed.",
                prunedItems, trimmedDays
            ))
        end
    end
end

-- ================================================================
-- TIME FORMATTING HELPER
-- ================================================================
function MarketSync.FormatRealmTime(timestamp, formatStr)
    if not timestamp then return "" end
    formatStr = formatStr or "%H:%M RT"
    
    local sHour, sMinute = GetGameTime()
    local lDate = date("*t")
    
    local sTotal = sHour * 60 + sMinute
    local lTotal = lDate.hour * 60 + lDate.min
    
    local diffMins = sTotal - lTotal
    
    -- Handle day wrapping across time zones
    if diffMins > 12 * 60 then
        diffMins = diffMins - 24 * 60
    elseif diffMins < -12 * 60 then
        diffMins = diffMins + 24 * 60
    end
    
    local adjustedTime = timestamp + (diffMins * 60)
    return date(formatStr, adjustedTime)
end

function MarketSync.FormatRealmDateString(timestamp)
    if not timestamp then return SafeL("LABEL_UNKNOWN", "Unknown") end
    
    local sHour, sMinute = GetGameTime()
    local lDate = date("*t")
    local diffMins = (sHour * 60 + sMinute) - (lDate.hour * 60 + lDate.min)
    if diffMins > 12 * 60 then diffMins = diffMins - 24 * 60
    elseif diffMins < -12 * 60 then diffMins = diffMins + 24 * 60 end
    
    local adjustedTime = timestamp + (diffMins * 60)
    local adjustedNow = time() + (diffMins * 60)
    
    local d1 = date("*t", adjustedTime)
    local d2 = date("*t", adjustedNow)
    
    if d1.year == d2.year and d1.month == d2.month and d1.day == d2.day then
        return SafeL("DATE_TODAY_RT", "Today at %s RT", date("%H:%M", adjustedTime))
    end
    
    local yesterday = adjustedNow - 86400
    local dy = date("*t", yesterday)
    if d1.year == dy.year and d1.month == dy.month and d1.day == dy.day then
        return SafeL("DATE_YESTERDAY_RT", "Yesterday at %s RT", date("%H:%M", adjustedTime))
    end
    
    return SafeL("DATE_MONTH_DAY_RT", "%s at %s RT", date("%b %d", adjustedTime), date("%H:%M", adjustedTime))
end

function MarketSync.ParseItemIDFromDBKey(dbKey)
    if type(dbKey) == "number" then return dbKey end
    if type(dbKey) ~= "string" then return nil end

    local variantID, suffixID = dbKey:match("^p:(%d+):(%-?%d+)$")
    if variantID then
        return tonumber(variantID), tonumber(suffixID)
    end

    local itemString = dbKey:match("|H(item:[^|]+)|h") or dbKey:match("^(item:%d+[^%s|]*)")
    if itemString then
        local fields = {}
        for field in itemString:gmatch("([^:]+)") do
            fields[#fields + 1] = field
        end
        return tonumber(fields[2]), tonumber(fields[8])
    end

    local idStr = dbKey:match("^item:(%d+)")
        or dbKey:match("^gr:(%d+)")
        or dbKey:match("^g:(%d+)")
        or dbKey:match("^p:(%d+)")
        or dbKey:match("^(%d+)$")
        or dbKey:match("(%d+)")
    if idStr then
        return tonumber(idStr)
    end
    return nil
end

-- ================================================================
-- PRICE AND AGE HELPERS (ROUTED THROUGH PROVIDER)
-- ================================================================
-- When a row was last observed, from whichever time field it carries.
function MarketSync.GetEntryObservedTime(entry)
    if type(entry) ~= "table" then return nil end
    local bucket = tonumber(entry.latestBucket)
    return tonumber(entry.observedAt)
        or (bucket and bucket > 0 and MarketSync.ScanDayToTimestamp
            and (MarketSync.ScanDayToTimestamp(math.floor(bucket / 48)) + (bucket % 48) * 1800))
        or (tonumber(entry.d) and tonumber(entry.d) > 0 and MarketSync.ScanDayToTimestamp
            and MarketSync.ScanDayToTimestamp(entry.d))
        or nil
end

-- The row to price an item from: the newer of this client's own scan and guild
-- data. Guild wins only when strictly newer, and a row with no price or history
-- never beats one that has them. Tooltips, the crafting window and Processing
-- all use this, so they show the same price.
function MarketSync.PickNewestMarketEntry(realmDB, dbKey)
    if type(realmDB) ~= "table" or dbKey == nil then return nil end
    local function Usable(entry)
        if type(entry) ~= "table" then return false end
        if tonumber(entry.m) and tonumber(entry.m) > 0 then return true end
        return type(entry.h) == "table" and next(entry.h) ~= nil
    end
    local personal = realmDB.PersonalData and realmDB.PersonalData[dbKey]
    local guild = realmDB.GuildData and realmDB.GuildData[dbKey]
    local personalOK, guildOK = Usable(personal), Usable(guild)
    if personalOK and guildOK then
        local guildTime = MarketSync.GetEntryObservedTime(guild) or 0
        local personalTime = MarketSync.GetEntryObservedTime(personal) or 0
        return guildTime > personalTime and guild or personal
    end
    if personalOK then return personal end
    if guildOK then return guild end
    return nil
end

function MarketSync.GetAuctionPrice(itemLink)
    if MarketSync.Provider and MarketSync.Provider.GetPrice then
        local price = MarketSync.Provider.GetPrice(itemLink)
        if price ~= nil then return price end
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        local itemType = type(itemLink)
        local itemID = itemType == "number" and itemLink
            or (itemType == "string" and itemLink:match("^%d+$") and tonumber(itemLink))
        local method = itemID and api.GetAuctionPriceByItemID
            or (itemType == "string" and not itemLink:match("^p:%d+:%-?%d+$")
                and api.GetAuctionPriceByItemLink)
        if type(method) == "function" then
            local ok, aPrice = pcall(method, ADDON_NAME, itemID or itemLink)
            if ok and aPrice ~= nil then return aPrice end
        end
    end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if itemLink then
        local id, suffix = MarketSync.ParseItemIDFromDBKey(itemLink)
        local dbKey = (id and suffix and suffix ~= 0) and string.format("p:%d:%d", id, suffix)
            or (id and (type(itemLink) == "number" or tostring(itemLink):match("^%d+$")
                or tostring(itemLink):match("item:%d+")) and tostring(id))
            or tostring(itemLink)
        if MarketSync.GetLatestCachedEntry then
            local cached = MarketSync.GetLatestCachedEntry(dbKey)
            if cached and cached.price and cached.price > 0 then
                return cached.price
            end
        end
        if realmDB and realmDB.PersonalData then
            local entry = MarketSync.PickNewestMarketEntry(realmDB, dbKey)
            if entry then
                if entry.m and entry.m > 0 then
                    return entry.m
                end
                if entry.h and type(entry.h) == "table" then
                    local maxDay = -1
                    local latestStr = nil
                    for dayKey, histStr in pairs(entry.h) do
                        local d = tonumber(dayKey)
                        if d and d > maxDay then
                            maxDay = d
                            latestStr = histStr
                        end
                    end
                    if latestStr and type(latestStr) == "string" then
                        local lastPoint = latestStr:match("[^,]+$")
                        if lastPoint then
                            local _, p_b36 = lastPoint:match("^(%d+):([%w%-]+):")
                            if p_b36 and MarketSync.FromBase36 then
                                local price = MarketSync.FromBase36(p_b36)
                                if price and price > 0 then
                                    entry.m = price
                                    return price
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return nil
end

function MarketSync.GetAuctionAge(itemLink)
    if MarketSync.Provider and MarketSync.Provider.GetPriceAge then
        local age = MarketSync.Provider.GetPriceAge(itemLink)
        if age ~= nil then return age end
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api then
        local itemType = type(itemLink)
        local itemID = itemType == "number" and itemLink
            or (itemType == "string" and itemLink:match("^%d+$") and tonumber(itemLink))
        local method = itemID and api.GetAuctionAgeByItemID
            or (itemType == "string" and not itemLink:match("^p:%d+:%-?%d+$")
                and api.GetAuctionAgeByItemLink)
        if type(method) == "function" then
            local ok, age = pcall(method, ADDON_NAME, itemID or itemLink)
            if ok then return age end
        end
    end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if itemLink then
        local id, suffix = MarketSync.ParseItemIDFromDBKey(itemLink)
        local dbKey = (id and suffix and suffix ~= 0) and string.format("p:%d:%d", id, suffix)
            or (id and (type(itemLink) == "number" or tostring(itemLink):match("^%d+$")
                or tostring(itemLink):match("item:%d+")) and tostring(id))
            or tostring(itemLink)
        if MarketSync.GetLatestCachedEntry then
            local cached = MarketSync.GetLatestCachedEntry(dbKey)
            if cached then
                if cached.age ~= nil then return cached.age end
                if cached.exactTime then return math.max(0, time() - cached.exactTime) / 86400 end
            end
        end
        if realmDB and realmDB.PersonalData then
            local entry = MarketSync.PickNewestMarketEntry(realmDB, dbKey)
            if entry then
                local scanTime = tonumber(entry.observedAt) or (entry.d and MarketSync.ScanDayToTimestamp(entry.d))
                return scanTime and math.max(0, time() - scanTime) / 86400 or nil
            end
        end
    end
    return nil
end

function MarketSync.GetAuctionTime(itemLink)
    if MarketSync.Provider and MarketSync.Provider.GetPriceTime then
        local t = MarketSync.Provider.GetPriceTime(itemLink)
        if t ~= nil then return t end
    end
    return nil
end

MarketSync.SCAN_DAY_0 = 1577836800 -- Jan 1, 2020 UTC

function MarketSync.GetCurrentScanDay()
    -- Keep the day and 30-minute bucket on the same provider epoch. Forever
    -- uses Unix buckets even when Auctionator is installed as an optional addon.
    return math.floor(MarketSync.GetCurrentBucket() / 48)
end

function MarketSync.ScanDayToTimestamp(scanDay)
    if not scanDay then return time() end
    local day = tonumber(scanDay) or 0
    if day <= 0 then return time() end
    -- If day > 10000, it represents elapsed days since the standard UNIX epoch (Jan 1, 1970)
    if day > 10000 then
        return day * 86400
    end
    -- Otherwise, it represents days since Auctionator epoch (Jan 1, 2020)
    local scan0 = (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0)
        or MarketSync.SCAN_DAY_0
        or 1577836800
    return scan0 + (day * 86400)
end

function MarketSync.ScanDayToDate(scanDay)
    if not scanDay then return "" end
    local sDay = tonumber(scanDay)
    if not sDay then return tostring(scanDay) end
    local ts = MarketSync.ScanDayToTimestamp(sDay)
    return date("%b %d", ts)
end

-- ================================================================
-- MONEY / AGE FORMATTERS
-- ================================================================
function MarketSync.FormatMoney(amount)
    if not amount then return "N/A" end
    amount = math.floor((tonumber(amount) or 0) + 0.5)
    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local copper = amount % 100
    local str = ""
    if gold > 0 then str = str .. gold .. "g " end
    if silver > 0 or gold > 0 then str = str .. silver .. "s " end
    str = str .. copper .. "c"
    return str
end

function MarketSync.FormatMoneyColored(amount)
    if not amount or amount <= 0 then return "|cff8888880c|r" end
    amount = math.floor((tonumber(amount) or 0) + 0.5)
    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local copper = amount % 100
    local str = ""
    if gold > 0 then str = str .. "|cffffd700" .. gold .. "g|r " end
    if silver > 0 or gold > 0 then str = str .. "|cffc0c0c0" .. silver .. "s|r " end
    if copper > 0 or (gold == 0 and silver == 0) then str = str .. "|cffeda55f" .. copper .. "c|r" end
    return str
end

-- Strip WoW color codes, hyperlinks, and texture escapes for clean narrator text
function MarketSync.StripColorCodes(text)
    if not text or type(text) ~= "string" then return "" end
    local clean = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    clean = clean:gsub("|H.-|h(.-)|h", "%1")
    clean = clean:gsub("|T.-|t", "")
    clean = clean:gsub("|A.-|a", "")
    return clean:match("^%s*(.-)%s*$") or clean
end

-- Convert copper amount to spoken words for screen readers (e.g. "4 gold, 20 silver, 15 copper")
function MarketSync.FormatNarrationMoney(amount)
    if not amount or amount <= 0 then return "0 copper" end
    local gold = math.floor(amount / 10000)
    local silver = math.floor((amount % 10000) / 100)
    local copper = amount % 100
    local parts = {}
    if gold > 0 then
        table.insert(parts, gold .. " gold")
    end
    if silver > 0 then
        table.insert(parts, silver .. " silver")
    end
    if copper > 0 or #parts == 0 then
        table.insert(parts, copper .. " copper")
    end
    return table.concat(parts, ", ")
end

-- Attach official Blizzard Narration methods and accessible GameTooltips to UI regions
function MarketSync.SetAccessibility(region, opts)
    if not region then return end
    opts = opts or {}

    -- Official Blizzard Narration interface (Blizzard_Narration)
    region.NarrationGetName = function(self)
        local n = opts.name
        if type(n) == "function" then n = n(self) end
        if not n and self.GetText then n = self:GetText() end
        return MarketSync.StripColorCodes(n or "")
    end

    region.NarrationGetContext = function(self)
        local c = opts.context
        if type(c) == "function" then c = c(self) end
        if c then return c end
        local objType = self.GetObjectType and self:GetObjectType() or "Button"
        if objType == "CheckButton" or self.GetChecked then
            local checked = self.GetChecked and self:GetChecked()
            return checked and "Check Button, Checked" or "Check Button, Unchecked"
        end
        return objType
    end

    region.NarrationGetDescription = function(self)
        local d = opts.description
        if type(d) == "function" then d = d(self) end
        return MarketSync.StripColorCodes(d or "")
    end

    if opts.getIndexInfo then
        region.NarrationGetIndexInfo = function(self)
            return opts.getIndexInfo(self)
        end
    end

    -- Setup or enhance GameTooltip for mouse-driven screen narration (Blizzard_NarrationSourceMouse)
    if (opts.tooltipTitle or opts.tooltipText or opts.tooltipHint) and region.SetScript then
        local prevEnter = region:GetScript("OnEnter")
        local prevLeave = region:GetScript("OnLeave")

        region:SetScript("OnEnter", function(self)
            if prevEnter then prevEnter(self) end
            if not GameTooltip:IsOwned(self) then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                local title = opts.tooltipTitle
                if type(title) == "function" then title = title(self) end
                if not title then title = region:NarrationGetName() end

                local desc = opts.tooltipText or opts.description
                if type(desc) == "function" then desc = desc(self) end

                local hint = opts.tooltipHint
                if type(hint) == "function" then hint = hint(self) end

                if title and title ~= "" then
                    GameTooltip:SetText(title, 1, 0.82, 0)
                end
                if desc and desc ~= "" then
                    GameTooltip:AddLine(desc, 0.9, 0.9, 0.9, true)
                end
                if hint and hint ~= "" then
                    GameTooltip:AddLine(hint, 0, 0.8, 1, true)
                end
                GameTooltip:Show()
            end
        end)

        region:SetScript("OnLeave", function(self)
            if prevLeave then prevLeave(self) end
            if GameTooltip:IsOwned(self) then
                GameTooltip:Hide()
            end
        end)
    end
end

function MarketSync.FormatRelativeTime(epochTime, fallbackDays)
    if epochTime and epochTime > 0 then
        local diff = math.max(0, time() - epochTime)
        if diff < 60 then
            return "Just now"
        elseif diff < 3600 then
            return string.format("%dm ago", math.max(1, math.floor(diff / 60)))
        elseif diff < 86400 then
            return string.format("%dh ago", math.floor(diff / 3600))
        else
            return string.format("%dd ago", math.floor(diff / 86400))
        end
    end
    if fallbackDays ~= nil and type(fallbackDays) == "number" then
        if fallbackDays < 1 and fallbackDays > 0 then
            local diff = math.floor(fallbackDays * 86400)
            if diff < 60 then return "Just now" end
            if diff < 3600 then return string.format("%dm ago", math.max(1, math.floor(diff / 60))) end
            return string.format("%dh ago", math.floor(diff / 3600))
        end
        local wholeDays = math.max(0, math.floor(fallbackDays))
        if wholeDays == 0 then return "Today" end
        if wholeDays == 1 then return "Yesterday" end
        return string.format("%dd ago", wholeDays)
    end
    return "Unknown"
end

function MarketSync.IsDetailsKeyDown()
    local mod = MarketSyncDB and MarketSyncDB.TooltipModifier or "SHIFT"
    if mod == "CTRL" then
        return (IsControlKeyDown and IsControlKeyDown()) and true or false
    elseif mod == "ALT" then
        return (IsAltKeyDown and IsAltKeyDown()) and true or false
    else
        return (IsShiftKeyDown and IsShiftKeyDown()) and true or false
    end
end


local function TooltipItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function ContainerSlotItemID(bag, slot)
    local slotLink
    if C_Container and C_Container.GetContainerItemLink then
        local ok, value = pcall(C_Container.GetContainerItemLink, bag, slot)
        if ok then slotLink = value end
    elseif GetContainerItemLink then
        local ok, value = pcall(GetContainerItemLink, bag, slot)
        if ok then slotLink = value end
    end
    return TooltipItemID(slotLink)
end

-- True when the tooltip still shows the item it showed before the refresh.
local function TooltipStillShows(tip, itemID)
    if not (tip:IsShown() and tip.GetItem) then return false end
    local _, link = tip:GetItem()
    return MarketSync.IsSafeString(link) and TooltipItemID(link) == itemID
end

-- Rebuilds the visible item tooltip after the details modifier changes, so the
-- MarketSync lines switch between the short and detailed form.
-- Order: the tooltip's own data refresh (modern clients), then the owner's OnEnter
-- (rebuilds it exactly as the bag or addon button built it, other addons' lines
-- included), then a slot or link reload. A refresh that would leave the tooltip
-- empty or showing another item falls back to the item link, so the tooltip never
-- disappears.
function MarketSync.RefreshActiveTooltip()
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.IsShown and tip:IsShown() and tip.GetItem then
            local _, link = tip:GetItem()
            local itemID = MarketSync.IsSafeString(link) and TooltipItemID(link)
            if itemID then
                tip.MarketSyncOwnershipItem = nil
                tip.MarketSyncOwnershipShift = nil
                tip.MarketSyncProcessingItem = nil
                tip.MarketSyncProcessingShift = nil
                local owner = tip.GetOwner and tip:GetOwner()
                local refreshed = false

                if tip.RefreshData and tip.supportsDataRefresh then
                    refreshed = pcall(tip.RefreshData, tip) and TooltipStillShows(tip, itemID)
                end

                if not refreshed and tip == GameTooltip and owner and owner.GetScript
                    and owner.IsMouseOver and owner:IsMouseOver() then
                    local onEnter = owner:GetScript("OnEnter")
                    if onEnter then
                        refreshed = pcall(onEnter, owner) and TooltipStillShows(tip, itemID)
                    end
                end

                if not refreshed and owner and owner.GetBagID and owner.GetID and tip.SetBagItem then
                    local okBag, bag = pcall(owner.GetBagID, owner)
                    local slot = owner:GetID()
                    -- Only reload from the slot when it really holds this item; bag addons
                    -- that show other characters' items have no live slot behind the button.
                    if okBag and bag and slot and ContainerSlotItemID(bag, slot) == itemID then
                        refreshed = pcall(tip.SetBagItem, tip, bag, slot) and TooltipStillShows(tip, itemID)
                    end
                end

                if not refreshed and owner and tip.SetInventoryItem then
                    local ownerName = owner.GetName and owner:GetName()
                    local isCharacterSlot = type(ownerName) == "string" and ownerName:find("Character.*Slot")
                    if owner.slot or owner.slotID or isCharacterSlot then
                        local slot = tonumber(owner.slot or owner.slotID or (owner.GetID and owner:GetID()))
                        if slot and slot >= 1 and slot <= 19 then
                            refreshed = pcall(tip.SetInventoryItem, tip, "player", slot) and TooltipStillShows(tip, itemID)
                        end
                    end
                end

                if not refreshed and tip.SetHyperlink then
                    if not tip:IsShown() and owner and tip.SetOwner then
                        pcall(tip.SetOwner, tip, owner, "ANCHOR_RIGHT")
                    end
                    pcall(tip.SetHyperlink, tip, link)
                    if tip.Show then tip:Show() end
                end
            end
        end
    end
end

function MarketSync.FormatAuctionAge(ageDays, exactTime, isDetailed)
    local diff = nil
    if exactTime and tonumber(exactTime) and tonumber(exactTime) > 0 then
        diff = math.max(0, time() - tonumber(exactTime))
    elseif ageDays and type(ageDays) == "number" then
        if ageDays < 1 and ageDays > 0 then
            diff = math.max(0, math.floor(ageDays * 86400))
        elseif ageDays >= 1 then
            diff = math.floor(ageDays * 86400)
        elseif ageDays == 0 then
            diff = 0
        end
    end

    if diff == nil then
        if ageDays ~= nil and type(ageDays) == "number" then
            local wholeDays = math.max(0, math.floor(ageDays))
            if wholeDays == 0 then return "Today" end
            if wholeDays == 1 then return isDetailed and "1 day ago" or "1d ago" end
            return isDetailed and string.format("%d days ago", wholeDays) or string.format("%dd ago", wholeDays)
        end
        return "Unknown"
    end

    if isDetailed then
        if diff < 60 then
            return "Just now"
        elseif diff < 3600 then
            local mins = math.max(1, math.floor(diff / 60))
            return string.format("%d min%s ago", mins, mins == 1 and "" or "s")
        elseif diff < 86400 then
            local hours = math.floor(diff / 3600)
            local remMins = math.floor((diff % 3600) / 60)
            if remMins > 0 then
                return string.format("%d hr%s %d min%s ago", hours, hours == 1 and "" or "s", remMins, remMins == 1 and "" or "s")
            else
                return string.format("%d hr%s ago", hours, hours == 1 and "" or "s")
            end
        else
            local days = math.floor(diff / 86400)
            if days <= 1 then
                return "1 day ago"
            else
                return string.format("%d days ago", days)
            end
        end
    else
        -- Compact format (for table columns and narrow views)
        if diff < 60 then
            return "Just now"
        elseif diff < 3600 then
            return string.format("%dm ago", math.max(1, math.floor(diff / 60)))
        elseif diff < 86400 then
            return string.format("%dh ago", math.floor(diff / 3600))
        else
            local days = math.floor(diff / 86400)
            return string.format("%dd ago", math.max(1, days))
        end
    end
end

-- Data Pack regional & market context helpers. Pack rows stay in MarketSyncData
-- and LoadOnDemand sub-packs; only the active flavor/region/realm/faction pack
-- is loaded at login and read for prices, so unrelated packs are never loaded.
local REGION_ID_MAP = {
    [1] = "us",
    [2] = "kr",
    [3] = "eu",
    [4] = "tw",
    [5] = "cn",
}

local function AppendUnique(list, seen, value)
    if type(value) ~= "string" or value == "" or seen[value] then return end
    seen[value] = true
    list[#list + 1] = value
end

function MarketSync.GetClientRegion()
    if type(GetCurrentRegionName) == "function" then
        local ok, name = pcall(GetCurrentRegionName)
        if ok and MarketSync.IsSafeString(name) and name ~= "" then
            return string.lower(name)
        end
    end
    if type(GetCurrentRegion) == "function" then
        local ok, id = pcall(GetCurrentRegion)
        local num = ok and tonumber(id)
        if num and REGION_ID_MAP[num] then
            return REGION_ID_MAP[num]
        end
    end
    return nil
end

function MarketSync.IsDataPackFlavorCompatible(packFlavor)
    if packFlavor == nil or packFlavor == "" then return true end
    local current = MarketSync.GetClientFlavor and MarketSync.GetClientFlavor()
    if not current or current == "" then return true end
    if type(packFlavor) == "table" then
        for _, entry in pairs(packFlavor) do
            if string.lower(tostring(entry)) == string.lower(current) then
                return true
            end
        end
        return false
    end
    return string.lower(tostring(packFlavor)) == string.lower(current)
end

function MarketSync.IsDataPackRegionCompatible(packRegion)
    if packRegion == nil or packRegion == "" then return true end
    local current = MarketSync.GetClientRegion and MarketSync.GetClientRegion()
    if not current or current == "" then return true end
    if type(packRegion) == "table" then
        for _, entry in pairs(packRegion) do
            if string.lower(tostring(entry)) == current then
                return true
            end
        end
        return false
    end
    return string.lower(tostring(packRegion)) == current
end

function MarketSync.GetDataPackMarketContext(opts)
    opts = type(opts) == "table" and opts or {}
    local flavor = MarketSync.GetClientFlavor and MarketSync.GetClientFlavor() or "classicEra"
    local region = MarketSync.GetClientRegion and MarketSync.GetClientRegion()
    local homeFaction = opts.faction or (MarketSync.GetPlayerMarketFaction and MarketSync.GetPlayerMarketFaction()) or "Unknown"
    local targetFaction = (opts.neutral and "Neutral") or homeFaction
    local partitionKeys, seenKeys = {}, {}
    local candidateAddons, seenAddons = {}, {}
    local realm, realmSlug, ruleset, marketLabel

    if flavor == "forever" then
        ruleset = opts.ruleset or (MarketSync.GetForeverAuctionRuleset and MarketSync.GetForeverAuctionRuleset())
        realm = ruleset
        realmSlug = ruleset and string.lower(tostring(ruleset)) or nil
        if ruleset and ruleset ~= "" and (targetFaction == "Alliance" or targetFaction == "Horde" or targetFaction == "Neutral") then
            if region then AppendUnique(partitionKeys, seenKeys, region .. "_" .. ruleset .. "@" .. targetFaction) end
            AppendUnique(partitionKeys, seenKeys, ruleset .. "@" .. targetFaction)
            local addonFaction = (homeFaction == "Alliance" or homeFaction == "Horde") and homeFaction or targetFaction
            if region then
                AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Forever_" .. region .. "_" .. ruleset .. "_" .. addonFaction)
                if opts.neutral and addonFaction ~= "Neutral" then
                    AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Forever_" .. region .. "_" .. ruleset .. "_Neutral")
                end
            end
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Forever_" .. ruleset .. "_" .. addonFaction)
            if opts.neutral and addonFaction ~= "Neutral" then
                AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Forever_" .. ruleset .. "_Neutral")
            end
            marketLabel = ruleset .. " / " .. targetFaction
        end
    elseif flavor == "retail" then
        realm = "region"
        realmSlug = "region"
        targetFaction = "Commodities"
        homeFaction = "Commodities"
        if region then
            AppendUnique(partitionKeys, seenKeys, region .. "_region@Commodities")
            AppendUnique(partitionKeys, seenKeys, region .. "@Commodities")
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Retail_" .. region)
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Retail_" .. string.upper(region))
        end
        AppendUnique(partitionKeys, seenKeys, "region@Commodities")
        AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Retail")
        marketLabel = (region and (string.upper(region) .. " ") or "") .. "region / Commodities"
    elseif flavor == "classic" then
        realm = opts.realm or GetAuctionRealmName()
        realmSlug = realm and string.lower(tostring(realm)):gsub("[^%w]+", "") or nil
        targetFaction = "CrossFaction"
        homeFaction = "CrossFaction"
        if realmSlug and realmSlug ~= "" then
            if region then
                AppendUnique(partitionKeys, seenKeys, region .. "_" .. realmSlug .. "@CrossFaction")
                AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Classic_" .. region .. "_" .. realmSlug)
            end
            AppendUnique(partitionKeys, seenKeys, tostring(realm) .. "@CrossFaction")
            AppendUnique(partitionKeys, seenKeys, realmSlug .. "@CrossFaction")
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Classic_" .. realmSlug)
            marketLabel = tostring(realm) .. " / CrossFaction"
        end
        if region then
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Classic_" .. region)
            AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Classic_" .. string.upper(region))
        end
        AppendUnique(candidateAddons, seenAddons, "MarketSyncData_Classic")
    else
        realm = opts.realm or GetAuctionRealmName()
        realmSlug = realm and string.lower(tostring(realm)):gsub("[^%w]+", "") or nil
        local prefix = (flavor == "anniversary") and "MarketSyncData_Anniversary_" or "MarketSyncData_ClassicEra_"
        if realmSlug and realmSlug ~= "" and (targetFaction == "Alliance" or targetFaction == "Horde" or targetFaction == "Neutral") then
            local addonFaction = (homeFaction == "Alliance" or homeFaction == "Horde") and homeFaction or targetFaction
            if region then
                AppendUnique(partitionKeys, seenKeys, region .. "_" .. realmSlug .. "@" .. targetFaction)
                AppendUnique(candidateAddons, seenAddons, prefix .. region .. "_" .. realmSlug .. "_" .. addonFaction)
                AppendUnique(candidateAddons, seenAddons, prefix .. region .. "_" .. realmSlug)
            end
            AppendUnique(partitionKeys, seenKeys, tostring(realm) .. "@" .. targetFaction)
            AppendUnique(partitionKeys, seenKeys, realmSlug .. "@" .. targetFaction)
            AppendUnique(candidateAddons, seenAddons, prefix .. realmSlug .. "_" .. addonFaction)
            AppendUnique(candidateAddons, seenAddons, prefix .. realmSlug)
            if region then
                AppendUnique(candidateAddons, seenAddons, prefix .. region)
            end
            marketLabel = tostring(realm) .. " / " .. targetFaction
        end
    end

    return {
        flavor = flavor,
        region = region,
        realm = realm,
        realmSlug = realmSlug,
        ruleset = ruleset,
        faction = targetFaction,
        homeFaction = homeFaction,
        partitionKeys = partitionKeys,
        candidateAddons = candidateAddons,
        marketLabel = marketLabel,
    }
end

local function IsAddonEnabledAndLoadable(name)
    if type(name) ~= "string" or name == "" then return false, false, "MISSING" end
    local api = C_AddOns or {}
    local isLoadedFn = api.IsAddOnLoaded or IsAddOnLoaded
    if type(isLoadedFn) == "function" then
        local ok, loaded = pcall(isLoadedFn, name)
        if ok and loaded then return true, true, nil end
    end
    local getInfoFn = api.GetAddOnInfo or GetAddOnInfo
    if type(getInfoFn) == "function" then
        local ok, infoName, _, _, loadable, reason = pcall(getInfoFn, name)
        if not ok or not infoName then
            return false, false, "MISSING"
        end
        if loadable == false and reason ~= "DEMAND_LOADED" and reason ~= nil then
            return false, false, tostring(reason)
        end
    end
    local getEnableFn = api.GetAddOnEnableState or GetAddOnEnableState
    if type(getEnableFn) == "function" then
        local player = UnitName and UnitName("player") or nil
        local ok, state = pcall(getEnableFn, name, player)
        if ok and tonumber(state) == 0 then
            return false, false, "DISABLED"
        end
    end
    return true, false, nil
end

local function LoadMatchingPackAddon(name)
    local canLoad, alreadyLoaded, blockReason = IsAddonEnabledAndLoadable(name)
    if alreadyLoaded then return true, nil end
    if not canLoad then return false, blockReason end
    local api = C_AddOns or {}
    local loadFn = api.LoadAddOn or LoadAddOn
    if type(loadFn) ~= "function" then return false, "LOAD_UNAVAILABLE" end
    -- Standalone data packs may assign fields on MarketSyncData without a separate
    -- core loader addon installed; ensure the global table exists before LoadAddOn.
    if type(_G.MarketSyncData) ~= "table" then _G.MarketSyncData = {} end
    local ok, loaded, loadReason = pcall(loadFn, name)
    if not ok then return false, "LOAD_ERROR" end
    local isLoadedFn = api.IsAddOnLoaded or IsAddOnLoaded
    if type(isLoadedFn) == "function" then
        local okChk, nowLoaded = pcall(isLoadedFn, name)
        if okChk then
            if nowLoaded == true then return true, nil end
            return false, (type(loadReason) == "string" and loadReason ~= "" and loadReason) or "LOAD_FAILED"
        end
    end
    if loaded ~= false then return true, nil end
    return false, (type(loadReason) == "string" and loadReason ~= "" and loadReason) or "LOAD_FAILED"
end

function MarketSync.EnsureCurrentDataPack(opts)
    local ctx = MarketSync.GetDataPackMarketContext(opts)
    local packCore = _G.MarketSyncData

    if type(packCore) == "table" then
        if not MarketSync.IsDataPackFlavorCompatible(packCore.flavor or packCore.Flavor) then
            return nil, nil, nil, "flavor_mismatch"
        end
        if not MarketSync.IsDataPackRegionCompatible(packCore.region or packCore.Region) then
            return nil, nil, nil, "region_mismatch"
        end
    end

    local loadedAddon = nil
    local candidates, seenCandidates = {}, {}
    local index = type(packCore) == "table" and (packCore.Index or packCore.index)
    if type(index) == "table" then
        for _, pkey in ipairs(ctx.partitionKeys) do
            local entry = index[pkey]
            if type(entry) == "string" then
                AppendUnique(candidates, seenCandidates, entry)
            elseif type(entry) == "table" and MarketSync.IsDataPackRegionCompatible(entry.region) then
                AppendUnique(candidates, seenCandidates, entry.addon or entry.name)
            end
        end
    end
    for _, addonName in ipairs(ctx.candidateAddons) do
        AppendUnique(candidates, seenCandidates, addonName)
    end

    if type(packCore) == "table" then
        if type(packCore.EnsurePack) == "function" then
            pcall(packCore.EnsurePack, ctx)
        elseif ctx.flavor == "forever" and type(packCore.EnsureForeverPack) == "function"
            and ctx.ruleset and (ctx.homeFaction == "Alliance" or ctx.homeFaction == "Horde") then
            pcall(packCore.EnsureForeverPack, ctx.ruleset, ctx.homeFaction)
        end
    end

    local lastBlockReason, lastBlockAddon = nil, nil
    for _, addonName in ipairs(candidates) do
        local didLoad, loadErr = LoadMatchingPackAddon(addonName)
        if didLoad then
            loadedAddon = addonName
            packCore = _G.MarketSyncData
            break
        elseif loadErr and loadErr ~= "MISSING" and not lastBlockReason then
            lastBlockReason = loadErr
            lastBlockAddon = addonName
        end
    end

    if type(packCore) == "table" then
        if not MarketSync.IsDataPackFlavorCompatible(packCore.flavor or packCore.Flavor) then
            return nil, nil, loadedAddon, "flavor_mismatch"
        end
        if not MarketSync.IsDataPackRegionCompatible(packCore.region or packCore.Region) then
            return nil, nil, loadedAddon, "region_mismatch"
        end
    end

    if type(packCore) == "table" and type(packCore.GetCurrentMarketPrices) == "function"
        and not (opts and opts.neutral) then
        local ok, prices, label = pcall(packCore.GetCurrentMarketPrices)
        if ok and type(prices) == "table" then
            return prices, (label or ctx.marketLabel), loadedAddon
        end
    end

    local packDB = _G.MarketSyncDataDB
    if type(packDB) == "table" then
        local partMeta = type(packCore) == "table" and (packCore.PartitionRegions or packCore.partitionRegions)
        for _, pkey in ipairs(ctx.partitionKeys) do
            local part = packDB[pkey]
            if type(part) == "table" then
                local partRegion = type(partMeta) == "table" and partMeta[pkey] or nil
                if MarketSync.IsDataPackRegionCompatible(partRegion) then
                    return part, (ctx.marketLabel or pkey), loadedAddon
                end
            end
        end
    end

    if not (opts and opts.neutral) and type(packCore) == "table" then
        local directPrices = packCore.prices or packCore.Prices
        if type(directPrices) == "table" then
            return directPrices, ctx.marketLabel, loadedAddon
        end
    end

    return nil, ctx.marketLabel, (loadedAddon or lastBlockAddon), (lastBlockReason or "not_available")
end

-- Data Pack price for one item in this character's market, read straight from
-- the MarketSyncData add-on. Reading never copies anything. Only
-- ImportDataPackRows (after the user confirms) writes pack rows into
-- PersonalData, tagged source = "Data Pack" so guild sync and uploads never
-- pass them on as scans. The first call loads this character's matching
-- market/region pack; later calls reuse it.
local dataPackMarketKey, dataPackPrices, dataPackNextTry = nil, nil, 0
local dataPackLastError, dataPackLastAddon = nil, nil
function MarketSync.ResetDataPackCache()
    dataPackMarketKey, dataPackPrices, dataPackNextTry = nil, nil, 0
    dataPackLastError, dataPackLastAddon = nil, nil
end

-- True once a Data Pack has been loaded for this market (for example by
-- visiting Analytics). Tooltips check this so they never trigger a load.
function MarketSync.IsDataPackLoaded()
    return dataPackPrices ~= nil
end

-- Loads the Data Pack into memory now (Analytics asks first). Returns true when
-- it is loaded. Reading any row fills the same cache the tooltips use.
function MarketSync.LoadDataPackNow()
    if MarketSync.IsDataPackLoaded() then return true end
    dataPackNextTry = 0
    MarketSync.GetDataPackPrice("0")
    return MarketSync.IsDataPackLoaded()
end

-- Copies Data Pack prices that are newer than this client's own rows into the
-- personal scan data, tagged source = "Data Pack". Tagged rows show that origin
-- in tooltips and never enter guild data or sync (see MergePersonalIntoGuild).
-- Real scans replace a tagged row. Returns the number of rows written.
function MarketSync.ImportDataPackRows()
    if not MarketSync.LoadDataPackNow() then
        return 0, dataPackLastError or "not_available", dataPackLastAddon
    end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB or type(dataPackPrices) ~= "table" then
        return 0, "not_available", dataPackLastAddon
    end
    realmDB.PersonalData = realmDB.PersonalData or {}
    local importDays = select(4, MarketSync.GetRetentionDays())
    importDays = tonumber(importDays) or 0
    local imported = 0
    for key, rec in pairs(dataPackPrices) do
        local m = type(rec) == "table" and tonumber(rec.m)
        local t = type(rec) == "table" and tonumber(rec.t)
        if m and m > 0 and t and t > 0 then
            local existing = realmDB.PersonalData[key]
            local existingTime = existing and tonumber(existing.observedAt) or 0
            -- Your own scans are never overwritten or tagged, so they keep syncing.
            -- Only empty rows and older pack rows are written.
            if not existing or (existing.source == "Data Pack" and t > existingTime) then
                local row = existing or { h = {}, vh = {} }
                row.m = m
                row.d = math.floor(t / 86400)
                row.observedAt = t
                row.source = "Data Pack"
                -- Carry the newest days of pack history, as many as the
                -- "History kept" preference allows (none for Light).
                if importDays > 0 and type(rec.h) == "table" then
                    row.h = row.h or {}
                    for dayKey, histStr in pairs(rec.h) do
                        local day = tonumber(dayKey)
                        if day and type(histStr) == "string" and histStr ~= ""
                            and day <= row.d and day > row.d - importDays then
                            row.h[tostring(day)] = histStr
                        end
                    end
                end
                realmDB.PersonalData[key] = row
                imported = imported + 1
            end
        end
    end
    return imported
end

-- Pack metadata (X-PackDate, X-PackTime, X-PackLastSlot) for this character's
-- market. Each pack is its own addon (MarketSyncData_Forever_<ruleset>_<faction>)
-- with no separate core addon, so the market's own pack is read first; the
-- single-file MarketSyncData build of other game versions is the fallback.
function MarketSync.GetDataPackMetadata(field)
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if type(getMeta) ~= "function" then return nil end
    local ctx = MarketSync.GetDataPackMarketContext and MarketSync.GetDataPackMarketContext()
    for _, name in ipairs(ctx and ctx.candidateAddons or {}) do
        local ok, value = pcall(getMeta, name, field)
        if ok and value ~= nil and value ~= "" then return value, name end
    end
    local ok, value = pcall(getMeta, "MarketSyncData", field)
    if ok and value ~= nil and value ~= "" then return value, "MarketSyncData" end
    return nil
end

-- Asks before loading the Data Pack. The pack's X-PackDate says which build is
-- available, and the prompt tells the user to /reload to free memory.
function MarketSync.ConfirmDataPackLoad(onAccept)
    local packDate = MarketSync.GetDataPackMetadata("X-PackDate") or "unknown date"
    StaticPopupDialogs["MARKETSYNC_CONFIRM_DATAPACK_LOAD"] = {
        text = "Load the MarketSync Data Pack (%s) into memory? It uses a large amount of memory. Type /reload when you finish to free it.",
        button1 = "Load",
        button2 = CANCEL or "Cancel",
        OnAccept = function() if onAccept then onAccept() end end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("MARKETSYNC_CONFIRM_DATAPACK_LOAD", packDate)
end

-- On login, offer a Data Pack that has newer scan data than this client's last
-- full scan. It is asked once per pack build; OK imports it, and /reload frees
-- the memory when you are done.
function MarketSync.CheckDataPackOnStartup()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not getMeta then return end
    -- Compare the pack's newest collection time with the newest full data on
    -- this client. That is either our own last full scan (FullScanTime) or the
    -- guild sync's freshest full data (SwarmTSF), whichever is newer. Partial
    -- scans don't update the blocks, so they don't count.
    local packTime = tonumber((MarketSync.GetDataPackMetadata("X-PackLastSlot")))
        or tonumber((MarketSync.GetDataPackMetadata("X-PackTime")))
    if not packTime or packTime <= 0 then return end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    local localTime = math.max(
        tonumber(realmDB and realmDB.FullScanTime) or 0,
        tonumber(realmDB and realmDB.SwarmTSF) or 0)
    if packTime <= localTime then return end
    if MarketSyncDB and MarketSyncDB.DataPackPromptedTime == packTime then return end
    if MarketSyncDB then MarketSyncDB.DataPackPromptedTime = packTime end

    local packDate = MarketSync.GetDataPackMetadata("X-PackDate") or "unknown date"
    StaticPopupDialogs["MARKETSYNC_DATAPACK_NEWER"] = {
        text = "A MarketSync Data Pack with newer scan data (%s) was found. Press OK to import it, then /reload when you finish to free memory.",
        button1 = OKAY or "OK",
        button2 = CANCEL or "Cancel",
        OnAccept = function()
            local count, loadErr, packName = 0, nil, nil
            if MarketSync.ImportDataPackRows then
                count, loadErr, packName = MarketSync.ImportDataPackRows()
                count = count or 0
            end
            if loadErr then
                if MarketSyncDB then MarketSyncDB.DataPackPromptedTime = nil end
                local reasonMsg = tostring(loadErr)
                if loadErr == "DISABLED" then
                    reasonMsg = "the pack is disabled in your AddOns list"
                elseif loadErr == "DEP_MISSING" then
                    reasonMsg = "a required dependency is missing — update the Data Pack from CurseForge"
                elseif loadErr == "INCOMPATIBLE" then
                    reasonMsg = "the pack is marked out of date for this WoW version"
                end
                StaticPopupDialogs["MARKETSYNC_DATAPACK_LOAD_FAILED"] = {
                    text = "Could not load %s (%s). Enable or update the Data Pack, then /reload to try again.",
                    button1 = OKAY or "OK",
                    timeout = 0,
                    whileDead = true,
                    hideOnEscape = true,
                    preferredIndex = 3,
                }
                StaticPopup_Show("MARKETSYNC_DATAPACK_LOAD_FAILED", packName or "the MarketSync Data Pack", reasonMsg)
                return
            end
            StaticPopupDialogs["MARKETSYNC_DATAPACK_UNLOAD"] = {
                text = "Imported %d prices from the Data Pack. Type /reload to unload the pack and free its memory.",
                button1 = OKAY or "OK",
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
            StaticPopup_Show("MARKETSYNC_DATAPACK_UNLOAD", count)
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("MARKETSYNC_DATAPACK_NEWER", packDate)
end

if CreateFrame and C_Timer then
    local startupFrame = CreateFrame("Frame")
    pcall(startupFrame.RegisterEvent, startupFrame, "PLAYER_LOGIN")
    startupFrame:SetScript("OnEvent", function(self)
        self:UnregisterEvent("PLAYER_LOGIN")
        -- Give the saved realm data a moment to load before comparing dates.
        C_Timer.After(5, function()
            local ok, err = pcall(MarketSync.CheckDataPackOnStartup)
            if not ok then MarketSync.Debug("Data Pack startup check: " .. tostring(err)) end
        end)
    end)
end

function MarketSync.GetDataPackPrice(key)
    local ctx = MarketSync.GetDataPackMarketContext()
    local marketKey = table.concat({
        tostring(ctx.flavor or ""),
        tostring(ctx.region or ""),
        tostring(ctx.partitionKeys[1] or ctx.marketLabel or ""),
    }, ":")
    if dataPackMarketKey ~= marketKey then
        dataPackMarketKey = marketKey
        dataPackPrices = nil
        dataPackNextTry = 0
    end
    if not dataPackPrices then
        -- Before login the market may be unknown; try again at most once a minute.
        local now = (GetTime and GetTime()) or time()
        if now < dataPackNextTry then return nil end
        dataPackNextTry = now + 60
        local prices, _, loadedAddon, loadErr = MarketSync.EnsureCurrentDataPack()
        dataPackLastAddon = loadedAddon
        if type(prices) == "table" then
            dataPackPrices = prices
            dataPackLastError = nil
        else
            dataPackLastError = loadErr or "not_available"
        end
    end
    local rec = dataPackPrices and key ~= nil and dataPackPrices[tostring(key)]
    local price = type(rec) == "table" and tonumber(rec.m)
    if not price or price <= 0 then return nil end
    return price, tonumber(rec.t)
end

-- opts.allowDataPack: fall back to the Data Pack when there is no Personal,
-- Guild or Neutral price (item tooltips only).
function MarketSync.GetItemPriceAndScanInfo(keyOrLink, opts)
    if not keyOrLink then return nil end
    local itemID, suffix = MarketSync.ParseItemIDFromDBKey(tostring(keyOrLink))
    if not itemID then
        if type(keyOrLink) == "number" then
            itemID = keyOrLink
        elseif type(keyOrLink) == "string" then
            itemID = tonumber(keyOrLink:match("item:(%d+)") or keyOrLink:match("^(%d+)$"))
        end
    end
    if not itemID then return nil end

    local itemKey = tostring(itemID)
    local suffixKey = (suffix and suffix ~= 0) and ("p:" .. itemID .. ":" .. suffix) or nil
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or {}
    
    local price = nil
    local ageDays = nil
    local scanTime = nil
    local source = nil
    local currentDay = MarketSync.GetCurrentScanDay()

    -- 1. Personal scan and guild data compete on recency: whichever was seen
    -- most recently sets the price. Neutral AH never sets the price (step 3
    -- only shows it on its own line), and the Data Pack only applies when it
    -- is loaded and newer (step 4).
    local priceKey = suffixKey or itemKey
    local function EntryTime(entry)
        if not entry then return nil end
        local fromWeb = MarketSync.IsWebAuctionRecord(entry)
        return tonumber(fromWeb and entry.t or entry.observedAt)
            or (tonumber(entry.d) and tonumber(entry.d) > 0 and MarketSync.ScanDayToTimestamp(entry.d))
            or nil
    end
    local personalEntry = realmDB.PersonalData and realmDB.PersonalData[priceKey]
    local guildEntry = realmDB.GuildData and realmDB.GuildData[priceKey]
    local personalOK = personalEntry and personalEntry.m and personalEntry.m > 0
    local guildOK = guildEntry and guildEntry.m and guildEntry.m > 0
    local pEntry
    if personalOK and guildOK then
        pEntry = (EntryTime(guildEntry) or 0) > (EntryTime(personalEntry) or 0) and guildEntry or personalEntry
    else
        pEntry = personalOK and personalEntry or (guildOK and guildEntry) or nil
    end
    if pEntry then
        price = pEntry.m
        local fromWeb = MarketSync.IsWebAuctionRecord(pEntry)
        scanTime = EntryTime(pEntry)
        if scanTime then
            ageDays = math.max(0, time() - scanTime) / 86400
        else
            local entryDay = tonumber(pEntry.d) or currentDay
            ageDays = math.max(0, currentDay - entryDay)
        end
        source = fromWeb and "Web" or pEntry.source or (pEntry == guildEntry and "Guild Data" or "Personal Scan")
    end

    -- 2. Active provider (live guild sync or Auctionator live DB) takes over when fresher.
    if MarketSync.Provider and MarketSync.Provider.GetPrice then
        local lookupKey = suffixKey or (keyOrLink and tostring(keyOrLink):match("item:%d+") and keyOrLink) or itemKey
        local provPrice = MarketSync.Provider.GetPrice(lookupKey)
        if provPrice and provPrice > 0 then
            local snap = MarketSync.Provider.GetSnapshot and MarketSync.Provider.GetSnapshot(lookupKey)
            local snapTime = snap and tonumber(snap.seenAt) or nil
            local snapIsAuctionator = snap and snap.source == "Auctionator"
            local providerWins = (not price)
                or (snapTime and (not scanTime or snapTime > scanTime))
                or (snapIsAuctionator and MarketSync.Provider.GetActiveName
                    and MarketSync.Provider.GetActiveName() == "auctionator")
            if providerWins then
                price = provPrice
                local provAge = MarketSync.Provider.GetPriceAge and MarketSync.Provider.GetPriceAge(lookupKey)
                if provAge ~= nil then
                    ageDays = math.max(0, math.floor(provAge))
                end
                scanTime = snapTime or scanTime
                source = snapIsAuctionator and "Auctionator" or "Guild Sync"
            end
        end
    end

    -- Check ItemMetadata for more accurate guild contributor and timestamp
    local meta = realmDB.ItemMetadata and realmDB.ItemMetadata[priceKey]
    if meta and source ~= "Auctionator" and not (pEntry and (pEntry.source or MarketSync.IsWebAuctionRecord(pEntry))) then
        local dayStr = tostring(pEntry and pEntry.d or currentDay)
        if meta.days and meta.days[dayStr] then
            local daySource = MarketSync.UnpackMetaDay and MarketSync.UnpackMetaDay(meta.days[dayStr])
            source = daySource or source or "Guild Sync"
        elseif meta.lastSource then
            source = meta.lastSource or source
        end
    end

    -- 3. Check Neutral AH Data
    local neutralPrice = nil
    local nData = realmDB.NeutralData
    local nEntry = nData and nData[priceKey]
    if nEntry and nEntry.m and nEntry.m > 0 then
        neutralPrice = nEntry.m
    end

    -- 4. Data Pack: only when the user has loaded it (Analytics), and only when
    -- it is newer than the scan or sync price. Tooltips never trigger a load.
    if opts and opts.allowDataPack and MarketSync.IsDataPackLoaded and MarketSync.IsDataPackLoaded() then
        local packPrice, packTime = MarketSync.GetDataPackPrice(priceKey)
        if packPrice and (not price or (packTime and (not scanTime or packTime > scanTime))) then
            price = packPrice
            scanTime = packTime
            ageDays = packTime and math.max(0, time() - packTime) / 86400 or nil
            source = "Data Pack"
        end
    end

    if not price and not neutralPrice then
        return nil
    end

    return {
        itemID = itemID,
        suffix = suffix,
        price = price,
        ageDays = ageDays,
        scanTime = scanTime,
        source = source or "MarketSync",
        neutralPrice = neutralPrice,
    }
end

function MarketSync.FormatAge(days)
    if not days then return "Unknown" end
    if days == 0 then return "Today" end
    if days == 1 then return "Yesterday" end
    return string.format("%d days ago", days)
end

-- ================================================================
-- SHARED UTILITIES
-- ================================================================

local function TrimText(text)
    local raw = tostring(text or "")
    if strtrim then return strtrim(raw) end
    return raw:gsub("^%s+", ""):gsub("%s+$", "")
end

function MarketSync.ResolveItemID(query)
    local raw = TrimText(query)
    if raw == "" then return nil end

    -- 1. Try itemID or itemLink match
    local linkedID = raw:match("|Hitem:(%d+):") or raw:match("item:(%d+)")
    if linkedID then
        return tonumber(linkedID)
    end

    local bracketed = raw:match("%[(.-)%]")
    if bracketed and bracketed ~= "" then
        raw = TrimText(bracketed)
    end

    local numericID = tonumber(raw)
    if numericID and numericID > 0 then
        return math.floor(numericID)
    end

    -- 2. Try Exact Name Match (Case-Insensitive) via GetItemInfo
    local _, linkByName = MarketSync.GetItemInfo(raw)
    if linkByName then
        local idFromLink = linkByName:match("item:(%d+)")
        if idFromLink then
            return tonumber(idFromLink)
        end
    end

    -- 3. Try Local Cache (MarketSyncDB.ItemInfoCache)
    local cache = MarketSyncDB and MarketSyncDB.ItemInfoCache
    if type(cache) == "table" then
        local needle = string.lower(raw)
        for id, info in pairs(cache) do
            local name = info and info.n and string.lower(tostring(info.n)) or ""
            if name == needle then
                return tonumber(id)
            end
        end
    end

    -- 4. Try Processing Targets (if available)
    if MarketSync.GetProcessingTargets then
        local ok, targets = pcall(MarketSync.GetProcessingTargets)
        if ok and type(targets) == "table" then
            local needle = string.lower(raw)
            for _, t in ipairs(targets) do
                if string.lower(t.name or "") == needle then
                    return tonumber(t.itemID)
                end
            end
        end
    end

    return nil
end

-- ================================================================
-- NOTIFICATION SOUNDS DATA
-- ================================================================
-- Every entry is a named SOUNDKIT that ships in the Classic Era, Anniversary
-- (TBC) and Wrath-era clients. The id is resolved through SOUNDKIT at load so
-- a client that renumbers one still plays the right sound; the number is the
-- fallback shared by all three.
local SOUND_CHOICES = {
    { name = "Raid Warning",    key = "RAID_WARNING",           id = 8959 },
    { name = "Ready Check",     key = "READY_CHECK",            id = 8960 },
    { name = "Auction Open",    key = "AUCTION_WINDOW_OPEN",    id = 5274 },
    { name = "Quest Complete",  key = "IG_QUEST_LIST_COMPLETE", id = 878 },
    { name = "Whisper",         key = "TELL_MESSAGE",           id = 3081 },
    { name = "Coins",           key = "LOOT_WINDOW_COIN_SOUND", id = 120 },
    { name = "Map Ping",        key = "MAP_PING",               id = 3175 },
    { name = "Group Invite",    key = "IG_PLAYER_INVITE",       id = 880 },
    { name = "Alarm Clock",     key = "ALARM_CLOCK_WARNING_3",  id = 12889 },
    { name = "Hush",            id = 0 }, -- Mute
}
MarketSync.StandardSounds = {}
for _, choice in ipairs(SOUND_CHOICES) do
    local id = choice.id
    if choice.key and type(SOUNDKIT) == "table" and tonumber(SOUNDKIT[choice.key]) then
        id = tonumber(SOUNDKIT[choice.key])
    end
    MarketSync.StandardSounds[#MarketSync.StandardSounds + 1] = { name = choice.name, id = id, key = choice.key }
end

-- Earlier releases offered ids that are not sound kits on these clients
-- (they played nothing). Saved choices move to the closest working sound.
local RETIRED_SOUND_IDS = {
    [3171] = 5274, -- "Auction Open"
    [124] = 878,   -- "Level Up"
    [125] = 878,   -- "Quest Done"
    [1404] = 880,  -- "Inbox Open"
    [1195] = 120,  -- "Item Sold"
}
function MarketSync.ResolveNotificationSoundID(id)
    local n = tonumber(id)
    if not n then return nil end
    return RETIRED_SOUND_IDS[n] or n
end

function MarketSync.GetNotificationSoundName(id)
    local n = MarketSync.ResolveNotificationSoundID(id)
    for _, s in ipairs(MarketSync.StandardSounds) do
        if s.id == n then return s.name end
    end
    return n and ("Sound " .. tostring(n)) or "Default"
end

function MarketSync.MigrateNotificationSounds()
    if not MarketSyncDB then return end
    if MarketSyncDB.NotificationSoundID then
        MarketSyncDB.NotificationSoundID = MarketSync.ResolveNotificationSoundID(MarketSyncDB.NotificationSoundID)
    end
    for requestID, soundID in pairs(MarketSyncDB.PerNotificationSounds or {}) do
        MarketSyncDB.PerNotificationSounds[requestID] = MarketSync.ResolveNotificationSoundID(soundID)
    end
end

-- ================================================================
-- UI HELPER: CreateDropdownButton
-- The one dropdown MarketSync uses everywhere: the game's own panel button
-- and its own menu list, the same pair as the breakout's list picker. Both
-- are drawn by the client, so they follow each game version's art and the
-- active theme without any custom skin.
--   initFunc(menu, level) adds rows with UIDropDownMenu_AddButton.
--   button:SetLabel(text) shows the choice followed by the gold "v".
-- ================================================================
--   menuName names the hidden menu frame (older clients look menus up by name).
function MarketSync.CreateDropdownButton(parent, menuName, width, height, initFunc)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(width or 120, height or 22)
    local menu = CreateFrame("Frame", menuName, parent, "UIDropDownMenuTemplate")
    menu:Hide()
    button._menu = menu
    button._initFunc = initFunc
    if initFunc then UIDropDownMenu_Initialize(menu, initFunc) end
    function button:SetLabel(text)
        self:SetText(tostring(text or "") .. "  |cFFFFD100v|r")
    end
    function button:SetMenuInit(fn)
        self._initFunc = fn
        UIDropDownMenu_Initialize(menu, fn)
    end
    button:SetScript("OnClick", function(self)
        if GameTooltip then GameTooltip:Hide() end
        ToggleDropDownMenu(1, nil, menu, self, 0, 0)
    end)
    return button
end

-- ================================================================
-- UI HELPER: CreateModernDialog
-- Theme-aware Warcraft dialog; wide Legacy windows use the original AH shell.
-- ================================================================
function MarketSync.CreateModernDialog(name, width, height, titleText, iconTexture)
    local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    frame:SetSize(width or 400, height or 400)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)

    local isLegacy = MarketSync.IsLegacyUITheme and MarketSync.IsLegacyUITheme()

    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    if isLegacy then
        frame:SetBackdropColor(0.065, 0.055, 0.045, 0.96)
        frame:SetBackdropBorderColor(0.85, 0.72, 0.45, 0.98)
    else
        frame:SetBackdropColor(0.065, 0.055, 0.045, 0.96)
        frame:SetBackdropBorderColor(0.85, 0.72, 0.45, 0.98)
    end

    if name then MarketSync.RegisterEscapeFrame(frame) end

    if isLegacy and MarketSync.Theme and MarketSync.Theme.ApplyLegacyAuctionFrame
        and MarketSync.Theme.ApplyLegacyAuctionFrame(frame) then
        MarketSync.Theme.DecorateWarcraftWindow(frame, iconTexture, titleText)
        frame.Header = frame
        frame.HeaderIcon = frame.portrait
        MarketSync.Theme.Register(frame)
        frame:Hide()
        return frame
    end

    -- Centered Blizzard header banner plate
    local headerBg = frame:CreateTexture(nil, "ARTWORK")
    headerBg:SetSize(280, 52)
    headerBg:SetPoint("TOP", frame, "TOP", 0, 12)
    headerBg:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
    frame.warcraftTitleBg = headerBg
    frame.Header = frame
    frame.TitleContainer = frame

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", frame, "TOP", 0, -2)
    title:SetText(titleText or "|cFFFFD100MarketSync|r")
    frame.TitleText = title

    -- Circular portrait ring hanging off the top-left corner
    local ring = CreateFrame("Frame", nil, frame)
    ring:SetSize(52, 52)
    ring:SetPoint("TOPLEFT", frame, "TOPLEFT", -8, 8)
    local ringLvl = (frame.GetFrameLevel and frame:GetFrameLevel() or 1) + 5
    if ring.SetFrameLevel then ring:SetFrameLevel(ringLvl) end
    frame.warcraftRing = ring

    local ringTex = ring:CreateTexture(nil, "OVERLAY")
    ringTex:SetAllPoints(ring)
    ringTex:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    if ringTex.SetTexCoord then ringTex:SetTexCoord(0, 0.59375, 0, 0.59375) end
    frame.warcraftRingTex = ringTex

    local iconPath = iconTexture or "Interface\\Icons\\INV_Misc_Coin_01"
    local headerIcon = ring:CreateTexture(nil, "ARTWORK")
    headerIcon:SetSize(36, 36)
    headerIcon:SetPoint("CENTER", ring, "CENTER", 0, 0)
    if SetPortraitToTexture then
        SetPortraitToTexture(headerIcon, iconPath)
    else
        headerIcon:SetTexture(iconPath)
        if headerIcon.SetTexCoord then headerIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    end
    if ring.CreateMaskTexture and headerIcon.AddMaskTexture then
        local mask = ring:CreateMaskTexture()
        if mask and mask.SetTexture then
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            if mask.SetAllPoints then
                mask:SetAllPoints(headerIcon)
            else
                if mask.SetSize then mask:SetSize(36, 36) end
                if mask.SetPoint then mask:SetPoint("CENTER", headerIcon, "CENTER", 0, 0) end
            end
            headerIcon:AddMaskTexture(mask)
        end
    end
    frame.HeaderIcon = headerIcon
    frame.warcraftEmblem = headerIcon

    -- Standard Blizzard close button on top-right
    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 2, 2)
    closeBtn:SetScript("OnClick", function()
        frame:Hide()
    end)
    frame.CloseButton = closeBtn

    frame._warcraftDecorated = true
    if MarketSync.Theme and MarketSync.Theme.Register then
        MarketSync.Theme.Register(frame)
    end

    frame:Hide()
    return frame
end

-- ================================================================
-- The layout is selected when frames are constructed. Keep the setting
-- independent of the game flavor so classic players can choose either look.
function MarketSync.GetUITheme()
    local selected = MarketSync.GetUIThemePreference()
    if selected == "auto" then
        return MarketSync.Scanner and MarketSync.Scanner.IsLegacyAH and "legacy" or "forever"
    end
    return selected
end

function MarketSync.GetUIThemePreference()
    return MarketSyncDB and MarketSyncDB.UITheme or "auto"
end

function MarketSync.IsLegacyUITheme()
    return MarketSync.GetUITheme() == "legacy"
end

-- Client flavor controls API/layout compatibility; this palette controls only
-- MarketSync-owned colors, including popouts and embedded panels.
local UI_PALETTES = {
    legacy = {
        dialog = { 0.075, 0.070, 0.065, 0.98 }, inset = { 0.065, 0.060, 0.055, 0.95 },
        border = { 0.38, 0.32, 0.22, 0.90 }, header = { 0.12, 0.11, 0.10, 0.95 },
        headerBorder = { 0.32, 0.28, 0.20, 0.85 }, selected = { 0.20, 0.17, 0.11, 0.96 },
        rowOdd = { 0.06, 0.055, 0.05, 0.70 }, rowEven = { 0.10, 0.095, 0.09, 0.70 },
        hover = { 0.24, 0.20, 0.12, 0.95 },
        thumb = { 0.28, 0.24, 0.16, 0.85 }, thumbHover = { 0.48, 0.38, 0.18, 0.95 },
        chart = { 0.035, 0.032, 0.030, 0.45 }, grid = { 0.50, 0.50, 0.50, 0.15 },
        scrollTrack = { 0.045, 0.042, 0.040, 0.55 }, notice = { 0.08, 0.08, 0.10, 0.90 },
        stripe = { 1, 1, 1, 0.04 }, headerTint = { 0.50, 0.42, 0.28, 0.35 },
        arrow = { 0.80, 0.75, 0.65, 0.92 }, arrowDisabled = { 0.32, 0.30, 0.25, 0.45 },
    },
    forever = {
        dialog = { 0.075, 0.070, 0.065, 0.98 }, inset = { 0.075, 0.070, 0.065, 0.96 },
        border = { 0.38, 0.32, 0.22, 0.90 }, header = { 0.12, 0.11, 0.10, 0.95 },
        headerBorder = { 0.32, 0.28, 0.20, 0.85 }, selected = { 0.20, 0.17, 0.11, 0.96 },
        rowOdd = { 0.06, 0.055, 0.05, 0.70 }, rowEven = { 0.10, 0.095, 0.09, 0.70 },
        hover = { 0.24, 0.20, 0.12, 0.95 },
        thumb = { 0.24, 0.20, 0.14, 0.85 }, thumbHover = { 0.48, 0.38, 0.18, 0.95 },
        chart = { 0, 0, 0, 0.35 }, grid = { 0.5, 0.5, 0.5, 0.15 },
        scrollTrack = { 0.04, 0.04, 0.04, 0.55 }, notice = { 0.08, 0.08, 0.10, 0.90 },
        stripe = { 1, 1, 1, 0.04 }, headerTint = { 0.50, 0.42, 0.28, 0.35 },
        arrow = { 0.70, 0.65, 0.55, 0.90 }, arrowDisabled = { 0.30, 0.28, 0.22, 0.45 },
    },
}

function MarketSync.GetThemeColor(role, alpha)
    local palette = UI_PALETTES[MarketSync.IsLegacyUITheme() and "legacy" or "forever"]
    local color = palette[role] or palette.inset
    return color[1], color[2], color[3], alpha or color[4]
end

function MarketSync.SetUITheme(theme)
    if theme ~= "legacy" and theme ~= "forever" and theme ~= "auto" then return false end
    if not MarketSyncDB then return false end
    if MarketSyncDB.UITheme == theme then return true end
    MarketSyncDB.UITheme = theme
    -- Theme layout is chosen while frames are constructed. A dropdown click
    -- is an insecure addon callback on some clients, so calling ReloadUI here
    -- can taint the protected Reload() path. Save the choice and let the
    -- player reload via the game's /reload command when convenient.
    if type(print) == "function" then
        print("|cffffd700[MarketSync]|r Theme saved. Type /reload to apply it.")
    end
    return true
end

function MarketSync.IsForeverAuctionStyle()
    return MarketSync.GetClientFlavor() == "forever" and not MarketSync.IsLegacyUITheme()
end

-- ================================================================
-- ACCESSIBILITY: COLORBLIND PROFIT / LOSS PALETTES
-- ================================================================

MarketSync.COLORBLIND_MODE_ORDER = {
    "off",
    "auto",
    "protanopia",
    "deuteranopia",
    "tritanopia",
    "achromatopsia",
}

MarketSync.COLORBLIND_PALETTES = {
    off = {
        gainHex = "|cff33f24d",
        lossHex = "|cffff4040",
        neutralHex = "|cff999999",
        gainRGB = { 0.20, 0.95, 0.30 },
        lossRGB = { 1.00, 0.25, 0.25 },
        neutralRGB = { 0.60, 0.60, 0.60 },
    },
    protanopia = {
        gainHex = "|cff4da6ff",
        lossHex = "|cffffb000",
        neutralHex = "|cff999999",
        gainRGB = { 0.30, 0.65, 1.00 },
        lossRGB = { 1.00, 0.69, 0.00 },
        neutralRGB = { 0.60, 0.60, 0.60 },
    },
    deuteranopia = {
        gainHex = "|cff56b4e9",
        lossHex = "|cffe66100",
        neutralHex = "|cff999999",
        gainRGB = { 0.34, 0.71, 0.91 },
        lossRGB = { 0.90, 0.38, 0.00 },
        neutralRGB = { 0.60, 0.60, 0.60 },
    },
    tritanopia = {
        gainHex = "|cff00e5e5",
        lossHex = "|cffff4d6d",
        neutralHex = "|cff999999",
        gainRGB = { 0.00, 0.90, 0.90 },
        lossRGB = { 1.00, 0.30, 0.43 },
        neutralRGB = { 0.60, 0.60, 0.60 },
    },
    achromatopsia = {
        gainHex = "|cffffffff",
        lossHex = "|cff8c8c8c",
        neutralHex = "|cff666666",
        gainRGB = { 1.00, 1.00, 1.00 },
        lossRGB = { 0.55, 0.55, 0.55 },
        neutralRGB = { 0.40, 0.40, 0.40 },
    },
}

local VALID_COLORBLIND_MODES = {}
for _, modeKey in ipairs(MarketSync.COLORBLIND_MODE_ORDER) do
    VALID_COLORBLIND_MODES[modeKey] = true
end

local COLORBLIND_LABEL_KEYS = {
    off = { key = "CB_OFF", fallback = "Off (Green / Red)" },
    auto = { key = "CB_AUTO", fallback = "Auto (Match WoW)" },
    protanopia = { key = "CB_PROTANOPIA", fallback = "Protanopia (Red-Blind)" },
    deuteranopia = { key = "CB_DEUTERANOPIA", fallback = "Deuteranopia (Green-Blind)" },
    tritanopia = { key = "CB_TRITANOPIA", fallback = "Tritanopia (Blue-Yellow)" },
    achromatopsia = { key = "CB_ACHROMATOPSIA", fallback = "High Contrast (Monochrome)" },
}

function MarketSync.GetColorblindModePreference()
    local pref = MarketSyncDB and MarketSyncDB.ColorblindMode
    if pref and VALID_COLORBLIND_MODES[pref] then
        return pref
    end
    return "off"
end

function MarketSync.GetActiveColorblindMode()
    local pref = MarketSync.GetColorblindModePreference()
    if pref == "auto" then
        local raw = nil
        if C_CVar and C_CVar.GetCVar then
            local ok, val = pcall(C_CVar.GetCVar, "colorblindSimulator")
            if ok then raw = val end
        end
        if raw == nil and GetCVar then
            local ok, val = pcall(GetCVar, "colorblindSimulator")
            if ok then raw = val end
        end
        local sim = tonumber(raw) or 0
        if sim == 1 then return "protanopia" end
        if sim == 2 then return "deuteranopia" end
        if sim == 3 then return "tritanopia" end
        return "off"
    end
    return MarketSync.COLORBLIND_PALETTES[pref] and pref or "off"
end

function MarketSync.GetColorblindModeLabel(modeKey)
    local entry = COLORBLIND_LABEL_KEYS[modeKey] or COLORBLIND_LABEL_KEYS.off
    if MarketSync.L then
        local text = MarketSync.L(entry.key)
        if text and text ~= entry.key then
            return text
        end
    end
    return entry.fallback
end

function MarketSync.GetProfitColors()
    local active = MarketSync.GetActiveColorblindMode()
    return MarketSync.COLORBLIND_PALETTES[active] or MarketSync.COLORBLIND_PALETTES.off
end

function MarketSync.GetProfitColorHex(value, zeroIsGain)
    local p = MarketSync.GetProfitColors()
    local v = tonumber(value) or 0
    if v > 0 or (v == 0 and zeroIsGain) then
        return p.gainHex
    elseif v < 0 then
        return p.lossHex
    end
    return p.neutralHex
end

function MarketSync.GetProfitColorRGB(value, zeroIsGain)
    local p = MarketSync.GetProfitColors()
    local v = tonumber(value) or 0
    local rgb = p.neutralRGB
    if v > 0 or (v == 0 and zeroIsGain) then
        rgb = p.gainRGB
    elseif v < 0 then
        rgb = p.lossRGB
    end
    return rgb[1], rgb[2], rgb[3]
end

function MarketSync.SetColorblindMode(mode)
    if not VALID_COLORBLIND_MODES[mode] then return false end
    if MarketSyncDB then
        MarketSyncDB.ColorblindMode = mode
    end
    if MarketSync.RefreshCraftingInfoUI then
        MarketSync.RefreshCraftingInfoUI()
    end
    if MarketSync.RefreshProcessingProfessionPanels then
        MarketSync.RefreshProcessingProfessionPanels()
    end
    return true
end

function MarketSync.CreateForeverAuctionRowHighlight(row, selected)
    if not MarketSync.IsForeverAuctionStyle() then return end

    local texture = row:CreateTexture(nil, selected and "BACKGROUND" or "HIGHLIGHT")
    texture:SetAllPoints(row)
    local atlas = selected and "auctionhouse-ui-row-select" or "auctionhouse-ui-row-highlight"
    if texture.SetAtlas and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        texture:SetAtlas(atlas, false)
        texture:SetBlendMode("ADD")
    else
        texture:SetColorTexture(0.25, 0.32, 0.83, selected and 0.55 or 0.38)
    end
    return texture
end

function MarketSync.CreateForeverAuctionControl(objectType, parent, template)
    if not MarketSync.IsForeverAuctionStyle() then return end
    local ok, control = pcall(CreateFrame, objectType, nil, parent, template)
    if ok then return control end
end

-- UI HELPER: CreateModernInset
-- Matches Blizzard Auction House sleek dark bronze/stone inset panels
-- ================================================================
function MarketSync.CreateModernInset(parent, x, y, width, height, auctionSurface)
    local inset = auctionSurface and MarketSync.CreateForeverAuctionControl("Frame", parent, "InsetFrameTemplate")
    if inset then
        if auctionSurface ~= "results" or not inset.Bg then
            local art = inset.Bg or inset:CreateTexture(nil, "BACKGROUND")
            if art.ClearAllPoints then art:ClearAllPoints() end
            art:SetPoint("TOPLEFT", 3, -3)
            art:SetPoint("BOTTOMRIGHT", -3, 3)
            art:SetTexture(auctionSurface == "results"
                and "Interface\\FrameGeneral\\UI-Background-Marble"
                or "Interface\\QuestFrame\\UI-TextBackground-BackdropBackground")
            if art.SetHorizTile then art:SetHorizTile(false) end
            if art.SetVertTile then art:SetVertTile(false) end
        end
    else
        inset = CreateFrame("Frame", nil, parent, "BackdropTemplate")
        inset:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        local isLegacy = MarketSync.IsLegacyUITheme()
        if isLegacy then
            inset:SetBackdropColor(0.05, 0.045, 0.04, 0.96)
            inset:SetBackdropBorderColor(0.50, 0.42, 0.28, 0.95)
        else
            inset:SetBackdropColor(0.05, 0.045, 0.04, 0.90)
            inset:SetBackdropBorderColor(0.50, 0.42, 0.28, 0.95)
        end

        local topHighlight = inset:CreateTexture(nil, "BORDER")
        topHighlight:SetHeight(1)
        topHighlight:SetPoint("TOPLEFT", 3, -3)
        topHighlight:SetPoint("TOPRIGHT", -3, -3)
        topHighlight:SetColorTexture(0.50, 0.42, 0.28, 0.7)
        inset.topHighlight = topHighlight
    end

    if x and y then
        inset:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    end
    if width and height then
        inset:SetSize(width, height)
    elseif width then
        inset:SetWidth(width)
    elseif height then
        inset:SetHeight(height)
    end
    return inset
end

-- ================================================================
-- UI HELPER: CreateAHColumnHeader
-- Matches Blizzard Auction House column headers (clean dark bronze/stone + sort arrow)
-- ================================================================
function MarketSync.CreateAHColumnHeader(parent, width, height, text, sortKey, auctionColumn)
    local native = auctionColumn and MarketSync.CreateForeverAuctionControl("Button", parent, "ColumnDisplayButtonShortTemplate")
    local hdr = native or CreateFrame("Button", nil, parent, "BackdropTemplate")
    hdr:SetSize(width, height or 20)
    hdr.sortKey = sortKey

    if not native then
        hdr:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 0, right = 0, top = 0, bottom = 0 }
        })
        hdr:SetBackdropColor(MarketSync.GetThemeColor("header"))
        hdr:SetBackdropBorderColor(MarketSync.GetThemeColor("headerBorder"))

        local sep = hdr:CreateTexture(nil, "OVERLAY")
        sep:SetWidth(1)
        sep:SetPoint("TOPRIGHT", 0, -2)
        sep:SetPoint("BOTTOMRIGHT", 0, 2)
        sep:SetColorTexture(MarketSync.GetThemeColor("headerBorder"))
        hdr.sep = sep

        hdr:SetScript("OnEnter", function(self)
            self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
        end)
        hdr:SetScript("OnLeave", function(self)
            self:SetBackdropColor(MarketSync.GetThemeColor("header"))
        end)
    end

    local label = hdr.Text or hdr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if hdr.Text and label.ClearAllPoints then label:ClearAllPoints() end
    label:SetPoint("LEFT", 6, 0)
    label:SetPoint("RIGHT", -15, 0)
    label:SetJustifyH("LEFT")
    if label.SetWordWrap then label:SetWordWrap(false) end
    label:SetText(text or "")
    hdr.label = label

    local arrow = hdr:CreateTexture(nil, "OVERLAY")
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetSize(9, 8)
    arrow:SetPoint("RIGHT", -4, -1)
    arrow:SetTexCoord(0, 0.5625, 0, 1.0)
    arrow:Hide()
    hdr.arrow = arrow

    return hdr
end

-- ================================================================
-- UI HELPER: FormatColoredItemName
-- Properly colors item names based on quality without prefixing literal |c
-- ================================================================
function MarketSync.FormatColoredItemName(name, quality)
    if not name or name == "" then return "" end
    -- If already contains color formatting code, return as-is
    if name:find("|c") then
        return name
    end
    local colorHex = "ffffffff"
    if ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality] then
        local qCol = ITEM_QUALITY_COLORS[quality]
        colorHex = qCol.colorStr or (qCol.hex and qCol.hex:gsub("^|c", "")) or "ffffffff"
    end
    return string.format("|c%s%s|r", colorHex, name)
end

-- ================================================================
-- UI HELPER: StyleModernTab
-- Fallback skinner for tabs when native AuctionHouseFrameDisplayModeTabTemplate
-- is not available in mock/legacy environments.
-- ================================================================
function MarketSync.StyleModernTab(tab)
    if not tab then return end
    tab:SetHeight(32)

    local bg = tab:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(MarketSync.GetThemeColor("dialog"))
    tab._modernBg = bg

    local border = tab:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", 1, -1)
    border:SetPoint("BOTTOMRIGHT", -1, 1)
    border:SetColorTexture(MarketSync.GetThemeColor("border"))
    tab._modernBorder = border

    local hl = tab:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight")
    hl:SetBlendMode("ADD")
    tab._modernHl = hl

    local text = tab.GetFontString and tab:GetFontString()
    if text then
        if text.SetFontObject then text:SetFontObject("GameFontNormalSmall") end
        if text.SetTextColor then text:SetTextColor(0.75, 0.70, 0.60) end
    end

    tab.SetSelected = function(self, isSelected)
        if isSelected then
            if self._modernBg and self._modernBg.SetColorTexture then self._modernBg:SetColorTexture(MarketSync.GetThemeColor("header")) end
            if self._modernBorder and self._modernBorder.SetColorTexture then self._modernBorder:SetColorTexture(1.0, 0.82, 0.0, 0.95) end
            local t = self.GetFontString and self:GetFontString()
            if t and t.SetTextColor then t:SetTextColor(1.0, 0.82, 0.0) end
        else
            if self._modernBg and self._modernBg.SetColorTexture then self._modernBg:SetColorTexture(MarketSync.GetThemeColor("dialog")) end
            if self._modernBorder and self._modernBorder.SetColorTexture then self._modernBorder:SetColorTexture(MarketSync.GetThemeColor("border")) end
            local t = self.GetFontString and self:GetFontString()
            if t and t.SetTextColor then t:SetTextColor(0.75, 0.70, 0.60) end
        end
    end
end

-- ================================================================
-- UI HELPER: SkinModernScrollBar
-- Converts legacy Classic button-sliders into modern WoW Retail /
-- Classic 1.15+ borderless slim scrollbars matching the client AH.
-- ================================================================
-- Classic knob and beveled arrow artwork, shared by scrolling content and
-- paginated tables. Page/range callbacks stay owned by the caller.
function MarketSync.StyleLegacyScrollBar(scrollBar, upBtn, downBtn, thumb)
    scrollBar:SetWidth(16)
    if thumb then
        thumb:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
        thumb:SetTexCoord(0.20, 0.80, 0.25, 0.75)
        thumb:SetVertexColor(1, 1, 1, 1)
        thumb:SetSize(16, 24)
    end
    for index, button in ipairs({ upBtn or false, downBtn or false }) do
        if button then
            local prefix = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. (index == 1 and "Up" or "Down") .. "Button-"
            button:SetSize(18, 16)
            button:SetNormalTexture(prefix .. "Up")
            button:SetPushedTexture(prefix .. "Down")
            button:SetDisabledTexture(prefix .. "Disabled")
            button:SetHighlightTexture(prefix .. "Highlight", "ADD")
            for _, getter in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
                local texture = button[getter] and button[getter](button)
                if texture and texture.SetTexCoord then
                    texture:SetTexCoord(0.20, 0.80, 0.25, 0.75)
                    texture:SetVertexColor(1, 1, 1, 1)
                end
            end
        end
    end
end

function MarketSync.SkinModernScrollBar(scrollFrame, customWidth, offsetX)
    if not scrollFrame then return end
    local name = scrollFrame.GetName and scrollFrame:GetName()
    local scrollBar = (name and _G[name .. "ScrollBar"]) or scrollFrame.ScrollBar
    if not scrollBar then
        for _, child in ipairs({ scrollFrame:GetChildren() }) do
            if child and child.IsObjectType and child:IsObjectType("Slider") then
                scrollBar = child
                break
            end
        end
    end
    if not scrollBar then return end

    local legacyTheme = MarketSync.IsLegacyUITheme()
    local barWidth = legacyTheme and 16 or (customWidth or 8)
    local xOff = offsetX or 0
    local sbName = scrollBar.GetName and scrollBar:GetName()

    -- Identify up/down buttons
    local upBtn = (sbName and _G[sbName .. "ScrollUpButton"]) or (name and _G[name .. "ScrollBarScrollUpButton"]) or scrollBar.ScrollUpButton or scrollBar.Back
    local downBtn = (sbName and _G[sbName .. "ScrollDownButton"]) or (name and _G[name .. "ScrollBarScrollDownButton"]) or scrollBar.ScrollDownButton or scrollBar.Forward
    if not upBtn or not downBtn then
        for _, child in ipairs({ scrollBar:GetChildren() }) do
            if child and child.IsObjectType and child:IsObjectType("Button") then
                if not upBtn then upBtn = child
                elseif not downBtn then downBtn = child end
            end
        end
    end

    if legacyTheme then
        scrollBar:ClearAllPoints()
        scrollBar:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", xOff + barWidth + 2, -16)
        scrollBar:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", xOff + barWidth + 2, 16)
        local thumb = (sbName and _G[sbName .. "ThumbTexture"]) or (scrollBar.GetThumbTexture and scrollBar:GetThumbTexture()) or scrollBar.ThumbTexture
        MarketSync.StyleLegacyScrollBar(scrollBar, upBtn, downBtn, thumb)
        if upBtn then upBtn:ClearAllPoints(); upBtn:SetPoint("BOTTOM", scrollBar, "TOP", 0, 0) end
        if downBtn then downBtn:ClearAllPoints(); downBtn:SetPoint("TOP", scrollBar, "BOTTOM", 0, 0) end
        return
    end

    -- Re-anchor scrollBar to span seamlessly
    scrollBar:ClearAllPoints()
    scrollBar:SetPoint("TOPRIGHT", scrollFrame, "TOPRIGHT", xOff + barWidth + 2, -14)
    scrollBar:SetPoint("BOTTOMRIGHT", scrollFrame, "BOTTOMRIGHT", xOff + barWidth + 2, 14)
    scrollBar:SetWidth(barWidth)

    -- Style track background: subtle dark stone recessed groove
    if not scrollBar.modernTrack then
        local track = scrollBar:CreateTexture(nil, "BACKGROUND")
        track:SetAllPoints()
        track:SetColorTexture(0.04, 0.04, 0.04, 0.55)
        scrollBar.modernTrack = track
    end

    -- Style thumb: modern sleek rounded pill
    local thumb = (sbName and _G[sbName .. "ThumbTexture"]) or (scrollBar.GetThumbTexture and scrollBar:GetThumbTexture()) or scrollBar.ThumbTexture
    if thumb then
        thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
        thumb:SetColorTexture(MarketSync.GetThemeColor("thumb"))
        thumb:SetSize(barWidth, 32)
    end

    local function ApplyButtonTextures(btn, isUp)
        if not btn then return end
        local upTex = isUp and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up"
        local downTex = isUp and "Interface\\Buttons\\Arrow-Up-Down" or "Interface\\Buttons\\Arrow-Down-Down"
        local disTex = isUp and "Interface\\Buttons\\Arrow-Up-Disabled" or "Interface\\Buttons\\Arrow-Down-Disabled"
        if btn.SetNormalTexture then btn:SetNormalTexture(upTex) end
        if btn.SetPushedTexture then btn:SetPushedTexture(downTex) end
        if btn.SetDisabledTexture then btn:SetDisabledTexture(disTex) end

        local nt = btn.GetNormalTexture and btn:GetNormalTexture()
        local dt = btn.GetDisabledTexture and btn:GetDisabledTexture()
        if btn:IsEnabled() then
            if nt and nt.SetVertexColor then nt:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
        else
            if nt and nt.SetVertexColor then nt:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
            if dt and dt.SetVertexColor then dt:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
        end
    end

    -- Modern Chevron Up Button
    if upBtn then
        upBtn:ClearAllPoints()
        upBtn:SetPoint("BOTTOM", scrollBar, "TOP", 0, 1)
        upBtn:SetSize(barWidth + 4, 12)
        ApplyButtonTextures(upBtn, true)
    end

    -- Modern Chevron Down Button
    if downBtn then
        downBtn:ClearAllPoints()
        downBtn:SetPoint("TOP", scrollBar, "BOTTOM", 0, -1)
        downBtn:SetSize(barWidth + 4, 12)
        ApplyButtonTextures(downBtn, false)
    end

    -- Hover effect on thumb
    if scrollBar.HookScript then
        scrollBar:HookScript("OnEnter", function()
            if thumb and thumb.SetColorTexture then thumb:SetColorTexture(MarketSync.GetThemeColor("thumbHover")) end
        end)
        scrollBar:HookScript("OnLeave", function()
            if thumb and thumb.SetColorTexture then thumb:SetColorTexture(MarketSync.GetThemeColor("thumb")) end
        end)
    end

    -- Hook UIPanelScrollBar_Update to preserve modern styling on range updates
    if not scrollBar._modernHooked and type(hooksecurefunc) == "function" and _G["UIPanelScrollBar_Update"] then
        scrollBar._modernHooked = true
        hooksecurefunc("UIPanelScrollBar_Update", function(sb)
            if sb == scrollBar then
                if thumb and thumb.SetColorTexture then
                    thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
                    thumb:SetColorTexture(MarketSync.GetThemeColor("thumb"))
                    local curH = thumb:GetHeight() or 32
                    thumb:SetSize(barWidth, math.max(20, curH))
                end
                ApplyButtonTextures(upBtn, true)
                ApplyButtonTextures(downBtn, false)
            end
        end)
    end
end

-- ================================================================
-- UI HELPER: CreateModernTableScrollBar
-- Creates a modern vertical scrollbar for paginated table insets
-- (e.g., Browse, Processing, Alerts) matching native WoW AH tables.
-- ================================================================
function MarketSync.CreateModernTableScrollBar(parent, insetFrame, onPageChanged, customWidth, topOffset, bottomOffset)
    if not parent or not insetFrame then return end

    local legacyTheme = MarketSync.IsLegacyUITheme()
    local barWidth = legacyTheme and 16 or (customWidth or 8)
    local topOff = topOffset or -30
    local botOff = bottomOffset or 28

    local slider = CreateFrame("Slider", nil, insetFrame)
    slider:SetPoint("TOPRIGHT", insetFrame, "TOPRIGHT", -4, topOff - 14)
    slider:SetPoint("BOTTOMRIGHT", insetFrame, "BOTTOMRIGHT", -4, botOff + 14)
    slider:SetWidth(barWidth)
    slider:SetOrientation("VERTICAL")
    slider:SetMinMaxValues(0, 1)
    slider:SetValue(0)
    slider:SetValueStep(1)
    slider:EnableMouse(true)
    slider:EnableMouseWheel(true)

    -- Track gutter
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(MarketSync.GetThemeColor("scrollTrack"))
    slider.track = track

    -- Thumb pill
    local thumb = slider:CreateTexture(nil, "OVERLAY")
    thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
    thumb:SetColorTexture(MarketSync.GetThemeColor("thumb"))
    thumb:SetSize(barWidth, 32)
    slider:SetThumbTexture(thumb)
    slider.thumb = thumb

    -- Hover effect
    slider:SetScript("OnEnter", function()
        thumb:SetColorTexture(MarketSync.GetThemeColor("thumbHover"))
    end)
    slider:SetScript("OnLeave", function()
        thumb:SetColorTexture(MarketSync.GetThemeColor("thumb"))
    end)

    -- Up Chevron Button
    local upBtn = CreateFrame("Button", nil, insetFrame)
    upBtn:SetSize(barWidth + 4, 12)
    upBtn:SetPoint("BOTTOM", slider, "TOP", 0, 1)
    if upBtn.SetNormalTexture then
        upBtn:SetNormalTexture("Interface\\Buttons\\Arrow-Up-Up")
        upBtn:SetPushedTexture("Interface\\Buttons\\Arrow-Up-Down")
        upBtn:SetDisabledTexture("Interface\\Buttons\\Arrow-Up-Disabled")
        local upTex = upBtn:GetNormalTexture()
        if upTex and upTex.SetVertexColor then upTex:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
    end

    -- Down Chevron Button
    local downBtn = CreateFrame("Button", nil, insetFrame)
    downBtn:SetSize(barWidth + 4, 12)
    downBtn:SetPoint("TOP", slider, "BOTTOM", 0, -1)
    if downBtn.SetNormalTexture then
        downBtn:SetNormalTexture("Interface\\Buttons\\Arrow-Down-Up")
        downBtn:SetPushedTexture("Interface\\Buttons\\Arrow-Down-Down")
        downBtn:SetDisabledTexture("Interface\\Buttons\\Arrow-Down-Disabled")
        local downTex = downBtn:GetNormalTexture()
        if downTex and downTex.SetVertexColor then downTex:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
    end

    slider.upBtn = upBtn
    slider.downBtn = downBtn

    if legacyTheme then
        MarketSync.StyleLegacyScrollBar(slider, upBtn, downBtn, thumb)
        local level = (insetFrame.GetFrameLevel and insetFrame:GetFrameLevel() or 1) + 5
        slider:SetFrameLevel(level)
        upBtn:SetFrameLevel(level + 1)
        downBtn:SetFrameLevel(level + 1)
        slider:SetScript("OnEnter", function() thumb:SetVertexColor(1, 0.95, 0.80, 1) end)
        slider:SetScript("OnLeave", function() thumb:SetVertexColor(1, 1, 1, 1) end)
    end

    local isUpdating = false
    slider:SetScript("OnValueChanged", function(self, value)
        if isUpdating then return end
        local rounded = math.floor(value + 0.5)
        if onPageChanged then
            onPageChanged(rounded)
        end
    end)

    upBtn:SetScript("OnClick", function()
        local cur = slider:GetValue()
        local minVal, _ = slider:GetMinMaxValues()
        if cur > minVal then
            slider:SetValue(math.max(minVal, cur - 1))
        end
    end)

    downBtn:SetScript("OnClick", function()
        local cur = slider:GetValue()
        local _, maxVal = slider:GetMinMaxValues()
        if cur < maxVal then
            slider:SetValue(math.min(maxVal, cur + 1))
        end
    end)

    local function HandleWheel(delta)
        local cur = slider:GetValue()
        local minVal, maxVal = slider:GetMinMaxValues()
        if minVal >= maxVal then return end
        if delta > 0 then
            slider:SetValue(math.max(minVal, cur - 1))
        else
            slider:SetValue(math.min(maxVal, cur + 1))
        end
    end

    slider:SetScript("OnMouseWheel", function(self, delta)
        HandleWheel(delta)
    end)
    slider.HandleWheel = function(self, delta)
        HandleWheel(delta)
    end

    function slider:AttachMouseWheel(targetFrame)
        if not targetFrame then return end
        targetFrame:EnableMouseWheel(true)
        if targetFrame.HookScript then
            targetFrame:HookScript("OnMouseWheel", function(self, delta)
                HandleWheel(delta)
            end)
        else
            targetFrame:SetScript("OnMouseWheel", function(self, delta)
                HandleWheel(delta)
            end)
        end
    end

    function slider:Update(currentPage, maxPage)
        isUpdating = true
        maxPage = math.max(0, maxPage or 0)
        currentPage = math.max(0, math.min(currentPage or 0, maxPage))
        slider:SetMinMaxValues(0, maxPage)
        slider:SetValue(currentPage)

        if maxPage > 0 then
            slider:Show()
            upBtn:Show()
            downBtn:Show()
            if currentPage <= 0 then
                upBtn:Disable()
                local uTex = upBtn.GetNormalTexture and upBtn:GetNormalTexture()
                if uTex and uTex.SetVertexColor then uTex:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
                local uDis = upBtn.GetDisabledTexture and upBtn:GetDisabledTexture()
                if uDis and uDis.SetVertexColor then uDis:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
            else
                upBtn:Enable()
                local uTex = upBtn.GetNormalTexture and upBtn:GetNormalTexture()
                if uTex and uTex.SetVertexColor then uTex:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
            end
            if currentPage >= maxPage then
                downBtn:Disable()
                local dTex = downBtn.GetNormalTexture and downBtn:GetNormalTexture()
                if dTex and dTex.SetVertexColor then dTex:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
                local dDis = downBtn.GetDisabledTexture and downBtn:GetDisabledTexture()
                if dDis and dDis.SetVertexColor then dDis:SetVertexColor(MarketSync.GetThemeColor("arrowDisabled")) end
            else
                downBtn:Enable()
                local dTex = downBtn.GetNormalTexture and downBtn:GetNormalTexture()
                if dTex and dTex.SetVertexColor then dTex:SetVertexColor(MarketSync.GetThemeColor("arrow")) end
            end
        else
            slider:Hide()
            upBtn:Hide()
            downBtn:Hide()
        end
        isUpdating = false
    end

    return slider
end

-- ================================================================
-- VIEW ONLINE (deep links into the MarketSync website)
-- ================================================================
-- The site's deep link format is /item/<flavor>/<ruleset>/<faction>/<itemKey>
-- (MarketSyncWeb client/src/lib/deepLink.ts). Override the host with
-- MarketSyncDB.WebBaseURL.
MarketSync.WEB_BASE_URL = "https://mstest.bl4ut0.dev"

-- Builds the website link for an item in this character's market, or nil when
-- the market or item is not known. key is "13464", "p:19999:832" or an item link.
function MarketSync.BuildWebLink(key)
    if key == nil then return nil end
    local text = tostring(key)
    local itemKey = text:match("^p:(%d+:%d+)$") or text:match("^(%d+:%d+)$")
        or text:match("item:(%d+)") or text:match("^(%d+)$")
    if not itemKey then return nil end

    local ctx = MarketSync.GetDataPackMarketContext and MarketSync.GetDataPackMarketContext()
    if type(ctx) ~= "table" or not ctx.flavor then return nil end
    local ruleset
    if ctx.flavor == "forever" then
        ruleset = ctx.ruleset
    else
        ruleset = ctx.realmSlug
    end
    ruleset = ruleset and string.lower(tostring(ruleset)):gsub("[^%w%-]", "") or nil
    local faction = ctx.faction and string.lower(tostring(ctx.faction)) or nil
    if not ruleset or ruleset == "" or not faction or faction == "unknown" then return nil end

    local base = (MarketSyncDB and MarketSyncDB.WebBaseURL) or MarketSync.WEB_BASE_URL
    base = tostring(base):gsub("/+$", "")
    return string.format("%s/item/%s/%s/%s/%s", base, ctx.flavor, ruleset, faction, itemKey)
end

-- WoW addons cannot open a browser, so show the link in a box to copy.
function MarketSync.ShowWebLink(key, itemName)
    local url = MarketSync.BuildWebLink(key)
    if not url then
        if MarketSync.Print then MarketSync.Print("No website link is available for this item in this market.") end
        return nil
    end
    StaticPopupDialogs["MARKETSYNC_VIEW_ONLINE"] = {
        text = "View %s online. Press Ctrl+C to copy this link, then paste it into your browser.",
        button1 = CLOSE or "Close",
        hasEditBox = true,
        editBoxWidth = 330,
        OnShow = function(self)
            local box = self.editBox or (self.GetEditBox and self:GetEditBox())
            if box then
                box:SetText(url)
                box:HighlightText()
                box:SetFocus()
            end
        end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("MARKETSYNC_VIEW_ONLINE", itemName or "this item")
    return url
end

-- ================================================================
-- SHARED ITEM CONTEXT MENU
-- ================================================================
local globalItemContextMenu = nil

function MarketSync.ShowItemContextMenu(anchorFrame, opts)
    if not opts then return end
    if not globalItemContextMenu then
        globalItemContextMenu = CreateFrame("Frame", "MarketSyncGlobalItemContextMenu", UIParent, "UIDropDownMenuTemplate")
    end

    local itemID = opts.itemID
    local itemLink = opts.itemLink or opts.link
    local itemName = opts.itemName or opts.name
    local price = opts.price or opts.unitPrice
    local dbKey = opts.dbKey or (itemID and tostring(itemID)) or itemName

    if (not itemName or not itemLink) and itemID then
        local n, l = MarketSync.GetItemInfo(itemID)
        if n and not itemName then itemName = n end
        if l and not itemLink then itemLink = l end
    end

    UIDropDownMenu_Initialize(globalItemContextMenu, function(self, level, menuList)
        if level == 1 then
            local titleInfo = UIDropDownMenu_CreateInfo()
            titleInfo.text = itemName or (itemID and ("Item #" .. tostring(itemID))) or "Item Actions"
            titleInfo.isTitle = true
            titleInfo.notCheckable = true
            UIDropDownMenu_AddButton(titleInfo, level)

            if opts.customActions then
                for _, act in ipairs(opts.customActions) do
                    if act and act.text then
                        local info = UIDropDownMenu_CreateInfo()
                        info.text = act.text
                        info.notCheckable = true
                        info.func = function()
                            CloseDropDownMenus()
                            if act.func then act.func() end
                        end
                        UIDropDownMenu_AddButton(info, level)
                    end
                end
            end

            if MarketSync.SearchInAuctionHouse and (itemName or itemID) then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "Search in AH"
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    MarketSync.SearchInAuctionHouse(itemName or itemID)
                end
                UIDropDownMenu_AddButton(info, level)
            end

            if not opts.hideAnalytics and MarketSync.ShowAnalytics and (dbKey or itemID or itemName) then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "Show Analytics"
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    local key = dbKey or (itemID and tostring(itemID)) or itemName
                    MarketSync.ShowAnalytics(key, itemLink, itemName, opts.icon, price)
                end
                UIDropDownMenu_AddButton(info, level)
            end

            if MarketSync.BuildWebLink and MarketSync.BuildWebLink(dbKey or itemLink or itemID) then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "View Online"
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    MarketSync.ShowWebLink(dbKey or itemLink or itemID, itemName)
                end
                UIDropDownMenu_AddButton(info, level)
            end

            if MarketSync.OpenAlertEditorWithItem and (itemLink or itemID or itemName) then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "Create Price Alert"
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    MarketSync.OpenAlertEditorWithItem(itemLink or itemID or itemName, price)
                end
                UIDropDownMenu_AddButton(info, level)
            end

            if MarketSync.Favorites and MarketSync.Favorites.GetLists then
                local lists = MarketSync.Favorites.GetLists()
                if lists and #lists > 0 then
                    local info = UIDropDownMenu_CreateInfo()
                    info.text = "Add to List"
                    info.hasArrow = true
                    info.notCheckable = true
                    info.menuList = "FAVORITE_LISTS"
                    UIDropDownMenu_AddButton(info, level)
                end
            end

            local favorites = MarketSync.Favorites
            local listName = opts.listName
            if listName and itemID and favorites and favorites.IsItemInList
                and favorites.RemoveFromList and favorites.IsItemInList(listName, itemID) then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "Remove from " .. listName
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    favorites.RemoveFromList(listName, itemID)
                end
                UIDropDownMenu_AddButton(info, level)
            end

            if itemLink then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "Link to Chat"
                info.notCheckable = true
                info.func = function()
                    CloseDropDownMenus()
                    if ChatEdit_InsertLink then
                        ChatEdit_InsertLink(itemLink)
                    end
                end
                UIDropDownMenu_AddButton(info, level)
            end

            local cancelInfo = UIDropDownMenu_CreateInfo()
            cancelInfo.text = "Cancel"
            cancelInfo.notCheckable = true
            cancelInfo.func = function() CloseDropDownMenus() end
            UIDropDownMenu_AddButton(cancelInfo, level)

        elseif level == 2 and menuList == "FAVORITE_LISTS" then
            if MarketSync.Favorites and MarketSync.Favorites.GetLists then
                local lists = MarketSync.Favorites.GetLists()
                for _, listName in ipairs(lists or {}) do
                    local info = UIDropDownMenu_CreateInfo()
                    info.text = listName
                    info.notCheckable = true
                    info.func = function()
                        CloseDropDownMenus()
                        local itemRef = itemLink or itemID or itemName
                        MarketSync.Favorites.AddToList(listName, itemRef)
                        if MarketSync.Print then
                            MarketSync.Print(string.format("Added %s to %s.", tostring(itemName or itemRef), listName))
                        end
                    end
                    UIDropDownMenu_AddButton(info, level)
                end
            end
        end
    end, "MENU")

    ToggleDropDownMenu(1, nil, globalItemContextMenu, anchorFrame or "cursor", 0, 0)
end



local function CountDataPackPrices(records, importedOnly)
    if type(records) ~= "table" then return 0 end
    local count = 0
    for _, entry in pairs(records) do
        local isRecord = type(entry) == "table"
        local price = tonumber(isRecord and entry.m or entry)
        if price and price > 0 and (not importedOnly or MarketSync.IsWebAuctionRecord(entry)) then
            count = count + 1
        end
    end
    return count
end

local function CreateDataReviewFrame()
    local width, margin, gap = 620, 20, 12
    local bodyWidth = width - 2 * margin
    local frame = MarketSync.Theme.CreateStandardWindow("MarketSyncDataReviewFrame", "MarketSyncData Status",
        width, 330, "Interface\\Icons\\INV_Misc_Book_09")

    local statusPanel = MarketSync.CreateModernInset(frame, margin, -60, bodyWidth, 62)
    local status = statusPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    status:SetPoint("TOPLEFT", 14, -10)
    frame.Status = status
    local description = statusPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    description:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -5)
    description:SetPoint("RIGHT", statusPanel, "RIGHT", -14, 0)
    description:SetJustifyH("LEFT")
    frame.Description = description

    local cardWidth = (bodyWidth - gap) / 2
    local function AddRecordCard(x, label)
        local card = MarketSync.CreateModernInset(frame, x, -132, cardWidth, 63)
        local labelText = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        labelText:SetPoint("TOPLEFT", 14, -10)
        labelText:SetText(label)
        local value = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        value:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -6)
        return value
    end
    frame.PackRecords = AddRecordCard(margin, "Pack records for this market")
    frame.ActiveRecords = AddRecordCard(margin + cardWidth + gap, "Active MarketSyncData records")

    local details = MarketSync.CreateModernInset(frame, margin, -205, bodyWidth, 84)
    local function AddDetailField(x, y, label)
        local labelText = details:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        labelText:SetPoint("TOPLEFT", x, y)
        labelText:SetText(label)
        local value = details:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        value:SetPoint("TOPLEFT", labelText, "BOTTOMLEFT", 0, -3)
        return value
    end
    frame.Flavor = AddDetailField(14, -10, "Pack flavor")
    frame.Market = AddDetailField(cardWidth + 14, -10, "Current market")
    frame.PackVersion = AddDetailField(14, -46, "Pack version")
    frame.DataDate = AddDetailField(cardWidth + 14, -46, "Data dates")
    local close = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    close:SetSize(90, 24)
    close:SetPoint("BOTTOMRIGHT", -margin, 9)
    close:SetText("Close")
    close:SetScript("OnClick", function() frame:Hide() end)

    return frame
end

function MarketSync.ReviewMarketSyncData()
    local frame = MarketSync._dataReviewFrame
    if not frame then
        frame = CreateDataReviewFrame()
        MarketSync._dataReviewFrame = frame
    end

    local realm = MarketSync.GetAuctionRealm()
    local faction = MarketSync.GetPlayerMarketFaction()
    local marketKnown = realm and realm ~= "" and faction ~= "Unknown"
    local marketLabel = marketKnown and (realm .. " / " .. faction)
    local dataAddon = _G.MarketSyncData
    local loaded = type(dataAddon) == "table"
    local packCount, activeCount = 0, 0
    local status, description = "|cffff6b6bMarketSyncData is not loaded|r",
        "Enable MarketSyncData to add packaged auction prices."
    local version, flavor, dataDate = "—", "—", "—"
    if loaded then
        version = tostring(dataAddon.version or dataAddon.Version or "—")
        flavor = tostring(dataAddon.flavor or dataAddon.Flavor or "—")
        local dates = dataAddon.dates or dataAddon.Dates
        local compiled = dataAddon.compiledAt or dataAddon.date or dataAddon.Date
        if type(dates) == "table" and #dates > 0 then
            dataDate = #dates == 1 and tostring(dates[1])
                or string.format("%s to %s", dates[1], dates[#dates])
        elseif compiled then
            dataDate = tostring(compiled)
        elseif type(dataAddon.generatedAt) == "number" and dataAddon.generatedAt > 0 then
            dataDate = SafeL("DBG_DATA_PACK_BUILT", "Built %s", date("%Y-%m-%d", dataAddon.generatedAt))
        end

        local directPrices = dataAddon.prices or dataAddon.Prices
        local directCount = CountDataPackPrices(directPrices)
        packCount = directCount
        activeCount = directCount
        if type(directPrices) ~= "table" then
            if type(dataAddon.InjectIntoMarketSync) == "function" then
                pcall(dataAddon.InjectIntoMarketSync)
            end
            if type(dataAddon.GetCurrentMarketPrices) == "function" then
                local prices, label = dataAddon.GetCurrentMarketPrices()
                marketLabel = label
                marketKnown = label ~= nil
                packCount = CountDataPackPrices(prices)
            elseif marketKnown and type(_G.MarketSyncDataDB) == "table" then
                local markets = _G.MarketSyncDataDB
                local normalized = MarketSync.NormalizeSyncRealm(realm)
                local prices = markets[realm .. "@" .. faction] or (normalized and markets[normalized .. "@" .. faction])
                packCount = CountDataPackPrices(prices)
            end
            if marketKnown then
                activeCount = CountDataPackPrices(MarketSync.GetRealmDB().GuildData, true)
            end
        end

        if activeCount > 0 then
            status, description = "|cff40cf78Connected|r", "MarketSyncData prices are available to MarketSync."
        elseif packCount > 0 then
            status, description = "|cffffb14eLoaded|r", "The pack has prices for this market. No DataPack prices are active in MarketSync."
        else
            status = "|cffffb14eLoaded|r"
            description = marketKnown and "The pack has no price records for this market." or "The current market is unavailable."
        end
    end

    local formatCount = BreakUpLargeNumbers or tostring
    frame.Status:SetText(status)
    frame.Description:SetText(description)
    frame.PackRecords:SetText(formatCount(packCount))
    frame.ActiveRecords:SetText(formatCount(activeCount))
    frame.Flavor:SetText(flavor)
    frame.Market:SetText(marketLabel or "—")
    frame.PackVersion:SetText(version)
    frame.DataDate:SetText(dataDate)
    frame:Show()
end

