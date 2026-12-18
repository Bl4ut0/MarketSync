// Automated test suite for MarketSync Provider abstraction and Auctionator decoupling
const fs = require('fs');
const path = require('path');
const candidateDeps = [
  path.resolve(__dirname, '../node_modules'),
  path.resolve(__dirname, '../../ItemRack-Forever/node_modules'),
];
const deps = candidateDeps.find(p => fs.existsSync(p)) || candidateDeps[0];
const luaparse = require(path.join(deps, 'luaparse'));
const { lua, lauxlib, lualib, to_luastring } = require(path.join(deps, 'fengari'));

const marketSyncDir = path.resolve(__dirname, '../MarketSync');
const providerLua = fs.readFileSync(path.join(marketSyncDir, 'Provider.lua'), 'utf8');
const auctionatorProviderLua = fs.readFileSync(path.join(marketSyncDir, 'Providers/AuctionatorProvider.lua'), 'utf8');
const foreverProviderLua = fs.readFileSync(path.join(marketSyncDir, 'Providers/ForeverProvider.lua'), 'utf8');
const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');

let passed = 0;
function test(name, fn) {
  try {
    fn();
    console.log(`PASS ${name}`);
    passed++;
  } catch (err) {
    console.error(`FAIL ${name}: ${err.message}`);
    process.exit(1);
  }
}

function createLuaState(setupLua) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);

  const mockEnv = `
    time = function() return 1773780000 end
    UnitFactionGroup = function() return "Alliance" end
    GetRealmName = function() return "Faerlina" end
    GetNormalizedRealmName = function() return "Faerlina" end
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end }
    ItemLocation = { CreateFromItemLink = function(link) return { link = link } end }
  `;

  const script = `${mockEnv}\n${setupLua || ''}\n${providerLua}\n${auctionatorProviderLua}\n${foreverProviderLua}\n${configLua}`;
  if (lauxlib.luaL_dostring(L, to_luastring(script)) !== lua.LUA_OK) {
    const err = lua.lua_tojsstring(L, -1);
    throw new Error(`Lua setup error: ${err}`);
  }
  return L;
}

function execLua(L, chunk) {
  if (lauxlib.luaL_dostring(L, to_luastring(chunk)) !== lua.LUA_OK) {
    const err = lua.lua_tojsstring(L, -1);
    throw new Error(`Lua exec error: ${err}`);
  }
}

// 1. Provider auto-selection tests
test('auto-selects ForeverProvider when MarketSyncForeverScanner is present and Auctionator is nil', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = { Version = "0.3.0" }
    Auctionator = nil
  `);
  execLua(L, `
    MarketSync.Provider.Select()
    assert(MarketSync.Provider.GetActiveName() == "forever", "Expected forever provider")
    assert(MarketSync.Provider.IsWatchSupported() == true, "Expected watch support")
    assert(MarketSync.Provider.CanExportShoppingList() == false, "Shopping lists should be disabled on Forever")
  `);
});

test('auto-selects AuctionatorProvider when Auctionator is loaded without scanner', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = nil
    Auctionator = {
      Database = { db = {} },
      API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id) return 15000 end,
        GetAuctionAgeByItemID = function(caller, id) return 2.5 end,
      }},
      Constants = { SCAN_DAY_0 = 1600000000 },
    }
  `);
  execLua(L, `
    MarketSync.Provider.Select()
    assert(MarketSync.Provider.GetActiveName() == "auctionator", "Expected auctionator provider")
    assert(MarketSync.Provider.IsWatchSupported() == false, "Auctionator should not report watch support")
    assert(MarketSync.Provider.CanExportShoppingList() == true, "Shopping lists should be enabled on Auctionator")
    assert(MarketSync.GetAuctionPrice(1234) == 15000, "GetAuctionPrice should query Auctionator API")
    assert(MarketSync.GetAuctionAge(1234) == 2.5, "GetAuctionAge should query Auctionator API")
  `);
});

test('uses Auctionator item-ID APIs for numeric price and age fallbacks', () => {
  const L = createLuaState(`
    Auctionator = {
      Database = { db = {} },
      API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id)
          assert(caller == "MarketSync" and type(id) == "number")
          return 9876
        end,
        GetAuctionAgeByItemID = function(caller, id)
          assert(caller == "MarketSync" and type(id) == "number")
          return 1.25
        end,
        GetAuctionPriceByItemLink = function() error("Item-link API received an item ID") end,
        GetAuctionAgeByItemLink = function() error("Item-link API received an item ID") end,
      }},
    }
  `);
  execLua(L, `
    MarketSync.Provider.Select("none")
    assert(MarketSync.GetAuctionPrice(1234) == 9876)
    assert(MarketSync.GetAuctionPrice("1234") == 9876)
    assert(MarketSync.GetAuctionAge(1234) == 1.25)
    assert(MarketSync.GetAuctionAge("1234") == 1.25)
  `);
});

test('falls back to NullProvider without error when no auction backends are loaded', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = nil
    Auctionator = nil
    C_AuctionHouse = nil
  `);
  execLua(L, `
    MarketSync.Provider.Select()
    assert(MarketSync.Provider.GetActiveName() == "none", "Expected none provider")
    assert(MarketSync.GetAuctionPrice(1234) == nil, "Should return nil without error")
    assert(MarketSync.GetAuctionAge(1234) == nil, "Should return nil without error")
    assert(MarketSync.Provider.CanExportShoppingList() == false, "Shopping lists should be disabled")
  `);
});

// 2. ForeverProvider native item key normalization & quote semantics
test('normalizes item links, suffixes, and pet species without losing variant identity', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = { Version = "0.3.0" }
  `);
  execLua(L, `
    local P = MarketSync.Provider.Registry["forever"]
    local k1 = P.ToItemKey("item:1234:0:0:0:0:0:55")
    assert(k1.itemID == 1234 and k1.itemSuffix == 55 and k1.itemLevel == 0, "Suffix 55 should be preserved")

    local k2 = P.ToItemKey("item:1234:0:0:0:0:0:0")
    assert(k2.itemID == 1234 and k2.itemSuffix == 0, "Base suffix 0 should be preserved")
    assert(P.ToKeyID("item:1234:0:0:0:0:0:55") ~= P.ToKeyID("item:1234:0:0:0:0:0:0"), "Variants must not collide")

    local k3 = P.ToItemKey("battlepet:150")
    assert(k3.itemID == 82800 and k3.battlePetSpeciesID == 150, "Battle pet species should be preserved")

    local k4 = P.ToItemKey(5678)
    assert(k4.itemID == 5678 and k4.itemSuffix == 0 and k4.itemLevel == 0, "Numeric item ID parsed")
  `);
});

test('ForeverProvider enforces complete quote semantics and rejects partial browse prices', () => {
  const L = createLuaState(`
    local mockRecords = {
      ["1001:0:0:0"] = {
        keyID = "1001:0:0:0",
        key = { itemID = 1001, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
        latest = {
          minUnitPrice = 4500,
          seenAt = 1773778200, -- 1800s (30m) ago
          complete = true,
          source = "native-item-search",
          available = 10,
        },
      },
      ["1002:0:0:0"] = {
        keyID = "1002:0:0:0",
        key = { itemID = 1002, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
        latest = {
          browseMinPrice = 3000,
          minUnitPrice = nil,
          seenAt = 1773778200,
          complete = false,
          source = "native-browse",
          available = 5,
        },
      },
      ["1003:0:0:0"] = {
        keyID = "1003:0:0:0",
        key = { itemID = 1003, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
        latest = {
          minUnitPrice = nil,
          seenAt = 1773778200,
          complete = true,
          source = "native-item-search",
          available = 0,
        },
      },
    }

    MarketSyncForeverScanner = {
      Version = "0.3.0",
      Store = { records = mockRecords, watched = { ["1001:0:0:0"] = true } },
      Provider = {
        GetSnapshot = function(key)
          local id = table.concat({key.itemID, key.itemLevel or 0, key.itemSuffix or 0, key.battlePetSpeciesID or 0}, ":")
          return mockRecords[id] and mockRecords[id].latest or nil
        end
      },
      MarketID = "forever|1|Faerlina|Alliance|main",
    }
  `);

  execLua(L, `
    MarketSync.Provider.Select("forever")
    
    -- Complete quote returns valid buyout price
    assert(MarketSync.GetAuctionPrice(1001) == 4500, "Complete snapshot should yield buyout price")
    local age = MarketSync.GetAuctionAge(1001)
    assert(math.abs(age - (1800 / 86400)) < 0.0001, "Age should match elapsed days")

    -- Incomplete / browse-only result cannot produce a fresh buyout price
    assert(MarketSync.GetAuctionPrice(1002) == nil, "Partial browse result must not produce buyout price")

    -- Complete empty result has zero stock and no price
    assert(MarketSync.GetAuctionPrice(1003) == nil, "Empty complete result has no price")

    -- Watch status
    assert(MarketSync.Provider.IsWatched("1001:0:0:0") == true, "Key 1001 should be watched")
    assert(MarketSync.Provider.IsWatched("1002:0:0:0") == false, "Key 1002 should not be watched")
  `);
});

test('ForeverProvider uses native Unix 30-minute buckets', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = { Version = "0.3.0" }
    Auctionator = { Constants = { SCAN_DAY_0 = 1600000000 }, Database = { db = {} } }
  `);
  execLua(L, `
    MarketSync.Provider.Select("forever")
    local bucket = MarketSync.GetCurrentBucket()
    local expected = math.floor(1773780000 / 1800)
    assert(bucket == expected, "Forever should use Unix 30-min bucket: " .. tostring(bucket) .. " vs " .. tostring(expected))
    assert(MarketSync.GetCurrentScanDay() == math.floor(expected / 48),
      "Forever scan day must match the Unix bucket even with Auctionator installed")
  `);
});

test('MarketSync runs without Auctionator present and leaves original MarketSyncDB intact', () => {
  const L = createLuaState(`
    MarketSyncForeverScanner = {
      Version = "0.3.0",
      Store = { records = {}, watched = {} },
      Provider = { GetSnapshot = function() return nil end },
      MarketID = "forever-test",
    }
    Auctionator = nil
  `);
  execLua(L, `
    MarketSync.InitializeDB()
    assert(MarketSyncDB ~= nil, "MarketSyncDB should initialize without Auctionator")
    assert(MarketSync.Provider.GetActiveName() == "forever", "Should activate forever provider")
    assert(MarketSync.GetAuctionPrice("item:9999") == nil, "Lookups return nil cleanly")
  `);
});

test('Native cumulative quotes retain per-item timestamps and quantities', () => {
  const L = createLuaState('MarketSyncForeverScanner = {}; Auctionator = nil');
  execLua(L, `
    MarketSync.InitializeDB()
    MarketSync.Provider.Select("forever")
    local db = MarketSync.GetRealmDB()
    db.PersonalScanTime = time()
    db.PersonalData["100"] = {m=100, observedAt=time()-7200, available=5}
    db.GuildData["100"] = {m=300, observedAt=time()-3600, available=42, source="Peer"}
    local quote = MarketSync.Provider.GetSnapshot(100)
    assert(quote.minUnitPrice == 300 and quote.available == 42)
    assert(quote.seenAt == time()-3600 and MarketSync.Provider.GetPriceAge(100) == 3600/86400,
      "a recent scan of another item must not refresh this quote")
    assert(MarketSync.Provider.GetLiveStore() == db.GuildData)
    assert(db.PersonalData["100"].m == 100)
    local info = MarketSync.GetItemPriceAndScanInfo(100)
    assert(info.price == 300 and info.source == "Peer" and info.scanTime == time()-3600)
    db.GuildData["101"] = {m=400, d=0}
    assert(MarketSync.Provider.GetSnapshot(101).seenAt == nil,
      "unknown observation time must never become the current time")
  `);
});

test('Existing combined records migrate without aliasing local and guild histories', () => {
  const L = createLuaState('MarketSyncForeverScanner = {}; Auctionator = nil');
  execLua(L, `
    MarketSyncDB = {RealmData = {['Faerlina@Alliance'] = {
      PersonalData = {
        ['100'] = {m=100, h={['20500']='1:2s:5'}, observedAt=100},
        ['200'] = {m=200, h={['20500']='2:5k:5'}, latestBucket=20500*48+2}
      },
      ItemMetadata = {['200']={lastSource='Peer', lastTime=200}}
    }}}
    local db = MarketSync.GetRealmDB()
    assert(db.PersonalData['100'].m == 100 and not db.PersonalData['200'])
    assert(db.GuildData['100'].m == 100 and db.GuildData['200'].m == 200)
    assert(db.PersonalData['100'].h ~= db.GuildData['100'].h)
    db.GuildData['100'].h['20500'] = 'changed'
    assert(db.PersonalData['100'].h['20500'] == '1:2s:5')
    assert(db.GuildData['200'].observedAt == 20500*86400+2*1800,
      "migration must use observation buckets rather than receive time")
    assert(MarketSync.GetRealmDB() == db, "migration must only run once")
  `);
});

test('Auctionator integration reads cumulative prices without rewriting its scan database', () => {
  const L = createLuaState(`
    Auctionator = { Database = { db = {} }, API = {v1={
      GetAuctionPriceByItemID=function() return 50 end,
      GetAuctionAgeByItemID=function() return 0 end
    }} }
  `);
  execLua(L, `
    MarketSync.InitializeDB()
    MarketSync.Provider.Select("auctionator")
    local db = MarketSync.GetRealmDB()
    db.GuildData['100'] = {m=300, observedAt=time()-3600, available=12}
    db.GuildData['p:100:12'] = {m=900, observedAt=time()-7200, available=2}
    assert(MarketSync.Provider.GetPrice(100) == 300)
    local quote = MarketSync.Provider.GetSnapshot('p:100:12')
    assert(quote.minUnitPrice == 900 and quote.available == 2 and quote.seenAt == time()-7200)
    assert(next(Auctionator.Database.db) == nil, "guild quotes must not become Auctionator personal scan records")
  `);
});

test('Fresh Auctionator scan beats older GuildData in both GetAuctionPrice and tooltip GetItemPriceAndScanInfo', () => {
  const L = createLuaState(`
    local auctPrices = { [10560] = 3566, [4338] = 334, [10505] = 565 } -- Unstable Trigger, Mageweave Cloth, Solid Blasting Powder
    Auctionator = { Database = { db = {} }, API = { v1 = {
      GetAuctionPriceByItemID = function(_, id) return auctPrices[id] end,
      GetAuctionAgeByItemID = function(_, id) return auctPrices[id] and 0 or nil end,
    }}}
  `);
  execLua(L, `
    MarketSync.InitializeDB()
    MarketSyncDB.UseAuctionatorScanner = true
    MarketSync.Provider.Select("auctionator")
    local db = MarketSync.GetRealmDB()

    -- Stale guild sync from 13 minutes ago (Pockus Maximus)
    db.GuildData["10560"] = { m = 5568, observedAt = time() - 780, source = "Pockus Maximus" }
    db.GuildData["4338"]  = { m = 365,  observedAt = time() - 780, source = "Pockus Maximus" }

    -- User ran a fresh Auctionator scan 60 seconds ago
    MarketSync._lastAuctionatorDBUpdate = time() - 60
    assert(MarketSync.GetAuctionPrice(10560) == 3566,
      "Craft lookup must use fresher Auctionator scan (3566), got " .. tostring(MarketSync.GetAuctionPrice(10560)))
    assert(MarketSync.GetAuctionPrice(4338) == 334,
      "Craft lookup must use fresher Auctionator scan (334), got " .. tostring(MarketSync.GetAuctionPrice(4338)))

    local ttTrig = MarketSync.GetItemPriceAndScanInfo(10560)
    assert(ttTrig and ttTrig.price == 3566 and ttTrig.source == "Auctionator",
      "Tooltip must match Auctionator price (3566) and source, got " .. tostring(ttTrig and ttTrig.price) .. " / " .. tostring(ttTrig and ttTrig.source))
    local ttCloth = MarketSync.GetItemPriceAndScanInfo(4338)
    assert(ttCloth and ttCloth.price == 334 and ttCloth.source == "Auctionator",
      "Tooltip must match Auctionator price (334) and source")

    -- A strictly newer guild sync arriving AFTER the Auctionator scan still wins
    db.GuildData["10560"].m = 3200
    db.GuildData["10560"].observedAt = time() - 10
    assert(MarketSync.GetAuctionPrice(10560) == 3200, "Strictly newer guild sync after Auctionator scan must win")
    local ttNewer = MarketSync.GetItemPriceAndScanInfo(10560)
    assert(ttNewer and ttNewer.price == 3200, "Tooltip must reflect strictly newer guild sync")

    -- Auctionator bucket fallback matches SCAN_DAY_0 (1577836800) when Auctionator.Constants is absent
    assert(MarketSync.Provider.GetCurrentBucket() == math.floor((time() - 1577836800) / 1800),
      "AuctionatorProvider bucket fallback must use 1577836800 SCAN_DAY_0")
  `);
});

console.log(`\nAll ${passed} provider decoupling tests passed successfully!`);
