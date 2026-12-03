// ============================================================================
// Test Suite: MarketSync localization
// - Every language file defines every key that the English (enUS) file has.
// - Every language file defines no keys that English lacks (typos).
// - Placeholders (%s, %d, %.1f ...) match English in count and order.
// - Every language offered in settings has a file; every file is in the TOC.
// - MarketSync.L picks the saved preference, the game client locale
//   (enGB maps to English) and falls back to English for missing keys.
// Runs the real Lua files through the addon simulator (fengari).
// ============================================================================

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { createAddonSim } = require('./wow_addon_sim');

const ROOT = path.resolve(__dirname, '..');
const ADDON_DIR = path.join(ROOT, 'MarketSync');
const LOCALE_DIR = path.join(ADDON_DIR, 'Locales');
const LANGUAGE_FILES = fs.readdirSync(LOCALE_DIR).filter((f) => f.endsWith('.lua') && f !== 'Locale.lua');

// Loads Locale.lua and every language file into a fresh simulator.
function loadLocales(extraSetup) {
  const sim = createAddonSim({ flavor: 'forever', interface: 16001 });
  sim.loadLuaFile(path.join(LOCALE_DIR, 'Locale.lua'));
  for (const file of ['enUS.lua', ...LANGUAGE_FILES.filter((f) => f !== 'enUS.lua').sort()]) {
    sim.loadLuaFile(path.join(LOCALE_DIR, file));
  }
  if (extraSetup) sim.run(extraSetup, 'locale_test_setup');
  return sim;
}

function testEveryLocaleHasEveryEnglishKey() {
  const sim = loadLocales();
  // Collects every problem into one message so a failing run lists them all.
  sim.run(`
    local problems = {}
    local packs = MarketSync.Locale.packs
    local en = packs.enUS
    local enCount = 0
    for _ in pairs(en) do enCount = enCount + 1 end
    assert(enCount > 0, "English locale has no keys")
    local codes = {}
    for code in pairs(packs) do codes[#codes + 1] = code end
    table.sort(codes)
    for _, code in ipairs(codes) do
      local pack = packs[code]
      if code ~= "enUS" then
        for key in pairs(en) do
          if pack[key] == nil then
            problems[#problems + 1] = code .. " is missing " .. key
          end
        end
        for key in pairs(pack) do
          if en[key] == nil then
            problems[#problems + 1] = code .. " has unknown key " .. key
          end
        end
      end
      for key, englishText in pairs(en) do
        local text = pack[key]
        if text ~= nil then
          local _, englishSpecs = string.gsub(englishText, "%%[%-%d%.]*[sdfq]", "")
          local _, localSpecs = string.gsub(text, "%%[%-%d%.]*[sdfq]", "")
          if englishSpecs ~= localSpecs then
            problems[#problems + 1] = code .. " " .. key .. " has " .. localSpecs ..
              " placeholders, English has " .. englishSpecs
          end
          if englishSpecs > 0 then
            local englishOrder, localOrder = {}, {}
            for spec in string.gmatch(englishText, "%%[%-%d%.]*[sdfq]") do englishOrder[#englishOrder + 1] = spec end
            for spec in string.gmatch(text, "%%[%-%d%.]*[sdfq]") do localOrder[#localOrder + 1] = spec end
            if table.concat(englishOrder, ",") ~= table.concat(localOrder, ",") then
              problems[#problems + 1] = code .. " " .. key .. " placeholder order differs from English"
            end
          end
          if text == "" then
            problems[#problems + 1] = code .. " " .. key .. " is empty"
          end
        end
      end
    end
    if #problems > 0 then
      error("Locale problems:\\n  " .. table.concat(problems, "\\n  "), 0)
    end
  `, 'locale_key_parity');
}

function testLanguageListMatchesFilesAndToc() {
  // Language files, the settings list and the TOC must agree.
  const toc = fs.readFileSync(path.join(ADDON_DIR, 'MarketSync.toc'), 'utf8').split(/\r?\n/);
  const tocLocales = toc
    .map((line) => line.trim())
    .filter((line) => line.startsWith('Locales\\'))
    .map((line) => line.slice('Locales\\'.length));
  const files = ['Locale.lua', ...LANGUAGE_FILES].sort();
  assert.deepStrictEqual([...tocLocales].sort(), files, 'MarketSync.toc must list every Locales file exactly once');

  const offeredCodes = [];
  const source = fs.readFileSync(path.join(LOCALE_DIR, 'Locale.lua'), 'utf8');
  const re = /\{ code = "([A-Za-z]+)"/g;
  let m;
  while ((m = re.exec(source)) !== null) offeredCodes.push(m[1]);
  assert.ok(offeredCodes.length >= 12, 'settings should offer the client languages');

  for (const code of offeredCodes) {
    assert.ok(LANGUAGE_FILES.includes(`${code}.lua`), `settings offers ${code} but there is no Locales/${code}.lua`);
  }
  for (const file of LANGUAGE_FILES) {
    const code = file.replace(/\.lua$/, '');
    assert.ok(offeredCodes.includes(code), `Locales/${file} exists but is not offered in settings`);
  }

  // Every WoW client locale (plus enGB, which uses English) must be covered.
  for (const clientCode of ['enUS', 'enGB', 'deDE', 'esES', 'esMX', 'frFR', 'itIT', 'ptBR', 'ruRU', 'koKR', 'zhCN', 'zhTW']) {
    const covered = clientCode === 'enGB' ? 'enUS' : clientCode;
    assert.ok(offeredCodes.includes(covered), `client locale ${clientCode} is not covered`);
  }
}

function testLookupFollowsPreferenceAndClient() {
  // Client German, no preference: German text.
  const deSim = loadLocales(`
    GetLocale = function() return "deDE" end
    MarketSyncDB = {}
    assert(MarketSync.L("LANG_AUTO") == "Auto (Spiel-Client)", "German client should use German text")
  `);
  deSim.run(`assert(MarketSync.Locale.GetActiveCode() == "deDE")`, 'de_client');

  // enGB client maps to English.
  const gbSim = loadLocales(`
    GetLocale = function() return "enGB" end
    MarketSyncDB = {}
  `);
  gbSim.run(`
    assert(MarketSync.Locale.GetActiveCode() == "enUS", "enGB should use English")
    assert(MarketSync.L("LANG_AUTO") == "Auto (game client)")
  `, 'gb_client');

  // Saved preference beats the client locale.
  const prefSim = loadLocales(`
    GetLocale = function() return "frFR" end
    MarketSyncDB = { Language = "pirate" }
  `);
  prefSim.run(`
    assert(MarketSync.Locale.GetActiveCode() == "pirate", "saved preference should win")
    assert(MarketSync.L("TAB_ALERTS") == "Alarms", "pirate text expected")
  `, 'pref_pirate');

  // Unknown or "auto" preference falls back to the client.
  const autoSim = loadLocales(`
    GetLocale = function() return "koKR" end
    MarketSyncDB = { Language = "auto" }
  `);
  autoSim.run(`
    assert(MarketSync.Locale.GetActiveCode() == "koKR")
    MarketSyncDB.Language = "xxXX"
    assert(MarketSync.Locale.GetActiveCode() == "koKR", "unknown code should use the client")
    assert(MarketSync.Locale.GetPreference() == "auto", "picker should show Auto for a stale saved code")
  `, 'auto_client');

  // Unknown client locale falls back to English; missing keys fall back to English text and format arguments.
  const unknownSim = loadLocales(`
    GetLocale = function() return "xxXX" end
    MarketSyncDB = {}
    MarketSync.Locale.packs.esES.LANG_AUTO = nil
  `);
  unknownSim.run(`
    assert(MarketSync.Locale.GetActiveCode() == "enUS", "unknown client should use English")
    assert(MarketSync.L("TAB_MAIN") == "Main")
    MarketSync.Locale.SetPreference("esES")
    assert(MarketSync.L("LANG_AUTO") == "Auto (game client)", "missing key should fall back to English")
    assert(MarketSync.L("NO_SUCH_KEY") == "NO_SUCH_KEY", "unknown key should show the key")
    assert(MarketSync.L("TAB_MAIN", 1) == "Principal", "extra arguments are ignored when the text has no placeholders")
  `, 'fallback');
}

function testSetPreferenceStoresCodeOrAuto() {
  const sim = loadLocales(`
    MarketSyncDB = {}
  `);
  sim.run(`
    MarketSync.Locale.SetPreference("zhTW")
    assert(MarketSyncDB.Language == "zhTW")
    MarketSync.Locale.SetPreference("not-a-language")
    assert(MarketSyncDB.Language == "auto", "unsupported codes save as auto")
    MarketSync.Locale.SetPreference("auto")
    assert(MarketSyncDB.Language == "auto")
  `, 'set_preference');
}

function testSettingsAndPopupsUseSavedLanguage() {
  const sim = createAddonSim({ flavor: 'forever', interface: 16001 });
  sim.loadToc(path.join(ADDON_DIR, 'MarketSync.toc'));
  sim.run(`
    GetLocale = function() return "enUS" end
    LibStub = function()
      return { NewDataObject = function() end, Register = function() end, GetMinimapButton = function() end }
    end
    MarketSyncDB = { Language = "deDE" }
    A_Admin.FireEvent("ADDON_LOADED", "MarketSync")
    local resetDialog = StaticPopupDialogs.MARKETSYNC_CONFIRM_MARKET_DATA_RESET
    assert(resetDialog.text == MarketSync.Locale.packs.deDE.POPUP_RESET_TEXT)
    assert(resetDialog.button1 == MarketSync.Locale.packs.deDE.POPUP_RESET_BUTTON)
    MarketSyncConfig:GetScript("OnShow")(MarketSyncConfig)
    local dropdown = MarketSyncAddonLanguageDropdown
    assert(UIDropDownMenu_GetText(dropdown) == "Deutsch")
    ToggleDropDownMenu(1, nil, dropdown)
    for _, option in ipairs(A_Admin.lastContextMenu) do
      if option.value == "koKR" then option.func(); break end
    end
    assert(MarketSyncDB.Language == "koKR")
    assert(UIDropDownMenu_GetText(dropdown) == "한국어")
  `, 'saved_language_settings');
}

function testItemInfoCacheLocaleInvalidationAndLiveLookup() {
  const sim = createAddonSim({ flavor: 'forever', interface: 16001 });
  sim.loadToc(path.join(ADDON_DIR, 'MarketSync.toc'));
  sim.run(`
    GetLocale = function() return "enUS" end
    MarketSyncDB = {
      ItemInfoCacheLocale = "enUS",
      ItemInfoCache = { [2589] = { n = "Linen Cloth", r = 1, i = 5, m = 0, ic = 132889, c = 7, s = 5 } },
    }
    MarketSync.InitializeDB()
    assert(MarketSyncDB.ItemInfoCache[2589] and MarketSyncDB.ItemInfoCache[2589].n == "Linen Cloth",
      "Matching client locale should keep ItemInfoCache")

    GetLocale = function() return "frFR" end
    MarketSync.InitializeDB()
    assert(MarketSyncDB.ItemInfoCacheLocale == "frFR", "Expected ItemInfoCacheLocale to update to frFR")
    assert(next(MarketSyncDB.ItemInfoCache) == nil, "Changing client locale must invalidate stale ItemInfoCache")

    MarketSyncDB.ItemInfoCache[647] = { n = "Old Stale Name", r = 4, i = 57, m = 52, ic = 135327, c = 2, s = 8 }
    MarketSync.GetItemInfo = function(id)
      if id == 647 then
        return "Destinée", "|cff9d9d9d|Hitem:647:::::::::::::|h[Destinée]|h|r", 4, 57, 52, nil, nil, nil, nil, 135327, 1000, 2, 8
      end
      return nil
    end
    local liveName = MarketSync.ResolveLiveOrCachedItem(647)
    assert(liveName == "Destinée", "Live GetItemInfo should override stale ItemInfoCache name")
    assert(MarketSyncDB.ItemInfoCache[647].n == "Destinée", "Cache entry should refresh to live localized name")
  `, 'item_info_cache_locale_invalidation');
}

function testBrowseNumericIdAndUtf8CaseFolding() {
  const sim = createAddonSim({ flavor: 'forever', interface: 16001 });
  sim.loadToc(path.join(ADDON_DIR, 'MarketSync.toc'));
  sim.run(`
    GetLocale = function() return "frFR" end
    GetGameTime = function() return 12, 0 end
    MarketSync.InitializeDB()
    MarketSync.GetItemInfo = function(id)
      if id == 647 then
        return "Épée du destin", "|cffa335ee|Hitem:647:::::::::::::|h[Épée du destin]|h|r", 4, 57, 52, nil, nil, nil, nil, 135327, 1000, 2, 8
      elseif id == 2589 then
        return "Tissu de lin", "|cffffffff|Hitem:2589:::::::::::::|h[Tissu de lin]|h|r", 1, 5, 0, nil, nil, nil, nil, 132889, 13, 7, 5
      end
      return nil
    end
    local realmDB = MarketSync.GetRealmDB()
    realmDB.PersonalData = {
      ["647"] = { m = 50000, d = MarketSync.GetCurrentScanDay(), observedAt = time() },
      ["2589"] = { m = 150, d = MarketSync.GetCurrentScanDay(), observedAt = time() },
    }
    MarketSyncDB.LowRamMode = false

    local host = CreateFrame("Frame", nil, UIParent)
    local panel = MarketSync.CreateBrowsePanel(host, "personal")
    local indexBuilt = false
    MarketSync.BuildSearchIndex(function() indexBuilt = true end)
    A_Admin.AdvanceTime(0.5)
    assert(indexBuilt, "Expected BuildSearchIndex ticker to finish")

    panel.searchBox:SetText("épée")
    panel:RunSearch()
    assert(#panel.currentResults == 1 and panel.currentResults[1].itemID == 647,
      "Lowercase UTF-8 accent search must match uppercase UTF-8 Épée, got " .. #panel.currentResults)

    panel.searchBox:SetText("#2589")
    panel:RunSearch()
    assert(#panel.currentResults == 1 and panel.currentResults[1].itemID == 2589,
      "Numeric #ID search must match itemID 2589")

    panel.searchBox:SetText("item:647")
    panel:RunSearch()
    assert(#panel.currentResults == 1 and panel.currentResults[1].itemID == 647,
      "Item link pattern item:647 must match itemID 647")
  `, 'browse_utf8_and_numeric_search');
}

function testWarbandBankCapture() {
  const sim = createAddonSim({ flavor: 'retail', interface: 120000 });
  for (const file of ['Config.lua', 'Locales/Locale.lua', 'Locales/frFR.lua', 'Locales/enUS.lua', 'InventoryTracking.lua']) {
    sim.loadLuaFile(path.join(ADDON_DIR, file));
  }
  sim.run(`
    GetLocale = function() return "frFR" end
    MarketSyncDB = {}
    MarketSync.InitializeDB()
    Enum = Enum or {}
    Enum.BankType = { Character = 0, Account = 2 }
    C_Container = {
      GetContainerNumSlots = function(bag)
        if bag == -1 then return 0 end
        if bag == 100 or bag == 200 then return 1 end
        return 0
      end,
      GetContainerItemInfo = function(bag, slot)
        if bag == 100 and slot == 1 then
          return { itemID = 2589, stackCount = 20, hyperlink = "|Hitem:2589|h[Tissu de lin]|h" }
        elseif bag == 200 and slot == 1 then
          return { itemID = 2589, stackCount = 50, hyperlink = "|Hitem:2589|h[Tissu de lin]|h" }
        end
        return nil
      end,
    }
    C_Bank = {
      CanViewBank = function() return true end,
      FetchPurchasedBankTabIDs = function(bankType)
        if bankType == Enum.BankType.Character then return { 100 } end
        if bankType == Enum.BankType.Account then return { 200 } end
        return {}
      end,
    }
    local T = MarketSync.InventoryTracking
    T.bankOpen = true
    T.CaptureBank()
    local holdings = T.Holdings(2589)
    local total = 0
    local foundWarband = false
    for _, h in ipairs(holdings) do
      total = total + h.qty
      if h.storage == "warband bank" and h.owner == "Warband-Account" then
        foundWarband = true
      end
    end
    assert(foundWarband, "Expected Warband Bank holdings under Warband-Account")
    assert(total == 70, "Expected Character Bank (20) + Warband Bank (50) = 70, got " .. total)
  `, 'warband_bank_capture');
}

const tests = [
  ['every locale defines every English key', testEveryLocaleHasEveryEnglishKey],
  ['language list matches files and TOC', testLanguageListMatchesFilesAndToc],
  ['lookup follows preference and client locale', testLookupFollowsPreferenceAndClient],
  ['SetPreference stores a code or auto', testSetPreferenceStoresCodeOrAuto],
  ['settings and popups use the saved language', testSettingsAndPopupsUseSavedLanguage],
  ['ItemInfoCache invalidates on client locale change and prefers live GetItemInfo', testItemInfoCacheLocaleInvalidationAndLiveLookup],
  ['Browse supports numeric item IDs and UTF-8 case folding', testBrowseNumericIdAndUtf8CaseFolding],
  ['InventoryTracking captures Retail Warband Bank separately', testWarbandBankCapture],
];

let failures = 0;
for (const [name, fn] of tests) {
  try {
    fn();
    console.log(`ok - ${name}`);
  } catch (err) {
    failures += 1;
    console.error(`not ok - ${name}\n${err.message}`);
  }
}
if (failures > 0) {
  console.error(`${failures} locale test(s) failed`);
  process.exit(1);
}
console.log('locale tests passed');
