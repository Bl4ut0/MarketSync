// "History kept" preference (Light / Standard / Full) and "View Online" website links.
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
sim.run(`
  A_Admin.FireEvent("ADDON_LOADED", "MarketSync")
  A_Admin.FireEvent("PLAYER_LOGIN")
  MarketSync.InitializeDB()
`, 'setup');

function test(name, chunk) {
  try { sim.run(chunk, name); } catch (e) { console.error('FAIL ' + name + ': ' + e.message); process.exit(1); }
  console.log('PASS ' + name);
  passed++;
}

test('History kept defaults to Standard and rejects unknown presets', `
  MarketSyncDB.HistoryKept = nil
  assert(MarketSync.GetHistoryKept() == "standard", "default is Standard")
  local hot, warm, cold, importDays = MarketSync.GetRetentionDays()
  assert(hot == 7 and warm == 30 and cold == 90 and importDays == 1, "Standard keeps 7 hot days")
  assert(MarketSync.SetHistoryKept("bogus") == false, "unknown preset is refused")
  assert(MarketSync.GetHistoryKept() == "standard", "refused preset changes nothing")
  MarketSyncDB.HistoryKept = "nonsense"
  assert(MarketSync.GetHistoryKept() == "standard", "a bad saved value falls back to Standard")
  MarketSyncDB.HistoryKept = "full"
  local fHot, fWarm, fCold, fImport = MarketSync.GetRetentionDays()
  assert(fHot == 14 and fWarm == 30 and fCold == 180 and fImport == 3, "Full keeps 14 hot days")
`);

test('Light keeps less history than Full when retention runs', `
  local currentDay = 20714
  MarketSync.GetCurrentScanDay = function() return currentDay end
  local function Fresh()
    local db = MarketSync.GetRealmDB()
    db.GuildData = {}
    db.PersonalData = { ["4471"] = { m = 5, d = currentDay, vh = {}, h = {
      ["20714"] = "5:b4:a",      -- today
      ["20710"] = "2:2s:1",      -- 4 days ago
      ["20700"] = "2:2s:1",      -- 14 days ago
      ["20660"] = "D:2s:30:2v:4" -- 54 days ago
    } } }
    return db.PersonalData["4471"]
  end

  MarketSyncDB.HistoryKept = "full"
  local row = Fresh()
  MarketSync.DownsampleRetention()
  assert(row.h["20710"]:sub(1, 2) ~= "D:", "Full keeps day 4 as raw detail")
  assert(row.h["20700"]:sub(1, 2) ~= "D:", "Full keeps day 14 as raw detail")
  assert(row.h["W_" .. math.floor(20660 / 7)], "Full keeps day 54 as a weekly summary")

  MarketSyncDB.HistoryKept = "light"
  row = Fresh()
  MarketSync.DownsampleRetention()
  assert(row.h["20714"] == "5:b4:a", "Light keeps today as raw detail")
  assert(row.h["20710"]:sub(1, 2) == "D:", "Light summarizes day 4 sooner")
  assert(row.h["20700"] == nil and row.h["W_" .. math.floor(20700 / 7)], "Light folds day 14 into a weekly summary")
  assert(row.h["20660"] == nil and not row.h["W_" .. math.floor(20660 / 7)], "Light drops day 54")
  MarketSyncDB.HistoryKept = "full"
`);

test('Data Pack import carries as many days of history as the preference allows', `
  local db = MarketSync.GetRealmDB()
  local t = 1796000000
  local day = math.floor(t / 86400)
  local function Pack()
    MarketSync.ResetDataPackCache()
    MarketSyncData = { GetCurrentMarketPrices = function()
      return { ["9001"] = { m = 10, t = t, h = {
        [tostring(day)] = "5:a:b", [tostring(day - 1)] = "6:a:b", [tostring(day - 2)] = "7:a:b", [tostring(day - 3)] = "8:a:b",
      } } }, "test market"
    end }
  end
  local function Count(row) local n = 0 for _ in pairs(row.h) do n = n + 1 end return n end

  MarketSyncDB.HistoryKept = "light"
  db.PersonalData["9001"] = nil
  Pack()
  assert(MarketSync.ImportDataPackRows() == 1)
  assert(Count(db.PersonalData["9001"]) == 0, "Light imports the latest price only")

  MarketSyncDB.HistoryKept = "standard"
  db.PersonalData["9001"] = nil
  Pack()
  MarketSync.ImportDataPackRows()
  assert(Count(db.PersonalData["9001"]) == 1 and db.PersonalData["9001"].h[tostring(day)], "Standard imports the latest day")

  MarketSyncDB.HistoryKept = "full"
  db.PersonalData["9001"] = nil
  Pack()
  MarketSync.ImportDataPackRows()
  assert(Count(db.PersonalData["9001"]) == 3, "Full imports three days")
  assert(db.PersonalData["9001"].source == "Data Pack", "history never changes the Data Pack tag")
  assert(next(db.PersonalData["9001"].vh) == nil, "imported rows never carry sync history")
`);

test('View Online builds website links for this market', `
  local ctx
  MarketSync.GetDataPackMarketContext = function() return ctx end
  MarketSyncDB.WebBaseURL = nil

  ctx = { flavor = "forever", ruleset = "PvP", faction = "Alliance" }
  assert(MarketSync.BuildWebLink("13464") == "https://mstest.bl4ut0.dev/item/forever/pvp/alliance/13464", tostring(MarketSync.BuildWebLink("13464")))
  assert(MarketSync.BuildWebLink("p:19999:832"):match("/19999:832$"), "suffix variants keep their suffix")
  assert(MarketSync.BuildWebLink("|cff1eff00|Hitem:4339:0:0|h[Bolt]|h|r"):match("/4339$"), "item links work")
  assert(MarketSync.BuildWebLink("not an item") == nil, "non items have no link")

  ctx = { flavor = "forever", ruleset = "Roleplay PvP", faction = "Horde" }
  assert(MarketSync.BuildWebLink("1"):match("/forever/roleplaypvp/horde/1$"), "ruleset slug has no spaces")

  ctx = { flavor = "anniversary", realmSlug = "nightslayer", faction = "Neutral" }
  assert(MarketSync.BuildWebLink("1"):match("/anniversary/nightslayer/neutral/1$"), "realm markets use the realm slug")

  ctx = { flavor = "retail", realmSlug = "region", faction = "Commodities" }
  assert(MarketSync.BuildWebLink("1"):match("/retail/region/commodities/1$"))

  ctx = { flavor = "forever", ruleset = "PvP", faction = "Unknown" }
  assert(MarketSync.BuildWebLink("1") == nil, "an unknown faction has no link")

  ctx = { flavor = "forever", ruleset = "PvP", faction = "Alliance" }
  MarketSyncDB.WebBaseURL = "https://example.test/"
  assert(MarketSync.BuildWebLink("1") == "https://example.test/item/forever/pvp/alliance/1", "base URL override drops the trailing slash")
  MarketSyncDB.WebBaseURL = nil
`);

test('View Online shows the link in a copy box', `
  MarketSync.GetDataPackMarketContext = function() return { flavor = "forever", ruleset = "PvP", faction = "Alliance" } end
  local shownWhich, shownArg
  StaticPopupDialogs = StaticPopupDialogs or {}
  StaticPopup_Show = function(which, arg) shownWhich, shownArg = which, arg end
  local url = MarketSync.ShowWebLink("13464", "Mithril Bar")
  assert(url and url:match("/13464$"), "returns the link")
  assert(shownWhich == "MARKETSYNC_VIEW_ONLINE" and shownArg == "Mithril Bar", "popup is shown for the item")
  local box = { text = nil }
  function box:SetText(t) self.text = t end
  function box:HighlightText() self.highlighted = true end
  function box:SetFocus() self.focused = true end
  StaticPopupDialogs["MARKETSYNC_VIEW_ONLINE"].OnShow({ editBox = box })
  assert(box.text == url and box.highlighted and box.focused, "link is selected and ready to copy")
`);

test('Guild page shows your scan when it is newer, otherwise the guild data', `
  local db = MarketSync.GetRealmDB()
  db.GuildData = db.GuildData or {}
  db.PersonalData["5001"] = { m = 8, observedAt = 2000, h = {}, vh = {} }
  db.GuildData["5001"] = { m = 5, observedAt = 1000, h = {}, vh = {} }
  local row, mode = MarketSync.GetGuildViewRow("5001")
  assert(row.m == 8 and mode == "personal", "newer scan shows on the Guild page")
  db.GuildData["5001"].observedAt = 3000
  row, mode = MarketSync.GetGuildViewRow("5001")
  assert(row.m == 5 and mode == "guild", "newer guild data shows")
  db.PersonalData["5002"] = { m = 9, observedAt = 10, h = {}, vh = {} }
  row, mode = MarketSync.GetGuildViewRow("5002")
  assert(row.m == 9 and mode == "personal", "an item only you scanned still appears")
  db.PersonalData["5003"] = { m = 4, observedAt = 99999, source = "Data Pack", h = {}, vh = {} }
  assert(MarketSync.GetGuildViewRow("5003") == nil, "Data Pack rows never show on the Guild page")
`);

test('Analytics history source is one clickable dropdown above the banner', `
  local host = CreateFrame("Frame", "TestAnalyticsHost", UIParent)
  local panel = MarketSync.CreateAnalyticsPanel(host)
  local dropdown = panel.sourceDropdown
  assert(dropdown, "there is one source dropdown")
  local banner = dropdown:GetParent()
  assert(banner and banner ~= panel and panel.name and panel.name:GetParent() == banner, "its parent is the banner, which takes mouse clicks")
  assert(dropdown:GetFrameLevel() > banner:GetFrameLevel(), "the dropdown sits above the banner, so clicks reach it")
  MarketSyncDB.AnalyticsSource = nil
  panel.ChooseHistorySource("neutral")
  assert(panel.historySource == "neutral" and MarketSyncDB.AnalyticsSource == "neutral", "choosing a source switches the graph")
  assert(tostring(dropdown:GetText()):find("Neutral AH", 1, true), "the button shows only the current source")
  panel.ChooseHistorySource("local")
  assert(tostring(dropdown:GetText()):find("Local + Sync", 1, true))
`);

test('Analytics banner disables word-wrap on title/subtitle and shows full item tooltip on hover', `
  local host = CreateFrame("Frame", "TestAnalyticsWrapHost", UIParent)
  local wrappedCalls = {}
  local origCreateFrame = CreateFrame
  CreateFrame = function(...)
    local f = origCreateFrame(...)
    local origCFS = f.CreateFontString
    if origCFS then
      f.CreateFontString = function(self, ...)
        local fs = origCFS(self, ...)
        fs.SetWordWrap = function(s, v) s._wordWrap = v end
        fs.SetMaxLines = function(s, n) s._maxLines = n end
        return fs
      end
    end
    return f
  end
  local panel = MarketSync.CreateAnalyticsPanel(host)
  CreateFrame = origCreateFrame

  assert(panel.name._wordWrap == false and panel.name._maxLines == 1, "Analytics item title must stay single-line without wrapping")
  assert(panel.subtitle._wordWrap == false and panel.subtitle._maxLines == 1, "Analytics item subtitle must stay single-line without wrapping")
  assert(panel.titleHitbox and panel.titleHitbox:GetScript("OnEnter"), "Analytics banner must have a hover hitbox for full item details")

  local lastHyperlink, lastText, lastLines, shown = nil, nil, {}, false
  local savedTT = GameTooltip
  GameTooltip = {
    SetOwner = function() end,
    SetHyperlink = function(_, link) lastHyperlink = link end,
    SetText = function(_, txt) lastText = txt end,
    AddLine = function(_, line) lastLines[#lastLines + 1] = line end,
    Show = function() shown = true end,
    Hide = function() shown = false end,
  }

  panel.currentItem = {
    itemID = 10002,
    name = "Red Mageweave Pants",
    quality = 2,
    link = "|cff1eff00|Hitem:10002|h[Red Mageweave Pants]|h|r",
  }
  panel.fullSubtitle = "Item ID: 10002 | Armor (Cloth)"
  panel.titleHitbox:GetScript("OnEnter")(panel.titleHitbox)
  assert(shown and lastHyperlink == panel.currentItem.link, "Hovering title hitbox must show full item hyperlink tooltip")

  -- Fallback when no hyperlink is available shows full name and subtitle
  lastHyperlink, lastText, lastLines, shown = nil, nil, {}, false
  panel.currentItem.link = nil
  panel.titleHitbox:GetScript("OnEnter")(panel.titleHitbox)
  assert(shown and tostring(lastText):find("Red Mageweave Pants", 1, true), "Fallback tooltip must show full untruncated item name")
  assert(lastLines[1] == "Item ID: 10002 | Armor (Cloth)", "Fallback tooltip must include full subtitle")
  GameTooltip = savedTT
`);

console.log(`All ${passed} history kept and view online tests passed.`);
