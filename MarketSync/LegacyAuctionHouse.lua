-- Classic-family native Auction House tabs and the shared sidecar.
-- Dispatch (AH.ShowAuctionHousePanel), tab visibility (AH.TabVisibility) and
-- the AH event listener live in AuctionHouse.lua so both clients share them.
local AH = MarketSync and MarketSync.AuctionHouse
if not AH then return end

local function HidePanels()
    for _, host in pairs(AH.LegacyHosts or {}) do host:Hide() end
    if AH.LegacyFooter then AH.LegacyFooter:Hide() end
end

local function SidecarFor(kind)
    if MarketSync.AHSidecar and MarketSync.AHSidecar.SetVisibleForAH then
        local selected = AuctionFrame and PanelTemplates_GetSelectedTab
            and PanelTemplates_GetSelectedTab(AuctionFrame)
        local visible = kind == "search" or kind == "scanner" or (kind == "native" and selected ~= 3)
        MarketSync.AHSidecar.SetVisibleForAH(visible)
        if visible and kind == "native" and MarketSync.AHSidecar.SetMode and not MarketSync.AHSidecar._preserveMode then
            local auctionatorSell = _G.AuctionatorTabs_Selling
            if auctionatorSell and selected == auctionatorSell:GetID() then
                MarketSync.AHSidecar.SetMode("sell")
            elseif MarketSync.AHSidecar.currentMode ~= "craft" then
                MarketSync.AHSidecar.SetMode("lists")
            end
        end
    end
end

function AH.AttachLegacy()
    if AH.LegacyAttached then return true end
    if not AH.IsLegacyClient() then return false end
    local auctionFrame = _G.AuctionFrame
    if not auctionFrame or not auctionFrame.numTabs then return false end
    -- Every legacy client uses the shared scanner page, the same design as
    -- Forever. The multi-item page (UI_LegacyMultiScan.lua) is kept but unused.
    local factories = {
        search = MarketSync.CreateLegacySearchPanel,
        scanner = MarketSync.CreateAHScannerPanel,
        processing = MarketSync.CreateProcessingPanel,
        alerts = MarketSync.CreateNotificationsPanel,
        analytics = MarketSync.CreateAnalyticsPanel,
    }
    if not factories.search or not factories.scanner then return false end

    local hosts, tabs = {}, {}
    AH.LegacyHosts, AH.LegacyTabs = hosts, tabs
    local interface = GetBuildInfo and select(4, GetBuildInfo())
    local compactChrome = tonumber(interface) ~= 16001
    if compactChrome then
        -- Cover the unused native action-button wells cleanly in dark stone and
        -- provide a matching bottom-right Close button like native AH tabs.
        local footer = CreateFrame("Frame", nil, auctionFrame, "BackdropTemplate")
        footer:SetPoint("BOTTOMLEFT", auctionFrame, "BOTTOMLEFT", 188, 11)
        footer:SetPoint("BOTTOMRIGHT", auctionFrame, "BOTTOMRIGHT", -8, 11)
        footer:SetHeight(24)
        footer:SetFrameLevel(auctionFrame:GetFrameLevel() + 9)
        footer:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        footer:SetBackdropColor(0.085, 0.085, 0.090, 1)
        footer:SetBackdropBorderColor(0.24, 0.24, 0.26, 0.85)
        local footerClose = CreateFrame("Button", nil, footer, "UIPanelButtonTemplate")
        if footerClose.SetSize then
            footerClose:SetSize(80, 22)
        elseif footerClose.SetHeight then
            footerClose:SetHeight(22)
        end
        footerClose:SetPoint("RIGHT", footer, "RIGHT", -1, 0)
        footerClose:SetText(CLOSE or "Close")
        footerClose:SetScript("OnClick", function()
            if CloseAuctionHouse then CloseAuctionHouse() end
            if HideUIPanel then HideUIPanel(auctionFrame) else auctionFrame:Hide() end
        end)
        footer.CloseButton = footerClose
        footer:Hide()
        AH.LegacyFooter = footer

        local portraitContainer = auctionFrame.PortraitContainer
        if portraitContainer and portraitContainer.SetFrameLevel then
            portraitContainer:SetFrameLevel(auctionFrame:GetFrameLevel() + 30)
        else
            local portrait = auctionFrame.portrait or _G.AuctionFramePortrait
            if portrait and portrait.SetParent then
                local overlay = CreateFrame("Frame", nil, auctionFrame)
                overlay:SetAllPoints(auctionFrame)
                overlay:SetFrameLevel(auctionFrame:GetFrameLevel() + 30)
                overlay:EnableMouse(false)
                -- A circular rim keeps the lower portrait edge complete above
                -- the opaque custom panels, without raising native panel art.
                if overlay.CreateMaskTexture then
                    local rim = overlay:CreateTexture(nil, "BACKGROUND")
                    rim:SetSize(portrait:GetWidth() + 6, portrait:GetHeight() + 6)
                    rim:SetPoint("CENTER", portrait, "CENTER", 0, 0)
                    rim:SetColorTexture(0.65, 0.52, 0.23, 1)
                    local mask = overlay:CreateMaskTexture()
                    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
                    mask:SetAllPoints(rim)
                    rim:AddMaskTexture(mask)
                end
                portrait:SetParent(overlay)
                portrait:SetDrawLayer("OVERLAY")
                AH.LegacyPortraitOverlay = overlay
            end
        end
    end
    local function MakeHost(factory)
        local host = CreateFrame("Frame", nil, auctionFrame)
        host:SetPoint("TOPLEFT", auctionFrame, "TOPLEFT", compactChrome and 18 or 12, -38)
        host:SetPoint("BOTTOMRIGHT", auctionFrame, "BOTTOMRIGHT", -12, compactChrome and 38 or 32)
        host:SetFrameLevel(auctionFrame:GetFrameLevel() + 10)
        if compactChrome and host.CreateTexture then
            -- Full seamless dark-stone fill covering native AuctionFrame Browse/Bid
            -- divider lines strictly inside the silver/iron walls (x=16..-4, y=-36..37).
            local canvas = host:CreateTexture(nil, "BACKGROUND", nil, -8)
            canvas:SetPoint("TOPLEFT", auctionFrame, "TOPLEFT", 16, -36)
            canvas:SetPoint("BOTTOMRIGHT", auctionFrame, "BOTTOMRIGHT", -4, 37)
            canvas:SetTexture("Interface\\AddOns\\MarketSync\\Media\\LegacyStoneCanvas", "REPEAT", "REPEAT")
            if canvas.SetHorizTile then canvas:SetHorizTile(true) end
            if canvas.SetVertTile then canvas:SetVertTile(true) end
            host.CanvasBackground = canvas
        end
        host.MarketSyncCompactLegacyLayout = compactChrome
        host.Content = factory(host)
        host:SetScript("OnShow", function()
            if AH.LegacyFooter then AH.LegacyFooter:Show() end
            if MarketSync.MainFrame and MarketSync.MainFrame:IsShown() then MarketSync.MainFrame:Hide() end
            local content = host.Content
            if content then
                if content.Show then content:Show() end
                if content.OnShow then content.OnShow(content) end
            end
        end)
        host:Hide()
        return host
    end

    local order = {
        { kind = "search", label = "Search" },
        { kind = "scanner", label = "Scan" },
        { kind = "processing", label = "Process" },
        { kind = "alerts", label = "Alerts" },
        { kind = "analytics", label = "Analytics" },
    }
    for _, entry in ipairs(order) do
        if factories[entry.kind] then
            hosts[entry.kind] = MakeHost(factories[entry.kind])
            local index = auctionFrame.numTabs + 1
            local tab = CreateFrame("Button", "AuctionFrameTab" .. index, auctionFrame, "AuctionTabTemplate")
            tab:SetID(index)
            tab:SetText(entry.label)
            tab:SetPoint("LEFT", _G["AuctionFrameTab" .. (index - 1)], "RIGHT", -15, 0)
            PanelTemplates_SetNumTabs(auctionFrame, index)
            if PanelTemplates_EnableTab then PanelTemplates_EnableTab(auctionFrame, index) end
            if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
            tabs[entry.kind] = tab
        end
    end
    AH.LegacySearchTab, AH.LegacyScannerTab = tabs.search, tabs.scanner
    AH.LegacySearchHost, AH.LegacyScannerHost = hosts.search, hosts.scanner
    AH.LegacyScannerPanel = hosts.scanner and hosts.scanner.Content
    AH.LegacyAnalyticsPanel = hosts.analytics and hosts.analytics.Content

    local function Select(kind)
        if not auctionFrame:IsShown() or not tabs[kind] then return false end
        HidePanels()
        if type(AuctionFrameTab_OnClick) == "function" then AuctionFrameTab_OnClick(tabs[kind]) end
        hosts[kind]:Show()
        SidecarFor(kind)
        return true
    end
    AH.ShowLegacyPanel = Select
    for kind, tab in pairs(tabs) do
        tab:SetScript("OnClick", function() Select(kind) end)
    end

    -- Shows or hides each Classic tab from the shared visibility table and
    -- re-chains the visible tabs. Retail uses AH.RefreshModernTabs instead.
    AH.RefreshLegacyTabs = function()
        local visible = AH.TabVisibility()
        local firstTab = tabs.search
        local previous = firstTab and _G["AuctionFrameTab" .. (firstTab:GetID() - 1)]
            or _G.AuctionFrameTab3
        for _, entry in ipairs(order) do
            local tab = tabs[entry.kind]
            if tab then
                if visible[entry.kind] then
                    tab:ClearAllPoints()
                    tab:SetPoint("LEFT", previous, "RIGHT", -15, 0)
                    tab:Show()
                    previous = tab
                else
                    if hosts[entry.kind] and hosts[entry.kind]:IsShown() then Select("search") end
                    tab:Hide()
                end
            end
        end
    end
    AH.RefreshLegacyTabs()

    if type(hooksecurefunc) == "function" and type(AuctionFrameTab_OnClick) == "function" then
        hooksecurefunc("AuctionFrameTab_OnClick", function(tab)
            for kind, ownTab in pairs(tabs) do
                if tab == ownTab then
                    HidePanels()
                    SidecarFor(kind)
                    return
                end
            end
            HidePanels()
            SidecarFor("native")
        end)
    end
    if MarketSync.CreateAHSidecar then
        AH.Sidecar = MarketSync.CreateAHSidecar(auctionFrame)
        SidecarFor("native")
    end
    auctionFrame:HookScript("OnShow", function()
        local selected = PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(auctionFrame)
        for kind, tab in pairs(tabs) do
            if tab:GetID() == selected then SidecarFor(kind); return end
        end
        SidecarFor("native")
    end)
    auctionFrame:HookScript("OnHide", function()
        if MarketSync.AHSidecar and MarketSync.AHSidecar.SetVisibleForAH then
            MarketSync.AHSidecar.SetVisibleForAH(false)
        end
        HidePanels()
        if MarketSync.Scanner and MarketSync.Scanner.Active then
            MarketSync.Scanner.Cancel("Auction House closed")
        end
    end)
    AH.LegacyAttached = true
    return true
end

-- Scans a whole list on the multi-item Scan page. items: item IDs or
-- Favorites list entries ({ itemID, suffix, name, link }).
MarketSync.OpenLegacyScan = function(items)
    if not AH.AttachLegacy() then return false end
    local panel = AH.LegacyScannerPanel
    if not (panel and panel.AddItem and MarketSync.Scanner.StartMultiScan) then return false end
    if not AH.ShowLegacyPanel("scanner") then return false end
    local keys = {}
    for _, item in ipairs(items or {}) do
        if type(item) == "table" then
            keys[#keys + 1] = { itemID = item.itemID, itemSuffix = item.itemSuffix or item.suffix or 0,
                name = item.name, link = item.link }
        else
            keys[#keys + 1] = item
        end
    end
    local started = MarketSync.Scanner.StartMultiScan(keys)
    if panel.Refresh then panel.Refresh() end
    return started
end

MarketSync.OpenLegacySearch = function(query)
    if not AH.AttachLegacy() then return false end
    -- A whole list goes to the Scan page, where each item gets its own row and
    -- listings; a single name still uses the Search tab.
    if type(query) == "table" and MarketSync.OpenLegacyScan(query) then return true end
    if type(query) == "table" then
        if not AH.ShowLegacyPanel("search") then return false end
        if AH.LegacySearchHost.Content and AH.LegacySearchHost.Content.SetQuery then
            AH.LegacySearchHost.Content:SetQuery(query)
        end
        return MarketSync.Scanner.StartLiveSearch(query)
    end
    if type(query) == "number" and MarketSync.GetItemInfo then query = MarketSync.GetItemInfo(query) end
    if type(query) ~= "string" or query == "" then return false end
    query = query:match("%[(.-)%]") or query
    if AH.LegacySearchHost.Content and AH.LegacySearchHost.Content.SetQuery then
        AH.LegacySearchHost.Content:SetQuery(query)
    end
    if not AH.ShowLegacyPanel("search") then return false end
    return MarketSync.Scanner.StartLiveSearch(query)
end
