-- =============================================================
-- MarketSync - Crafting Info & Multi-Tier Ground-Up UI
-- Profession Window Hooks & Interactive Materials Tree Drawer
-- =============================================================

MarketSync = MarketSync or {}

-- Another addon can anchor its panel through a label we previously moved.
-- Check every anchor and parent, including indirect dependencies, before
-- making its panel our own anchor target.
local function DependsOnRegion(region, target, visited)
    if type(region) == "string" then region = _G[region] end
    if not region then return false end
    if region == target then return true end
    visited = visited or {}
    if visited[region] then return false end
    visited[region] = true
    if region.GetParent and DependsOnRegion(region:GetParent(), target, visited) then return true end
    if region.GetPoint then
        local count = region.GetNumPoints and region:GetNumPoints() or 1
        for index = 1, count do
            local _, relative = region:GetPoint(index)
            if DependsOnRegion(relative, target, visited) then return true end
        end
    end
    return false
end
local PROFIT_CHEVRON_TEXTURE = "Interface\\AddOns\\MarketSync\\Media\\ProfitChevron"
local MODERN_ARROW_SHIFT_X = 12
local RECIPE_LIST_CACHE_TTL = 5
local recipeListProfitCache = {}
local recipeListCacheTime = 0

local function ClearRecipeListProfitCache()
    recipeListProfitCache = {}
    recipeListCacheTime = GetTime and GetTime() or 0
end

MarketSync.RefreshCraftingInfoUI = function()
    ClearRecipeListProfitCache()
end

-- Map Direct AH ROI % into 1-3 stacked chevron arrows (+1 green up, -1 red down, 0 hidden).
function MarketSync.GetRecipeProfitArrowTier(roiPct)
    local pct = tonumber(roiPct)
    if not pct or pct == 0 then return 0, 0 end
    local absPct = math.abs(pct)
    local dir = pct > 0 and 1 or -1
    if absPct >= 50 then
        return 3, dir
    elseif absPct >= 20 then
        return 2, dir
    elseif absPct >= 1 then
        return 1, dir
    end
    return 0, 0
end

local GOLD_ICON   = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t"

local function FormatMoneyPlain(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local str = ""
    if g > 0 then str = str .. g .. GOLD_ICON .. " " end
    if s > 0 or g > 0 then str = str .. s .. SILVER_ICON .. " " end
    return str .. c .. COPPER_ICON
end

local function FormatMoney(copper)
    if not copper or copper == 0 then return "|cff8888880" .. COPPER_ICON .. "|r" end
    return "|cffffffff" .. FormatMoneyPlain(copper) .. "|r"
end

local function FormatYieldTag(cost)
    if not cost then return "" end
    local minQ = tonumber(cost.outputQtyMin) or tonumber(cost.outputQty) or 1
    local maxQ = tonumber(cost.outputQtyMax) or minQ
    if maxQ > minQ then
        return string.format(" (x%d-%d)", minQ, maxQ)
    elseif minQ > 1 then
        return string.format(" (x%g)", minQ)
    end
    return ""
end

local function FormatYieldValue(cost)
    if not cost then return "1" end
    local minQ = tonumber(cost.outputQtyMin) or tonumber(cost.outputQty) or 1
    local maxQ = tonumber(cost.outputQtyMax) or minQ
    if maxQ > minQ then
        return string.format("%d-%d", minQ, maxQ)
    end
    return string.format("%g", tonumber(cost.outputQty) or minQ)
end

local function ProfitHex(value, zeroIsGain)
    if MarketSync.GetProfitColorHex then
        return MarketSync.GetProfitColorHex(value, zeroIsGain)
    end
    local v = tonumber(value) or 0
    if v > 0 or (v == 0 and zeroIsGain) then return "|cff33f24d" end
    if v < 0 then return "|cffff4040" end
    return "|cff999999"
end

local function ProfitRGB(value, zeroIsGain)
    if MarketSync.GetProfitColorRGB then
        return MarketSync.GetProfitColorRGB(value, zeroIsGain)
    end
    local v = tonumber(value) or 0
    if v > 0 or (v == 0 and zeroIsGain) then return 0.20, 0.95, 0.30 end
    if v < 0 then return 1.00, 0.25, 0.25 end
    return 0.60, 0.60, 0.60
end

local function FormatSignedMoneyInline(value)
    local col = ProfitHex(value, true)
    local sign = value >= 0 and "+" or "-"
    return col .. sign .. FormatMoneyPlain(math.abs(value)) .. "|r"
end

local function FormatSignedPctInline(margin)
    local col = ProfitHex(margin, true)
    local sign = margin >= 0 and "+" or ""
    return string.format("%s%s%d%%|r", col, sign, margin)
end

local function FormatProfitRangeText(val, minVal, maxVal, margin, minMargin, maxMargin, hasRange)
    if hasRange and minVal ~= nil and maxVal ~= nil and minVal ~= maxVal then
        return string.format("%s |cff888888to|r %s (%s |cff888888to|r %s ROI)",
            FormatSignedMoneyInline(minVal), FormatSignedMoneyInline(maxVal),
            FormatSignedPctInline(minMargin or margin or 0), FormatSignedPctInline(maxMargin or margin or 0))
    end
    local col = ProfitHex(val, true)
    local sign = val >= 0 and "+" or "-"
    local mSign = margin >= 0 and "+" or ""
    return string.format("%s%s%s (%s%d%% ROI)|r", col, sign, FormatMoneyPlain(math.abs(val)), mSign, margin)
end

local function FormatProfessionProfit(profit, cost, outputItemID)
    local hasRange = (profit and profit.hasYieldRange == true) or (cost and cost.hasYieldRange == true)
    if not outputItemID then return "|cff888888Profit: No item output|r" end
    local auction = profit.outputPrice > 0 and not cost.hasMissing
        and ("Auction profit: " .. FormatProfitRangeText(
            profit.groundUpProfit, profit.groundUpProfitMin, profit.groundUpProfitMax,
            profit.groundUpMarginPct, profit.groundUpMarginPctMin, profit.groundUpMarginPctMax, hasRange))
        or "|cff888888Auction profit: price missing|r"
    local vendor = "|cff888888Vendor profit: sell price unavailable|r"
    if profit.vendorRevenue and profit.vendorRevenue > 0 then
        vendor = cost.hasMissing and "|cff888888Vendor profit: reagent price missing|r"
            or ("Vendor profit: " .. FormatProfitRangeText(
                profit.vendorGroundUpProfit, profit.vendorGroundUpProfitMin, profit.vendorGroundUpProfitMax,
                profit.vendorGroundUpMarginPct, profit.vendorGroundUpMarginPctMin, profit.vendorGroundUpMarginPctMax, hasRange))
    end
    return auction .. "\n" .. vendor
end

local function ShowProfessionInfoTooltip(owner, recipe, profitData, cost, directStr, groundUpStr)
    if not recipe or not profitData or not cost then return end
    local hasRange = profitData.hasYieldRange == true or cost.hasYieldRange == true
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText((recipe.name or "Craft Information") .. FormatYieldTag(cost), 1, 0.82, 0)
    if hasRange or (cost.outputQty and cost.outputQty > 1) then
        GameTooltip:AddDoubleLine("Yield per Craft:", FormatYieldValue(cost), 0.9, 0.9, 0.9, 1, 0.82, 0)
    end
    GameTooltip:AddDoubleLine("Direct Craft Cost:", directStr, 0.9, 0.9, 0.9, 1, 1, 1)
    if cost.optimalSavings > 0 then
        local saveStr = FormatMoney(cost.optimalSavings)
        local gr, gg, gb = ProfitRGB(1, true)
        GameTooltip:AddDoubleLine("Ground-Up Optimal:", string.format("%s (-%s / %d%%)", groundUpStr, saveStr, cost.optimalSavingsPct), 0.9, 0.9, 0.9, gr, gg, gb)
    else
        GameTooltip:AddDoubleLine("Ground-Up Cost:", groundUpStr, 0.9, 0.9, 0.9, 1, 1, 1)
    end
    if profitData.outputPrice > 0 then
        GameTooltip:AddDoubleLine("AH Market Price (ea):", FormatMoney(profitData.outputPrice), 0.9, 0.9, 0.9, 1, 1, 1)
        if hasRange then
            GameTooltip:AddDoubleLine("Net AH Sale Range:", FormatMoney(profitData.netRevenueMin) .. " - " .. FormatMoney(profitData.netRevenueMax), 0.9, 0.9, 0.9, 1, 1, 1)
            GameTooltip:AddDoubleLine("Estimated AH Profit:", FormatProfitRangeText(
                profitData.groundUpProfit, profitData.groundUpProfitMin, profitData.groundUpProfitMax,
                profitData.groundUpMarginPct, profitData.groundUpMarginPctMin, profitData.groundUpMarginPctMax, true), 0.9, 0.9, 0.9, 1, 1, 1)
        else
            if cost.outputQty and cost.outputQty > 1 then
                GameTooltip:AddDoubleLine("Net AH Sale (batch):", FormatMoney(profitData.netRevenue), 0.9, 0.9, 0.9, 1, 1, 1)
            end
            local pVal = profitData.groundUpProfit
            local pCol = (pVal >= 0) and "+ " or "- "
            local pr, pg, pb = ProfitRGB(pVal, true)
            GameTooltip:AddDoubleLine("Estimated AH Profit:", string.format("%s%s (%d%%)", pCol, FormatMoney(math.abs(pVal)), profitData.groundUpMarginPct), 0.9, 0.9, 0.9, pr, pg, pb)
        end
    else
        GameTooltip:AddDoubleLine("AH Market Price:", "No data", 0.9, 0.9, 0.9, 0.6, 0.6, 0.6)
    end
    if profitData.vendorRevenue and profitData.vendorRevenue > 0 then
        if hasRange then
            GameTooltip:AddDoubleLine("Vendor Sell Range:", FormatMoney(profitData.vendorRevenueMin) .. " - " .. FormatMoney(profitData.vendorRevenueMax), 0.9, 0.9, 0.9, 1, 1, 1)
            if not cost.hasMissing then
                GameTooltip:AddDoubleLine("Bulk Vendor Profit:", FormatProfitRangeText(
                    profitData.vendorGroundUpProfit, profitData.vendorGroundUpProfitMin, profitData.vendorGroundUpProfitMax,
                    profitData.vendorGroundUpMarginPct, profitData.vendorGroundUpMarginPctMin, profitData.vendorGroundUpMarginPctMax, true), 0.9, 0.9, 0.9, 1, 1, 1)
            end
        else
            GameTooltip:AddDoubleLine("Vendor Sell (0% cut):", FormatMoney(profitData.vendorRevenue), 0.9, 0.9, 0.9, 1, 1, 1)
            if not cost.hasMissing then
                local vVal = profitData.vendorGroundUpProfit
                local vSign = (vVal >= 0) and "+ " or "- "
                local vr, vg, vb = ProfitRGB(vVal, true)
                GameTooltip:AddDoubleLine("Bulk Vendor Profit:", string.format("%s%s (%d%%)", vSign, FormatMoney(math.abs(vVal)), profitData.vendorGroundUpMarginPct), 0.9, 0.9, 0.9, vr, vg, vb)
            end
        end
    end
    if profitData.hasWarnings and #profitData.warnings > 0 then
        GameTooltip:AddLine(" ")
        for _, w in ipairs(profitData.warnings) do
            GameTooltip:AddLine("Warning: " .. w, 1, 0.6, 0.2, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click Breakdown for interactive materials tree.", 0.6, 0.8, 1, true)
    GameTooltip:AddLine("Click + Craft List to add to your shopping list.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
end

local function BuildCurrentCraftRequest(frame)
    local recipe = frame.currentRecipe
    local id = recipe and tonumber(recipe.outputItemID)
    local request = {
        name = recipe and recipe.name or "Craft Mats",
        choices = frame.userOverrides,
        selectedBuys = frame.selectedBuys,
    }
    if id and id > 0 then
        request.itemIDs = { id }
        request.quantities = { [id] = frame.targetQuantity }
        request.recipes = { [id] = MarketSync.SnapshotCraftRecipe(recipe) }
    else
        request.recipe = recipe
        request.quantity = frame.targetQuantity
    end
    return request
end

-- ================================================================
-- INTERACTIVE MATERIALS BREAKDOWN DRAWER (Tree View)
-- ================================================================

local treeFrame = nil

local function CreateCraftingTreeFrame()
    if treeFrame then return treeFrame end

    local isLegacy = MarketSync.IsLegacyUITheme and MarketSync.IsLegacyUITheme()
    local width, height = 720, 506
    local leftMargin = isLegacy and 23 or 18
    local rightMargin = isLegacy and 14 or 18
    local bottomBtnY = isLegacy and 15 or 13
    local summaryBottomY = isLegacy and 46 or 48
    local bodyWidth = width - leftMargin - rightMargin
    local f = MarketSync.Theme.CreateStandardWindow("MarketSyncCraftingTreeFrame", "Materials & Crafting Choices",
        width, height, "Interface\\Icons\\Trade_Engineering")

    f.userOverrides = {}
    f.selectedBuys = {}
    f.expandedNodes = {}
    f.allExpanded = false
    f.targetQuantity = 1
    -- Quantity Stepper
    local qtyLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    qtyLabel:SetText("Craft quantity")

    local subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
    subtitle:SetPoint("LEFT", f, "TOPLEFT", isLegacy and 78 or 66, -46)
    subtitle:SetPoint("RIGHT", qtyLabel, "LEFT", -14, 0)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWordWrap(false)
    f.subtitle = subtitle

    local btnMinus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    btnMinus:SetSize(24, 22)
    btnMinus:SetText("-")
    btnMinus:SetScript("OnClick", function()
        if f.targetQuantity > 1 then
            f.targetQuantity = f.targetQuantity - 1
            f:RefreshTree()
        end
    end)

    local qtyValue = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    qtyValue:SetWidth(32)
    qtyValue:SetJustifyH("CENTER")
    qtyValue:SetText("1")
    f.qtyValue = qtyValue

    local btnPlus = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    btnPlus:SetSize(24, 22)
    btnPlus:SetPoint("RIGHT", f, "TOPRIGHT", -rightMargin, -46)
    btnPlus:SetText("+")
    qtyValue:SetPoint("RIGHT", btnPlus, "LEFT", -4, 0)
    btnMinus:SetPoint("RIGHT", qtyValue, "LEFT", -4, 0)
    qtyLabel:SetPoint("RIGHT", btnMinus, "LEFT", -8, 0)
    btnPlus:SetScript("OnClick", function()
        f.targetQuantity = f.targetQuantity + 1
        f:RefreshTree()
    end)

    -- Presets Bar
    local presetBg = MarketSync.CreateModernInset(f, leftMargin, -68, bodyWidth, 34)
    presetBg._marketSyncThemeRole = "header"
    presetBg:SetBackdropColor(MarketSync.GetThemeColor("header"))
    presetBg:SetBackdropBorderColor(MarketSync.GetThemeColor("headerBorder"))

    local treeHint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    treeHint:SetPoint("TOPLEFT", presetBg, "BOTTOMLEFT", 9, -7)
    treeHint:SetText("Left-click an item to toggle Craft / Buy. Right-click an item to toggle Provide (supply yourself).")
    f.treeHint = treeHint

    local pLabel = presetBg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pLabel:SetPoint("LEFT", 10, 0)
    pLabel:SetText("Strategy")

    local btnOptimal = CreateFrame("Button", nil, presetBg, "UIPanelButtonTemplate")
    btnOptimal:SetSize(92, 24); btnOptimal:SetPoint("LEFT", pLabel, "RIGHT", 12, 0); btnOptimal:SetText("Optimal")
    btnOptimal:SetNormalFontObject("GameFontNormalSmall")
    btnOptimal:SetScript("OnClick", function()
        f.userOverrides = {}
        f:ExpandActiveNodes()
        f:RefreshTree()
    end)

    local btnBuyAll = CreateFrame("Button", nil, presetBg, "UIPanelButtonTemplate")
    btnBuyAll:SetSize(102, 24); btnBuyAll:SetPoint("LEFT", btnOptimal, "RIGHT", 6, 0); btnBuyAll:SetText("Buy Finished")
    btnBuyAll:SetNormalFontObject("GameFontNormalSmall")
    btnBuyAll:SetScript("OnClick", function()
        -- Force buy on all craftable nodes
        local function MarkBuy(nodes)
            for _, n in ipairs(nodes or {}) do
                if n.canCraft then
                    f.userOverrides[n.itemID] = false
                end
                if n.subMats then MarkBuy(n.subMats) end
            end
        end
        if f.lastCostData and f.lastCostData.reagentsTree then
            MarkBuy(f.lastCostData.reagentsTree)
        end
        f.expandedNodes = {}
        f:RefreshTree()
    end)

    local btnCraftAll = CreateFrame("Button", nil, presetBg, "UIPanelButtonTemplate")
    btnCraftAll:SetSize(110, 24); btnCraftAll:SetPoint("LEFT", btnBuyAll, "RIGHT", 6, 0); btnCraftAll:SetText("Craft All Raw")
    btnCraftAll:SetNormalFontObject("GameFontNormalSmall")
    btnCraftAll:SetScript("OnClick", function()
        -- Force craft on all craftable nodes
        local function MarkCraft(nodes)
            for _, n in ipairs(nodes or {}) do
                if n.canCraft then
                    f.userOverrides[n.itemID] = true
                    f.expandedNodes[n.itemID] = true
                end
                if n.subMats then MarkCraft(n.subMats) end
            end
        end
        if f.lastCostData and f.lastCostData.reagentsTree then
            MarkCraft(f.lastCostData.reagentsTree)
        end
        f:RefreshTree()
    end)

    local btnExpand = CreateFrame("Button", nil, presetBg, "UIPanelButtonTemplate")
    btnExpand:SetSize(118, 24); btnExpand:SetPoint("RIGHT", presetBg, "RIGHT", -8, 0); btnExpand:SetText("Expand Details")
    btnExpand:SetNormalFontObject("GameFontNormalSmall")
    btnExpand:SetScript("OnClick", function()
        f.allExpanded = not f.allExpanded
        local function SetExpanded(nodes)
            for _, node in ipairs(nodes or {}) do
                if node.subMats and #node.subMats > 0 then
                    f.expandedNodes[node.itemID] = f.allExpanded
                    SetExpanded(node.subMats)
                end
            end
        end
        if f.lastCostData then SetExpanded(f.lastCostData.reagentsTree) end
        btnExpand:SetText(f.allExpanded and "Collapse Details" or "Expand Details")
        f:RefreshTree()
    end)
    f.expandButton = btnExpand

    -- Summary Box at Bottom
    local summaryBox = MarketSync.CreateModernInset(f, nil, nil, bodyWidth, 62)
    summaryBox:SetPoint("BOTTOMLEFT", leftMargin, summaryBottomY)

    local treeInset = MarketSync.CreateModernInset(f, leftMargin, -126)
    treeInset:SetPoint("BOTTOMRIGHT", summaryBox, "TOPRIGHT", 0, 8)
    local scrollGutter, scrollInset = 29, 7
    local scrollFrame = CreateFrame("ScrollFrame", "MarketSyncCraftingTreeScroll", treeInset, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", treeInset, "TOPLEFT", scrollInset, -scrollInset)
    scrollFrame:SetPoint("BOTTOMRIGHT", treeInset, "BOTTOMRIGHT", -scrollGutter, scrollInset)
    local scrollContent = CreateFrame("Frame", nil, scrollFrame)
    scrollContent:SetSize(bodyWidth - scrollGutter - scrollInset, 1)
    scrollFrame:SetScrollChild(scrollContent)
    f.scrollFrame = scrollFrame

    local sumDirect = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sumDirect:SetPoint("TOPLEFT", 12, -10)
    f.sumDirect = sumDirect

    local sumEffective = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sumEffective:SetPoint("TOPLEFT", 12, -27)
    f.sumEffective = sumEffective

    local sumSavings = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sumSavings:SetPoint("TOPLEFT", 12, -44)
    f.sumSavings = sumSavings

    local sumProfit = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sumProfit:SetPoint("TOPRIGHT", summaryBox, "TOPRIGHT", -12, -13)
    sumProfit:SetJustifyH("RIGHT")
    f.sumProfit = sumProfit

    local sumVendorProfit = summaryBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sumVendorProfit:SetPoint("TOPRIGHT", summaryBox, "TOPRIGHT", -12, -34)
    sumVendorProfit:SetJustifyH("RIGHT")
    f.sumVendorProfit = sumVendorProfit

    -- Action Buttons (Bottom Bar)
    local btnHeight = isLegacy and 20 or 27
    local btnExport = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    btnExport:SetSize(205, btnHeight); btnExport:SetPoint("BOTTOMLEFT", leftMargin, bottomBtnY); btnExport:SetText("Export Buy to Shopping")
    btnExport:SetScript("OnClick", function()
        if f.currentRecipe then
            local rName = f.currentRecipe.name or "Craft Mats"
            local request = BuildCurrentCraftRequest(f)
            local success, countOrErr, name = MarketSync.ExportCraftPurchasesToShoppingList(request, "Craft " .. rName)
            if success then
                print(string.format("|cff00ff00[MarketSync]|r Exported %d material types to Shopping list: %s", countOrErr, name))
            else
                print("|cffff2020[MarketSync]|r Export failed: " .. tostring(countOrErr))
            end
        end
    end)

    local btnCraftList = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    btnCraftList:SetSize(128, btnHeight)
    btnCraftList:SetPoint("LEFT", btnExport, "RIGHT", 8, 0)
    btnCraftList:SetText("Save Craft...")
    f.btnCraftList = btnCraftList
    local craftSaveMenu = CreateFrame("Frame", "MarketSyncCraftSaveMenu", f, "UIDropDownMenuTemplate")
    craftSaveMenu:Hide()
    local function SaveRequest(name)
        if not f.currentRecipe then return end
        -- Materialize every node's resolved Craft/Buy and Buy/Provide state from the
        -- currently displayed tree so Optimal / Buy Finished / Craft All Raw and manual
        -- edits always overwrite any stale choices previously saved on this Craft list.
        local resolvedChoices = {}
        local resolvedBuys = {}
        for k, v in pairs(f.userOverrides or {}) do resolvedChoices[k] = v end
        for k, v in pairs(f.selectedBuys or {}) do resolvedBuys[k] = v end
        local function CollectResolved(nodes)
            for _, node in ipairs(nodes or {}) do
                if node.itemID then
                    if node.canCraft then
                        resolvedChoices[node.itemID] = (node.chooseCraft == true)
                    end
                    resolvedBuys[node.itemID] = (f.selectedBuys[node.itemID] ~= false)
                end
                if node.subMats then CollectResolved(node.subMats) end
            end
        end
        if f.lastCostData and f.lastCostData.reagentsTree then
            CollectResolved(f.lastCostData.reagentsTree)
        end
        local saved, reason = MarketSync.SaveCraftRequest(name, f.currentRecipe, {
            quantity = f.targetQuantity, choices = resolvedChoices, selectedBuys = resolvedBuys,
        })
        if not saved then
            print("|cffff4444[MarketSync]|r " .. tostring(reason))
            return
        end
        f.craftListName = saved.name
        if MarketSync.AHSidecar and MarketSync.AHSidecar.UpdateCraftView then
            MarketSync.AHSidecar.UpdateCraftView()
        end
        print("|cff00ff00[MarketSync]|r Saved craft request to " .. saved.name)
    end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(craftSaveMenu, function(_, level)
            local names = { "Crafts" }
            local seen = { Crafts = true }
            for _, list in ipairs(MarketSync.ListProcessingCraftSets()) do
                if not seen[list.name] then names[#names + 1] = list.name; seen[list.name] = true end
            end
            for _, name in ipairs(names) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = name
                info.checked = name == f.craftListName
                info.func = function() SaveRequest(name) end
                UIDropDownMenu_AddButton(info, level)
            end
            local newInfo = UIDropDownMenu_CreateInfo()
            newInfo.text = "+ New Craft List..."
            newInfo.func = function()
                StaticPopupDialogs["MARKETSYNC_NEW_CRAFT_REQUEST_LIST"] = {
                    text = "Name this Craft List:", button1 = "Save", button2 = "Cancel",
                    hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true,
                    OnAccept = function(popup)
                        local box = popup.editBox or popup.EditBox
                            or (popup.GetName and _G[popup:GetName() .. "EditBox"])
                        local name = box and box:GetText()
                        if name and name:match("%S") then SaveRequest(name) end
                    end,
                }
                StaticPopup_Show("MARKETSYNC_NEW_CRAFT_REQUEST_LIST")
            end
            UIDropDownMenu_AddButton(newInfo, level)
        end)
    end
    btnCraftList:SetScript("OnClick", function()
        if ToggleDropDownMenu then
            ToggleDropDownMenu(1, nil, craftSaveMenu, btnCraftList, 0, 0)
        else
            SaveRequest(f.craftListName or "Crafts")
        end
    end)

    local btnClose = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    btnClose:SetSize(80, btnHeight); btnClose:SetPoint("BOTTOMRIGHT", -rightMargin, bottomBtnY); btnClose:SetText("Close")
    btnClose:SetScript("OnClick", function() f:Hide() end)

    f.rowPool = {}

    -- Function to allocate or retrieve a row frame
    local function GetRow(index)
        local row = f.rowPool[index]
        if not row then
            row = CreateFrame("Button", nil, scrollContent)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            local background = row:CreateTexture(nil, "BACKGROUND")
            background:SetAllPoints(row)
            row.background = background

            local highlight = row:CreateTexture(nil, "HIGHLIGHT")
            highlight:SetAllPoints(row)
            highlight:SetTexture("Interface\\Buttons\\UI-Listbox-Highlight")
            if highlight.SetBlendMode then highlight:SetBlendMode("ADD") end
            if highlight.SetAlpha then highlight:SetAlpha(0.20) end
            row.highlight = highlight

            local tierText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            tierText:SetJustifyH("LEFT")
            tierText:SetWordWrap(false)
            row.tierText = tierText

            local tierAction = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            tierAction:SetSize(84, 18)
            tierAction:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            tierAction:SetNormalFontObject("GameFontNormalSmall")
            tierAction:SetHighlightFontObject("GameFontHighlightSmall")
            row.tierAction = tierAction

            local expand = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            expand:SetSize(16, 18)
            expand:SetNormalFontObject("GameFontNormalSmall")
            row.expand = expand

            -- Item icon
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(19, 19)
            row.icon = icon

            -- Main Item Text (Tag + Name + Quantity)
            local itemText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            itemText:SetJustifyH("LEFT")
            itemText:SetWordWrap(false)
            row.itemText = itemText

            -- Price & Comparison Details
            local detailText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            detailText:SetWidth(275)
            detailText:SetJustifyH("RIGHT")
            detailText:SetWordWrap(false)
            row.detailText = detailText

            f.rowPool[index] = row
        end
        return row
    end

    function f:ExpandActiveNodes()
        if not self.currentRecipe then return end
        local cost = MarketSync.CalculateGroundUpCraftCost(self.currentRecipe,
            self.userOverrides, self.targetQuantity)
        local function Expand(nodes)
            for _, node in ipairs(nodes or {}) do
                if node.chooseCraft and node.subMats and #node.subMats > 0 then
                    self.expandedNodes[node.itemID] = true
                    Expand(node.subMats)
                end
            end
        end
        Expand(cost and cost.reagentsTree)
    end

    function f:RefreshTree()
        if not self.currentRecipe then return end

        local profitData = MarketSync.CalculateRecipeProfit(self.currentRecipe, self.userOverrides, self.targetQuantity)
        if not profitData or not profitData.costData then return end

        local cost = profitData.costData
        self.lastCostData = cost
        self.qtyValue:SetText(tostring(self.targetQuantity))

        self.expansionInitialized = true

        local rName = self.currentRecipe.name or "Recipe"
        local hasRange = profitData.hasYieldRange == true or cost.hasYieldRange == true
        self.subtitle:SetText(string.format("|cffffd700%s|r (Total Yield: %s)", rName, FormatYieldValue(cost)))

        -- Summary Strings
        local outputItemID = tonumber(self.currentRecipe.outputItemID)
        if outputItemID and outputItemID > 0 then
            self.btnCraftList:Enable()
            self.btnCraftList:SetText("Save Craft...")
        else
            self.btnCraftList:Disable()
            self.btnCraftList:SetText("No item output")
        end
        local plan = MarketSync.BuildCraftPurchasePlan(BuildCurrentCraftRequest(self))
        local ahSaleStr = hasRange
            and (FormatMoney(profitData.netRevenueMin) .. " - " .. FormatMoney(profitData.netRevenueMax))
            or FormatMoney(profitData.netRevenue)
        if profitData.vendorRevenue and profitData.vendorRevenue > 0 then
            local vendorSaleStr = hasRange
                and (FormatMoney(profitData.vendorRevenueMin) .. " - " .. FormatMoney(profitData.vendorRevenueMax))
                or FormatMoney(profitData.vendorRevenue)
            self.sumDirect:SetText(string.format("Net AH sale: %s  |cff888888·|r  Vendor (0%% cut): %s",
                ahSaleStr, vendorSaleStr))
        else
            self.sumDirect:SetText("Net AH sale: " .. ahSaleStr)
        end
        self.sumEffective:SetText("Material value: " .. FormatMoney(cost.effectiveCost))
        self.sumSavings:SetText(string.format("Buy: %s (%d units)  |  Provide: %d units",
            FormatMoney(plan.estimatedBuyCost), plan.buyUnits, plan.providedUnits))

        if profitData.outputPrice > 0 and not cost.hasMissing then
            self.sumProfit:SetText("AH profit: " .. FormatProfitRangeText(
                profitData.effectiveProfit, profitData.effectiveProfitMin, profitData.effectiveProfitMax,
                profitData.effectiveMarginPct, profitData.effectiveMarginPctMin, profitData.effectiveMarginPctMax, hasRange))
        else
            self.sumProfit:SetText("|cff888888AH profit: price missing|r")
        end

        if self.sumVendorProfit then
            if profitData.vendorRevenue and profitData.vendorRevenue > 0 and not cost.hasMissing then
                local shuffleVal = hasRange and (profitData.vendorEffectiveProfitMin or 0) or (profitData.vendorEffectiveProfit or 0)
                local tag = (shuffleVal > 0) and " |cff40cf78[Shuffle!]|r" or ""
                self.sumVendorProfit:SetText("Vendor profit: " .. FormatProfitRangeText(
                    profitData.vendorEffectiveProfit, profitData.vendorEffectiveProfitMin, profitData.vendorEffectiveProfitMax,
                    profitData.vendorEffectiveMarginPct, profitData.vendorEffectiveMarginPctMin, profitData.vendorEffectiveMarginPctMax, hasRange) .. tag)
            elseif profitData.vendorRevenue and profitData.vendorRevenue > 0 then
                local vendorSaleStr = hasRange
                    and (FormatMoney(profitData.vendorRevenueMin) .. " - " .. FormatMoney(profitData.vendorRevenueMax))
                    or FormatMoney(profitData.vendorRevenue)
                self.sumVendorProfit:SetText("Vendor sale: " .. vendorSaleStr .. " |cff888888(mats missing)|r")
            else
                self.sumVendorProfit:SetText("|cff666666Vendor: not sellable|r")
            end
        end

    -- Only the active acquisition branch contributes materials. A bought or
    -- self-provided parent stops the tree; its saved child preferences remain
    -- available if the player switches that parent back to Craft.
        local displayRows = {}
        local function AddGroup(nodes, depth, parentNode)
            if not nodes or #nodes == 0 then return end
            local craftableNodes = {}
            local allCraft = true
            for _, node in ipairs(nodes) do
                if node.canCraft then
                    craftableNodes[#craftableNodes + 1] = node
                    if not node.chooseCraft then allCraft = false end
                end
            end
            local groupName = depth == 0 and "Recipe reagents" or ("If you craft " .. tostring(parentNode.name))
            table.insert(displayRows, {
                kind = "group",
                depth = depth,
                title = string.format("Tier %d · %s", depth + 1, groupName),
                craftableNodes = craftableNodes,
                allCraft = #craftableNodes > 0 and allCraft,
            })
            for _, node in ipairs(nodes) do
                table.insert(displayRows, { kind = "item", node = node, depth = depth })
                if node.chooseCraft and node.subMats and #node.subMats > 0
                    and self.expandedNodes[node.itemID] then
                    AddGroup(node.subMats, depth + 1, node)
                end
            end
        end

        if cost.reagentsTree and #cost.reagentsTree > 0 then
            AddGroup(cost.reagentsTree, 0)
        else
            displayRows[1] = { kind = "empty", title = "No reagent breakdown is available for this recipe." }
        end

        -- Render rows
        for _, r in ipairs(self.rowPool) do r:Hide() end

        local curY = 0
        for i, rowData in ipairs(displayRows) do
            local row = GetRow(i)

            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", scrollContent, "TOPLEFT", 6, curY)
            row:SetPoint("TOPRIGHT", scrollContent, "TOPRIGHT", -6, curY)

            row.tierText:Hide()
            row.tierAction:Hide()
            row.expand:Hide()
            row.icon:Hide()
            row.itemText:Hide()
            row.detailText:Hide()
            row:SetScript("OnClick", nil)
            row:SetScript("OnEnter", nil)
            row:SetScript("OnLeave", nil)
            if row.highlight and row.highlight.SetAlpha then
                row.highlight:SetAlpha(rowData.kind == "item" and 0.20 or 0)
            end
            row.background:SetColorTexture(MarketSync.GetThemeColor(
                rowData.kind == "group" and "header" or (i % 2 == 0 and "rowEven" or "rowOdd")))

            if rowData.kind == "group" then
                row:SetHeight(24)
                row.tierText:ClearAllPoints()
                row.tierText:SetPoint("LEFT", row, "LEFT", 10 + (rowData.depth * 12), 0)
                row.tierText:SetPoint("RIGHT", row, "RIGHT", #rowData.craftableNodes > 0 and -100 or -10, 0)
                row.tierText:SetText("|cffffd75e" .. rowData.title .. "|r")
                row.tierText:Show()
                if #rowData.craftableNodes > 0 then
                    row.tierAction:SetText(rowData.allCraft and "Buy Tier" or "Craft Tier")
                    row.tierAction:Show()
                    row.tierAction:SetScript("OnClick", function()
                        local shouldCraft = not rowData.allCraft
                        for _, craftNode in ipairs(rowData.craftableNodes) do
                            self.userOverrides[craftNode.itemID] = shouldCraft
                            self.selectedBuys[craftNode.itemID] = true
                            self.expandedNodes[craftNode.itemID] = shouldCraft
                        end
                        self:RefreshTree()
                    end)
                end
                row:Show()
                curY = curY - 24
            elseif rowData.kind == "empty" then
                row:SetHeight(28)
                row.itemText:ClearAllPoints()
                row.itemText:SetPoint("LEFT", row, "LEFT", 12, 0)
                row.itemText:SetPoint("RIGHT", row, "RIGHT", -12, 0)
                row.itemText:SetText("|cffaaaaaa" .. rowData.title .. "|r")
                row.itemText:Show()
                row:Show()
                curY = curY - 28
            else
            local node = rowData.node
            local depth = rowData.depth
            local isProvided = (not node.chooseCraft) and (self.selectedBuys[node.itemID] == false)
            row:SetHeight(28)

            local indentX = depth * 16
            if node.chooseCraft and node.subMats and #node.subMats > 0 then
                row.expand:ClearAllPoints()
                row.expand:SetPoint("LEFT", row, "LEFT", indentX, 0)
                row.expand:SetText(self.expandedNodes[node.itemID] and "-" or "+")
                row.expand:Show()
                row.expand:SetScript("OnClick", function()
                    self.expandedNodes[node.itemID] = not self.expandedNodes[node.itemID]
                    self:RefreshTree()
                end)
            end
            row.icon:ClearAllPoints()
            row.icon:SetPoint("LEFT", row, "LEFT", indentX + 18, 0)
            row.icon:Show()

            row.itemText:ClearAllPoints()
            row.itemText:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.itemText:SetPoint("RIGHT", row.detailText, "LEFT", -10, 0)

            -- Item texture
            local itemTexture = MarketSync.GetItemIcon and MarketSync.GetItemIcon(node.itemID)
            if not itemTexture and MarketSync.GetItemInfo then
                itemTexture = select(10, MarketSync.GetItemInfo(node.itemID))
            end
            row.icon:SetTexture(itemTexture or "Interface\\Icons\\INV_Misc_QuestionMark")

            -- Item Text
            local nameColor = node.chooseCraft and "|cff00ffff" or (isProvided and "|cff999999" or "|cffffffff")
            local sourceTag = node.chooseCraft and "|cff00ffff[CRAFT]|r "
                or (isProvided and "|cffaaaaff[PROVIDE]|r "
                or (node.isVendor and "|cff00ffcc[BUY VENDOR]|r " or "|cffffd75e[BUY AH]|r "))
            row.itemText:SetText(string.format("%s%s%s x%d|r", sourceTag, nameColor, node.name, node.qty))

            -- Left-click: toggle Craft / Buy; Right-click: toggle Provide
            row:SetScript("OnClick", function(_, mouseButton)
                if mouseButton == "RightButton" then
                    if isProvided then
                        self.selectedBuys[node.itemID] = true
                    else
                        if node.canCraft then
                            self.userOverrides[node.itemID] = false
                            self.expandedNodes[node.itemID] = false
                        end
                        self.selectedBuys[node.itemID] = false
                    end
                else
                    if node.canCraft then
                        local shouldCraft = not node.chooseCraft
                        self.userOverrides[node.itemID] = shouldCraft
                        self.selectedBuys[node.itemID] = true
                        self.expandedNodes[node.itemID] = shouldCraft
                    else
                        self.selectedBuys[node.itemID] = true
                    end
                end
                self:RefreshTree()
            end)

            -- Detail text & rich hover tooltip
            if node.canCraft then
                local buyStr = FormatMoney(node.directTotalPrice)
                local craftStr = FormatMoney(node.craftTotalPrice or 0)
                local craftDelta = (node.directTotalPrice or 0) - (node.craftTotalPrice or 0)
                local choice = node.chooseCraft and ("Craft " .. craftStr)
                    or (isProvided and ("Provide (Buy " .. buyStr .. ")") or ("Buy " .. buyStr))
                if craftDelta > 0 then
                    row.detailText:SetText(choice .. " |cff888888· Craft cheaper by " .. FormatMoney(craftDelta) .. "|r")
                elseif craftDelta < 0 then
                    row.detailText:SetText(choice .. " |cff888888· Buy cheaper by " .. FormatMoney(-craftDelta) .. "|r")
                else
                    row.detailText:SetText(choice .. " |cff888888· Same cost|r")
                end

                row:SetScript("OnEnter", function(btn)
                    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Choose how to get " .. tostring(node.name), 1, 1, 1)
                    GameTooltip:AddLine("Buy finished item: " .. buyStr, 0.9, 0.9, 0.9, true)
                    GameTooltip:AddLine("Craft from ingredients: " .. craftStr, 0.9, 0.9, 0.9, true)
                    if craftDelta > 0 then
                        GameTooltip:AddLine("Crafting is cheaper by " .. FormatMoney(craftDelta), 0.2, 1, 0.2, true)
                    elseif craftDelta < 0 then
                        GameTooltip:AddLine("Buying is cheaper by " .. FormatMoney(-craftDelta), 0.2, 1, 0.2, true)
                    else
                        GameTooltip:AddLine("Both choices cost the same.", 0.8, 0.8, 0.8, true)
                    end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("|cff00ff00Left-Click|r: Toggle Craft / Buy", 0.85, 0.85, 0.85)
                    GameTooltip:AddLine("|cffffd100Right-Click|r: Toggle Provide (supply yourself)", 0.85, 0.85, 0.85)
                    GameTooltip:Show()
                end)
            else
                if node.directUnitPrice and node.directUnitPrice > 0 then
                    local costStr = FormatMoney(node.effectiveTotalPrice)
                    local unitStr = FormatMoney(node.effectiveUnitPrice)
                    if isProvided then
                        row.detailText:SetText(string.format("|cff888888Provided · %s (%s ea)|r", costStr, unitStr))
                    else
                        row.detailText:SetText(string.format("%s |cff888888(%s ea)|r", costStr, unitStr))
                    end
                else
                    row.detailText:SetText(isProvided and "|cff888888Provided|r" or "|cffffaa00Price unavailable|r")
                end

                row:SetScript("OnEnter", function(btn)
                    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
                    GameTooltip:SetText(tostring(node.name), 1, 1, 1)
                    GameTooltip:AddLine("|cff00ff00Left-Click|r: Mark as Buy", 0.85, 0.85, 0.85)
                    GameTooltip:AddLine("|cffffd100Right-Click|r: Toggle Provide (supply yourself)", 0.85, 0.85, 0.85)
                    GameTooltip:Show()
                end)
            end
            row:SetScript("OnLeave", function() GameTooltip:Hide() end)

            row.detailText:Show()
            row.detailText:ClearAllPoints()
            row.detailText:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.itemText:Show()
            row:Show()
            curY = curY - 28
            end
        end

        scrollContent:SetHeight(math.max(1, -curY))
        if scrollFrame.UpdateScrollChildRect then scrollFrame:UpdateScrollChildRect() end
    end

    treeFrame = f
    return f
end

function MarketSync.OpenCraftingTree(recipeOrOutputItemID, anchorFrame, savedCraftSet)
    local f = CreateCraftingTreeFrame()
    local itemID = type(recipeOrOutputItemID) == "table" and tonumber(recipeOrOutputItemID.outputItemID)
        or tonumber(recipeOrOutputItemID)
    local function Clone(source)
        local result = {}
        for key, value in pairs(source or {}) do result[key] = value end
        return result
    end
    f.targetQuantity = savedCraftSet and (tonumber((savedCraftSet.quantities or {})[itemID]) or 1) or 1
    f.userOverrides = Clone(savedCraftSet and savedCraftSet.choices)
    f.selectedBuys = Clone(savedCraftSet and savedCraftSet.selectedBuys)
    f.craftListName = savedCraftSet and savedCraftSet.name
        or (MarketSync.AHSidecar and MarketSync.AHSidecar.GetActiveCraftListName
            and MarketSync.AHSidecar.GetActiveCraftListName()) or "Crafts"
    f.expandedNodes = {}
    f.allExpanded = false
    f.expansionInitialized = false
    if f.expandButton then f.expandButton:SetText("Expand Details") end

    local recipe = nil
    if type(recipeOrOutputItemID) == "table" and recipeOrOutputItemID.mats then
        recipe = recipeOrOutputItemID
    elseif tonumber(recipeOrOutputItemID) then
        recipe = MarketSync.GetRecipeForOutput(recipeOrOutputItemID)
    end

    if not recipe then
        print("|cffff2020[MarketSync]|r No recipe found for item " .. tostring(recipeOrOutputItemID))
        return
    end

    f.currentRecipe = recipe
    f:ExpandActiveNodes()

    if anchorFrame and anchorFrame:IsShown() then
        f:ClearAllPoints()
        -- Anchor neatly to the right of the profession / item frame
        f:SetPoint("TOPLEFT", anchorFrame, "TOPRIGHT", 10, 0)
    else
        f:ClearAllPoints()
        f:SetPoint("CENTER")
    end

    f:RefreshTree()
    f.scrollFrame:SetVerticalScroll(0)
    f:Show()
end

-- ================================================================
-- BLIZZARD PROFESSION WINDOW HOOKS (Classic TradeSkillFrame)
-- ================================================================

local function ItemIDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- ================================================================
-- RECIPE LIST PROFIT INDICATORS (Arrows, Gold Profit, ROI %, Tooltip)
-- ================================================================

local function FormatCompactSignedMoney(copper)
    copper = math.floor(tonumber(copper) or 0)
    local sign = copper >= 0 and "+" or "-"
    local absVal = math.abs(copper)
    local g = math.floor(absVal / 10000)
    local s = math.floor((absVal % 10000) / 100)
    local c = absVal % 100
    if g >= 100 then
        return string.format("%s%dg", sign, g)
    elseif g > 0 then
        if s > 0 then
            return string.format("%s%dg %ds", sign, g, s)
        end
        return string.format("%s%dg", sign, g)
    elseif s > 0 then
        if c > 0 and s < 10 then
            return string.format("%s%ds %dc", sign, s, c)
        end
        return string.format("%s%ds", sign, s)
    end
    return string.format("%s%dc", sign, c)
end

local function FormatCompactRowProfit(profitData, showGold, showROI)
    if not profitData then return nil, 0 end
    local val = math.floor(tonumber(profitData.directProfit) or 0)
    local roi = math.floor(tonumber(profitData.directMarginPct) or 0)
    local valCol = ProfitHex(val, false)
    local roiCol = ProfitHex(roi, false)
    local roiSign = roi > 0 and "+" or ""

    local parts = {}
    local plainLen = 0
    if showGold then
        local gPlain = FormatCompactSignedMoney(val)
        parts[#parts + 1] = valCol .. gPlain .. "|r"
        plainLen = plainLen + #gPlain
    end
    if showROI then
        local rPlain = string.format("%s%d%%", roiSign, roi)
        if showGold then
            parts[#parts + 1] = "|cff888888(|r" .. roiCol .. rPlain .. "|r|cff888888)|r"
            plainLen = plainLen + #rPlain + 3
        else
            parts[#parts + 1] = roiCol .. rPlain .. "|r"
            plainLen = plainLen + #rPlain
        end
    end
    if #parts == 0 then return nil, 0 end
    return table.concat(parts, " "), plainLen
end

local function HasValidDirectProfit(recipe, profitData)
    if not recipe or not profitData or not profitData.costData then return false end
    local cost = profitData.costData
    local outID = tonumber(recipe.outputItemID)
    if not outID or outID <= 0 then return false end
    if (tonumber(profitData.outputPrice) or 0) <= 0 then return false end
    if cost.hasMissingDirect then return false end
    if (tonumber(cost.directCraftCost) or 0) <= 0 then return false end
    return true
end

local function ShowArrowProfitTooltip(owner, recipe, profitData)
    if not owner or not recipe or not profitData or not profitData.costData then return end
    local cost = profitData.costData
    local hasRange = profitData.hasYieldRange == true or cost.hasYieldRange == true
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText((recipe.name or "Recipe") .. FormatYieldTag(cost), 1, 0.82, 0)
    if hasRange or (cost.outputQty and cost.outputQty > 1) then
        GameTooltip:AddDoubleLine("Yield per Craft:", FormatYieldValue(cost), 0.9, 0.9, 0.9, 1, 0.82, 0)
    end
    GameTooltip:AddDoubleLine("Direct Craft Cost (AH):", FormatMoney(cost.directCraftCost), 0.9, 0.9, 0.9, 1, 1, 1)
    GameTooltip:AddDoubleLine("AH Market Price (ea):", FormatMoney(profitData.outputPrice), 0.9, 0.9, 0.9, 1, 1, 1)
    if hasRange then
        GameTooltip:AddDoubleLine("Net AH Sale (-5%):",
            FormatMoney(profitData.netRevenueMin) .. " - " .. FormatMoney(profitData.netRevenueMax),
            0.9, 0.9, 0.9, 1, 1, 1)
        GameTooltip:AddDoubleLine("Direct AH Profit:", FormatProfitRangeText(
            profitData.directProfit, profitData.directProfitMin, profitData.directProfitMax,
            profitData.directMarginPct, profitData.directMarginPctMin, profitData.directMarginPctMax, true),
            0.9, 0.9, 0.9, 1, 1, 1)
    else
        local saleLabel = (cost.outputQty and cost.outputQty > 1) and "Net AH Sale (batch, -5%):" or "Net AH Sale (-5%):"
        GameTooltip:AddDoubleLine(saleLabel, FormatMoney(profitData.netRevenue), 0.9, 0.9, 0.9, 1, 1, 1)
        GameTooltip:AddDoubleLine("Direct AH Profit:", FormatProfitRangeText(
            profitData.directProfit, nil, nil,
            profitData.directMarginPct, nil, nil, false),
            0.9, 0.9, 0.9, 1, 1, 1)
    end
    if cost.optimalSavings and cost.optimalSavings > 0 and not cost.hasMissing then
        GameTooltip:AddDoubleLine("Ground-Up Optimal:",
            string.format("%s %s(-%s)|r", FormatMoney(cost.groundUpCost), ProfitHex(1, true), FormatMoney(cost.optimalSavings)),
            0.75, 0.75, 0.75, 1, 1, 1)
    end
    if profitData.vendorRevenue and profitData.vendorRevenue > 0 then
        GameTooltip:AddDoubleLine("Vendor Profit (Direct):", FormatProfitRangeText(
            profitData.vendorDirectProfit, profitData.vendorDirectProfitMin, profitData.vendorDirectProfitMax,
            profitData.vendorDirectMarginPct, profitData.vendorDirectMarginPctMin, profitData.vendorDirectMarginPctMax, hasRange),
            0.9, 0.9, 0.9, 1, 1, 1)
    end
    if profitData.hasWarnings and #profitData.warnings > 0 then
        GameTooltip:AddLine(" ")
        for _, w in ipairs(profitData.warnings) do
            GameTooltip:AddLine("Warning: " .. w, 1, 0.6, 0.2, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Basis: Direct AH material cost.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
end

local function GetRowLabel(row)
    if not row then return nil end
    if type(row.Label) == "table" or type(row.Label) == "userdata" then return row.Label end
    if row.GetFontString then
        local fs = row:GetFontString()
        if type(fs) == "table" or type(fs) == "userdata" then return fs end
    end
    return nil
end

local function GetRowSkillUps(row)
    if not row then return nil end
    for _, key in ipairs({ "SkillUps", "SkillUpIcon", "DifficultyIcon" }) do
        local region = row[key]
        if type(region) == "table" or type(region) == "userdata" then
            return region
        end
    end
    return nil
end

local function FindHorizontalAnchorPoint(region)
    if not region or not region.GetPoint then return nil end
    local count = region.GetNumPoints and region:GetNumPoints() or 1
    local fallback = nil
    for idx = count, 1, -1 do
        local p, rel, rp, x, y = region:GetPoint(idx)
        if p then
            if p == "LEFT" or p == "TOPLEFT" or p == "BOTTOMLEFT" then
                return idx, p, rel, rp, tonumber(x) or 0, tonumber(y) or 0
            elseif not fallback then
                fallback = { idx, p, rel, rp, tonumber(x) or 0, tonumber(y) or 0 }
            end
        end
    end
    if fallback then
        return fallback[1], fallback[2], fallback[3], fallback[4], fallback[5], fallback[6]
    end
    return nil
end

local function ApplyRegionShiftX(region, row, key, shiftX)
    if not region or not region.SetPoint then return end
    local _, p, rel, rp, curX, curY = FindHorizontalAnchorPoint(region)
    if not p then return end

    local baseKey = "_msBaseX_" .. key
    local shiftedKey = "_msShiftedX_" .. key

    local baseX = curX
    if row[shiftedKey] ~= nil and math.abs(curX - row[shiftedKey]) < 0.05 then
        baseX = row[baseKey]
    else
        row[baseKey] = curX
    end

    local targetX = baseX + shiftX
    row[shiftedKey] = targetX
    if math.abs(curX - targetX) >= 0.05 then
        if rel ~= nil then
            region:SetPoint(p, rel, rp, targetX, curY)
        else
            region:SetPoint(p, targetX, curY)
        end
    end
end

local function RestoreRegionShiftX(region, row, key)
    if not region or not region.SetPoint then return end
    local baseKey = "_msBaseX_" .. key
    local shiftedKey = "_msShiftedX_" .. key
    if row[baseKey] == nil or row[shiftedKey] == nil then return end

    local _, p, rel, rp, curX, curY = FindHorizontalAnchorPoint(region)
    if p and math.abs(curX - row[shiftedKey]) < 0.05 then
        if rel ~= nil then
            region:SetPoint(p, rel, rp, row[baseKey], curY)
        else
            region:SetPoint(p, row[baseKey], curY)
        end
    end
    row[baseKey] = nil
    row[shiftedKey] = nil
end

-- Shift Blizzard's skill-up chevron and label cleanly to the right of our left-edge
-- profit arrow gutter without double-shifting when one is anchored to the other.
local function ApplyRowArrowShift(row)
    local skillUps = GetRowSkillUps(row)
    local label = GetRowLabel(row)
    if not skillUps then return end

    if label and DependsOnRegion(skillUps, label) then
        ApplyRegionShiftX(label, row, "label", MODERN_ARROW_SHIFT_X)
    elseif label and DependsOnRegion(label, skillUps) then
        ApplyRegionShiftX(skillUps, row, "skillups", MODERN_ARROW_SHIFT_X)
    else
        ApplyRegionShiftX(skillUps, row, "skillups", MODERN_ARROW_SHIFT_X)
        if label then
            ApplyRegionShiftX(label, row, "label", MODERN_ARROW_SHIFT_X)
        end
    end
end

local function RestoreRowArrowShift(row)
    if not row then return end
    RestoreRegionShiftX(GetRowSkillUps(row), row, "skillups")
    RestoreRegionShiftX(GetRowLabel(row), row, "label")
end

local function GetFontStringWidth(fs)
    if not fs then return 0 end
    local w = 0
    if fs.GetUnboundedStringWidth then
        local raw = fs:GetUnboundedStringWidth()
        w = tonumber(raw) or 0
    end
    if w <= 0 and fs.GetStringWidth then
        local raw = fs:GetStringWidth()
        w = tonumber(raw) or 0
    end
    return w
end

local function GetRowExtraRightContentWidth(row, label, profitText, numAvailable)
    local extraW = 0
    local seen = {}
    local skillUps = GetRowSkillUps(row)
    local arrowBtn = row._msArrowBtn

    local function CheckRegion(reg)
        if not reg or seen[reg] or reg == label or reg == profitText or reg == arrowBtn or reg == skillUps then return end
        seen[reg] = true
        if type(reg) ~= "table" and type(reg) ~= "userdata" then return end
        if reg.IsShown and not reg:IsShown() then return end
        if skillUps and DependsOnRegion(reg, skillUps) then return end
        if arrowBtn and DependsOnRegion(reg, arrowBtn) then return end
        local isFontString = (reg.GetObjectType and reg:GetObjectType() == "FontString")
            or (reg.GetText and (reg.GetUnboundedStringWidth or reg.GetStringWidth))
        if not isFontString then return end
        local txt = reg.GetText and reg:GetText()
        if not txt or txt == "" then return end
        local w = GetFontStringWidth(reg)
        if w > 0 then
            extraW = extraW + w + 6
        end
    end

    if row.Count then CheckRegion(row.Count) end
    if row.GetName then
        local rName = row:GetName()
        if rName and _G[rName .. "Count"] then
            CheckRegion(_G[rName .. "Count"])
        end
    end
    if row.GetRegions then
        local regions = { row:GetRegions() }
        for _, reg in ipairs(regions) do
            CheckRegion(reg)
        end
    end
    if row.GetChildren then
        local children = { row:GetChildren() }
        for _, child in ipairs(children) do
            if child and child ~= arrowBtn and child ~= skillUps
                and (not child.IsShown or child:IsShown()) then
                CheckRegion(child)
                if child.GetRegions then
                    local childRegs = { child:GetRegions() }
                    for _, reg in ipairs(childRegs) do
                        CheckRegion(reg)
                    end
                end
            end
        end
    end

    -- Fallback width floor from Blizzard's live craftable count (e.g. " [11]"),
    -- so overlap is prevented even if the count badge lives in a custom widget or
    -- hasn't finished its first layout pass yet.
    local avail = tonumber(numAvailable) or 0
    local labelTxt = label and label.GetText and label:GetText() or ""
    if avail > 0 and not tostring(labelTxt):find("%[%d+%]") then
        local badgeText = "[" .. tostring(math.floor(avail)) .. "]"
        local minBadgeW = (#badgeText * 7) + 12
        if extraW < minBadgeW then
            extraW = minBadgeW
        end
    end

    return extraW
end

local function CanFitRowProfitText(row, profitText, numAvailable)
    local label = GetRowLabel(row)
    if not row or not label or not profitText then return true end

    local rowWidth = 0
    if row.GetLeft and row.GetRight then
        local rl, rr = row:GetLeft(), row:GetRight()
        if rl and rr and rr > rl then
            rowWidth = rr - rl
        end
    end
    if rowWidth <= 0 and row.GetWidth then
        local raw = row:GetWidth()
        rowWidth = tonumber(raw) or 0
    end
    if rowWidth <= 0 then return true end

    local labelWidth = GetFontStringWidth(label)
    local profitWidth = GetFontStringWidth(profitText)
    if labelWidth <= 0 or profitWidth <= 0 then
        return true
    end

    local geomLeftRel = 0
    if label.GetLeft and row.GetLeft then
        local ll, rl = label:GetLeft(), row:GetLeft()
        if ll and rl and ll >= rl then
            geomLeftRel = ll - rl
        end
    end
    local anchorLeftX = 0
    local _, _, rel, _, ax = FindHorizontalAnchorPoint(label)
    local skillUps = GetRowSkillUps(row)
    if ax then
        if rel == row or rel == nil then
            anchorLeftX = ax
        elseif skillUps and rel == skillUps then
            local _, _, sRel, _, sx = FindHorizontalAnchorPoint(skillUps)
            local rawW = skillUps.GetWidth and skillUps:GetWidth()
            local sw = tonumber(rawW) or 16
            if sx and (sRel == row or sRel == nil) then
                anchorLeftX = sx + sw + ax
            end
        end
    end
    local labelLeftRel = math.max(geomLeftRel, anchorLeftX)

    local extraRightW = GetRowExtraRightContentWidth(row, label, profitText, numAvailable)
    local contentRightRel = labelLeftRel + labelWidth + extraRightW
    local profitLeftRel = rowWidth - 6 - profitWidth
    return (contentRightRel + 8) <= profitLeftRel
end

local function ClearRowIndicators(row)
    if not row then return end
    if row._msArrowBtn then
        row._msArrowBtn.msRecipe = nil
        row._msArrowBtn.msProfitData = nil
        row._msArrowBtn:Hide()
    end
    if row._msProfitText then
        row._msProfitText:SetText("")
        row._msProfitText:Hide()
    end
    RestoreRowArrowShift(row)
end

local function EnsureRowIndicators(row)
    if not row._msArrowBtn then
        local btn = CreateFrame("Button", nil, row)
        btn:SetSize(11, 16)
        btn:SetPoint("LEFT", row, "LEFT", 0, 0)
        if row.GetFrameLevel and btn.SetFrameLevel then
            btn:SetFrameLevel(row:GetFrameLevel() + 2)
        end
        if btn.EnableMouse then btn:EnableMouse(true) end
        if btn.RegisterForClicks then btn:RegisterForClicks("LeftButtonUp", "RightButtonUp") end

        btn.chevrons = {}
        for idx = 1, 3 do
            local tex = btn:CreateTexture(nil, "OVERLAY")
            tex:SetTexture(PROFIT_CHEVRON_TEXTURE)
            tex:SetSize(9, 6)
            tex:Hide()
            btn.chevrons[idx] = tex
        end

        btn:SetScript("OnEnter", function(self)
            if self.msRecipe and self.msProfitData then
                ShowArrowProfitTooltip(self, self.msRecipe, self.msProfitData)
            end
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        end)
        btn:SetScript("OnClick", function(_, mouseButton)
            if row.Click then
                pcall(row.Click, row, mouseButton)
            elseif row.GetScript then
                local onClick = row:GetScript("OnClick")
                if onClick then pcall(onClick, row, mouseButton) end
            end
        end)
        btn:Hide()
        row._msArrowBtn = btn
    end

    if not row._msProfitText then
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        fs:SetJustifyH("RIGHT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        fs:Hide()
        row._msProfitText = fs
    end
end

local CHEVRON_LAYOUTS = {
    [1] = { sizeW = 9, sizeH = 7, offsets = { 0 } },
    [2] = { sizeW = 9, sizeH = 6, offsets = { 2.5, -2.5 } },
    [3] = { sizeW = 9, sizeH = 5.5, offsets = { 4, 0, -4 } },
}

local function ApplyRecipeRowIndicators(row, recipe, profitData, showArrows, showGold, showROI, numAvailable)
    if not row then return end
    if not (showArrows or showGold or showROI) then
        ClearRowIndicators(row)
        return
    end
    if not HasValidDirectProfit(recipe, profitData) then
        if row._msArrowBtn then
            row._msArrowBtn.msRecipe = nil
            row._msArrowBtn.msProfitData = nil
            row._msArrowBtn:Hide()
        end
        if row._msProfitText then
            row._msProfitText:SetText("")
            row._msProfitText:Hide()
        end
        if showArrows then
            ApplyRowArrowShift(row)
        else
            RestoreRowArrowShift(row)
        end
        return
    end

    EnsureRowIndicators(row)

    local arrowBtn = row._msArrowBtn
    local tier, dir = MarketSync.GetRecipeProfitArrowTier(profitData.directMarginPct)
    if showArrows and tier > 0 and dir ~= 0 then
        local layout = CHEVRON_LAYOUTS[tier] or CHEVRON_LAYOUTS[1]
        for idx = 1, 3 do
            local tex = arrowBtn.chevrons[idx]
            local yOff = layout.offsets[idx]
            if yOff ~= nil then
                tex:ClearAllPoints()
                tex:SetSize(layout.sizeW, layout.sizeH)
                tex:SetPoint("CENTER", arrowBtn, "CENTER", 0, yOff)
                if dir > 0 then
                    local r, g, b = ProfitRGB(1, true)
                    if tex.SetTexCoord then tex:SetTexCoord(0, 1, 0, 1) end
                    if tex.SetVertexColor then tex:SetVertexColor(r, g, b, 1) end
                else
                    local r, g, b = ProfitRGB(-1, false)
                    if tex.SetTexCoord then tex:SetTexCoord(0, 1, 1, 0) end
                    if tex.SetVertexColor then tex:SetVertexColor(r, g, b, 1) end
                end
                tex:Show()
            else
                tex:Hide()
            end
        end
        arrowBtn.msRecipe = recipe
        arrowBtn.msProfitData = profitData
        arrowBtn.msTier = tier
        arrowBtn.msDir = dir
        arrowBtn:Show()
    else
        arrowBtn.msRecipe = nil
        arrowBtn.msProfitData = nil
        arrowBtn.msTier = 0
        arrowBtn.msDir = 0
        arrowBtn:Hide()
    end

    if showArrows then
        ApplyRowArrowShift(row)
    else
        RestoreRowArrowShift(row)
    end

    local profitText = row._msProfitText
    if showGold or showROI then
        local textStr = FormatCompactRowProfit(profitData, showGold, showROI)
        if textStr and textStr ~= "" then
            profitText:SetText(textStr)
            if CanFitRowProfitText(row, profitText, numAvailable) then
                profitText:Show()
            else
                profitText:SetText("")
                profitText:Hide()
            end
        else
            profitText:SetText("")
            profitText:Hide()
        end
    else
        profitText:SetText("")
        profitText:Hide()
    end
end

local function GetRecipeListDisplayFlags()
    local enabled = (not MarketSyncDB) or (MarketSyncDB.EnableProfessionCraftInfo ~= false)
    if not enabled then
        return false, false, false
    end
    local showArrows = (not MarketSyncDB) or (MarketSyncDB.ShowRecipeListArrows ~= false)
    local showGold = (MarketSyncDB and MarketSyncDB.ShowRecipeListGold == true) or false
    local showROI = (MarketSyncDB and MarketSyncDB.ShowRecipeListROI == true) or false
    return showArrows, showGold, showROI
end

local function GetCachedRecipeProfit(cacheKey, buildRecipeFn)
    local now = GetTime and GetTime() or 0
    if recipeListCacheTime > 0 and (now - recipeListCacheTime) > RECIPE_LIST_CACHE_TTL then
        ClearRecipeListProfitCache()
    end
    if recipeListCacheTime == 0 then
        recipeListCacheTime = now
    end
    local cached = recipeListProfitCache[cacheKey]
    if cached ~= nil then
        if cached == false then return nil, nil end
        return cached.recipe, cached.profitData
    end
    local recipe = buildRecipeFn()
    if not recipe or not MarketSync.CalculateRecipeProfit then
        recipeListProfitCache[cacheKey] = false
        return nil, nil
    end
    local profitData = MarketSync.CalculateRecipeProfit(recipe)
    if not profitData or not profitData.costData then
        recipeListProfitCache[cacheKey] = false
        return nil, nil
    end
    recipeListProfitCache[cacheKey] = { recipe = recipe, profitData = profitData }
    return recipe, profitData
end

local function BuildClassicRecipeFromIndex(recipeIndex, recipeName)
    local numReagents = (GetTradeSkillNumReagents and GetTradeSkillNumReagents(recipeIndex)) or 0
    if numReagents == 0 then return nil end

    local recipeLink = GetTradeSkillItemLink and GetTradeSkillItemLink(recipeIndex)
    local outputItemID = ItemIDFromLink(recipeLink)

    local mats = {}
    for r = 1, numReagents do
        local rLink = GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(recipeIndex, r)
        local rID = ItemIDFromLink(rLink)
        local count = 1
        if GetTradeSkillReagentInfo then
            _, _, count = GetTradeSkillReagentInfo(recipeIndex, r)
        end
        if rID then
            table.insert(mats, { itemID = rID, qty = tonumber(count) or 1 })
        end
    end
    if #mats == 0 then return nil end

    local name = recipeName or (GetTradeSkillInfo and GetTradeSkillInfo(recipeIndex))
    local minMade, maxMade = 1, 1
    if GetTradeSkillNumMade then
        local qMin, qMax = GetTradeSkillNumMade(recipeIndex)
        minMade = math.max(1, tonumber(qMin) or 1)
        maxMade = math.max(minMade, tonumber(qMax) or minMade)
    end
    local numMade = (minMade + maxMade) / 2

    return {
        name = name,
        outputItemID = outputItemID,
        outputQty = numMade,
        outputQtyMin = minMade,
        outputQtyMax = maxMade,
        mats = mats,
        recipeIndex = recipeIndex,
    }
end

local function BuildModernRecipeFromID(recipeID, recipeInfo)
    if not recipeID or not C_TradeSkillUI or not C_TradeSkillUI.GetRecipeSchematic then
        return nil
    end
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
    if not schematic or not schematic.reagentSlotSchematics or #schematic.reagentSlotSchematics == 0 then
        return nil
    end

    local mats = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        if slot.required ~= false then
            local reqQty = tonumber(slot.quantityRequired) or 1
            if type(slot.reagents) == "table" and #slot.reagents > 0 then
                local firstReagent = slot.reagents[1]
                local rItemID = firstReagent and tonumber(firstReagent.itemID)
                if rItemID then
                    table.insert(mats, { itemID = rItemID, qty = reqQty })
                end
            end
        end
    end
    if #mats == 0 then return nil end

    local outputItemID = tonumber(schematic.outputItemID)
        or (recipeInfo and tonumber(recipeInfo.productID))
    if not outputItemID and C_TradeSkillUI.GetRecipeItemLink then
        outputItemID = ItemIDFromLink(C_TradeSkillUI.GetRecipeItemLink(recipeID))
    end
    local qMin = tonumber(schematic.quantityMin) or (recipeInfo and tonumber(recipeInfo.minMade))
    local qMax = tonumber(schematic.quantityMax) or (recipeInfo and tonumber(recipeInfo.maxMade))
    if (not qMin) and C_TradeSkillUI.GetRecipeNumMade then
        local okMade, mMin, mMax = pcall(C_TradeSkillUI.GetRecipeNumMade, recipeID)
        if okMade and mMin then
            qMin = tonumber(mMin)
            qMax = tonumber(mMax) or qMin
        end
    end
    qMin = math.max(1, math.floor(qMin or 1))
    qMax = math.max(qMin, math.floor(qMax or qMin))
    local numMade = (qMin + qMax) / 2

    return {
        name = (recipeInfo and recipeInfo.name) or schematic.name,
        outputItemID = outputItemID,
        outputQty = numMade,
        outputQtyMin = qMin,
        outputQtyMax = qMax,
        mats = mats,
        recipeIndex = recipeID,
    }
end

-- Resolve against the open profession, rather than cached indices from another
-- character or a previous filter state.
function MarketSync.JumpToProfessionItem(itemID)
    if not itemID or (InCombatLockdown and InCombatLockdown()) then return false end
    if TradeSkillFrame and TradeSkillFrame:IsShown() and GetNumTradeSkills then
        -- Expand headers first: collapsed categories hide recipe indices.
        if ExpandTradeSkillSubClass then
            for i = GetNumTradeSkills(), 1, -1 do
                local _, kind, _, expanded = GetTradeSkillInfo(i)
                if kind == "header" and not expanded then ExpandTradeSkillSubClass(i) end
            end
        end
        for i = 1, GetNumTradeSkills() do
            if ItemIDFromLink(GetTradeSkillItemLink(i)) == itemID then
                if TradeSkillFrame_SetSelection then TradeSkillFrame_SetSelection(i)
                elseif SelectTradeSkill then SelectTradeSkill(i) end
                if TradeSkillFrame_Update then TradeSkillFrame_Update() end
                return true
            end
        end
    elseif CraftFrame and CraftFrame:IsShown() and GetNumCrafts and GetCraftItemLink then
        if ExpandCraftSkillLine then
            for i = GetNumCrafts(), 1, -1 do
                local _, _, kind, _, expanded = GetCraftInfo(i)
                if kind == "header" and not expanded then ExpandCraftSkillLine(i) end
            end
        end
        for i = 1, GetNumCrafts() do
            if ItemIDFromLink(GetCraftItemLink(i)) == itemID then
                if CraftFrame_SetSelection then CraftFrame_SetSelection(i)
                elseif SelectCraft then SelectCraft(i) end
                if CraftFrame_Update then CraftFrame_Update() end
                return true
            end
        end
    elseif ProfessionsFrame and ProfessionsFrame:IsShown() and C_TradeSkillUI
        and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeItemLink then
        for _, recipeID in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
            local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
            if info and info.learned and ItemIDFromLink(C_TradeSkillUI.GetRecipeItemLink(recipeID)) == itemID
                and ProfessionsFrame.SelectRecipe then
                ProfessionsFrame:SelectRecipe(recipeID)
                return true
            end
        end
    end
    return false
end

local function HookProfessionItemButton(button, getItemID)
    if not button or button.marketSyncRecipeJump or not button.HookScript then return end
    button.marketSyncRecipeJump = true
    -- OnMouseUp observes right clicks without replacing native left-click or
    -- reagent-quality selection handlers and their click registrations.
    button:HookScript("OnMouseUp", function(self, mouseButton)
        if mouseButton == "RightButton" then MarketSync.JumpToProfessionItem(getItemID(self)) end
    end)
end

local function InitClassicCraftItemHooks()
    if not CraftFrame then return end
    HookProfessionItemButton(CraftIcon, function()
        return GetCraftItemLink and ItemIDFromLink(GetCraftItemLink(GetCraftSelectionIndex()))
    end)
    for r = 1, (MAX_CRAFT_REAGENTS or 8) do
        local reagentIndex = r
        HookProfessionItemButton(_G["CraftReagent" .. r], function()
            return GetCraftReagentItemLink
                and ItemIDFromLink(GetCraftReagentItemLink(GetCraftSelectionIndex(), reagentIndex))
        end)
    end
end

local function InitClassicTradeSkillHook()
    if not TradeSkillFrame then return end
    if MarketSync.TradeSkillHookInitialized then return end
    MarketSync.TradeSkillHookInitialized = true

    local infoFrame = CreateFrame("Frame", "MarketSyncCraftingInfo", TradeSkillFrame)
    infoFrame:SetSize(240, 52)
    -- Keep native profession controls above this informational overlay so
    -- MarketSync never visually masks reagent/action options.
    infoFrame:SetFrameLevel(TradeSkillFrame:GetFrameLevel() + 5)
    infoFrame:EnableMouse(true)

    -- Session recovery: ensure native Blizzard labels are not stuck to infoFrame from any prior session state
    if TradeSkillDescription and TradeSkillDescription.GetPoint then
        local pCount = TradeSkillDescription.GetNumPoints and TradeSkillDescription:GetNumPoints() or 1
        for pi = 1, pCount do
            local _, relTo = TradeSkillDescription:GetPoint(pi)
            if relTo == infoFrame or relTo == "MarketSyncCraftingInfo" then
                TradeSkillDescription:ClearAllPoints()
                if TradeSkillSkillIcon then
                    TradeSkillDescription:SetPoint("TOPLEFT", TradeSkillSkillIcon, "BOTTOMLEFT", 0, -10)
                end
                break
            end
        end
    end
    if TradeSkillReagentLabel and TradeSkillReagentLabel.GetPoint then
        local pCount = TradeSkillReagentLabel.GetNumPoints and TradeSkillReagentLabel:GetNumPoints() or 1
        for pi = 1, pCount do
            local _, relTo = TradeSkillReagentLabel:GetPoint(pi)
            if relTo == infoFrame or relTo == "MarketSyncCraftingInfo" then
                TradeSkillReagentLabel:ClearAllPoints()
                if TradeSkillSkillName then
                    TradeSkillReagentLabel:SetPoint("TOPLEFT", TradeSkillSkillName, "BOTTOMLEFT", 0, -10)
                end
                break
            end
        end
    end

    -- Labels
    infoFrame.costLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    infoFrame.costLabel:SetPoint("TOPLEFT", infoFrame, "TOPLEFT", 0, 0)
    infoFrame.costLabel:SetWidth(132)
    infoFrame.costLabel:SetJustifyH("LEFT")

    infoFrame.groundUpLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    infoFrame.groundUpLabel:SetPoint("TOPLEFT", infoFrame.costLabel, "BOTTOMLEFT", 0, -2)
    infoFrame.groundUpLabel:SetJustifyH("LEFT")

    infoFrame.profitLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    infoFrame.profitLabel:SetPoint("TOPLEFT", infoFrame.groundUpLabel, "BOTTOMLEFT", 0, -2)
    infoFrame.profitLabel:SetJustifyH("LEFT")

    infoFrame.warningLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
    infoFrame.warningLabel:SetPoint("TOPLEFT", infoFrame.profitLabel, "BOTTOMLEFT", 0, -2)
    infoFrame.warningLabel:SetJustifyH("LEFT")

    -- Breakdown toggle button
    local btnBreakdown = CreateFrame("Button", nil, infoFrame, "UIPanelButtonTemplate")
    btnBreakdown:SetSize(96, 18)
    btnBreakdown:SetPoint("TOPRIGHT", infoFrame, "TOPRIGHT", 0, 0)
    btnBreakdown:SetText("Breakdown")
    btnBreakdown:SetNormalFontObject("GameFontNormalSmall")
    btnBreakdown:SetHighlightFontObject("GameFontHighlightSmall")
    btnBreakdown:SetScript("OnClick", function()
        if treeFrame and treeFrame:IsShown() then
            treeFrame:Hide()
        else
            MarketSync.OpenCraftingTree(infoFrame.currentRecipe, TradeSkillFrame)
        end
    end)
    infoFrame.btnBreakdown = btnBreakdown

    local btnCraftList = CreateFrame("Button", nil, infoFrame, "UIPanelButtonTemplate")
    btnCraftList:SetSize(96, 18)
    btnCraftList:SetPoint("TOPRIGHT", btnBreakdown, "BOTTOMRIGHT", 0, -2)
    btnCraftList:SetText("+ Craft List")
    btnCraftList:SetNormalFontObject("GameFontNormalSmall")
    btnCraftList:SetScript("OnClick", function()
        local recipe = infoFrame.currentRecipe
        if recipe and MarketSync.OpenCraftListForRecipe then
            MarketSync.OpenCraftListForRecipe(recipe)
        end
    end)
    infoFrame.btnCraftList = btnCraftList

    local function UpdateCraftingInfo()
        if not MarketSyncDB or MarketSyncDB.EnableProfessionCraftInfo == false then
            infoFrame:Hide()
            return
        end

        local recipeIndex = GetTradeSkillSelectionIndex and GetTradeSkillSelectionIndex()
        if not recipeIndex or recipeIndex == 0 then
            infoFrame:Hide()
            return
        end

        local numReagents = (GetTradeSkillNumReagents and GetTradeSkillNumReagents(recipeIndex)) or 0
        HookProfessionItemButton(TradeSkillSkillIcon, function()
            return ItemIDFromLink(GetTradeSkillItemLink(GetTradeSkillSelectionIndex()))
        end)
        for r = 1, numReagents do
            local reagentIndex = r
            HookProfessionItemButton(_G["TradeSkillReagent" .. r], function()
                return ItemIDFromLink(GetTradeSkillReagentItemLink(GetTradeSkillSelectionIndex(), reagentIndex))
            end)
        end
        if numReagents == 0 then
            infoFrame:Hide()
            return
        end

        local recipeLink = GetTradeSkillItemLink and GetTradeSkillItemLink(recipeIndex)
        local outputItemID = nil
        if recipeLink then
            outputItemID = tonumber(recipeLink:match("item:(%d+)"))
        end

        local mats = {}
        for r = 1, numReagents do
            local rLink = GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(recipeIndex, r)
            local rID = rLink and tonumber(rLink:match("item:(%d+)"))
            local count = 1
            if GetTradeSkillReagentInfo then
                _, _, count = GetTradeSkillReagentInfo(recipeIndex, r)
            end
            if rID then
                table.insert(mats, { itemID = rID, qty = tonumber(count) or 1 })
            end
        end

        local recipeName = GetTradeSkillInfo and GetTradeSkillInfo(recipeIndex)
        local minMade, maxMade = 1, 1
        if GetTradeSkillNumMade then
            local qMin, qMax = GetTradeSkillNumMade(recipeIndex)
            minMade = math.max(1, tonumber(qMin) or 1)
            maxMade = math.max(minMade, tonumber(qMax) or minMade)
        end
        local numMade = (minMade + maxMade) / 2

        local recipe = {
            name = recipeName,
            outputItemID = outputItemID,
            outputQty = numMade,
            outputQtyMin = minMade,
            outputQtyMax = maxMade,
            mats = mats,
            recipeIndex = recipeIndex,
        }
        infoFrame.currentRecipe = recipe
        if outputItemID and outputItemID > 0 then
            btnCraftList:Enable()
        else
            btnCraftList:Disable()
        end

        local profitData = MarketSync.CalculateRecipeProfit(recipe)
        if not profitData or not profitData.costData then
            infoFrame:Hide()
            return
        end

        local cost = profitData.costData

        -- Direct Cost Line
        local directStr = FormatMoney(cost.directCraftCost)
        local groundUpStr = FormatMoney(cost.groundUpCost)

        -- Determine layout type:
        -- Single-column classic (Era/Vanilla/Anniversary): frame width <= 500 with detail pane below recipe list.
        -- Two-column classic (WoW Forever / WotLK / Cata): frame width > 500 with detail pane in right column.
        local detailScroll = TradeSkillDetailScrollFrame
        local frameWidth = TradeSkillFrame.GetWidth and TradeSkillFrame:GetWidth() or 0
        local isOneColumn = (frameWidth > 0 and frameWidth <= 500) and (detailScroll ~= nil)

        infoFrame:ClearAllPoints()

        if isOneColumn then
            -- Single-column classic layout (Era/Vanilla/Anniversary/TBC):
            -- 1. Place [Breakdown] and [+ Craft List] in the empty right half of the
            --    "Reagents:" header row so they NEVER cover the recipe name, tool
            --    requirements, cooldowns, descriptions, or reagent icons.
            -- 2. Place the Cost / Profit summary strip cleanly below the last reagent
            --    row inside TradeSkillDetailScrollChildFrame (or detailScroll fallback).
            local scrollChild = (detailScroll and detailScroll.GetScrollChild and detailScroll:GetScrollChild())
                or _G.TradeSkillDetailScrollChildFrame or detailScroll
            if infoFrame.SetParent then infoFrame:SetParent(scrollChild) end
            if scrollChild and scrollChild.GetFrameLevel and infoFrame.SetFrameLevel then
                infoFrame:SetFrameLevel(scrollChild:GetFrameLevel() + 5)
            end

            local lastLeftIdx = (numReagents % 2 == 0) and math.max(1, numReagents - 1) or numReagents
            local bottomAnchor = _G["TradeSkillReagent" .. lastLeftIdx]
                or TradeSkillReagentLabel or detailScroll
            if bottomAnchor == detailScroll then
                infoFrame:SetPoint("BOTTOMLEFT", detailScroll, "BOTTOMLEFT", 8, 4)
            else
                infoFrame:SetPoint("TOPLEFT", bottomAnchor, "BOTTOMLEFT", 2, -6)
            end
            infoFrame:SetSize(288, 30)

            if btnBreakdown.SetParent then btnBreakdown:SetParent(infoFrame) end
            if btnCraftList.SetParent then btnCraftList:SetParent(infoFrame) end
            btnBreakdown:ClearAllPoints()
            if TradeSkillReagentLabel then
                btnBreakdown:SetPoint("LEFT", TradeSkillReagentLabel, "RIGHT", 14, 0)
            else
                btnBreakdown:SetPoint("TOPRIGHT", infoFrame, "TOPRIGHT", -74, 0)
            end
            btnBreakdown:SetSize(74, 18)
            btnBreakdown:SetText("Breakdown")
            btnBreakdown:Show()

            btnCraftList:ClearAllPoints()
            btnCraftList:SetPoint("LEFT", btnBreakdown, "RIGHT", 4, 0)
            btnCraftList:SetSize(76, 18)
            btnCraftList:SetText("+ Craft List")
            btnCraftList:Show()

            -- Labels: full-width clean lines below the reagent slots
            local yieldTag = FormatYieldTag(cost)
            infoFrame.costLabel:ClearAllPoints()
            infoFrame.costLabel:SetPoint("TOPLEFT", infoFrame, "TOPLEFT", 0, 0)
            infoFrame.costLabel:SetWidth(286)
            if cost.optimalSavings > 0 then
                infoFrame.costLabel:SetText(string.format("Cost%s: %s %s(Optimal: %s)|r", yieldTag, directStr, ProfitHex(1, true), groundUpStr))
            else
                infoFrame.costLabel:SetText("Cost" .. yieldTag .. ": " .. directStr)
            end
            infoFrame.costLabel:Show()

            infoFrame.groundUpLabel:Hide()

            infoFrame.profitLabel:ClearAllPoints()
            infoFrame.profitLabel:SetPoint("TOPLEFT", infoFrame.costLabel, "BOTTOMLEFT", 0, -2)
            infoFrame.profitLabel:SetWidth(286)
            infoFrame.profitLabel:SetText(FormatProfessionProfit(profitData, cost, outputItemID))
            infoFrame.profitLabel:Show()

            if profitData.hasWarnings and #profitData.warnings > 0 then
                infoFrame.warningLabel:ClearAllPoints()
                infoFrame.warningLabel:SetPoint("TOPLEFT", infoFrame.profitLabel, "BOTTOMLEFT", 0, -2)
                infoFrame.warningLabel:SetWidth(286)
                infoFrame.warningLabel:SetText("|cffff9900! Price warnings (hover for details)|r")
                infoFrame.warningLabel:Show()
            else
                infoFrame.warningLabel:Hide()
            end

            local profitHeight = infoFrame.profitLabel.GetStringHeight and infoFrame.profitLabel:GetStringHeight() or 24
            infoFrame:SetHeight(18 + math.max(12, profitHeight) + (infoFrame.warningLabel:IsShown() and 14 or 0))

            if detailScroll and detailScroll.UpdateScrollChildRect then
                pcall(detailScroll.UpdateScrollChildRect, detailScroll)
            end
        else
            -- Two-column classic layout (WoW Forever / WotLK / Cata)
            -- Detail pane is on the right column with plenty of width.
            if infoFrame.SetParent then infoFrame:SetParent(TradeSkillFrame) end
            if infoFrame.SetFrameLevel and TradeSkillFrame.GetFrameLevel then
                infoFrame:SetFrameLevel(TradeSkillFrame:GetFrameLevel() + 5)
            end
            local width = 240
            infoFrame:SetWidth(width)

            infoFrame.costLabel:ClearAllPoints()
            infoFrame.costLabel:SetPoint("TOPLEFT", infoFrame, "TOPLEFT", 0, 0)
            infoFrame.costLabel:SetWidth(width)
            infoFrame.costLabel:SetText("To Craft" .. FormatYieldTag(cost) .. ": " .. directStr)
            infoFrame.costLabel:Show()

            infoFrame.groundUpLabel:ClearAllPoints()
            infoFrame.groundUpLabel:SetPoint("TOPLEFT", infoFrame.costLabel, "BOTTOMLEFT", 0, -2)
            infoFrame.groundUpLabel:SetWidth(width)
            if cost.optimalSavings > 0 then
                local saveStr = FormatMoney(cost.optimalSavings)
                infoFrame.groundUpLabel:SetText(string.format("Ground-Up: %s %s(-%s / %d%%)|r", groundUpStr, ProfitHex(1, true), saveStr, cost.optimalSavingsPct))
            else
                infoFrame.groundUpLabel:SetText("Ground-Up: " .. groundUpStr)
            end
            infoFrame.groundUpLabel:Show()

            infoFrame.profitLabel:ClearAllPoints()
            infoFrame.profitLabel:SetPoint("TOPLEFT", infoFrame.groundUpLabel, "BOTTOMLEFT", 0, -2)
            infoFrame.profitLabel:SetWidth(width)
            infoFrame.profitLabel:SetText(FormatProfessionProfit(profitData, cost, outputItemID))
            infoFrame.profitLabel:Show()

            if profitData.hasWarnings and #profitData.warnings > 0 then
                infoFrame.warningLabel:ClearAllPoints()
                infoFrame.warningLabel:SetPoint("TOPLEFT", infoFrame.profitLabel, "BOTTOMLEFT", 0, -2)
                infoFrame.warningLabel:SetWidth(width)
                infoFrame.warningLabel:SetText("|cffff9900Warning: " .. table.concat(profitData.warnings, ", ") .. "|r")
                infoFrame.warningLabel:Show()
            else
                infoFrame.warningLabel:Hide()
            end

            local textHeight = 0
            for _, label in ipairs({ infoFrame.costLabel, infoFrame.groundUpLabel,
                infoFrame.profitLabel, infoFrame.warningLabel }) do
                if label:IsShown() then
                    textHeight = textHeight + (label.GetStringHeight and label:GetStringHeight() or 12) + 2
                end
            end

            btnBreakdown:ClearAllPoints()
            btnBreakdown:SetPoint("TOPLEFT", infoFrame, "TOPLEFT", 0, -textHeight - 4)
            btnBreakdown:SetSize(96, 18)
            btnBreakdown:SetText("Breakdown")
            btnBreakdown:Show()

            btnCraftList:ClearAllPoints()
            btnCraftList:SetPoint("LEFT", btnBreakdown, "RIGHT", 4, 0)
            btnCraftList:SetSize(96, 18)
            btnCraftList:SetText("+ Craft List")
            btnCraftList:Show()

            infoFrame:SetSize(width, textHeight + 26)

            -- Anchor cleanly inside the right column without touching native Blizzard labels
            if AuctionatorCraftingInfo and AuctionatorCraftingInfo:IsShown()
                and not DependsOnRegion(AuctionatorCraftingInfo, infoFrame) then
                infoFrame:SetPoint("TOPLEFT", AuctionatorCraftingInfo, "BOTTOMLEFT", 0, -4)
            elseif detailScroll then
                infoFrame:SetPoint("TOPLEFT", detailScroll, "TOPLEFT", 0, 0)
            else
                infoFrame:SetPoint("TOPLEFT", TradeSkillFrame, "TOPLEFT", 210, -120)
            end
        end

        -- Rich hover details for info frame
        infoFrame:SetScript("OnEnter", function(self)
            ShowProfessionInfoTooltip(self, self.currentRecipe, profitData, cost, directStr, groundUpStr)
        end)
        infoFrame:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        infoFrame:Show()
    end

    local function RefreshClassicRecipeList()
        if not TradeSkillFrame or not TradeSkillFrame:IsShown() then return end
        local showArrows, showGold, showROI = GetRecipeListDisplayFlags()
        local numDisplayed = TRADE_SKILLS_DISPLAYED or 8
        local offset = (FauxScrollFrame_GetOffset and TradeSkillListScrollFrame)
            and FauxScrollFrame_GetOffset(TradeSkillListScrollFrame) or 0
        for i = 1, numDisplayed do
            local row = _G["TradeSkillSkill" .. i]
            if row then
                if (not (showArrows or showGold or showROI)) or (row.IsShown and not row:IsShown()) then
                    ClearRowIndicators(row)
                else
                    local skillIndex = i + offset
                    local skillName, skillType, numAvailable = GetTradeSkillInfo and GetTradeSkillInfo(skillIndex)
                    if not skillName or skillType == "header" or skillType == "subheader" then
                        ClearRowIndicators(row)
                    else
                        local cacheKey = "classic:" .. tostring(skillIndex) .. ":" .. tostring(skillName)
                        local recipe, profitData = GetCachedRecipeProfit(cacheKey, function()
                            return BuildClassicRecipeFromIndex(skillIndex, skillName)
                        end)
                        ApplyRecipeRowIndicators(row, recipe, profitData, showArrows, showGold, showROI, numAvailable)
                    end
                end
            end
        end
    end

    hooksecurefunc("TradeSkillFrame_SetSelection", function()
        UpdateCraftingInfo()
        RefreshClassicRecipeList()
    end)

    if type(TradeSkillFrame_Update) == "function" then
        hooksecurefunc("TradeSkillFrame_Update", RefreshClassicRecipeList)
    end

    infoFrame:SetScript("OnShow", function()
        UpdateCraftingInfo()
        RefreshClassicRecipeList()
    end)
    infoFrame:SetScript("OnHide", function()
        if treeFrame then treeFrame:Hide() end
    end)

    local prevRefresh = MarketSync.RefreshCraftingInfoUI
    MarketSync.RefreshCraftingInfoUI = function()
        if prevRefresh then prevRefresh() end
        if TradeSkillFrame and TradeSkillFrame:IsShown() then
            UpdateCraftingInfo()
            RefreshClassicRecipeList()
        end
    end
end

-- ================================================================
-- BLIZZARD MODERN PROFESSIONS HOOK (Dragonflight / TWW)
-- ================================================================

local function InitModernProfessionsHook()
    if not ProfessionsFrame or not ProfessionsFrame.CraftingPage or not ProfessionsFrame.CraftingPage.SchematicForm then
        return
    end
    if MarketSync.ProfessionsHookInitialized then return end
    MarketSync.ProfessionsHookInitialized = true

    local schematicForm = ProfessionsFrame.CraftingPage.SchematicForm
    local infoFrame = CreateFrame("Frame", "MarketSyncCraftingInfoProfessionsFrame", schematicForm)
    infoFrame:SetSize(330, 74)
    -- The default +1 child layer leaves native reagent selectors in front.
    infoFrame:SetFrameLevel(schematicForm:GetFrameLevel() + 1)
    infoFrame:EnableMouse(true)

    infoFrame.costLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    infoFrame.costLabel:SetPoint("TOPLEFT", infoFrame, "TOPLEFT", 0, 0)
    infoFrame.costLabel:SetWidth(330)
    infoFrame.costLabel:SetJustifyH("LEFT")

    infoFrame.groundUpLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    infoFrame.groundUpLabel:SetPoint("TOPLEFT", infoFrame.costLabel, "BOTTOMLEFT", 0, -3)
    infoFrame.groundUpLabel:SetWidth(330)
    infoFrame.groundUpLabel:SetJustifyH("LEFT")

    infoFrame.profitLabel = infoFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    infoFrame.profitLabel:SetPoint("TOPLEFT", infoFrame.groundUpLabel, "BOTTOMLEFT", 0, -3)
    infoFrame.profitLabel:SetWidth(330)
    infoFrame.profitLabel:SetJustifyH("LEFT")

    local btnBreakdown = CreateFrame("Button", nil, infoFrame, "UIPanelButtonTemplate")
    btnBreakdown:SetSize(86, 20)
    btnBreakdown:SetText("Breakdown")
    btnBreakdown:SetNormalFontObject("GameFontNormalSmall")
    btnBreakdown:SetHighlightFontObject("GameFontHighlightSmall")
    btnBreakdown:SetScript("OnClick", function()
        if treeFrame and treeFrame:IsShown() then
            treeFrame:Hide()
        else
            MarketSync.OpenCraftingTree(infoFrame.currentRecipe, ProfessionsFrame)
        end
    end)
    infoFrame.btnBreakdown = btnBreakdown

    local btnCraftList = CreateFrame("Button", nil, infoFrame, "UIPanelButtonTemplate")
    btnCraftList:SetSize(86, 20)
    btnCraftList:SetPoint("LEFT", btnBreakdown, "RIGHT", 6, 0)
    btnCraftList:SetText("+ Craft List")
    btnCraftList:SetNormalFontObject("GameFontNormalSmall")
    btnCraftList:SetScript("OnClick", function()
        local recipe = infoFrame.currentRecipe
        if recipe and MarketSync.OpenCraftListForRecipe then
            MarketSync.OpenCraftListForRecipe(recipe)
        end
    end)
    infoFrame.btnCraftList = btnCraftList

    local function UpdateModernCraftingInfo()
        for _, slots in pairs(schematicForm.reagentSlots or {}) do
            for _, slot in ipairs(slots) do
                HookProfessionItemButton(slot.Button, function(button)
                    local reagent = button.GetReagent and button:GetReagent()
                    return reagent and reagent.itemID
                end)
            end
        end
        HookProfessionItemButton(schematicForm.OutputIcon, function()
            local info = schematicForm.GetRecipeInfo and schematicForm:GetRecipeInfo()
            return info and C_TradeSkillUI.GetRecipeItemLink
                and ItemIDFromLink(C_TradeSkillUI.GetRecipeItemLink(info.recipeID))
        end)
        if not MarketSyncDB or MarketSyncDB.EnableProfessionCraftInfo == false then
            infoFrame:Hide()
            return
        end

        local recipeInfo = schematicForm.GetRecipeInfo and schematicForm:GetRecipeInfo()
        if not recipeInfo or not recipeInfo.recipeID then
            infoFrame:Hide()
            return
        end

        local recipeID = recipeInfo.recipeID
        local schematic = C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic
            and C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
        if not schematic or not schematic.reagentSlotSchematics or #schematic.reagentSlotSchematics == 0 then
            infoFrame:Hide()
            return
        end

        local mats = {}
        for _, slot in ipairs(schematic.reagentSlotSchematics) do
            local reqQty = tonumber(slot.quantityRequired) or 1
            if type(slot.reagents) == "table" and #slot.reagents > 0 then
                local firstReagent = slot.reagents[1]
                local rItemID = firstReagent and tonumber(firstReagent.itemID)
                if rItemID then
                    table.insert(mats, { itemID = rItemID, qty = reqQty })
                end
            end
        end

        local outputItemID = tonumber(schematic.outputItemID) or tonumber(recipeInfo.productID)
        local qMin = tonumber(schematic.quantityMin) or tonumber(recipeInfo.minMade)
        local qMax = tonumber(schematic.quantityMax) or tonumber(recipeInfo.maxMade)
        if (not qMin) and C_TradeSkillUI and C_TradeSkillUI.GetRecipeNumMade then
            local okMade, mMin, mMax = pcall(C_TradeSkillUI.GetRecipeNumMade, recipeID)
            if okMade and mMin then
                qMin = tonumber(mMin)
                qMax = tonumber(mMax) or qMin
            end
        end
        qMin = math.max(1, math.floor(qMin or 1))
        qMax = math.max(qMin, math.floor(qMax or qMin))
        local numMade = (qMin + qMax) / 2

        local recipe = {
            name = recipeInfo.name,
            outputItemID = outputItemID,
            outputQty = numMade,
            outputQtyMin = qMin,
            outputQtyMax = qMax,
            mats = mats,
            recipeIndex = recipeID,
        }
        infoFrame.currentRecipe = recipe
        if outputItemID and outputItemID > 0 then
            btnCraftList:Enable()
        else
            btnCraftList:Disable()
        end

        local profitData = MarketSync.CalculateRecipeProfit(recipe)
        if not profitData or not profitData.costData then
            infoFrame:Hide()
            return
        end

        local cost = profitData.costData
        local directStr = FormatMoney(cost.directCraftCost)
        local groundUpStr = FormatMoney(cost.groundUpCost)

        infoFrame.costLabel:SetText("To Craft" .. FormatYieldTag(cost) .. ": " .. directStr)

        if cost.optimalSavings > 0 then
            local saveStr = FormatMoney(cost.optimalSavings)
            infoFrame.groundUpLabel:SetText(string.format("Ground-Up: %s %s(-%s / %d%%)|r", groundUpStr, ProfitHex(1, true), saveStr, cost.optimalSavingsPct))
        else
            infoFrame.groundUpLabel:SetText("Ground-Up: " .. groundUpStr)
        end
        local function IsWidgetShown(w)
            return type(w) == "table" and type(w.IsShown) == "function" and w:IsShown()
        end
        local enchantType = Enum and Enum.TradeskillRecipeType and Enum.TradeskillRecipeType.Enchant
        local hasEnchantSlot = IsWidgetShown(schematicForm.enchantSlot)
            or IsWidgetShown(schematicForm.EnchantSlot)
            or IsWidgetShown(schematicForm.salvageSlot)
            or (enchantType and schematic and schematic.recipeType == enchantType)
            or ((not outputItemID or outputItemID <= 0) and tostring(recipeInfo.name or ""):match("^Enchant "))

        local blockWidth = hasEnchantSlot and 196 or 330
        infoFrame:SetWidth(blockWidth)
        infoFrame.costLabel:SetWidth(blockWidth)
        infoFrame.groundUpLabel:SetWidth(blockWidth)
        infoFrame.profitLabel:SetWidth(blockWidth)
        infoFrame.profitLabel:SetText(FormatProfessionProfit(profitData, cost, outputItemID))
        infoFrame.profitLabel:Show()
        local profitHeight = infoFrame.profitLabel.GetStringHeight and infoFrame.profitLabel:GetStringHeight() or 24
        infoFrame:SetHeight(math.max(76, 34 + profitHeight + 28))

        infoFrame:ClearAllPoints()
        local reagents = schematicForm.Reagents
        local optionalReagents = schematicForm.OptionalReagents
        local anchor = (IsWidgetShown(optionalReagents)
            and not DependsOnRegion(optionalReagents, infoFrame)) and optionalReagents or reagents
        if AuctionatorCraftingInfoProfessionsFrame and AuctionatorCraftingInfoProfessionsFrame:IsShown()
            and not DependsOnRegion(AuctionatorCraftingInfoProfessionsFrame, infoFrame) then
            infoFrame:SetPoint("TOPLEFT", AuctionatorCraftingInfoProfessionsFrame, "BOTTOMLEFT", 0, -4)
        elseif anchor and not DependsOnRegion(anchor, infoFrame) then
            -- When an Enchant/Salvage target slot occupies the bottom-left below Reagents,
            -- shift our cost & button block into the open right column beside that slot.
            infoFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", hasEnchantSlot and 168 or 0, -10)
        else
            infoFrame:SetPoint("BOTTOMLEFT", schematicForm, "BOTTOMLEFT", hasEnchantSlot and 188 or 20, 16)
        end

        -- Place Breakdown and + Craft List directly below the profit/ROI block so they
        -- never collide with OutputText, RequiredTools, Description, or ROI text.
        btnBreakdown:ClearAllPoints()
        btnCraftList:ClearAllPoints()
        btnBreakdown:SetPoint("TOPLEFT", infoFrame.profitLabel, "BOTTOMLEFT", 0, -6)
        btnCraftList:SetPoint("LEFT", btnBreakdown, "RIGHT", 6, 0)

        infoFrame:SetScript("OnEnter", function(self)
            ShowProfessionInfoTooltip(self, self.currentRecipe, profitData, cost, directStr, groundUpStr)
        end)
        infoFrame:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)

        infoFrame:Show()
    end

    local function RefreshModernRecipeList()
        local recipeList = ProfessionsFrame and ProfessionsFrame.CraftingPage
            and ProfessionsFrame.CraftingPage.RecipeList
        local scrollBox = type(recipeList) == "table" and recipeList.ScrollBox or nil
        if type(scrollBox) ~= "table" or not scrollBox.ForEachFrame then return end

        local showArrows, showGold, showROI = GetRecipeListDisplayFlags()
        scrollBox:ForEachFrame(function(row)
            if not (showArrows or showGold or showROI) then
                ClearRowIndicators(row)
                return
            end
            local elementData = row.GetElementData and row:GetElementData()
            local data = elementData
            if type(elementData) == "table" then
                if type(elementData.GetData) == "function" then
                    data = elementData:GetData()
                elseif elementData.data then
                    data = elementData.data
                end
            end
            local recipeInfo = type(data) == "table" and data.recipeInfo or nil
            if not recipeInfo or not recipeInfo.recipeID then
                ClearRowIndicators(row)
                return
            end
            local recipeID = recipeInfo.recipeID
            local numAvailable = recipeInfo.numAvailable
            if numAvailable == nil and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
                local okInfo, liveInfo = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
                if okInfo and type(liveInfo) == "table" then
                    numAvailable = liveInfo.numAvailable
                end
            end
            local recipe, profitData = GetCachedRecipeProfit("modern:" .. tostring(recipeID), function()
                return BuildModernRecipeFromID(recipeID, recipeInfo)
            end)
            ApplyRecipeRowIndicators(row, recipe, profitData, showArrows, showGold, showROI, numAvailable)
        end)
    end

    hooksecurefunc(schematicForm, "Init", function()
        UpdateModernCraftingInfo()
        RefreshModernRecipeList()
    end)
    if schematicForm.RegisterCallback and ProfessionsRecipeSchematicFormMixin and ProfessionsRecipeSchematicFormMixin.Event then
        schematicForm:RegisterCallback(ProfessionsRecipeSchematicFormMixin.Event.AllocationsModified, UpdateModernCraftingInfo)
        schematicForm:RegisterCallback(ProfessionsRecipeSchematicFormMixin.Event.UseBestQualityModified, UpdateModernCraftingInfo)
    end

    local recipeList = ProfessionsFrame.CraftingPage.RecipeList
    local scrollBox = type(recipeList) == "table" and recipeList.ScrollBox or nil
    if type(scrollBox) == "table" and scrollBox.RegisterCallback then
        local evUpdate = ScrollBoxListMixin and ScrollBoxListMixin.Event and ScrollBoxListMixin.Event.OnUpdate or "OnUpdate"
        local evAcquired = ScrollBoxListMixin and ScrollBoxListMixin.Event and ScrollBoxListMixin.Event.OnAcquiredFrame
        pcall(scrollBox.RegisterCallback, scrollBox, evUpdate, RefreshModernRecipeList)
        if evAcquired then
            pcall(scrollBox.RegisterCallback, scrollBox, evAcquired, RefreshModernRecipeList)
        end
    end
    if type(recipeList) == "table" and recipeList.HookScript then
        pcall(recipeList.HookScript, recipeList, "OnShow", RefreshModernRecipeList)
    end

    local prevRefresh = MarketSync.RefreshCraftingInfoUI
    MarketSync.RefreshCraftingInfoUI = function()
        if prevRefresh then prevRefresh() end
        if ProfessionsFrame and ProfessionsFrame:IsShown() then
            UpdateModernCraftingInfo()
            RefreshModernRecipeList()
        end
    end
end

-- ================================================================
-- EVENT REGISTRATION & LIFECYCLE
-- ================================================================

local hookWatcher = CreateFrame("Frame")
hookWatcher:RegisterEvent("ADDON_LOADED")
hookWatcher:RegisterEvent("TRADE_SKILL_SHOW")
-- CRAFT_SHOW belongs to the older Craft UI and is absent on modern clients.
-- Validate before registering: some clients report an unknown event even when
-- RegisterEvent is called inside pcall.
local canRegisterCraftShow
if C_EventUtils and C_EventUtils.IsEventValid then
    canRegisterCraftShow = C_EventUtils.IsEventValid("CRAFT_SHOW")
else
    canRegisterCraftShow = type(GetCraftInfo) == "function" and type(GetCraftItemLink) == "function"
end
if canRegisterCraftShow then hookWatcher:RegisterEvent("CRAFT_SHOW") end

hookWatcher:SetScript("OnEvent", function(self, event, arg1)
    if event == "CRAFT_SHOW" then
        InitClassicCraftItemHooks()
    elseif event == "TRADE_SKILL_SHOW" then
        ClearRecipeListProfitCache()
        InitClassicTradeSkillHook()
    elseif event == "ADDON_LOADED" then
        if arg1 == "Blizzard_TradeSkillUI" or arg1 == "Blizzard_CraftUI" then
            InitClassicTradeSkillHook()
            InitClassicCraftItemHooks()
        elseif arg1 == "Blizzard_Professions" then
            InitModernProfessionsHook()
        end
    end
end)

-- Attempt immediate initialization if frame is already present
InitClassicCraftItemHooks()
if TradeSkillFrame then
    InitClassicTradeSkillHook()
end
if ProfessionsFrame then
    InitModernProfessionsHook()
end
