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

test('Profession overlay and Breakdown show yield badges and min-max profit ranges for range-yield recipes', () => {
  const { run } = createEnv();
  run(`
    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame.CraftingPage = CreateFrame("Frame", nil, ProfessionsFrame)
    local sf = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    sf.OutputIcon = CreateFrame("Button", nil, sf)
    sf.OutputText = sf:CreateFontString()
    sf.Reagents = CreateFrame("Frame", nil, sf)
    sf.GetRecipeInfo = function() return { recipeID = 9100, name = "Coarse Dynamite", productID = 4365 } end
    sf.Init = function() end
    ProfessionsFrame.CraftingPage.SchematicForm = sf

    C_TradeSkillUI = {
      GetRecipeSchematic = function()
        return {
          outputItemID = 4365, quantityMin = 2, quantityMax = 4,
          reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 4364 } } } },
        }
      end,
    }
    MarketSync.ListProcessingCraftSets = function() return {} end
    MarketSync.SnapshotCraftRecipe = function(r) return r end
    MarketSync.GetThemeColor = function() return 0.1, 0.1, 0.1, 0.9 end
    MarketSync.BuildCraftPurchasePlan = function() return { estimatedBuyCost = 200, buyUnits = 1, providedUnits = 0 } end
    MarketSync.CalculateGroundUpCraftCost = function() return { reagentsTree = {} } end
    MarketSync.CalculateRecipeProfit = function()
      return {
        costData = {
          outputQty = 3, outputQtyMin = 2, outputQtyMax = 4, hasYieldRange = true,
          directCraftCost = 200, groundUpCost = 200, effectiveCost = 200,
          optimalSavings = 0, optimalSavingsPct = 0, hasMissing = false, reagentsTree = {},
        },
        outputPrice = 100, hasYieldRange = true, outputQtyMin = 2, outputQtyMax = 4,
        netRevenue = 285, netRevenueMin = 190, netRevenueMax = 380,
        groundUpProfit = 85, groundUpProfitMin = -10, groundUpProfitMax = 180,
        groundUpMarginPct = 42, groundUpMarginPctMin = -5, groundUpMarginPctMax = 90,
        effectiveProfit = 85, effectiveProfitMin = -10, effectiveProfitMax = 180,
        effectiveMarginPct = 42, effectiveMarginPctMin = -5, effectiveMarginPctMax = 90,
        vendorRevenue = 180, vendorRevenueMin = 120, vendorRevenueMax = 240,
        vendorGroundUpProfit = -20, vendorGroundUpProfitMin = -80, vendorGroundUpProfitMax = 40,
        vendorGroundUpMarginPct = -10, vendorGroundUpMarginPctMin = -40, vendorGroundUpMarginPctMax = 20,
        vendorEffectiveProfit = -20, vendorEffectiveProfitMin = -80, vendorEffectiveProfitMax = 40,
        vendorEffectiveMarginPct = -10, vendorEffectiveMarginPctMin = -40, vendorEffectiveMarginPctMax = 20,
      }
    end
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    local sf = ProfessionsFrame.CraftingPage.SchematicForm
    sf:Init()
    local info = MarketSyncCraftingInfoProfessionsFrame
    assert((info.costLabel:GetText() or ""):find("(x2-4)", 1, true),
      "Profession overlay To Craft must display yield range (x2-4), got: " .. tostring(info.costLabel:GetText()))
    local profitText = info.profitLabel:GetText() or ""
    assert(profitText:find("to", 1, true) and profitText:find("-5%", 1, true) and profitText:find("+90%", 1, true),
      "Profession overlay Auction profit must show min-max ROI range, got: " .. tostring(profitText))
    assert(profitText:find("-40%", 1, true) and profitText:find("+20%", 1, true),
      "Profession overlay Vendor profit must show min-max ROI range, got: " .. tostring(profitText))

    -- Hovering Forever infoFrame shows tooltip with Yield per Craft and range lines
    tipLines = {}
    GameTooltip.AddDoubleLine = function(_, left, right) tipLines[#tipLines + 1] = tostring(left) .. " " .. tostring(right) end
    info.scripts.OnEnter(info)
    local joined = table.concat(tipLines, "\\n")
    assert(joined:find("Yield per Craft: 2-4", 1, true) and joined:find("Net AH Sale Range:", 1, true),
      "Forever infoFrame hover tooltip must show Yield per Craft and Net AH Sale Range")

    -- Breakdown window shows Total Yield: 2-4 (never fractional 2.5/3) and profit range
    MarketSync.OpenCraftingTree(info.currentRecipe)
    local tree = MarketSyncCraftingTreeFrame
    assert((tree.subtitle:GetText() or ""):find("Total Yield: 2-4", 1, true),
      "Breakdown subtitle must show Total Yield: 2-4, got: " .. tostring(tree.subtitle:GetText()))
    assert((tree.sumProfit:GetText() or ""):find("-5%", 1, true) and (tree.sumProfit:GetText() or ""):find("+90%", 1, true),
      "Breakdown AH profit must show min-max profit range")
  `);
});

test('Left-clicking BUY in Craft tab searches AH without switching Sidecar away from Craft tab', () => {
  const { run } = createEnv();
  run(`
    local displayMode = "Sell"
    AuctionHouseFrame = CreateFrame("Frame", "AuctionHouseFrame")
    AuctionHouseFrame:Show()
    AuctionHouseFrame.Tabs = {
      [1] = CreateFrame("Button", nil, AuctionHouseFrame),
      [2] = CreateFrame("Button", nil, AuctionHouseFrame),
    }
    AuctionHouseFrame.Tabs[1].displayMode = "Buy"
    AuctionHouseFrame.Tabs[2].displayMode = "Sell"
    AuctionHouseFrame.AuctionsTab = CreateFrame("Button", nil, AuctionHouseFrame)
    AuctionHouseFrame.AuctionsTab.displayMode = "Auctions"
    AuctionHouseFrame.GetDisplayMode = function() return displayMode end
    AuctionHouseFrame.SetDisplayMode = function(_, mode) displayMode = mode end
    AuctionHouseFrame.Tabs[1].Click = function() AuctionHouseFrame:SetDisplayMode("Buy") end
    AuctionHouseFrame.SearchBar = {
      SearchBox = { SetText = function(self, t) self.text = t end },
      StartSearch = function(self) self.searched = self.SearchBox.text end,
    }
    -- Simulate AuctionHouse.lua's UpdateNativeSidecar hook
    hooksecurefunc(AuctionHouseFrame, "SetDisplayMode", function()
      local sidecar = MarketSync.AHSidecar
      local isBlizzardSell = displayMode == "Sell"
      if sidecar and sidecar.SetMode and not sidecar._preserveMode then
        if isBlizzardSell then
          sidecar.SetMode("sell")
        elseif sidecar.currentMode ~= "craft" then
          sidecar.SetMode("lists")
        end
      end
    end)
  `);
  run(read('UI_AHSidecar.lua'), 'UI_AHSidecar.lua');
  run(`
    MarketSync.CreateAHSidecar(AuctionHouseFrame)
    MarketSync.AHSidecar.SetMode("craft")
    assert(MarketSync.AHSidecar.currentMode == "craft")

    -- Triggering SearchInAuctionHouse from Craft tab switches AH to Buy and searches,
    -- while keeping the Sidecar on Craft
    assert(MarketSync.SearchInAuctionHouse("Copper Ore") == true)
    assert(AuctionHouseFrame:GetDisplayMode() == "Buy", "AH should switch to Buy tab for search")
    assert(AuctionHouseFrame.SearchBar.searched == "Copper Ore", "AH should search the clicked material")
    assert(MarketSync.AHSidecar.currentMode == "craft",
      "Sidecar must remain on Craft tab after left-clicking a BUY item, got: " .. tostring(MarketSync.AHSidecar.currentMode))

    -- Subsequent Buy displayMode updates (e.g. selecting a listing) also keep Craft active
    AuctionHouseFrame:SetDisplayMode("Buy")
    assert(MarketSync.AHSidecar.currentMode == "craft",
      "Subsequent Buy displayMode updates must keep Craft tab active")

    -- Switching AH to Sell still switches Sidecar to Bags ("sell"), and back to Buy switches Bags -> Shopping ("lists")
    AuctionHouseFrame:SetDisplayMode("Sell")
    assert(MarketSync.AHSidecar.currentMode == "sell", "Switching AH to Sell should switch Sidecar to Bags")
    AuctionHouseFrame:SetDisplayMode("Buy")
    assert(MarketSync.AHSidecar.currentMode == "lists", "Switching AH from Sell to Buy should switch Bags back to Shopping")
  `);
});

test('Saving Breakdown after clicking Optimal overwrites stale CRAFT overrides in existing Craft list', () => {
  const { run } = createEnv();
  run(`
    savedLists = {
      Crafts = {
        name = "Crafts",
        itemIDs = { 4382 },
        quantities = { [4382] = 10 },
        choices = { [2841] = true, [2840] = true, [3576] = true }, -- previously Craft All Raw
        selectedBuys = { [2840] = false }, -- previously marked Provide
        recipes = {},
      },
    }
    MarketSync.ListProcessingCraftSets = function() return { savedLists.Crafts } end
    MarketSync.SnapshotCraftRecipe = function(r) return r end
    MarketSync.GetThemeColor = function() return 0.1, 0.1, 0.1, 0.9 end
    MarketSync.BuildCraftPurchasePlan = function() return { estimatedBuyCost = 9170, buyUnits = 40, providedUnits = 0 } end
    MarketSync.SaveCraftRequest = function(listName, recipe, opts)
      local list = savedLists[listName]
      for k, v in pairs(opts.choices or {}) do list.choices[k] = v end
      for k, v in pairs(opts.selectedBuys or {}) do list.selectedBuys[k] = v end
      if opts.quantity then list.quantities[recipe.outputItemID] = opts.quantity end
      return list
    end
    MarketSync.CalculateGroundUpCraftCost = function(recipe, overrides, qty)
      overrides = overrides or {}
      local bronzeCraft = overrides[2841] ~= false
      -- Optimal: Copper Bar (2840) & Tin Bar (3576) are cheaper to BUY (chooseCraft = false unless explicitly true)
      local copperCraft = overrides[2840] == true
      local tinCraft = overrides[3576] == true
      return {
        outputQty = qty or 1, directCraftCost = 1000, groundUpCost = 900, effectiveCost = 900, hasMissing = false,
        reagentsTree = {
          {
            itemID = 2841, name = "Bronze Bar", qty = 20, canCraft = true, chooseCraft = bronzeCraft,
            directTotalPrice = 6360, craftTotalPrice = 4550, effectiveTotalPrice = 4550,
            subMats = {
              { itemID = 2840, name = "Copper Bar", qty = 10, canCraft = true, chooseCraft = copperCraft,
                directTotalPrice = 2000, craftTotalPrice = 2570, effectiveTotalPrice = 2000, subMats = {} },
              { itemID = 3576, name = "Tin Bar", qty = 10, canCraft = true, chooseCraft = tinCraft,
                directTotalPrice = 2550, craftTotalPrice = 2700, effectiveTotalPrice = 2550, subMats = {} },
            },
          },
        },
      }
    end
    MarketSync.CalculateRecipeProfit = function(recipe, overrides, qty)
      local c = MarketSync.CalculateGroundUpCraftCost(recipe, overrides, qty)
      return { costData = c, outputPrice = 1100, netRevenue = 10450, vendorRevenue = 6000,
        effectiveProfit = 1450, effectiveMarginPct = 20, vendorEffectiveProfit = -3000, vendorEffectiveMarginPct = -35 }
    end
    ToggleDropDownMenu = nil -- force direct SaveRequest(f.craftListName) on btnCraftList click
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    local recipe = { name = "Bronze Framework", outputItemID = 4382, mats = { { itemID = 2841, qty = 2 } } }
    MarketSync.OpenCraftingTree(recipe, nil, savedLists.Crafts)
    local f = MarketSyncCraftingTreeFrame

    -- Click Optimal button (clears f.userOverrides = {}, Copper Bar & Tin Bar resolve to BUY)
    local btnOptimal = nil
    for _, fr in ipairs(frames) do
      if fr.GetText and fr:GetText() == "Optimal" then btnOptimal = fr; break end
    end
    assert(btnOptimal, "Optimal button not found")
    btnOptimal.scripts.OnClick(btnOptimal, "LeftButton")

    -- Click Copper Bar to restore from Provide to Buy (left-click toggles craft, left-click again = buy)
    f.selectedBuys[2840] = true
    f:RefreshTree()

    -- Click Save Craft...
    f.btnCraftList.scripts.OnClick(f.btnCraftList, "LeftButton")

    assert(savedLists.Crafts.choices[2841] == true, "Bronze Bar must remain CRAFT (true)")
    assert(savedLists.Crafts.choices[2840] == false,
      "Copper Bar must be overwritten to BUY (false), got: " .. tostring(savedLists.Crafts.choices[2840]))
    assert(savedLists.Crafts.choices[3576] == false,
      "Tin Bar must be overwritten to BUY (false), got: " .. tostring(savedLists.Crafts.choices[3576]))
    assert(savedLists.Crafts.selectedBuys[2840] == true,
      "Copper Bar Provide flag must be overwritten to Buy (true)")
  `);
});

test('GetRecipeProfitArrowTier maps ROI % boundaries to 1-3 green up or red down arrows', () => {
  const { run } = createEnv();
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    local cases = {
      { nil, 0, 0 }, { 0, 0, 0 }, { 0.4, 0, 0 },
      { 1, 1, 1 }, { 19, 1, 1 },
      { 20, 2, 1 }, { 49, 2, 1 },
      { 50, 3, 1 }, { 250, 3, 1 },
      { -1, 1, -1 }, { -19, 1, -1 },
      { -20, 2, -1 }, { -49, 2, -1 },
      { -50, 3, -1 }, { -95, 3, -1 },
    }
    for _, c in ipairs(cases) do
      local tier, dir = MarketSync.GetRecipeProfitArrowTier(c[1])
      assert(tier == c[2] and dir == c[3],
        string.format("ROI %s expected (%d,%d), got (%d,%d)", tostring(c[1]), c[2], c[3], tier, dir))
    end
  `);
});

test('Modern recipe list shows direct-AH arrows, hover profit tooltip, and toggleable Gold/ROI right text', () => {
  const { run } = createEnv();
  run(`
    local tooltipLines = {}
    GameTooltip.SetOwner = function(self, owner, anchor) self.owner = owner; self.anchor = anchor; tooltipLines = {} end
    GameTooltip.SetText = function(self, text) tooltipLines[#tooltipLines + 1] = tostring(text) end
    GameTooltip.AddDoubleLine = function(self, l, r) tooltipLines[#tooltipLines + 1] = tostring(l) .. " " .. tostring(r) end
    GameTooltip.AddLine = function(self, l) tooltipLines[#tooltipLines + 1] = tostring(l) end
    GameTooltip.Show = function(self) self.shown = true end
    GameTooltip.Hide = function(self) self.shown = false end

    local function makeRow(nodeData, topology)
      local r = CreateFrame("Button", nil, UIParent)
      r.Label = r:CreateFontString()
      r.Label:SetPoint("LEFT", r, "LEFT", 22, 0)
      r.Label:SetPoint("RIGHT", r, "RIGHT", -8, 0)
      if nodeData and nodeData.recipeInfo then
        r.SkillUps = CreateFrame("Frame", nil, r)
        if topology == "independent" then
          r.SkillUps:SetPoint("LEFT", r, "LEFT", 4, 0)
        else
          -- Blizzard ProfessionsTemplates.xml topology: SkillUps RIGHT anchored to Label LEFT
          r.SkillUps:SetPoint("RIGHT", r.Label, "LEFT", -2, 0)
        end
      end
      r.GetElementData = function() return { GetData = function() return nodeData end } end
      r.clicked = 0
      r.Click = function(self) self.clicked = self.clicked + 1 end
      return r
    end

    -- Capture texture vertex color & texcoord calls
    local origCreate = CreateFrame
    local function patchTex(tex)
      tex.SetTexCoord = function(self, ...) self.texCoord = { ... } end
      tex.SetVertexColor = function(self, ...) self.vertexColor = { ... } end
      return tex
    end
    local origMT = getmetatable(UIParent).__index
    local wrappedRowRows = {}

    rowHeader = makeRow({ categoryInfo = { categoryID = 1, name = "Scopes" } })
    rowProfit3 = makeRow({ recipeInfo = { recipeID = 101, name = "Standard Scope", productID = 4406 } }, "relative")
    rowLoss2 = makeRow({ recipeInfo = { recipeID = 102, name = "Ornate Spyglass", productID = 5507 } }, "independent")
    rowMissing = makeRow({ recipeInfo = { recipeID = 103, name = "Missing Reagent Craft", productID = 4382 } }, "relative")
    rowEnchant = makeRow({ recipeInfo = { recipeID = 104, name = "Enchant Weapon - Fiery", productID = nil } }, "relative")
    allRows = { rowHeader, rowProfit3, rowLoss2, rowMissing, rowEnchant }

    for _, r in ipairs(allRows) do
      local origCT = r.CreateTexture
      r.CreateTexture = function(self, ...) return patchTex(origCT(self, ...)) end
    end
    -- Also patch child buttons' CreateTexture
    local baseCreateFrame = CreateFrame
    CreateFrame = function(...)
      local f = baseCreateFrame(...)
      local origCT = f.CreateTexture
      f.CreateTexture = function(self, ...) return patchTex(origCT(self, ...)) end
      return f
    end

    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame.CraftingPage = CreateFrame("Frame", nil, ProfessionsFrame)
    local sf = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    sf.OutputIcon = CreateFrame("Button", nil, sf)
    sf.Reagents = CreateFrame("Frame", nil, sf)
    sf.GetRecipeInfo = function() return { recipeID = 101, name = "Standard Scope", productID = 4406 } end
    sf.Init = function() end
    ProfessionsFrame.CraftingPage.SchematicForm = sf
    ScrollBoxListMixin = { Event = { OnUpdate = "OnUpdate", OnAcquiredFrame = "OnAcquiredFrame" } }
    local scrollBoxCallbacks = {}
    local scrollBox = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    scrollBox.ForEachFrame = function(self, fn) for _, r in ipairs(allRows) do fn(r) end end
    scrollBox.RegisterCallback = function(self, ev, fn) scrollBoxCallbacks[ev] = fn end
    ProfessionsFrame.CraftingPage.RecipeList = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    ProfessionsFrame.CraftingPage.RecipeList.ScrollBox = scrollBox

    C_TradeSkillUI = {
      GetRecipeSchematic = function(recipeID)
        local outMap = { [101] = 4406, [102] = 5507, [103] = 4382, [104] = nil }
        return {
          outputItemID = outMap[recipeID], quantityMin = 1, quantityMax = 1,
          reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 2841 } } } },
        }
      end,
    }

    MarketSync.CalculateRecipeProfit = function(recipe)
      if recipe.recipeIndex == 101 then
        -- +65% direct ROI -> 3 green up arrows, +2g 40s
        return {
          costData = { directCraftCost = 36000, groundUpCost = 30000, optimalSavings = 6000, optimalSavingsPct = 16, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
          outputPrice = 63158, netRevenue = 60000,
          directProfit = 24000, directMarginPct = 65,
          groundUpProfit = 30000, groundUpMarginPct = 100,
          vendorRevenue = 5000, vendorDirectProfit = -31000, vendorDirectMarginPct = -86,
          vendorGroundUpProfit = -25000, vendorGroundUpMarginPct = -83,
        }
      elseif recipe.recipeIndex == 102 then
        -- Direct AH is -30% loss, even though Ground-Up is +40% profit -> must use Direct AH (-30% = 2 red down arrows)
        return {
          costData = { directCraftCost = 10000, groundUpCost = 5000, optimalSavings = 5000, optimalSavingsPct = 50, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
          outputPrice = 7368, netRevenue = 7000,
          directProfit = -3000, directMarginPct = -30,
          groundUpProfit = 2000, groundUpMarginPct = 40,
          vendorRevenue = 0,
        }
      elseif recipe.recipeIndex == 103 then
        return {
          costData = { directCraftCost = 5000, groundUpCost = 5000, optimalSavings = 0, hasMissingDirect = true, hasMissing = true, outputQty = 1 },
          outputPrice = 10000, netRevenue = 9500, directProfit = 4500, directMarginPct = 90,
        }
      else
        return {
          costData = { directCraftCost = 5000, groundUpCost = 5000, optimalSavings = 0, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
          outputPrice = 0, netRevenue = 0, directProfit = -5000, directMarginPct = -100,
        }
      end
    end

    -- Default settings: Arrows ON, Gold OFF, ROI OFF
    MarketSyncDB.ShowRecipeListArrows = true
    MarketSyncDB.ShowRecipeListGold = false
    MarketSyncDB.ShowRecipeListROI = false
    tooltipLinesRef = function() return tooltipLines end
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    ProfessionsFrame.CraftingPage.SchematicForm:Init()

    -- Category header has no arrow and no profit text
    assert(not rowHeader._msArrowBtn or not rowHeader._msArrowBtn:IsShown(), "Header row must not show arrows")
    assert(not rowHeader._msProfitText or not rowHeader._msProfitText:IsShown(), "Header row must not show profit text")

    -- Missing direct reagent & enchant stay blank
    assert(not rowMissing._msArrowBtn or not rowMissing._msArrowBtn:IsShown(), "Missing direct reagent must hide arrows")
    assert(not rowEnchant._msArrowBtn or not rowEnchant._msArrowBtn:IsShown(), "Enchant with no output item must hide arrows")

    -- High profit row: 3 green up arrows at far left edge (x=0), shifting Label/SkillUps right by +12 without drift
    assert(rowProfit3._msArrowBtn and rowProfit3._msArrowBtn:IsShown(), "Profitable row must show arrow button")
    local ap, arel, arp, ax = rowProfit3._msArrowBtn:GetPoint(1)
    assert(ap == "LEFT" and arel == rowProfit3 and ax == 0, "Arrow button must sit at row left edge (x=0), got " .. tostring(ax))
    local function latestLeftX(region)
      for i = region:GetNumPoints(), 1, -1 do
        local p, _, _, x = region:GetPoint(i)
        if p == "LEFT" then return x end
      end
    end
    assert(latestLeftX(rowProfit3.Label) == 34, "Relative-SkillUps row Label must shift +12px (22 -> 34), got " .. tostring(latestLeftX(rowProfit3.Label)))
    assert(latestLeftX(rowLoss2.SkillUps) == 16 and latestLeftX(rowLoss2.Label) == 34,
      "Independent-SkillUps row must shift both SkillUps (4 -> 16) and Label (22 -> 34)")
    -- Repeated refresh must not accumulate drift
    MarketSync.RefreshCraftingInfoUI()
    assert(latestLeftX(rowProfit3.Label) == 34 and latestLeftX(rowLoss2.SkillUps) == 16,
      "Repeated ScrollBox refresh must not cumulatively drift shifted anchors")
    assert(rowProfit3._msArrowBtn.msTier == 3 and rowProfit3._msArrowBtn.msDir == 1, "Expected 3 green up arrows")
    local shownChevs = 0
    for i = 1, 3 do if rowProfit3._msArrowBtn.chevrons[i]:IsShown() then shownChevs = shownChevs + 1 end end
    assert(shownChevs == 3, "All 3 chevrons must be shown for >=50% ROI, got " .. shownChevs)
    assert(rowProfit3._msArrowBtn.chevrons[1].texCoord[3] == 0 and rowProfit3._msArrowBtn.chevrons[1].texCoord[4] == 1,
      "Upward arrow must use upright texcoords")
    assert(rowProfit3._msProfitText and not rowProfit3._msProfitText:IsShown(), "Gold/ROI text must be hidden by default")

    -- Loss row uses Direct AH (-30% -> 2 red down arrows) NOT Ground-Up (+40%)
    assert(rowLoss2._msArrowBtn and rowLoss2._msArrowBtn:IsShown(), "Loss row must show arrow button")
    assert(rowLoss2._msArrowBtn.msTier == 2 and rowLoss2._msArrowBtn.msDir == -1,
      "Loss row must use direct AH basis (-30% => tier 2, dir -1), got tier=" .. tostring(rowLoss2._msArrowBtn.msTier) .. " dir=" .. tostring(rowLoss2._msArrowBtn.msDir))
    local shownLossChevs = 0
    for i = 1, 3 do if rowLoss2._msArrowBtn.chevrons[i]:IsShown() then shownLossChevs = shownLossChevs + 1 end end
    assert(shownLossChevs == 2, "Expected 2 chevrons for -30% ROI, got " .. shownLossChevs)
    assert(rowLoss2._msArrowBtn.chevrons[1].texCoord[3] == 1 and rowLoss2._msArrowBtn.chevrons[1].texCoord[4] == 0,
      "Red downward arrow must flip vertically")

    -- Hovering arrow shows profit detail tooltip for that specific recipe
    rowProfit3._msArrowBtn.scripts.OnEnter(rowProfit3._msArrowBtn)
    assert(GameTooltip.shown == true, "Hovering arrow must show GameTooltip")
    local joined = table.concat(tooltipLinesRef(), "\\n")
    assert(joined:find("Standard Scope", 1, true), "Tooltip must include recipe name")
    assert(joined:find("Direct Craft Cost (AH):", 1, true), "Tooltip must show Direct Craft Cost (AH)")
    assert(joined:find("Direct AH Profit:", 1, true), "Tooltip must show Direct AH Profit")
    assert(joined:find("Basis: Direct AH material cost.", 1, true), "Tooltip must state direct AH basis")

    -- Clicking arrow forwards click to parent row
    rowProfit3._msArrowBtn.scripts.OnClick(rowProfit3._msArrowBtn, "LeftButton")
    assert(rowProfit3.clicked == 1, "Clicking arrow button must forward click to parent row")

    -- Toggle Gold ON only
    MarketSyncDB.ShowRecipeListGold = true
    MarketSyncDB.ShowRecipeListROI = false
    MarketSync.RefreshCraftingInfoUI()
    assert(rowProfit3._msProfitText:IsShown(), "Gold text must show when enabled")
    local goldOnly = rowProfit3._msProfitText:GetText()
    assert(goldOnly:find("+2g 40s", 1, true) and not goldOnly:find("%", 1, true), "Gold-only text mismatch: " .. goldOnly)

    -- Toggle ROI ON only, Arrows OFF
    MarketSyncDB.ShowRecipeListArrows = false
    MarketSyncDB.ShowRecipeListGold = false
    MarketSyncDB.ShowRecipeListROI = true
    MarketSync.RefreshCraftingInfoUI()
    assert(not rowProfit3._msArrowBtn:IsShown(), "Arrows must hide when ShowRecipeListArrows is false")
    assert(rowProfit3._msProfitText:IsShown(), "ROI text must show when enabled")
    local roiOnly = rowProfit3._msProfitText:GetText()
    assert(roiOnly:find("+65%", 1, true) and not roiOnly:find("2g", 1, true), "ROI-only text mismatch: " .. roiOnly)

    -- Toggle both Gold + ROI ON
    MarketSyncDB.ShowRecipeListGold = true
    MarketSyncDB.ShowRecipeListROI = true
    MarketSync.RefreshCraftingInfoUI()
    local both = rowProfit3._msProfitText:GetText()
    assert(both:find("+2g 40s", 1, true) and both:find("+65%", 1, true), "Gold+ROI text mismatch: " .. both)

    -- Turning all 3 OFF hides everything and restores label & SkillUps layout
    MarketSyncDB.ShowRecipeListArrows = false
    MarketSyncDB.ShowRecipeListGold = false
    MarketSyncDB.ShowRecipeListROI = false
    MarketSync.RefreshCraftingInfoUI()
    assert(not rowProfit3._msArrowBtn:IsShown(), "Arrows must stay hidden")
    assert(not rowProfit3._msProfitText:IsShown(), "Profit text must hide when Gold and ROI are off")
    assert(latestLeftX(rowProfit3.Label) == 22, "Disabling arrows must restore Label X back to 22, got " .. tostring(latestLeftX(rowProfit3.Label)))
    assert(latestLeftX(rowLoss2.SkillUps) == 4 and latestLeftX(rowLoss2.Label) == 22,
      "Disabling arrows must restore independent SkillUps and Label X back to original positions")
  `);
});

test('Classic TradeSkillFrame recipe list decorates recipe rows and skips category headers', () => {
  const { run } = createEnv();
  run(`
    TradeSkillFrame = CreateFrame("Frame", "TradeSkillFrame")
    TradeSkillFrame:SetWidth(380)
    TRADE_SKILLS_DISPLAYED = 2
    TradeSkillSkill1 = CreateFrame("Button", "TradeSkillSkill1", TradeSkillFrame)
    TradeSkillSkill2 = CreateFrame("Button", "TradeSkillSkill2", TradeSkillFrame)
    TradeSkillSkill1.fs = TradeSkillSkill1:CreateFontString()
    TradeSkillSkill1.GetFontString = function(self) return self.fs end
    TradeSkillSkill2.fs = TradeSkillSkill2:CreateFontString()
    TradeSkillSkill2.GetFontString = function(self) return self.fs end

    GetTradeSkillSelectionIndex = function() return 2 end
    GetTradeSkillInfo = function(idx)
      if idx == 1 then return "Parts", "header" end
      if idx == 2 then return "Copper Modulator", "optimal" end
    end
    GetTradeSkillNumReagents = function(idx) return idx == 2 and 1 or 0 end
    GetTradeSkillItemLink = function(idx) return idx == 2 and "|Hitem:4363|h[Copper Modulator]|h" or nil end
    GetTradeSkillReagentItemLink = function() return "|Hitem:2840|h[Copper Bar]|h" end
    GetTradeSkillReagentInfo = function() return "Copper Bar", nil, 2 end
    GetTradeSkillNumMade = function() return 1, 1 end
    TradeSkillFrame_SetSelection = function() end
    TradeSkillFrame_Update = function() end
    hooksecurefunc = function(tbl, key, fn)
      if type(tbl) == "string" then
        local orig = _G[tbl]
        _G[tbl] = function(...) local r = orig and orig(...); key(...); return r end
      elseif type(tbl) == "table" then
        local orig = tbl[key]
        tbl[key] = function(...) local r = orig and orig(...); fn(...); return r end
      end
    end

    MarketSync.CalculateRecipeProfit = function()
      return {
        costData = { directCraftCost = 200, groundUpCost = 200, optimalSavings = 0, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
        outputPrice = 260, netRevenue = 247, directProfit = 47, directMarginPct = 23,
        groundUpProfit = 47, groundUpMarginPct = 23, vendorRevenue = 50,
        vendorDirectProfit = -150, vendorDirectMarginPct = -75,
        vendorGroundUpProfit = -150, vendorGroundUpMarginPct = -75,
      }
    end
    MarketSyncDB.ShowRecipeListArrows = true
    MarketSyncDB.ShowRecipeListGold = true
    MarketSyncDB.ShowRecipeListROI = false
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    TradeSkillFrame_Update()
    assert(not TradeSkillSkill1._msArrowBtn or not TradeSkillSkill1._msArrowBtn:IsShown(),
      "Classic header row must not show profit arrows")
    assert(TradeSkillSkill2._msArrowBtn and TradeSkillSkill2._msArrowBtn:IsShown(),
      "Classic recipe row must show profit arrows")
    assert(TradeSkillSkill2._msArrowBtn.msTier == 2 and TradeSkillSkill2._msArrowBtn.msDir == 1,
      "Classic recipe row +23% ROI must show 2 green up arrows")
    assert(TradeSkillSkill2._msProfitText and TradeSkillSkill2._msProfitText:IsShown()
      and TradeSkillSkill2._msProfitText:GetText():find("+47c", 1, true),
      "Classic recipe row must show compact gold profit when enabled")
  `);
});

test('Recipe list hides right-edge Gold/ROI text whenever spell name or craft quantity [N] would overlap', () => {
  const { run } = createEnv();
  run(`
    local function stripColors(s)
      return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    end
    local function attachMetrics(fs, fixedWidth)
      fs.GetUnboundedStringWidth = function(self)
        if fixedWidth then return fixedWidth end
        return #stripColors(self:GetText()) * 6
      end
      fs.GetStringWidth = fs.GetUnboundedStringWidth
      fs.GetObjectType = function() return "FontString" end
      return fs
    end

    local function makeMeasuredRow(recipeID, name, labelWidth, countText, countWidth, numAvail)
      local r = CreateFrame("Button", nil, UIParent)
      r:SetWidth(250)
      r.Label = attachMetrics(r:CreateFontString(), labelWidth)
      r.Label:SetText(name)
      r.Label:SetPoint("LEFT", r, "LEFT", 22, 0)
      r.Label:SetPoint("RIGHT", r, "RIGHT", -8, 0)
      r.Label.cleared = 0
      r.Label.widthCalls = 0
      local origClear = r.Label.ClearAllPoints
      r.Label.ClearAllPoints = function(self) self.cleared = self.cleared + 1; return origClear(self) end
      local origSetW = r.Label.SetWidth
      r.Label.SetWidth = function(self, w) self.widthCalls = self.widthCalls + 1; return origSetW(self, w) end
      r.SkillUps = CreateFrame("Frame", nil, r)
      r.SkillUps:SetPoint("RIGHT", r.Label, "LEFT", -2, 0)
      if countText then
        r.Count = attachMetrics(r:CreateFontString(), countWidth or 24)
        r.Count:SetText(countText)
        r.Count:Show()
      end
      local origCFS = r.CreateFontString
      r.CreateFontString = function(self, ...)
        return attachMetrics(origCFS(self, ...), nil)
      end
      r.GetElementData = function()
        return { GetData = function() return { recipeInfo = { recipeID = recipeID, name = name, productID = 5000 + recipeID, numAvailable = numAvail } } end }
      end
      return r
    end

    rowShort = makeMeasuredRow(201, "Bronze Tube", 70, nil, nil, 0)
    rowLong = makeMeasuredRow(202, "Handful of Copper Bolts", 150, nil, nil, 0)
    rowWithCount = makeMeasuredRow(203, "Coarse Blasting Powder", 120, "[10]", 24, 10)
    rowNumAvailOnly = makeMeasuredRow(204, "Rough Blasting Powder", 118, nil, nil, 11)
    measuredRows = { rowShort, rowLong, rowWithCount, rowNumAvailOnly }

    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame.CraftingPage = CreateFrame("Frame", nil, ProfessionsFrame)
    local sf = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    sf.OutputIcon = CreateFrame("Button", nil, sf)
    sf.Reagents = CreateFrame("Frame", nil, sf)
    sf.GetRecipeInfo = function() return { recipeID = 201, name = "Bronze Tube", productID = 5201 } end
    sf.Init = function() end
    ProfessionsFrame.CraftingPage.SchematicForm = sf

    local scrollBox = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    scrollBox.ForEachFrame = function(self, fn) for _, r in ipairs(measuredRows) do fn(r) end end
    scrollBox.RegisterCallback = function() end
    ProfessionsFrame.CraftingPage.RecipeList = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    ProfessionsFrame.CraftingPage.RecipeList.ScrollBox = scrollBox

    C_TradeSkillUI = {
      GetRecipeSchematic = function(recipeID)
        return {
          outputItemID = 5000 + recipeID, quantityMin = 1, quantityMax = 1,
          reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 2841 } } } },
        }
      end,
    }
    MarketSync.CalculateRecipeProfit = function()
      return {
        costData = { directCraftCost = 36000, groundUpCost = 36000, optimalSavings = 0, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
        outputPrice = 63158, netRevenue = 60000,
        directProfit = 24000, directMarginPct = 65,
        groundUpProfit = 24000, groundUpMarginPct = 65,
        vendorRevenue = 0,
      }
    end

    MarketSyncDB.ShowRecipeListArrows = true
    MarketSyncDB.ShowRecipeListGold = true
    MarketSyncDB.ShowRecipeListROI = true
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    ProfessionsFrame.CraftingPage.SchematicForm:Init()

    -- Short row fits cleanly: 34 + 70 + 8 = 112 <= 250 - 6 - 84 = 160
    assert(rowShort._msProfitText:IsShown(), "Short recipe row with plenty of room must show Gold + ROI")
    assert(rowShort._msArrowBtn:IsShown(), "Short recipe row must still show left profit arrow")

    -- Long spell name would collide with Gold + ROI -> hide right text, keep left arrow and NEVER touch Label width/ClearAllPoints
    assert(not rowLong._msProfitText:IsShown(), "Long recipe row must hide overlapping Gold + ROI text")
    assert(rowLong._msArrowBtn:IsShown(), "Long recipe row must keep its left profit arrow and tooltip")
    assert(rowLong.Label.cleared == 0 and rowLong.Label.widthCalls == 0,
      "Hiding overlapping Gold/ROI text must never clear or shrink the recipe Label")

    -- Medium spell name + [10] craft quantity collides with Gold + ROI -> hide right text, keep left arrow and intact Label
    assert(not rowWithCount._msProfitText:IsShown(),
      "Row where craftable quantity [10] would overlap Gold + ROI must hide right text")
    assert(rowWithCount._msArrowBtn:IsShown(), "Row with [10] must keep its left profit arrow")
    assert(rowWithCount.Label.cleared == 0 and rowWithCount.Label.widthCalls == 0,
      "Hiding overlapping Gold/ROI text on [10] row must never collapse recipe Label")

    -- Row with numAvailable=11 but no row.Count property (e.g. nested/custom Forever count badge) must still hide overlapping Gold + ROI
    assert(not rowNumAvailOnly._msProfitText:IsShown(),
      "Row with recipeInfo.numAvailable=11 must reserve badge width and hide overlapping Gold + ROI")
    assert(rowNumAvailOnly._msArrowBtn:IsShown(), "Row with numAvailable=11 must keep its left profit arrow")

    -- Switch to narrower ROI-only (+65%, 24px wide): now Coarse Blasting Powder [10] fits cleanly!
    MarketSyncDB.ShowRecipeListGold = false
    MarketSyncDB.ShowRecipeListROI = true
    MarketSync.RefreshCraftingInfoUI()
    assert(rowWithCount._msProfitText:IsShown() and rowWithCount._msProfitText:GetText():find("+65%", 1, true),
      "Narrower ROI-only text must show cleanly once it fits beside [10] without overlapping")
  `);
});

test('Colorblind mode switches profit/loss arrow RGB and Gold/ROI hex colors live across all deficiency modes', () => {
  const { run } = createEnv();
  const configSrc = read('Config.lua');
  const cbStart = configSrc.indexOf('-- ACCESSIBILITY: COLORBLIND PROFIT / LOSS PALETTES');
  assert(cbStart > 0, 'Config.lua must define colorblind section');
  const cbEnd = configSrc.indexOf('function MarketSync.IsNeutralAH', cbStart);
  run(cbEnd > cbStart ? configSrc.slice(cbStart, cbEnd) : configSrc.slice(cbStart), 'Config colorblind helpers');
  run(`
    local function patchTex(tex)
      tex.SetTexCoord = function(self, ...) self.texCoord = { ... } end
      tex.SetVertexColor = function(self, ...) self.vertexColor = { ... } end
      return tex
    end
    local baseCreateFrame = CreateFrame
    CreateFrame = function(...)
      local f = baseCreateFrame(...)
      local origCT = f.CreateTexture
      f.CreateTexture = function(self, ...) return patchTex(origCT(self, ...)) end
      return f
    end

    local function makeRow(id, name)
      local r = CreateFrame("Button", nil, UIParent)
      r.Label = r:CreateFontString()
      r.Label:SetPoint("LEFT", r, "LEFT", 22, 0)
      r.SkillUps = CreateFrame("Frame", nil, r)
      r.SkillUps:SetPoint("RIGHT", r.Label, "LEFT", -2, 0)
      r.GetElementData = function() return { GetData = function() return { recipeInfo = { recipeID = id, name = name, productID = 6000 + id } } end } end
      return r
    end
    rowGain = makeRow(301, "Gain Craft")
    rowLoss = makeRow(302, "Loss Craft")
    cbRows = { rowGain, rowLoss }

    ProfessionsFrame = CreateFrame("Frame", "ProfessionsFrame")
    ProfessionsFrame.CraftingPage = CreateFrame("Frame", nil, ProfessionsFrame)
    local sf = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    sf.OutputIcon = CreateFrame("Button", nil, sf)
    sf.Reagents = CreateFrame("Frame", nil, sf)
    sf.GetRecipeInfo = function() return { recipeID = 301, name = "Gain Craft", productID = 6301 } end
    sf.Init = function() end
    ProfessionsFrame.CraftingPage.SchematicForm = sf

    local scrollBox = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    scrollBox.ForEachFrame = function(self, fn) for _, r in ipairs(cbRows) do fn(r) end end
    scrollBox.RegisterCallback = function() end
    ProfessionsFrame.CraftingPage.RecipeList = CreateFrame("Frame", nil, ProfessionsFrame.CraftingPage)
    ProfessionsFrame.CraftingPage.RecipeList.ScrollBox = scrollBox

    C_TradeSkillUI = {
      GetRecipeSchematic = function(recipeID)
        return {
          outputItemID = 6000 + recipeID, quantityMin = 1, quantityMax = 1,
          reagentSlotSchematics = { { quantityRequired = 1, reagents = { { itemID = 2841 } } } },
        }
      end,
    }
    MarketSync.CalculateRecipeProfit = function(recipe)
      local gain = recipe.recipeIndex == 301
      return {
        costData = { directCraftCost = 1000, groundUpCost = 1000, optimalSavings = 0, hasMissingDirect = false, hasMissing = false, outputQty = 1 },
        outputPrice = gain and 2000 or 500, netRevenue = gain and 1900 or 475,
        directProfit = gain and 900 or -525, directMarginPct = gain and 90 or -52,
        groundUpProfit = gain and 900 or -525, groundUpMarginPct = gain and 90 or -52,
        vendorRevenue = 0,
      }
    end
    MarketSyncDB.ShowRecipeListArrows = true
    MarketSyncDB.ShowRecipeListGold = true
    MarketSyncDB.ShowRecipeListROI = true
  `);
  run(read('UI_CraftingInfo.lua'), 'UI_CraftingInfo.lua');
  run(`
    ProfessionsFrame.CraftingPage.SchematicForm:Init()

    -- Default ("off"): green gain, red loss
    assert(MarketSync.GetActiveColorblindMode() == "off")
    assert(rowGain._msProfitText:GetText():find("|cff33f24d", 1, true), "Default gain must be green")
    assert(rowLoss._msProfitText:GetText():find("|cffff4040", 1, true), "Default loss must be red")

    -- Protanopia (Red-Blind): blue gain (#4da6ff), amber loss (#ffb000)
    assert(MarketSync.SetColorblindMode("protanopia") == true)
    assert(rowGain._msProfitText:GetText():find("|cff4da6ff", 1, true), "Protanopia gain must be blue")
    assert(rowLoss._msProfitText:GetText():find("|cffffb000", 1, true), "Protanopia loss must be amber")
    assert(math.abs(rowGain._msArrowBtn.chevrons[1].vertexColor[3] - 1.0) < 0.01, "Protanopia gain arrow must be blue RGB")
    assert(math.abs(rowLoss._msArrowBtn.chevrons[1].vertexColor[1] - 1.0) < 0.01 and math.abs(rowLoss._msArrowBtn.chevrons[1].vertexColor[2] - 0.69) < 0.02,
      "Protanopia loss arrow must be amber RGB")

    -- Deuteranopia (Green-Blind): sky blue (#56b4e9) vs vermilion (#e66100)
    assert(MarketSync.SetColorblindMode("deuteranopia") == true)
    assert(rowGain._msProfitText:GetText():find("|cff56b4e9", 1, true), "Deuteranopia gain must be sky blue")
    assert(rowLoss._msProfitText:GetText():find("|cffe66100", 1, true), "Deuteranopia loss must be vermilion")

    -- Tritanopia (Blue-Yellow): cyan (#00e5e5) vs coral (#ff4d6d)
    assert(MarketSync.SetColorblindMode("tritanopia") == true)
    assert(rowGain._msProfitText:GetText():find("|cff00e5e5", 1, true), "Tritanopia gain must be cyan")
    assert(rowLoss._msProfitText:GetText():find("|cffff4d6d", 1, true), "Tritanopia loss must be coral")

    -- High Contrast Monochrome (Achromatopsia): white (#ffffff) vs grey (#8c8c8c)
    assert(MarketSync.SetColorblindMode("achromatopsia") == true)
    assert(rowGain._msProfitText:GetText():find("|cffffffff", 1, true), "Achromatopsia gain must be white")
    assert(rowLoss._msProfitText:GetText():find("|cff8c8c8c", 1, true), "Achromatopsia loss must be grey")

    -- Auto follows WoW's colorblindSimulator CVar (1=protanopia, 2=deuteranopia, 3=tritanopia, 0=off)
    local simVal = "2"
    GetCVar = function(name) return name == "colorblindSimulator" and simVal or nil end
    assert(MarketSync.SetColorblindMode("auto") == true)
    assert(MarketSync.GetActiveColorblindMode() == "deuteranopia", "Auto with CVar=2 must resolve to deuteranopia")
    simVal = "3"
    assert(MarketSync.GetActiveColorblindMode() == "tritanopia", "Auto with CVar=3 must resolve to tritanopia")
    simVal = "0"
    assert(MarketSync.GetActiveColorblindMode() == "off", "Auto with CVar=0 must resolve to off")

    -- Invalid mode rejected safely
    assert(MarketSync.SetColorblindMode("bogus_mode") == false)
  `);
});

function assert(cond, msg) {
  if (!cond) throw new Error(msg || 'Assertion failed');
}

console.log(`All ${passed} craft sidecar & Forever button layout tests passed.`);
