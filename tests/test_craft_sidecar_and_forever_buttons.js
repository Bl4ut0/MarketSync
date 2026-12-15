// Regression tests for Forever ProfessionsFrame button placement,
// improved + Craft List flow, and Sidecar Craft collapsible tree, icons, and context menu.
const fs = require('fs');
const path = require('path');
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require('fengari');

const marketSyncDir = path.resolve(__dirname, '../MarketSync');
const read = name => fs.readFileSync(path.join(marketSyncDir, name), 'utf8');

function createEnv() {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  const run = (code, label) => {
    if (lauxlib.luaL_dostring(L, to_luastring(code)) !== lua.LUA_OK) {
      throw new Error((label ? label + ': ' : '') + to_jsstring(lua.lua_tostring(L, -1)));
    }
  };
  run(`
    frames = {}
    local methods = {}
    function methods:SetScript(event, fn) self.scripts[event] = fn end
    function methods:HookScript(event, fn) self.hooks[event] = fn end
    function methods:SetText(text) self.text = text end
    function methods:GetText() return self.text or "" end
    function methods:SetTexture(tex) self.texture = tex end
    function methods:GetTexture() return self.texture end
    function methods:GetName() return self.name end
    function methods:Show() self.shown = true end
    function methods:Hide() self.shown = false end
    function methods:SetShown(v) self.shown = v == true end
    function methods:IsShown() return self.shown ~= false end
    function methods:SetChecked(v) self.checked = v == true end
    function methods:GetChecked() return self.checked == true end
    function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function methods:ClearAllPoints() self.points = {} end
    function methods:GetPoint(i) local p = self.points[i or 1]; if p then return table.unpack(p) end end
    function methods:GetNumPoints() return #self.points end
    function methods:GetParent() return self.parent end
    function methods:SetParent(p) self.parent = p end
    function methods:GetFrameLevel() return self.level or 1 end
    function methods:SetFrameLevel(l) self.level = l end
    function methods:GetFrameStrata() return self.strata or "MEDIUM" end
    function methods:SetFrameStrata(s) self.strata = s end
    function methods:RegisterForClicks(...) self.clicks = { ... } end
    function methods:GetWidth() return self.width or 330 end
    function methods:GetHeight() return self.height or 24 end
    function methods:SetWidth(w) self.width = w end
    function methods:SetHeight(h) self.height = h end
    function methods:SetSize(w, h) self.width, self.height = w, h end
    function methods:GetStringHeight() return 24 end
    function methods:Enable() self.enabled = true end
    function methods:Disable() self.enabled = false end
    function methods:Raise() self.raised = (self.raised or 0) + 1 end
    local function object(kind, name, parent)
      local result = setmetatable({
        kind = kind, name = name, parent = parent,
        scripts = {}, hooks = {}, points = {}, shown = true,
      }, {
        __index = function(_, key)
          if methods[key] then return methods[key] end
          if key:match("^[A-Z]") then return function() end end
        end,
      })
      if name then _G[name] = result end
      frames[#frames + 1] = result
      return result
    end
    function methods:CreateTexture() return object("Texture", nil, self) end
    function methods:CreateFontString() return object("FontString", nil, self) end
    CreateFrame = object
    UIParent = object("Frame", "UIParent")
    GameTooltip = object("Tooltip", "GameTooltip")
    C_Timer = { After = function(_, fn) fn() end, NewTimer = function() return { Cancel = function() end } end }
    GetCursorInfo = function() end
    ClearCursor = function() end
    print = function(msg) prints[#prints + 1] = msg end
    prints = {}
    hooksecurefunc = function(tbl, key, fn)
      if type(tbl) == "table" then
        local orig = tbl[key]
        tbl[key] = function(...) local r = orig and orig(...); fn(...); return r end
      end
    end
    UIDropDownMenu_CreateInfo = function() return {} end
    UIDropDownMenu_AddButton = function(info) menuEntries[#menuEntries + 1] = info end
    UIDropDownMenu_Initialize = function(frame, fn) frame.initialize = fn end
    ToggleDropDownMenu = function(_, _, frame)
      menuEntries = {}
      frame.initialize(frame, 1)
    end
    CloseDropDownMenus = function() end
    MarketSyncDB = { EnableProfessionCraftInfo = true, Favorites = { Favorites = {} }, PersonalData = {} }
    MarketSync = {
      GetThemeColor = function() return 0, 0, 0, 1 end,
      Theme = {
        Register = function() end,
        DecorateWarcraftWindow = function() end,
        CreateStandardWindow = function(name)
          local w = CreateFrame("Frame", name, UIParent)
          w.CloseButton = CreateFrame("Button", nil, w)
          local p = w:CreateTexture()
          w.PortraitContainer = { portrait = p }
          w.GetPortrait = function() return p end
          w.GetTitleText = function() return w:CreateFontString() end
          return w
        end,
      },
      CreateModernInset = function(parent) return CreateFrame("Frame", nil, parent) end,
      GetRealmDB = function() return MarketSyncDB end,
      GetAuctionPrice = function(id) return id * 10 end,
      FormatMoney = function(n) return tostring(n) .. "c" end,
      GetItemInfo = function(id)
        local n = tonumber(id) or tonumber(tostring(id):match("item:(%d+)")) or 1
        local names = {
          [5507] = "Ornate Spyglass",
          [4371] = "Bronze Tube",
          [2841] = "Bronze Bar",
          [2770] = "Copper Ore",
        }
        return names[n] or ("Item " .. n), "item:" .. n, 1, 1, 1, "Trade Goods", "Parts", 20, "", 130000 + n
      end,
    }
  `, 'setup');
  return { L, run };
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

test('Forever SchematicForm places Breakdown and + Craft List below ROI without overlapping RequiredTools or Enchant Target', () => {
  const { run } = createEnv();
  run(`
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame.CraftingPage = CreateFrame("Frame", nil, ProfessionsFrame)
    local sf = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    sf.OutputIcon = CreateFrame("Button", nil, sf)
    sf.OutputText = sf:CreateFontString()
    sf.Reagents = CreateFrame("Frame", nil, sf)
    sf.RequiredTools = sf:CreateFontString()
    sf.RequiredTools:Hide()
    sf.enchantSlot = CreateFrame("Frame", nil, sf)
    sf.enchantSlot:Hide()
    CurrentRecipe = { recipeID = 9001, name = "Ornate Spyglass", productID = 5507 }
    sf.GetRecipeInfo = function() return CurrentRecipe end
    sf.Init = function() end
    ProfessionsFrame.CraftingPage.SchematicForm = sf

    C_TradeSkillUI = {
      GetRecipeSchematic = function()
        return {
          outputItemID = CurrentRecipe.productID, quantityMin = 1, quantityMax = 1,
          reagentSlotSchematics = { { quantityRequired = 2, reagents = { { itemID = 4371 } } } },
        }
      end,
    }
    MarketSync.CalculateRecipeProfit = function()
      return {
        costData = { directCraftCost = 4927, groundUpCost = 4608, optimalSavings = 319, optimalSavingsPct = 6, hasMissing = false },
        outputPrice = 4842, groundUpProfit = 234, groundUpMarginPct = 5,
        vendorRevenue = 600, vendorGroundUpProfit = -4008, vendorGroundUpMarginPct = -87,
      }
    end
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    local sf = ProfessionsFrame.CraftingPage.SchematicForm
    sf:Init()
    local info = MarketSyncCraftingInfoProfessionsFrame
    assert(info and info:IsShown(), "Forever crafting info must show")
    local ip, irel, irp, ix = info:GetPoint(1)
    assert(irel == sf.Reagents and ip == "TOPLEFT" and irp == "BOTTOMLEFT" and ix == 0,
      "Normal recipe cost/ROI block must anchor below Reagents at x=0")
    local bp, brel, brp = info.btnBreakdown:GetPoint(1)
    assert(brel == info.profitLabel and bp == "TOPLEFT" and brp == "BOTTOMLEFT",
      "Breakdown button must anchor below profitLabel (never overlapping RequiredTools or ROI text)")
    local cp, crel, crp = info.btnCraftList:GetPoint(1)
    assert(crel == info.btnBreakdown and cp == "LEFT" and crp == "RIGHT",
      "+ Craft List button must sit side-by-side right of Breakdown")
    assert(info.btnBreakdown:GetText() == "Breakdown",
      "Breakdown button must not contain missing Unicode glyph")

    -- Enchanting recipe with enchantSlot + RequiredTools shifts cost & buttons into open right column
    CurrentRecipe = { recipeID = 9002, name = "Enchant 2H Weapon - Mighty Healing Power", productID = nil }
    sf.RequiredTools:SetText("Requires: Runed Arcanite Rod")
    sf.RequiredTools:Show()
    sf.enchantSlot:Show()
    sf:Init()
    local ip2, irel2, irp2, ix2 = info:GetPoint(1)
    assert(irel2 == sf.Reagents and ip2 == "TOPLEFT" and irp2 == "BOTTOMLEFT" and ix2 == 168,
      "Enchanting recipe must shift cost & button block right beside enchantSlot, got x=" .. tostring(ix2))
    local bp2, brel2 = info.btnBreakdown:GetPoint(1)
    assert(brel2 == info.profitLabel, "Buttons must stay below profitLabel, never touching RequiredTools")
  `);
});

test('Craft sidecar supports floating + Craft List without MainFrame, collapsible crafts/sub-categories, icons, and context menu', () => {
  const { run } = createEnv();
  const config = read('Config.lua');
  run(config.slice(config.indexOf('local globalItemContextMenu = nil')), 'ShowItemContextMenu');
  run(`
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame:Show()
    MarketSync.MainFrame = nil
    craftSets = {}
    MarketSync.ListProcessingCraftSets = function()
      local out = {}
      for _, v in pairs(craftSets) do out[#out + 1] = v end
      return out
    end
    MarketSync.UpsertProcessingCraftSet = function(name, itemIDs, checked, choices, selectedBuys, quantities, recipes)
      craftSets[name] = {
        name = name, itemIDs = itemIDs or {}, checked = checked or {},
        choices = choices or {}, selectedBuys = selectedBuys or {},
        quantities = quantities or {}, recipes = recipes or {},
      }
      return craftSets[name]
    end
    MarketSync.SnapshotCraftRecipe = function(r) return r end
    MarketSync.CalculateGroundUpCraftCost = function(recipeOrID, choices, qty)
      return {
        reagentsTree = {
          {
            itemID = 4371, qty = 2 * qty, canCraft = true, chooseCraft = (choices and choices[4371]) ~= false,
            subMats = {
              {
                itemID = 2841, qty = 4 * qty, canCraft = true, chooseCraft = (choices and choices[2841]) ~= false,
                subMats = {
                  { itemID = 2770, qty = 2 * qty, canCraft = false, chooseCraft = false },
                },
              },
            },
          },
        },
      }
    end
    MarketSync.BuildCraftPurchasePlan = function() return { buys = { [2770] = { qty = 2 } }, buyCount = 1, providedCount = 0 } end
    MarketSync.GetRecipeForOutput = function(id)
      if id == 4371 then return { name = "Bronze Tube", outputItemID = 4371, mats = { { itemID = 2841, qty = 2 } } } end
      if id == 5507 then return { name = "Ornate Spyglass", outputItemID = 5507, mats = { { itemID = 4371, qty = 2 } } } end
    end
    openedTree, openedManager = nil, false
    MarketSync.OpenCraftingTree = function(recipe) openedTree = recipe end
    MarketSync.OpenCraftManager = function() openedManager = true end
  `);
  run(read('UI_AHSidecar.lua'), 'UI_AHSidecar.lua');
  run(`
    local recipe = { name = "Ornate Spyglass", outputItemID = 5507, mats = { { itemID = 4371, qty = 2 } } }
    assert(MarketSync.OpenCraftListForRecipe(recipe), "OpenCraftListForRecipe must work without MainFrame")
    assert(MarketSync.AHSidecar.host == "float", "Should open floating sidecar instead of forcing MainFrame open")

    -- Clicking + Craft List again increments qty to x2
    assert(MarketSync.OpenCraftListForRecipe(recipe))
    assert(craftSets["Crafts"].quantities[5507] == 2, "Repeat + Craft List should increment quantity")

    local function visibleCraftRows()
      local out = {}
      for _, f in ipairs(frames) do
        if f.entry and f:IsShown() then out[#out + 1] = f end
      end
      return out
    end

    local rows = visibleCraftRows()
    assert(#rows == 4, "Expected root + 3 nested rows when expanded, got " .. #rows)
    for _, r in ipairs(rows) do
      assert(r.icon and r.icon:GetTexture() and r.icon:GetTexture() > 0, "Every craft & material row must show an item icon")
    end
    assert(rows[1].collapse:IsShown() and rows[1].collapse:GetText():find("v", 1, true), "Root craft should show expanded chevron")
    assert(rows[2].collapse:IsShown() and rows[2].collapse:GetText():find("v", 1, true), "CRAFT sub-category should show expanded chevron")

    -- Left-click sub-category (Bronze Tube) collapses its nested materials (Bronze Bar + Copper Ore)
    rows[2].scripts.OnClick(rows[2], "LeftButton")
    rows = visibleCraftRows()
    assert(#rows == 2, "Collapsing Bronze Tube sub-category must hide its children, got " .. #rows)
    assert(rows[2].collapse:GetText():find(">", 1, true), "Collapsed sub-category must show '>' chevron")

    -- Left-click again expands sub-category back
    rows[2].scripts.OnClick(rows[2], "LeftButton")
    rows = visibleCraftRows()
    assert(#rows == 4, "Expanding Bronze Tube sub-category must restore its children")

    -- Left-click root craft collapses entire craft subtree to 1 row
    rows[1].scripts.OnClick(rows[1], "LeftButton")
    rows = visibleCraftRows()
    assert(#rows == 1, "Collapsing root craft must hide all materials, got " .. #rows)
    assert(rows[1].collapse:GetText():find(">", 1, true), "Collapsed root craft must show '>' chevron")

    -- Left-click root craft again expands back
    rows[1].scripts.OnClick(rows[1], "LeftButton")
    rows = visibleCraftRows()
    assert(#rows == 4, "Expanding root craft must restore full tree")

    -- Right-click root craft opens existing ShowItemContextMenu with craft & standard actions
    rows[1].scripts.OnClick(rows[1], "RightButton")
    local function findMenu(label)
      for _, item in ipairs(menuEntries or {}) do
        if item.text == label then return item end
      end
    end
    assert(findMenu("Open Craft Breakdown"), "Root craft context menu must offer Open Craft Breakdown")
    assert(findMenu("Open Craft Manager"), "Root craft context menu must offer Open Craft Manager")
    assert(findMenu("Collapse Materials"), "Root craft context menu must offer Collapse Materials")
    assert(findMenu("Remove from Craft List"), "Root craft context menu must offer Remove from Craft List")
    assert(findMenu("Search in AH") or findMenu("Show Analytics") or findMenu("Link to Chat"),
      "Root craft context menu must reuse standard item context menu actions")
    findMenu("Open Craft Breakdown").func()
    assert(openedTree and openedTree.outputItemID == 5507, "Open Craft Breakdown must open tree for the clicked craft")

    -- Right-click CRAFT sub-component offers breakdown + switch to buy
    rows[2].scripts.OnClick(rows[2], "RightButton")
    assert(findMenu("Open Craft Breakdown"), "Craftable sub-component must offer Open Craft Breakdown")
    assert(findMenu("Switch to Buy Component"), "Craftable sub-component must offer Switch to Buy Component")
  `);
});

test('Breakdown window replaces checkboxes with left-click Craft/Buy and right-click Provide controls', () => {
  const { run } = createEnv();
  run(`
    MarketSync.ListProcessingCraftSets = function() return {} end
    MarketSync.SnapshotCraftRecipe = function(r) return r end
    MarketSync.GetThemeColor = function() return 0.1, 0.1, 0.1, 0.9 end
    MarketSync.CalculateGroundUpCraftCost = function(recipe, overrides, qty)
      overrides = overrides or {}
      local bronzeChoose = overrides[2841] ~= false
      return {
        outputQty = qty or 1,
        directCraftCost = 600,
        groundUpCost = 520,
        effectiveCost = bronzeChoose and 520 or 600,
        hasMissing = false,
        reagentsTree = {
          {
            itemID = 2841, name = "Bronze Bar", qty = 2,
            canCraft = true, chooseCraft = bronzeChoose,
            directTotalPrice = 600, craftTotalPrice = 520,
            effectiveTotalPrice = bronzeChoose and 520 or 600,
            subMats = {
              {
                itemID = 2770, name = "Copper Ore", qty = 1,
                canCraft = false, chooseCraft = false,
                directUnitPrice = 260, directTotalPrice = 260,
                effectiveUnitPrice = 260, effectiveTotalPrice = 260,
              },
            },
          },
          {
            itemID = 2592, name = "Wool Cloth", qty = 1,
            canCraft = false, chooseCraft = false,
            directUnitPrice = 240, directTotalPrice = 240,
            effectiveUnitPrice = 240, effectiveTotalPrice = 240,
          },
        },
      }
    end
    MarketSync.CalculateRecipeProfit = function(recipe, overrides, qty)
      local costData = MarketSync.CalculateGroundUpCraftCost(recipe, overrides, qty)
      return {
        costData = costData,
        outputPrice = 800, netRevenue = 760, vendorRevenue = 115,
        effectiveProfit = 760 - costData.effectiveCost, effectiveMarginPct = 30,
        vendorEffectiveProfit = 115 - costData.effectiveCost, vendorEffectiveMarginPct = -70,
      }
    end
    MarketSync.BuildCraftPurchasePlan = function(req)
      local buyUnits, providedUnits = 0, 0
      local sel = req and req.selectedBuys or {}
      if sel[2592] == false then providedUnits = providedUnits + 1 else buyUnits = buyUnits + 1 end
      return { estimatedBuyCost = buyUnits * 240, buyUnits = buyUnits, providedUnits = providedUnits }
    end
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    MarketSync.OpenCraftingTree({ name = "Whirring Bronze Gizmo", outputItemID = 4375, mats = {} })
    local f = MarketSyncCraftingTreeFrame
    assert(f and f:IsShown(), "Breakdown window must open")

    local hintText = f.treeHint and f.treeHint:GetText() or ""
    assert(hintText:find("Left-click", 1, true) and hintText:find("Right-click", 1, true) and hintText:find("Provide", 1, true),
      "Hint text must explain left-click Craft/Buy and right-click Provide, got: " .. tostring(hintText))

    local function visibleRows()
      local out = {}
      for _, r in ipairs(f.rowPool) do
        if r:IsShown() then out[#out + 1] = r end
      end
      return out
    end
    local function findRow(needle)
      for _, r in ipairs(visibleRows()) do
        if r.itemText and r.itemText:IsShown() and (r.itemText:GetText() or ""):find(needle, 1, true) then
          return r
        end
      end
    end

    -- No checkboxes should exist on any row
    for _, r in ipairs(visibleRows()) do
      assert(r.check == nil and r.buyCheck == nil and r.tierCheck == nil,
        "Breakdown rows must not have checkboxes")
    end

    -- Initially Bronze Bar is [CRAFT] and expanded so Copper Ore is visible
    local bronze = findRow("Bronze Bar")
    assert(bronze and bronze.itemText:GetText():find("[CRAFT]", 1, true), "Bronze Bar should start as [CRAFT]")
    assert(findRow("Copper Ore") ~= nil, "Copper Ore should be visible under expanded [CRAFT] Bronze Bar")

    -- Left-click Bronze Bar toggles it to [BUY AH] and collapses Copper Ore
    bronze.scripts.OnClick(bronze, "LeftButton")
    bronze = findRow("Bronze Bar")
    assert(bronze.itemText:GetText():find("[BUY AH]", 1, true), "Left-click craftable must toggle to [BUY AH]")
    assert(findRow("Copper Ore") == nil, "Switching Bronze Bar to Buy must hide its sub-materials")

    -- Left-click Bronze Bar again toggles back to [CRAFT] and re-expands Copper Ore
    bronze.scripts.OnClick(bronze, "LeftButton")
    bronze = findRow("Bronze Bar")
    assert(bronze.itemText:GetText():find("[CRAFT]", 1, true), "Second left-click craftable must toggle back to [CRAFT]")
    assert(findRow("Copper Ore") ~= nil, "Switching Bronze Bar back to Craft must show sub-materials")

    -- Right-click Bronze Bar marks it [PROVIDE] and collapses Copper Ore
    bronze.scripts.OnClick(bronze, "RightButton")
    bronze = findRow("Bronze Bar")
    assert(bronze.itemText:GetText():find("[PROVIDE]", 1, true), "Right-click craftable must mark [PROVIDE]")
    assert(f.selectedBuys[2841] == false, "Right-click must mark item as provided")
    assert(findRow("Copper Ore") == nil, "Marking craftable as Provide must hide sub-materials")

    -- Right-click Bronze Bar again restores it to [BUY AH]
    bronze.scripts.OnClick(bronze, "RightButton")
    bronze = findRow("Bronze Bar")
    assert(bronze.itemText:GetText():find("[BUY AH]", 1, true), "Second right-click must restore [BUY AH]")
    assert(f.selectedBuys[2841] == true, "Second right-click must clear Provide flag")

    -- Right-click raw material (Wool Cloth) toggles [PROVIDE], left-click restores [BUY AH]
    local wool = findRow("Wool Cloth")
    assert(wool.itemText:GetText():find("[BUY AH]", 1, true), "Wool Cloth should start as [BUY AH]")
    wool.scripts.OnClick(wool, "RightButton")
    wool = findRow("Wool Cloth")
    assert(wool.itemText:GetText():find("[PROVIDE]", 1, true), "Right-click raw material must mark [PROVIDE]")
    assert(f.selectedBuys[2592] == false)
    wool.scripts.OnClick(wool, "LeftButton")
    wool = findRow("Wool Cloth")
    assert(wool.itemText:GetText():find("[BUY AH]", 1, true), "Left-click provided raw material must restore [BUY AH]")
    assert(f.selectedBuys[2592] == true)

    -- Tier header action button toggles the tier between Craft Tier and Buy Tier
    local tierRow = visibleRows()[1]
    assert(tierRow.tierAction:IsShown() and tierRow.tierAction:GetText() == "Craft Tier",
      "Tier 1 action button should say 'Craft Tier' when Bronze Bar is Buy")
    tierRow.tierAction.scripts.OnClick(tierRow.tierAction, "LeftButton")
    bronze = findRow("Bronze Bar")
    assert(bronze.itemText:GetText():find("[CRAFT]", 1, true), "Clicking Craft Tier must switch Bronze Bar to [CRAFT]")
    assert(visibleRows()[1].tierAction:GetText() == "Buy Tier", "Tier 1 action button should flip to 'Buy Tier'")
  `);
});

test('Craft tab matches Shopping toolbar and Actions > Add Craft opens live-search recipe picker', () => {
  const { run } = createEnv();
  run(`
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame:Show()
    MarketSync.MainFrame = nil
    craftSets = {}
    MarketSync.ListProcessingCraftSets = function()
      local out = {}
      for _, v in pairs(craftSets) do out[#out + 1] = v end
      return out
    end
    MarketSync.UpsertProcessingCraftSet = function(name, itemIDs, checked, choices, selectedBuys, quantities, recipes)
      craftSets[name] = {
        name = name, itemIDs = itemIDs or {}, checked = checked or {},
        choices = choices or {}, selectedBuys = selectedBuys or {},
        quantities = quantities or {}, recipes = recipes or {},
      }
      return craftSets[name]
    end
    MarketSync.SnapshotCraftRecipe = function(r) return r end
    MarketSync.CalculateGroundUpCraftCost = function() return { reagentsTree = {} } end
    MarketSync.BuildCraftPurchasePlan = function() return { buys = {}, buyCount = 0, providedCount = 0 } end
    MarketSync.ExportCraftPurchasesToShoppingList = function() return true, 2, "Crafts Materials" end
    openedTree = nil
    MarketSync.OpenCraftingTree = function(recipe) openedTree = recipe end
    MarketSync.OpenCraftManager = function() end
    MarketSync.SearchCraftableRecipes = function(query)
      local catalog = {
        { itemID = 5507, name = "Ornate Spyglass", profession = "Engineering", known = true,
          recipe = { name = "Ornate Spyglass", outputItemID = 5507, mats = { { itemID = 4371, qty = 2 } } } },
        { itemID = 2841, name = "Bronze Bar", profession = "Intermediate", known = false,
          recipe = { name = "Bronze Bar", outputItemID = 2841, mats = { { itemID = 2840, qty = 1 } } } },
      }
      local q = string.lower(tostring(query or ""))
      local out = {}
      for _, e in ipairs(catalog) do
        if q == "" or string.lower(e.name):find(q, 1, true) or string.lower(e.profession):find(q, 1, true) then
          out[#out + 1] = e
        end
      end
      return out, #out
    end
  `);
  run(read('UI_AHSidecar.lua'), 'UI_AHSidecar.lua');
  run(`
    MarketSync.CreateAHSidecar(UIParent)
    MarketSync.AHSidecar.ShowFloating("craft")

    -- Toolbar matches Shopping layout: List Picker + Scan + Actions v in one parent bar
    assert(MarketSyncSidecarCraftPicker and MarketSyncSidecarCraftScan and MarketSyncSidecarCraftActions,
      "Craft tab must expose Picker, Scan, and Actions buttons matching Shopping tab")
    assert(MarketSyncSidecarCraftPicker:GetParent() == MarketSyncSidecarCraftScan:GetParent()
      and MarketSyncSidecarCraftScan:GetParent() == MarketSyncSidecarCraftActions:GetParent(),
      "Craft toolbar buttons must share one single compact control bar")
    assert(MarketSyncSidecarCraftScan:GetText() == "Scan", "Craft scan button must say Scan")
    assert(MarketSyncSidecarCraftActions:GetText() == "Actions v", "Craft actions button must say Actions v")

    -- Actions menu consolidates Add Craft..., Copy to Shopping, Open Craft Manager, New List..., Delete List
    MarketSyncSidecarCraftActions.scripts.OnClick(MarketSyncSidecarCraftActions, "LeftButton")
    local function findAction(label)
      for _, item in ipairs(menuEntries or {}) do
        if item.text == label then return item end
      end
    end
    local addCraft = findAction("Add Craft...")
    assert(addCraft and not addCraft.disabled, "Actions menu must include enabled Add Craft...")
    assert(findAction("Copy to Shopping"), "Actions menu must include Copy to Shopping")
    assert(findAction("Open Craft Manager"), "Actions menu must include Open Craft Manager")
    assert(findAction("New List..."), "Actions menu must include New List...")
    assert(findAction("Delete List"), "Actions menu must include Delete List")

    -- Opening Add Craft... pops up live-search recipe picker with icon + name + profession rows
    addCraft.func()
    local picker = MarketSyncSidecarCraftPickerFrame
    assert(picker and picker:IsShown(), "Add Craft... must open MarketSyncSidecarCraftPickerFrame")
    assert(#picker.results == 2, "Picker should list all matching recipes initially, got " .. #picker.results)
    assert(picker.rows[1]:IsShown() and picker.rows[1].icon:GetTexture() > 0, "Picker row must show item icon")
    assert((picker.rows[1].name:GetText() or ""):find("Ornate Spyglass", 1, true), "Picker row must show recipe name")
    assert((picker.rows[1].profText:GetText() or ""):find("Engineering", 1, true), "Picker row must show profession")

    -- Typing filters results live
    picker.searchBox:SetText("bronze")
    picker.searchBox.scripts.OnTextChanged(picker.searchBox)
    assert(#picker.results == 1 and picker.results[1].itemID == 2841, "Typing 'bronze' must filter to Bronze Bar")
    assert(picker.rows[1]:IsShown() and not picker.rows[2]:IsShown(), "Only matching rows should stay visible")

    -- Left-click adds the recipe to the active Craft list
    picker.rows[1].scripts.OnClick(picker.rows[1], "LeftButton")
    assert(craftSets["Crafts"] and craftSets["Crafts"].itemIDs[1] == 2841, "Clicking picker row must add recipe to Craft list")
    assert((picker.statusText:GetText() or ""):find("Added Bronze Bar", 1, true), "Picker must show add confirmation")

    -- Right-click adds recipe and opens Craft Breakdown
    picker.searchBox:SetText("spyglass")
    picker.searchBox.scripts.OnTextChanged(picker.searchBox)
    picker.rows[1].scripts.OnClick(picker.rows[1], "RightButton")
    assert(openedTree and openedTree.outputItemID == 5507, "Right-clicking picker row must open Craft Breakdown")
  `);
});

function assert(cond, msg) {
  if (!cond) throw new Error(msg || 'Assertion failed');
}

console.log(`All ${passed} craft sidecar & Forever button layout tests passed.`);
