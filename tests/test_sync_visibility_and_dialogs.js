// Regression tests for guild sync visibility, peer discovery/TTL,
// ComputeFreshness/IsTargetFresher parity, and lazy Settings dialog wiring.
const fs = require('fs');
const path = require('path');
const { lua, lauxlib, to_luastring, to_jsstring } = require('fengari');
const { createLuaEnv } = require('./test_sync_network_load');

const marketSyncDir = path.resolve(__dirname, '../MarketSync');

function run(L, code, label) {
  if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
    throw new Error((label ? label + ': ' : '') + to_jsstring(lua.lua_tostring(L, -1)));
  }
}

let passed = 0;
function test(name, fn) {
  try {
    fn();
    console.log('PASS ' + name);
    passed++;
  } catch (err) {
    console.error('FAIL ' + name + ': ' + err.message);
    process.exit(1);
  }
}

function makeForeverEnv() {
  const L = createLuaEnv(`
    clock = 1797280000
    time = function() return clock end
    GetTime = function() return clock end
    interface = 16001
    GetBuildInfo = function() return "1.60.1", "71346", "", interface end
    GetNormalizedRealmName = function() return nil end
    GetRealmName = function() return nil end
    Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
    C_GameRules = { IsGameRuleActive = function(r) return r == 1 end }
    UnitName = function() return "Blauto", "Theblind" end
    UnitFullName = function() return "Blauto", "Theblind" end
    UnitFactionGroup = function() return "Horde" end
    strsplit = function(sep, str)
      local out, i = {}, 1
      str = tostring(str or "")
      while true do
        local s, e = string.find(str, sep, i, true)
        if not s then out[#out + 1] = string.sub(str, i); break end
        out[#out + 1] = string.sub(str, i, s - 1)
        i = e + 1
      end
      return table.unpack(out)
    end
    scheduled = {}
    C_Timer.After = function(delay, fn) scheduled[#scheduled + 1] = { at = clock + delay, fn = fn } end
    C_Timer.NewTimer = function(delay, fn)
      local handle = { cancelled = false }
      function handle:Cancel() self.cancelled = true end
      scheduled[#scheduled + 1] = { at = clock + delay, fn = function() if not handle.cancelled then fn() end end }
      return handle
    end
    C_Timer.NewTicker = function(interval, fn) return { Cancel = function() end } end
    local origCreateFrame = CreateFrame
    createdFrames = {}
    CreateFrame = function(...)
      local f = origCreateFrame(...)
      createdFrames[#createdFrames + 1] = f
      return f
    end
  `);
  for (const file of ['Config.lua', 'Sync.lua', 'Chat.lua']) {
    run(L, fs.readFileSync(path.join(marketSyncDir, file), 'utf8'), file);
  }
  run(L, `
    MarketSync.InitializeDB()
    MarketSync.myRealm = MarketSync.GetAuctionRealm()
    chatFrame = nil
    for _, f in ipairs(createdFrames) do
      if f.scripts and f.scripts.OnEvent then chatFrame = f end
    end
    assert(chatFrame, "Chat.lua event frame not found")
  `);
  return L;
}

test('Market mismatch logs diagnostic event and surfaces same-faction missing-realm peers without crossing playsets', () => {
  const L = makeForeverEnv();
  run(L, `
    logs = {}
    swarmUpdates = {}
    MarketSync.LogNetworkEvent = function(msg) logs[#logs + 1] = msg end
    MarketSync.UpdateSwarmUI = function(name, status) swarmUpdates[#swarmUpdates + 1] = { name = name, status = status } end
    MarketSync.ScheduleDirectedPull = function() error("must never pull from mismatched market") end

    -- Guildmate on pre-3101594 Forever build sending Unknown@Horde
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;Unknown@Horde;998489;5000;0.9.8-rc2;1797280000;2;READY", "GUILD", "OldPeer Surname")
    assert(#logs == 1 and logs[1]:find("Market Mismatch", 1, true), "expected Market Mismatch log")
    assert(#swarmUpdates == 1 and swarmUpdates[1].name == "OldPeer Surname"
      and swarmUpdates[1].status == "Update Required (No Realm)",
      "same-faction missing-realm peer must surface in Swarm Queue")

    -- Rate-limited: repeat within 60s should not spam Network Event Log
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;Unknown@Horde;998489;5000;0.9.8-rc2;1797280000;2;READY", "GUILD", "OldPeer Surname")
    assert(#logs == 1, "mismatch log must be rate-limited per sender")

    -- Empty realm "@Horde" also surfaces as Update Required (No Realm)
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;@Horde;998489;5000;0.9.8-rc2;1797280000;2;READY", "GUILD", "BlankPeer Surname")
    assert(#logs == 2 and swarmUpdates[#swarmUpdates].name == "BlankPeer Surname"
      and swarmUpdates[#swarmUpdates].status == "Update Required (No Realm)")

    -- Opposite faction and different playset log mismatch but NEVER enter Swarm Queue
    local beforeSwarm = #swarmUpdates
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;pvp@Alliance;998489;5000;0.9.8-rc2;1797280000;2;READY", "GUILD", "AlliancePeer")
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;normal@Horde;998489;5000;0.9.8-rc2;1797280000;2;READY", "GUILD", "NormalPeer")
    assert(#swarmUpdates == beforeSwarm, "cross-faction or other-playset peers must not enter Swarm Queue")
    assert(#logs == 4, "cross-faction/playset mismatches should still log once")
  `);
});

test('First-seen peer triggers bounded presence ADV reply, and busy-suppressed ADV retries', () => {
  const L = makeForeverEnv();
  run(L, `
    MarketSync.SwarmPeers = {}
    MarketSync.UpdateSwarmUI = function(name, status)
      MarketSync.SwarmPeers[name] = { status = status, time = clock }
    end
    local db = MarketSync.GetRealmDB()
    db.LatestBucket = 998500
    db.SwarmTSF = clock
    scheduled = {}

    -- Newly seen peer with older data triggers a jittered presence reply
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;pvp@Horde;998400;10;0.9.8-rc2;1797270000;2;READY", "GUILD", "Newcomer One")
    assert(#scheduled == 1, "first-seen peer should schedule a presence reply ADV")
    assert(scheduled[1].at >= clock + 2 and scheduled[1].at <= clock + 10.1, "reply should be jittered 2-10s")

    -- Second newcomer while retry is pending must not stack another timer
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;pvp@Horde;998400;10;0.9.8-rc2;1797270000;2;READY", "GUILD", "Newcomer Two")
    assert(#scheduled == 1, "presence replies must coalesce")

    -- Fire the scheduled reply, then verify 60s cooldown suppresses immediate repeat replies
    clock = scheduled[1].at
    table.remove(scheduled, 1).fn()
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      "ADV;pvp@Horde;998400;10;0.9.8-rc2;1797270000;2;READY", "GUILD", "Newcomer Three")
    assert(#scheduled == 0, "60s presence reply cooldown must prevent ADV storms")

    -- Busy-suppressed ADV schedules a retry instead of being dropped for 5 minutes
    clock = clock + 120
    MarketSync.RxCount = 5
    assert(MarketSync.IsSyncBusy())
    MarketSync.SendAdvertisement()
    assert(#scheduled == 1 and scheduled[1].at == clock + 20, "busy ADV must reschedule a 20s retry")
  `);
});

test('Same-bucket larger full scan and sparse bootstrap transfers commit instead of being discarded on BEGIN', () => {
  const L = makeForeverEnv();
  run(L, `
    local day = 20801
    local bucket = day * 48 + 10
    local db = MarketSync.GetRealmDB()
    -- Local player searched 1 item slightly AFTER peer finished a full scan in the same 30-min bucket
    db.PersonalData["100"] = { m = 500, d = day, latestBucket = bucket, h = { [tostring(day)] = "10:dw:1" }, vh = { [tostring(day)] = "10:dw:1" } }
    db.LatestBucket = bucket
    db.SwarmTSF = 1797280500

    -- Peer advertises same bucket, older scanTime, but 50 items (more than our 1)
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", MarketSync.PREFIX,
      string.format("ADV;pvp@Horde;%d;50;0.9.8-rc2;%d;2;READY", bucket, 1797280100),
      "GUILD", "FullScanner Peer")

    local dataPrefix = MarketSync.DATA_PREFIXES[1]
    local sess = "s1"
    -- Peer streams BEGIN -> DATA -> END for item 200
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", dataPrefix,
      string.format("BEGIN;%s;M;pvp@Horde;%s;%s;%s;2;0.9.8-rc2",
        sess, MarketSync.ToBase36(bucket), MarketSync.ToBase36(bucket), MarketSync.ToBase36(1797280100)),
      "GUILD", "FullScanner Peer")
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", dataPrefix,
      string.format("DATA;%s;1;M;s200_%s_10:2s:5", sess, MarketSync.ToBase36(day)),
      "GUILD", "FullScanner Peer")
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", dataPrefix,
      string.format("END;%s;M;1;1;%s;%s;%s",
        sess, MarketSync.ToBase36(bucket), MarketSync.ToBase36(bucket), MarketSync.ToBase36(1797280100)),
      "GUILD", "FullScanner Peer")

    assert(db.GuildData["200"] and db.GuildData["200"].m == 100,
      "same-bucket fuller scan must commit instead of being discarded by IsTargetFresher")
    assert(db.SwarmTSF == 1797280500, "local newer SwarmTSF must not move backwards")
  `);
});

test('Swarm Queue retains peers up to 420s (> max 330s ADV period) and expires after 420s', () => {
  const source = fs.readFileSync(path.join(marketSyncDir, 'UI_Monitor.lua'), 'utf8');
  const start = source.indexOf('MarketSync.SwarmPeers = {}');
  const end = source.indexOf('-- TASK MANAGER: background scanner', start);
  const scheduler = source.slice(source.indexOf('local RenderSwarmUI'), source.indexOf('local CACHE_LOG_TAGS'));
  const swarmLogic = scheduler + source.slice(start, end).replace(/-- =+\s*$/, '');
  const L = createLuaEnv(`
    clock = 2000
    time = function() return clock end
    scheduled = {}
    C_Timer.After = function(_, fn) scheduled[#scheduled + 1] = fn end
    earlyNetworkLogs, earlyCacheLogs = {}, {}
    MonitorFrame = {
      shown = true,
      IsShown = function(self) return self.shown end,
      logScroll = { AddMessage = function() end },
      cacheScroll = { AddMessage = function() end },
      swarmText = { entries = {}, Clear = function(self) self.entries = {} end, AddMessage = function(self, m) self.entries[#self.entries + 1] = m end },
    }
  `);
  run(L, swarmLogic + `
    MarketSync.UpdateSwarmUI("Guildie", "Ready")
    clock = 2325 -- 325s elapsed (would have expired at old 300s TTL)
    RenderSwarmUI()
    assert(MarketSync.SwarmPeers["Guildie"] ~= nil, "peer must survive a 325s periodic ADV interval")
    clock = 2421 -- 421s elapsed (> 420s TTL)
    RenderSwarmUI()
    assert(MarketSync.SwarmPeers["Guildie"] == nil, "silent peer must expire after 420s")

    -- Active transfer peers stay alive via TouchSwarmPeer and active-lane protection past 420s
    MarketSync.UpdateSwarmUI("Whacking Day", "Sending")
    MarketSync.UpdateSwarmUI("LocalPlayer", "Receiving")
    MarketSync.GetSyncTaskStatus = function() return { inbound = true, outbound = false } end
    clock = 2900 -- 479s elapsed (> 420s TTL)
    RenderSwarmUI()
    assert(MarketSync.SwarmPeers["Whacking Day"] ~= nil and MarketSync.SwarmPeers["Whacking Day"].status == "Sending",
      "active sender must not be purged after 420s during an active transfer")
    MarketSync.TouchSwarmPeer("Whacking Day", "Sending")
    assert(MarketSync.SwarmPeers["Whacking Day"].time == 2900, "TouchSwarmPeer refreshes timestamp")
  `);
});

test('Protocol 2 DATA frames count actual records (not chunks) and incoming RxBytes/RxFrames', () => {
  const L = makeForeverEnv();
  run(L, `
    local db = MarketSync.GetRealmDB()
    local day = MarketSync.GetCurrentScanDay()
    local bucket = day * 48 + 10
    db.GuildData = {}
    db.PersonalData = {}
    db.LatestBucket = bucket - 2
    db.SwarmTSF = 1000
    MarketSync.RxBytes = 0
    MarketSync.RxFrames = 0
    MarketSync.RxRecordsTotal = 0

    local sess = "rxcounttest"
    local dataPrefix = MarketSync.DATA_PREFIXES[1]
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", dataPrefix,
      string.format("BEGIN;%s;M;pvp@Horde;%s;%s;%s;2;0.9.8-rc5",
        sess, MarketSync.ToBase36(bucket - 2), MarketSync.ToBase36(bucket), MarketSync.ToBase36(2000)),
      "GUILD", "Whacking Day")
    assert(MarketSync.RxCount == 0 and MarketSync.RxChunks == 0, "BEGIN resets RxCount and RxChunks")

    local chunkPayload = string.format("s101_%s_10:a:1,s102_%s_10:b:2,s103_%s_10:c:3",
      MarketSync.ToBase36(day), MarketSync.ToBase36(day), MarketSync.ToBase36(day))
    chatFrame.scripts.OnEvent(chatFrame, "CHAT_MSG_ADDON", dataPrefix,
      string.format("DATA;%s;1;M;%s", sess, chunkPayload),
      "GUILD", "Whacking Day")

    assert(MarketSync.RxChunks == 1, "RxChunks should be 1, got " .. tostring(MarketSync.RxChunks))
    assert(MarketSync.RxCount == 3, "RxCount should reflect 3 actual records (not 1 chunk), got " .. tostring(MarketSync.RxCount))
    assert(MarketSync.RxRecordsTotal == 3, "RxRecordsTotal should accumulate 3 records")
    assert(MarketSync.RxBytes > #chunkPayload, "RxBytes should track incoming MarketSync addon bytes")
    assert(MarketSync.RxFrames >= 2, "RxFrames should count incoming MarketSync addon frames")

    local task = MarketSync.GetSyncTaskStatus()
    assert(task.inbound == true and task.receivedItems == 3 and task.receivedChunks == 1,
      "GetSyncTaskStatus must expose inbound records and chunks")
  `);
});

test('ShowSmartRulesDialog and ShowUserManagementDialog are exported before CreateMainFrame runs', () => {
  const source = fs.readFileSync(path.join(marketSyncDir, 'UI_Main.lua'), 'utf8');
  assert(source.includes('\nfunction MarketSync.ShowSmartRulesDialog()'),
    'ShowSmartRulesDialog must be defined at top level of UI_Main.lua');
  assert(source.includes('\nfunction MarketSync.ShowUserManagementDialog()'),
    'ShowUserManagementDialog must be defined at top level of UI_Main.lua');
  assert(!source.includes('    function MarketSync.ShowSmartRulesDialog()'),
    'ShowSmartRulesDialog must not be shadowed inside CreateMainFrame');
  assert(!source.includes('    function MarketSync.ShowUserManagementDialog()'),
    'ShowUserManagementDialog must not be shadowed inside CreateMainFrame');
});

test('MSyncVer update channel broadcasts client versions across channels and only notifies on stable releases', () => {
  const L = makeForeverEnv();
  run(L, `
    localVersion = "0.9.7"
    MarketSync.GetAddOnMetadata = function(_, field)
      if field == "Version" then return localVersion end
      return ""
    end
    inGuild, inGroup, inRaid = false, true, false
    IsInGuild = function() return inGuild end
    IsInGroup = function() return inGroup end
    IsInRaid = function() return inRaid end
    sentMessages = {}
    C_ChatInfo.SendAddonMessage = function(prefix, msg, channel)
      sentMessages[#sentMessages + 1] = { prefix = prefix, msg = msg, channel = channel }
      return 0
    end
    printed = {}
    print = function(msg) printed[#printed + 1] = tostring(msg) end

    local function dispatch(event, ...)
      chatFrame.scripts.OnEvent(chatFrame, event, ...)
    end

    -- 1. Prerelease detection & SemVer comparisons
    assert(MarketSync.IsPrereleaseVersion("0.9.8-rc3") == true)
    assert(MarketSync.IsPrereleaseVersion("0.9.9-beta1") == true)
    assert(MarketSync.IsPrereleaseVersion("1.0.0-alpha2") == true)
    assert(MarketSync.IsPrereleaseVersion("0.9.8") == false)
    assert(MarketSync.CompareAddonVersions("0.9.8", "0.9.8-rc3") == 1, "Stable release must outrank its RC")
    assert(MarketSync.ShouldNotifyAddonUpdate("0.9.8-rc3", "0.9.7") == false, "RC must never trigger update notice")
    assert(MarketSync.ShouldNotifyAddonUpdate("0.9.9-beta1", "0.9.7") == false, "Beta must never trigger update notice")
    assert(MarketSync.ShouldNotifyAddonUpdate("99.0.0", "0.9.7") == false, "Spoofed distant major version must be rejected")
    assert(MarketSync.ShouldNotifyAddonUpdate("0.9.8", "0.9.7") == true, "Newer stable release must notify")
    assert(MarketSync.ShouldNotifyAddonUpdate("0.9.8", "0.9.8-rc3") == true, "Final release must notify RC testers")

    -- 2. Beta/RC client broadcasts its own version on MSyncVer (PARTY even without guild) and respects cooldown
    localVersion = "0.9.8-rc3"
    sentMessages = {}
    assert(MarketSync.BroadcastVersionPing() == 1, "Should send 1 version ping to PARTY when not in guild")
    assert(sentMessages[1].prefix == "MSyncVer" and sentMessages[1].channel == "PARTY")
    assert(sentMessages[1].msg == "VER;0.9.8-rc3;" .. tostring(MarketSync.SYNC_PROTOCOL_REVISION) .. ";", "Beta client must advertise its own version ID, got " .. tostring(sentMessages[1].msg))
    assert(MarketSync.BroadcastVersionPing() == 0, "Immediate repeat ping on same channel must be rate-limited")

    -- 3. Receiving MSyncVer on PARTY (no guild): prerelease peer NEVER notifies
    localVersion = "0.9.7"
    printed = {}
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.8-rc3;2;", "PARTY", "Tester-Realm")
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.9-beta2;2;", "PARTY", "BetaGuy-Realm")
    assert(MarketSync.PeerVersions["Tester-Realm"] == "0.9.8-rc3", "Peer version should still be tracked")
    assert(MarketSync.UpdateAvailableVersion == nil, "Prerelease versions must never set UpdateAvailableVersion")
    assert(#printed == 0, "Prerelease versions must never print update notifications")

    -- 4. Receiving a real stable release (0.9.8) notifies ONCE
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.8;2;0.9.8", "PARTY", "ReleaseUser-Realm")
    assert(MarketSync.UpdateAvailableVersion == "0.9.8", "Stable release 0.9.8 must set UpdateAvailableVersion")
    assert(#printed == 1 and printed[1]:find("v0.9.8", 1, true), "Stable release must notify once in chat")
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.8;2;0.9.8", "RAID", "ReleaseUser2-Realm")
    assert(#printed == 1, "Duplicate notifications for the same version must be suppressed")

    -- 5. Viral relay of a newer stable release (0.9.9) requires 2 distinct senders
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.8-rc3;2;0.9.9", "PARTY", "RelayA-Realm")
    assert(MarketSync.UpdateAvailableVersion == "0.9.8", "Single unverified relay must not notify")
    dispatch("CHAT_MSG_ADDON", "MSyncVer", "VER;0.9.8-rc3;2;0.9.9", "PARTY", "RelayB-Realm")
    assert(MarketSync.UpdateAvailableVersion == "0.9.9", "Two distinct relays must propagate newer stable release")
    assert(#printed == 2 and printed[2]:find("v0.9.9", 1, true))

    -- 6. Guild sync NotePeerSyncVersion also never notifies for beta/RC peers
    localVersion = "0.9.7"
    MarketSync.NewerAddonVersionSeen = nil
    MarketSync.UpdateAvailableVersion = nil
    printed = {}
    MarketSync.NotePeerSyncVersion("0.9.9-beta1", 2, "GuildBeta")
    assert(MarketSync.UpdateAvailableVersion == nil and #printed == 0, "Guild ADV from beta peer must not notify")
  `);
});

function assert(cond, msg) {
  if (!cond) throw new Error(msg || 'Assertion failed');
}

console.log(`All ${passed} sync visibility & dialog regression tests passed.`);
