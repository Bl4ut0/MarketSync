const fs = require('fs');
const path = require('path');
const { lua, lauxlib, lualib, to_luastring } = require('fengari');
const source = fs.readFileSync(path.join(__dirname, '../MarketSync/LegacyScanner.lua'), 'utf8');

function run(chunk) {
  if (lauxlib.luaL_dostring(L, to_luastring(chunk)) !== lua.LUA_OK) {
    throw new Error(lua.lua_tojsstring(L, -1));
  }
}

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
run(`
  _G = _G or {}
  timers = {}
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  function RunTimers()
    local pending = timers
    timers = {}
    for _, fn in ipairs(pending) do fn() end
  end
  function time() return 1770000000 end
  function GetTime() return 100 end
  function GetItemInfo(id) return id == 100 and "Test Ore" or nil end
  queries = {}
  function CanSendAuctionQuery() return true, true end
  function QueryAuctionItems(name, _, _, page, _, _, all, exact)
    queries[#queries + 1] = { name = name, page = page, all = all, exact = exact }
  end
  results = {}
  resultTotal = 0
  function GetNumAuctionItems() return #results, resultTotal end
  function GetAuctionItemInfo(_, index)
    local r = results[index]
    return r.name, 123, r.count, 2, true, 10, nil, 0, 0,
      r.buyout, 0, nil, nil, r.owner or "Seller", nil, nil, r.id
  end
  function GetAuctionItemLink(_, index) return results[index].link end
  purchases = {}
  function PlaceAuctionBid(view, index, amount)
    purchases[#purchases + 1] = { view = view, index = index, amount = amount }
  end
  function GetMoney() return 100000 end
  function UnitName() return "TestPlayer" end
  AuctionFrame = { IsShown = function() return true end }
  function CreateFrame()
    LegacyFrame = {
      RegisterEvent = function() end,
      SetScript = function(self, _, fn) self.script = fn end,
    }
    return LegacyFrame
  end
  recorded = {}
  MarketSyncDB = { ItemInfoCache = {} }
  MarketSync = {
    Scanner = {
      Active = false, Generation = 0, RecentResults = {}, Progress = {},
      Notify = function() end,
      Cancel = function(reason)
        local s = MarketSync.Scanner
        s.Active = false
        s.Generation = s.Generation + 1
        s.Status = reason
      end,
      ToItemKey = function(item)
        local id = type(item) == "table" and item.itemID or tonumber(item)
        return id and { itemID = id } or nil
      end,
      GetFullScanCooldownRemaining = function() return 0 end,
    },
    GetItemInfo = GetItemInfo,
    GetRealmDB = function() return MarketSyncDB end,
    RecordScanObservation = function(key, price, qty, _, full)
      recorded[#recorded + 1] = { key = key, price = price, qty = qty, full = full }
    end,
  }
`);
run(source);
run(`
  assert(MarketSync.Scanner.IsLegacyAH == true)
  assert(MarketSync.Scanner.IsAvailable() == true)
  assert(MarketSync.Scanner.StartFullScan() == true)
  assert(queries[1].all == true and queries[1].name == "")
  results = {
    {id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"},
    {id = 100, name = "Test Ore", count = 3, buyout = 240, link = "item:100"},
  }
  resultTotal = 2
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(#recorded == 1 and recorded[1].price == 80 and recorded[1].qty == 5)
  assert(recorded[1].full == true and MarketSync.Scanner.Active == false)
  assert(MarketSyncDB.LastFullScanAt == 1770000000)
  recorded = {}
  assert(MarketSync.Scanner.StartScan({100}, "Target") == true)
  assert(queries[2].name == "Test Ore" and queries[2].all == false)
  results = {{id = 100, name = "Test Ore", count = 1, buyout = 77, link = "item:100"}}
  resultTotal = 1
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(#recorded == 1 and recorded[1].price == 77 and recorded[1].full == false)
  assert(MarketSync.Scanner.Active == false)
  recorded = {}
  assert(MarketSync.Scanner.StartFullScan() == true)
  results = {
    {id = 100, name = "Test Ore", count = 1, buyout = 90,
      link = "|cff1eff00|Hitem:100:0:0:0:0:0:-12:0|h[Test Ore of Power]|h|r"},
    {id = 100, name = "Test Ore", count = 2, buyout = 120,
      link = "|cff1eff00|Hitem:100:0:0:0:0:0:-13:0|h[Test Ore of Speed]|h|r"},
  }
  resultTotal = 2
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(#recorded == 2, "suffix variants must be stored separately")
  assert(recorded[1].key.itemSuffix == -12 and recorded[2].key.itemSuffix == -13)
  observations = {}
  MarketSync.ObservationAPI = { v1 = {
    HasListeners = function() return true end,
    NewScanID = function() return "neutral-scan" end,
    Emit = function(event) observations[#observations + 1] = event end,
  }}
  MarketSync.IsNeutralAHOpen = true
  MarketSync.BeginNeutralFullScan = function() neutralStarted = true end
  MarketSync.CompleteNeutralFullScan = function() neutralCompleted = true end
  local mainScanTime = MarketSyncDB.FullScanTime
  recorded = {}
  assert(MarketSync.Scanner.StartFullScan() == true)
  assert(neutralStarted == true and observations[1].scope == "neutral")
  results = {{id = 100, name = "Test Ore", count = 1, buyout = 90, link = "item:100"}}
  resultTotal = 1
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(neutralCompleted == true and observations[#observations].scope == "neutral")
  assert(MarketSyncDB.FullScanTime == mainScanTime, "neutral scan must not advance main freshness")
  MarketSync.IsNeutralAHOpen = false
  observations = {}
  recorded = {}
  assert(MarketSync.Scanner.StartScan({100}, "Paged Target") == true)
  results = {
    {id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"},
    {id = 100, name = "Test Ore", count = 1, buyout = 0, link = "item:100"},
  }
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(queries[#queries].page == 1, "target scan must request later result pages")
  assert(#recorded == 0, "target scan must wait for every page before saving")
  results = {{id = 100, name = "Test Ore", count = 3, buyout = 240, link = "item:100"}}
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(#recorded == 1 and recorded[1].price == 80 and recorded[1].qty == 5,
    "paged target scan must aggregate rows and ignore auctions without buyout: " ..
    tostring(#recorded) .. " " .. tostring(recorded[1] and recorded[1].price) ..
    " " .. tostring(recorded[1] and recorded[1].qty))
  recorded = {}
  assert(MarketSync.Scanner.StartLiveSearch("  Test Ore  ") == true)
  assert(queries[#queries].name == "Test Ore" and queries[#queries].page == 0)
  results = {
    {id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"},
    {id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"},
    {id = 100, name = "Test Ore", count = 1, buyout = 75, link = "item:100"},
    {id = 100, name = "Test Ore", count = 1, buyout = 0, link = "item:100"},
  }
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(queries[#queries].page == 1, "live search must traverse all pages")
  results = {
    {id = 100, name = "Test Ore", count = 1, buyout = 75, link = "item:100"},
    {id = 100, name = "Test Ore of Power", count = 1, buyout = 75,
      link = "|Hitem:100:0:0:0:0:0:-12:0|h[Test Ore of Power]|h"},
  }
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(MarketSync.Scanner.Active == false and #MarketSync.Scanner.LiveSearchResults == 3)
  assert(MarketSync.Scanner.LiveSearchResults[1].unitPrice == 75)
  assert(MarketSync.Scanner.LiveSearchResults[1].auctions == 2)
  assert(MarketSync.Scanner.LiveSearchResults[2].itemSuffix == -12,
    "variants at the same price must not merge")
  assert(MarketSync.Scanner.LiveSearchResults[3].stackSize == 2)
  assert(MarketSync.Scanner.LiveSearchResults[3].available == 4)
  assert(#recorded == 0, "live searches must not overwrite scan observations")
  local chosen = MarketSync.Scanner.LiveSearchResults[3]
  assert(chosen.page == 0 and chosen.query == "Test Ore")
  assert(MarketSync.Scanner.PrepareLivePurchase(chosen) == true)
  assert(queries[#queries].page == 0, "buy preparation must reload the source page")
  results = {{id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"}}
  resultTotal = 1
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(MarketSync.Scanner.PurchaseReady and MarketSync.Scanner.PurchaseReady.row == chosen)
  assert(MarketSync.Scanner.BuyPreparedLivePurchase(chosen) == true)
  assert(#purchases == 1 and purchases[1].view == "list" and purchases[1].amount == 200)
  assert(MarketSync.Scanner.BuyPreparedLivePurchase(chosen) == false,
    "same confirmation cannot buy twice")
  assert(MarketSync.Scanner.PrepareLivePurchase(chosen) == true)
  results = {{id = 100, name = "Test Ore", count = 2, buyout = 201, link = "item:100"}}
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(MarketSync.Scanner.PurchaseReady == nil, "changed price must reject purchase")
`);
run(`
  recorded = {}
  local scanner = MarketSync.Scanner
  assert(scanner.StartLiveSearch({ {itemID = 100, name = "Test Ore"},
    {itemID = 200, name = "Test Herb"}, {itemID = 100, name = "Test Ore"} }))
  assert(queries[#queries].name == "Test Ore" and queries[#queries].exact == true)
  assert(scanner.LiveSearchProgress.completed == 0 and scanner.LiveSearchProgress.total == 2)
  results = {{id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"}}
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(queries[#queries].page == 1)
  assert(scanner.LiveSearchProgress.completed == 0, "An item is incomplete while more pages remain")
  resultTotal = 51
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(scanner.Active and queries[#queries].name == "Test Herb" and queries[#queries].page == 0)
  assert(scanner.LiveSearchProgress.completed == 1 and scanner.LiveSearchProgress.query == "Test Herb")
  assert(#scanner.LiveSearchResults == 1 and scanner.LiveSearchResults[1].auctions == 2)
  results = {{id = 200, name = "Test Herb", count = 5, buyout = 100, link = "item:200"}}
  resultTotal = 1
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(not scanner.Active and #scanner.LiveSearchResults == 2)
  assert(scanner.LiveSearchProgress.completed == 2 and scanner.LiveSearchProgress.state == "complete")
  assert(#recorded == 0, "list searches must not write bulk scanner observations")
  local ore
  for _, row in ipairs(scanner.LiveSearchResults) do if row.itemID == 100 then ore = row end end
  assert(ore and ore.query == "Test Ore" and ore.queryExact == true)
  assert(scanner.PrepareLivePurchase(ore))
  assert(queries[#queries].name == "Test Ore" and queries[#queries].exact == true,
    "purchase verification must preserve the source query's exact-match setting")
  results = {{id = 100, name = "Test Ore", count = 2, buyout = 200, link = "item:100"}}
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(scanner.PurchaseReady and scanner.PurchaseReady.row == ore)
  assert(scanner.StartLiveSearch({ {name = "Missing Item"}, {name = "Test Herb"} }))
  results = {}
  resultTotal = 0
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(scanner.Active and queries[#queries].name == "Test Herb")
  scanner.Cancel("Stopped by user")
  assert(scanner.LiveSearchProgress.state == "stopped" and scanner.LiveSearchProgress.completed == 1)
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  assert(not scanner.Active)
`);
console.log('PASS legacy full, targeted, neutral, and multi-item live search transport');

// User report: Pattern: Bottomless Bag (89g 99s 98c) recorded as 29g 99s 99c,
// Plans: Persuader (40g 55s) as 5g 79s 29c — the price divided by a quantity a
// recipe (stack size 1) cannot have. Such rows are rejected, and full-scan rows
// the game has not loaded yet are read after their item data arrives.
run(`
  local scanner = MarketSync.Scanner
  scanner.Active = false
  MarketSync.IsNeutralAHOpen = false
  MarketSync.ObservationAPI = nil
  local loaded = { [14510] = true }
  function GetItemInfo(id)
    if id == 100 then return "Test Ore", nil, 1, 1, 1, "", "", 20 end
    if id == 14510 and loaded[id] then return "Pattern: Bottomless Bag", nil, 3, 60, 1, "", "", 1 end
    if id == 12782 and loaded[id] then return "Plans: Persuader", nil, 4, 60, 1, "", "", 1 end
  end
  MarketSync.GetItemInfo = GetItemInfo
  recorded = {}
  assert(scanner.StartFullScan() == true)
  results = {
    {id = 14510, name = "Pattern: Bottomless Bag", count = 1, buyout = 899998, link = "item:14510"},
    -- Mixed row: a recipe cannot be listed as 3, so this value is not real.
    {id = 14510, name = "Pattern: Bottomless Bag", count = 3, buyout = 899998, link = "item:14510"},
    -- Not loaded yet: no link. Read only after the item data arrives.
    {id = 12782, name = nil, count = 1, buyout = 405500, link = nil},
  }
  resultTotal = #results
  LegacyFrame.script(LegacyFrame, "AUCTION_ITEM_LIST_UPDATE")
  RunTimers()
  assert(#recorded == 0 and scanner.Status:find("Waiting for item data", 1, true),
    "nothing is saved while an unloaded row is pending")
  -- The game loads Persuader; its row now has a link and is read in the second pass.
  loaded[12782] = true
  results[3].link = "item:12782"
  results[3].name = "Plans: Persuader"
  for _ = 1, 4 do RunTimers() end
  local bag, persuader
  for _, r in ipairs(recorded) do
    if r.key.itemID == 14510 then bag = r end
    if r.key.itemID == 12782 then persuader = r end
  end
  assert(bag and bag.price == 899998,
    "the impossible 3-stack must not lower the recipe's price; got " .. tostring(bag and bag.price))
  assert(bag.qty == 1, "the rejected row's quantity is not counted")
  assert(persuader and persuader.price == 405500, "deferred row recorded at its real price")
  assert(scanner.Active == false and scanner.Status:find("1 unreadable auction skipped", 1, true),
    "the status reports skipped rows: " .. tostring(scanner.Status))

  -- A link that names another item is never trusted.
  assert(scanner.LegacyRowIsConsistent(14510, "item:12782", 1) == false)
  assert(scanner.LegacyRowIsConsistent(100, "item:100", 20) == true)
  assert(scanner.LegacyRowIsConsistent(100, "item:100", 21) == false)
`);
console.log('PASS legacy scans reject impossible stacks and wait for unloaded rows');
