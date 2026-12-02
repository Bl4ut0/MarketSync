// Sync market identity when the client exposes no realm name (Forever).
// A client with no realm name must still sync with peers in the same ruleset
// and faction, and must stay quiet instead of advertising "Unknown@...".
const fs = require('fs');
const path = require('path');
const { lua, lauxlib, lualib, to_luastring } = require('fengari');
const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
function run(code) {
  if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
    throw new Error(lua.lua_tojsstring(L, -1));
  }
}
run(`
  interface = 16001
  function GetBuildInfo() return "1.60.1", "70291", "", interface end
  C_ChatInfo = { RegisterAddonMessagePrefix = function() return 0 end }
  function CreateFrame()
    return { RegisterEvent = function() end, SetScript = function(self, name, fn) self[name] = fn end }
  end
  function UnitName() return "Local Person" end
  faction = "Horde"
  function UnitFactionGroup() return faction end
  -- Forever exposes no realm name.
  function GetNormalizedRealmName() return nil end
  function GetRealmName() return nil end
`);
run(fs.readFileSync(path.join(__dirname, '../MarketSync/Config.lua'), 'utf8'));

let passed = 0;
function test(name, code) {
  try { run(code); } catch (e) { console.error('FAIL ' + name + ': ' + e.message); process.exit(1); }
  console.log('PASS ' + name);
  passed++;
}

test('Before the ruleset is known the client stays quiet', `
  MarketSync.myRealm = nil
  assert(not MarketSync.HasSyncMarket(), "no realm name and no ruleset means no market yet")
  assert(MarketSync.GetSyncMarketRealm() == "Unknown@Horde")
  assert(not MarketSync.IsSameSyncMarketRealm("Unknown@Horde", nil), "Unknown never matches, even Unknown")
`);

test('With no realm name the ruleset is the sync market', `
  Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
  active = { [1] = true }
  C_GameRules = { IsGameRuleActive = function(rule) return active[rule] == true end }
  MarketSync.myRealm = nil
  assert(MarketSync.HasSyncMarket(), "ruleset flags give a market")
  assert(MarketSync.GetSyncRealmName() == "pvp")
  assert(MarketSync.GetSyncMarketRealm() == "pvp@Horde")
  -- A peer in the same ruleset and faction is accepted even though our realm name was never set.
  assert(MarketSync.IsSameSyncMarketRealm("pvp@Horde", MarketSync.myRealm), "same ruleset and faction syncs")
  assert(MarketSync.IsSameSyncMarketRealm("pvp@Horde", nil), "a missing local realm no longer rejects peers")
`);

test('Other rulesets and factions are still rejected', `
  assert(not MarketSync.IsSameSyncMarketRealm("pvp@Alliance", nil), "other faction")
  assert(not MarketSync.IsSameSyncMarketRealm("normal@Horde", nil), "other ruleset")
  assert(not MarketSync.IsSameSyncMarketRealm("", nil))
  assert(not MarketSync.IsSameSyncMarketRealm(nil, nil))
  active = { [2] = true }
  assert(MarketSync.GetSyncMarketRealm() == "roleplay@Horde", "ruleset follows the game rules")
  active = { [1] = true, [2] = true }
  assert(MarketSync.GetSyncMarketRealm() == "roleplaypvp@Horde")
  active = { [1] = true }
`);

test('An unknown faction means no sync market', `
  faction = "Neutral"
  assert(not MarketSync.HasSyncMarket(), "no faction, no market")
  assert(not MarketSync.IsSameSyncMarketRealm("pvp@Horde", nil))
  faction = "Horde"
`);

test('A client that does expose a realm name keeps using it', `
  function GetNormalizedRealmName() return "Nightslayer" end
  MarketSync.myRealm = nil
  assert(MarketSync.GetSyncMarketRealm() == "Nightslayer@Horde")
  assert(MarketSync.IsSameSyncMarketRealm("Nightslayer@Horde", nil))
  assert(not MarketSync.IsSameSyncMarketRealm("Dreamscythe@Horde", nil))
`);

console.log(`All ${passed} sync market identity tests passed.`);
