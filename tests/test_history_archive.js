// Load-on-demand history archive (MarketSyncHistory): older days move out of
// MarketSync's own saved data when Analytics loads the archive, and Analytics
// still sees the full history.
const fs = require('fs');
const path = require('path');
const { createAddonSim } = require('./wow_addon_sim');

const ROOT = path.resolve(__dirname, '..');
let passed = 0;

const sim = createAddonSim({ flavor: 'anniversary', interface: 20505 });
sim.run(`
  A_Admin.realm = "Nightslayer"
  A_Admin.faction = "Horde"
  local function Stub() return setmetatable({}, { __index = function() return function() return Stub() end end }) end
  LibStub = function() return Stub() end
  ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" } }
  AuctionFrame = CreateFrame("Frame", "AuctionFrame", UIParent)
`, 'stubs');
sim.loadToc(path.join(ROOT, 'MarketSync/MarketSync.toc'));
const historySource = fs.readFileSync(path.join(ROOT, 'MarketSyncHistory/History.lua'), 'utf8');
sim.run(`
  A_Admin.FireEvent("ADDON_LOADED", "MarketSync")
  A_Admin.FireEvent("PLAYER_LOGIN")
  MarketSync.InitializeDB()
  HistoryChunk = assert(load([====[${historySource}]====], '@History.lua'))
  historyLoads = 0
  C_AddOns = C_AddOns or {}
  C_AddOns.LoadAddOn = function(name)
    if name ~= "MarketSyncHistory" then return false end
    historyLoads = historyLoads + 1
    HistoryChunk("MarketSyncHistory", {})
    A_Admin.FireEvent("ADDON_LOADED", "MarketSyncHistory")
    return true
  end
  today = 20714
  MarketSync.GetCurrentScanDay = function() return today end
  MarketSyncDB.HistoryKept = "full"
  local db = MarketSync.GetRealmDB()
  db.PersonalData["4471"] = { m = 5, d = today, latestBucket = today * 48 + 5, h = {
    ["20714"] = "5:b4:a",           -- today: stays
    ["20699"] = "D:2s:30:2v:4",     -- 15 days ago: archived (past Full's 14 hot days)
    ["W_2952"] = "W:10:20:15:10",   -- weekly summary: archived
  }, vh = { ["20714"] = "5:b4:a" } }
  db.GuildData = db.GuildData or {}
  db.GuildData["4471"] = { m = 6, d = today, h = { ["20690"] = "D:1:2:1:1", ["20713"] = "3:5:1" }, vh = {} }
`, 'setup');

function test(name, chunk) {
  try { sim.run(chunk, name); } catch (e) { console.error('FAIL ' + name + ': ' + e.message); process.exit(1); }
  console.log('PASS ' + name);
  passed++;
}

test('The archive stays out of memory until something loads it', `
  assert(not MarketSync.IsHistoryArchiveLoaded(), "not loaded at login")
  assert(historyLoads == 0)
  local before = MarketSync.GetItemHistory("4471")
  assert(#before > 0, "Analytics history works before the archive exists")
`);

test('Loading moves older days out of the main saved data', `
  assert(MarketSync.LoadHistoryArchive(), "loads on request")
  assert(MarketSync.IsHistoryArchiveLoaded() and historyLoads == 1)
  A_Admin.AdvanceTime(2)
  local db = MarketSync.GetRealmDB()
  local p = db.PersonalData["4471"]
  assert(p.h["20714"] == "5:b4:a", "today stays in the main saved data")
  assert(p.h["20699"] == nil and p.h["W_2952"] == nil, "older days left the main saved data")
  assert(p.vh["20714"] == "5:b4:a", "sync history is never moved")
  assert(db.GuildData["4471"].h["20690"] == nil and db.GuildData["4471"].h["20713"] == "3:5:1", "guild rows follow the same rule")
  local realm = MarketSync.GetFactionRealmKey()
  local archived = MarketSyncHistoryDB.realms[realm].PersonalData["4471"].h
  assert(archived["20699"] == "D:2s:30:2v:4" and archived["W_2952"] == "W:10:20:15:10", "older days are in the archive")
  assert(MarketSync.LoadHistoryArchive() and historyLoads == 1, "loading again does nothing")
`);

test('Analytics still sees the full history', `
  local history = MarketSync.GetItemHistory("4471")
  local days = {}
  for _, point in ipairs(history) do days[point.day] = true end
  assert(days[20714] and days[20699], "recent and archived days both appear")
  assert(days[2952 * 7], "archived weekly summary appears")
`);

test('Retention also trims the archive', `
  MarketSyncDB.HistoryKept = "light"
  MarketSync.DownsampleRetention()
  local realm = MarketSync.GetFactionRealmKey()
  local store = MarketSyncHistoryDB.realms[realm].PersonalData
  assert(store["4471"] == nil or (store["4471"].h["20699"] == nil and store["4471"].h["W_2952"] == nil),
    "Light drops archived days older than 30 days")
  MarketSyncDB.HistoryKept = "full"
`);

console.log(`All ${passed} history archive tests passed.`);
