-- =============================================================
-- MarketSync - Init, Minimap, Options, Slash Commands
-- Entry point that ties all modules together
-- =============================================================

local ADDON_NAME = MarketSync.ADDON_NAME
local category  -- Forward declaration for minimap/options access

if not StaticPopupDialogs then StaticPopupDialogs = {} end
StaticPopupDialogs["MARKETSYNC_CONFIRM_SESSION_MUTE"] = {
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        MarketSyncDB.NotificationMuteConfirmed = true
        if MarketSync.ToggleNotificationMute then MarketSync.ToggleNotificationMute() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["MARKETSYNC_CONFIRM_MARKET_DATA_RESET"] = {
    button2 = CANCEL or MarketSync.L("POPUP_CANCEL"),
    OnAccept = function()
        if MarketSync.IsSyncBusy and MarketSync.IsSyncBusy() then
            print("|cFFFF8800[MarketSync]|r " .. MarketSync.L("MSG_RESET_CANCELED"))
            return
        end
        local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
        if not realmDB then return end
        realmDB.PersonalData = {}
        realmDB.GuildData = {}
        realmDB.ItemMetadata = {}
        realmDB.HistoryLog = {}
        realmDB.NeutralData = {}
        realmDB.NeutralMeta = {}
        realmDB.NeutralSync = {}
        for _, key in ipairs({"PersonalScanTime", "PersonalScanCharacter", "FullScanTime", "PartialScanTime",
            "LatestBucket", "SwarmTSF", "NeutralVerifiedDay", "NeutralScanTime",
            "NeutralScanCharacter", "NeutralSwarmTSF", "CachedScanStats"}) do
            realmDB[key] = nil
        end
        if MarketSyncDB then MarketSyncDB.LastFullScanAt = nil end
        if MarketSync.InvalidateIndexCache then MarketSync.InvalidateIndexCache() end
        if ReloadUI then ReloadUI() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function RefreshLocalizedPopupText()
    local muteDialog = StaticPopupDialogs["MARKETSYNC_CONFIRM_SESSION_MUTE"]
    muteDialog.text = MarketSync.L("POPUP_MUTE_TEXT")
    muteDialog.button1 = YES or MarketSync.L("POPUP_OKAY")
    muteDialog.button2 = NO or MarketSync.L("POPUP_CANCEL")
    local resetDialog = StaticPopupDialogs["MARKETSYNC_CONFIRM_MARKET_DATA_RESET"]
    resetDialog.text = MarketSync.L("POPUP_RESET_TEXT")
    resetDialog.button1 = MarketSync.L("POPUP_RESET_BUTTON")
    resetDialog.button2 = CANCEL or MarketSync.L("POPUP_CANCEL")
end

RefreshLocalizedPopupText()

-- ================================================================
-- MINIMAP BUTTON
-- ================================================================
local function CanOpenLedgerFromMinimap()
    return type(MarketSync.OpenLedgerShortcut) == "function"
        and MarketSync.CanOpenLedger and MarketSync.CanOpenLedger()
end

local function HandleMinimapClick(button)
    if button == "LeftButton" and IsShiftKeyDown and IsShiftKeyDown() then
        if not MarketSyncDB.NotificationMuteConfirmed then
            StaticPopup_Show("MARKETSYNC_CONFIRM_SESSION_MUTE")
        elseif MarketSync.ToggleNotificationMute then
            MarketSync.ToggleNotificationMute()
        end
        return
    elseif button == "RightButton" then
        local openedLedger = not (IsShiftKeyDown and IsShiftKeyDown())
            and CanOpenLedgerFromMinimap() and MarketSync.OpenLedgerShortcut()
        if not openedLedger and MarketSync.OpenSettings then MarketSync.OpenSettings() end
    elseif button == "MiddleButton" then
        if MarketSync_ToggleUI then
            MarketSync_ToggleUI()
            -- Switch to Alerts tab (Tab 5)
            if MarketSync.SelectMainFrameTab then
                MarketSync.SelectMainFrameTab(5)
            elseif MarketSyncMainFrame and MarketSyncMainFrame.tabs and MarketSyncMainFrame.tabs[5] then
                MarketSyncMainFrame.tabs[5]:Click()
            end
        end
    else
        if MarketSync_ToggleUI then
            MarketSync_ToggleUI()
        end
    end
    -- Stop flashing on any click
    if MarketSync.StopMinimapFlash then
        MarketSync.StopMinimapFlash()
    end
end

local function PopulateMinimapTooltip(tooltip)
    tooltip:AddLine("MarketSync")
    tooltip:AddLine(" ")
    tooltip:AddLine(MarketSync.L("MINIMAP_LEFT"))
    if CanOpenLedgerFromMinimap() then
        tooltip:AddLine(MarketSync.L("MINIMAP_RIGHT_LEDGER"))
        tooltip:AddLine(MarketSync.L("MINIMAP_SHIFT_RIGHT_SETTINGS"))
    else
        tooltip:AddLine(MarketSync.L("MINIMAP_RIGHT_SETTINGS"))
    end
    tooltip:AddLine(MarketSync.L("MINIMAP_MIDDLE"))
    tooltip:AddLine(MarketSync.L("MINIMAP_SHIFT_LEFT"))
    if MarketSync.NotificationsMuted then
        tooltip:AddLine(MarketSync.L("MINIMAP_MUTED"))
    end
end

-- Blizzard Addon Compartment dropdown hooks (WoW Forever / Retail)
function MarketSync_OnAddonCompartmentClick(_, buttonName)
    HandleMinimapClick(buttonName)
end

function MarketSync_OnAddonCompartmentEnter(_, menuButtonFrame)
    if not GameTooltip or not menuButtonFrame then return end
    GameTooltip:SetOwner(menuButtonFrame, "ANCHOR_LEFT")
    PopulateMinimapTooltip(GameTooltip)
    GameTooltip:Show()
end

function MarketSync_OnAddonCompartmentLeave()
    if GameTooltip then GameTooltip:Hide() end
end

local function CreateMinimapButton()
    if not MarketSyncDB.MinimapIcon then MarketSyncDB.MinimapIcon = { hide = false, minimapPos = 225 } end
    
    local ldb = LibStub("LibDataBroker-1.1")
    local icon = LibStub("LibDBIcon-1.0")

    local MarketSyncLDB = ldb:NewDataObject("MarketSync", {
        type = "launcher",
        text = "MarketSync",
        icon = "Interface\\Icons\\INV_Misc_Coin_02",
        OnClick = function(_, button) HandleMinimapClick(button) end,
        OnTooltipShow = PopulateMinimapTooltip,
    })

    icon:Register("MarketSync", MarketSyncLDB, MarketSyncDB.MinimapIcon)
    if MarketSyncDB.MinimapIcon.hide then icon:Hide("MarketSync") end

    
    -- Re-implement Flashing Overlay on the frame LibDBIcon created
    local btn = icon:GetMinimapButton("MarketSync")
    if btn then
        local flash = btn:CreateTexture(nil, "OVERLAY")
        flash:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        flash:SetBlendMode("ADD")
        flash:SetAllPoints()
        flash:Hide()
        btn.flash = flash

        local flashGroup = flash:CreateAnimationGroup()
        local alpha = flashGroup:CreateAnimation("Alpha")
        alpha:SetFromAlpha(0)
        alpha:SetToAlpha(1)
        alpha:SetDuration(0.5)
        alpha:SetOrder(1)
        local alpha2 = flashGroup:CreateAnimation("Alpha")
        alpha2:SetFromAlpha(1)
        alpha2:SetToAlpha(0)
        alpha2:SetDuration(0.5)
        alpha2:SetOrder(2)
        flashGroup:SetLooping("REPEAT")

        function MarketSync.StartMinimapFlash()
            if MarketSync.NotificationsMuted then return end
            if not flash:IsShown() then
                flash:Show()
                flashGroup:Play()
            end
        end

        function MarketSync.StopMinimapFlash()
            if flash:IsShown() then
                flashGroup:Stop()
                flash:Hide()
            end
        end
    end
end

function MarketSync.SetMinimapIconHidden(hidden)
    if not MarketSyncDB then return end
    if not MarketSyncDB.MinimapIcon then MarketSyncDB.MinimapIcon = {} end
    MarketSyncDB.MinimapIcon.hide = hidden and true or false
    local icon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not icon or not icon:IsRegistered("MarketSync") then return end
    if hidden then
        if MarketSync.StopMinimapFlash then MarketSync.StopMinimapFlash() end
        icon:Hide("MarketSync")
    else
        icon:Show("MarketSync")
    end
end


-- ================================================================
-- INTERFACE OPTIONS PANEL
-- ================================================================

-- Main Panel
local panel = CreateFrame("Frame", "MarketSyncConfig", UIParent)
panel.name = "MarketSync"
category = (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterCanvasLayoutCategory(panel, panel.name)) or (InterfaceOptions_AddCategory and InterfaceOptions_AddCategory(panel))
if Settings then Settings.RegisterAddOnCategory(category) end
MarketSync.SettingsCategory = category
MarketSync.SettingsPanel = panel

local function PopulateAddonSettings(panel)
    if panel.initialized then return end
    panel.initialized = true

    local function SetPaddedButtonText(button, text, minWidth)
        button:SetText(text)
        local label = button.GetFontString and button:GetFontString()
        local measure = label and (label.GetUnboundedStringWidth or label.GetStringWidth)
        local textWidth = measure and measure(label) or 0
        button:SetSize(math.max(minWidth or 32, math.ceil(textWidth) + 32), 26)
    end

    -- Header Title
    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 20, -18)
    title:SetText("|cFFFFD100" .. MarketSync.L("PANEL_TITLE") .. "|r")

    -- Top-right shortcut button to open the portable MainFrame
    local btnOpenMain = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    btnOpenMain:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -28, -14)
    SetPaddedButtonText(btnOpenMain, MarketSync.L("PANEL_OPEN_WINDOW"), 196)
    btnOpenMain:SetScript("OnClick", function()
        if MarketSync_ToggleUI then MarketSync_ToggleUI() end
        if SettingsPanel and SettingsPanel.Hide then SettingsPanel:Hide() end
        if InterfaceOptionsFrame and InterfaceOptionsFrame.Hide then InterfaceOptionsFrame:Hide() end
    end)

    local subText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    subText:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -52)
    subText:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -28, -52)
    subText:SetJustifyH("LEFT")
    subText:SetText(MarketSync.L("PANEL_SUBTITLE"))

    -- ScrollFrame container
    local scroll = CreateFrame("ScrollFrame", "MarketSyncConfigScrollFrame", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -78)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -36, 20)
    if MarketSync.SkinModernScrollBar then MarketSync.SkinModernScrollBar(scroll) end
    if scroll.EnableMouseWheel then scroll:EnableMouseWheel(true) end
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local current = self:GetVerticalScroll() or 0
        local step = 32
        local maxScroll = (self.GetVerticalScrollRange and self:GetVerticalScrollRange()) or 0
        local newScroll = math.max(0, math.min(maxScroll, current - (delta * step)))
        if self.SetVerticalScroll then self:SetVerticalScroll(newScroll) end
    end)

    local canvas = CreateFrame("Frame", "MarketSyncConfigCanvas", scroll)
    canvas:SetSize(570, 1760)
    scroll:SetScrollChild(canvas)

    local function AttachTooltip(frame, text)
        if not text or text == "" then return end
        frame:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(text, nil, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    local settingsCards = {}
    local function UpdateCanvasHeight()
        local height = 16
        for _, card in ipairs(settingsCards) do height = height + card:GetHeight() + 16 end
        canvas:SetHeight(height)
    end

    local function CreateCard(w, h, anchor, yOff)
        local card = CreateFrame("Frame", nil, canvas, "BackdropTemplate")
        card:SetSize(w, h)
        if anchor then
            card:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
        else
            card:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -4)
        end
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, tileSize = 0, edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        card:SetBackdropColor(MarketSync.GetThemeColor("inset"))
        card:SetBackdropBorderColor(MarketSync.GetThemeColor("border"))

        local topHighlight = card:CreateTexture(nil, "BORDER")
        topHighlight:SetHeight(1)
        topHighlight:SetPoint("TOPLEFT", 1, -1)
        topHighlight:SetPoint("TOPRIGHT", -1, -1)
        topHighlight:SetColorTexture(MarketSync.GetThemeColor("border"))

        settingsCards[#settingsCards + 1] = card
        return card
    end

    local refreshControls = {}
    local function CreateOptCheckbox(parent, x, y, label, tooltip, key, defaultVal, onChange)
        local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
        cb.text:SetText(label)
        cb.text:SetFontObject("GameFontHighlightSmall")
        cb.text:ClearAllPoints()
        cb.text:SetPoint("LEFT", cb, "RIGHT", 8, 0)
        AttachTooltip(cb, tooltip)

        cb:SetScript("OnClick", function(self)
            local val = self:GetChecked()
            if MarketSyncDB and key then
                MarketSyncDB[key] = val
            end
            if onChange then onChange(val) end
        end)

        local function Refresh()
            if MarketSyncDB and key then
                if defaultVal == false then
                    cb:SetChecked(MarketSyncDB[key] == true)
                else
                    cb:SetChecked(MarketSyncDB[key] ~= false)
                end
            end
        end
        table.insert(refreshControls, Refresh)
        cb:SetScript("OnShow", Refresh)

        return cb
    end

    -- ================================================================
    -- CARD 1: PERFORMANCE & MEMORY MANAGEMENT
    -- ================================================================
    local cardMemory = CreateCard(565, 220, nil, 0)

    local hMemory = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hMemory:SetPoint("TOPLEFT", 16, -14)
    hMemory:SetText("|cffffd700" .. MarketSync.L("MEM_HEADER") .. "|r")

    local sMemory = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sMemory:SetPoint("TOPLEFT", hMemory, "BOTTOMLEFT", 0, -6)
    sMemory:SetText(MarketSync.L("MEM_DESC"))

    local UpdateMemoryCardLayout
    local chkStartup

    local chkLowRam = CreateOptCheckbox(cardMemory, 16, -58, MarketSync.L("LOWRAM"),
        MarketSync.L("LOWRAM_DESC"),
        "LowRamMode", true, function(val)
            if not val and MarketSync.BuildSearchIndex then
                MarketSync.BuildSearchIndex()
            end
            if UpdateMemoryCardLayout then UpdateMemoryCardLayout() end
        end)

    local chkKeepMain = CreateOptCheckbox(cardMemory, 16, -88, MarketSync.L("KEEP_MAIN"),
        MarketSync.L("KEEP_MAIN_DESC"),
        "LowRamKeepMain", false, function(val)
            if val and MarketSync.PreloadKeptSource then MarketSync.PreloadKeptSource() end
        end)

    local chkKeepGuild = CreateOptCheckbox(cardMemory, 300, -88, MarketSync.L("KEEP_GUILD"),
        MarketSync.L("KEEP_GUILD_DESC"),
        "LowRamKeepGuild", false, function(val)
            if val and MarketSync.LoadGuildCache then MarketSync.LoadGuildCache() end
        end)

    chkStartup = CreateOptCheckbox(cardMemory, 16, -88, MarketSync.L("PREBUILD"),
        MarketSync.L("PREBUILD_DESC"),
        "BuildCacheOnStartup", false, function(val)
            if val and MarketSync.BuildSearchIndex then MarketSync.BuildSearchIndex() end
        end)

    -- Cache Build Speed Slider
    local speedHeader = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    speedHeader:SetPoint("TOPLEFT", 16, -122)
    speedHeader:SetText("|cffffd700" .. MarketSync.L("SPEED_HEADER") .. "|r")

    local speedSlider = CreateFrame("Slider", "MarketSyncAddonSpeedSlider", cardMemory, "OptionsSliderTemplate")
    speedSlider:SetPoint("LEFT", speedHeader, "RIGHT", 14, 0)
    speedSlider:SetWidth(120)
    speedSlider:SetMinMaxValues(1, 4)
    speedSlider:SetValueStep(1)
    if speedSlider.SetObeyStepOnDrag then speedSlider:SetObeyStepOnDrag(true) end
    if speedSlider.Low then speedSlider.Low:SetText("1") end
    if speedSlider.High then speedSlider.High:SetText("4") end

    local speedNameText = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    speedNameText:SetPoint("LEFT", speedSlider, "RIGHT", 10, 0)

    local speedDescText = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    speedDescText:SetPoint("TOPLEFT", speedHeader, "BOTTOMLEFT", 0, -18)
    speedDescText:SetWidth(533)
    speedDescText:SetJustifyH("LEFT")

    local function UpdateSpeedDisplay(val)
        local preset = MarketSync.CacheSpeedPresets and MarketSync.CacheSpeedPresets[val]
        if preset then
            speedNameText:SetText("|cffffcc00" .. preset.name .. "|r")
            speedDescText:SetText(preset.desc .. " |cff888888(Controls yield rate and item batch size)|r")
        end
        if speedSlider.Text then speedSlider.Text:SetText("") end
    end

    speedSlider:SetScript("OnValueChanged", function(self, val)
        val = math.floor(val + 0.5)
        if MarketSyncDB then MarketSyncDB.CacheSpeed = val end
        UpdateSpeedDisplay(val)
    end)
    local function RefreshSpeed()
        local val = (MarketSyncDB and MarketSyncDB.CacheSpeed) or 2
        speedSlider:SetValue(val)
        UpdateSpeedDisplay(val)
    end
    table.insert(refreshControls, RefreshSpeed)

    -- Live RAM Estimation
    local ramText = cardMemory:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    ramText:SetPoint("TOPLEFT", speedDescText, "BOTTOMLEFT", 0, -8)
    ramText:SetWidth(533)
    ramText:SetJustifyH("LEFT")

    local function RefreshRAM()
        if MarketSync.GetEstimatedRAMUsage then
            local estMB, totalItems, pCount, gCount, nCount, loadedRows = MarketSync.GetEstimatedRAMUsage()
            local text = string.format("|cff888888Search indexes in memory:|r |cffffffff~%.1f MB|r |cff888888(%d of %d stored items: %d personal, %d guild, %d neutral)|r",
                estMB, loadedRows or 0, totalItems, pCount, gCount, nCount)
            local mem = MarketSync.GetMemoryBreakdown and MarketSync.GetMemoryBreakdown()
            if mem and mem.total > 0 then
                text = text .. string.format("\n|cff888888Measured:|r |cffffffff%.1f MB|r |cff888888(MarketSync %.1f, data loader %.1f, data packs %.1f, ledger %.1f)|r",
                    mem.total / 1024, mem.marketSync / 1024, mem.dataLoader / 1024, mem.packTotal / 1024, mem.ledger / 1024)
            end
            ramText:SetText(text)
        end
    end
    table.insert(refreshControls, RefreshRAM)

    UpdateMemoryCardLayout = function()
        local isLowRam = MarketSyncDB and (MarketSyncDB.LowRamMode ~= false)
        if isLowRam then
            if chkStartup then chkStartup:Hide() end
            chkKeepMain:Show()
            chkKeepGuild:Show()
            speedHeader:ClearAllPoints()
            speedHeader:SetPoint("TOPLEFT", 16, -122)
            cardMemory:SetHeight(220)
        else
            chkKeepMain:Hide()
            chkKeepGuild:Hide()
            if chkStartup then chkStartup:Show() end
            speedHeader:ClearAllPoints()
            speedHeader:SetPoint("TOPLEFT", 16, -122)
            cardMemory:SetHeight(220)
        end
        UpdateCanvasHeight()
    end
    table.insert(refreshControls, UpdateMemoryCardLayout)

    -- ================================================================
    -- CARD: SAVED HISTORY (History kept preference)
    -- ================================================================
    local cardHistory = CreateCard(565, 118, cardMemory, -16)

    local hHistory = cardHistory:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hHistory:SetPoint("TOPLEFT", 16, -14)
    hHistory:SetText("|cffffd700" .. MarketSync.L("HIST_HEADER") .. "|r")

    local sHistory = cardHistory:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sHistory:SetPoint("TOPLEFT", hHistory, "BOTTOMLEFT", 0, -6)
    sHistory:SetText(MarketSync.L("HIST_DESC"))

    local historyHeader = cardHistory:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    historyHeader:SetPoint("TOPLEFT", 16, -56)
    historyHeader:SetText("|cffffd700" .. MarketSync.L("HIST_KEPT") .. "|r")

    local historyDesc = cardHistory:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    historyDesc:SetPoint("TOPLEFT", historyHeader, "BOTTOMLEFT", 0, -10)
    historyDesc:SetWidth(533)
    historyDesc:SetJustifyH("LEFT")

    local historyDropdown = CreateFrame("Frame", "MarketSyncAddonHistoryKeptDropdown", cardHistory, "UIDropDownMenuTemplate")
    historyDropdown:SetPoint("LEFT", historyHeader, "RIGHT", -10, -2)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(historyDropdown, 110) end

    local function ShowHistoryChoice(key)
        local preset = MarketSync.HISTORY_PRESETS[key]
        if not preset then return end
        if UIDropDownMenu_SetText then UIDropDownMenu_SetText(historyDropdown, preset.label) end
        historyDesc:SetText("|cff888888" .. preset.desc .. "|r")
    end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(historyDropdown, function()
            for _, key in ipairs(MarketSync.HISTORY_PRESET_ORDER) do
                local preset = MarketSync.HISTORY_PRESETS[key]
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.value = preset.label, key
                info.checked = MarketSync.GetHistoryKept() == key
                info.func = function()
                    MarketSync.SetHistoryKept(key)
                    ShowHistoryChoice(key)
                    if CloseDropDownMenus then CloseDropDownMenus() end
                end
                if UIDropDownMenu_AddButton then UIDropDownMenu_AddButton(info) end
            end
        end)
    end
    table.insert(refreshControls, function() ShowHistoryChoice(MarketSync.GetHistoryKept()) end)

    -- ================================================================
    -- CARD 2: PROFESSIONS & CRAFTING (Out of Beta!)
    -- ================================================================
    local cardProf = CreateCard(565, 240, cardHistory, -16)

    local hProf = cardProf:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hProf:SetPoint("TOPLEFT", 16, -14)
    hProf:SetText("|cffffd700" .. MarketSync.L("PROF_HEADER") .. "|r")

    local sProf = cardProf:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sProf:SetPoint("TOPLEFT", hProf, "BOTTOMLEFT", 0, -6)
    sProf:SetText(MarketSync.L("PROF_DESC"))

    CreateOptCheckbox(cardProf, 16, -54, MarketSync.L("PROF_TRADESKILL"),
        MarketSync.L("PROF_TRADESKILL_DESC"),
        "EnableProfessionCraftInfo", true, function(val)
            if MarketSync.RefreshCraftingInfoUI then MarketSync.RefreshCraftingInfoUI() end
        end)

    CreateOptCheckbox(cardProf, 16, -84, MarketSync.L("PROF_LIST_ARROWS"),
        MarketSync.L("PROF_LIST_ARROWS_DESC"),
        "ShowRecipeListArrows", true, function(val)
            if MarketSync.RefreshCraftingInfoUI then MarketSync.RefreshCraftingInfoUI() end
        end)

    CreateOptCheckbox(cardProf, 16, -114, MarketSync.L("PROF_LIST_GOLD"),
        MarketSync.L("PROF_LIST_GOLD_DESC"),
        "ShowRecipeListGold", false, function(val)
            if MarketSync.RefreshCraftingInfoUI then MarketSync.RefreshCraftingInfoUI() end
        end)

    CreateOptCheckbox(cardProf, 16, -144, MarketSync.L("PROF_LIST_ROI"),
        MarketSync.L("PROF_LIST_ROI_DESC"),
        "ShowRecipeListROI", false, function(val)
            if MarketSync.RefreshCraftingInfoUI then MarketSync.RefreshCraftingInfoUI() end
        end)

    local cbHeader = cardProf:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cbHeader:SetPoint("TOPLEFT", 16, -184)
    cbHeader:SetText("|cffffd700" .. MarketSync.L("CB_MODE") .. "|r")

    local cbDropdown = CreateFrame("Frame", "MarketSyncAddonColorblindDropdown", cardProf, "UIDropDownMenuTemplate")
    cbDropdown:SetPoint("LEFT", cbHeader, "RIGHT", -10, -2)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(cbDropdown, 190) end
    AttachTooltip(cbDropdown, MarketSync.L("CB_MODE_DESC"))

    local cbPreview = cardProf:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    cbPreview:SetPoint("LEFT", cbDropdown, "RIGHT", -6, 2)

    local function ShowColorblindChoice()
        local pref = MarketSync.GetColorblindModePreference and MarketSync.GetColorblindModePreference() or "off"
        local label = MarketSync.GetColorblindModeLabel and MarketSync.GetColorblindModeLabel(pref) or pref
        if UIDropDownMenu_SetText then UIDropDownMenu_SetText(cbDropdown, label) end
        local p = MarketSync.GetProfitColors and MarketSync.GetProfitColors()
        if p then
            cbPreview:SetText(p.gainHex .. "+25% Gain|r  |cff888888/|r  " .. p.lossHex .. "-25% Loss|r")
        end
    end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(cbDropdown, function()
            for _, modeKey in ipairs(MarketSync.COLORBLIND_MODE_ORDER or {}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = MarketSync.GetColorblindModeLabel and MarketSync.GetColorblindModeLabel(modeKey) or modeKey
                info.value = modeKey
                info.checked = (MarketSync.GetColorblindModePreference and MarketSync.GetColorblindModePreference() == modeKey)
                info.func = function()
                    if MarketSync.SetColorblindMode then MarketSync.SetColorblindMode(modeKey) end
                    ShowColorblindChoice()
                    if CloseDropDownMenus then CloseDropDownMenus() end
                end
                if UIDropDownMenu_AddButton then UIDropDownMenu_AddButton(info) end
            end
        end)
    end
    table.insert(refreshControls, ShowColorblindChoice)

    -- ================================================================
    -- CARD 3: AUCTION HOUSE & SCANNING
    -- ================================================================
    local cardAH = CreateCard(565, 308, cardProf, -16)

    local hAH = cardAH:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hAH:SetPoint("TOPLEFT", 16, -14)
    hAH:SetText("|cffffd700" .. MarketSync.L("AH_HEADER") .. "|r")

    local sAH = cardAH:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sAH:SetPoint("TOPLEFT", hAH, "BOTTOMLEFT", 0, -6)
    sAH:SetText(MarketSync.L("AH_DESC"))

    CreateOptCheckbox(cardAH, 16, -54, MarketSync.L("AH_ANALYTICS"),
        MarketSync.L("AH_ANALYTICS_DESC"),
        "EnableAnalyticsTab", true, function(val)
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
            if MarketSync.AuctionHouse and MarketSync.AuctionHouse.RefreshTabVisibility then MarketSync.AuctionHouse.RefreshTabVisibility() end
        end)

    CreateOptCheckbox(cardAH, 16, -84, MarketSync.L("AH_AUCTIONATOR"),
        MarketSync.L("AH_AUCTIONATOR_DESC"),
        "UseAuctionatorScanner", Auctionator ~= nil and Auctionator.Database ~= nil, function(val)
            if MarketSyncDB then MarketSyncDB.AuctionatorScannerUserChoice = true end
            if MarketSync.Provider then MarketSync.Provider.Select() end
            if val and MarketSync.RegisterAuctionatorHooks then MarketSync.RegisterAuctionatorHooks() end
        end)

    CreateOptCheckbox(cardAH, 16, -114, MarketSync.L("AH_TOOLTIP_PRICES"),
        MarketSync.L("AH_TOOLTIP_PRICES_DESC"),
        "EnableTooltipAuctionPrice", true, nil)

    CreateOptCheckbox(cardAH, 16, -144, MarketSync.L("AH_EV"),
        MarketSync.L("AH_EV_DESC"),
        "EnableTooltipProb", true, nil)

    CreateOptCheckbox(cardAH, 16, -174, MarketSync.L("AH_CHAT"),
        MarketSync.L("AH_CHAT_DESC"),
        "EnableChatPriceCheck", true, nil)

    CreateOptCheckbox(cardAH, 16, -204, MarketSync.L("AH_INVENTORY"),
        MarketSync.L("AH_INVENTORY_DESC"),
        "ShowItemsOnOtherCharacters", true, function(enabled)
            MarketSync.InventoryTracking.SetEnabled(enabled)
        end)

    local modHeader = cardAH:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    modHeader:SetPoint("TOPLEFT", 16, -268)
    modHeader:SetText("|cffffd700" .. MarketSync.L("MOD_KEY") .. "|r")

    local modDropdown = CreateFrame("Frame", "MarketSyncAddonTooltipModDropdown", cardAH, "UIDropDownMenuTemplate")
    modDropdown:SetPoint("LEFT", modHeader, "RIGHT", -10, -2)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(modDropdown, 100) end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(modDropdown, function()
            for _, m in ipairs({{"SHIFT", "Shift"}, {"CTRL", "Ctrl"}, {"ALT", "Alt"}}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.value = m[2], m[1]
                info.checked = (MarketSyncDB and MarketSyncDB.TooltipModifier or "SHIFT") == m[1]
                info.func = function()
                    if MarketSyncDB then MarketSyncDB.TooltipModifier = m[1] end
                    if UIDropDownMenu_SetText then UIDropDownMenu_SetText(modDropdown, m[2]) end
                    if CloseDropDownMenus then CloseDropDownMenus() end
                end
                if UIDropDownMenu_AddButton then UIDropDownMenu_AddButton(info) end
            end
        end)
    end

    local function RefreshTooltipMod()
        local current = MarketSyncDB and MarketSyncDB.TooltipModifier or "SHIFT"
        local label = (current == "CTRL" and "Ctrl") or (current == "ALT" and "Alt") or "Shift"
        if UIDropDownMenu_SetText then UIDropDownMenu_SetText(modDropdown, label) end
    end
    table.insert(refreshControls, RefreshTooltipMod)

    -- ================================================================
    -- CARD 4: AUDIO & NOTIFICATIONS
    -- ================================================================
    local cardAudio = CreateCard(565, 180, cardAH, -16)

    local hAudio = cardAudio:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hAudio:SetPoint("TOPLEFT", 16, -14)
    hAudio:SetText("|cffffd700" .. MarketSync.L("AUDIO_HEADER") .. "|r")

    local sAudio = cardAudio:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sAudio:SetPoint("TOPLEFT", hAudio, "BOTTOMLEFT", 0, -6)
    sAudio:SetText(MarketSync.L("AUDIO_DESC"))

    local UpdateAudioAndAlertsCard
    local chkBetaAlerts

    local lockedAudioNotice = cardAudio:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    lockedAudioNotice:SetPoint("TOPLEFT", 16, -54)
    lockedAudioNotice:SetPoint("RIGHT", cardAudio, "RIGHT", -16, 0)
    lockedAudioNotice:SetJustifyH("LEFT")
    lockedAudioNotice:SetText(MarketSync.L("AUDIO_LOCKED"))

    local btnUnlockAudio = CreateFrame("Button", nil, cardAudio, "UIPanelButtonTemplate")
    btnUnlockAudio:SetPoint("TOPLEFT", lockedAudioNotice, "BOTTOMLEFT", 0, -12)
    SetPaddedButtonText(btnUnlockAudio, MarketSync.L("AUDIO_UNLOCK"), 200)
    btnUnlockAudio:SetScript("OnClick", function()
        if MarketSyncDB then MarketSyncDB.EnableAlertsTab = true end
        if chkBetaAlerts then chkBetaAlerts:SetChecked(true) end
        if MainFrame and MainFrame.RefreshTabVisibility then MainFrame.RefreshTabVisibility() end
        if MarketSync.AuctionHouse and MarketSync.AuctionHouse.RefreshTabVisibility then MarketSync.AuctionHouse.RefreshTabVisibility() end
        if UpdateAudioAndAlertsCard then UpdateAudioAndAlertsCard() end
    end)

    local chkNotifSound = CreateOptCheckbox(cardAudio, 16, -54, MarketSync.L("NOTIF_SOUND"),
        MarketSync.L("NOTIF_SOUND_DESC"),
        "EnableNotificationSounds", true, function(val)
            if UpdateAudioAndAlertsCard then UpdateAudioAndAlertsCard() end
        end)

    -- Sound Dropdown
    local soundDropdown = CreateFrame("Frame", "MarketSyncAddonSoundDropdown", cardAudio, "UIDropDownMenuTemplate")
    soundDropdown:SetPoint("TOPLEFT", 0, -84)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(soundDropdown, 160) end

    local function PlaySelectedSound()
        local soundID = MarketSyncDB and MarketSyncDB.NotificationSoundID or 8959
        if MarketSync.PlayNotificationSound then MarketSync.PlayNotificationSound(soundID, true) end
    end

    local function OnSoundSelect(self)
        if MarketSyncDB then MarketSyncDB.NotificationSoundID = self.arg1 end
        if UIDropDownMenu_SetText then UIDropDownMenu_SetText(soundDropdown, self.value) end
        if CloseDropDownMenus then CloseDropDownMenus() end
    end

    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(soundDropdown, function()
            local info = UIDropDownMenu_CreateInfo and UIDropDownMenu_CreateInfo()
            if info then
                for _, s in ipairs(MarketSync.StandardSounds or {}) do
                    info.text = s.name
                    info.value = s.name
                    info.arg1 = s.id
                    info.func = OnSoundSelect
                    info.checked = (MarketSyncDB and MarketSyncDB.NotificationSoundID == s.id)
                    if UIDropDownMenu_AddButton then UIDropDownMenu_AddButton(info) end
                end
            end
        end)
    end

    local btnPlaySound = CreateFrame("Button", nil, cardAudio, "UIPanelButtonTemplate")
    btnPlaySound:SetPoint("LEFT", soundDropdown, "RIGHT", 8, 2)
    SetPaddedButtonText(btnPlaySound, ">", 36)
    btnPlaySound:SetScript("OnClick", PlaySelectedSound)
    AttachTooltip(btnPlaySound, MarketSync.L("SOUND_PREVIEW"))

    -- Volume Slider
    local volSlider = CreateFrame("Slider", "MarketSyncAddonVolSlider", cardAudio, "OptionsSliderTemplate")
    volSlider:SetPoint("TOPLEFT", 24, -140)
    volSlider:SetWidth(125)
    volSlider:SetMinMaxValues(0, 100)
    volSlider:SetValueStep(5)
    if volSlider.SetObeyStepOnDrag then volSlider:SetObeyStepOnDrag(true) end
    if volSlider.Low then volSlider.Low:SetText("0%") end
    if volSlider.High then volSlider.High:SetText("100%") end
    if volSlider.Text then volSlider.Text:SetText(MarketSync.L("ALERT_VOLUME")) end

    volSlider:SetScript("OnValueChanged", function(self, value)
        local val = math.floor(value + 0.5)
        if MarketSyncDB then MarketSyncDB.NotificationVolume = val / 100 end
    end)
    local function RefreshVolume()
        local vol = (MarketSyncDB and MarketSyncDB.NotificationVolume or 1) * 100
        volSlider:SetValue(vol)
        local currentID = MarketSyncDB and MarketSyncDB.NotificationSoundID or 8959
        for _, s in ipairs(MarketSync.StandardSounds or {}) do
            if s.id == currentID then
                if UIDropDownMenu_SetText then UIDropDownMenu_SetText(soundDropdown, s.name) end
                break
            end
        end
    end
    table.insert(refreshControls, RefreshVolume)

    -- Visual Alerts on right side of Card 4
    local chkMinimapAlerts = CreateOptCheckbox(cardAudio, 320, -54, MarketSync.L("FLASH_MINIMAP"),
        MarketSync.L("FLASH_MINIMAP_DESC"),
        "EnableMinimapAlerts", true, function(val)
            if not val and MarketSync.StopMinimapFlash then MarketSync.StopMinimapFlash() end
        end)

    local chkRaidAlerts = CreateOptCheckbox(cardAudio, 320, -84, MarketSync.L("RAID_ALERTS"),
        MarketSync.L("RAID_ALERTS_DESC"),
        "EnableRaidWarningAlerts", true, nil)

    UpdateAudioAndAlertsCard = function()
        local alertsEnabled = MarketSyncDB and (MarketSyncDB.EnableAlertsTab == true)
        if not alertsEnabled then
            if lockedAudioNotice then lockedAudioNotice:Show() end
            if btnUnlockAudio then btnUnlockAudio:Show() end
            if chkNotifSound then chkNotifSound:Hide() end
            if soundDropdown then soundDropdown:Hide() end
            if btnPlaySound then btnPlaySound:Hide() end
            if volSlider then volSlider:Hide() end
            if chkMinimapAlerts then chkMinimapAlerts:Hide() end
            if chkRaidAlerts then chkRaidAlerts:Hide() end
            cardAudio:SetHeight(150)
        else
            if lockedAudioNotice then lockedAudioNotice:Hide() end
            if btnUnlockAudio then btnUnlockAudio:Hide() end
            if chkNotifSound then chkNotifSound:Show() end
            if chkMinimapAlerts then chkMinimapAlerts:Show() end
            if chkRaidAlerts then chkRaidAlerts:Show() end

            local soundEnabled = MarketSyncDB and (MarketSyncDB.EnableNotificationSounds ~= false)
            if soundEnabled then
                if soundDropdown then soundDropdown:Show() end
                if btnPlaySound then btnPlaySound:Show() end
                if volSlider then volSlider:Show() end
                cardAudio:SetHeight(180)
            else
                if soundDropdown then soundDropdown:Hide() end
                if btnPlaySound then btnPlaySound:Hide() end
                if volSlider then volSlider:Hide() end
                cardAudio:SetHeight(128)
            end
        end
        UpdateCanvasHeight()
    end
    table.insert(refreshControls, UpdateAudioAndAlertsCard)

    -- ================================================================
    -- CARD 5: DATA SYNC & SWARM
    -- ================================================================
local cardSwarm = CreateCard(565, 188, cardAudio, -16)

    local hSwarm = cardSwarm:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hSwarm:SetPoint("TOPLEFT", 16, -14)
    hSwarm:SetText("|cffffd700" .. MarketSync.L("SWARM_HEADER") .. "|r")

    local sSwarm = cardSwarm:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sSwarm:SetPoint("TOPLEFT", hSwarm, "BOTTOMLEFT", 0, -6)
    sSwarm:SetText(MarketSync.L("SWARM_DESC"))

    CreateOptCheckbox(cardSwarm, 16, -54, MarketSync.L("SYNC_GUILD"),
        MarketSync.L("SYNC_GUILD_DESC"),
        "PassiveSync", true, function(val)
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
            if MarketSync.UpdateSwarmUI then MarketSync.UpdateSwarmUI(UnitName("player"), val and nil or "Disabled") end
            if MarketSync.InvalidateIndexCache then MarketSync.InvalidateIndexCache() end
            if MarketSync.SendAdvertisement then MarketSync.SendAdvertisement() end
        end)

    CreateOptCheckbox(cardSwarm, 16, -84, MarketSync.L("SYNC_NEUTRAL"),
        MarketSync.L("SYNC_NEUTRAL_DESC"),
        "EnableNeutralSync", true, function(val)
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
            if MarketSync.UpdateSwarmUI then MarketSync.UpdateSwarmUI(UnitName("player"), val and nil or "Disabled") end
            if MarketSync.InvalidateIndexCache then MarketSync.InvalidateIndexCache() end
            if MarketSync.SendNeutralAdvertisement then MarketSync.SendNeutralAdvertisement() end
        end)

    local chkLockMinimap = CreateOptCheckbox(cardSwarm, 16, -114, MarketSync.L("LOCK_MINIMAP"),
        MarketSync.L("LOCK_MINIMAP_DESC"),
        nil, false, function(val)
            if MarketSyncDB then
                if not MarketSyncDB.MinimapIcon then MarketSyncDB.MinimapIcon = {} end
                MarketSyncDB.MinimapIcon.lock = val and true or false
                local icon = LibStub and LibStub("LibDBIcon-1.0", true)
                if icon and icon:IsRegistered("MarketSync") then
                    if val then icon:Lock("MarketSync") else icon:Unlock("MarketSync") end
                end
            end
        end)
    table.insert(refreshControls, function()
        if MarketSyncDB and MarketSyncDB.MinimapIcon and chkLockMinimap then
            chkLockMinimap:SetChecked(MarketSyncDB.MinimapIcon.lock == true)
        end
    end)

    local chkHideMinimap = CreateOptCheckbox(cardSwarm, 16, -144, MarketSync.L("HIDE_MINIMAP"),
        MarketSync.L("HIDE_MINIMAP_DESC"),
        nil, false, function(val)
            if MarketSync.SetMinimapIconHidden then MarketSync.SetMinimapIconHidden(val) end
        end)
    table.insert(refreshControls, function()
        chkHideMinimap:SetChecked(MarketSyncDB and MarketSyncDB.MinimapIcon and MarketSyncDB.MinimapIcon.hide == true)
    end)


    -- Swarm Action Buttons
    local btnManageUsers = CreateFrame("Button", nil, cardSwarm, "UIPanelButtonTemplate")
    btnManageUsers:SetPoint("TOPRIGHT", cardSwarm, "TOPRIGHT", -16, -54)
    SetPaddedButtonText(btnManageUsers, MarketSync.L("MANAGE_USERS"), 180)
    AttachTooltip(btnManageUsers, MarketSync.L("MANAGE_USERS_DESC"))
    btnManageUsers:SetScript("OnClick", function()
        if MarketSync.ShowUserManagementDialog then MarketSync.ShowUserManagementDialog() end
    end)

    local btnSmartBandwidth = CreateFrame("Button", nil, cardSwarm, "UIPanelButtonTemplate")
    btnSmartBandwidth:SetPoint("TOPLEFT", btnManageUsers, "BOTTOMLEFT", 0, -12)
    SetPaddedButtonText(btnSmartBandwidth, MarketSync.L("SMART_RULES"), 180)
    AttachTooltip(btnSmartBandwidth, MarketSync.L("SMART_RULES_DESC"))
    btnSmartBandwidth:SetScript("OnClick", function()
        if MarketSync.ShowSmartRulesDialog then MarketSync.ShowSmartRulesDialog() end
    end)

    -- ================================================================
    -- CARD 6: BETA & EXPERIMENTAL FEATURES
    -- ================================================================
local cardBeta = CreateCard(565, 152, cardSwarm, -16)

    local hBeta = cardBeta:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hBeta:SetPoint("TOPLEFT", 16, -14)
    hBeta:SetText("|cffffaa00" .. MarketSync.L("BETA_HEADER") .. "|r")

    local sBeta = cardBeta:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    sBeta:SetPoint("TOPLEFT", hBeta, "BOTTOMLEFT", 0, -6)
    sBeta:SetText(MarketSync.L("BETA_DESC"))

    CreateOptCheckbox(cardBeta, 16, -54, MarketSync.L("BETA_PROCESSING"),
        MarketSync.L("BETA_PROCESSING_DESC"),
        "EnableProcessingTab", true, function(val)
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
            if MarketSync.AuctionHouse and MarketSync.AuctionHouse.RefreshTabVisibility then MarketSync.AuctionHouse.RefreshTabVisibility() end
        end)

    chkBetaAlerts = CreateOptCheckbox(cardBeta, 16, -84, MarketSync.L("BETA_ALERTS"),
        MarketSync.L("BETA_ALERTS_DESC"),
        "EnableAlertsTab", false, function(val)
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
            if MarketSync.AuctionHouse and MarketSync.AuctionHouse.RefreshTabVisibility then MarketSync.AuctionHouse.RefreshTabVisibility() end
            if UpdateAudioAndAlertsCard then UpdateAudioAndAlertsCard() end
        end)

    -- Forever disenchant values are estimates from the Classic table, so they
    -- stay hidden on Forever unless this Beta setting is on.
    CreateOptCheckbox(cardBeta, 16, -114, MarketSync.L("BETA_FOREVER_DE"),
        MarketSync.L("BETA_FOREVER_DE_DESC"),
        "EnableForeverDisenchantBeta", false, function() end)


    local cardAppearance = CreateCard(565, 153, cardBeta, -16)
    local appearanceTitle = cardAppearance:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    appearanceTitle:SetPoint("TOPLEFT", 16, -14)
    appearanceTitle:SetText("|cffffd700" .. MarketSync.L("THEME_HEADER") .. "|r")
    local appearanceHint = cardAppearance:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    appearanceHint:SetPoint("TOPLEFT", appearanceTitle, "BOTTOMLEFT", 0, -6)
    appearanceHint:SetWidth(533)
    appearanceHint:SetJustifyH("LEFT")
    appearanceHint:SetText(MarketSync.L("THEME_HINT"))
    local themeDropdown = CreateFrame("Frame", nil, cardAppearance, "UIDropDownMenuTemplate")
    themeDropdown:SetPoint("TOPLEFT", cardAppearance, "TOPLEFT", 0, -64)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(themeDropdown, 180) end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(themeDropdown, function()
            for _, theme in ipairs({{"auto", MarketSync.L("THEME_AUTO")}, {"forever", MarketSync.L("THEME_FOREVER")}, {"legacy", MarketSync.L("THEME_LEGACY")}}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.value = theme[2], theme[1]
                info.checked = MarketSync.GetUIThemePreference and MarketSync.GetUIThemePreference() == theme[1]
                info.func = function()
                    if CloseDropDownMenus then CloseDropDownMenus() end
                    if MarketSync.SetUITheme then MarketSync.SetUITheme(theme[1]) end
                    if UIDropDownMenu_SetText then UIDropDownMenu_SetText(themeDropdown, theme[2]) end
                end
                UIDropDownMenu_AddButton(info)
            end
        end)
    end
    table.insert(refreshControls, function()
        if UIDropDownMenu_SetText then
            local preference = MarketSync.GetUIThemePreference and MarketSync.GetUIThemePreference() or "auto"
            local resolvedThemeName = MarketSync.GetUITheme() == "legacy" and MarketSync.L("THEME_LEGACY") or MarketSync.L("THEME_FOREVER")
            UIDropDownMenu_SetText(themeDropdown, preference == "auto"
                and MarketSync.L("THEME_CURRENT_AUTO", resolvedThemeName)
                or (preference == "legacy" and MarketSync.L("THEME_LEGACY") or MarketSync.L("THEME_FOREVER")))
        end
    end)

    -- Interface language. Text in open windows changes after /reload.
    local langLabel = cardAppearance:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    langLabel:SetPoint("TOPLEFT", 262, -62)
    langLabel:SetText(MarketSync.L("LANG_HEADER"))
    local langDropdown = CreateFrame("Frame", "MarketSyncAddonLanguageDropdown", cardAppearance, "UIDropDownMenuTemplate")
    langDropdown:SetPoint("TOPLEFT", cardAppearance, "TOPLEFT", 246, -78)
    if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(langDropdown, 180) end
    local function LanguageDisplayName(code)
        if code == "auto" then return MarketSync.L("LANG_AUTO") end
        for _, lang in ipairs(MarketSync.Locale.LANGUAGES) do
            if lang.code == code then return lang.name end
        end
        return code
    end
    if UIDropDownMenu_Initialize then
        UIDropDownMenu_Initialize(langDropdown, function()
            local options = { { code = "auto", name = MarketSync.L("LANG_AUTO") } }
            for _, lang in ipairs(MarketSync.Locale.LANGUAGES) do
                options[#options + 1] = lang
            end
            for _, opt in ipairs(options) do
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.value = opt.name, opt.code
                info.checked = MarketSync.Locale.GetPreference() == opt.code
                info.func = function()
                    if CloseDropDownMenus then CloseDropDownMenus() end
                    local changed = MarketSync.Locale.GetPreference() ~= opt.code
                    MarketSync.Locale.SetPreference(opt.code)
                    if UIDropDownMenu_SetText then UIDropDownMenu_SetText(langDropdown, opt.name) end
                    if RefreshLocalizedPopupText then RefreshLocalizedPopupText() end
                    if changed and print then
                        print(MarketSync.L("LANG_CHANGED_CHAT", opt.name))
                    end
                end
                UIDropDownMenu_AddButton(info)
            end
        end)
    end
    if UIDropDownMenu_SetText then
        UIDropDownMenu_SetText(langDropdown, LanguageDisplayName(MarketSync.Locale.GetPreference()))
    end

    local languageHint = cardAppearance:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    languageHint:SetPoint("TOPLEFT", 16, -110)
    languageHint:SetWidth(533)
    languageHint:SetJustifyH("LEFT")
    languageHint:SetText(MarketSync.L("LANG_HINT"))

    local cardDebug = CreateCard(565, 176, cardAppearance, -16)
    local debugTitle = cardDebug:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    debugTitle:SetPoint("TOPLEFT", 16, -14)
    debugTitle:SetText("|cffffd700" .. MarketSync.L("DEBUG_HEADER") .. "|r")
    local debugHint = cardDebug:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    debugHint:SetPoint("TOPLEFT", debugTitle, "BOTTOMLEFT", 0, -6)
    debugHint:SetText(MarketSync.L("DEBUG_DESC"))

    CreateOptCheckbox(cardDebug, 16, -54, MarketSync.L("DEBUG_TAB"),
        MarketSync.L("DEBUG_TAB_DESC"),
        "EnableDebuggingTab", true, function()
            if MarketSync.RefreshTabVisibility then MarketSync.RefreshTabVisibility() end
        end)
    CreateOptCheckbox(cardDebug, 16, -84, MarketSync.L("DEBUG_DIAG"),
        MarketSync.L("DEBUG_DIAG_DESC"),
        "DebugMode", false, nil)

    local openDebug = CreateFrame("Button", nil, cardDebug, "UIPanelButtonTemplate")
    openDebug:SetPoint("TOPLEFT", cardDebug, "TOPLEFT", 16, -122)
    SetPaddedButtonText(openDebug, MarketSync.L("DEBUG_OPEN"), 200)
    openDebug:SetScript("OnClick", function()
        if MarketSync.CreateMainFrame then MarketSync.CreateMainFrame() end
        if MarketSync.OpenDebuggingWindow then MarketSync.OpenDebuggingWindow() end
        if SettingsPanel and SettingsPanel.Hide then SettingsPanel:Hide() end
        if InterfaceOptionsFrame and InterfaceOptionsFrame.Hide then InterfaceOptionsFrame:Hide() end
    end)

    function panel.RefreshSettingsValues()
        for _, refresh in ipairs(refreshControls) do
            refresh()
        end
        UpdateCanvasHeight()
    end
end

panel:SetScript("OnShow", function(self)
    PopulateAddonSettings(self)
    if self.RefreshSettingsValues then
        self.RefreshSettingsValues()
    end
end)
if MarketSync.Theme then MarketSync.Theme.Register(panel) end

-- ================================================================
-- STAGED INITIALIZATION
-- ================================================================
-- Stage 1 (immediate):  DB defaults + minimap - zero DB iteration
-- Stage 2 (45s):        Passive sync - lightweight guild advertisements
-- Stage 3 (90s):        Search index cache - heavy coroutine, only if enabled
-- On-Demand:            Opening the Browse UI always triggers cache build
-- ================================================================
local auctionatorDBUpdateRegistered = false
local auctionatorFullScanRegistered = false
local auctionatorSetPriceHookInstalled = false
local auctionatorFullScanListener = {}
local auctionatorDBSnapshotPending = false
local suppressNextScheduledDBSnapshot = false
local pendingAuctionatorKeys = {}
local fullScanState = { active = false, scope = nil, keys = nil }
local function RegisterAuctionatorHooks()
    if not (Auctionator and Auctionator.Database) then return end

    local function IsNeutralCaptureActive()
        return MarketSync.IsNeutralAHOpen == true
            or (MarketSync.IsNeutralAHSession and MarketSync.IsNeutralAHSession())
    end

    local function WarnGroupedSuffixKeys(keys)
        if not MarketSyncDB or MarketSyncDB.AuctionatorGroupedSuffixWarningShown then return end
        for key in pairs(keys or {}) do
            if type(key) == "string" and key:match("^gr:%d+:") then
                MarketSyncDB.AuctionatorGroupedSuffixWarningShown = true
                print("|cFFFF8800[MarketSync]|r Auctionator's targeted or neutral scan supplied grouped suffix prices only. Exact numeric suffix pricing is captured from main AH full scans when raw links are available.")
                return
            end
        end
    end

    local function SnapshotAuctionatorChanges(authoritative, exactKeys, observationScanID, scanTime)
        if IsNeutralCaptureActive() or not MarketSync.SnapshotPersonalScan then return false end
        local ok, count, todayCount, changedCount = pcall(MarketSync.SnapshotPersonalScan, {
            evaluateNotifications = true,
            authoritative = authoritative == true,
            keys = exactKeys,
            exactKeys = exactKeys ~= nil,
            observationScanID = observationScanID,
            scanTime = scanTime,
        })
        if not ok then
            MarketSync.Debug("Auctionator database snapshot failed: " .. tostring(count))
            return false
        end
        if exactKeys and MarketSync.RefreshPersonalBrowseIndexKeys then
            MarketSync.RefreshPersonalBrowseIndexKeys(exactKeys)
        elseif (tonumber(changedCount) or 0) > 0 and MarketSync.InvalidateIndexCache then
            MarketSync.InvalidateIndexCache()
        end
        if MarketSync.RefreshCraftingInfoUI then
            MarketSync.RefreshCraftingInfoUI()
        end
        return true, count, todayCount, changedCount
    end

    local function ResetFullScanState()
        fullScanState.active, fullScanState.scope, fullScanState.keys = false, nil, nil
        fullScanState.observationScanID = nil
        fullScanState.scanTime = nil
        MarketSync._auctionatorScanActive = false
    end

    local function HandleFullScanStart()
        local now = MarketSync.GetServerTime and MarketSync.GetServerTime() or time()
        if fullScanState.observationScanID and MarketSync.ObservationAPI then
            MarketSync.ObservationAPI.v1.Emit({ event = "cancel",
                scanId = fullScanState.observationScanID, source = "local",
                scope = fullScanState.scope == "N" and "neutral" or "main",
                scanTime = fullScanState.scanTime or now,
                reason = "replaced by new scan" })
        end
        pendingAuctionatorKeys = {}
        fullScanState.active = true
        fullScanState.scope = IsNeutralCaptureActive() and "N" or "M"
        fullScanState.keys = auctionatorSetPriceHookInstalled and {} or nil
        fullScanState.scanTime = now
        if MarketSync.ObservationAPI and MarketSync.ObservationAPI.v1.HasListeners() then
            fullScanState.observationScanID = MarketSync.ObservationAPI.v1.NewScanID("local")
            MarketSync.ObservationAPI.v1.Emit({ event = "start",
                scanId = fullScanState.observationScanID, source = "local",
                scope = fullScanState.scope == "N" and "neutral" or "main",
                scanTime = now })
        end
        MarketSync._auctionatorScanActive = true
        if fullScanState.scope == "N" and MarketSync.BeginNeutralFullScan then
            MarketSync.BeginNeutralFullScan()
        end
    end

    local function HandleFullScanFailed()
        local failedScope = fullScanState.scope
        local failedScanTime = fullScanState.scanTime or (MarketSync.GetServerTime and MarketSync.GetServerTime() or time())
        if fullScanState.observationScanID and MarketSync.ObservationAPI then
            MarketSync.ObservationAPI.v1.Emit({ event = "cancel",
                scanId = fullScanState.observationScanID, source = "local",
                scope = failedScope == "N" and "neutral" or "main",
                scanTime = failedScanTime, reason = "scan failed" })
        end
        ResetFullScanState()
        pendingAuctionatorKeys = {}
        if failedScope == "N" and MarketSync.FailNeutralFullScan then
            MarketSync.FailNeutralFullScan()
        end
    end

    local function HandleFullScanComplete(rawScan, isAuctionatorFullScan)
        local completedScope = fullScanState.scope or (IsNeutralCaptureActive() and "N" or "M")
        local completedKeys = fullScanState.keys
        local observationScanID = fullScanState.observationScanID
        local scanTime = fullScanState.scanTime or (MarketSync.GetServerTime and MarketSync.GetServerTime() or time())
        ResetFullScanState()
        pendingAuctionatorKeys = {}

        if completedScope == "N" then
            suppressNextScheduledDBSnapshot = auctionatorDBUpdateRegistered
            WarnGroupedSuffixKeys(completedKeys)
            if MarketSync.CompleteNeutralFullScan then
                MarketSync.CompleteNeutralFullScan(completedKeys)
            end
            if observationScanID and MarketSync.ObservationAPI then
                local neutralData = MarketSync.GetRealmDB().NeutralData or {}
                for dbKey in pairs(completedKeys or {}) do
                    local entry = neutralData[dbKey]
                    local price = entry and tonumber(entry.vm)
                    if price and price > 0 then
                        local itemID, itemSuffix = MarketSync.ParseItemIDFromDBKey(tostring(dbKey))
                        local quantity = tonumber(entry.vq)
                        local dayNum = tonumber(entry.vd)
                        local observedTime = dayNum and MarketSync.ScanDayToTimestamp and MarketSync.ScanDayToTimestamp(dayNum) or nil
                        MarketSync.ObservationAPI.v1.Emit({ event = "observation",
                            scanId = observationScanID, source = "local", scope = "neutral",
                            scanTime = scanTime,
                            key = tostring(dbKey), itemID = itemID, itemSuffix = itemSuffix,
                            unitPrice = price, quantity = quantity and quantity > 0 and quantity or nil,
                            observedAt = nil, observedTime = observedTime, observedDay = dayNum, timePrecision = "day" })
                    end
                end
            end
            if observationScanID and MarketSync.ObservationAPI then
                MarketSync.ObservationAPI.v1.Emit({ event = "finish", scanId = observationScanID,
                    source = "local", scope = "neutral", scanTime = scanTime })
            end
            return
        end
        suppressNextScheduledDBSnapshot = auctionatorDBUpdateRegistered
        local function FinishSnapshot()
            MarketSync._ahFullScanCompleted = true
            -- Without a SetPrice key hook, fail closed. Sweeping Auctionator's whole
            -- DB can certify prices imported from guild sync or partial searches.
            if completedKeys == nil then
                MarketSync.Debug("Auctionator full scan completed without exact keys; freshness was not advanced")
                if observationScanID and MarketSync.ObservationAPI then
                    MarketSync.ObservationAPI.v1.Emit({ event = "cancel", scanId = observationScanID,
                        source = "local", scope = "main", scanTime = scanTime, reason = "exact keys unavailable" })
                end
                return
            end

            local ok, _, todayCount = SnapshotAuctionatorChanges(true, completedKeys, observationScanID, scanTime)
            if not ok then
                if observationScanID and MarketSync.ObservationAPI then
                    MarketSync.ObservationAPI.v1.Emit({ event = "cancel", scanId = observationScanID,
                        source = "local", scope = "main", scanTime = scanTime, reason = "snapshot failed" })
                end
                return
            end
            if observationScanID and MarketSync.ObservationAPI then
                MarketSync.ObservationAPI.v1.Emit({ event = "finish", scanId = observationScanID,
                    source = "local", scope = "main", scanTime = scanTime })
            end
            local realmDB = MarketSync.GetRealmDB()
            local now, today = scanTime, MarketSync.GetCurrentScanDay()
            MarketSync._lastAuctionatorDBUpdate = now
            if MarketSyncDB then MarketSyncDB.LastAuctionatorScanTime = now end
            MarketSync.RecordPersonalScan(realmDB, now)
            realmDB.SwarmTSF = now
            realmDB.CachedScanStats = nil
            if MarketSync.GetMyLatestScanDay and MarketSync.GetMyLatestScanDay() == today then
                realmDB.LastCountDay = today
                realmDB.LastTodayCount = tonumber(todayCount) or 0
            end
            if C_Timer and C_Timer.After then
                if MarketSync.BuildSearchIndex then
                    C_Timer.After(1, function()
                        if MarketSync.BuildSearchIndex then MarketSync.BuildSearchIndex() end
                    end)
                end
                if MarketSyncDB and MarketSyncDB.PassiveSync and MarketSync.SendAdvertisement then
                    C_Timer.After(2, function()
                        if MarketSync.SendAdvertisement then MarketSync.SendAdvertisement() end
                    end)
                end
            end
        end

        if isAuctionatorFullScan and completedKeys then
            local capture = MarketSync.CaptureAuctionatorRawSuffixScan
            local started = type(capture) == "function" and capture(rawScan, FinishSnapshot, completedKeys)
            if started then return end
            if MarketSyncDB and not MarketSyncDB.AuctionatorSuffixFidelityWarningShown then
                MarketSyncDB.AuctionatorSuffixFidelityWarningShown = true
                print("|cFFFF8800[MarketSync]|r Auctionator did not provide raw scan links. Exact numeric suffix prices cannot be captured from this scan; grouped prices are still available.")
            end
        end
        FinishSnapshot()
    end

    local function ScheduleDBSnapshot()
        if auctionatorDBSnapshotPending or not (C_Timer and C_Timer.After) then return end
        auctionatorDBSnapshotPending = true
        C_Timer.After(0, function()
            auctionatorDBSnapshotPending = false
            if suppressNextScheduledDBSnapshot then
                suppressNextScheduledDBSnapshot = false
                return
            end
            if fullScanState.active or IsNeutralCaptureActive() then return end
            local keys = pendingAuctionatorKeys
            pendingAuctionatorKeys = {}
            if auctionatorSetPriceHookInstalled and next(keys) then
                WarnGroupedSuffixKeys(keys)
                SnapshotAuctionatorChanges(false, keys)
            end
        end)
    end

    local scanEventSets = {}
    local fullScanEvents = Auctionator.FullScan and Auctionator.FullScan.Events
    local incrementalScanEvents = Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events
    if fullScanEvents then table.insert(scanEventSets, fullScanEvents) end
    if incrementalScanEvents then table.insert(scanEventSets, incrementalScanEvents) end
    function auctionatorFullScanListener:ReceiveEvent(eventName, scanData)
        if not (MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true) then return end
        if #scanEventSets == 0 then return end
        local ok, err = pcall(function()
            for _, events in ipairs(scanEventSets) do
                if events then
                    if events.ScanStart and eventName == events.ScanStart then
                        HandleFullScanStart()
                        break
                    elseif events.ScanComplete and eventName == events.ScanComplete then
                        HandleFullScanComplete(scanData, events == fullScanEvents)
                        break
                    elseif events.ScanFailed and eventName == events.ScanFailed then
                        HandleFullScanFailed()
                        break
                    end
                end
            end
        end)
        if not ok then
            ResetFullScanState()
            if MarketSync.FailNeutralFullScan then pcall(MarketSync.FailNeutralFullScan) end
            MarketSync.Debug("Auctionator scan integration failed: " .. tostring(err))
        end
    end

    if not auctionatorSetPriceHookInstalled and type(Auctionator.Database.SetPrice) == "function"
        and type(hooksecurefunc) == "function" then
        local ok, err = pcall(hooksecurefunc, Auctionator.Database, "SetPrice", function(_, dbKey)
            if not (MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true) then return end
            if dbKey == nil then return end
            local now = time()
            MarketSync._lastAuctionatorDBUpdate = now
            if MarketSyncDB then MarketSyncDB.LastAuctionatorScanTime = now end
            MarketSync._ahScanActivity = (MarketSync._ahScanActivity or 0) + 1
            if fullScanState.active then
                if fullScanState.keys then fullScanState.keys[dbKey] = true end
            elseif not IsNeutralCaptureActive() then
                pendingAuctionatorKeys[dbKey] = true
                ScheduleDBSnapshot()
            end
        end)
        auctionatorSetPriceHookInstalled = ok == true
        if not ok then MarketSync.Debug("Auctionator SetPrice hook unavailable: " .. tostring(err)) end
    end

    local api = Auctionator.API and Auctionator.API.v1
    if not auctionatorDBUpdateRegistered and api and type(api.RegisterForDBUpdate) == "function" then
        local ok = pcall(api.RegisterForDBUpdate, ADDON_NAME, function()
            if MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true then
                local now = time()
                MarketSync._lastAuctionatorDBUpdate = now
                MarketSyncDB.LastAuctionatorScanTime = now
                if MarketSync.RefreshCraftingInfoUI then MarketSync.RefreshCraftingInfoUI() end
            end
            ScheduleDBSnapshot()
        end)
        auctionatorDBUpdateRegistered = ok == true
    end

    if not auctionatorFullScanRegistered and Auctionator.EventBus
        and type(Auctionator.EventBus.Register) == "function" then
        local scanEvents = {}
        for _, events in ipairs(scanEventSets) do
            if events then
                if events.ScanStart then table.insert(scanEvents, events.ScanStart) end
                if events.ScanComplete then table.insert(scanEvents, events.ScanComplete) end
                if events.ScanFailed then table.insert(scanEvents, events.ScanFailed) end
            end
        end
        if #scanEvents == 0 then return end
        local ok, err = pcall(Auctionator.EventBus.Register, Auctionator.EventBus, auctionatorFullScanListener, scanEvents)
        auctionatorFullScanRegistered = ok == true
        if not ok then MarketSync.Debug("Auctionator scan event listener unavailable: " .. tostring(err)) end
    end
end
MarketSync.RegisterAuctionatorHooks = RegisterAuctionatorHooks

local function SafeRegisterEvent(frame, eventName)
    if frame and eventName then
        if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(eventName) then return end
        pcall(frame.RegisterEvent, frame, eventName)
    end
end
-- ================================================================
-- TIERED RETENTION DOWNSAMPLER
-- Hot (0-7d):    full 30-min resolution (synced via guild swarm)
-- Warm (8-30d):  daily compact summaries (D:min:max:avg:vol, local)
-- Cold (31-180d): weekly compact summaries (W:min:max:avg:vol, local)
-- Purge (>180d): hard deleted
-- Fixes memory leak: strips data.vh older than Hot cutoff (7d)
-- ================================================================
function MarketSync.DownsampleRetention(onComplete)
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB or not realmDB.PersonalData then
        if onComplete then onComplete(0, 0, 0, 0) end
        return
    end

    local currentDay = MarketSync.GetCurrentScanDay and MarketSync.GetCurrentScanDay() or math.floor(time() / 86400)
    -- The "History kept" preference sets the three tier lengths.
    local hotDays, warmDays, coldDays
    if MarketSync.GetRetentionDays then
        hotDays, warmDays, coldDays = MarketSync.GetRetentionDays()
    end
    hotDays = hotDays or MarketSync.RETENTION_HOT_DAYS or 7
    warmDays = warmDays or MarketSync.RETENTION_WARM_DAYS or 30
    coldDays = coldDays or MarketSync.RETENTION_COLD_DAYS or 180

    local hotCutoff  = currentDay - hotDays
    local warmCutoff = currentDay - warmDays
    local coldCutoff = currentDay - coldDays

    local compactedDailyCount = 0
    local compactedWeeklyCount = 0
    local purgedCount = 0
    local vhPrunedCount = 0
    local purgedVariantCount = 0

    if MarketSyncDB and MarketSyncDB.DebugMode then
        print(string.format("|cFF00FF00[MarketSync]|r Downsampling retention (Hot: %dd, Warm: %dd, Cold: %dd)",
            hotDays, warmDays, coldDays))
    end

    local co = coroutine.create(function()
        local i = 0
        -- Archived older history (MarketSyncHistory) follows the same tiers once loaded.
        local retentionStores = {realmDB.PersonalData, realmDB.GuildData or {}}
        for _, archived in ipairs(MarketSync.GetArchivedStores and MarketSync.GetArchivedStores() or {}) do retentionStores[#retentionStores + 1] = archived end
        for _, marketStore in ipairs(retentionStores) do
            for dbKey, data in pairs(marketStore) do
                if type(data) == "table" and data.h then
                    local weeklyBuckets = {}

                    for dayKey, histStr in pairs(data.h) do
                        if type(dayKey) == "string" and dayKey:sub(1, 2) == "W_" then
                            -- Cold weekly record
                            local weekNum = tonumber(dayKey:sub(3))
                            if weekNum then
                                local weekAnchorDay = weekNum * 7
                                if weekAnchorDay < coldCutoff then
                                    data.h[dayKey] = nil
                                    purgedCount = purgedCount + 1
                                end
                            end
                        else
                            local dayNum = tonumber(dayKey)
                            if dayNum then
                                if dayNum < coldCutoff then
                                    -- Beyond cold tier: hard purge
                                    data.h[dayKey] = nil
                                    purgedCount = purgedCount + 1
                                elseif dayNum < warmCutoff then
                                    -- Warm -> Cold: accumulate into weekly summary
                                    local weekNum = math.floor(dayNum / 7)
                                    local weekKey = "W_" .. tostring(weekNum)
                                    local rec = MarketSync.ParseCompactRecord(histStr)
                                    if not rec and not MarketSync.IsCompactRecord(histStr) then
                                        local compacted = MarketSync.CompactDayString(histStr)
                                        if compacted then
                                            rec = MarketSync.ParseCompactRecord(compacted)
                                        end
                                    end
                                    if rec then
                                        weeklyBuckets[weekKey] = MarketSync.MergeCompactRecords(
                                            weeklyBuckets[weekKey], rec)
                                    end
                                    data.h[dayKey] = nil
                                    compactedWeeklyCount = compactedWeeklyCount + 1
                                elseif dayNum < hotCutoff then
                                    -- Hot -> Warm: convert raw buckets to daily summary
                                    if not MarketSync.IsCompactRecord(histStr) then
                                        local compacted = MarketSync.CompactDayString(histStr)
                                        if compacted then
                                            data.h[dayKey] = compacted
                                            compactedDailyCount = compactedDailyCount + 1
                                        end
                                    end
                                elseif MarketSync.DeduplicateScanBuckets then
                                    data.h[dayKey] = MarketSync.DeduplicateScanBuckets(histStr)
                                end
                            end
                        end
                    end

                    -- Flush accumulated weekly records
                    for weekKey, wRec in pairs(weeklyBuckets) do
                        local existingStr = data.h[weekKey]
                        if existingStr then
                            local existingRec = MarketSync.ParseCompactRecord(existingStr)
                            if existingRec then
                                wRec = MarketSync.MergeCompactRecords(existingRec, wRec)
                            end
                        end
                        data.h[weekKey] = string.format("W:%s:%s:%s:%s",
                            MarketSync.ToBase36(wRec.min),
                            MarketSync.ToBase36(wRec.max),
                            MarketSync.ToBase36(wRec.avg),
                            MarketSync.ToBase36(wRec.volume))
                    end

                    -- Prune vh (verified history) leak: only keep hot tier for outbound sync
                    if type(data.vh) == "table" then
                        for vhDayKey, vhHistory in pairs(data.vh) do
                            local vhDayNum = tonumber(vhDayKey)
                            if not vhDayNum or vhDayNum < hotCutoff or (type(vhDayKey) == "string" and vhDayKey:sub(1, 2) == "W_") then
                                data.vh[vhDayKey] = nil
                                vhPrunedCount = vhPrunedCount + 1
                            elseif MarketSync.DeduplicateScanBuckets then
                                data.vh[vhDayKey] = MarketSync.DeduplicateScanBuckets(vhHistory)
                            end
                        end
                        if not next(data.vh) then
                            data.vh = nil
                        end
                    end
                end

                -- Retention applies to the complete price key. Once all three
                -- history tiers expire, remove only that exact item variant.
                if type(data) == "table"
                    and (not data.h or (type(data.h) == "table" and not next(data.h)))
                    and (not data.vh or (type(data.vh) == "table" and not next(data.vh)))
                    and (tonumber(data.d) or 0) < coldCutoff then
                    marketStore[dbKey] = nil
                    purgedVariantCount = purgedVariantCount + 1
                end

                i = i + 1
                if i % 500 == 0 then coroutine.yield() end
            end

        end
        if purgedVariantCount > 0 and MarketSync.InvalidateSyncCounts then
            MarketSync.InvalidateSyncCounts()
        end
        if purgedVariantCount > 0 and MarketSync.InvalidateIndexCache then
            MarketSync.InvalidateIndexCache()
        end
        if MarketSyncDB and MarketSyncDB.DebugMode and (compactedDailyCount > 0 or compactedWeeklyCount > 0 or purgedCount > 0 or vhPrunedCount > 0 or purgedVariantCount > 0) then
            print(string.format(
                "|cFF00FF00[MarketSync]|r Retention Downsampler: %d daily, %d weekly, %d old records, %d vh, %d expired variants",
                compactedDailyCount, compactedWeeklyCount, purgedCount, vhPrunedCount, purgedVariantCount))
        end
        if onComplete then
            onComplete(compactedDailyCount, compactedWeeklyCount, purgedCount, vhPrunedCount)
        end
    end)

    local function RunChunk()
        if coroutine.status(co) ~= "dead" then
            local ok, err = coroutine.resume(co)
            if not ok then
                if MarketSync.Debug then MarketSync.Debug("Error in Retention Downsampler coroutine: " .. tostring(err)) end
                error("Error in Retention Downsampler coroutine: " .. tostring(err))
            else
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.02, RunChunk)
                else
                    RunChunk()
                end
            end
        end
    end
    RunChunk()
end

local eventFrame = CreateFrame("Frame")
local function HandleAuctionatorScannerDetection()
    if not (MarketSyncDB and Auctionator and Auctionator.Database) then return end
    if MarketSyncDB.AuctionatorScannerUserChoice ~= true then
        MarketSyncDB.UseAuctionatorScanner = true
    end
    if MarketSyncDB.UseAuctionatorScanner ~= true then return end
    if MarketSync.Scanner and MarketSync.Scanner.Active then
        MarketSync.Scanner.Cancel("Auctionator scanning enabled")
    end
    if MarketSync.Provider and MarketSync.Provider.Select then MarketSync.Provider.Select() end
    if MarketSync.AuctionHouse and MarketSync.AuctionHouse.RefreshTabVisibility then
        MarketSync.AuctionHouse.RefreshTabVisibility()
    end
    if not MarketSyncDB.AuctionatorScannerNoticeShown then
        MarketSyncDB.AuctionatorScannerNoticeShown = true
        print("|cFF00FF00[MarketSync]|r Auctionator detected. MarketSync scanning is disabled. To re-enable it, turn off 'Use Auctionator Scanning (if present)' in MarketSync Settings.")
    end
end
SafeRegisterEvent(eventFrame, "ADDON_LOADED")
SafeRegisterEvent(eventFrame, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
SafeRegisterEvent(eventFrame, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
SafeRegisterEvent(eventFrame, "GROUP_ROSTER_UPDATE")
eventFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == "Auctionator" then
            HandleAuctionatorScannerDetection()
            if not MarketSync.Provider or MarketSync.Provider.GetActiveName() == "auctionator" then
                RegisterAuctionatorHooks()
            end
        elseif arg1 == ADDON_NAME or arg1 == "AuctionatorAnnouncer" then
            MarketSync.InitializeDB()
            RefreshLocalizedPopupText()
            HandleAuctionatorScannerDetection()
            CreateMinimapButton()
            if MarketSync.Provider and MarketSync.Provider.Initialize then
                MarketSync.Provider.Initialize()
            end
            if not MarketSync.Provider or MarketSync.Provider.GetActiveName() == "auctionator" then
                RegisterAuctionatorHooks()
            end

        -- FIRST LAUNCH PROTECTION: If the user doesn't have an offline personal snapshot pool yet,
        -- forcibly snapshot whatever exists in their Live Auctionator DB into the mirror pool right now.
        -- This guarantees new users don't see an empty "Personal Snapshot" screen if they've used Auctionator before.
        -- IMPORTANT: If PersonalScanTime exists, the user has already done a real AH scan and their
        -- PersonalData is sacred - never overwrite it on boot (guild sync grows the live DB, which
        -- would otherwise trigger the migration check every login).
        C_Timer.After(5, function()
            local hasPersonalScan = MarketSyncDB and MarketSync.GetRealmDB().PersonalScanTime
            if hasPersonalScan then return end  -- Sacred personal scan exists, do not touch

            local needsSnapshot = false
            if MarketSyncDB and MarketSync.GetRealmDB().PersonalData then
                local pdCount = 0
                for _ in pairs(MarketSync.GetRealmDB().PersonalData) do pdCount = pdCount + 1 end

                local auctCount = 0
                if Auctionator and Auctionator.Database and Auctionator.Database.db then
                    for _ in pairs(Auctionator.Database.db) do auctCount = auctCount + 1 end
                end

                if pdCount == 0 then
                    needsSnapshot = true  -- First launch, no data at all
                elseif auctCount > pdCount + 500 then
                    needsSnapshot = true  -- Pre-0.4.5 data without variant keys
                    if MarketSyncDB and MarketSyncDB.DebugMode then
                        print("|cFF00FF00[MarketSync]|r Migration: PersonalData is missing variant keys (" .. pdCount .. " vs " .. auctCount .. "), re-snapshotting...")
                    end
                end
            else
                needsSnapshot = true
            end
            if needsSnapshot and MarketSync.SnapshotPersonalScan then
                MarketSync.SnapshotPersonalScan()
            end
        end)

        self:RegisterEvent("PLAYER_ENTERING_WORLD")
    end
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")

        -- Older MarketSyncData loaders copy the pack into GuildData two seconds
        -- after login. Turn that copy off before it runs.
        if type(_G.MarketSyncData) == "table" then
            _G.MarketSyncData.InjectIntoMarketSync = function() return true, 0, 0 end
        end
        -- STAGE 1.5: Data Pack rows stay in the MarketSyncData add-on and load on
        -- demand (tooltips fall back to them when nothing was scanned). Remove
        -- rows older loaders copied into GuildData, so sync never shares them.
        C_Timer.After(2, function()
            if MarketSync.PurgeDataPackRowsFromGuildData then
                local removed = MarketSync.PurgeDataPackRowsFromGuildData()
                if removed > 0 and MarketSync.LogCacheEvent then
                    MarketSync.LogCacheEvent(string.format("|cffffff00[Data Pack]|r Removed %d pack rows from synced guild data.", removed))
                end
            end
            -- No pack preload here: the Data Pack loads only when a price lookup finds
            -- nothing scanned for the item (GetItemPriceAndScanInfo with allowDataPack).
        end)

        -- STAGE 1.6: one-time removal of your own scans that older versions copied
        -- into GuildData (they live in PersonalData). Runs in small steps.
        C_Timer.After(20, function()
            if not MarketSync.RemovePersonalCopiesFromGuild then return end
            local function Step()
                local ok, done = pcall(MarketSync.RemovePersonalCopiesFromGuild, nil, 300)
                if not ok then
                    if MarketSync.Debug then MarketSync.Debug("Guild copy cleanup: " .. tostring(done)) end
                elseif not done then
                    C_Timer.After(0.05, Step)
                end
            end
            Step()
        end)

        -- STAGE 1.7: Backend version check ping (10-18s after login)
        C_Timer.After(10 + math.random(0, 8), function()
            if MarketSync.BroadcastVersionPing then
                MarketSync.BroadcastVersionPing()
            end
        end)

        -- STAGE 2: Passive sync (45s) - sets up guild advertisement ticker
        C_Timer.After(45, function()
            -- ... (rest of stage 2)
            MarketSync.myRealm = MarketSync.GetAuctionRealm()
            MarketSync.StartPassiveSync()
            if MarketSyncDB and MarketSyncDB.DebugMode then
                print("|cFF00FF00[MarketSync]|r Stage 2: Passive sync started (45s)")
            end
        end)

        -- STAGE 2.5: Metadata pruning & store deduplication (60s)
        C_Timer.After(60, function()
            if MarketSync.PruneMetadata then
                MarketSync.PruneMetadata()
            end
            if MarketSync.DeduplicateRealmStores then
                MarketSync.DeduplicateRealmStores()
            end
            if MarketSync.ValidateItemInfoCacheAsync then
                MarketSync.ValidateItemInfoCacheAsync()
            end
            if MarketSync.CollectFreedMemory then
                MarketSync.CollectFreedMemory()
            end
        end)

        -- STAGE 3: Search index cache (90s) - only if user opted in
        C_Timer.After(90, function()
            -- Low RAM with "keep Main tab source loaded": build just that source.
            if MarketSync.LowRamKeptSource and MarketSync.LowRamKeptSource() then
                if MarketSync.PreloadKeptSource then MarketSync.PreloadKeptSource() end
            elseif MarketSyncDB and MarketSyncDB.BuildCacheOnStartup then
                if MarketSyncDB.DebugMode then
                    print("|cFF00FF00[MarketSync]|r Stage 3: Building search index (90s)")
                end
                if MarketSync.BuildSearchIndex then
                    MarketSync.BuildSearchIndex()
                end
            end
        end)

        -- STAGE 4: Tiered Retention Downsampler (120s)
        -- Hot (0-7d):    full 30-min resolution (synced via guild swarm)
        -- Warm (8-30d):  daily compact summaries (D:min:max:avg:vol, local)
        -- Cold (31-180d): weekly compact summaries (W:min:max:avg:vol, local)
        -- Purge (>180d): deleted
        C_Timer.After(120, function()
            if MarketSync.DownsampleRetention then
                MarketSync.DownsampleRetention()
            end
        end)
        if C_Timer.NewTicker then
            C_Timer.NewTicker(86400, function()
                if MarketSync.DownsampleRetention then MarketSync.DownsampleRetention() end
                if MarketSync.PruneMetadata then MarketSync.PruneMetadata() end
            end)
        end

        -- Register for AH events so we can invalidate the scan cache dynamically
        SafeRegisterEvent(self, "AUCTION_HOUSE_CLOSED")
        SafeRegisterEvent(self, "AUCTION_HOUSE_SHOW")

        -- Register for Smart Rules state tracking (combat/instance transitions)
        SafeRegisterEvent(self, "PLAYER_REGEN_DISABLED")   -- Entering combat
        SafeRegisterEvent(self, "PLAYER_REGEN_ENABLED")    -- Leaving combat
        SafeRegisterEvent(self, "ZONE_CHANGED_NEW_AREA")   -- Entering/leaving instances
        SafeRegisterEvent(self, "SKILL_LINES_CHANGED")
        SafeRegisterEvent(self, "TRADE_SKILL_SHOW")
        SafeRegisterEvent(self, "TRADE_SKILL_DATA_SOURCE_CHANGED")
        SafeRegisterEvent(self, "TRADE_SKILL_LIST_UPDATE")
        SafeRegisterEvent(self, "TRADE_SKILL_UPDATE")
        -- Classic Era / TBC Enchanting uses the older Craft window.
        if type(GetCraftInfo) == "function" then
            SafeRegisterEvent(self, "CRAFT_SHOW")
            SafeRegisterEvent(self, "CRAFT_UPDATE")
        end
        if MarketSync.RefreshKnownProfessionCache then
            MarketSync.RefreshKnownProfessionCache()
        end
        MarketSync._lastCanSync = MarketSync.CanSync and MarketSync.CanSync() or true

    elseif event == "AUCTION_HOUSE_SHOW"
        or (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and (arg1 == 21 or (Enum and Enum.PlayerInteractionType and arg1 == Enum.PlayerInteractionType.Auctioneer))) then
        MarketSync.IsAuctionHouseOpen = true
        MarketSync.IsNeutralAHOpen = false

        -- The legacy/native scanner path uses these counts as a fallback. Auctionator
        -- integration uses exact scan events and should not sweep its whole DB on AH open.
        MarketSync._ahOpenItemCount = 0
        MarketSync._ahOpenTodayCount = 0
        local liveStore = MarketSync.Provider and MarketSync.Provider.GetLiveStore()
            or (Auctionator and Auctionator.Database and Auctionator.Database.db)
        local auctionatorIntegration = MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true
            and Auctionator and Auctionator.Database
        if liveStore and not auctionatorIntegration then
            local today = MarketSync.GetCurrentScanDay()
            for _, data in pairs(liveStore) do
                MarketSync._ahOpenItemCount = MarketSync._ahOpenItemCount + 1
                if (type(data) == "table" and data.h and data.h[tostring(today)])
                    or (data and data.latest and data.latest.seenAt and (time() - data.latest.seenAt) < 86400) then
                    MarketSync._ahOpenTodayCount = MarketSync._ahOpenTodayCount + 1
                end
            end
        end

        if MarketSync.HandleAuctionHouseShown then
            local ok, isNeutral = pcall(MarketSync.HandleAuctionHouseShown)
            if ok then
                MarketSync.IsNeutralAHOpen = isNeutral and true or false
            else
                MarketSync.Debug("Neutral AH show hook failed: " .. tostring(isNeutral))
            end
        end

    elseif event == "AUCTION_HOUSE_CLOSED"
        or (event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and (arg1 == 21 or (Enum and Enum.PlayerInteractionType and arg1 == Enum.PlayerInteractionType.Auctioneer))) then
        -- Guard: Only run the snapshot pipeline if we actually tracked the AH opening.
        if not MarketSync.IsAuctionHouseOpen then
            MarketSync.Debug("AUCTION_HOUSE_CLOSED fired but AH was never opened — ignoring (spurious event)")
            return
        end
        MarketSync.IsAuctionHouseOpen = false
        -- Scan completion requests an ADV while the auctioneer is still open.
        -- Retry it independently of cache/stat invalidation and item-count changes.
        if MarketSync.ResumePendingAdvertisements then MarketSync.ResumePendingAdvertisements() end
        local wasNeutralSession = MarketSync.IsNeutralAHOpen
        MarketSync.IsNeutralAHOpen = false

        if MarketSync.HandleAuctionHouseClosed then
            local ok, wasNeutral = pcall(MarketSync.HandleAuctionHouseClosed)
            if ok and wasNeutral then
                wasNeutralSession = true
            elseif not ok then
                MarketSync.Debug("Neutral AH close hook failed: " .. tostring(wasNeutral))
            end
        end

        if wasNeutralSession then
            return
        end
        if MarketSyncDB and MarketSyncDB.UseAuctionatorScanner == true and Auctionator and Auctionator.Database then
            -- Auctionator's exact DB-update/full-scan hooks already imported data.
            -- Closing the AH is not evidence that a complete personal scan occurred.
            MarketSync.GetRealmDB().CachedScanStats = nil
            MarketSync._ahOpenItemCount = nil
            MarketSync._ahOpenTodayCount = nil
            MarketSync._ahFullScanCompleted = nil
            MarketSync._ahScanActivity = nil
            return
        end
        if MarketSyncDB then
            local today = MarketSync.GetCurrentScanDay()
            local myLatestScanDay = MarketSync.GetMyLatestScanDay()

            -- Immediately snapshot the latest DB state exclusively to the PersonalData pool
            if MarketSync.SnapshotPersonalScan then
                local _, todayCount, changedCount = MarketSync.SnapshotPersonalScan()

                local preCount = MarketSync._ahOpenItemCount or 0
                local preToday = MarketSync._ahOpenTodayCount or 0
                local postCount = 0
                local postToday = 0
                local today = MarketSync.GetCurrentScanDay()

                local liveStore = MarketSync.Provider and MarketSync.Provider.GetLiveStore()
                    or (Auctionator and Auctionator.Database and Auctionator.Database.db)
                if liveStore then
                    for _, data in pairs(liveStore) do 
                        postCount = postCount + 1 
                        if (type(data) == "table" and data.h and data.h[tostring(today)])
                            or (data and data.latest and data.latest.seenAt and (time() - data.latest.seenAt) < 86400) then
                            postToday = postToday + 1
                        end
                    end
                end
                
                -- Detect a real scan if Auctionator/Scanner scanned, items grew, or price changes were recorded
                local scannerScanned = MarketSyncForeverScanner and MarketSyncForeverScanner.Store and MarketSyncForeverScanner.Store.completedWatchScans and MarketSyncForeverScanner.Store.completedWatchScans > 0
                local scanCompleted = MarketSync._ahFullScanCompleted or scannerScanned
                local scanActivity = MarketSync._ahScanActivity and MarketSync._ahScanActivity > 0
                local countGrew = (postCount > preCount) or (postToday > preToday)
                local changesRecorded = (changedCount and changedCount > 0)

                local realScanOccurred = scanCompleted or scanActivity or countGrew or changesRecorded
                MarketSync._ahOpenItemCount = nil
                MarketSync._ahOpenTodayCount = nil
                MarketSync._ahFullScanCompleted = nil
                MarketSync._ahScanActivity = nil

                if realScanOccurred then
                    local now = time()
                    local realmDB = MarketSync.GetRealmDB()
                    MarketSync.RecordPersonalScan(realmDB, now)
                    realmDB.SwarmTSF = now
                    if myLatestScanDay == today then
                        MarketSync.GetRealmDB().LastCountDay = today
                        MarketSync.GetRealmDB().LastTodayCount = todayCount
                    end
                elseif not realScanOccurred then
                    MarketSync.Debug("AH closed without a real scan (" .. preCount .. " -> " .. postCount .. " items) — skipping PersonalScanTime stamp")
                end
            end

            if MarketSync.GetRealmDB().CachedScanStats then
                MarketSync.GetRealmDB().CachedScanStats = nil
                if MarketSyncDB.PassiveSync and MarketSync.SendAdvertisement then
                    -- Broadcast our new findings roughly 2 seconds after closing the AH
                    C_Timer.After(2, function() MarketSync.SendAdvertisement() end)
                end
            end

            -- Invalidate browse index so Guild Sync tab reflects fresh scan data
            -- then trigger a rebuild so the async resolver starts fresh
            if MarketSync.InvalidateIndexCache then
                MarketSync.InvalidateIndexCache()
            end
            if MarketSync.BuildSearchIndex then
                C_Timer.After(1, function() MarketSync.BuildSearchIndex() end)
            end
        end

    -- Keep known profession recipes in sync with the player's profession book.
    elseif event == "TRADE_SKILL_SHOW"
        or event == "TRADE_SKILL_DATA_SOURCE_CHANGED"
        or event == "TRADE_SKILL_LIST_UPDATE"
        or event == "TRADE_SKILL_UPDATE"
        or event == "CRAFT_SHOW"
        or event == "CRAFT_UPDATE"
        or event == "SKILL_LINES_CHANGED" then
        if MarketSync.RefreshKnownProfessionCache then
            MarketSync.RefreshKnownProfessionCache()
        end
        if event == "SKILL_LINES_CHANGED" then
            return
        end
        if MarketSync.RefreshKnownCraftingRecipes then
            local source = (event == "CRAFT_SHOW" or event == "CRAFT_UPDATE") and "craft" or "trade"
            local scanned = MarketSync.RefreshKnownCraftingRecipes(source)
            if not scanned and source == "trade" and C_Timer and C_Timer.After
                and (event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED") then
                C_Timer.After(0.25, function()
                    if MarketSync.RefreshKnownCraftingRecipes then
                        MarketSync.RefreshKnownCraftingRecipes("trade")
                    end
                end)
            end
        end

    elseif event == "GROUP_ROSTER_UPDATE" then
        if MarketSync.BroadcastVersionPing then
            MarketSync.BroadcastVersionPing()
        end

    -- ================================================================
    -- SMART RULES: State Transition Logging
    -- Detect when sync eligibility changes and log the reason
    -- ================================================================
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED"
        or event == "ZONE_CHANGED_NEW_AREA" then
        if event == "ZONE_CHANGED_NEW_AREA" and MarketSync.BroadcastVersionPing then
            C_Timer.After(3, function()
                if MarketSync.BroadcastVersionPing then MarketSync.BroadcastVersionPing() end
            end)
        end

        -- Short delay to let WoW state settle (IsInInstance can lag slightly on zone transitions)
        C_Timer.After(0.5, function()
            if not MarketSync.CanSync then return end
            local canNow = MarketSync.CanSync()
            local couldBefore = MarketSync._lastCanSync

            if canNow ~= couldBefore then
                MarketSync._lastCanSync = canNow

                -- Determine the specific reason for the state change
                local reason = ""
                if not canNow then
                    -- Identify why sync was disabled
                    if InCombatLockdown and InCombatLockdown() then
                        reason = "Entered Combat"
                    elseif IsInInstance then
                        local inInstance, instanceType = IsInInstance()
                        if inInstance then
                            if instanceType == "raid" then reason = "Entered Raid"
                            elseif instanceType == "party" then reason = "Entered Dungeon"
                            elseif instanceType == "pvp" then reason = "Entered Battleground"
                            elseif instanceType == "arena" then reason = "Entered Arena"
                            else reason = "Entered Instance (" .. (instanceType or "unknown") .. ")"
                            end
                        end
                    end
                    if reason == "" then reason = "Smart Rules" end

                    if MarketSync.LogNetworkEvent then
                        MarketSync.LogNetworkEvent("|cffff4444[Smart Rules]|r Sync |cffff4444DISABLED|r - " .. reason)
                    end
                    MarketSync.Debug("Smart Rules: Sync DISABLED - " .. reason)
                    if MarketSync.UpdateSwarmUI then
                        MarketSync.UpdateSwarmUI(UnitName("player"), "Paused (" .. reason .. ")")
                    end
                    if MarketSync.SetPullRequestPending then
                        MarketSync.SetPullRequestPending(false)
                    end
                else
                    -- Identify why sync was re-enabled
                    if event == "PLAYER_REGEN_ENABLED" then
                        reason = "Left Combat"
                    elseif event == "ZONE_CHANGED_NEW_AREA" then
                        reason = "Left Instance"
                    else
                        reason = "Conditions cleared"
                    end

                    if MarketSync.LogNetworkEvent then
                        MarketSync.LogNetworkEvent("|cff44ff44[Smart Rules]|r Sync |cff44ff44ENABLED|r - " .. reason)
                    end
                    MarketSync.Debug("Smart Rules: Sync ENABLED - " .. reason)
                    if MarketSync.UpdateSwarmUI then
                        MarketSync.UpdateSwarmUI(UnitName("player"), nil)
                    end

                    -- If a fresher ADV was deferred while we were blocked, process it now.
                    if MarketSync.ProcessDeferredADV then
                        C_Timer.After(0.5, function()
                            if MarketSync.ProcessDeferredADV then
                                MarketSync.ProcessDeferredADV()
                            end
                        end)
                    end
                end
            end
        end)
    end
end)

-- ================================================================
-- SLASH COMMANDS
-- ================================================================
SLASH_MarketSync1 = "/marketsync"
SLASH_MarketSync2 = "/ms"
SLASH_MarketSync3 = "/aucann"
SLASH_MARKETSYNCDATA1 = "/msdata"
SlashCmdList.MARKETSYNCDATA = MarketSync.ReviewMarketSyncData
SlashCmdList["MarketSync"] = function(msg)
    local trimmedMsg = (msg or ""):match("^%s*(.-)%s*$") or ""
    local cmd, arg = trimmedMsg:match("^(%S*)%s*(.*)$")
    cmd = cmd and cmd:lower() or ""
    arg = (arg or ""):match("^%s*(.-)%s*$") or ""

    if cmd == "" or cmd == "ui" or cmd == "open" or cmd == "search" or cmd == "browse" or cmd == "toggle" then
        if MarketSync_ToggleUI then
            MarketSync_ToggleUI()
        end
    elseif cmd == "craft" or cmd == "crafting" or cmd == "crafts" or cmd == "mats" then
        if MarketSync.ToggleCraftManager then
            MarketSync.ToggleCraftManager()
        elseif MarketSync.OpenCraftManager then
            MarketSync.OpenCraftManager()
        elseif MarketSync.OpenCraftingTree then
            MarketSync.OpenCraftingTree()
        end
    elseif (cmd == "ledger" or cmd == "items") and MarketSync.RunLedgerCommand then
        MarketSync.RunLedgerCommand()
    elseif cmd == "sidecar" or cmd == "drawer" or cmd == "breakout" or cmd == "lists" then
        if MarketSync.ToggleSidecarAnywhere then
            MarketSync.ToggleSidecarAnywhere()
        elseif MarketSync.ToggleAHSidecar then
            MarketSync.ToggleAHSidecar()
        elseif MarketSync.AHSidecar and MarketSync.AHSidecar.Toggle then
            MarketSync.AHSidecar.Toggle()
        elseif MarketSync.AHSidecar and MarketSync.AHSidecar.ShowForMain then
            MarketSync.AHSidecar.ShowForMain()
        end
    elseif cmd == "import" then
        if arg ~= "" then
            if MarketSync.ImportShoppingListString then
                local res, err = MarketSync.ImportShoppingListString(arg, { mode = "merge" })
                if res then
                    print(string.format("|cff00ff00[MarketSync]|r Imported '%s' (%d item(s)).", tostring(res.listName), tonumber(res.itemCount) or 0))
                    if MarketSync.AHSidecar and MarketSync.AHSidecar.SelectShoppingList then
                        pcall(MarketSync.AHSidecar.SelectShoppingList, res.listName)
                    end
                else
                    print("|cffff4444[MarketSync]|r Import failed: " .. tostring(err))
                end
            else
                print("|cffff4444[MarketSync]|r Shopping list codec unavailable.")
            end
        elseif MarketSync.ShowListImportDialog then
            MarketSync.ShowListImportDialog({
                onSuccess = function(res)
                    if res and res.listName then
                        print(string.format("|cff00ff00[MarketSync]|r Imported '%s' (%d item(s)).", tostring(res.listName), tonumber(res.itemCount) or 0))
                        if MarketSync.AHSidecar and MarketSync.AHSidecar.SelectShoppingList then
                            pcall(MarketSync.AHSidecar.SelectShoppingList, res.listName)
                        end
                    end
                end,
            })
        else
            print("|cFF00FF00[MarketSync]|r Usage: /ms import <!MS1!...>")
        end
    elseif cmd == "export" then
        local targetList = arg
        if targetList == "" then
            targetList = (MarketSync.AHSidecar and MarketSync.AHSidecar.GetSelectedShoppingListName
                and MarketSync.AHSidecar.GetSelectedShoppingListName()) or "Favorites"
        elseif MarketSync.Favorites and MarketSync.Favorites.GetLists then
            local lists = MarketSync.Favorites.GetLists()
            local lowerArg = targetList:lower()
            for _, candidate in ipairs(lists) do
                if candidate == targetList or candidate:lower() == lowerArg then
                    targetList = candidate
                    break
                end
            end
        end
        if MarketSync.ShowListExportDialog then
            local frame, err = MarketSync.ShowListExportDialog(targetList)
            if not frame and err then
                print("|cffff4444[MarketSync]|r Export failed: " .. tostring(err))
            end
        elseif MarketSync.ExportShoppingListString then
            local encoded, err = MarketSync.ExportShoppingListString(targetList)
            if encoded then
                print("|cff00ff00[MarketSync]|r " .. encoded)
            else
                print("|cffff4444[MarketSync]|r Export failed: " .. tostring(err))
            end
        else
            print("|cffff4444[MarketSync]|r Shopping list codec unavailable.")
        end
    elseif cmd == "theme" then
        if arg == "legacy" or arg == "forever" or arg == "auto" then
            MarketSync.SetUITheme(arg)
        else
            print("|cFF00FF00[MarketSync]|r Current theme: " .. MarketSync.GetUIThemePreference() .. " (active: " .. MarketSync.GetUITheme() .. ")")
            print("|cFF00FF00[MarketSync]|r Usage: /ms theme [legacy|forever|auto]")
        end
    elseif cmd == "stats" or cmd == "config" or cmd == "options" or cmd == "settings" then
        if Settings and Settings.OpenToCategory and category then
            Settings.OpenToCategory(category:GetID())
        elseif InterfaceOptionsFrame_OpenToCategory then
            InterfaceOptionsFrame_OpenToCategory(panel.name)
        end
    elseif cmd == "tooltip" then
        if MarketSync.PrintTooltipDiagnostics then MarketSync.PrintTooltipDiagnostics() end
    elseif cmd == "debug" then
        MarketSyncDB.DebugMode = not MarketSyncDB.DebugMode
        print("|cFF00FF00[MarketSync]|r Debug diagnostics " .. (MarketSyncDB.DebugMode and "|cff40ff40on|r: debug messages print to chat." or "|cffff4040off|r."))
    elseif cmd == "block" then
        if #arg > 0 then MarketSync.ToggleBlock(arg, "block") else print("|cFF00FF00[MarketSync]|r Usage: /ms block [playername]") end
    elseif cmd == "unblock" then
        if #arg > 0 then MarketSync.ToggleBlock(arg, "unblock") else print("|cFF00FF00[MarketSync]|r Usage: /ms unblock [playername]") end
    else
        print("|cFF00FF00[MarketSync]|r " .. MarketSync.L("HELP_HEADER"))
        print("  " .. MarketSync.L("HELP_OPEN"))
        print("  " .. MarketSync.L("HELP_CRAFT"))
        if MarketSync.RunLedgerCommand then
            print("  " .. MarketSync.L("HELP_LEDGER"))
        end
        print("  " .. MarketSync.L("HELP_SIDECAR"))
        print("  " .. MarketSync.L("HELP_IMPORT"))
        print("  " .. MarketSync.L("HELP_EXPORT"))
        print("  " .. MarketSync.L("HELP_THEME"))
        print("  " .. MarketSync.L("HELP_CONFIG"))
        print("  " .. MarketSync.L("HELP_TOOLTIP"))
        print("  " .. MarketSync.L("HELP_DEBUG"))
        print("  " .. MarketSync.L("HELP_BLOCK"))
        print("  " .. MarketSync.L("HELP_UNBLOCK"))
        print("  " .. MarketSync.L("HELP_DATA"))
    end
end

SLASH_MarketSyncCraft1 = "/mscraft"
SLASH_MarketSyncCraft2 = "/craftmanager"
SLASH_MarketSyncCraft3 = "/crafts"
SlashCmdList["MarketSyncCraft"] = function()
    if MarketSync.ToggleCraftManager then
        MarketSync.ToggleCraftManager()
    elseif MarketSync.OpenCraftManager then
        MarketSync.OpenCraftManager()
    elseif MarketSync.OpenCraftingTree then
        MarketSync.OpenCraftingTree()
    end
end


SLASH_MarketSyncSidecar1 = "/sidecar"
SLASH_MarketSyncSidecar2 = "/mssidecar"
SlashCmdList["MarketSyncSidecar"] = function()
    if MarketSync.ToggleSidecarAnywhere then
        MarketSync.ToggleSidecarAnywhere()
    elseif MarketSync.ToggleAHSidecar then
        MarketSync.ToggleAHSidecar()
    elseif MarketSync.AHSidecar and MarketSync.AHSidecar.Toggle then
        MarketSync.AHSidecar.Toggle()
    elseif MarketSync.AHSidecar and MarketSync.AHSidecar.ShowForMain then
        MarketSync.AHSidecar.ShowForMain()
    end
end
