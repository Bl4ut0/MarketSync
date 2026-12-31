// Protocol 3 compact wire format, Base-82 codec, and P2/P3 negotiation tests.
const path = require('path');
const { createAddonSim } = require('./wow_addon_sim');

const ROOT = path.resolve(__dirname, '..');
let passed = 0;

function createSim() {
  const sim = createAddonSim({ flavor: 'forever', interface: 16001 });
  sim.run(`
    A_Admin.realm = "CAMWOWUS2Realm6PvP"
    A_Admin.faction = "Horde"
    A_Admin.guild = "Wolves"
    IsInGuild = function() return true end
    collectgarbage = function() return 0 end
    local function Stub() return setmetatable({}, { __index = function() return function() return Stub() end end }) end
    LibStub = function() return Stub() end
    ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } }
    AuctionFrame = CreateFrame("Frame", "AuctionFrame", UIParent)
  `, 'stubs');
  sim.loadToc(path.join(ROOT, 'MarketSync/MarketSync.toc'));
  sim.run(`
    A_Admin.FireEvent("ADDON_LOADED", "MarketSync")
    A_Admin.FireEvent("PLAYER_LOGIN")
    MarketSync.InitializeDB()
    MarketSync.myRealm = MarketSync.GetAuctionRealm()
  `, 'init');
  return sim;
}

function test(name, fn) {
  try { fn(); } catch (e) { console.error('FAIL ' + name + ': ' + e.message); process.exit(1); }
  console.log('PASS ' + name);
  passed++;
}

test('Base-82 codec round-trips numbers and excludes all delimiters and WoW escape chars', () => {
  const sim = createSim();
  sim.run(`
    local cases = { 0, 1, 81, 82, 10025, 198432, 9999999, 1798759714 }
    for _, n in ipairs(cases) do
      local enc = MarketSync.ToBase82(n)
      assert(type(enc) == "string" and #enc > 0, "encoded empty for " .. tostring(n))
      assert(not enc:find("[;,.:_@~|\\\\\\\"'%s]"), "unsafe char in encoded: " .. enc)
      local dec = MarketSync.FromBase82(enc)
      assert(dec == n, string.format("round-trip failed for %d -> %s -> %s", n, enc, tostring(dec)))
    end
    assert(MarketSync.ToBase82(-1) == nil, "negative rejected")
    assert(MarketSync.FromBase82("") == nil, "empty rejected")
    assert(MarketSync.FromBase82("abc|def") == nil, "WoW escape char rejected")
    assert(MarketSync.FromBase82("abc,def") == nil, "delimiter rejected")
  `, 'base82');
});

test('IsPeerDataCompatible accepts protocol 2 and 3 and rejects others', () => {
  const sim = createSim();
  sim.run(`
    assert(MarketSync.SYNC_PROTOCOL_REVISION == 3, "advertised protocol is 3")
    assert(MarketSync.IsPeerDataCompatible("0.9.8-rc5", 2) == true, "accepts p2")
    assert(MarketSync.IsPeerDataCompatible("0.9.8-rc5", 3) == true, "accepts p3")
    assert(MarketSync.IsPeerDataCompatible("0.9.8-rc5", 1) == false, "rejects p1")
    assert(MarketSync.IsPeerDataCompatible("0.9.8-rc5", 4) == false, "rejects p4")
    assert(MarketSync.IsPeerDataCompatible("0.9.8-rc5", 0) == false, "rejects p0")
  `, 'compat');
});

test('Protocol 3 Main AH transfer round-trips base + suffix items and uses far fewer bytes than Protocol 2', () => {
  const sim = createSim();
  sim.run(`
    local function Seed()
      local db = MarketSync.GetRealmDB()
      db.PersonalData = {}
      db.GuildData = {}
      local day = MarketSync.GetCurrentScanDay()
      local offset = 12
      local rev = day * 48 + offset
      db.LatestBucket = rev
      db.SwarmTSF = 1798759714
      for i = 1, 60 do
        local id = 10000 + i * 2
        local price = 15000 + i * 137
        local qty = i % 15 + 1
        local h = string.format("%d:%s:%s", offset, MarketSync.ToBase36(price), MarketSync.ToBase36(qty))
        local hOld = string.format("%d:%s:%s,%s", offset - 1, MarketSync.ToBase36(price + 500), MarketSync.ToBase36(qty), h)
        db.PersonalData[tostring(id)] = { m = price, d = day, latestBucket = rev, h = { [tostring(day)] = hOld }, vh = { [tostring(day)] = hOld }, observedAt = 1798759714 }
      end
      db.PersonalData["p:10500:42"] = { m = 99999, d = day, latestBucket = rev, h = { [tostring(day)] = "12:" .. MarketSync.ToBase36(99999) .. ":1" }, vh = { [tostring(day)] = "12:" .. MarketSync.ToBase36(99999) .. ":1" }, observedAt = 1798759714 }
      return rev
    end

    local function Capture(protocol)
      local rev = Seed()
      local sent = {}
      C_ChatInfo.SendAddonMessage = function(prefix, msg, channel)
        sent[#sent + 1] = { prefix = prefix, msg = msg, channel = channel }
        return Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or true
      end
      local me = MarketSync.GetLocalSyncIdentity()
      assert(MarketSync.StartDirectedBroadcast("M", 0, rev, 1798759714, me, "Buddy-CAMWOWUS2Realm6PvP", protocol) == true)
      for _ = 1, 300 do
        A_Admin.AdvanceTime(0.4)
        if not MarketSync.GetSyncTaskStatus().outbound then break end
      end
      return sent
    end

    local p3 = Capture(3)
    local p2 = Capture(2)

    local d3Frames, d3Bytes = 0, 0
    for _, f in ipairs(p3) do
      if f.msg:sub(1, 3) == "D3;" then d3Frames = d3Frames + 1; d3Bytes = d3Bytes + #f.msg end
    end
    local d2Frames, d2Bytes = 0, 0
    for _, f in ipairs(p2) do
      if f.msg:sub(1, 5) == "DATA;" then d2Frames = d2Frames + 1; d2Bytes = d2Bytes + #f.msg end
    end
    if d3Frames == 0 then
      local dump = {}
      for i, f in ipairs(p3) do dump[i] = tostring(f.msg):sub(1, 60) end
      error("expected D3 frames; got " .. #p3 .. " frames: " .. table.concat(dump, " || "))
    end
    assert(d2Frames > 0, "expected DATA frames")
    assert(d3Bytes < d2Bytes, string.format("expected P3 (%d B) < P2 (%d B)", d3Bytes, d2Bytes))
    print(string.format("  [Benchmark 61 items] P2: %d frames (%d B) -> P3: %d frames (%d B) = %.1f%% smaller",
      d2Frames, d2Bytes, d3Frames, d3Bytes, (1 - d3Bytes / d2Bytes) * 100))

    -- Now simulate a fresh receiver ingesting every P3 frame.
    local db = MarketSync.GetRealmDB()
    db.PersonalData = {}
    db.GuildData = {}
    db.LatestBucket = 0
    db.SwarmTSF = 0
    for _, f in ipairs(p3) do
      A_Admin.FireEvent("CHAT_MSG_ADDON", f.prefix, f.msg, "GUILD", "Broadcaster-CAMWOWUS2Realm6PvP")
    end
    assert(db.GuildData["10002"] and db.GuildData["10002"].m == 15137, "base item 10002 committed with exact price")
    assert(db.GuildData["10120"] and db.GuildData["10120"].m == 15000 + 60 * 137, "last base item 10120 committed")
    assert(db.GuildData["p:10500:42"] and db.GuildData["p:10500:42"].m == 99999, "suffix item p:10500:42 committed")
  `, 'roundtrip');
});

test('Mixed P2/P3 guild falls back cleanly to Protocol 2 when a recent peer advertises Protocol 2', () => {
  const sim = createSim();
  sim.run(`
    local db = MarketSync.GetRealmDB()
    db.PersonalData = {}
    local day = MarketSync.GetCurrentScanDay()
    local rev = day * 48 + 12
    db.LatestBucket = rev
    db.SwarmTSF = 1798759714
    db.PersonalData["10002"] = { m = 5000, d = day, latestBucket = rev, h = { [tostring(day)] = "12:" .. MarketSync.ToBase36(5000) .. ":1" }, vh = { [tostring(day)] = "12:" .. MarketSync.ToBase36(5000) .. ":1" }, observedAt = 1798759714 }
    MarketSync.NoteSyncPeerBaseline("M", "OldClient-CAMWOWUS2Realm6PvP", rev - 10, 2)
    local sent = {}
    C_ChatInfo.SendAddonMessage = function(prefix, msg)
      sent[#sent + 1] = msg
      return Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or true
    end
    local me = MarketSync.GetLocalSyncIdentity()
    assert(MarketSync.StartDirectedBroadcast("M", 0, rev, 1798759714, me, "NewClient-CAMWOWUS2Realm6PvP", 3) == true)
    for _ = 1, 50 do
      A_Admin.AdvanceTime(0.4)
      if not MarketSync.GetSyncTaskStatus().outbound then break end
    end
    assert(sent[1]:find(";2;"), "BEGIN negotiated down to p2: " .. tostring(sent[1]))
    assert(sent[2]:sub(1, 5) == "DATA;", "emitted P2 DATA frame: " .. tostring(sent[2]))
  `, 'negotiate_fallback');
});

console.log(`All ${passed} Protocol 3 tests passed.`);
