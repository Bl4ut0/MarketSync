// Price tooltip hooks on a client that has TooltipDataProcessor but whose item
// tooltips only fire OnTooltipSetItem (the Anniversary client), and on a client
// that fires both. Loads the whole addon in the simulated client.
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
  -- The data-driven tooltip system exists, but nothing ever runs its callbacks.
  postCalls = {}
  Enum = Enum or {}
  Enum.TooltipDataType = { Item = 0 }
  TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[#postCalls + 1] = fn end }
`, 'stubs');
sim.loadToc(path.join(ROOT, 'MarketSync/MarketSync.toc'));
sim.run(`
  A_Admin.FireEvent("ADDON_LOADED", "MarketSync")
  A_Admin.FireEvent("PLAYER_LOGIN")
  MarketSync.InitializeDB()
  MarketSync.GetRealmDB().PersonalData["4339"] = { m = 1900000, d = MarketSync.GetCurrentScanDay(), h = {}, vh = {} }
  function ShowItem()
    GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
    GameTooltip.MarketSyncProcessingItem = nil
    GameTooltip.MarketSyncOwnershipItem = nil
    GameTooltip:SetHyperlink("item:4339")
  end
  function CountPriceLines()
    local n = 0
    for _, line in ipairs(GameTooltip.lines) do if line.left:find("MarketSync AH") then n = n + 1 end end
    return n
  end
`, 'setup');

function test(name, chunk) {
  try { sim.run(chunk, name); } catch (e) { console.error('FAIL ' + name + ': ' + e.message); process.exit(1); }
  console.log('PASS ' + name);
  passed++;
}

test('Both hook paths are installed', `
  local via = MarketSync.TooltipStats.installedVia
  assert(via and via:find("TooltipDataProcessor") and via:find("OnTooltipSetItem"), tostring(via))
  assert(#postCalls >= 1 and GameTooltip._scripts.OnTooltipSetItem ~= nil)
`);

test('Price shows when only OnTooltipSetItem fires', `
  ShowItem()
  GameTooltip._scripts.OnTooltipSetItem(GameTooltip)
  assert(CountPriceLines() == 1, "price line count " .. CountPriceLines())
`);

test('A client that fires both paths gets the price once', `
  ShowItem()
  GameTooltip._scripts.OnTooltipSetItem(GameTooltip)
  for _, fn in ipairs(postCalls) do fn(GameTooltip, { id = 4339 }) end
  assert(CountPriceLines() == 1, "price line count " .. CountPriceLines())
`);

test('/ms tooltip reports that the hook ran', `
  assert(MarketSync.TooltipStats.calls >= 2)
`);

test('Data Pack fills tooltips only when loaded and newer, and never enters guild data', `
  local db = MarketSync.GetRealmDB()
  db.GuildData = db.GuildData or {}
  -- An old loader left a copied pack row behind; a real synced row must stay.
  db.GuildData["7070"] = { m = 500, q = 1, t = 1, src = "DataPack" }
  db.GuildData["7071"] = { m = 800, q = 1, d = MarketSync.GetCurrentScanDay() }
  assert(MarketSync.PurgeDataPackRowsFromGuildData(db) == 1, "copied pack rows are removed")
  assert(db.GuildData["7070"] == nil and db.GuildData["7071"] ~= nil, "synced rows stay")

  -- The pack add-on keeps its own table and is read on demand.
  MarketSyncData = { GetCurrentMarketPrices = function()
    return { ["4339"] = { m = 111, t = 1 }, ["7070"] = { m = 500, t = 1 } }, "test market"
  end }
  -- An unloaded pack never fills tooltips; Analytics loads it first.
  assert(MarketSync.GetItemPriceAndScanInfo("item:7070", { allowDataPack = true }) == nil, "an unloaded pack is not used")
  MarketSync.GetDataPackPrice("4339")
  local packOnly = MarketSync.GetItemPriceAndScanInfo("item:7070", { allowDataPack = true })
  assert(packOnly and packOnly.price == 500 and packOnly.source == "Data Pack", "unscanned item uses the pack")
  assert(MarketSync.GetItemPriceAndScanInfo("item:7070") == nil, "without allowDataPack only scans and syncs count")
  local scanned = MarketSync.GetItemPriceAndScanInfo("item:4339", { allowDataPack = true })
  assert(scanned and scanned.price == 1900000 and scanned.source ~= "Data Pack", "scan data wins over the pack")
  assert(db.GuildData["7070"] == nil, "reading the pack never writes guild data")
`);

test('Importing a Data Pack tags rows, keeps real scans, and never reaches guild data', `
  local db = MarketSync.GetRealmDB()
  local day = MarketSync.GetCurrentScanDay()
  local newT = 1796000000
  db.PersonalData["8001"] = { m = 77, d = day, observedAt = 1795000000, h = {}, vh = {} }
  MarketSync.ResetDataPackCache()
  MarketSyncData = { GetCurrentMarketPrices = function()
    return { ["8001"] = { m = 5, t = newT }, ["8002"] = { m = 300, t = newT } }, "test market"
  end }
  local count = MarketSync.ImportDataPackRows()
  assert(count == 1, "only the row with no real scan is written, got " .. tostring(count))
  local own = db.PersonalData["8001"]
  assert(own.m == 77 and own.source == nil, "a real scan is never overwritten or tagged")
  local row = db.PersonalData["8002"]
  assert(row and row.m == 300 and row.source == "Data Pack", "pack row is tagged")
  assert(row.observedAt == newT and row.d == math.floor(newT / 86400), "pack row keeps the pack time")
  MarketSync.MergePersonalIntoGuild("8002")
  assert(not (db.GuildData and db.GuildData["8002"]), "tagged rows never enter guild data")
  assert(MarketSync.ImportDataPackRows() == 0, "importing again with the same pack writes nothing")
`);

test('Startup offers a pack only when it is newer than both full scans and sync', `
  local db = MarketSync.GetRealmDB()
  local meta = { ["X-PackLastSlot"] = "1796000000", ["X-PackDate"] = "2026-11-30" }
  C_AddOns = C_AddOns or {}
  C_AddOns.GetAddOnMetadata = function(addon, field) return meta[field] end
  local shown = 0
  StaticPopupDialogs = StaticPopupDialogs or {}
  StaticPopup_Show = function(which) if which == "MARKETSYNC_DATAPACK_NEWER" then shown = shown + 1 end end
  MarketSyncDB.DataPackPromptedTime = nil

  db.FullScanTime, db.SwarmTSF = 1795000000, 1796500000
  MarketSync.CheckDataPackOnStartup()
  assert(shown == 0, "guild sync is newer than the pack, so no prompt")

  db.SwarmTSF = 1795500000
  MarketSync.CheckDataPackOnStartup()
  assert(shown == 1, "pack is newer than both, so prompt once")
  MarketSync.CheckDataPackOnStartup()
  assert(shown == 1, "the same pack build is not offered twice")
`);

test('Pack dates come from the market pack itself; there is no core MarketSyncData addon', `
  local savedContext = MarketSync.GetDataPackMarketContext
  MarketSync.GetDataPackMarketContext = function()
    return { candidateAddons = { "MarketSyncData_Forever_pvp_Horde" }, partitionKeys = { "pvp@Horde" } }
  end
  C_AddOns = C_AddOns or {}
  local savedMeta = C_AddOns.GetAddOnMetadata
  C_AddOns.GetAddOnMetadata = function(addon, field)
    if addon == "MarketSyncData_Forever_pvp_Horde" then
      return ({ ["X-PackDate"] = "2026-12-01", ["X-PackLastSlot"] = "1796100000" })[field]
    end
    return nil -- the old core addon is not installed
  end
  local date, from = MarketSync.GetDataPackMetadata("X-PackDate")
  assert(date == "2026-12-01" and from == "MarketSyncData_Forever_pvp_Horde", "read from the market's own pack")
  assert(tonumber((MarketSync.GetDataPackMetadata("X-PackLastSlot"))) == 1796100000)
  MarketSync.GetDataPackMarketContext, C_AddOns.GetAddOnMetadata = savedContext, savedMeta
`);

test('Crafting and Processing price from the newest of Personal and Guild', `
  local db = MarketSync.GetRealmDB()
  db.GuildData = db.GuildData or {}
  local saved = MarketSync.Provider
  MarketSync.Provider = nil
  local api = Auctionator
  Auctionator = nil

  -- Personal scan is newer than the guild row: the scan wins.
  db.PersonalData["8100"] = { m = 8, observedAt = 2000, d = 20000, h = {}, vh = {} }
  db.GuildData["8100"] = { m = 5, observedAt = 1000, d = 20000, h = {}, vh = {} }
  assert(MarketSync.GetAuctionPrice(8100) == 8, "newer personal scan beats older guild data")

  -- Guild row is newer: guild wins.
  db.GuildData["8100"].observedAt = 3000
  assert(MarketSync.GetAuctionPrice(8100) == 5, "newer guild data beats an older scan")

  -- A guild row with no price or history never hides a real scan.
  db.GuildData["8101"] = { d = 20000 }
  db.PersonalData["8101"] = { m = 42, observedAt = 10, d = 20000, h = {}, vh = {} }
  assert(MarketSync.GetAuctionPrice(8101) == 42, "an empty guild row does not hide the scan")

  -- Equal times keep the personal scan.
  db.PersonalData["8102"] = { m = 7, observedAt = 500, h = {}, vh = {} }
  db.GuildData["8102"] = { m = 9, observedAt = 500, h = {}, vh = {} }
  assert(MarketSync.GetAuctionPrice(8102) == 7, "a tie keeps the personal scan")

  MarketSync.Provider = saved
  Auctionator = api
`);

test('Data Pack loader initializes MarketSyncData before LoadAddOn and reports load errors instead of 0 imported', `
  local savedContext = MarketSync.GetDataPackMarketContext
  local savedAddOns = C_AddOns
  local savedShow = StaticPopup_Show
  MarketSync.GetDataPackMarketContext = function()
    return {
      flavor = "forever",
      region = "us",
      partitionKeys = { "pvp@Horde" },
      candidateAddons = { "MarketSyncData_Forever_pvp_Horde" },
      marketLabel = "pvp / Horde",
    }
  end

  -- Case 1: Standalone pack blocked by DEP_MISSING shows MARKETSYNC_DATAPACK_LOAD_FAILED and clears prompted time
  MarketSyncData = nil
  MarketSyncDataDB = nil
  MarketSync.ResetDataPackCache()
  C_AddOns = {
    GetAddOnMetadata = function(addon, field)
      if addon == "MarketSyncData_Forever_pvp_Horde" then
        return ({ ["X-PackDate"] = "2026-12-17", ["X-PackLastSlot"] = "1797498349" })[field]
      end
    end,
    IsAddOnLoaded = function() return false end,
    GetAddOnInfo = function(name)
      if name == "MarketSyncData_Forever_pvp_Horde" then
        return name, name, "", false, "DEP_MISSING"
      end
    end,
    GetAddOnEnableState = function() return 2 end,
    LoadAddOn = function() return false, "DEP_MISSING" end,
  }
  local shownPopups = {}
  StaticPopupDialogs = StaticPopupDialogs or {}
  StaticPopup_Show = function(which, a, b) shownPopups[#shownPopups + 1] = { which = which, a = a, b = b } end
  MarketSyncDB.DataPackPromptedTime = nil
  local db = MarketSync.GetRealmDB()
  db.FullScanTime, db.SwarmTSF = 1796000000, 1796000000

  MarketSync.CheckDataPackOnStartup()
  assert(#shownPopups == 1 and shownPopups[1].which == "MARKETSYNC_DATAPACK_NEWER", "startup should offer newer pack")
  StaticPopupDialogs["MARKETSYNC_DATAPACK_NEWER"].OnAccept()
  assert(#shownPopups == 2 and shownPopups[2].which == "MARKETSYNC_DATAPACK_LOAD_FAILED",
    "failed pack load must show MARKETSYNC_DATAPACK_LOAD_FAILED instead of 0 imported, got " .. tostring(shownPopups[2] and shownPopups[2].which))
  assert(tostring(shownPopups[2].b):find("dependency is missing", 1, true), "must explain missing dependency")
  assert(MarketSyncDB.DataPackPromptedTime == nil, "prompted timestamp must reset on load failure so user can retry")

  -- Case 2: Standalone pack loads cleanly even when global MarketSyncData was nil before LoadAddOn
  MarketSyncData = nil
  MarketSyncDataDB = nil
  MarketSync.ResetDataPackCache()
  local loadedNow = false
  C_AddOns.IsAddOnLoaded = function(name) return name == "MarketSyncData_Forever_pvp_Horde" and loadedNow end
  C_AddOns.GetAddOnInfo = function(name)
    if name == "MarketSyncData_Forever_pvp_Horde" then return name, name, "", true, "DEMAND_LOADED" end
  end
  C_AddOns.LoadAddOn = function(name)
    assert(type(_G.MarketSyncData) == "table", "LoadMatchingPackAddon must pre-create MarketSyncData table before LoadAddOn")
    _G.MarketSyncData.generatedAt = 1797500551
    _G.MarketSyncData.flavor = MarketSync.GetClientFlavor and MarketSync.GetClientFlavor() or "forever"
    _G.MarketSyncDataDB = { ["pvp@Horde"] = { ["9001"] = { m = 12345, t = 1797498349 } } }
    loadedNow = true
    return true
  end
  local count, err = MarketSync.ImportDataPackRows()
  assert(err == nil and count == 1, "standalone pack must load and import 1 item, got count=" .. tostring(count) .. " err=" .. tostring(err))
  assert(db.PersonalData["9001"] and db.PersonalData["9001"].m == 12345 and db.PersonalData["9001"].source == "Data Pack")

  MarketSync.GetDataPackMarketContext = savedContext
  C_AddOns = savedAddOns
  StaticPopup_Show = savedShow
`);

console.log(`All ${passed} price tooltip hook tests passed.`);
