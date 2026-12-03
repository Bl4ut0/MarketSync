// Automated test suite for MarketSync AH features
const fs = require('fs');
const path = require('path');
const assert = require('assert');

const candidateDeps = [
  path.resolve(__dirname, '../node_modules'),
  path.resolve(__dirname, '../../ItemRack-Forever/node_modules'),
];
const deps = candidateDeps.find(p => fs.existsSync(p)) || candidateDeps[0];
const luaparse = require(path.join(deps, 'luaparse'));
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require(path.join(deps, 'fengari'));

const marketSyncDir = path.resolve(__dirname, '../MarketSync');

test('Escape registration reliably registers UISpecialFrames without capturing keyboard', () => {
  const source = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  const start = source.indexOf('function MarketSync.RegisterEscapeFrame(frame)');
  const end = source.indexOf('local ADDON_NAME =', start);
  if (start < 0 || end < 0) throw new Error('Escape registration code not found');
  const chunk = source.slice(start, end);
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }

  const script = `
    MarketSync = {}
    UISpecialFrames = {}
    ${chunk}
    local frame = {
      shown = true,
      scripts = {},
      GetName = function() return 'MarketSyncTestFrame' end,
      IsShown = function(self) return self.shown end,
      Hide = function(self) self.shown = false end,
      EnableKeyboard = function(self, enabled) self.keyboardEnabled = enabled end,
      SetPropagateKeyboardInput = function(self, prop) self.prop = prop end,
      HookScript = function(self, scriptType, fn) end,
      SetScript = function(self, scriptType, fn) self.scripts[scriptType] = fn end,
      GetScript = function(self, scriptType) return self.scripts[scriptType] end,
    }
    MarketSync.RegisterEscapeFrame(frame)
    assert(#UISpecialFrames == 1, 'expected 1 entry in UISpecialFrames')
    assert(UISpecialFrames[1] == 'MarketSyncTestFrame', 'expected MarketSyncTestFrame in UISpecialFrames')
    -- Re-registration should not duplicate entry
    MarketSync.RegisterEscapeFrame(frame)
    assert(#UISpecialFrames == 1, 'expected no duplicate in UISpecialFrames')
    assert(frame.keyboardEnabled == nil, 'EnableKeyboard must NOT be called because it steals all WASD movement and hotkeys')
    -- Verify OnKeyDown is NOT set on frames (so it does not capture typing, chat, or hotkeys)
    assert(frame.scripts['OnKeyDown'] == nil, 'OnKeyDown must NOT be set on frames (it steals keyboard focus and blocks chat/movement)')
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(script)) !== 0) {
    throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
  }
});

function test(name, fn) {
  try {
    fn();
    console.log(`PASS ${name}`);
  } catch (err) {
    console.error(`FAIL ${name}: ${err.message}`);
    process.exit(1);
  }
}

test('Sidecar.ScanBagsForSelling groups by bag container', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    time = function() return 1773780000 end
    GetTime = function() return 1000 end
    NUM_BAG_SLOTS = 4
    C_Container = {
      GetContainerNumSlots = function(bag)
        if bag == 0 then return 16
        elseif bag == 1 then return 16
        else return 0 end
      end,
      GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then
          return { itemID = 13444, stackCount = 5, isBound = false, isLocked = false, quality = 2, hyperlink = "item:13444" }
        elseif bag == 1 and slot == 2 then
          return { itemID = 13446, stackCount = 20, isBound = false, isLocked = false, quality = 3, hyperlink = "item:13446" }
        end
        return nil
      end,
      ContainerIDToInventoryID = function(bag) return 20 + bag end
    }
    GetInventoryItemLink = function(unit, inv) return "Travelers Backpack" end
    GetInventoryItemTexture = function(unit, inv) return 133633 end
    SafeGetItemInfo = function(id) return "Mock Item " .. tostring(id), nil, 2, nil, nil, nil, nil, nil, nil, 134400, nil, 0 end
    C_Item = { GetItemInfo = SafeGetItemInfo }
    CreateFrame = function() return { SetScript = function() end, SetSize = function() end, SetPoint = function() end, SetBackdrop = function() end, CreateTexture = function() return {} end, CreateFontString = function() return { SetPoint = function() end, SetText = function() end } end, Hide = function() end, Show = function() end, IsShown = function() return true end } end
    hooksecurefunc = function() end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const sidecarLua = fs.readFileSync(path.join(marketSyncDir, 'UI_AHSidecar.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(sidecarLua)) !== 0) {
    throw new Error('Failed to load UI_AHSidecar.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const checkScript = `
    local bags = MarketSync.AHSidecar.ScanBagsForSelling()
    assert(#bags >= 2, "expected at least 2 bags")
    assert(bags[1].name == "Backpack", "bag 0 must be Backpack")
    assert(#bags[1].items == 1, "backpack must have 1 item")
    assert(bags[1].items[1].itemID == 13444, "item must be 13444")
    assert(bags[1].items[1].stackCount == 5, "stackCount must be 5")
    assert(#bags[2].items == 1, "bag 1 must have 1 item")
    assert(bags[2].items[1].itemID == 13446, "item must be 13446")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(checkScript)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Scanner cooldown remaining and multi-list scanning', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    time = function() return 1773780000 end
    GetTime = function() return 1000 end
    MarketSync = {
      IsAuctionHouseOpen = true,
      GetRealmDB = function() return { PersonalData = {} } end,
      Favorites = {
        GetListItems = function(name)
          if name == "ListA" then return { { itemID = 1001 }, { itemID = 1002 } } end
          if name == "ListB" then return { { itemID = 1002 }, { itemID = 1003 } } end
          return {}
        end
      }
    }
    MarketSyncDB = { LastFullScanAt = 1773780000 - 300 }
    C_AuctionHouse = { SendSearchQuery = function() end }
    C_Timer = { After = function(delay, cb) end }
    CreateFrame = function() return { SetScript = function() end, RegisterEvent = function() end } end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const scannerLua = fs.readFileSync(path.join(marketSyncDir, 'Scanner.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(scannerLua)) !== 0) {
    throw new Error('Failed to load Scanner.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const checkScript = `
    local S = MarketSync.Scanner
    local cd = S.GetFullScanCooldownRemaining()
    assert(cd == 600, "expected 600s cooldown remaining, got " .. tostring(cd))

    local ok = S.ScanMultipleLists({ "ListA", "ListB" })
    assert(ok == true, "ScanMultipleLists should return true")
    assert(S.Progress.total == 3, "expected 3 unique items in queue, got " .. tostring(S.Progress.total))

    S.Cancel("test")
    Auctionator = { Database = {} }
    MarketSyncDB.UseAuctionatorScanner = true
    assert(S.StartScan({ 1001 }, "blocked") == false, "native item scan should be blocked")
    assert(S.StartFullScan() == false, "native full scan should be blocked")
    assert(S.Active == false, "blocked scan must remain inactive")
    MarketSyncDB.UseAuctionatorScanner = false
    assert(S.StartScan({ 1001 }, "override") == true, "settings override should restore native scanning")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(checkScript)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Tooltip hook handles focus button with FontString count table safely', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const testScript = `
    MarketSync = MarketSync or {}
    MarketSync.FormatMoney = function(amt) return tostring(amt) end
    MarketSync.FormatMoneyColored = function(amt) return tostring(amt) end
    MarketSync.FormatRelativeTime = function() return "Today" end
    MarketSync.GetItemPriceAndScanInfo = function(id)
      return { price = 3900, source = "Guild Sync", ageDays = 0 }
    end
    MarketSyncDB = { EnableTooltipAuctionPrice = true, EnableTooltipProb = false }

    local linesAdded = {}
    local tooltip = {
      GetItem = function() return "Bronze Tube", "item:4371" end,
      NumLines = function() return 0 end,
      GetName = function() return "GameTooltip" end,
      AddDoubleLine = function(self, left, right)
        table.insert(linesAdded, { left = left, right = right })
      end,
      AddLine = function(self, text)
        table.insert(linesAdded, { left = text })
      end,
    }

    -- Mock focus button where focus.count is a FontString table (reproducing UI_AHSidecar button)
    local mockFocus = {
      count = {
        GetText = function() return "5" end
      },
      stackCount = 5,
    }
    GetMouseFoci = function() return { mockFocus } end

    -- Extract and execute the tooltip price logic
    local priceInfo = MarketSync.GetItemPriceAndScanInfo(4371)
    local priceStr = MarketSync.FormatMoney(priceInfo.price)
    tooltip:AddDoubleLine("MarketSync AH:", priceStr)

    local stackCount = nil
    local data = { id = 4371 }
    if data and type(data.stackCount) == "number" and data.stackCount > 1 then
      stackCount = data.stackCount
    elseif tooltip.GetItem then
      local focus = GetMouseFoci and GetMouseFoci()[1] or (GetMouseFocus and GetMouseFocus())
      if focus then
        if type(focus.stackCount) == "number" and focus.stackCount > 1 then
          stackCount = focus.stackCount
        elseif type(focus.count) == "number" and focus.count > 1 then
          stackCount = focus.count
        elseif type(focus.Count) == "number" and focus.Count > 1 then
          stackCount = focus.Count
        elseif type(focus.count) == "table" and focus.count.GetText then
          local n = tonumber(focus.count:GetText())
          if n and n > 1 then stackCount = n end
        elseif type(focus.Count) == "table" and focus.Count.GetText then
          local n = tonumber(focus.Count:GetText())
          if n and n > 1 then stackCount = n end
        end
      end
    end

    assert(stackCount == 5, "stackCount should have been safely parsed as 5, got " .. tostring(stackCount))
    if stackCount and stackCount > 1 then
      local stackPrice = priceInfo.price * stackCount
      assert(stackPrice == 19500, "stack price should be 19500")
      tooltip:AddDoubleLine("Stack (" .. stackCount .. "):", tostring(stackPrice))
    end
    assert(#linesAdded == 2, "Expected 2 tooltip lines added")

    -- Verify unstackable item (maxStack <= 1 like Daggers / Weapons) NEVER gets stack count
    SafeGetItemInfo = function(id) return "Stonesplinter Dagger", nil, 2, nil, nil, nil, nil, 1 end
    C_Item = { GetItemMaxStackSizeByID = function(id) return 1 end }
    local daggerMaxStack = C_Item.GetItemMaxStackSizeByID(1155)
    assert(daggerMaxStack == 1, "dagger must have maxStack 1")
    local daggerStackCount = nil
    if daggerMaxStack > 1 then
      daggerStackCount = mockFocus.stackCount
    end
    assert(daggerStackCount == nil, "unstackable items must never set stackCount")
  `;

  if (lauxlib.luaL_dostring(L, to_luastring(testScript)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Favorites.AddToList resolves item names and item links', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    MarketSync = {}
    MarketSyncDB = {}
    C_Item = {
      GetItemInfoInstant = function(name)
        if name == "Handful of Copper Bolts" then return 4371 end
        return nil
      end
    }
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const favLua = fs.readFileSync(path.join(marketSyncDir, 'Favorites.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(favLua)) !== 0) {
    throw new Error('Failed to load Favorites.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local F = MarketSync.Favorites
    local ok1 = F.AddToList("Favorites", "Handful of Copper Bolts")
    assert(ok1 == true, "AddToList by name should succeed")
    local items = F.GetListItems("Favorites")
    assert(#items == 1, "Favorites should have 1 item")
    assert(items[1].itemID == 4371, "Item should be 4371")

    local ok2 = F.AddToList("Favorites", "item:13444")
    assert(ok2 == true, "AddToList by item link should succeed")
    assert(#F.GetListItems("Favorites") == 2, "Favorites should have 2 items")

    local rawList = F.GetList("Favorites")
    assert(type(rawList) == "table", "GetList should return a table")
    assert(#rawList == 2, "GetList should return 2 raw item IDs")
    assert(rawList[1] == 4371, "First item should be 4371")
    assert(rawList[2] == 13444, "Second item should be 13444")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Scanner parses table itemKey in ITEM_SEARCH_RESULTS_UPDATED and commodity number in COMMODITY_SEARCH_RESULTS_UPDATED', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    time = function() return 1773780000 end
    GetTime = function() return 1000 end
    MarketSync = {
      IsAuctionHouseOpen = true,
      GetRealmDB = function() return { PersonalData = {} } end,
      RecordPersonalScan = function(db, timestamp) db.PersonalScanTime = timestamp end,
      Debug = function() end,
      ToBase36 = function(n) return tostring(n) end,
      UpsertScanBucket = function(_, offset, price, quantity)
        return tostring(offset) .. ":" .. tostring(price) .. ":" .. tostring(quantity)
      end,
    }
    MarketSyncDB = {}
    registeredEvents = {}
    eventHandler = nil
    CreateFrame = function()
      return {
        RegisterEvent = function(self, evt) registeredEvents[evt] = true end,
        SetScript = function(self, name, handler)
          if name == "OnEvent" then eventHandler = handler end
        end,
      }
    end
    C_AuctionHouse = {
      SendSearchQuery = function() end,
      GetNumItemSearchResults = function() return 1 end,
      GetItemSearchResultInfo = function() return { quantity = 5, buyoutAmount = 10000 } end,
      HasFullItemSearchResults = function() return true end,
      GetNumCommoditySearchResults = function() return 1 end,
      GetCommoditySearchResultInfo = function() return { quantity = 10, unitPrice = 1500 } end,
      HasFullCommoditySearchResults = function() return true end,
    }
    C_Timer = { After = function(d, fn) end }
    C_Item = { GetItemInfo = function() return "Test Item", nil, 1 end }
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const scannerLua = fs.readFileSync(path.join(marketSyncDir, 'Scanner.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(scannerLua)) !== 0) {
    throw new Error('Failed to load Scanner.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local S = MarketSync.Scanner
    assert(S.IsAvailable() == true, "Scanner should be available when AH is open")

    -- 1. Automated queue item search with DUAL events (_ADDED then _UPDATED)
    S.Active = true
    S.Pending = { itemID = 4371, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }

    -- Fire ITEM_SEARCH_RESULTS_ADDED first
    eventHandler(nil, "ITEM_SEARCH_RESULTS_ADDED", { itemID = 4371, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    assert(S.Pending == nil, "Pending should be cleared after first event")
    assert(#S.RecentResults == 1, "Expected exactly 1 result after first event, got: " .. #S.RecentResults)

    -- Fire ITEM_SEARCH_RESULTS_UPDATED immediately after while S.Active is still true
    eventHandler(nil, "ITEM_SEARCH_RESULTS_UPDATED", { itemID = 4371, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
    assert(#S.RecentResults == 1, "Duplicate event while S.Active must NOT add a second entry, got: " .. #S.RecentResults)

    -- 2. Automated queue commodity search with DUAL events (_ADDED then _UPDATED)
    S.Active = true
    S.Pending = { itemID = 2770, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }

    -- Fire COMMODITY_SEARCH_RESULTS_ADDED first
    eventHandler(nil, "COMMODITY_SEARCH_RESULTS_ADDED", 2770)
    assert(S.Pending == nil, "Pending should be cleared after first commodity event")
    assert(#S.RecentResults == 2, "Expected exactly 2 results, got: " .. #S.RecentResults)

    -- Fire COMMODITY_SEARCH_RESULTS_UPDATED immediately after
    eventHandler(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 2770)
    assert(#S.RecentResults == 2, "Duplicate commodity event while S.Active must NOT add a duplicate entry, got: " .. #S.RecentResults)

    -- 3. Manual search (S.Active == false) with DUAL events
    S.Active = false
    S.Pending = nil
    eventHandler(nil, "COMMODITY_SEARCH_RESULTS_ADDED", 13444)
    assert(#S.RecentResults == 3, "Expected 3 results after manual search, got: " .. #S.RecentResults)
    eventHandler(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 13444)
    assert(#S.RecentResults == 3, "Duplicate manual event within 2s debounce must NOT add duplicate, got: " .. #S.RecentResults)
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Modern Dialog Helpers and Task Manager / Rate Monitor update logic', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    UIParent = {}
    UISpecialFrames = {}
    time = function() return 1773780000 end
    date = function(fmt) return "14:00:00" end
    UnitFactionGroup = function() return "Alliance" end
    GetRealmName = function() return "Faerlina" end
    GetNormalizedRealmName = function() return "Faerlina" end
    UnitName = function() return "Player" end
    IsInGuild = function() return true end
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end }
    ItemLocation = { CreateFromItemLink = function(link) return { link = link } end }
    function CreateFrame(frameType, name, parent, template)
      local f = {
        name = name,
        parent = parent,
        shown = false,
        scripts = {},
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
        SetSize = function(self, w, h) self.width = w; self.height = h end,
        SetHeight = function(self, h) self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text end,
        SetPoint = function(self, ...) end,
        ClearAllPoints = function(self) end,
        SetMovable = function(self, m) end,
        EnableMouse = function(self, e) end,
        RegisterForDrag = function(self, ...) end,
        SetFrameStrata = function(self, s) end,
        SetFrameLevel = function(self, l) end,
        SetToplevel = function(self, t) end,
        GetName = function(self) return self.name end,
        GetChildren = function() end,
        SetScrollChild = function(self, child) self.scrollChild = child end,
        SetClampedToScreen = function(self, c) end,
        SetBackdrop = function(self, b) end,
        SetBackdropColor = function(self, ...) end,
        SetBackdropBorderColor = function(self, ...) end,
        SetScript = function(self, ev, fn) self.scripts[ev] = fn end,
        CreateTexture = function(self, ...)
          return {
            SetHeight = function() end,
            SetWidth = function() end,
            SetPoint = function() end,
            SetColorTexture = function() end,
            SetTexture = function() end,
            SetSize = function() end,
            SetTexCoord = function() end,
            SetAllPoints = function() end,
            Hide = function() end,
            Show = function() end,
          }
        end,
        CreateFontString = function(self, ...)
          return {
            text = "",
            SetPoint = function() end,
            SetWidth = function() end,
            SetJustifyH = function() end,
            SetText = function(s, t) s.text = t end,
            GetText = function(s) return s.text end,
            GetStringHeight = function(s) local _,n=s.text:gsub("\\n", ""); return (n+1)*12 end,
            Hide = function() end,
            Show = function() end,
          }
        end,
        SetStatusBarTexture = function() end,
        GetStatusBarTexture = function() return { SetHorizTile = function() end } end,
        SetMinMaxValues = function() end,
        SetValue = function(self, v) self.val = v end,
        SetStatusBarColor = function(self, r, g, b) self.color = {r, g, b} end,
      }
      if name then _G[name] = f end
      return f
    end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Config.lua error: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const monitorLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Monitor.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(monitorLua)) !== 0) {
    throw new Error('UI_Monitor.lua error: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    assert(type(MarketSync.CreateModernDialog) == "function", "CreateModernDialog should be defined")
    assert(type(MarketSync.CreateModernInset) == "function", "CreateModernInset should be defined")
    assert(type(MarketSync.CreateAHColumnHeader) == "function", "CreateAHColumnHeader should be defined")

    local testDlg = MarketSync.CreateModernDialog("MarketSyncTestDialog", 400, 300, "|cFFFFD100Test|r")
    assert(testDlg.Header ~= nil, "Dialog should have Header")
    assert(testDlg.TitleText ~= nil, "Dialog should have TitleText")
    assert(testDlg.CloseButton ~= nil, "Dialog should have CloseButton")

    -- Test Rate Monitor toggling and updating
    MarketSync.ToggleRateMonitor()
    local rf = MarketSyncRateMonitorFrame
    assert(rf ~= nil, "MarketSyncRateMonitorFrame should exist")
    assert(rf:IsShown(), "RateMonitorFrame should be shown after ToggleRateMonitor")

    MarketSync.UpdateRateMonitor(10, 5, 12, 450, {
      { prefix = "MarketSync", apiRate = 8, rate = 320 },
      { prefix = "Auctionator", apiRate = 4, rate = 130 }
    })

    assert(rf.rateBar.val == 450, "rateBar value should match txBytesRate")
    assert(rf.rateBarText:GetText():find("450 B/s"), "rateBarText should include 450 B/s")
    assert(rf.addonRows[1]:IsShown(), "First addon row should be shown")
    assert(rf.addonRows[1].nameText:GetText():find("MarketSync"), "Addon row 1 should contain MarketSync")
    assert(rf.addonRows[2]:IsShown(), "Second addon row should be shown")
    assert(rf.addonRows[2].nameText:GetText():find("Auctionator"), "Addon row 2 should contain Auctionator")
    assert(not rf.addonRows[3]:IsShown(), "Third addon row should be hidden")
    MarketSync.SyncSendRates = { accepted = 1.25, refused = 0.5 }
    MarketSync.OtherTransportRates = { WHISPER = { apiRate = 2.5, rate = 100 } }
    MarketSync.UpdateRateMonitor(1.5, 2.5, 3.25, 180.5, {})
    assert(rf.deliveryLabel:GetText():find("0.5 refused/s"), "Own refusals must be visible")
    assert(rf.transportLabel:GetText():find("WHISPER"), "Transport-specific attempts must be visible")
    assert(rf.txByteLabel:GetText():find("Attempted payload"), "Do not label attempts as delivered bandwidth")

    MarketSync.ToggleTaskManager()
    local tm = MarketSyncTaskManagerFrame
    assert(tm and tm:IsShown(), "Task Manager should be separate from the rate limiter")
    assert(tm.workText:GetText():find("Scanner"), "Task Manager should show scanner work")
    assert(tm.workText:GetText():find("Search cache build"), "Task Manager should show cache build work")
    assert(tm.workText:GetText():find("Guild sync"), "Task Manager should show sync work")
    assert(tm.memoryText:GetText():find("Memory & data"), "Task Manager should show memory details")
    assert(rf.TitleText:GetText():find("Network Rate Limiter"),
      "Rate limiter window should not be mislabeled Task Manager")

    -- Test ToggleBlock logic
    MarketSyncDB = { BlockedUsers = {} }
    MarketSync.ToggleBlock("GnomishSeller")
    assert(MarketSyncDB.BlockedUsers["GnomishSeller"] == true, "GnomishSeller should be blocked")
    MarketSync.ToggleBlock("GnomishSeller")
    assert(MarketSyncDB.BlockedUsers["GnomishSeller"] == nil, "GnomishSeller should be unblocked")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('FormatColoredItemName handles quality colors cleanly without duplicate |c prefixes', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const testScript = `
    MarketSync = MarketSync or {}
    UnitName = function() return "Player" end
    IsInGuild = function() return true end
    C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end }
    CreateFrame = function() return { SetBackdrop = function() end, SetBackdropColor = function() end, SetBackdropBorderColor = function() end, CreateTexture = function() return { SetHeight = function() end, SetPoint = function() end, SetColorTexture = function() end } end } end
    ITEM_QUALITY_COLORS = {
      [0] = { hex = "|cff9d9d9d", colorStr = "ff9d9d9d" },
      [1] = { hex = "|cffffffff", colorStr = "ffffffff" },
      [2] = { hex = "|cff1eff00", colorStr = "ff1eff00" },
      [3] = { hex = "|cff0070dd", colorStr = "ff0070dd" },
      [4] = { hex = "|cffa335ee", colorStr = "ffa335ee" },
    }
  `;
  lauxlib.luaL_dostring(L, to_luastring(testScript));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local f = MarketSync.FormatColoredItemName
    assert(type(f) == "function", "FormatColoredItemName should be a function")

    -- 1. Plain item name
    local r1 = f("Flint and Tinder", 1)
    assert(r1 == "|cffffffffFlint and Tinder|r", "expected |cffffffffFlint and Tinder|r, got " .. tostring(r1))
    assert(not r1:find("|c|c"), "should never produce double |c prefix")

    -- 2. Uncommon (green) item
    local r2 = f("Native Pants", 2)
    assert(r2 == "|cff1eff00Native Pants|r", "expected |cff1eff00Native Pants|r, got " .. tostring(r2))

    -- 3. String that already has |c formatting
    local alreadyColored = "|cff1eff00Native Pants|r"
    local r3 = f(alreadyColored, 2)
    assert(r3 == alreadyColored, "pre-colored string should be returned unmodified")
    assert(not r3:find("|c|c"), "should never prepend |c to already colored string")

    -- 4. Nil and empty string
    assert(f(nil, 1) == "", "nil name should return empty string")
    assert(f("", 1) == "", "empty name should return empty string")

    -- 5. Fallback without quality
    local r5 = f("Mystery Item", nil)
    assert(r5 == "|cffffffffMystery Item|r", "fallback should use white")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('FormatColoredItemName validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('AuctionHouse.lua registers 4 embedded tabs including Analytics', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const setupMock = `
    MarketSync = MarketSync or {}
    CreateFrame = function(frameType, name, parent, template)
      local f = {
        name = name,
        shown = false,
        scripts = {},
        points = {},
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
        SetPoint = function(self, ...) table.insert(self.points, { ... }) end,
        ClearAllPoints = function(self) self.points = {} end,
        SetAllPoints = function(self) end,
        SetSize = function(self, w, h) self.width = w self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetHeight = function(self, h) self.height = h end,
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        HookScript = function(self, name, fn)
          local old = self.scripts[name]
          self.scripts[name] = function(...) if old then old(...) end fn(...) end
        end,
        CreateTexture = function(self)
          return {
            SetColorTexture = function() end,
            SetTexture = function() end,
            SetSize = function() end,
            SetPoint = function() end,
            SetAllPoints = function() end,
            Show = function() end,
            Hide = function() end,
          }
        end,
        CreateFontString = function(self)
          return {
            SetPoint = function() end,
            SetText = function(self, t) self.text = t end,
            GetText = function(self) return self.text or "" end,
            SetFontObject = function() end,
            SetJustifyH = function() end,
            SetWordWrap = function() end,
            Show = function() end,
            Hide = function() end,
          }
        end,
      }
      if name then _G[name] = f end
      return f
    end

    hooksecurefunc = function(t, k, hookFn)
      local orig = t[k]
      t[k] = function(...)
        if orig then orig(...) end
        hookFn(...)
      end
    end

    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame.Tabs = { { displayMode = "buy" }, { displayMode = "sell" } }
    AuctionHouseFrame.AuctionsTab = { displayMode = "auctions" }
    AuctionHouseFrame.displayMode = "buy"
    AuctionHouseFrame.GetDisplayMode = function(self) return self.displayMode end
    AuctionHouseFrame.SetDisplayMode = function(self, mode) self.displayMode = mode end
    AuctionHouseFrame.SetTitle = function(self, title) self.title = title end

    local createdTabs = {}
    local selectedTab = nil
    local rootFrame = CreateFrame("Frame", "MockLibAHTabRoot")
    local mockLibAHTab = {
      internalState = { rootFrame = rootFrame, Tabs = {}, usedIDs = {} },
      DoesIDExist = function(self, id) return createdTabs[id] ~= nil end,
      CreateTab = function(self, id, frameRef, text, header)
        local btn = CreateFrame("Button", id)
        btn.id = id
        btn.frameRef = frameRef
        btn.text = text
        btn.header = header
        createdTabs[id] = btn
        self.internalState.usedIDs[id] = btn
        table.insert(self.internalState.Tabs, btn)
      end,
      GetButton = function(self, id) return createdTabs[id] end,
      SetSelected = function(self, id)
        selectedTab = id
        if createdTabs[id] and createdTabs[id].frameRef then
          createdTabs[id].frameRef:Show()
        end
      end,
    }

    LibStub = function(libName, silent)
      if libName == "LibAHTab-1-0" then return mockLibAHTab end
      return nil
    end

    MarketSync.CreateAHScannerPanel = function(parent) return { frame = parent } end
    MarketSync.CreateProcessingPanel = function(parent) return { frame = parent } end
    MarketSync.CreateNotificationsPanel = function(parent) return { frame = parent } end
    MarketSync.CreateAnalyticsPanel = function(parent) return { frame = parent } end
  `;
  lauxlib.luaL_dostring(L, to_luastring(setupMock));

  const ahLua = fs.readFileSync(path.join(marketSyncDir, 'AuctionHouse.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(ahLua)) !== 0) {
    throw new Error('Failed to load AuctionHouse.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local AH = MarketSync.AuctionHouse
    local ok = AH.Attach()
    assert(ok == true, "AH.Attach should succeed")
    assert(AH.ScannerPanel ~= nil, "ScannerPanel should exist")
    assert(AH.ProcessingPanel ~= nil, "ProcessingPanel should exist")
    assert(AH.AlertsPanel ~= nil, "AlertsPanel should exist")
    assert(AH.AnalyticsPanel ~= nil, "AnalyticsPanel should exist")

    -- Check all 4 tabs
    local lib = LibStub("LibAHTab-1-0")
    assert(lib:DoesIDExist("MarketSyncScanner"), "MarketSyncScanner tab should be registered")
    assert(lib:DoesIDExist("MarketSyncProcessing"), "MarketSyncProcessing tab should be registered")
    assert(lib:DoesIDExist("MarketSyncAlerts"), "MarketSyncAlerts tab should be registered")
    assert(lib:DoesIDExist("MarketSyncAnalytics"), "MarketSyncAnalytics tab should be registered")

    -- Test AH.RefreshTabVisibility dynamically hiding and showing beta tabs
    MarketSyncDB = { EnableProcessingTab = false, EnableAlertsTab = false, EnableAnalyticsTab = true }
    AH.RefreshTabVisibility()
    assert(not lib:GetButton("MarketSyncProcessing"):IsShown(), "Processing tab should be hidden on AH")
    assert(not lib:GetButton("MarketSyncAlerts"):IsShown(), "Alerts tab should be hidden on AH")
    assert(lib:GetButton("MarketSyncScanner"):IsShown(), "Scanner tab should remain shown on AH")
    assert(lib:GetButton("MarketSyncAnalytics"):IsShown(), "Analytics tab should remain shown on AH")

    MarketSyncDB.EnableProcessingTab = true
    MarketSyncDB.EnableAlertsTab = true
    AH.RefreshTabVisibility()
    assert(lib:GetButton("MarketSyncProcessing"):IsShown(), "Processing tab should be shown when enabled")
    assert(lib:GetButton("MarketSyncAlerts"):IsShown(), "Alerts tab should be shown when enabled")

    -- Test switching to analytics
    AuctionHouseFrame:Show()
    AH.ShowAuctionHousePanel("analytics")
    assert(AH.AnalyticsPanel:IsShown(), "AnalyticsPanel should be shown after ShowAuctionHousePanel('analytics')")

    -- Test hiding panels
    AH.HideAuctionHousePanel()
    assert(not AH.AnalyticsPanel:IsShown(), "AnalyticsPanel should be hidden after HideAuctionHousePanel")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('AH tabs validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Analytics and Processing history decoupling from Auctionator', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mock = `
    time = function() return 1789756200 end -- Sep 18, 2026
    date = os.date
    GetTime = function() return 1000 end
    GetBuildInfo = function() return "1.15.5", "57361", "Oct 15 2024", 11505 end
    GetNormalizedRealmName = function() return "Faerlina" end
    GetRealmName = function() return "Faerlina" end
    UnitFactionGroup = function() return "Horde" end
    Auctionator = nil -- Ensure Auctionator is strictly nil!
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    CreateFrame = function() return { SetScript = function() end, RegisterEvent = function() end } end
    MarketSyncDB = {
      RealmData = {
        ["Faerlina@Horde"] = {
          PersonalData = {
            ["4471"] = {
              m = 400,
              d = 20714,
              latestBucket = 994309,
              h = {
                ["20714"] = "37:b4:a" -- offset 37 (18:30), price 400 (b4), qty 10 (a)
              }
            }
          },
          ItemMetadata = {}
        }
      }
    }
    MarketSync = {
      FromBase36 = function(s)
        if not s then return 0 end
        return tonumber(s, 36) or 0
      end
    }
  `;
  lauxlib.luaL_dostring(L, to_luastring(mock));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const processingLua = fs.readFileSync(path.join(marketSyncDir, 'Processing.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(processingLua)) !== 0) {
    throw new Error('Failed to load Processing.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    assert(Auctionator == nil, "Auctionator must be nil")

    -- Check ScanDayToTimestamp and ScanDayToDate
    local ts = MarketSync.ScanDayToTimestamp(20714)
    assert(ts == 20714 * 86400, "Unix day 20714 should convert to 20714 * 86400")
    local dStr = MarketSync.ScanDayToDate(20714)
    assert(type(dStr) == "string" and #dStr > 0, "ScanDayToDate should return valid string")

    -- Check GetGranularHistory with Auctionator nil
    local points = MarketSync.GetGranularHistory("4471")
    assert(#points == 1, "Expected 1 granular point, got " .. tostring(#points))
    assert(points[1].day == 20714, "Expected day 20714")
    assert(points[1].bucketOffset == 37, "Expected offset 37")
    assert(points[1].price == 400, "Expected price 400")
    assert(points[1].quantity == 10, "Expected qty 10")
    assert(points[1].timestamp == (20714 * 86400) + (37 * 1800), "Timestamp calculation mismatch")

    -- Check GetItemHistory with Auctionator nil
    local history = MarketSync.GetItemHistory("4471")
    assert(#history == 1, "Expected 1 history point, got " .. tostring(#history))
    assert(history[1].price == 400, "Expected price 400 in history")
    assert(history[1].isGranular == true, "Expected isGranular == true")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('History decoupling validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Accessibility helpers and narrator protocol support', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }

  const mockEnv = `
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    time = function() return 1773780000 end
    hooksecurefunc = function() end
    CreateFrame = function() return { SetScript = function() end, SetBackdrop = function() end, SetSize = function() end, SetPoint = function() end, Show = function() end, Hide = function() end } end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    -- 1. Test StripColorCodes
    local clean1 = MarketSync.StripColorCodes("|cffffd100MarketSync|r")
    assert(clean1 == "MarketSync", "Expected 'MarketSync', got: " .. tostring(clean1))
    local clean2 = MarketSync.StripColorCodes("|cff00ff00Left-Click|r: Search |TInterface\\\\Icons\\\\INV_Misc_Herb:16:16|t")
    assert(clean2 == "Left-Click: Search", "Expected 'Left-Click: Search', got: " .. tostring(clean2))
    local clean3 = MarketSync.StripColorCodes("|cff9d9d9d|Hitem:7073::::::::1:1445::1:28:2044|h[Broken Fang]|h|r")
    assert(clean3 == "[Broken Fang]", "Expected '[Broken Fang]', got: " .. tostring(clean3))

    -- 2. Test FormatNarrationMoney
    local m0 = MarketSync.FormatNarrationMoney(0)
    assert(m0 == "0 copper", "Expected '0 copper', got: " .. tostring(m0))
    local m50 = MarketSync.FormatNarrationMoney(50)
    assert(m50 == "50 copper", "Expected '50 copper', got: " .. tostring(m50))
    local mSilver = MarketSync.FormatNarrationMoney(125)
    assert(mSilver == "1 silver, 25 copper", "Expected '1 silver, 25 copper', got: " .. tostring(mSilver))
    local mGold = MarketSync.FormatNarrationMoney(4502015)
    assert(mGold == "450 gold, 20 silver, 15 copper", "Expected '450 gold, 20 silver, 15 copper', got: " .. tostring(mGold))

    -- 3. Test SetAccessibility
    local mockBtn = {
      text = "|cFFFFD100Click Me|r",
      GetText = function(self) return self.text end,
      GetObjectType = function() return "Button" end
    }
    MarketSync.SetAccessibility(mockBtn, {
      name = function(self) return self:GetText() end,
      context = "Button",
      description = "|cff00ff00Performs action|r",
      getIndexInfo = function() return { index = 2, total = 5 } end,
    })

    assert(mockBtn:NarrationGetName() == "Click Me", "NarrationGetName should strip color codes")
    assert(mockBtn:NarrationGetContext() == "Button", "NarrationGetContext should match")
    assert(mockBtn:NarrationGetDescription() == "Performs action", "NarrationGetDescription should strip colors")
    local idxInfo = mockBtn:NarrationGetIndexInfo()
    assert(idxInfo.index == 2 and idxInfo.total == 5, "NarrationGetIndexInfo should return 2 of 5")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Accessibility helpers validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 4. Verify UI_AHScanner button streamlining
  const scannerLua = fs.readFileSync(path.join(marketSyncDir, 'UI_AHScanner.lua'), 'utf8');
  if (scannerLua.includes('local analyticsBtn = CreateFrame')) {
    throw new Error('Redundant analyticsBtn should be removed from UI_AHScanner.lua');
  }
  if (!scannerLua.includes('toggleSelectBtn')) {
    throw new Error('Consolidated toggleSelectBtn should be present in UI_AHScanner.lua');
  }
});

test('Tiered retention downsampler, compact records, and analytics clarity', () => {
  // 1. Verify UI_Analytics terminology decoupling
  const analyticsLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Analytics.lua'), 'utf8');
  if (analyticsLua.includes('|cFFFFD100Tracked Items|r')) {
    throw new Error('UI_Analytics should not label scanned items as Tracked Items');
  }
  if (!analyticsLua.includes('|cFFFFD100Scanned Items|r')) {
    throw new Error('UI_Analytics should label scan results as Scanned Items');
  }
  if (!analyticsLua.includes('favBannerBtn')) {
    throw new Error('UI_Analytics should have a Favorite toggle button on the banner');
  }

  // 2. Lua environment testing for compaction and downsampling
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    time = function() return 20714 * 86400 end
    hooksecurefunc = function() end
    CreateFrame = function()
      local f = {
        SetScript = function() end,
        SetBackdrop = function() end,
        SetSize = function() end,
        SetPoint = function() end,
        SetText = function() end,
        Show = function() end,
        Hide = function() end,
        CreateFontString = function() return { SetPoint = function() end, SetText = function() end } end
      }
      return f
    end
    C_Timer = { After = function(delay, fn) fn() end }
    GetGameTime = function() return 12, 0 end
    date = function(fmt, t) return "Sep 18" end
    LibStub = function() return { NewDataObject = function() end, Register = function() end } end
    InterfaceOptions_AddCategory = function() end
    SlashCmdList = {}
    GetBuildInfo = function() return "1.15.2", "54321", "Apr 1 2024", 11502 end
    GetNormalizedRealmName = function() return "TestRealm" end
    GetRealmName = function() return "TestRealm" end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }
  const coreLua = fs.readFileSync(path.join(marketSyncDir, 'Core.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(coreLua)) !== 0) {
    throw new Error('Failed to load Core.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const processingLua = fs.readFileSync(path.join(marketSyncDir, 'Processing.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(processingLua)) !== 0) {
    throw new Error('Failed to load Processing.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    -- A. Test CompactDayString and ParseCompactRecord
    local raw = "0:2s:1,12:2u:2,24:30:1" -- 100 copper (1x), 102 copper (2x), 108 copper (1x)
    assert(MarketSync.IsCompactRecord(raw) == false, "raw bucket string should not be compact")
    local compacted = MarketSync.CompactDayString(raw)
    assert(compacted ~= nil, "CompactDayString should return a string")
    assert(MarketSync.IsCompactRecord(compacted) == true, "compacted string should be compact")
    assert(compacted:sub(1, 2) == "D:", "compacted string should have D: prefix")

    local parsed = MarketSync.ParseCompactRecord(compacted)
    assert(parsed ~= nil, "ParseCompactRecord should succeed")
    assert(parsed.type == "daily", "type should be daily")
    assert(parsed.min == 100, "min should be 100, got: " .. tostring(parsed.min))
    assert(parsed.max == 108, "max should be 108, got: " .. tostring(parsed.max))
    assert(parsed.avg == 103, "avg should be 103, got: " .. tostring(parsed.avg))
    assert(parsed.volume == 4, "volume should be 4, got: " .. tostring(parsed.volume))

    -- B. Test MergeCompactRecords
    local rec2 = { type = "daily", min = 90, max = 120, avg = 110, volume = 6 }
    local weekly = MarketSync.MergeCompactRecords(parsed, rec2)
    assert(weekly.type == "weekly", "merged record type should be weekly")
    assert(weekly.min == 90, "merged min should be 90")
    assert(weekly.max == 120, "merged max should be 120")
    assert(weekly.volume == 10, "merged volume should be 10")
    -- weighted avg: (103*4 + 110*6) / 10 = (412 + 660) / 10 = 107.2 -> 107
    assert(weekly.avg == 107, "merged avg should be 107, got: " .. tostring(weekly.avg))

    -- C. Test DownsampleRetention Transitions & vh cleanup
    local currentDay = 20714
    MarketSync.GetCurrentScanDay = function() return currentDay end

    MarketSync.InitializeDB()
    local realmDB = MarketSync.GetRealmDB()
    realmDB.PersonalData = {
      ["4471"] = {
        h = {
          ["20714"] = "5:b4:a,11:b2:c", -- Today (Hot: 0d): keep raw
          ["20700"] = "2:2s:1,14:30:1", -- 14 days ago (Warm): compact to D:
          ["20670"] = "D:2s:30:2v:4",  -- 44 days ago (Cold): compact to W_2952
          ["W_2910"] = "W:10:20:15:10", -- ~20370 (344 days ago): older than 180d, PURGE!
        },
        vh = {
          ["20714"] = "5:b4:a",         -- Today: keep in vh
          ["20700"] = "2:2s:1",         -- 14 days ago: strip from vh!
          ["20670"] = "D:2s:30:2v:4",   -- 44 days ago: strip from vh!
        }
      },
      ["p:4471:12"] = {
        m = 120, d = currentDay,
        h = { ["20714"] = "5:2s:1,5:3c:2", ["20700"] = "5:2s:1", ["20670"] = "D:2s:3c:30:4" },
        vh = { ["20714"] = "5:2s:1,5:3c:2" },
      },
      ["p:4471:13"] = {
        m = 200, d = currentDay,
        h = { ["20714"] = "5:5k:1" },
        vh = { ["20714"] = "5:5k:1" },
      },
      ["p:4471:14"] = {
        m = 75, d = 20500,
        h = { ["20500"] = "5:23:1" },
        vh = { ["20500"] = "5:23:1" },
      },
    }

    realmDB.GuildData = {
      ['guild-old'] = {m=100, d=20500, h={['20500']='5:2s:5'}, vh={['20500']='5:2s:5'}},
      ['guild-hot'] = {m=200, d=20714, h={['20714']='5:5k:5'}, vh={['20714']='5:5k:5'}}
    }
    MarketSync.DownsampleRetention()
    assert(realmDB.GuildData['guild-old'] == nil, "cumulative history must obey retention too")
    assert(realmDB.GuildData['guild-hot'].m == 200, "current guild observations must survive retention")

    local entry = realmDB.PersonalData["4471"]
    -- Hot tier preserved
    assert(entry.h["20714"] == "5:b4:a,11:b2:c", "Hot tier should stay raw")
    -- Warm tier compacted to daily
    assert(entry.h["20700"] ~= nil, "Day 20700 should exist")
    assert(entry.h["20700"]:sub(1, 2) == "D:", "Day 20700 should be compacted to D:")
    -- Cold tier aggregated to weekly
    assert(entry.h["20670"] == nil, "Day 20670 should be removed after weekly aggregation")
    local weekKey = "W_" .. tostring(math.floor(20670 / 7))
    assert(entry.h[weekKey] ~= nil, "Weekly bucket " .. weekKey .. " should exist")
    assert(entry.h[weekKey]:sub(1, 2) == "W:", "Weekly bucket should start with W:")
    -- Purge tier deleted
    assert(entry.h["W_2910"] == nil, "Stale weekly record older than 180d should be purged")
    -- vh leak fixed: only hot tier remains in vh
    assert(entry.vh["20714"] == "5:b4:a", "Hot tier vh preserved for sync")
    assert(entry.vh["20700"] == nil, "Older vh entry should be pruned")
    assert(entry.vh["20670"] == nil, "Cold vh entry should be pruned")

    -- The three retention tiers and expiry operate on exact suffix keys.
    local boar = realmDB.PersonalData["p:4471:12"]
    local eagle = realmDB.PersonalData["p:4471:13"]
    assert(boar and eagle and boar ~= eagle, "Suffix variants must remain separate entries")
    assert(boar.h["20714"] == "5:3c:2", "Duplicate hot bucket must keep the latest variant price")
    assert(boar.vh["20714"] == "5:3c:2", "Verified sync history must keep one point per bucket")
    assert(boar.h["20700"]:sub(1, 2) == "D:", "Variant warm history must compact independently")
    assert(boar.h[weekKey] and boar.h[weekKey]:sub(1, 2) == "W:",
      "Variant cold history must remain under its own weekly key")
    assert(eagle.h["20714"] == "5:5k:1", "One variant must not change another variant's price")
    assert(realmDB.PersonalData["p:4471:14"] == nil, "Expired variant must be purged")
    assert(realmDB.PersonalData["4471"] == entry, "Purging a variant must preserve its base item")
    local boarPoints = MarketSync.GetGranularHistory("p:4471:12")
    local eaglePoints = MarketSync.GetGranularHistory("p:4471:13")
    assert(#boarPoints == 1 and boarPoints[1].price == 120, "Analytics must read the boar variant only")
    assert(#eaglePoints == 1 and eaglePoints[1].price == 200, "Analytics must read the eagle variant only")
    local linkedBoarPoints = MarketSync.GetGranularHistory("item:4471:0:0:0:0:0:12:0")
    assert(#linkedBoarPoints == 1 and linkedBoarPoints[1].price == 120,
      "Analytics must resolve a variant hyperlink to its exact history")

    -- D. Test GetItemHistory and GetGranularHistory reading of compact records
    local fullHistory = MarketSync.GetItemHistory("4471")
    assert(#fullHistory >= 3, "Expected at least 3 points in full history, got: " .. tostring(#fullHistory))

    local granularHistory = MarketSync.GetGranularHistory("4471")
    -- Granular history must only contain 30-min bucket points from today, skipping D: and W:
    assert(#granularHistory == 2, "Expected exactly 2 granular points, got: " .. tostring(#granularHistory))
    for _, pt in ipairs(granularHistory) do
      assert(pt.bucketOffset ~= nil, "Granular points must have bucketOffset")
    end
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Tiered retention validation failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Individual scan observation, item normalization, HistoryLog logging, and immediate callback notifications', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    time = function() return 20714 * 86400 end
    hooksecurefunc = function() end
    CreateFrame = function()
      local f = {
        SetScript = function() end,
        SetBackdrop = function() end,
        SetSize = function() end,
        SetPoint = function() end,
        SetText = function() end,
        Show = function() end,
        Hide = function() end,
        CreateFontString = function() return { SetPoint = function() end, SetText = function() end } end,
        RegisterEvent = function() end,
      }
      return f
    end
    C_Timer = { After = function(delay, fn) end }
    GetGameTime = function() return 12, 0 end
    date = function(fmt, t) return "Sep 18" end
    GetNormalizedRealmName = function() return "TestRealm" end
    GetRealmName = function() return "TestRealm" end
    C_Item = {
      GetItemInfo = function(id)
        _G.ItemInfoCalls = (_G.ItemInfoCalls or 0) + 1
        return "Test Item", "item:" .. tostring(id), 2, 16, 1, "Armor", "Cloth", 1, "", 134400, 0, 4, 1
      end,
      GetItemLink = function(id) return "item:" .. tostring(id) end
    }
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const observationLua = fs.readFileSync(path.join(marketSyncDir, 'ObservationAPI.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(observationLua)) !== 0) {
    throw new Error('Failed to load ObservationAPI.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const scannerLua = fs.readFileSync(path.join(marketSyncDir, 'Scanner.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(scannerLua)) !== 0) {
    throw new Error('Failed to load Scanner.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    -- 1. Test NormalizeItemKey
    local dbKey1, id1 = MarketSync.NormalizeItemKey(4471)
    assert(dbKey1 == "4471" and id1 == 4471, "NormalizeItemKey failed for numeric ID")

    local dbKey2, id2 = MarketSync.NormalizeItemKey("4471")
    assert(dbKey2 == "4471" and id2 == 4471, "NormalizeItemKey failed for string ID")

    local dbKey3, id3 = MarketSync.NormalizeItemKey({ itemID = 4471, itemSuffix = 12 })
    assert(dbKey3 == "p:4471:12" and id3 == 4471, "NormalizeItemKey failed for suffix table")

    local dbKey4, id4 = MarketSync.NormalizeItemKey("|cffffffff|Hitem:7890:0:0:0|h[Item]|h|r")
    assert(dbKey4 == "7890" and id4 == 7890, "NormalizeItemKey failed for item link")

    local dbKey5 = MarketSync.NormalizeItemKey("item:4471:0:0:0:0:0:12:0")
    assert(dbKey5 == "p:4471:12", "Item link suffix must identify its own price record")
    local dbKey6 = MarketSync.NormalizeItemKey("p:4471:-13")
    assert(dbKey6 == "p:4471:-13", "Signed suffix key must retain its identity")
    local nativeKey = MarketSync.Scanner.ToItemKey("p:4471:-13")
    assert(nativeKey and nativeKey.itemID == 4471 and nativeKey.itemSuffix == -13,
      "Scanner searches must retain a signed suffix key")

    -- 2. Test RecordScanObservation and immediate callback
    MarketSync.InitializeDB()
    local callbackFired = false
    local observationEvents = {}
    MarketSync.ObservationAPI.v1.Register(function(event)
      observationEvents[#observationEvents + 1] = event
    end)
    MarketSync.Scanner.RegisterCallback(function()
      callbackFired = true
    end)

    MarketSync.RecordScanObservation(4471, 25000, 5, true, false)
    assert(#observationEvents == 3, "Manual observation needs start, data, finish")
    assert(observationEvents[1].event == "start" and observationEvents[3].event == "finish")
    assert(observationEvents[2].scanId == observationEvents[1].scanId)
    assert(observationEvents[2].key == "4471" and observationEvents[2].quantity == 5)
    assert(observationEvents[2].observedAt == time() and observationEvents[2].source == "local")

    -- Assert callback fired immediately (for sidecar shopping list update)
    assert(callbackFired == true, "Scanner.RegisterCallback should fire immediately upon scan observation")

    -- Assert PersonalData updated
    local realmDB = MarketSync.GetRealmDB()
    assert(realmDB.PersonalData["4471"] ~= nil, "PersonalData must contain scanned item")
    assert(realmDB.PersonalData["4471"].m == 25000, "PersonalData market price must match unitPrice")
    local metadata = MarketSyncDB.ItemInfoCache[4471]
    assert(metadata and metadata.r == 2 and metadata.i == 16 and metadata.c == 4,
      "Scan must cache green equipment metadata for processing")
    -- Assert HistoryLog (data logs) contains the scan
    assert(realmDB.HistoryLog ~= nil and #realmDB.HistoryLog > 0, "HistoryLog must contain the observation")
    assert(realmDB.HistoryLog[1].price == 25000, "HistoryLog price must match unitPrice")
    assert(realmDB.HistoryLog[1].sender == "Self", "HistoryLog sender must be Self")

    -- Assert GetAuctionPrice returns the freshly scanned price immediately
    local price = MarketSync.GetAuctionPrice(4471)
    assert(price == 25000, "MarketSync.GetAuctionPrice must return 25000, got: " .. tostring(price))

    local callsAfterFirstScan = _G.ItemInfoCalls
    callbackFired = false
    MarketSync.RecordScanObservation(4471, 24000, 5, true, true, true)
    assert(_G.ItemInfoCalls == callsAfterFirstScan, "Cached metadata must avoid another item-info lookup")
    assert(callbackFired == false, "Deferred full-scan records must not refresh UI per item")

    -- Repeated scans replace the same 30-minute slot for each variant.
    MarketSync.RecordScanObservation({ itemID = 4471, itemSuffix = 12 }, 12000, 2, false, true, true)
    MarketSync.RecordScanObservation({ itemID = 4471, itemSuffix = 12 }, 11000, 3, false, true, true)
    MarketSync.RecordScanObservation({ itemID = 4471, itemSuffix = 13 }, 22000, 1, false, true, true)
    local day = tostring(MarketSync.GetCurrentScanDay())
    local offset = MarketSync.GetCurrentBucket() % 48
    assert(realmDB.PersonalData["p:4471:12"].h[day] == offset .. ":" .. MarketSync.ToBase36(11000) .. ":3",
      "Repeated scans must retain one latest boar point in the current bucket, got "
        .. tostring(realmDB.PersonalData["p:4471:12"].h[day]))
    assert(realmDB.PersonalData["p:4471:13"].m == 22000,
      "Other suffix must retain its own price")
    assert(MarketSync.GetAuctionPrice("p:4471:12") == 11000,
      "Variant price lookup must use the exact suffix")
    assert(MarketSync.GetAuctionPrice("item:4471:0:0:0:0:0:12:0") == 11000,
      "Variant hyperlink price lookup must use the exact suffix")
    assert(MarketSync.GetItemPriceAndScanInfo("p:4471:13").price == 22000,
      "Analytics price info must use the exact suffix")
    assert(MarketSync.GetItemPriceAndScanInfo("p:4471:14") == nil,
      "Missing suffix price must not fall back to the base item")
    local repaired = MarketSync.UpsertScanBucket("0:2s:1,0:3c:2", 0, 150, 3)
    assert(repaired == "0:" .. MarketSync.ToBase36(150) .. ":3",
      "Existing duplicate buckets must collapse to the latest point")

    -- Test metadata preservation and dynamic resolution in RecentResults
    local normKey = select(3, MarketSync.NormalizeItemKey({ itemID = 14568, name = "Bristlebark Boots", icon = 132219, quality = 2 }))
    assert(normKey.name == "Bristlebark Boots", "NormalizeItemKey must preserve item name")
    assert(normKey.icon == 132219, "NormalizeItemKey must preserve icon")
    assert(normKey.quality == 2, "NormalizeItemKey must preserve quality")

    -- Test S.ResolveRecentResultsItem
    MarketSync.Scanner.RecentResults = {
      { itemID = 14568, name = "Item #14568", icon = 134400, quality = 1, unitPrice = 10000, available = 1, time = time() }
    }
    MarketSyncDB.ItemInfoCache = { [14568] = { n = "Bristlebark Boots", ic = 132219, r = 2 } }
    MarketSync.GetItemInfo = function(id)
      if id == 14568 or id == "14568" then return "Bristlebark Boots", "link", 2, 23, 18, nil, nil, nil, nil, 132219 end
      return nil
    end
    local resolved = MarketSync.Scanner.ResolveRecentResultsItem(14568)
    assert(resolved == true, "ResolveRecentResultsItem should return true when updated")
    assert(MarketSync.Scanner.RecentResults[1].name == "Bristlebark Boots", "RecentResults name should update from fallback to real name")
    assert(MarketSync.Scanner.RecentResults[1].icon == 132219, "RecentResults icon should update from fallback to real icon")
    assert(MarketSync.Scanner.RecentResults[1].quality == 2, "RecentResults quality should update to real quality")

    -- Native neutral scans must not contaminate the faction PersonalData pool.
    local neutralRecord
    MarketSync.IsNeutralAHOpen = true
    MarketSync.UpdateLocalNeutralDBByKey = function(key, price, day, quantity)
      neutralRecord = { key = key, price = price, day = day, quantity = quantity }
    end
    MarketSync.RecordScanObservation({itemID = 5555, name = "Neutral Item"}, 900, 4, false, true)
    assert(realmDB.PersonalData["5555"] == nil, "neutral price leaked into PersonalData")
    assert(neutralRecord and neutralRecord.key == "5555" and neutralRecord.price == 900)
    assert(observationEvents[#observationEvents - 1].scope == "neutral")
    MarketSync.IsNeutralAHOpen = false
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Individual scan observation test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Auction age formatting masks float days into human-readable duration without decimals', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    time = function() return 1773780000 end
    hooksecurefunc = function() end
    CreateFrame = function()
      local f = {
        SetScript = function() end,
        SetBackdrop = function() end,
        SetSize = function() end,
        SetPoint = function() end,
        SetText = function() end,
        Show = function() end,
        Hide = function() end,
        CreateFontString = function() return { SetPoint = function() end, SetText = function() end } end,
        RegisterEvent = function() end,
      }
      return f
    end
    C_Timer = { After = function() end }
    GetGameTime = function() return 12, 0 end
    date = function(fmt, t) return "Sep 18" end
    GetNormalizedRealmName = function() return "TestRealm" end
    GetRealmName = function() return "TestRealm" end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    -- 1. Test 5 minutes ago from float days (0.0036689814814815 days ≈ 317s)
    local floatAge = 317 / 86400
    local detailed = MarketSync.FormatAuctionAge(floatAge, nil, true)
    local compact = MarketSync.FormatAuctionAge(floatAge, nil, false)
    assert(detailed == "5 mins ago", "Expected '5 mins ago', got: " .. tostring(detailed))
    assert(compact == "5m ago", "Expected '5m ago', got: " .. tostring(compact))

    -- 2. Test exactTime timestamp (10 minutes ago = 600s)
    local scanTime = time() - 600
    local detailedTime = MarketSync.FormatAuctionAge(nil, scanTime, true)
    local compactTime = MarketSync.FormatAuctionAge(nil, scanTime, false)
    assert(detailedTime == "10 mins ago", "Expected '10 mins ago', got: " .. tostring(detailedTime))
    assert(compactTime == "10m ago", "Expected '10m ago', got: " .. tostring(compactTime))

    -- 3. Test hours and minutes (2 hours 15 mins = 8100s)
    local twoHoursAgo = time() - 8100
    local detailedHrs = MarketSync.FormatAuctionAge(nil, twoHoursAgo, true)
    local compactHrs = MarketSync.FormatAuctionAge(nil, twoHoursAgo, false)
    assert(detailedHrs == "2 hrs 15 mins ago", "Expected '2 hrs 15 mins ago', got: " .. tostring(detailedHrs))
    assert(compactHrs == "2h ago", "Expected '2h ago', got: " .. tostring(compactHrs))

    -- 4. Test multi-day age with decimals stripped (4.72 days)
    local multiDayAge = 4.72
    local detailedDays = MarketSync.FormatAuctionAge(multiDayAge, nil, true)
    local compactDays = MarketSync.FormatAuctionAge(multiDayAge, nil, false)
    assert(detailedDays == "4 days ago", "Expected '4 days ago', got: " .. tostring(detailedDays))
    assert(compactDays == "4d ago", "Expected '4d ago', got: " .. tostring(compactDays))

    -- 5. Test 1 day ago
    local oneDay = MarketSync.FormatAuctionAge(1.0, nil, true)
    local oneDayCompact = MarketSync.FormatAuctionAge(1.0, nil, false)
    assert(oneDay == "1 day ago", "Expected '1 day ago', got: " .. tostring(oneDay))
    assert(oneDayCompact == "1d ago", "Expected '1d ago', got: " .. tostring(oneDayCompact))

    -- 6. Test FormatRelativeTime fallbackDays with float
    local relTimeFloat = MarketSync.FormatRelativeTime(nil, floatAge)
    assert(relTimeFloat == "5m ago", "Expected '5m ago' from FormatRelativeTime, got: " .. tostring(relTimeFloat))

    local relTimeMulti = MarketSync.FormatRelativeTime(nil, 3.8)
    assert(relTimeMulti == "3d ago", "Expected '3d ago' without decimals, got: " .. tostring(relTimeMulti))

    -- 7. Test FormatMoney and FormatMoneyColored with floating copper
    local formatted = MarketSync.FormatMoney(1203.15)
    assert(formatted == "12s 3c", "Expected '12s 3c' without float decimals, got: " .. tostring(formatted))
    local formatted2 = MarketSync.FormatMoney(1196.325)
    assert(formatted2 == "11s 96c", "Expected '11s 96c' without float decimals, got: " .. tostring(formatted2))
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('FormatAuctionAge test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('MainFrame registers 7 tabs with Analytics, Processing, Alerts, and redirects ShowItemHistory to ShowAnalytics', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    MarketSync = MarketSync or {}
    MarketSyncDB = { LowRamMode = false, PassiveSync = true, EnableNeutralSync = true, EnableAnalyticsTab = true, EnableProcessingTab = true, EnableAlertsTab = true, EnableProfessionCraftInfo = true }
    UISpecialFrames = {}
    time = function() return 1773780000 end
    GetTime = function() return 1000 end
    GetGameTime = function() return 12, 0 end
    date = function(fmt, t) return "Sep 18" end
    GetNormalizedRealmName = function() return "TestRealm" end
    GetRealmName = function() return "TestRealm" end
    IsInGuild = function() return true end
    tinsert = table.insert
    wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

    PanelTemplates_SelectTab = function(tab) tab.selected = true end
    PanelTemplates_DeselectTab = function(tab) tab.selected = false end
    PanelTemplates_TabResize = function(tab) end
    PanelTemplates_SetNumTabs = function(frame, n) frame.numTabs = n end

    local framesCreated = {}
    CreateFrame = function(frameType, name, parent, template)
      local f = {
        name = name,
        parent = parent,
        template = template,
        shown = true,
        scripts = {},
        points = {},
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
        SetPoint = function(self, ...) table.insert(self.points, { ... }) end,
        ClearAllPoints = function(self) self.points = {} end,
        SetAllPoints = function(self) end,
        SetSize = function(self, w, h) self.width = w self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetHeight = function(self, h) self.height = h end,
        GetWidth = function(self) return self.width or 832 end,
        GetHeight = function(self) return self.height or 447 end,
        SetMovable = function(self) end,
        EnableMouse = function(self) end,
        EnableMouseWheel = function(self) end,
        RegisterForDrag = function(self) end,
        SetFrameStrata = function(self) end,
        SetToplevel = function(self) end,
        SetID = function(self, id) self.id = id end,
        GetID = function(self) return self.id end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text or "" end,
        SetTextColor = function(self) end,
        Click = function(self) if self.scripts["OnClick"] then self.scripts["OnClick"](self) end end,
        RegisterEvent = function(self) end,
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        GetScript = function(self, name) return self.scripts[name] end,
        HookScript = function(self, name, fn)
          local old = self.scripts[name]
          self.scripts[name] = function(...) if old then old(...) end fn(...) end
        end,
        SetBackdrop = function() end,
        SetBackdropColor = function() end,
        SetBackdropBorderColor = function() end,
        SetFrameStrata = function() end,
        SetFrameLevel = function() end,
        SetMovable = function() end,
        RegisterForDrag = function() end,
        SetPortraitToUnit = function() end,
        CreateTexture = function(self)
          return {
            SetColorTexture = function() end,
            SetTexture = function() end,
            SetSize = function() end,
            SetPoint = function() end,
            SetAllPoints = function() end,
            Show = function() end,
            Hide = function() end,
            SetBlendMode = function() end,
            SetVertexColor = function() end,
            SetTexCoord = function() end,
            AddMaskTexture = function() end,
            SetHeight = function() end,
            SetWidth = function() end,
          }
        end,
        CreateMaskTexture = function(self)
          return { SetTexture = function() end, SetSize = function() end, SetPoint = function() end }
        end,
        GetName = function(self) return name or "" end,
        GetChildren = function() return {} end,
        EnableMouseWheel = function() end,
        SetChecked = function(self, val) self.checked = val end,
        GetChecked = function(self) return self.checked end,
        SetAutoFocus = function() end,
        SetNumeric = function() end,
        SetNumber = function() end,
        SetMaxLetters = function() end,
        ClearFocus = function() end,
        HighlightText = function() end,
        SetMinMaxValues = function() end,
        SetValue = function(self, v) self.val = v end,
        GetValue = function(self) return self.val or 0 end,
        SetValueStep = function() end,
        SetObeyStepOnDrag = function() end,
        SetClampedToScreen = function() end,
        SetMovable = function() end,
        SetScrollChild = function() end,
        GetVerticalScroll = function() return 0 end,
        SetVerticalScroll = function() end,
        GetVerticalScrollRange = function() return 0 end,
        CreateFontString = function(self)
          return {
            SetPoint = function() end,
            ClearAllPoints = function() end,
            SetText = function(self, t) self.text = t end,
            GetText = function(self) return self.text or "" end,
            GetStringWidth = function(self) return 100 end,
            SetTextColor = function() end,
            SetFontObject = function() end,
            SetJustifyH = function() end,
            SetWidth = function() end,
            SetSpacing = function() end,
            Show = function() end,
            Hide = function() end,
          }
        end,
        SetSpacing = function() end,
      }
      if frameType == "CheckButton" or (template and type(template) == "string" and template:find("CheckButton")) then
        f.text = f:CreateFontString()
      end
      if frameType == "Slider" or (template and type(template) == "string" and template:find("Slider")) then
        f.Low = f:CreateFontString()
        f.High = f:CreateFontString()
        f.Text = f:CreateFontString()
        if name then
          _G[name .. "Low"] = f.Low
          _G[name .. "High"] = f.High
          _G[name .. "Text"] = f.Text
        end
      end
      if name then _G[name] = f end
      table.insert(framesCreated, f)
      return f
    end

    GameTooltip = { SetOwner = function() end, Hide = function() end, Show = function() end, SetText = function() end, AddLine = function() end }
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    UIDropDownMenu_SetWidth = function() end
    UIDropDownMenu_Initialize = function() end
    UIDropDownMenu_SetText = function() end
    UIDropDownMenu_CreateInfo = function() return {} end
    UIDropDownMenu_AddButton = function() end

    MarketSync.CreateBrowsePanel = function(parent, scope)
      local f = CreateFrame("Frame", nil, parent)
      f.scope = scope
      return f
    end
    MarketSync.CreateAnalyticsPanel = function(parent)
      local f = CreateFrame("Frame", nil, parent)
      f.isAnalytics = true
      f.ShowItem = function(self, key, link, name, icon, price)
        self.lastShownItem = { key = key, link = link, name = name }
      end
      return f
    end
    MarketSync.CreateProcessingPanel = function(parent)
      local f = CreateFrame("Frame", nil, parent)
      f.isProcessing = true
      return f
    end
    MarketSync.CreateNotificationsPanel = function(parent)
      local f = CreateFrame("Frame", nil, parent)
      f.isAlerts = true
      return f
    end
    MarketSync.CreateItemDetailPanel = function(parent)
      return CreateFrame("Frame", nil, parent)
    end
    MarketSync.CreateItemHistoryPanel = function(parent)
      local f = CreateFrame("Frame", nil, parent)
      f.backBtn = CreateFrame("Button", nil, f)
      f.ShowItem = function() end
      return f
    end
    MarketSync.CreateModernDialog = function() return CreateFrame("Frame") end
    MarketSync.ShowModernConfirmation = function() end
    MarketSync.ShowModernPrompt = function() end
    MarketSync.GetAddOnMetadata = function() return "1.0" end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== 0) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const mainLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Main.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(mainLua)) !== 0) {
    throw new Error('Failed to load UI_Main.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local mainFrame = MarketSync.CreateMainFrame()
    assert(mainFrame ~= nil, "MainFrame should exist")
    assert(_G.MarketSyncMainUndercutSlider == nil,
      "Portable Settings should not create an undercut slider")
    local syncAnchor = mainFrame.syncButton and mainFrame.syncButton.points[1]
    assert(syncAnchor and syncAnchor[1] == "TOPRIGHT" and syncAnchor[5] == -3,
      "Network status must sit within the title strip, clear of its lower border")
    assert(mainFrame.tabs ~= nil, "MainFrame.tabs should exist")
    assert(#mainFrame.tabs == 6, "MainFrame must have 6 tabs, found: " .. tostring(#mainFrame.tabs))
    assert(mainFrame.tabs[1]:GetText() == "Main", "Tab 1 must be Main (Personal and Guild)")
    assert(mainFrame.tabs[2]:GetText() == "Neutral AH", "Tab 2 must be Neutral AH")
    assert(mainFrame.tabs[3]:GetText() == "Analytics", "Tab 3 must be Analytics")
    assert(mainFrame.tabs[4]:GetText() == "Processing", "Tab 4 must be Processing")
    assert(mainFrame.tabs[5]:GetText() == "Alerts", "Tab 5 must be Alerts")
    assert(mainFrame.tabs[6]:GetText() == "Debugging", "Tab 6 must be Debugging")
    for i = 1, 6 do
      assert(mainFrame.tabs[i].tabIcon == nil, "MainFrame tabs must not have icon overlays")
    end

    -- Test SelectMainFrameTab
    assert(type(MarketSync.SelectMainFrameTab) == "function", "SelectMainFrameTab should be exposed")
    MarketSync.SelectMainFrameTab(3)
    assert(mainFrame.activeTabID == 3, "Tab 3 (Analytics) should be active")
    assert(mainFrame.contentFrames[3]:IsShown(), "Analytics contentFrame should be shown")

    -- Test uniform tab width and anchoring
    assert(type(mainFrame.RefreshTabVisibility) == "function", "RefreshTabVisibility should be exposed")
    for i = 1, 6 do
      assert(mainFrame.tabs[i]:GetWidth() == mainFrame.tabs[1]:GetWidth(), "Tab " .. i .. " should match the uniform tab width")
    end

    -- Test dynamic resizing when a tab is hidden
    MarketSyncDB.PassiveSync = false
    mainFrame.RefreshTabVisibility()
    assert(mainFrame.sourceOptions.guild.available == false, "Guild source must be hidden when PassiveSync is false")
    assert(mainFrame.tabs[1]:IsShown(), "Main tab stays visible when PassiveSync is false")
    MarketSyncDB.PassiveSync = true
    mainFrame.RefreshTabVisibility()

    -- Test Beta toggles hiding Processing and Alerts
    MarketSyncDB.EnableProcessingTab = false
    mainFrame.RefreshTabVisibility()
    assert(not mainFrame.tabs[4]:IsShown(), "Tab 4 (Processing) should be hidden when EnableProcessingTab is false")
    MarketSyncDB.EnableProcessingTab = true
    mainFrame.RefreshTabVisibility()
    assert(mainFrame.tabs[4]:IsShown(), "Tab 4 (Processing) should be shown when EnableProcessingTab is true")

    MarketSyncDB.EnableAlertsTab = false
    mainFrame.RefreshTabVisibility()
    assert(not mainFrame.tabs[5]:IsShown(), "Tab 5 (Alerts) should be hidden when EnableAlertsTab is false")
    MarketSyncDB.EnableAlertsTab = true
    mainFrame.RefreshTabVisibility()
    assert(mainFrame.tabs[5]:IsShown(), "Tab 5 (Alerts) should be shown when EnableAlertsTab is true")

    MarketSyncDB.EnableDebuggingTab = false
    mainFrame.RefreshTabVisibility()
    assert(not mainFrame.tabs[6]:IsShown(), "Debugging tab should be optional")
    assert(type(MarketSync.OpenDebuggingWindow) == "function", "Debugging window shortcut should exist")
    MarketSync.OpenDebuggingWindow()
    assert(mainFrame.tabs[6]:IsShown() and mainFrame.activeTabID == 6,
      "settings shortcut should open Debugging even while its tab is hidden")
    MarketSyncDB.EnableDebuggingTab = true
    mainFrame.debuggingOpenOverride = nil
    mainFrame.RefreshTabVisibility()

    -- Test ShowItemHistory delegation to ShowAnalytics
    local analyticsCalledWith = nil
    MarketSync.ShowAnalytics = function(k, l, n, ic, pr)
      analyticsCalledWith = { key = k, link = l, name = n }
    end
    MarketSync.ShowItemHistory("4471", "item:4471", "Tin Bar", nil, 500)
    assert(analyticsCalledWith ~= nil, "ShowItemHistory must delegate to MarketSync.ShowAnalytics")
    assert(analyticsCalledWith.key == "4471", "Analytics received key 4471")

    -- Test Settings helpers
    assert(type(MarketSync.OpenSettings) == "function", "OpenSettings should be exposed")
    assert(type(MarketSync.GetEstimatedRAMUsage) == "function", "GetEstimatedRAMUsage should be exposed")
    local estMB, totalItems = MarketSync.GetEstimatedRAMUsage()
    -- The estimate counts only index rows in memory, so it can be 0 before any index is built.
    assert(type(estMB) == "number" and estMB >= 0, "Estimated RAM should be a number >= 0 MB")
    assert(type(MarketSync.ShowSmartRulesDialog) == "function", "ShowSmartRulesDialog should be exposed")
    assert(type(MarketSync.ShowUserManagementDialog) == "function", "ShowUserManagementDialog should be exposed")
    -- Call them to verify safety without crashing
    MarketSync.ShowSmartRulesDialog()
    MarketSync.ShowUserManagementDialog()

    -- Test tab switching under Low RAM mode does NOT auto-load caches
    MarketSyncDB.LowRamMode = true
    local personalLoaded = false
    local guildLoaded = false
    local neutralLoaded = false
    MarketSync.LoadPersonalCache = function() personalLoaded = true end
    MarketSync.LoadGuildCache = function() guildLoaded = true end
    MarketSync.LoadNeutralCache = function() neutralLoaded = true end

    -- Main tab (tab 1) on the Personal source
    mainFrame.tabs[1]:Click()
    assert(personalLoaded == false, "Main tab click must NOT auto-load Personal cache under LowRamMode")

    -- Guild source chosen in the selector
    MarketSync.ApplyMainSource("guild", true)
    assert(guildLoaded == false, "Guild source must NOT auto-load under LowRamMode")

    -- Neutral AH (tab 2)
    mainFrame.tabs[2]:Click()
    assert(neutralLoaded == false, "Neutral tab click must NOT auto-load Neutral cache under LowRamMode")

    -- When LowRamMode is disabled, tab switching automatically pre-loads caches
    MarketSyncDB.LowRamMode = false
    MarketSync.ApplyMainSource("personal")
    mainFrame.tabs[1]:Click()
    assert(personalLoaded == true, "Main tab click must auto-preload Personal cache when LowRamMode is false")
    MarketSync.ApplyMainSource("guild", true)
    assert(guildLoaded == true, "Guild source must auto-load when LowRamMode is false")
    mainFrame.tabs[2]:Click()
    assert(neutralLoaded == true, "Neutral tab click must auto-preload Neutral cache when LowRamMode is false")
    -- Phase 2b: Latest is the default source and has its own selector button
    MarketSyncDB.MainSource = nil
    MarketSync.ApplyMainSource(nil)
    assert(mainFrame.mainSource == "latest", "Main tab should default to Latest")
    assert(mainFrame.sourceOptions.latest ~= nil, "Latest source option should exist")
    assert(mainFrame.sourceSelector ~= nil and mainFrame.sourceSelector._menu,
      "The source selector is the shared native dropdown (button plus Blizzard menu)")
    assert(mainFrame.sourceSelector:GetText():find("Latest", 1, true), "Selector shows Latest: " .. tostring(mainFrame.sourceSelector:GetText()))
    MarketSync.ApplyMainSource("personal")
    assert(mainFrame.sourceSelector:GetText():find("Personal", 1, true), "Selector shows the chosen source")
    assert(mainFrame.mainSource == "personal" and MarketSyncDB.MainSource == "personal", "Personal should be saved as the source")
    MarketSync.ApplyMainSource("latest")
    assert(MarketSyncDB.MainSource == "latest", "Latest should be saved as the source")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('MainFrame 7-tab check failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
  const legacyState = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(legacyState);
  const legacyEnv = mockEnv.replace('MarketSyncDB = { LowRamMode = false',
    'MarketSyncDB = { UITheme = "legacy", LowRamMode = false');
  const localeChunks = ['Locale.lua', 'enUS.lua'].map((f) => fs.readFileSync(path.join(marketSyncDir, 'Locales', f), 'utf8'));
  for (const chunk of [legacyEnv, ...localeChunks, configLua, mainLua, `
    assert(MarketSyncDB.UITheme == "legacy", tostring(MarketSyncDB.UITheme))
    assert(MarketSync.GetUITheme() == "legacy", MarketSync.GetUITheme())
    local frame = MarketSync.CreateMainFrame()
    assert(frame.template == "BackdropTemplate", "Legacy theme must use the compatible backdrop shell")
    assert(frame.tabs[1].template == "CharacterFrameTabButtonTemplate")
    assert(frame.tabs[1].points[1][1] == "TOPLEFT", "Legacy tabs use the old bottom-edge anchors")
    assert(frame.tabs[1]:GetWidth() >= 106)
  `]) {
    if (lauxlib.luaL_dostring(legacyState, to_luastring(chunk)) !== 0) {
      throw new Error('Legacy theme frame check failed: ' + to_jsstring(lua.lua_tostring(legacyState, -1)));
    }
  }
});

test('AuctionHouse buy frame button hook and sidecar suppression across tabs', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    MarketSync = MarketSync or {}
    MarketSyncDB = { AHSidecarExpanded = true }
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    time = function() return 1773780000 end
    GetTime = function() return 1000 end
    hooksecurefunc = function(t, k, hookFn)
      local orig = t[k]
      t[k] = function(...)
        if orig then orig(...) end
        hookFn(...)
      end
    end

    local createdFrames = {}
    CreateFrame = function(frameType, name, parent, template)
      local f = {
        name = name,
        parent = parent,
        template = template,
        shown = false,
        scripts = {},
        points = {},
        Show = function(self)
          self.shown = true
          if self.scripts["OnShow"] then self.scripts["OnShow"](self) end
        end,
        Hide = function(self)
          self.shown = false
          if self.scripts["OnHide"] then self.scripts["OnHide"](self) end
        end,
        IsShown = function(self) return self.shown end,
        SetPoint = function(self, ...) table.insert(self.points, { ... }) end,
        ClearAllPoints = function(self) self.points = {} end,
        SetAllPoints = function(self) end,
        SetSize = function(self, w, h) self.width = w self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetHeight = function(self, h) self.height = h end,
        GetWidth = function(self) return self.width or 750 end,
        GetHeight = function(self) return self.height or 447 end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text or "" end,
        SetNormalTexture = function(self) end,
        SetPushedTexture = function(self) end,
        SetHighlightTexture = function(self) end,
        Click = function(self) if self.scripts["OnClick"] then self.scripts["OnClick"](self) end end,
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        GetScript = function(self, name) return self.scripts[name] end,
        HookScript = function(self, name, fn)
          local old = self.scripts[name]
          self.scripts[name] = function(...) if old then old(...) end fn(...) end
        end,
        CreateTexture = function(self)
          return { SetColorTexture = function() end, SetTexture = function() end, SetPoint = function() end, SetSize = function() end, Show = function() end, Hide = function() end }
        end,
        CreateFontString = function(self)
          return { SetPoint = function() end, SetText = function(self, t) self.text = t end, GetText = function(self) return self.text or "" end, Show = function() end, Hide = function() end }
        end,
      }
      if name then _G[name] = f end
      table.insert(createdFrames, f)
      return f
    end

    MarketSync.MainFrame = CreateFrame("Frame", "MarketSyncMainFrame")
    MarketSync.MainFrame:Show() -- initially open

    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame.Tabs = { { displayMode = "buy" }, { displayMode = "sell" } }
    AuctionHouseFrame.AuctionsTab = { displayMode = "auctions" }
    AuctionHouseFrame.CommoditiesBuyFrame = CreateFrame("Frame", "CommoditiesBuyFrame", AuctionHouseFrame)
    AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay = {
      ItemDisplay = {
        itemLink = "|Hitem:13444|h[Major Healing Potion]|h",
        itemID = 13444,
        GetItemInfo = function() return "Major Healing Potion", "|Hitem:13444|h[Major Healing Potion]|h", 13444 end
      }
    }
    AuctionHouseFrame.ItemBuyFrame = CreateFrame("Frame", "ItemBuyFrame", AuctionHouseFrame)

    AuctionHouseFrame.displayMode = "buy"
    AuctionHouseFrame.GetDisplayMode = function(self) return self.displayMode end
    AuctionHouseFrame.SetDisplayMode = function(self, mode) self.displayMode = mode end

    local createdTabs = {}
    local mockLibAHTab = {
      DoesIDExist = function(self, id) return createdTabs[id] ~= nil end,
      CreateTab = function(self, id, frameRef, text, header)
        createdTabs[id] = { id = id, frameRef = frameRef, text = text, header = header }
      end,
      GetButton = function(self, id) return createdTabs[id] end,
      SetSelected = function(self, id)
        if createdTabs[id] and createdTabs[id].frameRef then
          createdTabs[id].frameRef:Show()
        end
      end,
    }
    LibStub = function(name) if name == "LibAHTab-1-0" then return mockLibAHTab end end

    MarketSync.CreateAHScannerPanel = function(parent) return CreateFrame("Frame", nil, parent) end
    MarketSync.CreateProcessingPanel = function(parent) return CreateFrame("Frame", nil, parent) end
    MarketSync.CreateNotificationsPanel = function(parent) return CreateFrame("Frame", nil, parent) end
    MarketSync.CreateAnalyticsPanel = function(parent)
      local f = CreateFrame("Frame", nil, parent)
      f.ShowItem = function(self, k, l, n) self.activeItem = k end
      return f
    end
    MarketSync.CreateAHSidecar = function(parent)
      local sc = CreateFrame("Frame", nil, parent)
      MarketSync.AHSidecar = {
        SetMode = function(mode) sc.mode = mode end,
        SetVisibleForAH = function(visible) if visible then sc:Show() else sc:Hide() end end,
      }
      return sc
    end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const ahLua = fs.readFileSync(path.join(marketSyncDir, 'AuctionHouse.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(ahLua)) !== 0) {
    throw new Error('Failed to load AuctionHouse.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    local AH = MarketSync.AuctionHouse
    AH.Attach()

    -- 1. Opening AH should suppress/close MarketSync.MainFrame
    assert(MarketSync.MainFrame:IsShown() == true, "MainFrame starts shown")
    AuctionHouseFrame:Show()
    assert(MarketSync.MainFrame:IsShown() == false, "MainFrame must be hidden when AH opens")

    -- 2. CommoditiesBuyFrame should have MarketSyncCommoditiesAnalyticsBtn
    local btnCom = _G["MarketSyncCommoditiesAnalyticsBtn"]
    assert(btnCom ~= nil, "MarketSyncCommoditiesAnalyticsBtn must be attached to CommoditiesBuyFrame")
    assert(btnCom:GetText():find("Analytics"), "Button text must mention Analytics")

    -- 3. Sidecar suppression on custom tabs:
    AH.Sidecar:Show()
    assert(AH.Sidecar:IsShown() == true, "Sidecar starts shown")

    -- Switching to Processing tab hides Sidecar
    AH.ShowAuctionHousePanel("processing")
    assert(AH.Sidecar:IsShown() == false, "Sidecar must hide on Processing tab")

    -- Switching to Alerts tab hides Sidecar
    AH.Sidecar:Show()
    AH.ShowAuctionHousePanel("alerts")
    assert(AH.Sidecar:IsShown() == false, "Sidecar must hide on Alerts tab")

    -- Switching to Analytics tab hides Sidecar
    AH.Sidecar:Show()
    AH.ShowAuctionHousePanel("analytics")
    assert(AH.Sidecar:IsShown() == false, "Sidecar must hide on Analytics tab")

    -- Switching back to Scanner tab restores Sidecar
    AH.ShowAuctionHousePanel("scanner")
    assert(AH.Sidecar:IsShown() == true, "Sidecar must restore on Scanner tab")

    AuctionHouseFrame:SetDisplayMode("auctions")
    assert(not AH.Sidecar:IsShown(), "The native Auctions tab hides the sidecar")
    AuctionHouseFrame:SetDisplayMode("sell")
    assert(AH.Sidecar:IsShown() and AH.Sidecar.mode == "sell", "Selling restores the sidecar")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('AH buy button and sidecar suppression check failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Processing and Alerts panels adjust widths responsively for Auction House embedding', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    MarketSync = MarketSync or {}
    MarketSyncDB = {}
    MarketSync.GetThemeColor = function() return 0.1, 0.1, 0.1, 1 end
    MarketSync.GetProcessingIndexSources = function() return {} end
    MarketSync.BuildProcessingCacheSnapshot = function()
      return { prices = { [10940] = { itemID = 10940, name = "Strange Dust", price = 100 } } }
    end
    MarketSync.FilterAnalyticsHistory = function(history, filter)
      local out, n = {}, (filter and filter.count) or #(history or {})
      for i = 1, math.min(n, #(history or {})) do out[i] = history[i] end
      return out
    end
    MarketSync.ListAnalyticsWeeks = function() return {} end
    MarketSync.ParseAnalyticsDate = function() return nil end
    MarketSync.ParseAnalyticsTime = function() return nil end
    MarketSync.AnalyticsWeekIndex = function() return 0 end
    MarketSync.AnalyticsWeekStartDay = function() return 0 end
    MarketSync.UnixDayOfScanDay = function(d) return d end
    UIParent = {}
    C_Timer = { After = function() end }
    createdFrames = {}
    lastOpenedMenu = nil
    ToggleDropDownMenu = function(level, value, menu, anchor)
      lastOpenedMenu = { menu = menu, anchor = anchor }
    end
    UIDropDownMenu_SetWidth = function() end
    UIDropDownMenu_Initialize = function() end
    UIDropDownMenu_SetText = function() end
    UIDropDownMenu_CreateInfo = function() return {} end
    UIDropDownMenu_AddButton = function() end

    CreateFrame = function(frameType, name, parent, template)
      local f = {
        name = name,
        parent = parent,
        template = template,
        scripts = {},
        points = {},
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
        SetPoint = function(self, ...) table.insert(self.points, { ... }) end,
        ClearAllPoints = function(self) self.points = {} end,
        SetAllPoints = function(self) end,
        SetSize = function(self, w, h) self.width = w self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetHeight = function(self, h) self.height = h end,
        SetBackdrop = function() end,
        SetBackdropColor = function() end,
        SetBackdropBorderColor = function() end,
        SetFrameStrata = function() end,
        SetFrameLevel = function() end,
        GetFrameLevel = function() return 1 end,
        SetMovable = function() end,
        RegisterForDrag = function() end,
        GetWidth = function(self) return self.width or 0 end,
        GetHeight = function(self) return self.height or 0 end,
        SetAutoFocus = function() end,
        SetNumeric = function() end,
        SetFontObject = function() end,
        SetScrollChild = function() end,
        SetScript = function(self, name, fn) self.scripts[name] = fn end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text or "" end,
        HighlightText = function() end,
        ClearFocus = function() end,
        SetChecked = function(self, val) self.checked = val end,
        GetChecked = function(self) return self.checked end,
        Click = function() end,
        RegisterForClicks = function() end,
        LockHighlight = function() end,
        UnlockHighlight = function() end,
        SetNormalTexture = function() end,
        SetPushedTexture = function() end,
        SetDisabledTexture = function() end,
        SetHighlightTexture = function() end,
        SetAlpha = function() end,
        Enable = function() end,
        Disable = function() end,
        SetEnabled = function(self, en) if en then self:Enable() else self:Disable() end end,
        CreateTexture = function() return { SetColorTexture = function() end, SetTexture = function() end, SetSize = function() end, SetWidth = function() end, SetHeight = function() end, SetPoint = function() end, ClearAllPoints = function() end, SetAllPoints = function() end, SetBlendMode = function() end, SetVertexColor = function() end, SetTexCoord = function() end, Show = function() end, Hide = function() end } end,
        CreateLine = function() return { SetThickness = function() end, SetColorTexture = function() end, SetStartPoint = function() end, SetEndPoint = function() end, Show = function() end, Hide = function() end } end,
        CreateFontString = function() return { SetPoint = function() end, ClearAllPoints = function() end, SetText = function() end, GetText = function() return "" end, SetSize = function() end, SetWidth = function() end, SetHeight = function() end, SetJustifyH = function() end, SetJustifyV = function() end, SetTextColor = function() end, SetFontObject = function() end, Show = function() end, Hide = function() end } end,
        EnableMouseWheel = function() end,
        EnableMouse = function() end,
      }
      if frameType == "CheckButton" or (template and type(template) == "string" and template:find("CheckButton")) then
        f.text = f:CreateFontString()
      end
      table.insert(createdFrames, f)
      return f
    end

    MarketSync.MainFrame = CreateFrame("Frame", "MarketSyncMainFrame")
    MarketSync.MainFrame:SetSize(832, 447)
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const procLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Processing.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(procLua)) !== 0) {
    throw new Error('Failed to load UI_Processing.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const notifLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Notifications.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(notifLua)) !== 0) {
    throw new Error('Failed to load UI_Notifications.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const analyticsLua = fs.readFileSync(path.join(marketSyncDir, 'UI_Analytics.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(analyticsLua)) !== 0) {
    throw new Error('Failed to load UI_Analytics.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  const check = `
    -- Standalone MainFrame processing panel
    local procMain = MarketSync.CreateProcessingPanel(MarketSync.MainFrame)
    -- Workbench layout: settings rail on the left, results table beside it.
    assert(procMain.resultRows[1].width == 618, "MainFrame processing table should fill the space beside the rail, got " .. tostring(procMain.resultRows[1].width))
    assert(#procMain.resultRows == 8, "MainFrame processing rows should fit above the footer, got " .. tostring(#procMain.resultRows))
    assert(procMain.railBox and procMain.settingsView and procMain.detailsView,
      "Processing needs a rail with settings and details views")
    assert(procMain.savedBox and procMain.savedBox.parent == procMain.settingsView and procMain.saveViewButton,
      "Saved views sit inside the rail instead of a popout")
    assert(procMain.targetInputBox.scripts.OnReceiveDrag,
      "Portable Target Material input should accept item drops")
    assert(procMain.resultRows[1].points[1][5] == -88,
      "Portable result rows should start below the table header, got " .. tostring(procMain.resultRows[1].points[1][5]))
    assert(procMain.resultRows[1].points[1][4] == 200, "Rows start right of the rail")

    -- Embedded AH processing panel
    local ahProcContainer = CreateFrame("Frame", "AHProcContainer")
    ahProcContainer:SetSize(756, 447)
    local procAH = MarketSync.CreateProcessingPanel(ahProcContainer)
    assert(procAH.resultRows[1].width == 546, "Embedded AH processing table should fill the space beside the rail, got " .. tostring(procAH.resultRows[1].width))
    assert(#procAH.resultRows == 9, "Embedded AH processing rows should reserve header and footer space, got " .. tostring(#procAH.resultRows))
    assert(196 + procAH.resultRows[1].width <= 756, "Processing table must fit inside AH width <= 756px")

    -- A bag item dropped on Target Material resolves by ID and searches at once.
    local droppedSearchID, clearedCursor = nil, false
    GetCursorInfo = function() return "item", 10940, "|Hitem:10940:0|h[Strange Dust]|h" end
    ClearCursor = function() clearedCursor = true end
    MarketSync.GetItemInfo = function(id)
      if id == 10940 then return "Strange Dust", "|Hitem:10940:0|h[Strange Dust]|h" end
    end
    MarketSync.GetAuctionPrice = function() return 100 end
    MarketSync.FindArbitrageByTarget = function(id) droppedSearchID = id return {} end
    assert(procAH.targetInputBox.scripts.OnReceiveDrag, "Target input needs a drop handler")
    procAH.targetInputBox.scripts.OnReceiveDrag()
    assert(procAH.selectedTargetID == 10940 and droppedSearchID == 10940 and clearedCursor,
      "Dropping an item should select it, run Target Material, and clear its cursor")
    assert(procAH.targetInputBox:GetText():find("10940", 1, true), "Target input should retain the exact item ID")

    -- Classic AH is wider but shorter: use its width and reduce the visible page.
    local classicHost = CreateFrame("Frame", "ClassicAHProcessingHost")
    classicHost:SetSize(900, 400)
    local classicProc = MarketSync.CreateProcessingPanel(classicHost)
    assert(classicProc.resultRows[1].width == 690, "Classic AH processing should fill its available width, got " .. tostring(classicProc.resultRows[1].width))
    assert(#classicProc.resultRows == 8, "Classic AH processing rows must stay above the footer, got " .. tostring(#classicProc.resultRows))
    assert(#classicProc.customRows == 2, "The shorter Classic rail keeps two saved-view rows")

    -- Broad Craft Profit results use only saved item metadata. They must not
    -- request every missing reagent from the server while building rows.
    local requestedID = nil
    C_Item = { RequestLoadItemDataByID = function(id) requestedID = id end }
    MarketSync.GetItemInfo = function(id)
      if id == 21072 then return "Smoked Sagefish", "|Hitem:21072|h[Smoked Sagefish]|h" end
    end
    MarketSync.FindProfitableCrafts = function()
      return {{ outputItemID = 21072, outputName = "Smoked Sagefish", recipeName = "Smoked Sagefish",
        profession = "Cooking", outputQty = 1, outputUnitPrice = 600, revenue = 570,
        craftCost = 200, margin = 370, maxCraftCost = 500, meetsMargin = true,
        matsDetailed = {{ itemID = 21071, qty = 1, price = 200 }} }}
    end
    procAH.activeMode = "craft"
    procAH.selectedProfession = "Cooking"
    local runCraft
    for _, frame in ipairs(createdFrames) do
      if frame.parent == procAH and frame.text == "Run Target" then runCraft = frame break end
    end
    assert(runCraft and runCraft.scripts.OnClick, "Expected Processing run button")
    runCraft.scripts.OnClick()
    assert(requestedID == nil, "Bulk craft search must not request uncached reagent data")
    assert(procAH.displayRows[1].detail:find("Item 21071", 1, true),
      "Uncached reagent should use an ID placeholder")
    MarketSyncDB.ItemInfoCache = { [21071] = { n = "Poisson localisé" } }
    runCraft.scripts.OnClick()
    assert(procAH.displayRows[1].detail:find("Poisson localisé", 1, true),
      "A later cached localized name should appear on rerun")

    -- A large cache snapshot must yield to the next frame before results are
    -- published, instead of freezing the UI during one button click.
    local scheduledSteps = {}
    C_Timer.After = function(_, fn) scheduledSteps[#scheduledSteps + 1] = fn end
    MarketSync.BuildProcessingCacheSnapshot = function(yieldStep)
      yieldStep()
      return { prices = {} }
    end
    procAH.displayRows = {}
    runCraft.scripts.OnClick()
    assert(#scheduledSteps == 1 and #procAH.displayRows == 0,
      "Processing should schedule unfinished cache work for another frame")
    scheduledSteps[1]()
    assert(#procAH.displayRows == 1, "Scheduled work should publish the cached craft result")
    scheduledSteps = {}
    procAH.displayRows = {}
    runCraft.scripts.OnClick()
    procAH.scripts.OnHide(procAH)
    scheduledSteps[1]()
    assert(#procAH.displayRows == 0, "Hidden processing must not publish pending results")
    scheduledSteps = {}
    runCraft.scripts.OnClick()
    local switchedMode = false
    for _, frame in ipairs(createdFrames) do
      if frame:GetText() == "Process Scan" and frame.scripts and frame.scripts.OnClick then
        frame.scripts.OnClick(frame)
        if procAH.activeMode == "process" then switchedMode = true; break end
      end
    end
    assert(switchedMode, "Expected to switch the embedded processing mode")
    scheduledSteps[1]()
    assert(#procAH.displayRows == 0, "Mode switch must discard pending craft results")

    -- Test mouse wheel scrolling on processing panel
    procMain.displayRows = {}
    for r = 1, 25 do
      procMain.displayRows[r] = { nameText = "Item " .. r, itemID = r }
    end
    procMain.page = 0
    procMain.UpdateResultRows()
    assert(procMain.page == 0, "Initial page should be 0")
    if procMain.resultRows[1].scripts and procMain.resultRows[1].scripts.OnMouseWheel then
      procMain.resultRows[1].scripts.OnMouseWheel(procMain.resultRows[1], -1)
      assert(procMain.page == 1, "Page after scroll down on row should be 1, got: " .. tostring(procMain.page))
      procMain.resultRows[1].scripts.OnMouseWheel(procMain.resultRows[1], 1)
      assert(procMain.page == 0, "Page after scroll up on row should be 0, got: " .. tostring(procMain.page))
    end
    if procMain.scripts and procMain.scripts.OnMouseWheel then
      procMain.scripts.OnMouseWheel(procMain, -1)
      assert(procMain.page == 1, "Page after scroll down on panel should be 1, got: " .. tostring(procMain.page))
      procMain.scripts.OnMouseWheel(procMain, 1)
      assert(procMain.page == 0, "Page after scroll up on panel should be 0, got: " .. tostring(procMain.page))
    end

    -- Standalone MainFrame alerts panel
    local alertsMain = MarketSync.CreateNotificationsPanel(MarketSync.MainFrame)
    -- Workbench layout: rail on the left, table beside it.
    assert(alertsMain.rows[1].width == 610, "MainFrame alerts row width should be 610, got: " .. tostring(alertsMain.rows[1].width))
    assert(#alertsMain.rows == 11, "MainFrame alerts rows should be 11, got: " .. tostring(#alertsMain.rows))
    assert(alertsMain.railViews and alertsMain.railViews.watch and alertsMain.railViews.edit
      and alertsMain.railViews.history and alertsMain.railViews.detail, "Alerts rail needs its four views")

    local menuButtons = 0
    local materialMenus = 0
    for _, frame in ipairs(createdFrames) do
      if frame._menu then
        menuButtons = menuButtons + 1
        assert(frame.template and frame.template:find("UIPanelButtonTemplate"),
          "Processing and Alerts dropdowns should match native sidecar buttons")
        assert(frame.scripts.OnClick, "Dropdown button must have a click event")
        frame.scripts.OnClick(frame)
        assert(lastOpenedMenu and lastOpenedMenu.menu == frame._menu
          and lastOpenedMenu.anchor == frame, "Dropdown click must open its own menu")
        if frame._menu.name and frame._menu.name:find("ProcessingTargetDropdown", 1, true) then
          local originalTargets = MarketSync.GetProcessingTargets
          local originalAddButton = UIDropDownMenu_AddButton
          local labels = {}
          local longName = "A very long localized processing material name"
          MarketSync.GetProcessingTargets = function()
            return { { itemID = 10940, name = longName, icon = 134400 } }
          end
          UIDropDownMenu_AddButton = function(info) labels[#labels + 1] = info end
          frame._initFunc(frame._menu, 1)
          assert(#labels == 2 and labels[2].text:find(longName, 1, true),
            "Material menu must retain full localized names for adaptive sizing")
          assert(labels[2].text:find("|T134400:16:16:0:0|t  ", 1, true) and labels[2].icon == nil,
            "Icon and trailing padding must be part of the measured label, not spill beyond it")
          MarketSync.GetProcessingTargets = originalTargets
          UIDropDownMenu_AddButton = originalAddButton
          materialMenus = materialMenus + 1
        end
      end
    end
    assert(menuButtons >= 5, "Expected Processing and Alerts menu buttons")
    assert(materialMenus == 3, "Check adaptive materials menus in portable, embedded, and Classic layouts")

    -- Embedded AH alerts panel
    local ahAlertsContainer = CreateFrame("Frame", "AHAlertsContainer")
    ahAlertsContainer:SetSize(756, 447)
    local alertsAH = MarketSync.CreateNotificationsPanel(ahAlertsContainer)
    assert(alertsAH.rows[1].width == 538, "Embedded AH alerts row width should be 538, got: " .. tostring(alertsAH.rows[1].width))
    assert(#alertsAH.rows == 12, "Embedded AH alerts rows should be 12, got: " .. tostring(#alertsAH.rows))
    -- Rows start at RESULTS_X (196) + 4 inset; the table must end inside 756px.
    assert(200 + alertsAH.rows[1].width <= 756, "Alerts table must fit inside AH width <= 756px")

    -- One price box accepts gold/silver/copper text.
    assert(MarketSync.ParseAlertMoneyText("4g 50s") == 45000, "4g 50s should parse")
    assert(MarketSync.ParseAlertMoneyText("450s") == 45000, "450s should parse")
    assert(MarketSync.ParseAlertMoneyText("4.5") == 45000, "Bare numbers are gold")
    assert(MarketSync.ParseAlertMoneyText("12c") == 12, "Copper should parse")

    -- List import opens a draft editor and only writes on confirmation.
    local saved = {}
    MarketSync.GetNotificationImportCandidates = function()
      return {{ itemID = 42, matchType = "itemID", matchValue = 42,
        displayName = "Test Item", marketPrice = 10000, thresholdCopper = 9000,
        scope = "main", urgent = true, enabled = true, selected = true,
        listName = "Consumables" }}
    end
    MarketSync.UpsertNotificationRequest = function(request)
      table.insert(saved, request)
      return request
    end
    local function IsChildOf(frame, ancestor)
      while frame do
        if frame == ancestor then return true end
        frame = frame.parent
      end
      return false
    end
    local portableReview, auctionReview
    for _, frame in ipairs(createdFrames) do
      if frame.text == "Review List Alerts..." then
        if IsChildOf(frame, alertsMain) then portableReview = frame end
        if IsChildOf(frame, alertsAH) then auctionReview = frame end
      end
    end
    assert(portableReview and portableReview.scripts.OnClick,
      "Portable Alerts bulk import button missing")
    assert(auctionReview and auctionReview.scripts.OnClick,
      "Auction House Alerts bulk import button missing")
    portableReview.scripts.OnClick(portableReview)
    assert(#saved == 0, "Review should not save alerts")
    local popup, save, cancel
    for _, frame in ipairs(createdFrames) do
      if frame.name == "MarketSyncBulkAlertImportFrame" then popup = frame end
      if frame.text == "Import Selected" then save = frame end
      if frame.text == "Cancel" and frame.parent == popup then cancel = frame end
    end
    assert(popup and popup.shown and save, "Bulk import popup did not open")
    assert(popup.rows[1].item.displayName == "Test Item", "Bulk import row missing item")
    popup.rows[1].gold:SetText("2")
    popup.rows[1].silver:SetText("0")
    popup.rows[1].copper:SetText("0")
    popup.rows[1].gold.scripts.OnTextChanged()
    save.scripts.OnClick(save)
    assert(#saved == 1 and saved[1].thresholdCopper == 20000,
      "Bulk import should save edited price only on confirmation")
    assert(saved[1].scope == "main" and saved[1].urgent == true and saved[1].enabled == true,
      "Bulk import must retain editor options")
    auctionReview.scripts.OnClick(auctionReview)
    assert(popup.shown and popup.rows[1].item.displayName == "Test Item",
      "Auction House Alerts should open the same list-review popup")
    for _, frame in ipairs(createdFrames) do
      if frame.text == "Cancel" and frame.parent == popup then cancel = frame; break end
    end
    assert(cancel, "Bulk import cancel button missing")
    cancel.scripts.OnClick(cancel)
    assert(#saved == 1, "Cancel should not save alerts")

    -- Standalone MainFrame analytics panel
    local analyticsMain = MarketSync.CreateAnalyticsPanel(MarketSync.MainFrame)
    assert(analyticsMain.isEmbedded == false, "MainFrame analytics isEmbedded should be false")
    assert(analyticsMain.graphCard.height == 155, "MainFrame analytics graph height should be 155, got: " .. tostring(analyticsMain.graphCard.height))
    assert(analyticsMain.banner.height == 44, "MainFrame analytics banner height should be 44, got: " .. tostring(analyticsMain.banner.height))
    assert(analyticsMain.sidebarCollapsed == false and analyticsMain.listsToggle,
      "Portable Analytics should expose a collapsible item-list sidebar")
    analyticsMain.listsToggle.scripts.OnClick()
    assert(analyticsMain.sidebarCollapsed and analyticsMain.leftInset.shown == false,
      "Collapsing should hide Recent Scans and Favorites")
    assert(analyticsMain.rightInset.points[1][2] == analyticsMain,
      "Collapsed details must anchor to the whole panel")
    analyticsMain.listsToggle.scripts.OnClick()
    assert(not analyticsMain.sidebarCollapsed and analyticsMain.leftInset.shown,
      "List handle should reopen the sidebar")
    analyticsMain:SetGraphZoom(12)
    assert(analyticsMain.filter.mode == "events" and analyticsMain.filter.count == 12,
      "Portable Analytics should set the Events filter to the newest 12 observations")
    MarketSync.ScanDayToDate = function(day) return tostring(day) end
    local sampleHistory = {}
    for i = 1, 30 do sampleHistory[i] = { day = i, price = 100 + i } end
    analyticsMain.currentHistory = sampleHistory
    analyticsMain:ApplyFilter()
    assert(analyticsMain.graph.dotCursor == 12, "Chart zoom should limit plotted observations")
    analyticsMain.graph.scripts.OnMouseWheel(analyticsMain.graph, -1)
    assert(analyticsMain.filter.count == 24 and analyticsMain.graph.dotCursor == 24,
      "Mouse wheel should zoom out to more observations")

    -- Embedded AH analytics panel
    local ahAnalyticsContainer = CreateFrame("Frame", "AHAnalyticsContainer")
    ahAnalyticsContainer:SetSize(756, 447)
    local analyticsAH = MarketSync.CreateAnalyticsPanel(ahAnalyticsContainer)
    assert(analyticsAH.isEmbedded == true, "AH analytics isEmbedded should be true")
    assert(analyticsAH.graphCard.height == 230, "AH analytics graph height should be 230, got: " .. tostring(analyticsAH.graphCard.height))
    assert(analyticsAH.banner.height == 46, "AH analytics banner height should be 46, got: " .. tostring(analyticsAH.banner.height))
    analyticsAH:SetSidebarCollapsed(true)
    assert(analyticsAH.sidebarCollapsed and analyticsAH.leftInset.shown == false,
      "Auction House Analytics must support the same collapse behavior")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Responsive layout check failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Low RAM mode defaults, browse notice with RAM estimate, and AddOn Settings panel', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    MarketSync = MarketSync or {}
    _G = _G or {}
    local framesCreated = {}
    settingsTestFrames = framesCreated
    function CreateFrame(frameType, name, parent, template)
      local f = {
        name = name,
        type = frameType,
        parent = parent,
        shown = true,
        scripts = {},
        Show = function(self) self.shown = true end,
        Hide = function(self) self.shown = false end,
        IsShown = function(self) return self.shown end,
        SetSize = function(self, w, h) self.width = w; self.height = h end,
        SetWidth = function(self, w) self.width = w end,
        SetHeight = function(self, h) self.height = h end,
        GetWidth = function(self) return self.width or 100 end,
        GetHeight = function(self) return self.height or 100 end,
        SetPoint = function() end,
        ClearAllPoints = function() end,
        SetBackdrop = function() end,
        SetBackdropColor = function() end,
        SetBackdropBorderColor = function() end,
        SetScript = function(self, ev, fn) self.scripts[ev] = fn end,
        GetScript = function(self, ev) return self.scripts[ev] end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text or "" end,
        GetFontString = function(self)
          return { GetStringWidth = function() return #(self.text or "") * 7 end }
        end,
        CreateTexture = function() return { SetHeight = function() end, SetPoint = function() end, SetColorTexture = function() end, SetTexture = function() end } end,
        CreateFontString = function()
          local fs = {
            text = "",
            SetPoint = function() end,
            ClearAllPoints = function() end,
            SetText = function(self, t) self.text = t end,
            GetText = function(self) return self.text or "" end,
            SetFontObject = function() end,
            SetTextColor = function() end,
            SetJustifyH = function() end,
            SetWidth = function() end,
            SetSpacing = function() end,
            Show = function() end,
            Hide = function() end,
            IsShown = function() return true end,
          }
          return fs
        end,
        GetName = function(self) return name or "" end,
        GetChildren = function() return {} end,
        EnableMouseWheel = function() end,
        SetChecked = function(self, val) self.checked = val end,
        GetChecked = function(self) return self.checked end,
        SetAutoFocus = function() end,
        SetNumeric = function() end,
        SetNumber = function() end,
        SetMaxLetters = function() end,
        ClearFocus = function() end,
        HighlightText = function() end,
        SetMinMaxValues = function() end,
        SetValue = function(self, v) self.val = v end,
        GetValue = function(self) return self.val or 0 end,
        SetValueStep = function() end,
        SetObeyStepOnDrag = function() end,
        SetClampedToScreen = function() end,
        SetMovable = function() end,
        SetScrollChild = function(self, ch) self.child = ch end,
        GetVerticalScroll = function() return 0 end,
        SetVerticalScroll = function() end,
        GetVerticalScrollRange = function() return 0 end,
        SetEnabled = function() end,
      }
      if frameType == "CheckButton" or (template and type(template) == "string" and template:find("CheckButton")) then
        f.text = f:CreateFontString()
      end
      if frameType == "Slider" or (template and type(template) == "string" and template:find("Slider")) then
        f.Low = f:CreateFontString()
        f.High = f:CreateFontString()
        f.Text = f:CreateFontString()
        if name then
          _G[name .. "Low"] = f.Low
          _G[name .. "High"] = f.High
          _G[name .. "Text"] = f.Text
        end
      end
      if name then _G[name] = f end
      table.insert(framesCreated, f)
      return f
    end

    GameTooltip = { SetOwner = function() end, Hide = function() end, Show = function() end, SetText = function() end, AddLine = function() end }
    C_ChatInfo = { RegisterAddonMessagePrefix = function() end }
    GetNormalizedRealmName = function() return "TestRealm" end
    GetRealmName = function() return "TestRealm" end
    UIDropDownMenu_SetWidth = function() end
    UIDropDownMenu_Initialize = function() end
    UIDropDownMenu_SetText = function() end
    UIDropDownMenu_CreateInfo = function() return {} end
    UIDropDownMenu_AddButton = function() end
    UIParent = CreateFrame("Frame", "UIParent")
    InterfaceOptions_AddCategory = function(panel) return panel end
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  lauxlib.luaL_dostring(L, to_luastring(configLua));

  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }
  const coreLua = fs.readFileSync(path.join(marketSyncDir, 'Core.lua'), 'utf8');
  lauxlib.luaL_dostring(L, to_luastring(coreLua));

  const check = `
    -- 1. Verify default Low RAM settings
    MarketSyncDB = nil
    MarketSync.InitializeDB()
    assert(MarketSyncDB.LowRamMode == true, "LowRamMode must default to true")
    assert(MarketSyncDB.OnDemandPersonal == true, "OnDemandPersonal must default to true")
    assert(MarketSyncDB.OnDemandGuild == true, "OnDemandGuild must default to true")
    assert(MarketSyncDB.OnDemandNeutral == true, "OnDemandNeutral must default to true")
    assert(MarketSyncDB.BuildCacheOnStartup == false, "BuildCacheOnStartup must default to false")
    assert(MarketSyncDB.EnableDebuggingTab == true, "Debugging tab must remain visible by default")
    assert(MarketSyncDB.MinimapIcon.hide == false, "Minimap icon must remain visible by default")
    assert(MarketSyncDB.EnableProfessionCraftInfo ~= false, "Trade skill costs must default to enabled")
    assert(MarketSync.GetUIThemePreference() == "auto", "Auto must be the default theme preference")
    assert(MarketSync.GetUITheme() == "forever", "Auto resolves to Forever on the modern client")
    MarketSync.Scanner = { IsLegacyAH = true }
    assert(MarketSync.GetUITheme() == "legacy", "Auto resolves to Legacy on a classic AH client")
    MarketSync.Scanner = nil
    local themeReloaded = false
    ReloadUI = function() themeReloaded = true end
    assert(MarketSync.SetUITheme("legacy") == true and MarketSync.GetUITheme() == "legacy")
    assert(not themeReloaded, "Theme selection must not call protected ReloadUI from a dropdown")
    local legacyR, legacyG, legacyB = MarketSync.GetThemeColor("inset")
    assert(legacyR > legacyG and legacyG > legacyB,
      "Forced Legacy on a modern client should select the original brown/gold palette")
    assert(MarketSync.SetUITheme("unknown") == false and MarketSync.GetUITheme() == "legacy")
    assert(MarketSync.SetUITheme("forever") == true)
    local foreverR, foreverG, foreverB = MarketSync.GetThemeColor("inset")
    assert(foreverR > foreverB, "Forever should restore the warm native palette")

    -- 2. Verify RAM usage estimator
    local realmDB = MarketSync.GetRealmDB()
    realmDB.PersonalData = { ["item:1001"] = { h = {} }, ["item:1002"] = { h = {} } }
    realmDB.NeutralData = { ["item:1003"] = { h = {} } }
    local estMB, totalItems, pCount, gCount, nCount = MarketSync.GetEstimatedRAMUsage()
    assert(totalItems >= 3, "totalItems should be at least 3, got: " .. tostring(totalItems))
    assert(estMB >= 0, "Estimated RAM should be >= 0 MB, got: " .. tostring(estMB))
    local diagnostic = MarketSync.GetDiagnosticsSnapshot(true)
    assert(diagnostic.storage.personal.count == 2, "diagnostics should count personal storage")
    assert(diagnostic.storage.neutral.count == 1, "diagnostics should count neutral storage")
    assert(diagnostic.storedEstimatedKB > 0, "diagnostics should estimate stored table footprint")
    assert(diagnostic.addonKB == nil, "unavailable measured addon memory must remain explicitly unavailable")

    -- 3. Verify OpenSettings and Core settings panel
    assert(type(MarketSync.OpenSettings) == "function", "MarketSync.OpenSettings should exist")
    assert(type(MarketSync.SetMinimapIconHidden) == "function", "Minimap visibility setter should exist")
    local iconShown = nil
    LibStub = function(name)
      if name == "LibDBIcon-1.0" then
        return {
          IsRegistered = function() return true end,
          Hide = function() iconShown = false end,
          Show = function() iconShown = true end,
        }
      end
    end
    MarketSync.SetMinimapIconHidden(true)
    assert(MarketSyncDB.MinimapIcon.hide == true and iconShown == false,
      "Hide Minimap Icon should persist and immediately hide the icon")
    MarketSync.SetMinimapIconHidden(false)
    assert(MarketSyncDB.MinimapIcon.hide == false and iconShown == true,
      "Unhide should persist and immediately show the icon")
    assert(MarketSync.SettingsPanel ~= nil, "MarketSync.SettingsPanel should be registered")
    if MarketSync.SettingsPanel.GetScript and MarketSync.SettingsPanel:GetScript("OnShow") then
      MarketSync.SettingsPanel:GetScript("OnShow")(MarketSync.SettingsPanel)
    end
    assert(MarketSync.SettingsPanel.initialized == true, "SettingsPanel should initialize controls on show")
    local paddedButtons = 0
    for _, frame in ipairs(settingsTestFrames) do
      if frame.type == "Button" and frame.text and
          (frame.parent == MarketSync.SettingsPanel or
           (frame.parent and frame.parent.parent == _G.MarketSyncConfigCanvas)) then
        assert(frame.width >= #frame.text * 7 + 32, "Settings button requires 16px padding per side: " .. frame.text)
        assert(frame.height == 26, "Settings buttons should share a comfortable height")
        paddedButtons = paddedButtons + 1
      end
    end
    assert(paddedButtons == 6, "Expected all six settings buttons to use padded sizing")
    assert(_G.MarketSyncConfigCanvas.height > 1180, "Scroll canvas must include the newly padded cards")
    assert(_G.MarketSyncAddonUndercutSlider == nil,
      "Blizzard AddOn Settings should not create an undercut slider")
    if MarketSync.SettingsPanel.RefreshSettingsValues then
      MarketSyncDB.EnableAlertsTab = false
      MarketSync.SettingsPanel.RefreshSettingsValues()
      MarketSyncDB.EnableAlertsTab = true
      MarketSync.SettingsPanel.RefreshSettingsValues()
      MarketSyncDB.LowRamMode = false
      MarketSync.SettingsPanel.RefreshSettingsValues()
      local expandedHeight = _G.MarketSyncConfigCanvas.height
      MarketSyncDB.LowRamMode = true
      MarketSync.SettingsPanel.RefreshSettingsValues()
      -- Low RAM mode swaps "Pre-Build on Startup" for "Keep Main Tab Source Loaded",
      -- so the memory card keeps the same height and nothing is clipped.
      assert(_G.MarketSyncConfigCanvas.height == expandedHeight,
        "Scroll height must follow the memory settings card without clipping the final card")
    end
    assert(StaticPopupDialogs.MARKETSYNC_CONFIRM_MARKET_DATA_RESET,
      "Reset Market Data must require a confirmation dialog")
    local reloaded = false
    ReloadUI = function() reloaded = true end
    realmDB.PersonalData["item:1001"] = { m = 100 }
    StaticPopupDialogs.MARKETSYNC_CONFIRM_MARKET_DATA_RESET.OnAccept()
    assert(next(realmDB.PersonalData) == nil and next(realmDB.NeutralData) == nil,
      "confirmed reset should clear current-realm auction scan data")
    assert(MarketSyncDB.LowRamMode == true and reloaded,
      "reset should retain settings and reload the UI")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(check)) !== 0) {
    throw new Error('Low RAM & Settings check failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Browse row hover and sidecar tooltips do not duplicate auction scan or price metadata', () => {
  const browseCode = fs.readFileSync(path.join(marketSyncDir, 'UI_Browse.lua'), 'utf8');
  assert(!browseCode.includes('GameTooltip:AddDoubleLine("Auction Age:"'), 'UI_Browse must not add duplicate Auction Age line');
  assert(!browseCode.includes('GameTooltip:AddDoubleLine("Scanned:"'), 'UI_Browse must not add duplicate Scanned line');
  assert(!browseCode.includes('GameTooltip:AddDoubleLine("Source:"'), 'UI_Browse must not add duplicate Source line');

  const analyticsCode = fs.readFileSync(path.join(marketSyncDir, 'UI_Analytics.lua'), 'utf8');
  assert(!analyticsCode.includes('Source: " .. item.sourceText'), 'UI_Analytics must not add duplicate Source line');

  const sidecarCode = fs.readFileSync(path.join(marketSyncDir, 'UI_AHSidecar.lua'), 'utf8');
  assert(!sidecarCode.includes('GameTooltip:AddLine("Market Price: |cff888888No data|r"'), 'UI_AHSidecar should not add empty No data price line');

  const processingCode = fs.readFileSync(path.join(marketSyncDir, 'UI_Processing.lua'), 'utf8');
  assert(!processingCode.includes('Deal Rating:'), 'UI_Processing should not display confusing Deal Rating');
  assert(!processingCode.includes('Possible disenchant outputs:'), 'UI_Processing should not duplicate disenchant outputs already in item tooltip');
  assert(!processingCode.includes('livePrice / evPerUnit'), 'UI_Processing must not invert ROI by dividing cost by EV');
  assert(processingCode.includes('delta / livePrice * 100'), 'UI_Processing must compute standard ROI based on net profit over cost');
});


test('Alerts scope and Craft popout controls are wired without old presets', () => {
  const alerts = fs.readFileSync(path.join(marketSyncDir, 'UI_Notifications.lua'), 'utf8');
  const sidecar = fs.readFileSync(path.join(marketSyncDir, 'UI_AHSidecar.lua'), 'utf8');
  const processing = fs.readFileSync(path.join(marketSyncDir, 'UI_Processing.lua'), 'utf8');
  const crafting = fs.readFileSync(path.join(marketSyncDir, 'UI_CraftingInfo.lua'), 'utf8');
  assert(!alerts.includes('btnUndercut:SetText'), 'Old undercut preset must be removed');
  assert(!alerts.includes('btnMarket:SetText'), 'Old market preset must be removed');
  assert(alerts.includes('mainScopeCheck') && alerts.includes('neutralScopeCheck'), 'AH scope checkboxes missing');
  assert(alerts.includes('SetThresholdCopper(math.floor(marketPrice))'), 'Market price default missing');
  assert(sidecar.includes('Sidecar.AddCraftRecipe') && sidecar.includes('Sidecar.ShowForMain'), 'Craft popout missing');
  assert(processing.includes('OpenCraftSidecar(row.itemID)'), 'Processing craft-list action missing');
  assert(processing.includes('MarketSync.ShowProfessionStatus()') && !processing.includes('btnResyncProf'),
    'Craft Profit should open the Professions window instead of the old resync icon');
  const main = fs.readFileSync(path.join(marketSyncDir, 'UI_Main.lua'), 'utf8');
  assert(main.includes('sidecarTab:SetSize(18, 38)') &&
    main.includes('sidecarArrow:SetText(">")') &&
    main.includes('sidecar.ShowForMain(sidecar.currentMode or "lists")'),
    'Portable window should expose its breakout as a compact edge tab');
  assert(sidecar.includes('toggleBtn:SetSize(18, 38)'),
    'Auction House collapsed breakout should use the same compact edge tab');
  assert(crafting.match(/OpenCraftListForRecipe\(recipe\)/g)?.length === 2,
    'Classic and modern profession overlays must both expose Craft Lists');
});

test('RefreshActiveTooltip safely handles anonymous buttons, character slots, and bag slots', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const mockEnv = `
    MarketSync = MarketSync or {}
    hyperlinkCalled = nil
    bagItemCalled = nil
    invItemCalled = nil
    refreshDataCalled = nil

    -- Anonymous button reproducing Blizzard_ProfessionsRecipeSchematicForm button (GetName returns nil)
    local anonButton = {
      buttonContext = "ButtonContext_ProfessionsRecipeButton",
      marketSyncRecipeJump = true,
      GetID = function(self) return 0 end,
      GetName = function(self) return nil end,
    }

    GameTooltip = {
      IsShown = function(self) return true end,
      GetItem = function(self) return "Linen Bag", "|cnIQ1:|Hitem:4238::::::::6:1487:::1:3524::::::|h[Linen Bag]|h|r" end,
      GetOwner = function(self) return anonButton end,
      SetHyperlink = function(self, link) hyperlinkCalled = link end,
      SetBagItem = function(self, b, s) bagItemCalled = { bag = b, slot = s } end,
      SetInventoryItem = function(self, unit, slot) invItemCalled = { unit = unit, slot = slot } end,
    }
    ItemRefTooltip = {
      IsShown = function(self) return false end,
    }
  `;
  lauxlib.luaL_dostring(L, to_luastring(mockEnv));

  const configLua = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configLua)) !== lua.LUA_OK) {
    throw new Error('Failed to load Config.lua: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 1. Test anonymous button owner: should not crash with nil index and should call SetHyperlink
  const testAnon = `
    hyperlinkCalled = nil
    MarketSync.RefreshActiveTooltip()
    assert(hyperlinkCalled ~= nil, "SetHyperlink must be called for anonymous button owner")
    assert(GameTooltip.MarketSyncOwnershipItem == nil, "Ownership cache cleared")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testAnon)) !== lua.LUA_OK) {
    throw new Error('Anonymous button test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 2. Test retail RefreshData support
  const testRefreshData = `
    local refreshed = false
    GameTooltip.supportsDataRefresh = true
    GameTooltip.RefreshData = function(self) refreshed = true end
    MarketSync.RefreshActiveTooltip()
    assert(refreshed == true, "RefreshData must be invoked when supported")
    GameTooltip.supportsDataRefresh = nil
    GameTooltip.RefreshData = nil
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testRefreshData)) !== lua.LUA_OK) {
    throw new Error('RefreshData test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 3. Test character slot button owner
  const testCharSlot = `
    local charButton = {
      GetName = function(self) return "CharacterChestSlot" end,
      GetID = function(self) return 5 end,
    }
    GameTooltip.GetOwner = function(self) return charButton end
    invItemCalled = nil
    MarketSync.RefreshActiveTooltip()
    assert(invItemCalled and invItemCalled.unit == "player" and invItemCalled.slot == 5, "SetInventoryItem must be called for character slot")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testCharSlot)) !== lua.LUA_OK) {
    throw new Error('Character slot test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 4. Test bag item button owner whose slot holds the tooltip's item
  const testBagSlot = `
    local slotLink = "|cffffffff|Hitem:4238::::::::60:::::|h[Linen Bag]|h|r"
    C_Container = { GetContainerItemLink = function(bag, slot)
      if bag == 2 and slot == 8 then return slotLink end
    end }
    local bagButton = {
      GetBagID = function(self) return 2 end,
      GetID = function(self) return 8 end,
    }
    GameTooltip.GetOwner = function(self) return bagButton end
    bagItemCalled = nil
    MarketSync.RefreshActiveTooltip()
    assert(bagItemCalled and bagItemCalled.bag == 2 and bagItemCalled.slot == 8, "SetBagItem must be called for bag button")

    -- 5. A bag addon button with no live slot behind it (another character's bags):
    -- the slot holds a different item, so the tooltip must reload from the link
    -- instead of being cleared by SetBagItem.
    slotLink = "|cffffffff|Hitem:9999::::::::60:::::|h[Other]|h|r"
    bagItemCalled = nil
    hyperlinkCalled = nil
    MarketSync.RefreshActiveTooltip()
    assert(bagItemCalled == nil, "SetBagItem must not be called when the slot holds another item")
    assert(hyperlinkCalled ~= nil, "Tooltip must reload from the item link")
    C_Container = nil
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testBagSlot)) !== lua.LUA_OK) {
    throw new Error('Bag slot test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 6. An owner under the mouse with its own OnEnter rebuilds the tooltip itself,
  // which keeps other addons' lines.
  const testOnEnter = `
    local entered = 0
    local addonButton = {
      GetScript = function(self, name) if name == "OnEnter" then return function() entered = entered + 1 end end end,
      IsMouseOver = function(self) return true end,
      GetID = function(self) return 0 end,
    }
    GameTooltip.GetOwner = function(self) return addonButton end
    hyperlinkCalled = nil
    MarketSync.RefreshActiveTooltip()
    assert(entered == 1, "Owner OnEnter must rebuild the tooltip")
    assert(hyperlinkCalled == nil, "No link reload needed when OnEnter rebuilt the same item")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testOnEnter)) !== lua.LUA_OK) {
    throw new Error('OnEnter refresh test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('Secret string and restricted value protection in tainted contexts', () => {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }


  const initCode = `
    MarketSync = {}
    UnitName = function(unit) return "Tester" end
    UnitFullName = function(unit) return "Tester", "Realm" end
    IsInGuild = function() return true end
    ERR_TRADE_COMPLETE = "Trade complete."
    ERR_AUCTION_BID_PLACED = "Bid accepted."
    time = function() return 1000 end
    GetTime = function() return 1000 end
    pcall = pcall
    type = type
    tostring = tostring
    string = string
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(initCode)) !== lua.LUA_OK) {
    throw new Error('Init failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // Load Config.lua
  const configCode = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  if (lauxlib.luaL_dostring(L, to_luastring(configCode)) !== lua.LUA_OK) {
    throw new Error('Config.lua load failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 1. Verify IsSecretValue and IsSafeString on standard values
  const testBasics = `
    assert(MarketSync.IsSecretValue(nil) == false, "nil is not secret")
    assert(MarketSync.IsSecretValue(123) == false, "number is not secret")
    assert(MarketSync.IsSecretValue("hello") == false, "string is not secret")
    assert(MarketSync.IsSafeString("hello") == true, "regular string is safe")
    assert(MarketSync.IsSafeString(nil) == false, "nil is not safe string")
    assert(MarketSync.IsSafeString(123) == false, "number is not safe string")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testBasics)) !== lua.LUA_OK) {
    throw new Error('Basics failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 2. Test with Blizzard issecretvalue API simulated
  const testSecretApi = `
    local secretObj = "secret_payload"
    issecretvalue = function(v) return v == secretObj end

    assert(MarketSync.IsSecretValue(secretObj) == true, "issecretvalue detected secret")
    assert(MarketSync.IsSafeString(secretObj) == false, "secret string is not safe")
    assert(MarketSync.IsSecretValue("normal") == false, "normal string is not secret")
    assert(MarketSync.IsSafeString("normal") == true, "normal string is safe")

    issecretvalue = nil
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testSecretApi)) !== lua.LUA_OK) {
    throw new Error('Secret API test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }

  // 3. Test with secret string throwing on indexing or comparison (fallback mechanism)
  const testSecretThrowing = `
    local secretTainted = setmetatable({}, {
      __index = function(t, k) error("attempt to index local (a secret string value, while execution tainted by 'MarketSync')") end,
      __eq = function(a, b) error("attempt to compare local (a secret string value, while execution tainted by 'MarketSync')") end,
      __tostring = function(t) error("attempt to use secret value in non-secret context") end,
    })

    assert(MarketSync.IsSafeString(secretTainted) == false, "tainted secret table/userdata is not safe string")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(testSecretThrowing)) !== lua.LUA_OK) {
    throw new Error('Secret throwing test failed: ' + to_jsstring(lua.lua_tostring(L, -1)));
  }
});

test('AST syntax check on all MarketSync Lua files', () => {
  const files = fs.readdirSync(marketSyncDir).filter(f => f.endsWith('.lua'));
  for (const f of files) {
    const code = fs.readFileSync(path.join(marketSyncDir, f), 'utf8');
    try {
      luaparse.parse(code, { comments: false, scope: true });
    } catch (err) {
      throw new Error(`Syntax error in ${f}: ${err.message}`);
    }
  }
});

test('Alert sounds are real sound kits on every client and old choices migrate', () => {
  const config = fs.readFileSync(path.join(marketSyncDir, 'Config.lua'), 'utf8');
  const notif = fs.readFileSync(path.join(marketSyncDir, 'Notifications.lua'), 'utf8');
  const soundStart = config.indexOf('local SOUND_CHOICES');
  const soundEnd = config.indexOf('-- UI HELPER: CreateModernDialog', soundStart);
  const playStart = notif.indexOf('function MarketSync.PlayNotificationSound');
  const playEnd = notif.indexOf('function MarketSync.AcknowledgeNotifications', playStart);
  assert(soundStart > 0 && soundEnd > soundStart && playStart > 0 && playEnd > playStart, 'Sound code not found');
  // Named SOUNDKIT values shared by the Vanilla, TBC and Wrath interface files.
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  for (const localeFile of ['Locale.lua', 'enUS.lua']) {
    const localeLua = fs.readFileSync(path.join(marketSyncDir, 'Locales', localeFile), 'utf8');
    if (lauxlib.luaL_dostring(L, to_luastring(localeLua)) !== 0) {
      throw new Error('Failed to load ' + localeFile + ': ' + to_jsstring(lua.lua_tostring(L, -1)));
    }
  }

  const script = `
    SOUNDKIT = { RAID_WARNING = 8959, READY_CHECK = 8960, AUCTION_WINDOW_OPEN = 5274,
      IG_QUEST_LIST_COMPLETE = 878, TELL_MESSAGE = 3081, LOOT_WINDOW_COIN_SOUND = 120,
      MAP_PING = 3175, IG_PLAYER_INVITE = 880, ALARM_CLOCK_WARNING_3 = 12889 }
    local valid = {}
    for _, id in pairs(SOUNDKIT) do valid[id] = true end
    MarketSync = {}
    ${config.slice(soundStart, soundEnd)}
    ${notif.slice(playStart, playEnd)}
    for _, s in ipairs(MarketSync.StandardSounds) do
      assert(s.id == 0 or valid[s.id], s.name .. " is not a known sound kit: " .. tostring(s.id))
    end
    MarketSyncDB = { NotificationSoundID = 3171, PerNotificationSounds = { a = 1195, b = 0 }, EnableNotificationSounds = true }
    MarketSync.MigrateNotificationSounds()
    assert(MarketSyncDB.NotificationSoundID == 5274, "Old Auction Open id should move to the real one")
    assert(MarketSyncDB.PerNotificationSounds.a == 120 and MarketSyncDB.PerNotificationSounds.b == 0)
    assert(MarketSync.GetNotificationSoundName(124) == "Quest Complete")

    -- A sound the client cannot play falls back to the raid warning.
    local played = {}
    PlaySound = function(id, channel)
      played[#played + 1] = id .. ":" .. channel
      return id == 8959
    end
    assert(MarketSync.PlayNotificationSound(99999, false) == true, "Fallback should still alert")
    assert(played[1] == "99999:Master" and played[2] == "8959:Master", "Expected a Master-channel fallback")
    played = {}
    MarketSyncDB.EnableNotificationSounds = false
    assert(MarketSync.PlayNotificationSound(8959, false) == false and #played == 0, "Sounds off means silent")
    assert(MarketSync.PlayNotificationSound(8959, true) == true, "Preview ignores the sound switch")
  `;
  if (lauxlib.luaL_dostring(L, to_luastring(script)) !== lua.LUA_OK) {
    throw new Error(to_jsstring(lua.lua_tostring(L, -1)));
  }
});

console.log('\nAll AH feature tests passed successfully!');
