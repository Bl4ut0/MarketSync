-- =============================================================
-- MarketSync - Sync Module
-- Protocol, data merging, passive sync, bulk broadcast
-- =============================================================

local PREFIX = MarketSync.PREFIX
local DATA_PREFIXES = MarketSync.DATA_PREFIXES
local Debug = MarketSync.Debug
local IsBlocked = MarketSync.IsBlocked
local TrackSync = MarketSync.TrackSync
local FormatMoney = MarketSync.FormatMoney
local GetCurrentScanDay = MarketSync.GetCurrentScanDay

-- ================================================================
-- SYNC PROTOCOL (revision 2)
--
-- Control prefix:
--   ADV/NADV;realm;revision;records;addonVersion;scanTime;protocol;status
--   PULL/NPULL;realm;source;advertisedRevision;advertisedScanTime;sinceRevision;protocol;addonVersion
--   HOLD;session;scope
--
-- One physical data prefix (MSyncD1), sequentially framed:
--   BEGIN;session;scope;realm;baseRevision;revision;scanTime;protocol;addonVersion
--   DATA;session;sequence;scope;compactRecords
--   END;session;scope;finalSequence;recordCount;baseRevision;revision;scanTime
--
-- Scope is M (main AH) or N (neutral AH).  Only the exact advertiser named in
-- PULL may broadcast.  BEGIN/DATA/END always use one ordered stream; the other
-- registered data prefixes remain registered only so older installations fail
-- closed instead of producing "unknown prefix" noise during a rolling update.
-- ================================================================

local SYNC_PROTOCOL_MIN = 2
local SYNC_PROTOCOL_REVISION = 3
local DATA_PREFIX = DATA_PREFIXES and DATA_PREFIXES[1] or PREFIX
local MAX_WIRE_BYTES = 248
local MAX_RECORD_BYTES = 185
-- At the 248-byte wire ceiling, 9 data slots plus 1 control slot every 3.5s
-- cap MarketSync at about 709 B/s: ~80% data, <=10% control, >=10% headroom
-- under the addon's documented ~800 B/s guild-channel budget.
local TX_TICK_SECONDS = 0.35
local PULL_ELECTION_MAX_MS = 4000
local PULL_CONTENTION_SECONDS = 1.5
local PULL_SOURCE_START_GRACE_SECONDS = 0.75
local GUILD_LANE_TIMEOUT_SECONDS = 35
local PEER_BASELINE_TTL_SECONDS = 360
local TX_DATA_BUDGET_BYTES_PER_SECOND = 640
local TX_OTHER_API_PAUSE_RATE = 36
local TX_HOLD_AFTER_SECONDS = 10
local CONTROL_QUEUE_LIMIT, CONTROL_TTL_SECONDS = 64, 30
local TX_RETRY_LIMIT, TX_RETRY_LIFETIME = 6, 30
local TX_STALL_TIMEOUT, TX_FAIR_PROBE_INTERVAL = 120, 15

MarketSync.SYNC_PROTOCOL_MIN = SYNC_PROTOCOL_MIN
MarketSync.SYNC_PROTOCOL_REVISION = SYNC_PROTOCOL_REVISION
MarketSync.SyncVersionBlocked = MarketSync.SyncVersionBlocked or false

-- ================================================================
-- BASE-36 ENCODING / DECODING
-- Compresses numeric payloads by ~30% (e.g. "50000" -> "11cg")
-- Lua's tonumber(str, 36) handles decode natively.
-- ================================================================
local ToBase36 = MarketSync.ToBase36
local FromBase36 = MarketSync.FromBase36

local function ScanDayOffsetToBucket(scanDay, bucketOffset)
    return ((tonumber(scanDay) or 0) * 48) + (tonumber(bucketOffset) or 0)
end

local function BucketToScanDay(bucket)
    return math.floor((tonumber(bucket) or 0) / 48)
end

MarketSync.myRealm = nil
local myLatestScanDay = 0
local myRecentItemCount = 0
local myLatestNeutralScanDay = 0
local myRecentNeutralItemCount = 0
local pullInProgress = false
local broadcastInProgress = false
local pullRequestPending = false
local pullRequestPendingTimer = nil
local pullElectionPending = false
local pullElectionGeneration = 0
local pullContentionPending = false
local pullContentionGeneration = 0
local pullContentionCandidates = {}
local lastAdvertisementAt = 0
local lastNeutralAdvertisementAt = 0
local MIN_ADV_INTERVAL_SECONDS = 15
local pendingAdvertisements = {}
local advertisementRetries = {}

local function RetryAdvertisement(scope, delay)
    pendingAdvertisements[scope] = true
    if advertisementRetries[scope] then return end
    advertisementRetries[scope] = true
    C_Timer.After(delay, function()
        advertisementRetries[scope] = nil
        if not pendingAdvertisements[scope] then return end
        if scope == "N" then MarketSync.SendNeutralAdvertisement()
        else MarketSync.SendAdvertisement() end
    end)
end

function MarketSync.ResumePendingAdvertisements()
    for scope in pairs(pendingAdvertisements) do RetryAdvertisement(scope, 0.1) end
end
local PULL_REQUEST_TIMEOUT_SECONDS = 25
local ScheduleDeferredADVProcessing

-- Every client tracks the same guild-wide lane from PULL -> BEGIN -> END.  This
-- prevents a neutral and main dump (or two main dumps) from running together.
local guildLane = {
    phase = "idle",
    scope = nil,
    source = nil,
    revision = 0,
    sessionId = nil,
    timer = nil,
}

local controlQueue = {}
local outboundTransfer = nil
local txWheelPosition = 0
local txBudgetTokens = MAX_WIRE_BYTES * 2
local txBudgetUpdatedAt = GetTime()
local sessionSerial = 0
local peerBaselineCensus = { M = {}, N = {} }

MarketSync.TxCount = 0
MarketSync.RxCount = 0
MarketSync.RxChunks = 0
MarketSync.RxRecordsTotal = 0
MarketSync.RxBytes = 0
MarketSync.RxFrames = 0
MarketSync.RxBytesRate = 0
MarketSync.RxFramesRate = 0
MarketSync.AddonTxBytes = {}
MarketSync.AddonTxAPI = {}
MarketSync.TxBytes = 0
MarketSync.TxAPICalls = 0
MarketSync.AddonTxTransports = {}
MarketSync.SyncQueueStats = { expired = 0, dropped = 0, retries = 0, aborted = 0 }

-- Global hook to intercept all addons' transmission
hooksecurefunc(C_ChatInfo, "SendAddonMessage", function(prefix, text, chatType, target)
    local bytes = text and #text or 0
    MarketSync.TxBytes = (MarketSync.TxBytes or 0) + bytes
    MarketSync.TxAPICalls = (MarketSync.TxAPICalls or 0) + 1
    
    -- Accumulate bytes and API calls per-prefix (per-addon)
    if prefix then
        MarketSync.AddonTxBytes[prefix] = (MarketSync.AddonTxBytes[prefix] or 0) + bytes
        MarketSync.AddonTxAPI[prefix] = (MarketSync.AddonTxAPI[prefix] or 0) + 1
        local transports = MarketSync.AddonTxTransports[prefix] or {}
        MarketSync.AddonTxTransports[prefix] = transports
        local kind = chatType or "UNKNOWN"
        local row = transports[kind] or { bytes = 0, api = 0 }
        transports[kind] = row
        row.bytes = row.bytes + bytes; row.api = row.api + 1
    end
end)

local function SendAddonMessage(prefix, text, chatType, target)
    -- TxBytes/TxAPICalls are counted by the hooksecurefunc above, which also counts
    -- refused sends. Accepted vs refused counts are in MarketSync.SyncSendStats.
    return MarketSync.SendAddonMessageChecked(prefix, text, chatType, target)
end

local function SetTransientBlockedState(reason)
    if not MarketSync.UpdateSwarmUI then return end
    local player = UnitName("player")
    if not player then return end
    MarketSync.UpdateSwarmUI(player, "Blocked (Busy: " .. tostring(reason or "sync") .. ")")
    C_Timer.After(2, function()
        if not MarketSync.UpdateSwarmUI then return end
        MarketSync.UpdateSwarmUI(player, nil)
    end)
end

local function GetLocalAddonVersion()
    return MarketSync.GetAddOnMetadata(MarketSync.ADDON_NAME, "Version") or "0.0.0"
end

function MarketSync.IsPrereleaseVersion(version)
    local raw = tostring(version or ""):match("^%s*(.-)%s*$")
    if raw == "" then return true end
    local lower = string.lower(raw)
    if lower:find("-", 1, true) then return true end
    if lower:find("beta", 1, true) or lower:find("alpha", 1, true)
        or lower:find("rc", 1, true) or lower:find("dev", 1, true)
        or lower:find("pre", 1, true) or lower:find("test", 1, true) then
        return true
    end
    return not raw:match("^%d+%.%d+%.%d+$")
end

local function ParseVersionParts(version)
    local raw = tostring(version or ""):match("^%s*(.-)%s*$")
    local major, minor, patch = raw:match("^(%d+)%.(%d+)%.?(%d*)")
    local isPre = MarketSync.IsPrereleaseVersion(raw)
    local preRank, preNum = 4, 0
    if isPre then
        local lower = string.lower(raw)
        if lower:find("rc", 1, true) then
            preRank = 3
            preNum = tonumber(lower:match("rc%.?(%d+)")) or 0
        elseif lower:find("beta", 1, true) then
            preRank = 2
            preNum = tonumber(lower:match("beta%.?(%d+)")) or 0
        elseif lower:find("alpha", 1, true) then
            preRank = 1
            preNum = tonumber(lower:match("alpha%.?(%d+)")) or 0
        else
            preRank = 0
            preNum = tonumber(lower:match("%-(%d+)$")) or 0
        end
    end
    return tonumber(major) or 0, tonumber(minor) or 0, tonumber(patch) or 0, preRank, preNum
end

local function CompareVersions(v1, v2)
    local a1, a2, a3, ap, an = ParseVersionParts(v1)
    local b1, b2, b3, bp, bn = ParseVersionParts(v2)
    if a1 ~= b1 then return a1 > b1 and 1 or -1 end
    if a2 ~= b2 then return a2 > b2 and 1 or -1 end
    if a3 ~= b3 then return a3 > b3 and 1 or -1 end
    if ap ~= bp then return ap > bp and 1 or -1 end
    if an ~= bn then return an > bn and 1 or -1 end
    return 0
end
MarketSync.CompareAddonVersions = CompareVersions

function MarketSync.IsPlausibleStableVersion(candidate, localVersion)
    if MarketSync.IsPrereleaseVersion(candidate) then return false end
    local maj, min, pat = tostring(candidate or ""):match("^(%d+)%.(%d+)%.(%d+)$")
    maj, min, pat = tonumber(maj), tonumber(min), tonumber(pat)
    if not maj or not min or not pat then return false end
    if maj > 99 or min > 99 or pat > 999 then return false end
    local localMaj = ParseVersionParts(localVersion or GetLocalAddonVersion())
    if maj > localMaj + 1 then return false end
    return true
end

function MarketSync.ShouldNotifyAddonUpdate(candidateVersion, localVersion)
    local target = localVersion or GetLocalAddonVersion()
    if not MarketSync.IsPlausibleStableVersion(candidateVersion, target) then
        return false
    end
    return CompareVersions(candidateVersion, target) > 0
end

-- The character's realm, used only for name/realm identity handling. It must
-- not fall back to the Forever ruleset: a ruleset is a market, not a realm
-- suffix, and adding it here would change this client's own sync identity.
local RULESET_MARKETS = { pvp = true, normal = true, roleplay = true, roleplaypvp = true, hardcore = true }
local function GetLocalRealmName()
    local realm = MarketSync.myRealm
    -- myRealm holds the ruleset when Forever exposes no realm name; skip that.
    if RULESET_MARKETS[realm] then realm = nil end
    realm = realm
        or (type(GetNormalizedRealmName) == "function" and GetNormalizedRealmName())
        or (type(GetRealmName) == "function" and GetRealmName())
    if MarketSync.IsSafeString and not MarketSync.IsSafeString(realm) then realm = nil end
    if realm == "" then realm = nil end
    return realm
end

local function IsKnownLocalRealm(candidate)
    local realm = tostring(candidate or "")
    local localRealm = tostring(GetLocalRealmName() or "")
    if realm == "" or localRealm == "" then return false end
    if string.lower(realm) == string.lower(localRealm) then return true end
    return MarketSync.IsSameSyncRealm and MarketSync.IsSameSyncRealm(realm, localRealm) or false
end

local function FoldCharacterName(value)
    return string.lower(tostring(value or "")):gsub("[%s%-]+", "")
end

function MarketSync.StripKnownRealmSuffix(identity)
    if MarketSync.IsSafeString and not MarketSync.IsSafeString(identity) then
        return "", nil
    end
    local raw = tostring(identity or "")
    local base, suffix = raw:match("^(.+)%-([^%-]+)$")
    if base and suffix then
        if IsKnownLocalRealm(suffix) then
            return base, suffix
        end
        -- Support hyphenated realm shards 0-100 (e.g. "Player-English-52")
        if suffix:match("^%d+$") then
            local innerBase, innerRealm = base:match("^(.+)%-([^%-]+)$")
            if innerBase and innerRealm then
                local candidateRealm = innerRealm .. "-" .. suffix
                if IsKnownLocalRealm(candidateRealm) or IsKnownLocalRealm(innerRealm) then
                    return innerBase, candidateRealm
                end
            end
        end
    end
    return raw, nil
end

function MarketSync.GetLocalPlayerDisplayName()
    if MarketSync.GetClientFlavor and MarketSync.GetClientFlavor() == "forever" and MarketSync.GetPlayerScanName then
        return MarketSync.GetPlayerScanName() or "Unknown"
    end
    local unitName, unitSecond = nil, nil
    if type(UnitName) == "function" then
        unitName, unitSecond = UnitName("player")
    end
    if type(UnitFullName) == "function" then
        local fullFirst, fullSecond = UnitFullName("player")
        if fullFirst and fullFirst ~= "" then
            unitName = fullFirst
            if fullSecond and fullSecond ~= "" then
                unitSecond = fullSecond
            end
        end
    end
    local baseName = tostring(unitName or "Unknown")
    if unitSecond and unitSecond ~= "" then
        local localRealm = GetLocalRealmName()
        -- On Forever (16001), UnitFullName/UnitName second return can be the character's surname
        -- rather than the realm name. Combine First + Last with a space, never a hyphen.
        if localRealm and localRealm ~= "" and not IsKnownLocalRealm(unitSecond) then
            local foldedBase = FoldCharacterName(baseName)
            local foldedSecond = FoldCharacterName(unitSecond)
            if foldedSecond ~= "" and not foldedBase:find(foldedSecond, 1, true) then
                return baseName .. " " .. tostring(unitSecond)
            end
        end
    end
    return baseName
end

local function NormalizeIdentity(value)
    if MarketSync.IsSafeString and not MarketSync.IsSafeString(value) then return "" end
    local raw = tostring(value or "")
    if raw == "" then return "" end
    local stripped, realmSuffix = MarketSync.StripKnownRealmSuffix(raw)
    if realmSuffix then
        return FoldCharacterName(stripped) .. "-" .. string.lower(tostring(MarketSync.NormalizeSyncRealm and MarketSync.NormalizeSyncRealm(realmSuffix) or realmSuffix))
    end
    local base, unknownRealm = raw:match("^(.+)%-([^%-]+)$")
    if base and unknownRealm then
        local localDisplayFolded = FoldCharacterName(MarketSync.GetLocalPlayerDisplayName())
        if localDisplayFolded ~= "" and FoldCharacterName(raw) == localDisplayFolded then
            return localDisplayFolded
        end
        local normUnknown = MarketSync.NormalizeSyncRealm and MarketSync.NormalizeSyncRealm(unknownRealm) or unknownRealm
        return FoldCharacterName(base) .. "-" .. string.lower(tostring(normUnknown)):gsub("[%s%-_#]+", "")
    end
    return FoldCharacterName(raw)
end

function MarketSync.NoteSyncPeerBaseline(scope, identity, revision, protocol)
    local census = peerBaselineCensus[scope]
    local key = NormalizeIdentity(identity)
    local numericRevision = tonumber(revision)
    if not census or key == "" or not numericRevision or numericRevision < 0 then return false end
    local numericProtocol = tonumber(protocol)
    census[key] = {
        revision = math.floor(numericRevision),
        protocol = numericProtocol and math.floor(numericProtocol) or nil,
        seenAt = time(),
    }
    return true
end

function MarketSync.ForgetSyncPeerBaseline(scope, identity)
    local census = peerBaselineCensus[scope]
    local key = NormalizeIdentity(identity)
    if not census or key == "" then return false end
    census[key] = nil
    return true
end

local function GetMinimumRecentPeerBaseline(scope, requestedRevision)
    local census = peerBaselineCensus[scope]
    local minimum = math.max(0, math.floor(tonumber(requestedRevision) or 0))
    if not census or minimum == 0 then return minimum end

    local now = type(time) == "function" and time() or 0
    for identity, entry in pairs(census) do
        if type(entry) ~= "table" or (now - (tonumber(entry.seenAt) or 0)) > PEER_BASELINE_TTL_SECONDS then
            census[identity] = nil
        else
            local revision = tonumber(entry.revision)
            -- Ignore revision-0 peers (fresh logins or DataPack-only clients) when
            -- widening an incremental pull so they do not force a full 7-day dump
            -- on every small guild update; they can request a bootstrap when idle.
            if revision and revision > 0 and revision < minimum then
                minimum = math.floor(revision)
            end
        end
    end
    return minimum
end

function MarketSync.GetLocalSyncIdentity()
    local displayName = MarketSync.GetLocalPlayerDisplayName()
    if MarketSync.GetClientFlavor and MarketSync.GetClientFlavor() == "forever" then
        local realm = GetLocalRealmName()
        if realm and realm ~= "" then return displayName .. "-" .. realm end
        return displayName
    end
    if type(UnitFullName) == "function" then
        local name, realm = UnitFullName("player")
        if name and name ~= "" then
            local localRealm = GetLocalRealmName()
            if realm and realm ~= "" then
                if not localRealm or localRealm == "" or IsKnownLocalRealm(realm) then
                    return displayName .. "-" .. tostring(realm)
                elseif localRealm and localRealm ~= "" then
                    return displayName .. "-" .. tostring(localRealm)
                end
            end
            return displayName
        end
    end
    return displayName
end

function MarketSync.IsLocalSyncIdentity(identity)
    local raw = tostring(identity or "")
    if raw == "" then return false end
    local wanted = NormalizeIdentity(raw)
    if wanted == "" then return false end
    local full = NormalizeIdentity(MarketSync.GetLocalSyncIdentity())
    if wanted == full then return true end

    local stripped = MarketSync.StripKnownRealmSuffix(raw)
    local wantedFolded = FoldCharacterName(stripped)
    local displayFolded = FoldCharacterName(MarketSync.GetLocalPlayerDisplayName())
    local shortFolded = FoldCharacterName(type(UnitName) == "function" and UnitName("player") or "")
    if displayFolded ~= "" and wantedFolded == displayFolded then
        return true
    end
    if not tostring(stripped):find("-", 1, true) and shortFolded ~= "" and wantedFolded == shortFolded then
        return true
    end
    return false
end

local function GetNegotiatedProtocol(scope, requestedProtocol)
    local target = tonumber(requestedProtocol) or SYNC_PROTOCOL_REVISION
    if target < SYNC_PROTOCOL_MIN then return SYNC_PROTOCOL_MIN end
    if target > SYNC_PROTOCOL_REVISION then target = SYNC_PROTOCOL_REVISION end
    local census = peerBaselineCensus[scope]
    if census then
        local now = type(time) == "function" and time() or 0
        for identity, entry in pairs(census) do
            if type(entry) ~= "table" or (now - (tonumber(entry.seenAt) or 0)) > PEER_BASELINE_TTL_SECONDS then
                census[identity] = nil
            elseif entry.protocol and entry.protocol >= SYNC_PROTOCOL_MIN and entry.protocol < target then
                target = entry.protocol
            end
        end
    end
    return target
end

function MarketSync.IsPeerDataCompatible(addonVersion, protocolRevision)
    local protocol = tonumber(protocolRevision) or 0
    -- Release versions are informational. Wire compatibility is controlled by
    -- the independently versioned protocol; Protocol 3 interoperates with 2.
    return protocol >= SYNC_PROTOCOL_MIN and protocol <= SYNC_PROTOCOL_REVISION
end

function MarketSync.NotePeerSyncVersion(addonVersion, protocolRevision, senderName)
    local localVersion = GetLocalAddonVersion()
    local protocol = tonumber(protocolRevision) or 0
    local versionCmp = CompareVersions(addonVersion, localVersion)
    local peerIsNewer = protocol > SYNC_PROTOCOL_REVISION

    if peerIsNewer and not MarketSync.SyncVersionBlocked then
        MarketSync.SyncVersionBlocked = true
        MarketSync.NewerSyncVersion = tostring(addonVersion or "unknown")
        print(string.format(
            "|cFFFF0000[MarketSync]|r Market-data sync is disabled (control messages only) because %s is running newer/incompatible sync code (v%s, protocol %d). Please update MarketSync.",
            tostring(senderName or "a guild member"), tostring(addonVersion or "unknown"), protocol))
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent(string.format(
                "|cffff0000[Version Gate]|r Data send/receive disabled locally; peer=%s v%s protocol=%d, local=v%s protocol=%d.",
                tostring(senderName or "Unknown"), tostring(addonVersion or "unknown"), protocol,
                localVersion, SYNC_PROTOCOL_REVISION))
        end
    end


    if MarketSync.ShouldNotifyAddonUpdate(addonVersion, localVersion)
        and protocol == SYNC_PROTOCOL_REVISION then
        MarketSync.NotifyStableUpdateAvailable(addonVersion, senderName, "GUILD")
    end

    return MarketSync.IsPeerDataCompatible(addonVersion, protocolRevision), versionCmp
end

-- ================================================================
-- UPDATE NOTIFICATION BACKEND CHANNEL (MSyncVer)
-- Broadcasts each client's version across GUILD / PARTY / RAID /
-- INSTANCE_CHAT so outdated users learn about new stable releases.
-- Beta/RC prerelease versions are still advertised for visibility,
-- but receivers NEVER trigger update notifications for prereleases.
-- ================================================================
local VERSION_PREFIX = MarketSync.VERSION_PREFIX or "MSyncVer"
local VERSION_PING_COOLDOWN_SECONDS = 180
local lastVersionPingByChannel = {}
local relayedVersionVotes = {}
MarketSync.PeerVersions = MarketSync.PeerVersions or {}

local function GetLatestKnownStableRelease()
    local localVer = GetLocalAddonVersion()
    local best = (not MarketSync.IsPrereleaseVersion(localVer)) and localVer or nil
    local stored = MarketSyncDB and MarketSyncDB.LatestKnownReleaseVersion
    if stored and MarketSync.IsPlausibleStableVersion(stored, localVer) then
        if not best or CompareVersions(stored, best) > 0 then
            best = stored
        end
    end
    return best
end

function MarketSync.NotifyStableUpdateAvailable(stableVersion, senderName, channel)
    local localVersion = GetLocalAddonVersion()
    if not MarketSync.ShouldNotifyAddonUpdate(stableVersion, localVersion) then
        return false
    end
    local verStr = tostring(stableVersion)
    if MarketSyncDB then
        local prev = MarketSyncDB.LatestKnownReleaseVersion
        if not prev or not MarketSync.IsPlausibleStableVersion(prev, localVersion)
            or CompareVersions(verStr, prev) > 0 then
            MarketSyncDB.LatestKnownReleaseVersion = verStr
        end
    end
    if MarketSync.NewerAddonVersionSeen == verStr or MarketSync.UpdateAvailableVersion == verStr then
        return false
    end
    MarketSync.NewerAddonVersionSeen = verStr
    MarketSync.UpdateAvailableVersion = verStr
    print(string.format(
        "|cFFFFD100[MarketSync]|r A new MarketSync release (|cFF00FF00v%s|r) is available (you have v%s). Please update via CurseForge or GitHub.",
        verStr, tostring(localVersion)))
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "|cff00ff00[Update]|r Newer stable release v%s detected via %s (%s). Local: v%s.",
            verStr, tostring(channel or "MSyncVer"), tostring(senderName or "peer"), tostring(localVersion)))
    end
    return true
end

function MarketSync.HandleVersionChannelMessage(msg, channel, senderName, senderIdentity)
    if type(msg) ~= "string" or msg == "" then return false end
    local msgType, peerVersion, peerProtocol, relayedStable = strsplit(";", msg)
    if msgType ~= "VER" or not peerVersion or peerVersion == "" then
        return false
    end

    local peerKey = tostring(senderIdentity or senderName or "Unknown")
    MarketSync.PeerVersions[peerKey] = peerVersion
    local localVersion = GetLocalAddonVersion()

    -- 1. Direct stable release advertised by a peer running that release
    if MarketSync.ShouldNotifyAddonUpdate(peerVersion, localVersion) then
        MarketSync.NotifyStableUpdateAvailable(peerVersion, senderName, channel)
    elseif MarketSync.IsPrereleaseVersion(peerVersion) and MarketSync.Debug then
        MarketSync.Debug(string.format("Version channel: ignoring prerelease v%s from %s (%s)",
            tostring(peerVersion), tostring(senderName or "peer"), tostring(channel or "")))
    end

    -- 2. Viral gossip relay: require 2 distinct senders to confirm a relayed stable version
    if relayedStable and relayedStable ~= "" and relayedStable ~= peerVersion
        and MarketSync.ShouldNotifyAddonUpdate(relayedStable, localVersion) then
        local votes = relayedVersionVotes[relayedStable]
        if not votes then
            votes = {}
            relayedVersionVotes[relayedStable] = votes
        end
        votes[peerKey] = true
        local count = 0
        for _ in pairs(votes) do count = count + 1 end
        if count >= 2 then
            MarketSync.NotifyStableUpdateAvailable(relayedStable, senderName, tostring(channel or "MSyncVer") .. " relay")
        end
    end

    return true
end

function MarketSync.BroadcastVersionPing(targetChannel, force)
    local now = (type(GetTime) == "function" and GetTime()) or 0
    local channels = {}
    if targetChannel then
        channels[1] = targetChannel
    else
        if type(IsInGuild) == "function" and IsInGuild() then
            channels[#channels + 1] = "GUILD"
        end
        local inInstanceGroup = type(IsInGroup) == "function" and LE_PARTY_CATEGORY_INSTANCE
            and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
        if inInstanceGroup then
            channels[#channels + 1] = "INSTANCE_CHAT"
        elseif type(IsInRaid) == "function" and IsInRaid() then
            channels[#channels + 1] = "RAID"
        elseif type(IsInGroup) == "function" and IsInGroup() then
            channels[#channels + 1] = "PARTY"
        end
    end
    if #channels == 0 then return 0 end

    local localVersion = GetLocalAddonVersion()
    local knownStable = GetLatestKnownStableRelease() or ""
    local payload = string.format("VER;%s;%d;%s", localVersion, SYNC_PROTOCOL_REVISION, knownStable)
    local sent = 0
    for _, ch in ipairs(channels) do
        local lastAt = lastVersionPingByChannel[ch]
        if force or not lastAt or (now - lastAt) >= VERSION_PING_COOLDOWN_SECONDS then
            local ok = SendAddonMessage(VERSION_PREFIX, payload, ch)
            if ok ~= false then
                lastVersionPingByChannel[ch] = now
                sent = sent + 1
            end
        end
    end
    return sent
end

function MarketSync.CanParticipateInData(scope)
    if MarketSync.SyncVersionBlocked then return false end
    if not MarketSyncDB then return true end
    if scope == "N" then
        return MarketSyncDB.EnableNeutralSync ~= false
    end
    return MarketSyncDB.PassiveSync ~= false
end

local function QueueControlMessage(payload, dedupeKey, priority, prefix)
    if not payload or payload == "" then return end
    if #payload > MAX_WIRE_BYTES then
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent(string.format(
                "|cffff0000[Sync Error]|r Dropped oversized control frame (%d/%d bytes).",
                #payload, MAX_WIRE_BYTES))
        end
        return
    end
    if dedupeKey then
        for index = #controlQueue, 1, -1 do
            if controlQueue[index].key == dedupeKey then
                local entry = controlQueue[index]
                if entry.payload ~= payload then
                    entry.attempts, entry.retryAt, entry.firstAttemptAt = nil, nil, nil
                    entry.createdAt = GetTime()
                end
                entry.payload = payload
                entry.expiresAt = GetTime() + (entry.pullScope and PULL_REQUEST_TIMEOUT_SECONDS - 2 or CONTROL_TTL_SECONDS)
                return true, entry
            end
        end
    end
    if #controlQueue >= CONTROL_QUEUE_LIMIT then
        -- Reserve room for session controls by evicting the oldest ordinary
        -- advertisement first. Never let urgent traffic create an unbounded queue.
        local evict
        if priority then for index, queued in ipairs(controlQueue) do if not queued.priority then evict = index; break end end end
        if evict then table.remove(controlQueue, evict)
        else MarketSync.SyncQueueStats.dropped = MarketSync.SyncQueueStats.dropped + 1; return false end
        MarketSync.SyncQueueStats.dropped = MarketSync.SyncQueueStats.dropped + 1
    end
    local entry = { payload = payload, key = dedupeKey, priority = priority, prefix = prefix or PREFIX,
        createdAt = GetTime(), expiresAt = GetTime() + CONTROL_TTL_SECONDS }
    if payload:match("^PULL;") or payload:match("^NPULL;") then
        entry.pullScope = payload:match("^NPULL;") and "N" or "M"
        entry.expiresAt = GetTime() + PULL_REQUEST_TIMEOUT_SECONDS - 2
    end
    if priority then
        table.insert(controlQueue, 1, entry)
    else
        table.insert(controlQueue, entry)
    end
    return true, entry
end

MarketSync.QueueSyncControl = QueueControlMessage

local function CancelPullElection()
    pullElectionGeneration = pullElectionGeneration + 1
    pullElectionPending = false
end

local function CancelPullContention()
    pullContentionGeneration = pullContentionGeneration + 1
    pullContentionPending = false
    pullContentionCandidates = {}
end

local function ResetGuildLane(reason)
    if guildLane.timer then
        guildLane.timer:Cancel()
        guildLane.timer = nil
    end
    local prevSource = guildLane.source
    local prevRequester = guildLane.requester
    guildLane.phase = "idle"
    guildLane.scope = nil
    guildLane.source = nil
    guildLane.requester = nil
    guildLane.revision = 0
    guildLane.sessionId = nil
    pullInProgress = false
    pullRequestPending = false
    MarketSync.RxChunks = 0
    CancelPullElection()
    CancelPullContention()
    if pullRequestPendingTimer then
        pullRequestPendingTimer:Cancel()
        pullRequestPendingTimer = nil
    end
    if reason then Debug("Guild transfer lane reopened: " .. tostring(reason)) end
    if MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(MarketSync.GetLocalPlayerDisplayName and MarketSync.GetLocalPlayerDisplayName() or UnitName("player"), nil)
        if prevSource and prevSource ~= "" then MarketSync.UpdateSwarmUI(prevSource, nil) end
        if prevRequester and prevRequester ~= "" then MarketSync.UpdateSwarmUI(prevRequester, nil) end
    end
    if MarketSync.ClearTransientSwarmStates then
        MarketSync.ClearTransientSwarmStates()
    end
    ScheduleDeferredADVProcessing()
end

local function ArmGuildLaneTimeout(expectedPhase)
    if guildLane.timer then guildLane.timer:Cancel() end
    guildLane.timer = C_Timer.NewTimer(GUILD_LANE_TIMEOUT_SECONDS, function()
        guildLane.timer = nil
        if guildLane.phase ~= expectedPhase then return end
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent(string.format(
                "|cffff8800[Sync Timeout]|r %s session timed out; incomplete data was discarded and no retry was requested.",
                tostring(guildLane.scope == "N" and "Neutral" or "Main")))
        end
        if MarketSync.DiscardInboundSyncSession then
            MarketSync.DiscardInboundSyncSession(guildLane.scope, guildLane.sessionId, "timeout")
        end
        outboundTransfer = nil
        ResetGuildLane("timeout")
    end)
end

-- Global busy check so other modules can defer new sync work until active
-- send/receive sessions are fully finished.
function MarketSync.IsSyncBusy()
    return guildLane.phase ~= "idle"
        or pullInProgress
        or broadcastInProgress
        or pullRequestPending
        or pullElectionPending
        or pullContentionPending
        or outboundTransfer ~= nil
        or ((MarketSync.RxCount or 0) > 0)
end

function MarketSync.GetSyncTaskStatus()
    local receiving = guildLane.phase == "receiving"
    local queuedControlBytes = 0
    local oldestControlAge = 0
    for _, entry in ipairs(controlQueue) do
        queuedControlBytes = queuedControlBytes + #(entry.payload or "")
        oldestControlAge = math.max(oldestControlAge, GetTime() - entry.createdAt)
    end
    return {
        busy = MarketSync.IsSyncBusy(),
        phase = guildLane.phase or "idle",
        scope = guildLane.scope == "N" and "neutral" or (guildLane.scope == "M" and "main" or "none"),
        source = guildLane.source or "none",
        outbound = outboundTransfer ~= nil,
        inbound = receiving,
        throttled = outboundTransfer and outboundTransfer.throttled == true or false,
        controlQueued = #controlQueue,
        queuedControlBytes = queuedControlBytes,
        frozenEntryCount = outboundTransfer and outboundTransfer.frozenEntryCount or 0,
        pendingFrameBytes = outboundTransfer and #(outboundTransfer.pendingPayload or "") or 0,
        waitReason = outboundTransfer and outboundTransfer.waitReason or (#controlQueue > 0 and guildLane.lastWaitReason) or "none",
        frameAttempts = outboundTransfer and outboundTransfer.attempts or 0,
        retryIn = outboundTransfer and math.max(0, (outboundTransfer.retryAt or 0) - GetTime()) or 0,
        stalledFor = outboundTransfer and math.max(0, GetTime() - outboundTransfer.lastProgressAt) or 0,
        oldestControlAge = oldestControlAge,
        queueStats = MarketSync.SyncQueueStats,
        sendStats = MarketSync.SyncSendStats,
        lastFailure = MarketSync.LastSyncFailure,
        receivedItems = tonumber(MarketSync.RxCount) or 0,
        receivedChunks = tonumber(MarketSync.RxChunks) or 0,
        rxBytesRate = tonumber(MarketSync.RxBytesRate) or 0,
        rxFramesRate = tonumber(MarketSync.RxFramesRate) or 0,
        sentItems = tonumber(MarketSync.TxCount) or 0,
    }
end

function MarketSync.SetPullRequestPending(isPending)
    local pending = isPending and true or false

    if pullRequestPendingTimer then
        pullRequestPendingTimer:Cancel()
        pullRequestPendingTimer = nil
    end

    pullRequestPending = pending
    if not pending then
        return
    end

    pullRequestPendingTimer = C_Timer.NewTimer(PULL_REQUEST_TIMEOUT_SECONDS, function()
        pullRequestPendingTimer = nil
        if not pullRequestPending then return end
        pullRequestPending = false
        Debug("PULL request timed out waiting for first data chunk")
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent(string.format("|cffff8800[Pull Timeout]|r No data received after %ds; sync window reopened.", PULL_REQUEST_TIMEOUT_SECONDS))
        end
        if MarketSync.UpdateSwarmUI then
            MarketSync.UpdateSwarmUI(UnitName("player"), nil)
        end
        if guildLane.phase == "requested" then
            ResetGuildLane("request timeout")
        else
            ScheduleDeferredADVProcessing()
        end
    end)
end

local function IsPullCandidateBetter(left, right)
    if not right then return true end
    if left.scope ~= right.scope then
        -- Main is the high-priority logical flow. Neutral can use the lane only
        -- when no main candidate is contending for the same idle window.
        return left.scope == "M"
    end
    if left.revision ~= right.revision then return left.revision > right.revision end
    if left.scanTime ~= right.scanTime then return left.scanTime > right.scanTime end

    local leftSource = NormalizeIdentity(left.sourceIdentity)
    local rightSource = NormalizeIdentity(right.sourceIdentity)
    if leftSource ~= rightSource then return leftSource < rightSource end
    if left.sinceRevision ~= right.sinceRevision then
        -- When the exact same source was requested more than once, serve the
        -- oldest requested baseline so every recent listener can apply it.
        return left.sinceRevision < right.sinceRevision
    end
    return NormalizeIdentity(left.requesterIdentity) < NormalizeIdentity(right.requesterIdentity)
end

local function FinalizePullContention(generation)
    if generation ~= pullContentionGeneration or not pullContentionPending then return end

    local winner = nil
    for _, candidate in pairs(pullContentionCandidates) do
        if IsPullCandidateBetter(candidate, winner) then winner = candidate end
    end
    if MarketSync.UpdateSwarmUI then
        for _, candidate in pairs(pullContentionCandidates) do
            if candidate ~= winner and candidate.requesterIdentity and candidate.requesterIdentity ~= "" then
                MarketSync.UpdateSwarmUI(candidate.requesterIdentity, nil)
            end
        end
    end
    pullContentionPending = false
    pullContentionCandidates = {}
    if not winner or guildLane.phase ~= "contending" then return end

    guildLane.phase = "requested"
    guildLane.scope = winner.scope
    guildLane.source = winner.sourceIdentity
    guildLane.requester = winner.requesterIdentity
    guildLane.revision = winner.revision
    guildLane.sessionId = nil
    pullRequestPending = true
    ArmGuildLaneTimeout("requested")

    if MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(winner.requesterIdentity or (MarketSync.GetLocalPlayerDisplayName and MarketSync.GetLocalPlayerDisplayName()) or UnitName("player"),
            winner.scope == "N" and "Awaiting Neutral Data" or "Awaiting Data")
    end
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "|cff00ffff[Lane Election]|r %s source %s won the %.1fs PULL contention window (revision %d).",
            winner.scope == "N" and "Neutral" or "Main", tostring(winner.sourceIdentity),
            PULL_CONTENTION_SECONDS, winner.revision))
    end

    if MarketSync.IsLocalSyncIdentity(winner.sourceIdentity)
        and MarketSync.CanParticipateInData(winner.scope) then
        -- Let slower listeners close the same contention window and enter the
        -- requested phase before BEGIN. This prevents an elected source from
        -- looking like an early/non-elected preemption on those clients.
        C_Timer.After(PULL_SOURCE_START_GRACE_SECONDS, function()
            if guildLane.phase ~= "requested" or guildLane.scope ~= winner.scope
                or NormalizeIdentity(guildLane.source) ~= NormalizeIdentity(winner.sourceIdentity) then
                return
            end
            local callOK, started = pcall(MarketSync.StartDirectedBroadcast, winner.scope,
                winner.sinceRevision, winner.revision, winner.scanTime,
                winner.sourceIdentity, winner.requesterIdentity, winner.protocol)
            if not callOK and MarketSync.LogNetworkEvent then
                MarketSync.LogNetworkEvent("|cffff0000[Sync Error]|r Elected source failed before BEGIN: "
                    .. tostring(started))
            end
            if (not callOK or not started) and guildLane.phase == "requested" then
                -- Validation/freeze failures must not strand the elected source
                -- in a busy state. Peers retain their bounded request timeout.
                ResetGuildLane("elected source could not start")
            end
        end)
    elseif MarketSync.IsLocalSyncIdentity(winner.sourceIdentity) then
        ResetGuildLane("elected source no longer participates")
    end
end

function MarketSync.ObserveGuildPull(scope, sourceIdentity, revision, requesterIdentity,
                                     sinceRevision, advertisedScanTime, protocol)
    if scope ~= "M" and scope ~= "N" then return false end
    if not sourceIdentity or sourceIdentity == "" then return false end
    if guildLane.phase == "sending" or guildLane.phase == "receiving" then
        return false
    end
    if guildLane.phase == "requested" then
        return false
    end

    CancelPullElection()
    local candidate = {
        scope = scope,
        sourceIdentity = tostring(sourceIdentity),
        requesterIdentity = tostring(requesterIdentity or ""),
        revision = math.max(0, math.floor(tonumber(revision) or 0)),
        scanTime = math.max(0, math.floor(tonumber(advertisedScanTime) or 0)),
        sinceRevision = math.max(0, math.floor(tonumber(sinceRevision) or 0)),
        protocol = tonumber(protocol) or SYNC_PROTOCOL_MIN,
    }
    local candidateKey = table.concat({ scope, NormalizeIdentity(sourceIdentity),
        NormalizeIdentity(requesterIdentity) }, "|")

    if not pullContentionPending then
        pullContentionGeneration = pullContentionGeneration + 1
        local generation = pullContentionGeneration
        pullContentionPending = true
        pullContentionCandidates = {}
        guildLane.phase = "contending"
        C_Timer.After(PULL_CONTENTION_SECONDS, function()
            FinalizePullContention(generation)
        end)
    elseif guildLane.phase ~= "contending" then
        return false
    end

    local existing = pullContentionCandidates[candidateKey]
    if not existing or IsPullCandidateBetter(candidate, existing) then
        pullContentionCandidates[candidateKey] = candidate
    end
    local current = nil
    for _, queuedCandidate in pairs(pullContentionCandidates) do
        if IsPullCandidateBetter(queuedCandidate, current) then current = queuedCandidate end
    end
    guildLane.scope = current and current.scope or scope
    guildLane.source = current and current.sourceIdentity or sourceIdentity
    guildLane.revision = current and current.revision or candidate.revision
    guildLane.sessionId = nil
    pullRequestPending = true
    if MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(requesterIdentity or UnitName("player"), "Electing Sync Source")
    end
    return true
end

function MarketSync.AcceptInboundTransfer(scope, sessionId, sourceIdentity, revision)
    if scope ~= "M" and scope ~= "N" then return false end
    if not sessionId or sessionId == "" then return false end

    if guildLane.phase == "sending" then return false end
    if guildLane.phase == "receiving" then
        return guildLane.sessionId == sessionId
            and guildLane.scope == scope
            and NormalizeIdentity(guildLane.source) == NormalizeIdentity(sourceIdentity)
    end
    if guildLane.phase == "contending" then
        -- No candidate is elected until the bounded window closes. Accepting an
        -- early BEGIN here would let a losing source preempt the shared lane.
        return false
    end
    if guildLane.phase == "requested" then
        if guildLane.scope ~= scope
            or NormalizeIdentity(guildLane.source) ~= NormalizeIdentity(sourceIdentity)
            or (tonumber(revision) or 0) < (tonumber(guildLane.revision) or 0) then
            return false
        end
    elseif guildLane.phase ~= "idle" and guildLane.phase ~= "electing" then
        return false
    elseif MarketSync.LogNetworkEvent then
        -- Recovery case: a listener may join the guild channel or miss the lone
        -- PULL control frame yet still receive BEGIN. Observing an actual framed
        -- stream must cancel its unsent election so it cannot create a parallel
        -- dump. This never authorizes the listener to transmit.
        MarketSync.LogNetworkEvent(string.format(
            "|cffff8800[Lane Recovery]|r Accepted BEGIN from %s after its PULL was not observed locally.",
            tostring(sourceIdentity)))
    end

    CancelPullElection()
    CancelPullContention()
    guildLane.phase = "receiving"
    guildLane.scope = scope
    guildLane.source = sourceIdentity
    guildLane.revision = tonumber(revision) or 0
    guildLane.sessionId = sessionId
    pullRequestPending = false
    if pullRequestPendingTimer then pullRequestPendingTimer:Cancel(); pullRequestPendingTimer = nil end
    ArmGuildLaneTimeout("receiving")
    return true
end

function MarketSync.TouchInboundTransfer(scope, sessionId, sourceIdentity)
    if guildLane.phase ~= "receiving" then return false end
    if guildLane.scope ~= scope or guildLane.sessionId ~= sessionId then return false end
    if sourceIdentity and NormalizeIdentity(guildLane.source) ~= NormalizeIdentity(sourceIdentity) then return false end
    ArmGuildLaneTimeout("receiving")
    if MarketSync.TouchSwarmPeer then
        local senderFallback = scope == "N" and "Sending Neutral" or "Sending"
        local localFallback = scope == "N" and "Receiving Neutral" or "Receiving"
        if sourceIdentity and sourceIdentity ~= "" then
            MarketSync.TouchSwarmPeer(sourceIdentity, senderFallback)
        elseif guildLane.source and guildLane.source ~= "" then
            MarketSync.TouchSwarmPeer(guildLane.source, senderFallback)
        end
        local localName = MarketSync.GetLocalPlayerDisplayName and MarketSync.GetLocalPlayerDisplayName() or (type(UnitName) == "function" and UnitName("player"))
        if localName and localName ~= "" then
            MarketSync.TouchSwarmPeer(localName, localFallback)
        end
    end
    return true
end

function MarketSync.FinishGuildTransfer(scope, sessionId, reason)
    if guildLane.scope ~= scope then return false end
    if guildLane.sessionId and sessionId and guildLane.sessionId ~= sessionId then return false end
    if outboundTransfer and outboundTransfer.sessionId == sessionId then
        outboundTransfer = nil
    end
    ResetGuildLane(reason or "complete")
    return true
end

local function GetTxClock()
    return type(GetTime) == "function" and GetTime() or time()
end

local function RefillTxBudget(now)
    local elapsed = math.max(0, math.min(2, now - (txBudgetUpdatedAt or now)))
    txBudgetUpdatedAt = now
    local totalExternalBytes = math.max(0, tonumber(MarketSync.OtherTxBytesRate) or 0)
    local whisperExternalBytes = math.max(0, tonumber(MarketSync.OtherWhisperTxBytesRate) or 0)
    -- WHISPER relays (e.g., OverlordF) do not share MarketSync's GUILD channel
    -- budget, though high-rate API bursts across all transports still trigger the
    -- global API safety gate below.
    local externalBytes = math.max(0, totalExternalBytes - whisperExternalBytes)
    local externalAPI = math.max(0, tonumber(MarketSync.OtherTxAPIRate) or 0)
    local refillRate = math.max(0, TX_DATA_BUDGET_BYTES_PER_SECOND - externalBytes)
    if externalAPI >= TX_OTHER_API_PAUSE_RATE then refillRate = 0 end
    txBudgetTokens = math.min(MAX_WIRE_BYTES * 2, txBudgetTokens + (elapsed * refillRate))
    return refillRate
end

local function AbortOutboundTransfer(transfer, reason)
    local abortPayload = string.format("ABORT;%s;%s", transfer.sessionId, transfer.scope)
    QueueControlMessage(abortPayload, "ABORT:" .. transfer.sessionId, true, DATA_PREFIX)
    MarketSync.SyncQueueStats.aborted = MarketSync.SyncQueueStats.aborted + 1
    MarketSync.LastSyncFailure = { at = GetTxClock(), reason = tostring(reason) }
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent("|cffff0000[Sync Error]|r Broadcast aborted: " .. tostring(reason))
    end
    outboundTransfer = nil
    ResetGuildLane("sender error")
end

local function RetrySend(entry, now)
    entry.attempts = (entry.attempts or 0) + 1
    entry.firstAttemptAt = entry.firstAttemptAt or now
    if entry.attempts >= TX_RETRY_LIMIT or now - entry.firstAttemptAt >= TX_RETRY_LIFETIME then return false end
    entry.retryAt = now + math.min(8, 0.7 * 2 ^ (entry.attempts - 1)) + math.random() * 0.35
    MarketSync.SyncQueueStats.retries = MarketSync.SyncQueueStats.retries + 1
    return true
end

local function SendQueuedControl(now)
    for index = #controlQueue, 1, -1 do
        local entry = controlQueue[index]
        local session = entry.payload:match("^HOLD;([^;]+)")
        local stalePull = entry.pullScope and (guildLane.scope ~= entry.pullScope or guildLane.phase == "idle" or guildLane.phase == "receiving" or guildLane.phase == "sending")
        if now >= entry.expiresAt or stalePull or (session and (not outboundTransfer or session ~= outboundTransfer.sessionId)) then
            table.remove(controlQueue, index)
            MarketSync.SyncQueueStats.expired = MarketSync.SyncQueueStats.expired + 1
        end
    end
    for index, entry in ipairs(controlQueue) do
        if now >= (entry.retryAt or 0) then
            if SendAddonMessage(entry.prefix, entry.payload, "GUILD") then
                local session = entry.payload:match("^HOLD;([^;]+)")
                if session and outboundTransfer and outboundTransfer.sessionId == session then outboundTransfer.lastLeaseAt = now end
                table.remove(controlQueue, index)
                guildLane.lastWaitReason = nil
            elseif not RetrySend(entry, now) then
                table.remove(controlQueue, index)
                MarketSync.SyncQueueStats.dropped = MarketSync.SyncQueueStats.dropped + 1
                if MarketSync.LogNetworkEvent then MarketSync.LogNetworkEvent("|cffff8800[Send Refused]|r Control frame exhausted its bounded retries.") end
            else
                guildLane.lastWaitReason = "Control send refused; retry queued"
            end
            return
        end
    end
end

local function CompleteOutboundTransfer(transfer)
    local completedScope = transfer.scope
    local completedSession = transfer.sessionId
    outboundTransfer = nil
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format("|cff00ff00[Sync Complete]|r %s broadcast %s finished.",
            completedScope == "N" and "Neutral" or "Main", completedSession))
    end
    MarketSync.FinishGuildTransfer(completedScope, completedSession, "sender complete")
end

-- One transmitter ticker reserves one slot in ten for control/headroom. The
-- single active transfer borrows all other slots regardless of scope. A small
-- token budget subtracts other addons' measured traffic, pausing DATA without
-- advancing the producer. A sparse HOLD keeps an already-started receiver from
-- discarding its staging buffer during sustained external traffic pressure.
C_Timer.NewTicker(TX_TICK_SECONDS, function()
    local now = GetTxClock()
    txWheelPosition = (txWheelPosition % 10) + 1
    local isControlSlot = txWheelPosition == 10
    -- Never revive a stream after its receiver is likely to have timed out.
    -- Even a HOLD needs API acceptance to extend the sender's lease.
    if outboundTransfer then
        local t = outboundTransfer
        if t.began and now - (t.lastLeaseAt or t.lastProgressAt) >= GUILD_LANE_TIMEOUT_SECONDS - 5 then
            AbortOutboundTransfer(t, "no accepted data or HOLD before receiver lease expired"); return
        elseif not t.began and now - t.lastProgressAt >= PULL_REQUEST_TIMEOUT_SECONDS - 5 then
            AbortOutboundTransfer(t, "BEGIN could not be accepted within the request window"); return
        end
    end

    -- With no data dump active, control traffic should not wait for its reserved slot.
    if not outboundTransfer and guildLane.phase ~= "receiving" and #controlQueue > 0 then
        SendQueuedControl(now)
        return
    end

    if isControlSlot then
        if #controlQueue > 0 then
            SendQueuedControl(now)
        end
        return
    end

    local transfer = outboundTransfer
    if not transfer then return end
    if now - transfer.lastProgressAt >= TX_STALL_TIMEOUT then
        AbortOutboundTransfer(transfer, "no accepted data progress for " .. TX_STALL_TIMEOUT .. " seconds")
        return
    end
    if transfer.attempts and (now - (transfer.firstAttemptAt or now)) >= TX_RETRY_LIFETIME then
        AbortOutboundTransfer(transfer, "frame retry deadline exceeded"); return
    end
    local refillRate = RefillTxBudget(now)

    if not transfer.pendingPayload then
        local ok, payload, isFinal, records = coroutine.resume(transfer.producer)
        if not ok then
            AbortOutboundTransfer(transfer, payload)
            return
        end
        if not payload or payload == "" then
            AbortOutboundTransfer(transfer, "producer returned an empty frame")
            return
        end
        if #payload > MAX_WIRE_BYTES then
            AbortOutboundTransfer(transfer, string.format(
                "encoded frame exceeded wire limit (%d/%d)", #payload, MAX_WIRE_BYTES))
            return
        end
        transfer.pendingPayload = payload
        transfer.pendingFinal = isFinal and true or false
        transfer.pendingRecords = records or 0
    end

    local payloadBytes = #transfer.pendingPayload
    -- BEGIN is a single small frame and must establish the receiver session
    -- promptly; otherwise a source paused before BEGIN has no session id it can
    -- heartbeat and requesters may reopen the lane. All DATA/END frames budget.
    local isBeginFrame = transfer.pendingPayload:sub(1, 6) == "BEGIN;"
    local pressure = not isBeginFrame and (refillRate <= 0 or txBudgetTokens < payloadBytes)
    -- Yield to other addons normally. Under sustained byte pressure allow one
    -- small, server-checked probe per 15 seconds, only at a low API call rate.
    -- This is bounded progress, not a claim that transports have separate caps.
    local fairProbe = pressure and refillRate <= 0
        and (tonumber(MarketSync.OtherTxAPIRate) or 0) < TX_OTHER_API_PAUSE_RATE
        and now - transfer.lastProgressAt >= TX_FAIR_PROBE_INTERVAL
        and now - (transfer.lastProbeAt or 0) >= TX_FAIR_PROBE_INTERVAL
        and now >= (transfer.retryAt or 0)
    if pressure and not fairProbe or now < (transfer.retryAt or 0) then
        if transfer.began and (now - (transfer.lastProgressAt or now)) >= TX_HOLD_AFTER_SECONDS
            and (now - (transfer.lastHoldAt or 0)) >= TX_HOLD_AFTER_SECONDS then
            QueueControlMessage(string.format("HOLD;%s;%s", transfer.sessionId, transfer.scope),
                "HOLD:" .. transfer.sessionId, true)
            transfer.lastHoldAt = now
        end
        if not transfer.throttled and MarketSync.UpdateSwarmUI then
            MarketSync.UpdateSwarmUI(UnitName("player"), "Throttled")
        end
        transfer.throttled = true
        transfer.waitReason = now < (transfer.retryAt or 0) and "Client refused send; backing off" or "Waiting behind other-addon traffic"
        if not MarketSync.lastThrottleLog or (time() - MarketSync.lastThrottleLog) > 5 then
            MarketSync.lastThrottleLog = time()
            if MarketSync.LogNetworkEvent then
                MarketSync.LogNetworkEvent(string.format(
                    "|cffff8800[Throttled]|r " .. transfer.waitReason .. " (other attempts %.1f API/s, %.0f B/s); staged transfer retained.",
                    tonumber(MarketSync.OtherTxAPIRate) or 0, tonumber(MarketSync.OtherTxBytesRate) or 0))
            end
        end
        return
    end

    local payload = transfer.pendingPayload
    local isFinal = transfer.pendingFinal
    if fairProbe then transfer.lastProbeAt = now end
    -- Charge attempts too: rejected calls must never create a tight retry loop.
    txBudgetTokens = math.max(0, txBudgetTokens - payloadBytes)
    local accepted, result = SendAddonMessage(DATA_PREFIX, payload, "GUILD")
    if not accepted then
        transfer.waitReason = "Client refused send (" .. tostring(result) .. "); backing off"
        transfer.throttled = true
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent("|cffff8800[Send Refused]|r " .. (payload:match("^([^;]+)") or "frame") .. " rejected by local API (" .. tostring(result) .. "); exact frame retained.")
        end
        if not RetrySend(transfer, now) then AbortOutboundTransfer(transfer, "frame refused after bounded retries") end
        return
    end
    MarketSync.TxCount = (MarketSync.TxCount or 0) + (transfer.pendingRecords or 0)
    transfer.pendingPayload = nil
    transfer.pendingFinal = nil
    transfer.pendingRecords = nil
    transfer.attempts, transfer.retryAt, transfer.firstAttemptAt = nil, nil, nil
    transfer.waitReason = nil
    transfer.lastProgressAt = now
    transfer.lastLeaseAt = now
    if MarketSync.TouchSwarmPeer then
        local senderName = MarketSync.GetLocalPlayerDisplayName and MarketSync.GetLocalPlayerDisplayName() or (type(UnitName) == "function" and UnitName("player"))
        if senderName and senderName ~= "" then
            MarketSync.TouchSwarmPeer(senderName, transfer.scope == "N" and "Sending Neutral" or "Sending")
        end
    end
    if isBeginFrame then transfer.began = true end
    if transfer.throttled and MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(UnitName("player"), transfer.scope == "N" and "Sending Neutral" or "Sending")
    end
    transfer.throttled = false
    if isFinal then CompleteOutboundTransfer(transfer) end
end)

ScheduleDeferredADVProcessing = function()
    if not MarketSync.ProcessDeferredADV then return end
    C_Timer.After(0.25, function()
        if MarketSync.ProcessDeferredADV then
            MarketSync.ProcessDeferredADV()
        end
    end)
end

-- ================================================================
-- NETWORK MONITORING (Tx/Rx per second)
-- ================================================================
local lastTx, lastRx, lastRxRecordsTotal, lastRxBytes, lastRxFrames, lastTxBytes, lastTxAPI = 0, 0, 0, 0, 0, 0, 0
local lastAddonBytes, lastTransportBytes, lastOwnStats = {}, {}, {}
local lastTrafficSample = GetTime()

-- This ticker runs every second for the whole session, so it reuses its tables
-- instead of building new ones. Fresh tables per addon prefix per second were
-- the main source of the steady memory climb between garbage collections.
local addonRates = {}          -- sorted view handed to the network UI
local addonRateByPrefix = {}   -- prefix -> reused row in addonRates
local otherTransports = {}     -- kind -> { rate, apiRate } for other addons
local syncSendRates = {}
local OWN_STAT_KEYS = { "attempts", "accepted", "refused", "errors", "attemptedBytes", "acceptedBytes", "refusedBytes" }
local ownPrefixes = {}
local function IsOwnPrefix(prefix)
    local cached = ownPrefixes[prefix]
    if cached ~= nil then return cached end
    local own = (prefix == PREFIX or prefix == VERSION_PREFIX)
    for _, dataPrefix in ipairs(DATA_PREFIXES or {}) do if prefix == dataPrefix then own = true end end
    ownPrefixes[prefix] = own
    return own
end
local function ByRateDescending(a, b) return a.rate > b.rate end
local NO_TRANSPORTS = {}

-- Store global rates for sync ticker throttling
MarketSync.GlobalTxAPIRate = 0
MarketSync.GlobalTxBytesRate = 0
MarketSync.OtherWhisperTxBytesRate = 0
MarketSync.OtherTransportRates = otherTransports
MarketSync.SyncSendRates = syncSendRates

C_Timer.NewTicker(1.0, function()
    local now = GetTime()
    local elapsed = now - lastTrafficSample
    if elapsed <= 0 then return end
    lastTrafficSample = now
    local txRate = math.max(0, (MarketSync.TxCount or 0) - lastTx) / elapsed
    local currentRxRecordsTotal = MarketSync.RxRecordsTotal or 0
    local rxDelta = currentRxRecordsTotal - lastRxRecordsTotal
    local rxRate
    if rxDelta > 0 then
        rxRate = rxDelta / elapsed
    else
        rxRate = math.max(0, (MarketSync.RxCount or 0) - lastRx) / elapsed
    end
    local currentRxBytes = MarketSync.RxBytes or 0
    local currentRxFrames = MarketSync.RxFrames or 0
    local rxBytesRate = math.max(0, currentRxBytes - lastRxBytes) / elapsed
    local rxFramesRate = math.max(0, currentRxFrames - lastRxFrames) / elapsed
    local currentTxBytes = MarketSync.TxBytes or 0
    local currentTxAPI = MarketSync.TxAPICalls or 0
    local txBytesRate = math.max(0, currentTxBytes - lastTxBytes) / elapsed
    local txAPIRate = math.max(0, currentTxAPI - lastTxAPI) / elapsed
    lastTx = MarketSync.TxCount or 0
    lastRx = MarketSync.RxCount or 0
    lastRxRecordsTotal = currentRxRecordsTotal
    lastRxBytes = currentRxBytes
    lastRxFrames = currentRxFrames
    lastTxBytes = currentTxBytes
    lastTxAPI = currentTxAPI

    MarketSync.GlobalTxAPIRate = txAPIRate
    MarketSync.GlobalTxBytesRate = txBytesRate
    MarketSync.RxBytesRate = rxBytesRate
    MarketSync.RxFramesRate = rxFramesRate

    -- Per addon prefix rates. The send hook writes AddonTxBytes and AddonTxAPI
    -- together, so AddonTxBytes holds every prefix.
    local syncBytesRate = 0
    local syncAPIRate = 0
    local safeAddonBytes = MarketSync.AddonTxBytes or {}
    local safeAddonAPI = MarketSync.AddonTxAPI or {}
    local addonTransports = MarketSync.AddonTxTransports or {}
    for _, total in pairs(otherTransports) do total.rate = 0; total.apiRate = 0 end
    for i = #addonRates, 1, -1 do addonRates[i] = nil end

    for prefix, currentBytes in pairs(safeAddonBytes) do
        local currentAPI = safeAddonAPI[prefix] or 0
        local prev = lastAddonBytes[prefix]
        if not prev then prev = { bytes = 0, api = 0 }; lastAddonBytes[prefix] = prev end

        local rateBytes = math.max(0, currentBytes - prev.bytes) / elapsed
        local rateAPI = math.max(0, currentAPI - prev.api) / elapsed
        local ownPrefix = IsOwnPrefix(prefix)
        local entry = addonRateByPrefix[prefix]
        if not entry then
            entry = { prefix = prefix, rate = 0, apiRate = 0, transports = {}, own = ownPrefix }
            addonRateByPrefix[prefix] = entry
        end
        local lastKinds = lastTransportBytes[prefix]
        if not lastKinds then lastKinds = {}; lastTransportBytes[prefix] = lastKinds end
        for kind, counts in pairs(addonTransports[prefix] or NO_TRANSPORTS) do
            if counts.bytes then
                local old = lastKinds[kind]
                if not old then old = { bytes = 0, api = 0 }; lastKinds[kind] = old end
                local row = entry.transports[kind]
                if not row then row = { rate = 0, apiRate = 0 }; entry.transports[kind] = row end
                row.rate = math.max(0, counts.bytes - old.bytes) / elapsed
                row.apiRate = math.max(0, counts.api - old.api) / elapsed
                old.bytes, old.api = counts.bytes, counts.api
                if not ownPrefix then
                    local total = otherTransports[kind]
                    if not total then total = { rate = 0, apiRate = 0 }; otherTransports[kind] = total end
                    total.rate = total.rate + row.rate; total.apiRate = total.apiRate + row.apiRate
                end
            end
        end

        if rateBytes > 0 or prev.bytes > 0 or rateAPI > 0 or prev.api > 0 then
            entry.rate, entry.apiRate = rateBytes, rateAPI
            addonRates[#addonRates + 1] = entry
        end
        if ownPrefix then
            syncBytesRate = syncBytesRate + rateBytes
            syncAPIRate = syncAPIRate + rateAPI
        end
        prev.bytes, prev.api = currentBytes, currentAPI
    end

    -- The global hook includes MarketSync's own preceding second. Expose the
    -- external portion separately so the v2 token budget cannot pause forever
    -- merely because its own stream was close to the intended ceiling.
    MarketSync.SyncTxBytesRate = syncBytesRate
    MarketSync.SyncTxAPIRate = syncAPIRate
    MarketSync.OtherTxBytesRate = math.max(0, txBytesRate - syncBytesRate)
    MarketSync.OtherTxAPIRate = math.max(0, txAPIRate - syncAPIRate)
    MarketSync.OtherWhisperTxBytesRate = (otherTransports.WHISPER and otherTransports.WHISPER.rate) or 0
    MarketSync.OtherTransportRates = otherTransports
    MarketSync.SyncSendRates = syncSendRates
    local sendStats = MarketSync.SyncSendStats
    for _, key in ipairs(OWN_STAT_KEYS) do
        local value = sendStats and sendStats[key] or 0
        syncSendRates[key] = math.max(0, value - (lastOwnStats[key] or 0)) / elapsed
        lastOwnStats[key] = value
    end

    -- Sort the addon breakdown highest to lowest (by bytes)
    table.sort(addonRates, ByRateDescending)

    if MarketSync.UpdateNetworkUI then
        MarketSync.UpdateNetworkUI(txRate, rxRate, txAPIRate, txBytesRate, addonRates)
    end
end)

-- ================================================================
-- LOCAL SCAN SNAPSHOT (Duplicating Personal Data)
-- ================================================================
local function MergeTimeseriesPoint(histStr, bucketOffset, price, quantity, rejectOutlier)
    histStr = type(histStr) == "string" and histStr or ""
    local offset = tonumber(bucketOffset)
    local encodedPrice = MarketSync.ToBase36(price)
    local encodedQuantity = MarketSync.ToBase36(quantity)
    local replacement = string.format("%d:%s:%s", offset, encodedPrice, encodedQuantity)
    local points = {}
    local found = false
    local changed = false
    local accepted = true

    for point in string.gmatch(histStr, "([^,]+)") do
        local oldOffset, oldPriceB36, oldQtyB36 = point:match("^(%d+):([%w%-]+):([%w%-]+)$")
        if tonumber(oldOffset) == offset then
            local firstMatch = not found
            found = true
            local oldPrice = MarketSync.FromBase36(oldPriceB36)
            local oldQuantity = MarketSync.FromBase36(oldQtyB36)
            local isPollution = rejectOutlier and quantity <= 2 and oldPrice > 0
                and (price > (oldPrice * 3) or price < (oldPrice * 0.5))
            if isPollution then
                accepted = false
                if firstMatch then table.insert(points, point) end
            else
                if firstMatch then table.insert(points, replacement) end
                changed = changed or oldPrice ~= price or oldQuantity ~= quantity
            end
        else
            table.insert(points, point)
        end
    end

    if not found then
        table.insert(points, replacement)
        changed = true
    end
    return table.concat(points, ","), changed, accepted
end

-- Auctionator's legacy full-scan event supplies the original auction links.
-- Your scans are no longer copied into GuildData; each scan is stored once,
-- in PersonalData. Sync builds the row it sends from both stores at send time
-- (GetSyncRow), and the Guild page shows your scan when it is newer. This
-- entry point is kept for callers; it only marks the advertised counts stale.
function MarketSync.MergePersonalIntoGuild(key)
    if MarketSync.InvalidateSyncCounts then MarketSync.InvalidateSyncCounts() end
end

local function CopyHistory(history)
    local out = {}
    for day, text in pairs(history or {}) do out[day] = text end
    return out
end

local MergeRowInto

-- The row sync sends for one item: the guild row with your scan's points
-- merged in, without writing anything back. A Data Pack row is never sent.
function MarketSync.GetSyncRow(realmDB, key)
    local personal = realmDB and realmDB.PersonalData and realmDB.PersonalData[key]
    local guild = realmDB and realmDB.GuildData and realmDB.GuildData[key]
    if type(personal) ~= "table" or personal.source == "Data Pack" then personal = nil end
    if type(guild) ~= "table" then guild = nil end
    if not personal then return guild end
    if not guild then return personal end
    local view = {}
    for field, value in pairs(guild) do view[field] = value end
    view.h, view.vh = CopyHistory(guild.h), CopyHistory(guild.vh)
    MergeRowInto(view, personal)
    return view
end

-- One-time cleanup for data saved before scans stopped being copied into
-- GuildData. History points that are exact copies of your own scan are removed
-- from the guild row (PersonalData keeps them); points received from guild
-- members stay. A guild row that held only your copied scan is deleted.
-- Works in steps of maxRows so login never stalls; returns true when finished.
local GUILD_COPY_CLEANUP_VERSION = 1

local function StripCopiedPoints(guildText, personalText)
    if type(guildText) ~= "string" or type(personalText) ~= "string" then return guildText end
    if guildText == personalText then return nil end
    if MarketSync.IsCompactRecord and (MarketSync.IsCompactRecord(guildText) or MarketSync.IsCompactRecord(personalText)) then
        return guildText
    end
    local own = {}
    for point in personalText:gmatch("[^,]+") do own[point] = true end
    local kept = {}
    for point in guildText:gmatch("[^,]+") do
        if not own[point] then kept[#kept + 1] = point end
    end
    if #kept == 0 then return nil end
    return table.concat(kept, ",")
end

local guildCopyCleanup = nil -- { realmDB, keys, index }; in memory only, restarts safely

function MarketSync.RemovePersonalCopiesFromGuild(realmDB, maxRows)
    realmDB = realmDB or MarketSync.GetRealmDB()
    if not realmDB or tonumber(realmDB.GuildCopyCleanup) == GUILD_COPY_CLEANUP_VERSION then return true end
    local guild, personal = realmDB.GuildData or {}, realmDB.PersonalData or {}
    -- Work from a fixed key list: sync may add guild rows between steps, and
    -- next() over a table that grew between calls is not reliable.
    if not guildCopyCleanup or guildCopyCleanup.realmDB ~= realmDB then
        local keys = {}
        for key in pairs(guild) do keys[#keys + 1] = key end
        guildCopyCleanup = { realmDB = realmDB, keys = keys, index = 0 }
    end
    local state = guildCopyCleanup
    local budget = tonumber(maxRows) or math.huge
    local processed, removed = 0, 0
    while processed < budget and state.index < #state.keys do
        state.index = state.index + 1
        local key = state.keys[state.index]
        local row = guild[key]
        local own = personal[key]
        if type(row) == "table" and type(own) == "table" and own.source ~= "Data Pack" then
            for _, field in ipairs({ "h", "vh" }) do
                if type(row[field]) == "table" and type(own[field]) == "table" then
                    for day, text in pairs(row[field]) do
                        local stripped = StripCopiedPoints(text, own[field][day])
                        if stripped ~= text then row[field][day] = stripped end
                    end
                    if not next(row[field]) then row[field] = nil end
                end
            end
            if row.source == "Personal" and not row.h and not row.vh then
                guild[key] = nil
                removed = removed + 1
            end
        end
        processed = processed + 1
    end
    state.removed = (state.removed or 0) + removed
    if state.index >= #state.keys then
        guildCopyCleanup = nil
        realmDB.GuildCopyCleanup = GUILD_COPY_CLEANUP_VERSION
        if MarketSync.InvalidateSyncCounts then MarketSync.InvalidateSyncCounts() end
        if MarketSync.InvalidateIndexCache then MarketSync.InvalidateIndexCache() end
        if MarketSync.LogCacheEvent and (state.removed or 0) > 0 then
            MarketSync.LogCacheEvent(string.format(
                "|cffffff00[Guild Data]|r Removed copies of your own scans (%d rows now stored only in Personal).",
                state.removed))
        end
        return true, state.removed
    end
    return false
end

MergeRowInto = function(target, source)
    local sourceBucket, targetBucket = tonumber(source.latestBucket) or 0, tonumber(target.latestBucket) or 0
    local sourceNewer = sourceBucket > targetBucket or (sourceBucket == targetBucket
        and (tonumber(source.observedAt) or 0) >= (tonumber(target.observedAt) or 0))
    for _, field in ipairs({"h", "vh"}) do
        target[field] = target[field] or {}
        for day, history in pairs(source[field] or {}) do
            if type(history) == "string" then
                for offset, price, qty in history:gmatch("(%d+):([%w%-]+):([%w%-]+)") do
                    local existing = target[field][day] or ""
                    local hasPoint = ("," .. existing):find("," .. offset .. ":", 1, true)
                    local isLatest = tonumber(source.latestBucket) == tonumber(day) * 48 + tonumber(offset)
                    if not hasPoint or (sourceNewer and isLatest) then
                        target[field][day] = select(1, MergeTimeseriesPoint(existing,
                            tonumber(offset), MarketSync.FromBase36(price), MarketSync.FromBase36(qty), false))
                    end
                end
            end
        end
    end
    if sourceNewer then
        for _, field in ipairs({"m", "d", "observedAt", "available"}) do target[field] = source[field] end
        target.source = "Personal"
        target.src = nil
    end
    target.latestBucket = math.max(tonumber(target.latestBucket) or 0, tonumber(source.latestBucket) or 0)
end

-- Its database groups random enchants by suffix name, which cannot recover the
-- numeric suffix later. Capture exact variants here without rescanning the AH.
function MarketSync.CaptureAuctionatorRawSuffixScan(rawScan, onComplete, exactKeys)
    if type(rawScan) ~= "table" or not (C_Timer and C_Timer.After) then return false end
    local groups = {}
    local index, total = 1, #rawScan
    if total > 0 and (type(rawScan[1]) ~= "table"
        or type(rawScan[1].itemLink) ~= "string"
        or type(rawScan[1].auctionInfo) ~= "table") then return false end
    local scanTime = time()
    local scanDay = MarketSync.GetCurrentScanDay()
    local dayKey = tostring(scanDay)
    local bucketID = MarketSync.GetCurrentBucket()
    local bucketOffset = bucketID % 48
    local function ProcessRows()
        local last = math.min(index + 249, total)
        while index <= last do
            local row = rawScan[index]
            local info = row and row.auctionInfo
            local link = row and row.itemLink
            local quantity = info and tonumber(info[3]) or 0
            local buyout = info and tonumber(info[10]) or 0
            if type(link) == "string" and quantity > 0 and buyout > 0
                and MarketSync.NormalizeItemKey then
                local key, _, itemKey = MarketSync.NormalizeItemKey(link)
                if key and itemKey and itemKey.itemSuffix ~= 0 then
                    local unitPrice = math.ceil(buyout / quantity)
                    local group = groups[key]
                    if not group then
                        group = { price = unitPrice, quantity = 0 }
                        groups[key] = group
                    elseif unitPrice < group.price then
                        group.price = unitPrice
                    end
                    group.quantity = group.quantity + quantity
                end
            end
            index = index + 1
        end
        if index <= total then
            C_Timer.After(0, ProcessRows)
            return
        end

        local realmDB = MarketSync.GetRealmDB()
        realmDB.PersonalData = realmDB.PersonalData or {}
        local nextKey = next(groups)
        local recorded = 0
        local function SaveGroups()
            local processed = 0
            while nextKey and processed < 150 do
                local key = nextKey
                local group = groups[key]
                nextKey = next(groups, key)
                local entry = realmDB.PersonalData[key]
                if not entry then
                    entry = { m = 0, d = 0, h = {}, vh = {} }
                    realmDB.PersonalData[key] = entry
                end
                entry.h = entry.h or {}
                entry.vh = entry.vh or {}
                local history, _, accepted = MergeTimeseriesPoint(
                    entry.h[dayKey], bucketOffset, group.price, group.quantity, true)
                entry.h[dayKey] = history
                if accepted then
                    entry.vh[dayKey] = select(1, MergeTimeseriesPoint(
                        entry.vh[dayKey], bucketOffset, group.price, group.quantity, false))
                    entry.m = group.price
                    entry.d = scanDay
                    entry.observedAt = scanTime
                    entry.available = group.quantity
                    entry.latestBucket = math.max(tonumber(entry.latestBucket) or 0, bucketID)
                    realmDB.LatestBucket = math.max(tonumber(realmDB.LatestBucket) or 0, bucketID)
                    MarketSync.MergePersonalIntoGuild(key)
                    if exactKeys then exactKeys[key] = true end
                    recorded = recorded + 1
                end
                processed = processed + 1
            end
            if nextKey then
                C_Timer.After(0, SaveGroups)
            elseif onComplete then
                onComplete(recorded)
            end
        end
        SaveGroups()
    end
    C_Timer.After(0, ProcessRows)
    return true
end

function MarketSync.EnsureVerifiedSnapshotSchema()
    local realmDB = MarketSync.GetRealmDB()
    if tonumber(realmDB.VerifiedSnapshotSchema) == 1 then return false end

    -- Pre-RC data did not distinguish complete scans from partial searches.
    -- Preserve it for local browsing, but fail closed for outbound eligibility.
    for _, entry in pairs(realmDB.PersonalData or {}) do
        if type(entry) == "table" then
            entry.vh = nil
            entry.latestBucket = nil
        end
    end
    for _, entry in pairs(realmDB.NeutralData or {}) do
        if type(entry) == "table" then
            entry.vm = nil
            entry.vd = nil
            entry.vq = nil
        end
    end
    realmDB.LatestBucket = nil
    realmDB.SwarmTSF = nil
    realmDB.NeutralVerifiedDay = nil
    realmDB.NeutralSwarmTSF = nil
    realmDB.NeutralScanTime = nil
    realmDB.NeutralScanCharacter = nil
    realmDB.CachedScanStats = nil
    realmDB.VerifiedSnapshotSchema = 1
    return true
end

function MarketSync.SnapshotPersonalScan(options)
    local liveStore = MarketSync.Provider and MarketSync.Provider.GetLiveStore()
        or (Auctionator and Auctionator.Database and Auctionator.Database.db)
    if not liveStore then return 0, 0 end
    local currentDB = MarketSync.GetRealmDB()
    if liveStore == currentDB.PersonalData or liveStore == currentDB.GuildData then return 0, 0, 0 end
    if not MarketSync.GetRealmDB().PersonalData then MarketSync.GetRealmDB().PersonalData = {} end

    -- Optional notification integration. Generic Auctionator DB updates are
    -- observations, not proof that a complete scan finished, so source
    -- eligibility advances only when the FullScan completion path explicitly
    -- passes { authoritative = true }.
    local evaluateChanges = options == true or type(options) == "function"
        or (type(options) == "table" and options.evaluateNotifications == true)
    local authoritative = type(options) == "table" and options.authoritative == true
    local changeCallback = type(options) == "function" and options
        or (type(options) == "table" and options.onPriceChanged)
    local exactKeys = type(options) == "table" and options.exactKeys == true
        and type(options.keys) == "table"
    -- A database/cache refresh is not a new auction observation.
    if not authoritative and not exactKeys then return 0, 0, 0 end
    local observationScanID = type(options) == "table" and options.observationScanID
    local source = exactKeys and options.keys or liveStore
    
    local today = MarketSync.GetCurrentScanDay()
    local todayStr = tostring(today)
    local bucketID = MarketSync.GetCurrentBucket()
    local bucketOffset = bucketID % 48
    if bucketOffset < 0 or bucketOffset >= 48 then
        bucketOffset = math.max(0, math.min(47, bucketOffset))
    end
    local pData = MarketSync.GetRealmDB().PersonalData
    
    local count = 0
    local todayCount = 0
    local skipped = 0
    local changedCount = 0
    
    for dbKey, sourceValue in pairs(source) do
        local data = exactKeys and liveStore[dbKey] or sourceValue
        if type(data) == "table" then
            local hasValidID = false
            local targetKey = dbKey
            if type(dbKey) == "number" then
                hasValidID = true
                targetKey = tostring(dbKey)
            elseif type(dbKey) == "string" then
                hasValidID = true
                local bareID = dbKey:match("^i:(%d+)$")
                if bareID then targetKey = bareID end
            end
            
            local priceVal = tonumber(data.m) or (data.latest and data.latest.complete and tonumber(data.latest.minUnitPrice)) or 0
            if hasValidID and priceVal > 0 then
                local lastSeenDay = 0
                if data.h then
                    for dayStr in pairs(data.h) do
                        local d = tonumber(dayStr)
                        if d and d > lastSeenDay then lastSeenDay = d end
                    end
                end
                
                if not pData[targetKey] then pData[targetKey] = { m = 0, d = 0, h = {} } end
                local entry = pData[targetKey]
                if not entry.h then entry.h = {} end
                local previousObservedPrice = tonumber(entry.m) or 0
                local observedPrice = priceVal
                local observedPriceChanged = previousObservedPrice ~= observedPrice

                local isSameDay = (lastSeenDay == today) or exactKeys
                if not isSameDay and lastSeenDay > 0 and MarketSync.ScanDayToTimestamp then
                    local tsA = MarketSync.ScanDayToTimestamp(lastSeenDay)
                    local tsB = MarketSync.ScanDayToTimestamp(today)
                    if tsA and tsB and math.floor(tsA / 86400) == math.floor(tsB / 86400) then
                        isSameDay = true
                    end
                end

                entry.m = observedPrice
                entry.d = isSameDay and today or (lastSeenDay > 0 and lastSeenDay or today)
                entry.source = nil -- Real scans replace any previous Data Pack tag
                if exactKeys or data.latest then entry.observedAt = (data.latest and data.latest.seenAt) or time() end
                
                -- Only write Timeseries buckets for data seen today
                if isSameDay then
                    local qty = 0
                    if data.a then
                        local qRaw = data.a[todayStr] or (lastSeenDay > 0 and data.a[tostring(lastSeenDay)])
                        if qRaw then qty = tonumber(qRaw) or 0 end
                    end
                    entry.available = qty > 0 and qty or nil
                    if observationScanID and MarketSync.ObservationAPI then
                        local itemID, itemSuffix = MarketSync.ParseItemIDFromDBKey(tostring(targetKey))
                        local seenAt = data.latest and tonumber(data.latest.seenAt) or nil
                        local scanTime = (type(options) == "table" and options.scanTime) or (MarketSync.GetServerTime and MarketSync.GetServerTime() or time())
                        MarketSync.ObservationAPI.v1.Emit({ event = "observation",
                            scanId = observationScanID, source = "local", scope = "main",
                            scanTime = scanTime,
                            key = tostring(targetKey), itemID = itemID, itemSuffix = itemSuffix,
                            unitPrice = observedPrice, quantity = qty > 0 and qty or nil,
                            observedAt = seenAt, observedTime = seenAt or scanTime, timePrecision = seenAt and "exact" or "unknown" })
                    end
                    
                    local histStr, historyChanged, accepted = MergeTimeseriesPoint(
                        entry.h[todayStr], bucketOffset, observedPrice, qty, true)
                    entry.h[todayStr] = histStr

                    if observedPriceChanged or historyChanged then
                        changedCount = changedCount + 1
                    end
                    -- Alert on the exact observed SetPrice change even when the
                    -- history pollution filter intentionally rejects that point.
                    if observedPriceChanged and evaluateChanges then
                        local evaluator = changeCallback or MarketSync.EvaluateNotificationsForRecord
                        if evaluator then
                            local ok, err = pcall(evaluator, targetKey, observedPrice, "main", "Personal")
                            if not ok then Debug("Personal scan notification evaluation failed: " .. tostring(err)) end
                        end
                    end
                    
                    if authoritative then
                        entry.vh = entry.vh or {}
                        if accepted then
                            entry.vh[todayStr] = select(1, MergeTimeseriesPoint(
                                entry.vh[todayStr], bucketOffset, observedPrice, qty, false))
                        end
                        if not entry.latestBucket or bucketID > entry.latestBucket then
                            entry.latestBucket = bucketID
                        end

                        if not MarketSync.GetRealmDB().LatestBucket or bucketID > MarketSync.GetRealmDB().LatestBucket then
                            MarketSync.GetRealmDB().LatestBucket = bucketID
                        end
                    end
                    todayCount = todayCount + 1
                end
                count = count + 1
                MarketSync.MergePersonalIntoGuild(targetKey)
            else
                skipped = skipped + 1
            end
        end
    end
    
    if MarketSyncDB and MarketSyncDB.DebugMode then
        print("|cFF00FF00[MarketSync]|r Synchronized " .. count .. " items into Personal Timeseries Array. (" .. skipped .. " skipped)")
    end
    
    return count, todayCount, changedCount
end

-- ================================================================
-- SWARM BUCKET HELPERS
-- ================================================================
function MarketSync.GetMyLatestBucket()
    if MarketSyncDB and MarketSync.GetRealmDB().LatestBucket then
        return MarketSync.GetRealmDB().LatestBucket
    end

    -- Your scans live only in PersonalData, so both stores count.
    local realmDB = MarketSync.GetRealmDB()
    local best = 0
    for _, store in ipairs({ realmDB.GuildData or {}, realmDB.PersonalData or {} }) do
        for dbKey, data in pairs(store) do
            if type(data) == "table" and data.source ~= "Data Pack"
                and data.latestBucket and data.latestBucket > best then
                best = data.latestBucket
            end
        end
    end
    
    if MarketSyncDB then
        MarketSync.GetRealmDB().LatestBucket = best
    end
    return best
end

-- Guild row counts for advertisements. Every incoming ADV asks for these, and
-- counting walks all GuildData (tens of thousands of rows), so results are
-- kept until guild data changes (InvalidateSyncCounts) or COUNT_CACHE_SECONDS
-- pass, whichever comes first.
local COUNT_CACHE_SECONDS = 60
local countCache = { store = nil, at = 0, total = nil, recent = {} }

-- Cheap enough to call for every row written: the next count rebuilds.
function MarketSync.InvalidateSyncCounts()
    countCache.store = nil
end

local function CountCacheFor(store)
    local now = type(GetTime) == "function" and GetTime() or time()
    if countCache.store ~= store or now - countCache.at >= COUNT_CACHE_SECONDS then
        countCache.store, countCache.at, countCache.total, countCache.recent = store, now, nil, {}
    end
    return countCache
end

-- Items the advertisement covers: every key in GuildData or your own scans
-- (PersonalData), counted once. Data Pack rows are never advertised.
local function ForEachSyncKey(fn)
    local realmDB = MarketSync.GetRealmDB()
    local guild, personal = realmDB.GuildData or {}, realmDB.PersonalData or {}
    for key, row in pairs(guild) do fn(key, row, personal[key]) end
    for key, row in pairs(personal) do
        if guild[key] == nil and type(row) == "table" and row.source ~= "Data Pack" then fn(key, nil, row) end
    end
end

local function NewestBucket(guildRow, personalRow)
    local g = type(guildRow) == "table" and tonumber(guildRow.latestBucket) or 0
    local p = type(personalRow) == "table" and personalRow.source ~= "Data Pack" and tonumber(personalRow.latestBucket) or 0
    return math.max(g, p)
end

function MarketSync.CountRecentItemsBucket(sinceBucket)
    local realmDB = MarketSync.GetRealmDB()
    if not realmDB.GuildData and not realmDB.PersonalData then return 0 end
    local cache = CountCacheFor(realmDB)
    local key = tonumber(sinceBucket) or 0
    if cache.recent[key] then return cache.recent[key] end

    local count = 0
    ForEachSyncKey(function(_, guildRow, personalRow)
        if NewestBucket(guildRow, personalRow) >= key and NewestBucket(guildRow, personalRow) > 0 then
            count = count + 1
        end
    end)
    cache.recent[key] = count
    return count
end

function MarketSync.GetTotalPersonalItemCount()
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB or not realmDB.PersonalData then return 0 end
    local count = 0
    for _ in pairs(realmDB.PersonalData) do
        count = count + 1
    end
    return count
end

function MarketSync.GetTotalGuildItemCount()
    local realmDB = MarketSync.GetRealmDB()
    if not realmDB.GuildData and not realmDB.PersonalData then return 0 end
    local cache = CountCacheFor(realmDB)
    if cache.total then return cache.total end
    local count = 0
    ForEachSyncKey(function() count = count + 1 end)
    cache.total = count
    return count
end

-- CountRecentItems was replaced by CountRecentItemsBucket above for Personal Data.
function MarketSync.GetMyLatestScanDay()
    local pData = MarketSync.GetRealmDB().PersonalData
    if not pData then return 0 end
    
    local best = 0
    for dbKey, data in pairs(pData) do
        if type(data) == "table" then
            local d = tonumber(data.d) or 0
            if d > best then best = d end
        end
    end
    return best
end

function MarketSync.GetMyLatestNeutralScanDay()
    local realmDB = MarketSync.GetRealmDB()
    -- The realm marker advances only after an exact local FullScan or complete
    -- protocol-2 commit. Never infer global freshness from observed `d` or from
    -- an entry written before its enclosing scan transaction completed.
    return math.max(0, tonumber(realmDB.NeutralVerifiedDay) or 0)
end

function MarketSync.CountNeutralRecentItems(sinceDay)
    local realmDB = MarketSync.GetRealmDB()
    local verifiedDay = math.max(0, tonumber(realmDB.NeutralVerifiedDay) or 0)
    if verifiedDay <= 0 or verifiedDay ~= (tonumber(sinceDay) or 0) then return 0 end
    local count = 0
    for _, data in pairs(realmDB.NeutralData or {}) do
        if type(data) == "table" then
            local d = tonumber(data.vd) or 0
            local price = tonumber(data.vm) or 0
            if d == verifiedDay and price > 0 then
                count = count + 1
            end
        end
    end
    return count
end

-- ================================================================
-- SEND FUNCTIONS
-- ================================================================
function MarketSync.CanSync()
    if not IsInGuild() then return false end
    if MarketSync.GetPlayerMarketFaction() == "Unknown" then return false end
    if not MarketSyncDB then return true end
    if not MarketSyncDB.AllowSyncInCombat and InCombatLockdown and InCombatLockdown() then return false end
    
    if IsInInstance then
        local inInstance, instanceType = IsInInstance()
        if inInstance then
            if instanceType == "raid" and not MarketSyncDB.AllowSyncInRaid then return false end
            if instanceType == "party" and not MarketSyncDB.AllowSyncInDungeon then return false end
            if instanceType == "pvp" and not MarketSyncDB.AllowSyncInPvP then return false end
            if instanceType == "arena" and not MarketSyncDB.AllowSyncInArena then return false end
        end
    end
    return true
end

-- ================================================================
-- SWARM COORDINATOR (PULL Queuing & Throttled Responses)
-- ================================================================
MarketSync.PullQueue = {}

-- ================================================================
-- PROTOCOL 2 OVERRIDES
--
-- These definitions intentionally replace the revision-1 public entry points
-- above.  Keeping the old local implementation in this release makes the
-- migration diff reviewable, but no protocol-2 receive path invokes it and
-- unframed BRES/NBRES/RES messages are rejected in Chat.lua.
-- ================================================================

function MarketSync.SendAdvertisement()
    if not MarketSync.CanSync() then return end
    -- Suppress ADV while actively receiving or waiting for data, and retry once idle
    if MarketSync.IsSyncBusy and MarketSync.IsSyncBusy() then
        Debug("ADV deferred: sync session is active")
        RetryAdvertisement("M", 20)
        return
    end
    local now = type(time) == "function" and time() or GetTxClock()
    if MarketSync.IsAuctionHouseOpen then pendingAdvertisements.M = true; return end
    local remaining = MIN_ADV_INTERVAL_SECONDS - (now - (lastAdvertisementAt or 0))
    if remaining > 0 then RetryAdvertisement("M", remaining + 0.1); return end
    if not MarketSync.myRealm then MarketSync.myRealm = MarketSync.GetAuctionRealm() end

    -- Stay quiet until the sync market is known; never advertise "Unknown@...".
    if not MarketSync.HasSyncMarket() then
        Debug("ADV suppressed: sync market is not known yet")
        RetryAdvertisement("M", 10)
        return
    end
    myLatestScanDay = MarketSync.GetMyLatestBucket()
    myRecentItemCount = MarketSync.CountRecentItemsBucket(myLatestScanDay)
    local status = MarketSync.SyncVersionBlocked and "OUTDATED"
        or ((MarketSyncDB and MarketSyncDB.PassiveSync == false) and "DISABLED" or "READY")
    local scanTime = tonumber(MarketSync.GetRealmDB().SwarmTSF) or 0
    QueueControlMessage(string.format("ADV;%s;%d;%d;%s;%d;%d;%s",
        MarketSync.GetSyncMarketRealm(), status == "READY" and myLatestScanDay or 0,
        status == "READY" and myRecentItemCount or 0, GetLocalAddonVersion(),
        status == "READY" and scanTime or 0, SYNC_PROTOCOL_REVISION, status), "ADV")
    lastAdvertisementAt = now
    pendingAdvertisements.M = nil

    if MarketSync.UpdateSwarmUI and status ~= "READY" then
        MarketSync.UpdateSwarmUI(UnitName("player"), status == "OUTDATED" and "Update Required" or "Disabled")
    end
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "Outgoing |cff00ffff[ADV]|r queued (Bucket %d, %d items, TSF %d, v%s/p%d, %s).",
            myLatestScanDay, myRecentItemCount, scanTime, GetLocalAddonVersion(), SYNC_PROTOCOL_REVISION, status))
    end
end

function MarketSync.SendNeutralAdvertisement()
    if not MarketSync.CanSync() then return end
    -- Suppress NADV while actively receiving or waiting for data, and retry once idle
    if MarketSync.IsSyncBusy and MarketSync.IsSyncBusy() then
        Debug("NADV deferred: sync session is active")
        RetryAdvertisement("N", 20)
        return
    end
    local now = type(time) == "function" and time() or GetTxClock()
    if MarketSync.IsAuctionHouseOpen then pendingAdvertisements.N = true; return end
    local remaining = MIN_ADV_INTERVAL_SECONDS - (now - (lastNeutralAdvertisementAt or 0))
    if remaining > 0 then RetryAdvertisement("N", remaining + 0.1); return end
    if not MarketSync.myRealm then MarketSync.myRealm = MarketSync.GetAuctionRealm() end

    if not MarketSync.HasSyncMarket() then
        Debug("NADV suppressed: sync market is not known yet")
        RetryAdvertisement("N", 10)
        return
    end
    myLatestNeutralScanDay = MarketSync.GetMyLatestNeutralScanDay()
    myRecentNeutralItemCount = MarketSync.CountNeutralRecentItems(myLatestNeutralScanDay)
    local status = MarketSync.SyncVersionBlocked and "OUTDATED"
        or ((MarketSyncDB and MarketSyncDB.EnableNeutralSync == false) and "DISABLED" or "READY")
    local scanTime = tonumber(MarketSync.GetRealmDB().NeutralSwarmTSF) or 0
    QueueControlMessage(string.format("NADV;%s;%d;%d;%s;%d;%d;%s",
        MarketSync.GetSyncMarketRealm(), status == "READY" and myLatestNeutralScanDay or 0,
        status == "READY" and myRecentNeutralItemCount or 0, GetLocalAddonVersion(),
        status == "READY" and scanTime or 0, SYNC_PROTOCOL_REVISION, status), "NADV")
    lastNeutralAdvertisementAt = now
    pendingAdvertisements.N = nil

    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "Outgoing |cff00ccff[NADV]|r queued (Day %d, %d items, TSF %d, v%s/p%d, %s).",
            myLatestNeutralScanDay, myRecentNeutralItemCount, scanTime, GetLocalAddonVersion(), SYNC_PROTOCOL_REVISION, status))
    end
end

-- When a guildmate logs in and announces themselves, reply once with a small
-- jittered ADV if we haven't advertised recently (60s cooldown) so newcomers
-- discover online peers quickly without waiting up to 5.5 minutes.
function MarketSync.RequestPresenceAdvertisement(scope)
    scope = scope == "N" and "N" or "M"
    if not MarketSync.CanSync() then return false end
    if MarketSync.IsSyncBusy and MarketSync.IsSyncBusy() then return false end
    if MarketSync.IsAuctionHouseOpen then return false end
    if MarketSync.HasSyncMarket and not MarketSync.HasSyncMarket() then return false end
    if advertisementRetries[scope] then return false end
    local now = type(time) == "function" and time() or GetTxClock()
    local lastAt = scope == "N" and (lastNeutralAdvertisementAt or 0) or (lastAdvertisementAt or 0)
    if (now - lastAt) < 60 then return false end
    local delay = 2 + (math.random() * 8)
    RetryAdvertisement(scope, delay)
    return true
end

local function HashIdentity(identity)
    local value = tostring(identity or "")
    local hash = 0
    for index = 1, #value do
        hash = (hash * 33 + string.byte(value, index)) % 65521
    end
    return hash
end

local function SendDirectedPullNow(scope, sinceRevision, sourceIdentity, advertisedRevision, advertisedScanTime)
    if not MarketSync.CanSync() or not MarketSync.CanParticipateInData(scope) then
        ResetGuildLane("pull no longer allowed")
        return false
    end
    if not MarketSync.myRealm then MarketSync.myRealm = MarketSync.GetAuctionRealm() end

    local requesterIdentity = MarketSync.GetLocalSyncIdentity()
    if not MarketSync.ObserveGuildPull(scope, sourceIdentity, advertisedRevision,
        requesterIdentity, sinceRevision, advertisedScanTime) then
        return false
    end

    local msgType = scope == "N" and "NPULL" or "PULL"
    local pullPayload = string.format("%s;%s;%s;%d;%d;%d;%d;%s", msgType,
        MarketSync.GetSyncMarketRealm(), tostring(sourceIdentity), tonumber(advertisedRevision) or 0,
        tonumber(advertisedScanTime) or 0, tonumber(sinceRevision) or 0,
        SYNC_PROTOCOL_REVISION, GetLocalAddonVersion())

    -- When the lane is idle, send PULL immediately so all peers observe it and
    -- cancel their pending lottery timers without waiting up to 0.35s in queue.
    local acceptedImmediately = false
    if not outboundTransfer and guildLane.phase ~= "receiving" then
        acceptedImmediately = SendAddonMessage(PREFIX, pullPayload, "GUILD")
        if not acceptedImmediately then
            local queued, entry = QueueControlMessage(pullPayload, "PULL:" .. scope, true)
            if not queued then ResetGuildLane("PULL control queue full"); return false end
            RetrySend(entry, GetTxClock())
        end
    else
        if not QueueControlMessage(pullPayload, "PULL:" .. scope, true) then ResetGuildLane("PULL control queue full"); return false end
    end

    MarketSync.SetPullRequestPending(true)
    if MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(UnitName("player"), scope == "N" and "Awaiting Neutral Data" or "Awaiting Data")
    end
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "Outgoing |cffff8800[%s]|r %s for exact source %s (advertised %d, local %d).",
            msgType, acceptedImmediately and "accepted by local API" or "queued", tostring(sourceIdentity), tonumber(advertisedRevision) or 0, tonumber(sinceRevision) or 0))
    end
    return true
end

function MarketSync.ScheduleDirectedPull(scope, sinceRevision, sourceIdentity, advertisedRevision, advertisedScanTime)
    if guildLane.phase ~= "idle" or outboundTransfer or pullElectionPending then return false end
    if not MarketSync.CanSync() or not MarketSync.CanParticipateInData(scope) then return false end
    if not sourceIdentity or sourceIdentity == "" then return false end

    pullElectionGeneration = pullElectionGeneration + 1
    local generation = pullElectionGeneration
    pullElectionPending = true
    guildLane.phase = "electing"
    guildLane.scope = scope
    guildLane.source = sourceIdentity
    guildLane.revision = tonumber(advertisedRevision) or 0

    -- A stable requester delay prevents hundreds of identical PULLs in a large
    -- guild. The first observed PULL cancels outstanding local lotteries; the
    -- bounded contention window resolves requests that were already in flight.
    local delay = 0.5 + ((HashIdentity(MarketSync.GetLocalSyncIdentity()) % PULL_ELECTION_MAX_MS) / 1000)
    C_Timer.After(delay, function()
        if generation ~= pullElectionGeneration or not pullElectionPending then return end
        if guildLane.phase ~= "electing" then return end
        pullElectionPending = false
        SendDirectedPullNow(scope, sinceRevision, sourceIdentity, advertisedRevision, advertisedScanTime)
    end)
    return true
end

function MarketSync.SendPullRequest(sinceBucket, sourceIdentity, advertisedRevision, advertisedScanTime)
    return MarketSync.ScheduleDirectedPull("M", sinceBucket, sourceIdentity, advertisedRevision, advertisedScanTime)
end

function MarketSync.SendNeutralPullRequest(sinceDay, sourceIdentity, advertisedRevision, advertisedScanTime)
    return MarketSync.ScheduleDirectedPull("N", sinceDay, sourceIdentity, advertisedRevision, advertisedScanTime)
end

local function EncodeDBKey(dbKey)
    if type(dbKey) == "number" then return "n" .. ToBase36(dbKey) end
    local value = tostring(dbKey or "")
    if value == "" or #value > 120 or value:find("[,;_]", 1) then return nil end
    return "s" .. value
end

local function NewSessionId()
    sessionSerial = (sessionSerial + 1) % 46656
    return ToBase36(time()) .. ToBase36(sessionSerial)
end

-- Freeze only verified outbound fields before BEGIN. Strings and scalar values
-- are immutable in Lua, so this shallow snapshot is stable for the full send
-- without cloning Auctionator's live database or its UI-only observation data.
local function FreezeTransferSource(scope, realmDB, baseRevision, revision)
    local frozen = {}
    local since = tonumber(baseRevision) or 0
    local upperRevision = tonumber(revision) or 0

    if scope == "M" then
        local dayCutoff = BucketToScanDay(since)
        local upperDay = BucketToScanDay(upperRevision)
        local currentScanDay = MarketSync.GetCurrentScanDay and MarketSync.GetCurrentScanDay() or math.floor(time() / 86400)
        local hotCutoff = currentScanDay - (MarketSync.RETENTION_HOT_DAYS or 7)
        -- Every key in either store; the sent row is built from both stores.
        local personalStore = (realmDB and realmDB.PersonalData) or {}
        local guildStore = (realmDB and realmDB.GuildData) or {}
        local keys = {}
        for key in pairs(guildStore) do keys[key] = true end
        for key in pairs(personalStore) do keys[key] = true end
        for dbKey in pairs(keys) do
            local p, g = personalStore[dbKey], guildStore[dbKey]
            local newest = math.max(type(p) == "table" and tonumber(p.latestBucket) or 0,
                type(g) == "table" and tonumber(g.latestBucket) or 0)
            local data = newest >= since and newest > 0 and MarketSync.GetSyncRow(realmDB, dbKey) or nil
            local latestBucket = tonumber(data and data.latestBucket) or 0
            local verifiedHistory = data and data.vh
            if latestBucket > 0 and latestBucket >= since and type(verifiedHistory) == "table" then
                local encodedKey = EncodeDBKey(dbKey)
                if encodedKey then
                    for dayText, history in pairs(verifiedHistory) do
                        local day = tonumber(dayText)
                        if day and day >= dayCutoff and day >= hotCutoff and day <= upperDay
                            and type(history) == "string" and history ~= ""
                            and not (MarketSync.IsCompactRecord and MarketSync.IsCompactRecord(history)) then
                            table.insert(frozen, {
                                encodedKey = encodedKey,
                                day = day,
                                history = history,
                            })
                        end
                    end
                end
            end
        end
    else
        for dbKey, data in pairs((realmDB and realmDB.NeutralData) or {}) do
            local day = tonumber(data and data.vd) or 0
            local price = tonumber(data and data.vm) or 0
            if day >= since and day <= upperRevision and price > 0 then
                local encodedKey = EncodeDBKey(dbKey)
                if encodedKey then
                    table.insert(frozen, {
                        encodedKey = encodedKey,
                        day = day,
                        price = price,
                        quantity = math.max(0, tonumber(data.vq) or 0),
                    })
                end
            end
        end
    end

    return frozen
end

local function ParseTransferItemKey(encodedKey)
    if type(encodedKey) ~= "string" or encodedKey == "" then return nil, nil end
    local tag = encodedKey:sub(1, 1)
    local body = encodedKey:sub(2)
    if tag == "n" then
        local id = FromBase36(body)
        if id and id > 0 then return id, nil end
        return nil, nil
    end
    if tag == "s" then
        local idStr, sufStr = body:match("^p:(%d+):(%-?%d+)$")
        if idStr then
            return tonumber(idStr), tonumber(sufStr) or 0
        end
        if body:match("^%d+$") then
            return tonumber(body), nil
        end
    end
    return nil, nil
end

local function CreateTransferProducer(sessionId, scope, baseRevision, revision, scanTime, frozenSource, protocol)
    local realm = MarketSync.GetSyncMarketRealm()
    local addonVersion = GetLocalAddonVersion()
    local useProtocol3 = (tonumber(protocol) or SYNC_PROTOCOL_MIN) >= 3
        and type(MarketSync.ToBase82) == "function"
    local txProtocol = useProtocol3 and 3 or 2
    local ToBase82 = MarketSync.ToBase82

    return coroutine.create(function()
        coroutine.yield(string.format("BEGIN;%s;%s;%s;%s;%s;%s;%d;%s", sessionId, scope, realm,
            ToBase36(baseRevision), ToBase36(revision), ToBase36(scanTime),
            txProtocol, addonVersion), false)

        local sequence = 0
        local recordCount = 0

        if useProtocol3 then
            -- Protocol 3: compact Base-82 D3 frames with @day[:offset]: group headers
            -- and ascending itemID delta encoding for base items (~2x items/sec at the
            -- same byte budget). Bootstrap (baseRevision == 0) sends only each item's
            -- newest bucket point per day for maximum catch-up speed.
            local groups = {}
            local groupOrder = {}
            local since = tonumber(baseRevision) or 0
            local upperRevision = tonumber(revision) or 0
            local isBootstrap = (scope == "M" and since == 0)

            local function addToGroup(groupKey, day, offset, itemID, suffix, price, qty)
                if not itemID or itemID <= 0 or not price or price <= 0 or not qty or qty < 0 then return end
                local grp = groups[groupKey]
                if not grp then
                    grp = { day = day, offset = offset, items = {} }
                    groups[groupKey] = grp
                    groupOrder[#groupOrder + 1] = groupKey
                end
                grp.items[#grp.items + 1] = {
                    itemID = itemID,
                    suffix = suffix,
                    price = price,
                    qty = qty,
                }
            end

            if scope == "M" then
                for _, frozenRecord in ipairs(frozenSource or {}) do
                    local day = frozenRecord.day
                    local itemID, suffix = ParseTransferItemKey(frozenRecord.encodedKey)
                    if itemID and itemID > 0 then
                        local bestOffset, bestPrice, bestQty = nil, nil, nil
                        for bucketOffset, priceB36, qtyB36 in string.gmatch(
                            frozenRecord.history, "(%d+):([%w%-]+):([%w%-]+)") do
                            local offset = tonumber(bucketOffset)
                            local pointPrice = FromBase36(priceB36)
                            local pointQuantity = FromBase36(qtyB36)
                            local absoluteBucket = offset and ScanDayOffsetToBucket(day, offset) or -1
                            if offset and offset >= 0 and offset < 48
                                and pointPrice and pointPrice > 0 and pointQuantity and pointQuantity >= 0
                                and absoluteBucket >= since and absoluteBucket <= upperRevision then
                                if isBootstrap then
                                    if not bestOffset or offset >= bestOffset then
                                        bestOffset, bestPrice, bestQty = offset, pointPrice, pointQuantity
                                    end
                                else
                                    addToGroup(day * 48 + offset, day, offset, itemID, suffix, pointPrice, pointQuantity)
                                end
                            end
                        end
                        if isBootstrap and bestOffset then
                            addToGroup(day * 48 + bestOffset, day, bestOffset, itemID, suffix, bestPrice, bestQty)
                        end
                    end
                end
            else
                for _, frozenRecord in ipairs(frozenSource or {}) do
                    local itemID, suffix = ParseTransferItemKey(frozenRecord.encodedKey)
                    if itemID and itemID > 0 then
                        addToGroup(frozenRecord.day, frozenRecord.day, nil, itemID, suffix,
                            frozenRecord.price, frozenRecord.quantity)
                    end
                end
            end

            table.sort(groupOrder)

            local buffer = ""
            local bufferedRecords = 0
            local currentGroupHeader = nil
            local currentGroupHasItem = false
            local prevItemID = nil

            local function flushP3()
                if buffer == "" then return end
                sequence = sequence + 1
                local payload = string.format("D3;%s;%s;%s;%s", sessionId, ToBase82(sequence), scope, buffer)
                if #payload > MAX_WIRE_BYTES then
                    error("encoded D3 frame exceeded wire limit: " .. tostring(#payload))
                end
                local records = bufferedRecords
                buffer = ""
                bufferedRecords = 0
                currentGroupHeader = nil
                currentGroupHasItem = false
                prevItemID = nil
                coroutine.yield(payload, false, records)
            end

            for _, gKey in ipairs(groupOrder) do
                local grp = groups[gKey]
                table.sort(grp.items, function(a, b)
                    local sa = a.suffix == nil and 0 or 1
                    local sb = b.suffix == nil and 0 or 1
                    if sa ~= sb then return sa < sb end
                    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
                    return (a.suffix or 0) < (b.suffix or 0)
                end)
                local header = scope == "M"
                    and ("@" .. ToBase82(grp.day) .. ":" .. ToBase82(grp.offset) .. ":")
                    or ("@" .. ToBase82(grp.day) .. ":")
                currentGroupHeader = nil
                currentGroupHasItem = false
                prevItemID = nil

                for _, it in ipairs(grp.items) do
                    local fullEntry
                    if it.suffix == nil then
                        fullEntry = ToBase82(it.itemID) .. "_" .. ToBase82(it.price) .. "_" .. ToBase82(it.qty)
                    else
                        local sufText = it.suffix < 0 and ("-" .. ToBase82(-it.suffix)) or ToBase82(it.suffix)
                        fullEntry = "p" .. ToBase82(it.itemID) .. "." .. sufText .. "_" .. ToBase82(it.price) .. "_" .. ToBase82(it.qty)
                    end
                    local nextHeader = string.format("D3;%s;%s;%s;", sessionId, ToBase82(sequence + 1), scope)
                    local entryText
                    local prefix
                    if currentGroupHeader == header and currentGroupHasItem then
                        if it.suffix == nil and prevItemID and it.itemID > prevItemID then
                            entryText = ToBase82(it.itemID - prevItemID) .. "_" .. ToBase82(it.price) .. "_" .. ToBase82(it.qty)
                        else
                            entryText = fullEntry
                        end
                        prefix = ","
                    else
                        entryText = fullEntry
                        prefix = (buffer == "" and "" or "~") .. header
                    end

                    if buffer ~= "" and (#nextHeader + #buffer + #prefix + #entryText) > MAX_WIRE_BYTES then
                        flushP3()
                        entryText = fullEntry
                        prefix = header
                        nextHeader = string.format("D3;%s;%s;%s;", sessionId, ToBase82(sequence + 1), scope)
                    end
                    if #nextHeader + #buffer + #prefix + #entryText > MAX_WIRE_BYTES then
                        error("encoded D3 record exceeded wire limit")
                    end
                    buffer = buffer .. prefix .. entryText
                    currentGroupHeader = header
                    currentGroupHasItem = true
                    if it.suffix == nil then prevItemID = it.itemID end
                    bufferedRecords = bufferedRecords + 1
                    recordCount = recordCount + 1
                end
            end

            flushP3()
            coroutine.yield(string.format("END;%s;%s;%s;%s;%s;%s;%s", sessionId, scope,
                ToBase36(sequence), ToBase36(recordCount), ToBase36(baseRevision),
                ToBase36(revision), ToBase36(scanTime)), true)
            return
        end

        local buffer = ""
        local bufferedRecords = 0

        local function flush()
            if buffer == "" then return end
            sequence = sequence + 1
            local payload = string.format("DATA;%s;%s;%s;%s", sessionId, ToBase36(sequence), scope, buffer)
            if #payload > MAX_WIRE_BYTES then
                error("encoded DATA frame exceeded wire limit: " .. tostring(#payload))
            end
            local records = bufferedRecords
            buffer = ""
            bufferedRecords = 0
            coroutine.yield(payload, false, records)
        end

        local function appendRecord(record)
            if not record or record == "" then return end
            if #record > MAX_RECORD_BYTES then error("encoded record exceeded safe record limit") end
            local separator = buffer == "" and "" or ","
            local nextHeader = string.format("DATA;%s;%s;%s;", sessionId, ToBase36(sequence + 1), scope)
            if buffer ~= "" and (#nextHeader + #buffer + #separator + #record) > MAX_WIRE_BYTES then
                flush()
                separator = ""
            end
            buffer = buffer .. separator .. record
            bufferedRecords = bufferedRecords + 1
            recordCount = recordCount + 1
        end

        if scope == "M" then
            local since = tonumber(baseRevision) or 0
            local upperRevision = tonumber(revision) or 0
            for _, frozenRecord in ipairs(frozenSource or {}) do
                local day = frozenRecord.day
                local recordPrefix = frozenRecord.encodedKey .. "_" .. ToBase36(day) .. "_"
                local points = ""
                for bucketOffset, priceB36, qtyB36 in string.gmatch(
                    frozenRecord.history, "(%d+):([%w%-]+):([%w%-]+)") do
                    local offset = tonumber(bucketOffset)
                    local pointPrice = FromBase36(priceB36)
                    local pointQuantity = FromBase36(qtyB36)
                    local absoluteBucket = offset and ScanDayOffsetToBucket(day, offset) or -1
                    if offset and offset >= 0 and offset < 48
                        and pointPrice and pointPrice > 0 and pointQuantity and pointQuantity >= 0
                        and absoluteBucket >= since and absoluteBucket <= upperRevision then
                        local point = bucketOffset .. ":" .. ToBase36(pointPrice) .. ":" .. ToBase36(pointQuantity)
                        local candidate = points == "" and point or (points .. "." .. point)
                        if #recordPrefix + #candidate > MAX_RECORD_BYTES then
                            if points ~= "" then appendRecord(recordPrefix .. points) end
                            points = point
                        else
                            points = candidate
                        end
                    end
                end
                if points ~= "" then appendRecord(recordPrefix .. points) end
            end
        else
            for _, frozenRecord in ipairs(frozenSource or {}) do
                appendRecord(string.format("%s_%s_%s_%s", frozenRecord.encodedKey,
                    ToBase36(frozenRecord.price), ToBase36(frozenRecord.quantity),
                    ToBase36(frozenRecord.day)))
            end
        end

        flush()
        coroutine.yield(string.format("END;%s;%s;%s;%s;%s;%s;%s", sessionId, scope,
            ToBase36(sequence), ToBase36(recordCount), ToBase36(baseRevision),
            ToBase36(revision), ToBase36(scanTime)), true)
    end)
end

function MarketSync.StartDirectedBroadcast(scope, sinceRevision, advertisedRevision, advertisedScanTime, sourceIdentity, requesterIdentity, requestedProtocol)
    if outboundTransfer or guildLane.phase == "sending" or guildLane.phase == "receiving" then return false end
    if not MarketSync.CanSync() or not MarketSync.CanParticipateInData(scope) then return false end
    if not MarketSync.IsLocalSyncIdentity(sourceIdentity) then return false end

    local realmDB = MarketSync.GetRealmDB()
    local revision = scope == "N" and MarketSync.GetMyLatestNeutralScanDay() or MarketSync.GetMyLatestBucket()
    local scanTime = scope == "N" and (tonumber(realmDB.NeutralSwarmTSF) or 0) or (tonumber(realmDB.SwarmTSF) or 0)
    if revision < (tonumber(advertisedRevision) or 0) then return false end
    if revision == (tonumber(advertisedRevision) or 0) and scanTime < (tonumber(advertisedScanTime) or 0) then return false end

    local requestedBase = math.max(0, math.floor(tonumber(sinceRevision) or 0))
    requestedBase = math.min(requestedBase, revision)
    -- READY advertisements double as a bounded, low-rate baseline census. The
    -- exact source widens the guild delta to the oldest recently seen listener;
    -- a missed ADV is still protected by the receiver-side baseline guard.
    local baseRevision = GetMinimumRecentPeerBaseline(scope, requestedBase)

    -- This synchronous pass is deliberately shallow and yield-free: WoW cannot
    -- dispatch a scan callback in the middle, so revision metadata and payload
    -- refer to one immutable verified snapshot for the entire long broadcast.
    local freezeOK, frozenSource = pcall(FreezeTransferSource, scope, realmDB, baseRevision, revision)
    if not freezeOK then
        if MarketSync.LogNetworkEvent then
            MarketSync.LogNetworkEvent("|cffff0000[Sync Error]|r Could not freeze outbound snapshot: "
                .. tostring(frozenSource))
        end
        return false
    end

    local sessionId = NewSessionId()
    guildLane.phase = "sending"
    guildLane.scope = scope
    guildLane.source = MarketSync.GetLocalSyncIdentity()
    guildLane.revision = revision
    guildLane.sessionId = sessionId
    pullInProgress = true
    pullRequestPending = false
    if guildLane.timer then guildLane.timer:Cancel(); guildLane.timer = nil end
    if pullRequestPendingTimer then pullRequestPendingTimer:Cancel(); pullRequestPendingTimer = nil end

    local negotiatedProtocol = GetNegotiatedProtocol(scope, requestedProtocol)
    outboundTransfer = {
        sessionId = sessionId,
        scope = scope,
        baseRevision = baseRevision,
        protocol = negotiatedProtocol,
        producer = CreateTransferProducer(sessionId, scope, baseRevision, revision, scanTime, frozenSource, negotiatedProtocol),
        frozenEntryCount = #frozenSource,
        lastProgressAt = GetTxClock(),
    }
    if MarketSync.UpdateSwarmUI then
        MarketSync.UpdateSwarmUI(UnitName("player"), scope == "N" and "Sending Neutral" or "Sending")
        if requesterIdentity then
            MarketSync.UpdateSwarmUI(requesterIdentity, scope == "N" and "Receiving Neutral" or "Receiving")
        end
    end
    if MarketSync.LogNetworkEvent then
        MarketSync.LogNetworkEvent(string.format(
            "|cff00ff00[Sync Start]|r Exact advertiser accepted %s request; session=%s, p%d, revision=%d, requested base=%d, guild base=%d, frozen entries=%d.",
            scope == "N" and "neutral" or "main", sessionId, negotiatedProtocol, revision, requestedBase,
            baseRevision, #frozenSource))
    end
    return true
end

-- Protocol 2 never emits legacy, unframed market-data messages.
function MarketSync.SendSyncRequest()
    Debug("Single-item REQ is unavailable in sync protocol 2")
    return false
end

function MarketSync.SendSyncResponse()
    Debug("Unframed RES is unavailable in sync protocol 2")
    return false
end

function MarketSync.SendBulkSyncResponse()
    Debug("Unframed BRES is unavailable in sync protocol 2")
    return false
end

function MarketSync.SendPullAccept() return false end
function MarketSync.RegisterPullAccept() return false end
function MarketSync.SendNeutralPullAccept() return false end
function MarketSync.RegisterNeutralPullAccept() return false end
function MarketSync.SchedulePullResponse() return false end
function MarketSync.ScheduleNeutralPullResponse() return false end
function MarketSync.RespondToNeutralPull() return false end
function MarketSync.RespondToPull() return false end

-- ================================================================
-- UPDATE LOCAL DATABASE (Smart Merge)
-- ================================================================
function MarketSync.UpdateLocalDBByKey(key, price_or_day, day_or_histStr, qty_or_sender, legacySender)
    local isGranular = type(day_or_histStr) == "string"
    local sender = isGranular and qty_or_sender or legacySender
    
    if sender and IsBlocked(sender) then return end

    local realmDB = MarketSync.GetRealmDB() -- Cache once per call (hot path during sync)
    local itemID, itemSuffix
    if MarketSync.ParseItemIDFromDBKey then
        itemID, itemSuffix = MarketSync.ParseItemIDFromDBKey(tostring(key))
    end
    local itemLink = (itemID and itemSuffix and itemSuffix ~= 0)
        and string.format("item:%d:0:0:0:0:0:%d:0", itemID, itemSuffix)
        or (itemID and ("item:" .. tostring(itemID)) or ("item:" .. tostring(key)))

    -- Compatibility aggregation is temporary; received prices belong only to GuildData.
    local priceData = { l = {}, h = {}, m = 0, a = {} }

    if isGranular then
        -- ==========================================
        -- NEW GRANULAR PATH (Timeseries History Str)
        -- ==========================================
        local incomingDay = tonumber(price_or_day) or 0
        local histStr = day_or_histStr
        
        if not realmDB.GuildData then realmDB.GuildData = {} end
        local pData = realmDB.GuildData
        -- Rows and their latest bucket change here; recount on the next ADV.
        MarketSync.InvalidateSyncCounts()
        if not pData[key] then pData[key] = { m=0, d=0, h={} } end
        if not pData[key].h then pData[key].h = {} end
        local verifiedCommit = MarketSync._Protocol2CommitInProgress == true
        if verifiedCommit and not pData[key].vh then pData[key].vh = {} end
        
        local dayStr = tostring(incomingDay)
        local mergedStr = pData[key].h[dayStr] or ""
        local verifiedMergedStr = verifiedCommit and (pData[key].vh[dayStr] or "") or nil
        local historyUpdated = false
        
        local latestIncomingPrice = nil
        local latestIncomingQuantity = nil
        local maxIncomingBucketOffset = -1
        local latestNotificationPrice = nil
        local maxNotificationBucketOffset = -1
        
        -- Parse the incoming CSV-separated bucket array
        for incPoint in string.gmatch(histStr, "([^,]+)") do
            local b_offs, p_b36, q_b36 = string.match(incPoint, "(%d+):([%w%-]+):([%w%-]+)")
            if b_offs and p_b36 and q_b36 then
                local b_num = tonumber(b_offs)
                local newPrice = MarketSync.FromBase36(p_b36)
                local newQty = MarketSync.FromBase36(q_b36)
                
                local pointChanged, acceptedLivePoint
                mergedStr, pointChanged, acceptedLivePoint = MergeTimeseriesPoint(
                    mergedStr, b_num, newPrice, newQty, true)
                historyUpdated = historyUpdated or pointChanged

                -- Transport completeness does not make a rejected price point
                -- trustworthy. Only values accepted by the live pollution
                -- filter may enter the verified outbound snapshot.
                if verifiedCommit and acceptedLivePoint then
                    verifiedMergedStr = select(1, MergeTimeseriesPoint(
                        verifiedMergedStr, b_num, newPrice, newQty, false))
                end
                if acceptedLivePoint and b_num > maxIncomingBucketOffset then
                    maxIncomingBucketOffset = b_num
                    latestIncomingPrice = newPrice
                    latestIncomingQuantity = newQty
                end
                if acceptedLivePoint and pointChanged and b_num > maxNotificationBucketOffset then
                    maxNotificationBucketOffset = b_num
                    latestNotificationPrice = newPrice
                end
            end
        end
        
        pData[key].h[dayStr] = mergedStr
        if verifiedCommit then
            pData[key].vh[dayStr] = verifiedMergedStr
        end

        -- Protocol-2 payloads are only applied after every sequence is present,
        -- so their per-item revision is safe to advertise in a later broadcast.
        if verifiedCommit and maxIncomingBucketOffset >= 0 then
            local incomingBucket = ScanDayOffsetToBucket(incomingDay, maxIncomingBucketOffset)
            if incomingBucket >= (tonumber(pData[key].latestBucket) or 0) and latestIncomingPrice then
                pData[key].m = latestIncomingPrice
                pData[key].observedAt = MarketSync.ScanDayToTimestamp(incomingDay) + maxIncomingBucketOffset * 1800
                pData[key].available = latestIncomingQuantity
                pData[key].source = sender or "Guild"
                pData[key].src = nil
            end
            pData[key].d = math.max(tonumber(pData[key].d) or 0, incomingDay)
            pData[key].latestBucket = math.max(tonumber(pData[key].latestBucket) or 0, incomingBucket)
            realmDB.LatestBucket = math.max(tonumber(realmDB.LatestBucket) or 0, incomingBucket)
        end
        
        if historyUpdated then
            -- Re-aggregate the day to update Auctionator backwards-compat tooltips
            local minPriceDaily = 9999999999
            local maxQtyDaily = 0
            
            for b_offs, p_b36, q_b36 in string.gmatch(mergedStr, "(%d+):([%w%-]+):([%w%-]+)") do
                local p = MarketSync.FromBase36(p_b36)
                local q = MarketSync.FromBase36(q_b36)
                if p > 0 and p < minPriceDaily then minPriceDaily = p end
                if q > maxQtyDaily then maxQtyDaily = q end
            end
            
            if minPriceDaily ~= 9999999999 then
                priceData.h[dayStr] = minPriceDaily
                priceData.a[dayStr] = maxQtyDaily
                
                local maxDay = 0
                for d, _ in pairs(priceData.h) do
                    local dayNum = tonumber(d)
                    if dayNum and dayNum > maxDay then maxDay = dayNum end
                end
                
                if incomingDay >= maxDay or priceData.m == 0 then
                    priceData.m = latestIncomingPrice or minPriceDaily
                end
            end
            
            TrackSync(sender, 1)
            if not realmDB.ItemMetadata then realmDB.ItemMetadata = {} end
            local meta = realmDB.ItemMetadata[key]
            if not meta then
                meta = { days = {}, lastSource = sender, lastTime = time() }
                realmDB.ItemMetadata[key] = meta
            end
            if not meta.days then meta.days = {} end
            meta.days[dayStr] = MarketSync.PackMetaDay and MarketSync.PackMetaDay(sender, time()) or { source = sender, time = time() }
            meta.lastSource = sender
            meta.lastTime = time()
            
            if MarketSync.InvalidateSyncContributorCache then MarketSync.InvalidateSyncContributorCache() end
            if MarketSync.AddToGuildIncoming then MarketSync.AddToGuildIncoming(key) end
            
            if not realmDB.HistoryLog then realmDB.HistoryLog = {} end
            table.insert(realmDB.HistoryLog, 1, { link = itemLink, price = latestIncomingPrice or priceData.m, sender = sender or "Swarm", time = time() })
            if #realmDB.HistoryLog > 100 then table.remove(realmDB.HistoryLog) end

            -- Chat.lua stages complete sessions before invoking this path, which
            -- keeps incomplete chunks from producing alerts.
            if not MarketSync._Protocol2CommitInProgress
                and MarketSync.EvaluateNotificationsForRecord and latestIncomingPrice then
                MarketSync.EvaluateNotificationsForRecord(key, latestIncomingPrice, "main", sender)
            end
        end

        return latestNotificationPrice, incomingDay, maxNotificationBucketOffset

    else
        -- ==========================================
        -- LEGACY PATH (Flat Daily Minimums)
        -- ==========================================
        local price = tonumber(price_or_day) or 0
        local incomingScanDay = tonumber(day_or_histStr) or 0
        local quantity = tonumber(qty_or_sender) or 0
        
        local scanDayStr = tostring(incomingScanDay)
        local currentHigh = priceData.h[scanDayStr]
        local currentLow = priceData.l[scanDayStr]

        local historyUpdated = false

        if currentHigh == nil or price > currentHigh then
            priceData.h[scanDayStr] = price
            currentHigh = price
            historyUpdated = true
        end

        if price < currentHigh and (currentLow == nil or price < currentLow) then
            priceData.l[scanDayStr] = price
            historyUpdated = true
        end

        if quantity and quantity > 0 then
            local currentQty = priceData.a[scanDayStr]
            if not currentQty or quantity > currentQty then
                priceData.a[scanDayStr] = quantity
                historyUpdated = true
            end
        end

        local maxDay = 0
        for d, _ in pairs(priceData.h) do
            local dayNum = tonumber(d)
            if dayNum and dayNum > maxDay then maxDay = dayNum end
        end

        if incomingScanDay >= maxDay or priceData.m == 0 then
            priceData.m = price
            Debug("Updated Latest Price (m) for " .. itemLink .. " to " .. FormatMoney(price))
        elseif historyUpdated then
            Debug("Merged Historical Data for " .. itemLink .. " (Day " .. incomingScanDay .. ")")
        end

        if sender and (historyUpdated or incomingScanDay >= maxDay) then
            TrackSync(sender, 1)
            if not realmDB.ItemMetadata then realmDB.ItemMetadata = {} end
            
            local meta = realmDB.ItemMetadata[key]
            if not meta then
                meta = { days = {}, lastSource = sender, lastTime = time() }
                realmDB.ItemMetadata[key] = meta
            end
            if not meta.days then meta.days = {} end
            
            local isNewData = historyUpdated or (not priceData.h[scanDayStr])
            
            if not meta.days[scanDayStr] or isNewData then
                meta.days[scanDayStr] = MarketSync.PackMetaDay and MarketSync.PackMetaDay(sender, time()) or { source = sender, time = time() }
            end
            meta.lastSource = sender
            meta.lastTime = time()
            if MarketSync.InvalidateSyncContributorCache then
                MarketSync.InvalidateSyncContributorCache()
            end

            if MarketSync.AddToGuildIncoming then
                MarketSync.AddToGuildIncoming(key)
            end
        end

        if not realmDB.HistoryLog then realmDB.HistoryLog = {} end
        table.insert(realmDB.HistoryLog, 1, { link = itemLink, price = price, sender = sender or "Self", time = time() })
        if #realmDB.HistoryLog > 100 then table.remove(realmDB.HistoryLog) end

        if MarketSync.EvaluateNotificationsForRecord then
            MarketSync.EvaluateNotificationsForRecord(key, price, "main", sender)
        end
    end
end

function MarketSync.UpdateLocalNeutralDBByKey(key, price, day, quantity, sender, isLocalCapture, isVerified)
    local realmDB = MarketSync.GetRealmDB()
    if not realmDB.NeutralData then realmDB.NeutralData = {} end
    if not realmDB.NeutralMeta then realmDB.NeutralMeta = {} end

    local entry = realmDB.NeutralData[key]
    if not entry then
        entry = { m = 0, d = 0, q = 0, h = {}, l = {}, a = {} }
        realmDB.NeutralData[key] = entry
    end
    if not entry.h then entry.h = {} end
    if not entry.l then entry.l = {} end
    if not entry.a then entry.a = {} end

    local incomingDay = tonumber(day) or 0
    local incomingPrice = tonumber(price) or 0
    local incomingQty = tonumber(quantity) or 0
    if incomingPrice <= 0 then return end
    local verifiedCommit = isVerified == true or MarketSync._Protocol2CommitInProgress == true

    local dayStr = tostring(incomingDay)
    local curHigh = entry.h[dayStr]
    local curLow = entry.l[dayStr]
    local historyUpdated = false
    if not curHigh or incomingPrice > curHigh then
        entry.h[dayStr] = incomingPrice
        historyUpdated = true
    end
    if not curLow or incomingPrice < curLow then
        entry.l[dayStr] = incomingPrice
        historyUpdated = true
    end
    if incomingQty > (tonumber(entry.a[dayStr]) or 0) then
        entry.a[dayStr] = incomingQty
        historyUpdated = true
    end

    local isNewData = historyUpdated or (not curHigh)
    if incomingDay >= (tonumber(entry.d) or 0) then
        entry.d = incomingDay
        entry.m = incomingPrice
        entry.q = incomingQty
    end
    if isLocalCapture then
        entry.observedAt = time()
    end
    local verifiedAccepted = false
    local verifiedChanged = false
    if verifiedCommit and incomingDay >= (tonumber(entry.vd) or 0) then
        verifiedChanged = incomingDay > (tonumber(entry.vd) or 0)
            or incomingPrice ~= (tonumber(entry.vm) or 0)
            or incomingQty ~= (tonumber(entry.vq) or 0)
        entry.vd = incomingDay
        entry.vm = incomingPrice
        entry.vq = incomingQty
        verifiedAccepted = true
    end

    local meta = realmDB.NeutralMeta[key] or {}
    if verifiedCommit then
        meta.source = sender or "Swarm"
        meta.time = time()
        meta.state = "Complete"
    elseif not meta.time or isNewData then
        meta.source = sender or (isLocalCapture and "Personal" or "Unknown")
        meta.time = time()
        meta.state = "Observed"
    end
    realmDB.NeutralMeta[key] = meta
    if MarketSync.InvalidateSyncContributorCache then
        MarketSync.InvalidateSyncContributorCache()
    end

    if sender and sender ~= UnitName("player") then
        if not realmDB.NeutralSync then realmDB.NeutralSync = {} end
        if not realmDB.NeutralSync.SyncStats then realmDB.NeutralSync.SyncStats = {} end
        local stats = realmDB.NeutralSync.SyncStats[sender] or { count = 0, last = 0 }
        stats.count = (stats.count or 0) + 1
        stats.last = time()
        realmDB.NeutralSync.SyncStats[sender] = stats
    end

    if MarketSync.AddToNeutralIncoming then
        MarketSync.AddToNeutralIncoming(key)
    end

    if not MarketSync._Protocol2CommitInProgress and MarketSync.EvaluateNotificationsForRecord then
        MarketSync.EvaluateNotificationsForRecord(key, incomingPrice, "neutral", sender)
    end
    if verifiedCommit and (not verifiedAccepted or not verifiedChanged) then return nil, incomingDay, 0 end
    return incomingPrice, incomingDay, 0
end

function MarketSync.UpdateLocalNeutralDB(itemLink, price, day, quantity, sender, isLocalCapture)
    Auctionator.Utilities.DBKeyFromLink(itemLink, function(dbKeys)
        if not dbKeys or #dbKeys == 0 then return end
        MarketSync.UpdateLocalNeutralDBByKey(dbKeys[1], price, day, quantity, sender, isLocalCapture)
    end)
end

function MarketSync.UpdateLocalDB(itemLink, price, day, quantity, sender)
    if sender and IsBlocked(sender) then return end

    Auctionator.Utilities.DBKeyFromLink(itemLink, function(dbKeys)
        if not dbKeys or #dbKeys == 0 then return end
        local key = dbKeys[1]
        MarketSync.UpdateLocalDBByKey(key, price, day, quantity, sender)
    end)
end

-- ================================================================
-- PASSIVE SYNC (Advertisement-based)
-- ================================================================
local passiveTicker

function MarketSync.StartPassiveSync()
    if passiveTicker then passiveTicker:Cancel(); passiveTicker = nil end

    -- Use deterministic identity hash jitter on initial login (15s to 45s)
    -- to prevent dozens of guild members announcing at the exact same second on login/restart
    local localName = MarketSync.GetLocalSyncIdentity and MarketSync.GetLocalSyncIdentity() or UnitName("player") or "Player"
    local loginJitter = 15 + ((HashIdentity(localName) % 3000) / 100)

    C_Timer.After(loginJitter, function()
        if MarketSyncDB then
            MarketSync.SendAdvertisement()
            if MarketSync.SendNeutralAdvertisement then
                -- Stagger neutral advertisement by 6 seconds to avoid sending 2 frames in the same tick
                C_Timer.After(6, function()
                    if MarketSync.SendNeutralAdvertisement then
                        MarketSync.SendNeutralAdvertisement()
                    end
                end)
            end
        end
    end)

    -- Dynamic re-advertisement with randomized jitter (270s to 330s)
    -- Prevents periodic timer synchronization (thundering herd effect across large guilds)
    local function ScheduleNextPeriodicAdvertisement()
        local nextInterval = 270 + math.random(0, 60)
        passiveTicker = C_Timer.NewTimer(nextInterval, function()
            if MarketSyncDB then
                MarketSync.SendAdvertisement()
                if MarketSync.SendNeutralAdvertisement then
                    C_Timer.After(6, function()
                        if MarketSync.SendNeutralAdvertisement then
                            MarketSync.SendNeutralAdvertisement()
                        end
                    end)
                end
            end
            ScheduleNextPeriodicAdvertisement()
        end)
    end
    ScheduleNextPeriodicAdvertisement()
end

-- ================================================================
-- BULK BROADCAST (Manual Sync)
-- ================================================================
-- Manual broadcasts use the same verified, framed stream and guild-wide lane.
-- This later definition replaces the legacy RES loop above.
function MarketSync.BroadcastRecentData()
    if MarketSync.IsSyncBusy() then
        print("|cFFFF8800[MarketSync]|r Sync busy. The active guild broadcast must finish first.")
        SetTransientBlockedState("send/receive active")
        return false
    end
    if not MarketSync.CanSync() or not MarketSync.CanParticipateInData("M") then
        print("|cFFFF8800[MarketSync]|r Main auction-house sync is currently disabled.")
        return false
    end
    -- The framed stream sends MarketSync's own GuildData (FreezeTransferSource),
    -- so Auctionator is not needed. Requiring it blocked Broadcast on Forever,
    -- which scans natively without Auctionator.
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB or not (next(realmDB.GuildData or {}) or next(realmDB.PersonalData or {})) then
        print("|cFFFF8800[MarketSync]|r No scanned auction data to broadcast yet. Scan the Auction House first.")
        return false
    end

    local revision = MarketSync.GetMyLatestBucket()
    local scanTime = tonumber(MarketSync.GetRealmDB().SwarmTSF) or 0
    if revision <= 0 then
        print("|cFFFF8800[MarketSync]|r No verified main auction-house snapshot is available to broadcast.")
        return false
    end
    -- Manual sends join the same PULL election instead of bypassing the lane;
    -- two users clicking Broadcast at once therefore cannot create two dumps.
    local localIdentity = MarketSync.GetLocalSyncIdentity()
    return MarketSync.ScheduleDirectedPull("M", 0, localIdentity, revision, scanTime)
end

