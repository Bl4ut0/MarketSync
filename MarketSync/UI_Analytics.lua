-- =============================================================
-- MarketSync - Analytics & Historiography Panel
-- Detailed breakdown of status, trends, and data sources
-- Matches Blizzard Auction House sleek dark metallic slate design
-- =============================================================

MarketSync = MarketSync or {}

local registeredPanels = {}

local function SafeGetItemInfo(idOrLink)
    if not idOrLink then return nil end
    if MarketSync and MarketSync.SafeGetItemInfo then
        return MarketSync.SafeGetItemInfo(idOrLink)
    end
    if C_Item and C_Item.GetItemInfo then
        local res = { pcall(C_Item.GetItemInfo, idOrLink) }
        if res[1] and res[2] then return select(2, unpack(res)) end
    end
    if GetItemInfo then
        local res = { pcall(GetItemInfo, idOrLink) }
        if res[1] and res[2] then return select(2, unpack(res)) end
    end
    return nil
end

local function FormatMoneyPlain(copper)
    if not copper or copper == 0 then return "0c" end
    local rounded = math.floor((tonumber(copper) or 0) + 0.5)
    local g = math.floor(rounded / 10000)
    local s = math.floor((rounded % 10000) / 100)
    local c = rounded % 100
    if g > 0 then return g .. "g" .. (s > 0 and (" " .. s .. "s") or "") end
    if s > 0 then return s .. "s" .. (c > 0 and (" " .. c .. "c") or "") end
    return c .. "c"
end

local function FormatMoney(copper)
    if not copper or copper == 0 then return "|cff888888N/A|r" end
    local rounded = math.floor((tonumber(copper) or 0) + 0.5)
    local g = math.floor(rounded / 10000)
    local s = math.floor((rounded % 10000) / 100)
    local c = rounded % 100
    local str = ""
    if g > 0 then str = str .. "|cffffd700" .. g .. "|r|cffffd700g|r " end
    if s > 0 or g > 0 then str = str .. "|cffc0c0c0" .. s .. "|r|cffc0c0c0s|r " end
    str = str .. "|cffeda55f" .. c .. "|r|cffeda55fc|r"
    return str
end

local function ScanDayToDate(scanDay)
    if MarketSync and MarketSync.ScanDayToDate then
        return MarketSync.ScanDayToDate(scanDay)
    end
    local day = tonumber(scanDay) or 0
    if day > 10000 then
        return date("%b %d", day * 86400)
    end
    local scan0 = (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0)
        or (MarketSync and MarketSync.SCAN_DAY_0)
        or 1577836800
    local timestamp = scan0 + (day * 86400)
    return date("%b %d", timestamp)
end

local function ResolveItem(input)
    if not input then return nil end
    local itemID = tonumber(input)
    local suffixID
    if not itemID and type(input) == "string" then
        if MarketSync.ParseItemIDFromDBKey then
            itemID, suffixID = MarketSync.ParseItemIDFromDBKey(input)
        end
        if not suffixID and MarketSync.Scanner and MarketSync.Scanner.ToItemKey then
            local nativeKey = MarketSync.Scanner.ToItemKey(input)
            if nativeKey then
                itemID = nativeKey.itemID or itemID
                suffixID = tonumber(nativeKey.itemSuffix) or suffixID
            end
        end
        local linkID = input:match("item:(%d+)")
        if not itemID and linkID then
            itemID = tonumber(linkID)
        end
    end

    local name, link, quality, icon
    if itemID then
        local lookup = suffixID and string.format("item:%d:0:0:0:0:0:%d:0", itemID, suffixID) or itemID
        name, link, quality, _, _, _, _, _, _, icon = SafeGetItemInfo(lookup)
        if not name and MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[itemID] then
            local c = MarketSyncDB.ItemInfoCache[itemID]
            name = c.n
            icon = c.ic
            quality = c.r
            link = suffixID and string.format("item:%d:0:0:0:0:0:%d:0", itemID, suffixID) or ("item:" .. itemID)
        end
    else
        name = input
        if MarketSyncDB and MarketSyncDB.ItemInfoCache then
            local lowerInput = input:lower()
            for id, c in pairs(MarketSyncDB.ItemInfoCache) do
                if c.n and c.n:lower() == lowerInput then
                    itemID = id
                    name = c.n
                    icon = c.ic
                    quality = c.r
                    link = "item:" .. id
                    break
                end
            end
        end
        if not itemID then
            local n, l, q, _, _, _, _, _, _, ic = SafeGetItemInfo(input)
            if n then
                name = n
                link = l
                quality = q
                icon = ic
                local foundID = l and l:match("item:(%d+)")
                if foundID then itemID = tonumber(foundID) end
            end
        end
    end

    if not itemID and not name then return nil end
    local dbKey = itemID and ((suffixID and suffixID ~= 0) and string.format("p:%d:%d", itemID, suffixID)
        or (type(input) == "string" and input:match("^p:%d+:%-?%d+$") and input)
        or tostring(itemID)) or input
    local price = 0
    if itemID and MarketSync.GetAuctionPrice then
        price = MarketSync.GetAuctionPrice(dbKey) or 0
    end

    return {
        dbKey = dbKey,
        itemID = itemID,
        itemLink = link,
        name = name or ("Item #" .. tostring(itemID)),
        icon = icon or 134400,
        quality = quality or 1,
        price = price,
    }
end

-- ================================================================
-- GRAPH RENDERER
-- Dynamic width/height historical price chart
-- ================================================================
local function CreateGraph(parent)
    local graph = CreateFrame("Frame", nil, parent)
    graph.lines = {}
    graph.dots = {}
    graph.gridLines = {}
    graph.labels = {}
    graph.plotWidth = 500
    graph.plotHeight = 180

    local bg = graph:CreateTexture(nil, "BACKGROUND", nil, 2)
    bg:SetColorTexture(MarketSync.GetThemeColor("chart", 0.40))
    bg:SetAllPoints()

    graph.lineCursor = 0
    graph.dotCursor = 0
    graph.gridCursor = 0
    graph.labelCursor = 0

    function graph:Clear()
        for _, line in ipairs(self.lines) do line:Hide() end
        for _, dot in ipairs(self.dots) do dot:Hide() end
        for _, gl in ipairs(self.gridLines) do gl:Hide() end
        for _, lbl in ipairs(self.labels) do lbl:Hide() end
        self.lineCursor = 0
        self.dotCursor = 0
        self.gridCursor = 0
        self.labelCursor = 0
    end

    function graph:DrawLine(x1, y1, x2, y2, r, g, b, a, thickness)
        self.lineCursor = self.lineCursor + 1
        local line = self.lines[self.lineCursor]
        if not line then
            line = self:CreateLine(nil, "ARTWORK")
            table.insert(self.lines, line)
        end
        line:SetThickness(thickness or 2)
        line:SetColorTexture(r or 1, g or 1, b or 1, a or 1)
        line:SetStartPoint("BOTTOMLEFT", x1, y1)
        line:SetEndPoint("BOTTOMLEFT", x2, y2)
        line:Show()
    end

    function graph:DrawDot(x, y, r, g, b, size)
        self.dotCursor = self.dotCursor + 1
        local dot = self.dots[self.dotCursor]
        if not dot then
            dot = self:CreateTexture(nil, "OVERLAY")
            table.insert(self.dots, dot)
        end
        local s = size or 5
        dot:SetSize(s, s)
        dot:SetColorTexture(r or 1, g or 1, b or 1, 1)
        dot:ClearAllPoints()
        dot:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        dot:Show()
    end

    function graph:DrawGridLine(y)
        self.gridCursor = self.gridCursor + 1
        local gl = self.gridLines[self.gridCursor]
        if not gl then
            gl = self:CreateTexture(nil, "BACKGROUND", nil, 3)
            table.insert(self.gridLines, gl)
        end
        gl:SetColorTexture(MarketSync.GetThemeColor("grid"))
        gl:SetSize(math.max(10, self.plotWidth - 2), 1)
        gl:ClearAllPoints()
        gl:SetPoint("LEFT", self, "BOTTOMLEFT", 1, y)
        gl:Show()
    end

    function graph:AddLabel(x, y, text, anchor)
        self.labelCursor = self.labelCursor + 1
        local lbl = self.labels[self.labelCursor]
        if not lbl then
            lbl = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightExtraSmall")
            table.insert(self.labels, lbl)
        end
        lbl:ClearAllPoints()
        lbl:SetPoint(anchor or "TOP", self, "BOTTOMLEFT", x, y)
        lbl:SetText(text)
        lbl:Show()
    end

    function graph:Plot(history, pointLimit, emptyMessage)
        self:Clear()
        local curW = self:GetWidth()
        local curH = self:GetHeight()
        if curW and curW > 100 then self.plotWidth = curW end
        if curH and curH > 60 then self.plotHeight = curH end

        if not history or #history == 0 then
            self:AddLabel(self.plotWidth / 2, self.plotHeight / 2, emptyMessage or "|cFF888888Insufficient historical scan data|r", "CENTER")
            return
        end

        local visibleCount = math.min(#history, pointLimit or #history)
        if visibleCount == 1 then
            local d = history[1]
            local pw = self.plotWidth - 55
            local ph = self.plotHeight - 40
            local ox, oy = 50, 25
            local y = oy + (ph / 2)
            self:DrawGridLine(y)
            self:AddLabel(ox - 5, y, FormatMoneyPlain(d.price), "RIGHT")
            local x = ox + (pw / 2)
            self:DrawDot(x, y, 0.3, 1, 0.3, 7)
            local label = ScanDayToDate(d.day) .. (d.timeLabel and ("\n" .. d.timeLabel) or "")
            self:AddLabel(x, oy - 12, label, "TOP")
            return
        end

        local plotData = {}
        local maxPoints = visibleCount
        for i = maxPoints, 1, -1 do
            table.insert(plotData, history[i])
        end

        local minPrice, maxPrice = math.huge, 0
        for _, d in ipairs(plotData) do
            if d.price > maxPrice then maxPrice = d.price end
            if d.price < minPrice then minPrice = d.price end
        end
        if minPrice == maxPrice then maxPrice = maxPrice + 100 end

        local range = maxPrice - minPrice
        local padMin = math.max(0, minPrice - (range * 0.15))
        local padMax = maxPrice + (range * 0.15)
        local fullRange = padMax - padMin

        local pw = self.plotWidth - 55
        local ph = self.plotHeight - 40
        local ox, oy = 50, 25

        -- Y-axis grid & labels (5 tiers)
        for i = 0, 4 do
            local f = i / 4
            local y = oy + (f * ph)
            self:DrawGridLine(y)
            self:AddLabel(ox - 5, y, FormatMoneyPlain(padMin + (f * fullRange)), "RIGHT")
        end

        local spacing = pw / (#plotData - 1)
        local px, py
        for i, d in ipairs(plotData) do
            local x = ox + ((i - 1) * spacing)
            local y = oy + (((d.price - padMin) / fullRange) * ph)
            if px then self:DrawLine(px, py, x, y, 0.2, 0.8, 0.2, 1, 2) end

            if d.isGranular then
                self:DrawDot(x, y, 0.2, 0.7, 1.0, 5)
            else
                self:DrawDot(x, y, 0.3, 1, 0.3, 6)
            end

            if i == 1 or i == #plotData or (i % math.max(1, math.floor(#plotData / 6)) == 0) then
                if d.isGranular and d.timeLabel then
                    self:AddLabel(x, oy - 12, ScanDayToDate(d.day) .. "\n" .. d.timeLabel, "TOP")
                else
                    self:AddLabel(x, oy - 12, ScanDayToDate(d.day), "TOP")
                end
            end
            px, py = x, y
        end
    end

    return graph
end

-- ================================================================
-- ANALYTICS PANEL CONSTRUCTOR
-- ================================================================
function MarketSync.CreateAnalyticsPanel(parent)
    local isEmbedded = (parent ~= MarketSync.MainFrame)
    local compactLegacy = parent.MarketSyncCompactLegacyLayout == true
    local isLegacyMain = not isEmbedded and MarketSync.IsLegacyUITheme and MarketSync.IsLegacyUITheme()
    local LEFT_X = isEmbedded and 6 or (isLegacyMain and 25 or 20)
    local TOP_Y = isEmbedded and -6 or -68
    local BOTTOM_Y = parent.MarketSyncNativeAuctionFooter and 0 or (isEmbedded and 6 or (isLegacyMain and 40 or 35))
    local RIGHT_X = isEmbedded and -6 or (isLegacyMain and -16 or -20)
    local LEFT_W = 240
    local GRAPH_H = isEmbedded and 230 or 155
    local BANNER_H = isEmbedded and 46 or 44

    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints(parent)
    panel.isEmbedded = isEmbedded

    -- Left Inset: Search, Item Drop & List of Recent/Tracked Items (240px)
    local leftInset = MarketSync.CreateModernInset and MarketSync.CreateModernInset(panel, LEFT_X, TOP_Y, LEFT_W, nil, "controls")
    if not leftInset then
        leftInset = CreateFrame("Frame", nil, panel, "BackdropTemplate")
        leftInset:SetPoint("TOPLEFT", panel, "TOPLEFT", LEFT_X, TOP_Y)
        leftInset:SetWidth(LEFT_W)
    end
    leftInset:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", LEFT_X, BOTTOM_Y)
    leftInset:SetWidth(LEFT_W)
    panel.leftInset = leftInset

    -- Right Inset: Detail Banner, Historical Graph & Intraday Metrics
    local rightInset = MarketSync.CreateModernInset and MarketSync.CreateModernInset(panel, nil, nil, nil, nil, "results")
    if not rightInset then
        rightInset = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    end
    rightInset:SetPoint("TOPLEFT", leftInset, "TOPRIGHT", 6, 0)
    rightInset:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", RIGHT_X, BOTTOM_Y)
    panel.rightInset = rightInset

    -- ================================================================
    -- LEFT INSET: ITEM SELECTION & QUICK SEARCH
    -- ================================================================
    -- Mode Switcher: [ Recent Scans ] [ Shopping List selector ]
    local recentBtn = CreateFrame("Button", nil, leftInset, "UIPanelButtonTemplate")
    recentBtn:SetSize(96, 22)
    recentBtn:SetPoint("TOPLEFT", leftInset, "TOPLEFT", 8, -8)
    recentBtn:SetText("Recent Scans")
    recentBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("|cFFFFD100Scanned Items|r")
        GameTooltip:AddLine("View recent auction house scan results.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    recentBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local favBtn = CreateFrame("Button", nil, leftInset, "UIPanelButtonTemplate")
    favBtn:SetSize(96, 22)
    favBtn:SetPoint("TOPRIGHT", leftInset, "TOPRIGHT", -32, -8)
    favBtn:SetText("Favorites  |cFFFFD100v|r")
    favBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("|cFFFFD100Shopping Lists|r")
        GameTooltip:AddLine("Choose a saved list to browse its items.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Keep a narrow, persistent handle when the list is hidden so the chart
    -- can reclaim the rest of the sidebar's width.
    local listsToggle = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    listsToggle:SetSize(22, 22)
    listsToggle:SetPoint("TOPRIGHT", leftInset, "TOPRIGHT", -7, -8)
    listsToggle:SetText("<")
    panel.listsToggle = listsToggle
    panel.sidebarCollapsed = false
    function panel:SetSidebarCollapsed(collapsed)
        self.sidebarCollapsed = not not collapsed
        rightInset:ClearAllPoints()
        if self.sidebarCollapsed then
            leftInset:Hide()
            rightInset:SetPoint("TOPLEFT", self, "TOPLEFT", LEFT_X + 28, TOP_Y)
            listsToggle:ClearAllPoints()
            listsToggle:SetPoint("TOPLEFT", self, "TOPLEFT", LEFT_X + 3, TOP_Y - 8)
            listsToggle:SetText(">")
        else
            leftInset:Show()
            rightInset:SetPoint("TOPLEFT", leftInset, "TOPRIGHT", 6, 0)
            listsToggle:ClearAllPoints()
            listsToggle:SetPoint("TOPRIGHT", leftInset, "TOPRIGHT", -7, -8)
            listsToggle:SetText("<")
        end
        rightInset:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", RIGHT_X, BOTTOM_Y)
        if self.graph and self.currentHistory then
            self:ApplyFilter()
        end
    end
    listsToggle:SetScript("OnClick", function() panel:SetSidebarCollapsed(not panel.sidebarCollapsed) end)
    listsToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(panel.sidebarCollapsed and "Show item lists" or "Hide item lists", 1, 1, 1)
        GameTooltip:AddLine("Expand the chart by hiding Recent Scans and Favorites.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    listsToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if MarketSync.SetAccessibility then
        MarketSync.SetAccessibility(listsToggle, {
            name = function() return panel.sidebarCollapsed and "Show item lists" or "Hide item lists" end,
            context = "Button",
            description = "Toggle Recent Scans and Favorites sidebar",
        })
    end

    -- Quick Search & Drop EditBox
    local searchBox = CreateFrame("EditBox", nil, leftInset, "InputBoxTemplate")
    searchBox:SetPoint("TOPLEFT", leftInset, "TOPLEFT", 12, -36)
    searchBox:SetPoint("TOPRIGHT", leftInset, "TOPRIGHT", -8, -36)
    searchBox:SetHeight(20)
    searchBox:SetAutoFocus(false)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetText("Drop item or enter name/ID...")

    searchBox:SetScript("OnEditFocusGained", function(self)
        if self:GetText() == "Drop item or enter name/ID..." then self:SetText("") end
    end)
    searchBox:SetScript("OnEditFocusLost", function(self)
        if self:GetText() == "" then self:SetText("Drop item or enter name/ID...") end
    end)

    if MarketSync.SetAccessibility then
        MarketSync.SetAccessibility(recentBtn, {
            name = "Recent Items",
            context = "Button",
            description = "Show recently scanned items list",
        })
        MarketSync.SetAccessibility(favBtn, {
            name = "Shopping Lists",
            context = "Button",
            description = "Choose a saved shopping list to show in Analytics",
        })
        MarketSync.SetAccessibility(searchBox, {
            name = "Search Analytics",
            context = "Edit Box",
            description = "Drop item or enter name or ID to view analytics",
        })
    end

    local currentMode = "recent"
    local selectedListName = "Favorites"
    local selectedDBKey = nil
    local itemsList = {}
    local itemRows = {}
    local rowH = 24

    local function ShowAnalyticsItemMenu(anchor, item, listName)
        if not item or not MarketSync.ShowItemContextMenu then return end
        MarketSync.ShowItemContextMenu(anchor, {
            itemID = item.itemID, dbKey = item.dbKey,
            itemName = item.name, itemLink = item.itemLink or item.link,
            icon = item.icon, price = item.price,
            listName = listName, hideAnalytics = true,
        })
    end

    local function HandleItemDrop()
        local infoType, itemID, itemLink = GetCursorInfo()
        if infoType == "item" and (itemID or itemLink) then
            ClearCursor()
            local itemInfo = ResolveItem(itemID or itemLink)
            if itemInfo then
                panel:ShowItem(itemInfo.dbKey, itemInfo.itemLink, itemInfo.name, itemInfo.icon, itemInfo.price)
            end
            return true
        end
        return false
    end

    searchBox:SetScript("OnReceiveDrag", HandleItemDrop)
    searchBox:SetScript("OnMouseUp", function(self)
        if HandleItemDrop() then self:ClearFocus() end
    end)

    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        if text and text ~= "" and text ~= "Drop item or enter name/ID..." then
            local itemInfo = ResolveItem(text)
            if itemInfo then
                panel:ShowItem(itemInfo.dbKey, itemInfo.itemLink, itemInfo.name, itemInfo.icon, itemInfo.price)
                self:SetText("")
                self:ClearFocus()
            end
        end
    end)

    if MarketSync.RegisterLinkAwareEditBox then
        MarketSync.RegisterLinkAwareEditBox(searchBox, {
            onInsertLink = function(box, text)
                local id = text and text:match("item:(%d+)")
                if id then
                    panel:ShowItem(tonumber(id))
                    box:SetText("")
                    box:ClearFocus()
                    return true
                end
                local itemName = text and text:match("%[(.-)%]")
                if itemName and itemName ~= "" then
                    panel:SelectByNameOrQuery(itemName)
                    box:SetText("")
                    box:ClearFocus()
                    return true
                end
                return false
            end
        })
    end

    -- Item List ScrollFrame
    local parentPrefix = (parent and parent.GetName and parent:GetName()) or "MarketSync"
    local scrollName = parentPrefix .. "AnalyticsItemsScroll"
    local itemsScroll = CreateFrame("ScrollFrame", scrollName, leftInset, "UIPanelScrollFrameTemplate")
    itemsScroll:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -2, -6)
    itemsScroll:SetPoint("BOTTOMRIGHT", -14, 6)
    if MarketSync.SkinModernScrollBar then MarketSync.SkinModernScrollBar(itemsScroll) end
    itemsScroll:EnableMouse(true)
    itemsScroll:SetScript("OnReceiveDrag", HandleItemDrop)
    itemsScroll:SetScript("OnMouseUp", function() HandleItemDrop() end)

    local itemsContent = CreateFrame("Frame", nil, itemsScroll)
    itemsContent:SetSize(210, 1)
    itemsScroll:SetScrollChild(itemsContent)
    itemsContent:EnableMouse(true)
    itemsContent:SetScript("OnReceiveDrag", HandleItemDrop)
    itemsContent:SetScript("OnMouseUp", function() HandleItemDrop() end)

    local emptyListText = itemsScroll:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyListText:SetPoint("CENTER", 0, 0)
    emptyListText:SetText("No scanned items recorded.\nRun an AH scan or drop an item above.")

    local function RefreshItemsList()
        itemsList = {}
        if currentMode == "recent" then
            emptyListText:SetText("No scanned items recorded.\nRun an AH scan or drop an item above.")
            recentBtn:SetText("|cffffd700Recent Scans|r")
            favBtn:SetText((selectedListName or "Favorites") .. "  |cff888888v|r")
            recentBtn:Enable()
            favBtn:Enable()
            -- Select the newest per-item observations before resolving item
            -- metadata. A full AH snapshot may contain tens of thousands of
            -- rows; keep only the best 40 while walking the saved database.
            local candidates = {}
            local function Consider(candidate)
                if #candidates < 40 then
                    candidates[#candidates + 1] = candidate
                    return
                end
                local oldest = 1
                for i = 2, #candidates do
                    if candidates[i].observedAt < candidates[oldest].observedAt then oldest = i end
                end
                if candidate.observedAt > candidates[oldest].observedAt then
                    candidates[oldest] = candidate
                end
            end
            if MarketSyncDB and MarketSync.GetRealmDB then
                for dbKey, entry in pairs(MarketSync.GetRealmDB().PersonalData or {}) do
                    if type(entry) == "table" then
                        Consider({
                            dbKey = tostring(dbKey),
                            observedAt = tonumber(entry.observedAt)
                                or ((tonumber(entry.d) or 0) * 86400),
                            price = entry.m,
                        })
                    end
                end
            end
            local recent = (MarketSync.Scanner and MarketSync.Scanner.RecentResults) or {}
            for _, result in ipairs(recent) do
                if result.itemID then
                    Consider({
                        dbKey = tostring(result.dbKey or result.itemID),
                        observedAt = tonumber(result.time) or 0,
                        live = result,
                        price = result.unitPrice,
                    })
                end
            end
            table.sort(candidates, function(a, b)
                if a.observedAt ~= b.observedAt then return a.observedAt > b.observedAt end
                return a.dbKey < b.dbKey
            end)
            local seen = {}
            for _, candidate in ipairs(candidates) do
                local k, r = candidate.dbKey, candidate.live
                if not seen[k] then
                    seen[k] = true
                    local id, suffix
                    if r then
                        id = r.itemID
                    elseif MarketSync.ParseItemIDFromDBKey then
                        id, suffix = MarketSync.ParseItemIDFromDBKey(k)
                    else
                        id = tonumber(k)
                    end
                    if id then
                        local lookup = suffix and string.format("item:%d:0:0:0:0:0:%d:0", id, suffix) or id
                        local name, _, qual, _, _, _, _, _, _, icon = SafeGetItemInfo(lookup)
                        local cached = MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[id]
                        if not name and cached then
                            name, icon, qual = cached.n, cached.ic, cached.r
                        end
                        if suffix and suffix ~= 0 and name and cached and name == cached.n then
                            name = name .. " (Variant " .. tostring(suffix) .. ")"
                        end
                        if not icon and id then
                            if MarketSync.GetItemIcon then
                                icon = MarketSync.GetItemIcon(id)
                            end
                            if not icon and MarketSync.GetItemInfoInstant then
                                icon = select(5, MarketSync.GetItemInfoInstant(id))
                            end
                        end
                        local realName = (name and not name:find("^Item #") and name)
                            or (r and r.name and not r.name:find("^Item #") and r.name)
                            or name
                            or (r and r.name)
                            or ("Item #" .. id)
                        local realIcon = (icon and icon ~= 134400 and icon)
                            or (r and r.icon and r.icon ~= 134400 and r.icon)
                            or icon
                            or (r and r.icon)
                            or 134400
                        local itemPrice = candidate.price or 0
                        if panel.historySource == "neutral" then
                            local rdb = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
                            local nRow = rdb and rdb.NeutralData and (rdb.NeutralData[k] or (id and rdb.NeutralData[tostring(id)]))
                            itemPrice = (type(nRow) == "table" and tonumber(nRow.m)) or 0
                        elseif panel.historySource == "datapack" and MarketSync.GetDataPackRecord then
                            local dpRow = MarketSync.GetDataPackRecord(k or id)
                            itemPrice = (type(dpRow) == "table" and tonumber(dpRow.m)) or 0
                        end
                        table.insert(itemsList, {
                            dbKey = k,
                            itemID = id,
                            name = realName,
                            icon = realIcon,
                            quality = (r and r.quality) or qual or 1,
                            price = itemPrice,
                            sourceText = r and "Live Scan Feed" or "AH Scan Database",
                        })
                    end
                end
            end
        else
            local lists = MarketSync.Favorites and MarketSync.Favorites.GetLists and MarketSync.Favorites.GetLists() or { "Favorites" }
            local listExists = false
            for _, name in ipairs(lists) do
                if name == selectedListName then listExists = true; break end
            end
            if not listExists then selectedListName = "Favorites" end
            recentBtn:SetText("|cff888888Recent Scans|r")
            favBtn:SetText("|cffffd700" .. selectedListName .. "|r  |cffffd700v|r")
            emptyListText:SetText("No items in " .. selectedListName .. ".\nAdd items from the MarketSync sidecar.")
            recentBtn:Enable()
            favBtn:Enable()
            local favs = {}
            if MarketSync.Favorites then
                if MarketSync.Favorites.GetList then
                    favs = MarketSync.Favorites.GetList(selectedListName) or {}
                elseif MarketSyncDB and MarketSyncDB.Favorites then
                    favs = MarketSyncDB.Favorites[selectedListName] or {}
                end
            end
            for _, id in ipairs(favs) do
                local name, link, qual, _, _, _, _, _, _, icon = SafeGetItemInfo(id)
                if not name and MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[id] then
                    name = MarketSyncDB.ItemInfoCache[id].n
                    icon = MarketSyncDB.ItemInfoCache[id].ic
                    qual = MarketSyncDB.ItemInfoCache[id].r
                end
                if not name and C_Item and C_Item.RequestLoadItemDataByID then
                    pcall(C_Item.RequestLoadItemDataByID, id)
                end
                local p = 0
                if panel.historySource == "neutral" then
                    local rdb = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
                    local nRow = rdb and rdb.NeutralData and rdb.NeutralData[tostring(id)]
                    p = (type(nRow) == "table" and tonumber(nRow.m)) or 0
                elseif panel.historySource == "datapack" and MarketSync.GetDataPackRecord then
                    local dpRow = MarketSync.GetDataPackRecord(tostring(id))
                    p = (type(dpRow) == "table" and tonumber(dpRow.m)) or 0
                else
                    p = MarketSync.GetAuctionPrice and MarketSync.GetAuctionPrice(id) or 0
                end
                table.insert(itemsList, {
                    itemID = id,
                    name = name or ("Item #" .. id),
                    icon = icon or 134400,
                    quality = qual or 1,
                    price = p,
                    sourceText = selectedListName,
                })
            end
        end

        if #itemsList == 0 then
            emptyListText:Show()
        else
            emptyListText:Hide()
        end

        for i = 1, math.max(#itemsList, #itemRows) do
            local item = itemsList[i]
            local row = itemRows[i]
            if item then
                if not row then
                    row = CreateFrame("Button", nil, itemsContent, "BackdropTemplate")
                    row:SetHeight(rowH)
                    row:SetBackdrop({
                        bgFile = "Interface\\Buttons\\WHITE8X8",
                        edgeFile = "Interface\\Buttons\\WHITE8X8",
                        edgeSize = 1,
                        insets = { left = 0, right = 0, top = 0, bottom = 0 }
                    })
                    row:SetBackdropBorderColor(0, 0, 0, 0)

                    local rIcon = row:CreateTexture(nil, "ARTWORK")
                    rIcon:SetSize(18, 18)
                    rIcon:SetPoint("LEFT", 3, 0)
                    rIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    row.icon = rIcon

                    local rPrice = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightExtraSmall")
                    rPrice:SetPoint("RIGHT", -4, 0)
                    rPrice:SetJustifyH("RIGHT")
                    row.price = rPrice

                    local rName = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                    rName:SetPoint("LEFT", rIcon, "RIGHT", 4, 0)
                    rName:SetPoint("RIGHT", rPrice, "LEFT", -4, 0)
                    rName:SetJustifyH("LEFT")
                    rName:SetWordWrap(false)
                    row.name = rName

                    itemRows[i] = row
                end

                row:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
                row:SetPoint("TOPRIGHT", 0, -(i - 1) * rowH)

                local itemDBKey = tostring(item.dbKey or item.itemID)
                local isSelected = (selectedDBKey and selectedDBKey == itemDBKey)
                if isSelected then
                    row:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    row:SetBackdropBorderColor(1.0, 0.82, 0.0, 0.95)
                elseif i % 2 == 0 then
                    row:SetBackdropColor(MarketSync.GetThemeColor("rowEven"))
                    row:SetBackdropBorderColor(0, 0, 0, 0)
                else
                    row:SetBackdropColor(MarketSync.GetThemeColor("rowOdd"))
                    row:SetBackdropBorderColor(0, 0, 0, 0)
                end

                row.icon:SetTexture(item.icon)
                row.name:SetText(MarketSync.FormatColoredItemName and MarketSync.FormatColoredItemName(item.name, item.quality) or item.name)
                row.price:SetText(FormatMoneyPlain(item.price))

                row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                row:SetScript("OnClick", function(self, button)
                    if button == "RightButton" then
                        ShowAnalyticsItemMenu(self, item, currentMode == "favorites" and selectedListName or nil)
                        return
                    end
                    selectedDBKey = itemDBKey
                    panel:ShowItem(selectedDBKey, nil, item.name, item.icon, item.price)
                    RefreshItemsList()
                end)

                row:SetScript("OnEnter", function(self)
                    if not isSelected then
                        self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    end
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    local link = select(2, SafeGetItemInfo(item.itemID))
                    if link and GameTooltip.SetHyperlink then
                        pcall(GameTooltip.SetHyperlink, GameTooltip, link)
                    else
                        GameTooltip:SetText(item.name, 1, 1, 1)
                    end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("|cFF00FF00Click|r: View price analytics & trends", 0.8, 0.8, 0.8)
                    GameTooltip:AddLine("|cFF00FF00Right-click|r: Item actions, lists & alerts", 0.8, 0.8, 0.8)
                    GameTooltip:Show()
                end)

                row:SetScript("OnLeave", function(self)
                    if isSelected then
                        self:SetBackdropColor(MarketSync.GetThemeColor("hover"))
                    elseif i % 2 == 0 then
                        self:SetBackdropColor(MarketSync.GetThemeColor("rowEven"))
                    else
                        self:SetBackdropColor(MarketSync.GetThemeColor("rowOdd"))
                    end
                    GameTooltip:Hide()
                end)

                if MarketSync.SetAccessibility then
                    MarketSync.SetAccessibility(row, {
                        name = function() return item.name or "Item" end,
                        context = "Button",
                        description = function()
                            local pSpoken = (item.price and item.price > 0) and (MarketSync.FormatNarrationMoney and MarketSync.FormatNarrationMoney(item.price) or (item.price .. " copper")) or "No price data"
                            return string.format("%s, Latest price: %s. Click to view price analytics and trends.", item.name or "", pSpoken)
                        end,
                        getIndexInfo = function() return { index = i, total = #itemsList } end,
                    })
                end

                row:Show()
            elseif row then
                row:Hide()
            end
        end

        itemsContent:SetHeight(math.max(1, #itemsList * rowH))
    end

    if MarketSync.Favorites and MarketSync.Favorites.RegisterCallback then
        MarketSync.Favorites.RegisterCallback(function()
            if panel:IsShown() then RefreshItemsList() end
        end)
    end

    if MarketSync.Scanner and MarketSync.Scanner.RegisterCallback then
        MarketSync.Scanner.RegisterCallback(function()
            if panel:IsShown() then RefreshItemsList() end
        end)
    end

    if MarketSync.ObservationAPI and MarketSync.ObservationAPI.v1 and MarketSync.ObservationAPI.v1.Register then
        MarketSync.ObservationAPI.v1.Register(function(event)
            if event and (event.type == "DATA" or event.type == "FINISH") then
                if panel:IsShown() then RefreshItemsList() end
            end
        end)
    end

    local itemInfoListener = CreateFrame("Frame", nil, panel)
    if itemInfoListener.RegisterEvent then
        itemInfoListener:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        local infoTimer = nil
        itemInfoListener:SetScript("OnEvent", function(self, event, itemID)
            if not panel:IsShown() then return end
            if infoTimer then return end
            infoTimer = C_Timer.NewTimer(0.25, function()
                infoTimer = nil
                if panel:IsShown() then RefreshItemsList() end
            end)
        end)
    end

    recentBtn:SetScript("OnClick", function()
        currentMode = "recent"
        RefreshItemsList()
    end)

    local listDropdown = CreateFrame("Frame", "MarketSyncAnalyticsListDropdown", leftInset, "UIDropDownMenuTemplate")
    listDropdown:Hide()
    UIDropDownMenu_Initialize(listDropdown, function(_, level)
        local lists = MarketSync.Favorites and MarketSync.Favorites.GetLists and MarketSync.Favorites.GetLists() or { "Favorites" }
        for _, name in ipairs(lists) do
            local listName = name
            local option = UIDropDownMenu_CreateInfo()
            option.text = listName
            option.checked = (currentMode == "favorites" and selectedListName == listName)
            option.func = function()
                selectedListName = listName
                currentMode = "favorites"
                RefreshItemsList()
            end
            UIDropDownMenu_AddButton(option, level)
        end
    end)

    favBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    favBtn:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            ToggleDropDownMenu(1, nil, listDropdown, favBtn, 0, 0)
        else
            if currentMode ~= "favorites" then
                currentMode = "favorites"
                RefreshItemsList()
            else
                ToggleDropDownMenu(1, nil, listDropdown, favBtn, 0, 0)
            end
        end
    end)

    -- ================================================================
    -- RIGHT INSET: DETAIL BANNER, GRAPH & METRICS
    -- ================================================================
    -- 1. Top Detail Banner (Icon, Name, Subtitle, Search in AH button)
    local banner = CreateFrame("Frame", nil, rightInset)
    banner:SetPoint("TOPLEFT", 10, isEmbedded and -8 or -6)
    banner:SetPoint("TOPRIGHT", -10, isEmbedded and -8 or -6)
    banner:SetHeight(BANNER_H)
    panel.banner = banner
    banner:EnableMouse(true)
    banner:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            ShowAnalyticsItemMenu(self, panel.currentItem, currentMode == "favorites" and selectedListName or nil)
        end
    end)

    local icon = banner:CreateTexture(nil, "ARTWORK")
    icon:SetSize(isEmbedded and 40 or 36, isEmbedded and 40 or 36)
    icon:SetPoint("LEFT", 2, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    panel.icon = icon

    local iconBorder = banner:CreateTexture(nil, "OVERLAY")
    iconBorder:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    iconBorder:SetSize(isEmbedded and 68 or 62, isEmbedded and 68 or 62)
    iconBorder:SetPoint("CENTER", icon, "CENTER", 0, 0)

    local bannerRightInset = isEmbedded and -212 or -334
    local itemName = banner:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    itemName:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    -- Outside the Auction House the source dropdown shares the banner row with
    -- Favorite and Search in AH, so the name stops further left there.
    itemName:SetPoint("RIGHT", banner, "RIGHT", bannerRightInset, 0)
    itemName:SetJustifyH("LEFT")
    if itemName.SetWordWrap then itemName:SetWordWrap(false) end
    if itemName.SetMaxLines then itemName:SetMaxLines(1) end
    panel.name = itemName

    local itemSub = banner:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    itemSub:SetPoint("TOPLEFT", itemName, "BOTTOMLEFT", 0, -4)
    itemSub:SetPoint("RIGHT", banner, "RIGHT", bannerRightInset, 0)
    itemSub:SetJustifyH("LEFT")
    if itemSub.SetWordWrap then itemSub:SetWordWrap(false) end
    if itemSub.SetMaxLines then itemSub:SetMaxLines(1) end
    itemSub:SetText("Price Analytics & Historiography")
    panel.subtitle = itemSub

    -- Hover target over the icon, condensed title, and subtitle to reveal the
    -- full item name/tooltip without wrapping onto the chart header below.
    local titleHitbox = CreateFrame("Frame", nil, banner)
    titleHitbox:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, 0)
    titleHitbox:SetPoint("BOTTOMRIGHT", banner, "BOTTOMRIGHT", bannerRightInset, 0)
    titleHitbox:EnableMouse(true)
    titleHitbox:SetScript("OnEnter", function(self)
        local item = panel.currentItem
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local shownLink = false
        if item.link and GameTooltip.SetHyperlink then
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, item.link)
            if ok then shownLink = true end
        end
        if not shownLink then
            local colored = MarketSync.FormatColoredItemName
                and MarketSync.FormatColoredItemName(item.name or "Unknown Item", item.quality or 1)
                or (item.name or "Unknown Item")
            GameTooltip:SetText(colored, 1, 1, 1)
            if panel.fullSubtitle and panel.fullSubtitle ~= "" then
                GameTooltip:AddLine(panel.fullSubtitle, 0.85, 0.85, 0.85, true)
            end
        end
        GameTooltip:Show()
    end)
    titleHitbox:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    titleHitbox:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then
            ShowAnalyticsItemMenu(self, panel.currentItem, currentMode == "favorites" and selectedListName or nil)
        end
    end)
    panel.titleHitbox = titleHitbox

    local searchAHBtn = CreateFrame("Button", nil, banner, "UIPanelButtonTemplate")
    searchAHBtn:SetSize(100, 22)
    if isEmbedded then
        -- In the Auction House the history-source buttons sit just below the
        -- banner's top-right corner, so these ride at the top of the banner.
        searchAHBtn:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -2, 5)
    else
        searchAHBtn:SetPoint("RIGHT", -2, 0)
    end
    searchAHBtn:SetText("Search in AH")
    searchAHBtn:SetScript("OnClick", function()
        if panel.currentItem and MarketSync.SearchInAuctionHouse then
            local success = MarketSync.SearchInAuctionHouse(
                panel.currentItem.name or panel.currentItem.link or panel.currentItem.itemID)
            if not success and not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
                print("|cFFFFD100[MarketSync]|r Please visit an Auctioneer to search in the Auction House.")
            end
        end
    end)
    searchAHBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Search in Auction House", 1, 1, 1)
        GameTooltip:AddLine("Switches to the native AH Buy tab and queries this item directly.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    searchAHBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local favBannerBtn = CreateFrame("Button", nil, banner, "UIPanelButtonTemplate")
    favBannerBtn:SetSize(96, 22)
    favBannerBtn:SetPoint("RIGHT", searchAHBtn, "LEFT", -4, 0)
    favBannerBtn:SetText("+ Favorite")
    panel.favBannerBtn = favBannerBtn

    local function UpdateFavBannerBtn()
        if not panel.currentItem or not panel.currentItem.itemID then
            favBannerBtn:Disable()
            favBannerBtn:SetText("+ Favorite")
            return
        end
        favBannerBtn:Enable()
        local isFav = MarketSync.Favorites and MarketSync.Favorites.IsItemInList and MarketSync.Favorites.IsItemInList("Favorites", panel.currentItem.itemID)
        if isFav then
            favBannerBtn:SetText("|cFFFFD100★ Favorited|r")
        else
            favBannerBtn:SetText("+ Favorite")
        end
    end
    panel.UpdateFavBannerBtn = UpdateFavBannerBtn

    favBannerBtn:SetScript("OnClick", function()
        if panel.currentItem and panel.currentItem.itemID and MarketSync.Favorites and MarketSync.Favorites.ToggleItemInList then
            MarketSync.Favorites.ToggleItemInList("Favorites", panel.currentItem.itemID)
            UpdateFavBannerBtn()
            if currentMode == "favorites" then
                RefreshItemsList()
            end
        end
    end)
    favBannerBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Toggle Favorite", 1, 1, 1)
        GameTooltip:AddLine("Add or remove this item from your Favorites list.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    favBannerBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    if MarketSync.SetAccessibility then
        MarketSync.SetAccessibility(searchAHBtn, {
            name = "Search in Auction House",
            context = "Button",
            description = function()
                local n = panel.currentItem and panel.currentItem.name or "current item"
                return "Query " .. n .. " in Auction House Buy tab"
            end,
            tooltipTitle = "Search in Auction House",
            tooltipText = "Switches to the native AH Buy tab and queries this item directly.",
        })
        MarketSync.SetAccessibility(favBannerBtn, {
            name = "Toggle Favorite",
            context = "Button",
            description = function()
                local n = panel.currentItem and panel.currentItem.name or "current item"
                return "Toggle " .. n .. " in Favorites list"
            end,
            tooltipTitle = "Toggle Favorite",
            tooltipText = "Add or remove this item from your Favorites list.",
        })
    end

    -- Horizontal separator line between banner and graph
    local sep1 = rightInset:CreateTexture(nil, "ARTWORK")
    sep1:SetHeight(1)
    sep1:SetPoint("TOPLEFT", rightInset, "TOPLEFT", 10, isEmbedded and -56 or -52)
    sep1:SetPoint("TOPRIGHT", rightInset, "TOPRIGHT", -10, isEmbedded and -56 or -52)
    sep1:SetColorTexture(MarketSync.GetThemeColor("headerBorder"))

    -- History source: one dropdown showing the current source, with the choices
    -- in its menu. It is a child of the banner: the banner takes mouse clicks
    -- (right-click menu), and the old buttons sat under it, so clicks never
    -- reached them.
    local SOURCE_CHOICES = {
        { key = "local", label = "Local + Sync", tip = "Your scans and guild sync data." },
        { key = "datapack", label = "Data Pack", onDemand = true,
          tip = "Your market's Data Pack history. It loads on demand: choosing it asks first, then loads it into memory until you /reload." },
        { key = "neutral", label = "Neutral AH", tip = "Neutral Auction House prices." },
    }
    local function SourceLabel(key)
        for _, choice in ipairs(SOURCE_CHOICES) do
            if choice.key == key then return choice.label end
        end
        return SOURCE_CHOICES[1].label
    end
    local sourceDropdown
    panel.historySource = (MarketSyncDB and MarketSyncDB.AnalyticsSource) or "local"
    local function SetHistorySource(source)
        panel.historySource = source
        if MarketSyncDB then MarketSyncDB.AnalyticsSource = source end
        if sourceDropdown then sourceDropdown:SetLabel(SourceLabel(source)) end
        if RefreshItemsList then RefreshItemsList() end
        if panel.currentKey and panel.ShowItem then
            panel:ShowItem(panel.currentKey, panel.currentLink, panel.currentName, panel.currentIcon, panel.currentPrice)
        end
    end
    local function ChooseSource(key)
        -- The Data Pack is big: confirm before it goes into memory, and only
        -- switch once it has actually loaded.
        if key == "datapack" and not (MarketSync.IsDataPackLoaded and MarketSync.IsDataPackLoaded()) then
            MarketSync.ConfirmDataPackLoad(function()
                if MarketSync.LoadDataPackNow and MarketSync.LoadDataPackNow() then
                    SetHistorySource("datapack")
                    print("|cffffd700[MarketSync]|r Data Pack loaded. When you are finished with it, type /reload to release its memory for best performance.")
                end
            end)
            return
        end
        SetHistorySource(key)
    end
    panel.ChooseHistorySource = ChooseSource
    if MarketSync.CreateDropdownButton then
        sourceDropdown = MarketSync.CreateDropdownButton(banner,
            "MarketSyncAnalyticsSourceMenu" .. (isEmbedded and "AH" or "Main"), 120, 22, function(_, level)
                for _, choice in ipairs(SOURCE_CHOICES) do
                    local info = UIDropDownMenu_CreateInfo()
                    -- On-demand sources say so until loaded, so the click is not a surprise.
                    local label = choice.label
                    if choice.onDemand then
                        local loaded = MarketSync.IsDataPackLoaded and MarketSync.IsDataPackLoaded()
                        label = label .. (loaded and " |cff88ff88(loaded)|r" or " |cffaaaaaa(on demand)|r")
                    end
                    info.text, info.value = label, choice.key
                    info.checked = panel.historySource == choice.key
                    info.tooltipTitle, info.tooltipText, info.tooltipOnButton = choice.label, choice.tip, true
                    info.func = function()
                        if CloseDropDownMenus then CloseDropDownMenus() end
                        ChooseSource(choice.key)
                    end
                    UIDropDownMenu_AddButton(info, level)
                end
            end)
    else
        -- Without the shared dropdown helper (minimal test harnesses), show the source on a plain button.
        sourceDropdown = CreateFrame("Button", nil, banner, "UIPanelButtonTemplate")
        sourceDropdown:SetSize(120, 22)
        function sourceDropdown:SetLabel(text) self:SetText(tostring(text or "")) end
    end
    if isEmbedded then
        -- Under Search in AH at the top of the banner, above the graph.
        sourceDropdown:SetPoint("TOPRIGHT", searchAHBtn, "BOTTOMRIGHT", 0, -2)
    else
        sourceDropdown:SetPoint("RIGHT", favBannerBtn, "LEFT", -4, 0)
    end
    sourceDropdown:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("History Source", 1, 1, 1)
        GameTooltip:AddLine("Choose which price history the graph shows.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    sourceDropdown:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.sourceDropdown = sourceDropdown
    SetHistorySource(panel.historySource)
    panel.sep1 = sep1

    -- 2. Historical Trend Section (Unified inside rightInset, no double-borders)
    local graphCard = CreateFrame("Frame", nil, rightInset)
    graphCard:SetPoint("TOPLEFT", rightInset, "TOPLEFT", 0, isEmbedded and -58 or -54)
    graphCard:SetPoint("TOPRIGHT", rightInset, "TOPRIGHT", 0, isEmbedded and -58 or -54)
    graphCard:SetHeight(GRAPH_H)
    panel.graphCard = graphCard

    local graphHeader = graphCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    graphHeader:SetPoint("TOPLEFT", 14, -8)
    graphHeader:SetText("|cFFFFD100Historical Price Trend|r")

    local graphLegend = graphCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightExtraSmall")
    graphLegend:SetPoint("TOPLEFT", 14, -25)
    graphLegend:SetText("|cFF33FF33- Daily Price|r    |TInterface\\Buttons\\WHITE8X8:7:7:0:0:8:8:0:8:0:8:51:178:255|t |cFF33B2FFGranular 30-Min Snapshot|r")

    -- Filter bar: choose which observations the chart shows.
    --   Events: newest N observations (false = all)
    --   Date:   observations between two UTC dates
    --   Week:   one Monday-to-Sunday week at a time
    --   Time:   one UTC half-hour on every day
    local EVENT_LIMITS = { 12, 24, 48, 96, false }
    local filterModes = {
        { key = "events", label = "Events", tip = "Show the newest observations" },
        { key = "date", label = "Date", tip = "Show observations between two dates (UTC)" },
        { key = "week", label = "Week", tip = "Show one Monday-to-Sunday week at a time" },
        { key = "time", label = "Time", tip = "Show one UTC time of day on every day" },
    }
    local modeButtons, eventButtons, filterGroups = {}, {}, {}
    local weekLabel, timeBox, fromBox, toBox
    panel.filter = { mode = "events", count = 48 }
    panel.currentView = {}

    local function TodayUnixDay()
        return MarketSync.UnixDayOfScanDay(MarketSync.GetCurrentScanDay and MarketSync.GetCurrentScanDay() or 0) or 0
    end
    -- Noon UTC keeps the calendar date correct for every local time zone.
    local function UnixDayText(unixDay)
        return date("%Y-%m-%d", unixDay * 86400 + 43200)
    end

    function panel:ApplyFilter()
        local history = self.currentHistory or {}
        local view = MarketSync.FilterAnalyticsHistory(history, self.filter)
        self.currentView = view
        local message = (#history == 0) and "Insufficient historical scan data" or "No observations match this filter"
        self.graph:Plot(view, nil, "|cFF888888" .. message .. "|r")
        self:UpdateVisibleRange()
        self:RefreshFilterControls()
    end

    function panel:SetGraphZoom(limit)
        self.filter.mode = "events"
        self.filter.count = limit or nil
        self:ApplyFilter()
    end

    function panel:SetFilterMode(key)
        local f = self.filter
        f.mode = key
        if key == "week" and not f.weekIndex then
            local weeks = MarketSync.ListAnalyticsWeeks(self.currentHistory or {})
            f.weekIndex = weeks[#weeks]
        elseif key == "time" and not f.bucketOffset then
            f.bucketOffset = (MarketSync.GetCurrentBucket and MarketSync.GetCurrentBucket() or 0) % 48
        end
        self:ApplyFilter()
    end

    function panel:SetDateRange(fromDay, toDay)
        self.filter.mode = "date"
        self.filter.fromDay = fromDay
        self.filter.toDay = toDay
        self:ApplyFilter()
    end

    function panel:StepWeek(delta)
        local weeks = MarketSync.ListAnalyticsWeeks(self.currentHistory or {})
        if #weeks == 0 then return end
        local pos = #weeks
        for i, w in ipairs(weeks) do
            if w == self.filter.weekIndex then pos = i end
        end
        self.filter.weekIndex = weeks[math.max(1, math.min(#weeks, pos + delta))]
        self:ApplyFilter()
    end

    function panel:StepTime(delta)
        self.filter.bucketOffset = ((self.filter.bucketOffset or 0) + delta) % 48
        self:ApplyFilter()
    end

    function panel:RefreshFilterControls()
        local f = self.filter
        for _, button in ipairs(modeButtons) do
            local active = button.filterKey == f.mode
            button:SetText(active and ("|cffffd700" .. button.filterLabel .. "|r") or button.filterLabel)
        end
        for key, group in pairs(filterGroups) do
            if key == f.mode then group:Show() else group:Hide() end
        end
        for _, button in ipairs(eventButtons) do
            local active = f.mode == "events" and button.limit == (f.count or false)
            button:SetText(active and ("|cffffd700" .. button.zoomLabel .. "|r") or button.zoomLabel)
        end
        if weekLabel then
            weekLabel:SetText(f.weekIndex and ("Week of " .. UnixDayText(MarketSync.AnalyticsWeekStartDay(f.weekIndex))) or "No weeks with data")
        end
        if timeBox then
            local bucket = f.bucketOffset or 0
            timeBox:SetText(string.format("%d:%s", math.floor(bucket / 2), (bucket % 2 == 0) and "00" or "30"))
        end
        if fromBox then fromBox:SetText(f.fromDay and UnixDayText(f.fromDay) or "") end
        if toBox then toBox:SetText(f.toDay and UnixDayText(f.toDay) or "") end
    end
    local function CreateFilterButton(parent, x, y, width, text, onClick, tip)
        local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        if tip then
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:SetText(tip, 1, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        return b
    end

    local function CreateFilterBox(parent, x, width)
        local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        box:SetSize(width, 20)
        box:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
        box:SetAutoFocus(false)
        box:SetScript("OnEscapePressed", function(self) self:ClearFocus(); panel:RefreshFilterControls() end)
        return box
    end

    -- Mode buttons sit on a row under the legend. The active mode's controls sit
    -- above them, right-aligned in the header space beside the chart title.
    local FILTER_ROW_Y = -44
    local GROUP_ROW_Y = -10
    for i, mode in ipairs(filterModes) do
        local b = CreateFilterButton(graphCard, 14 + (i - 1) * 62, FILTER_ROW_Y, 58, mode.label,
            function() panel:SetFilterMode(mode.key) end, mode.tip)
        b.filterKey = mode.key
        b.filterLabel = mode.label
        modeButtons[i] = b
    end

    local function CreateFilterGroup(key, width)
        local g = CreateFrame("Frame", nil, graphCard)
        g:SetPoint("TOPRIGHT", graphCard, "TOPRIGHT", -12, GROUP_ROW_Y)
        g:SetSize(width, 22)
        g:Hide()
        filterGroups[key] = g
        return g
    end

    -- Events
    local eventGroup = CreateFilterGroup("events", #EVENT_LIMITS * 46 - 4)
    for i, limit in ipairs(EVENT_LIMITS) do
        local label = limit and tostring(limit) or "All"
        local b = CreateFilterButton(eventGroup, (i - 1) * 46, 0, 42, label,
            function() panel:SetGraphZoom(limit) end,
            limit and ("Show the newest " .. limit .. " observations") or "Show every observation")
        b.limit = limit or false
        b.zoomLabel = label
        eventButtons[i] = b
    end

    -- Date
    local dateGroup = CreateFilterGroup("date", 324)
    CreateFilterButton(dateGroup, 0, 0, 34, "7d", function()
        local t = TodayUnixDay()
        panel:SetDateRange(t - 6, t)
    end, "Last 7 days")
    CreateFilterButton(dateGroup, 38, 0, 34, "30d", function()
        local t = TodayUnixDay()
        panel:SetDateRange(t - 29, t)
    end, "Last 30 days")
    local fromLabel = dateGroup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fromLabel:SetPoint("TOPLEFT", dateGroup, "TOPLEFT", 78, -4)
    fromLabel:SetText("From")
    fromBox = CreateFilterBox(dateGroup, 108, 76)
    local toLabel = dateGroup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toLabel:SetPoint("TOPLEFT", dateGroup, "TOPLEFT", 190, -4)
    toLabel:SetText("To")
    toBox = CreateFilterBox(dateGroup, 210, 76)
    -- A blank box means open-ended; an unreadable date is discarded and the old value comes back.
    local function ReadDateBox(box)
        local text = box:GetText()
        if text == "" then return nil, true end
        local day = MarketSync.ParseAnalyticsDate(text)
        return day, day ~= nil
    end
    fromBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local day, valid = ReadDateBox(self)
        if not valid then panel:RefreshFilterControls(); return end
        panel:SetDateRange(day, panel.filter.toDay)
    end)
    toBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local day, valid = ReadDateBox(self)
        if not valid then panel:RefreshFilterControls(); return end
        panel:SetDateRange(panel.filter.fromDay, day)
    end)
    CreateFilterButton(dateGroup, 290, 0, 34, "All", function() panel:SetDateRange(nil, nil) end, "Clear the date range")

    -- Week
    local weekGroup = CreateFilterGroup("week", 284)
    CreateFilterButton(weekGroup, 0, 0, 24, "<", function() panel:StepWeek(-1) end, "Previous week with data")
    weekLabel = weekGroup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    weekLabel:SetPoint("TOP", weekGroup, "TOPLEFT", 130, -5)
    CreateFilterButton(weekGroup, 260, 0, 24, ">", function() panel:StepWeek(1) end, "Next week with data")

    -- Time of day
    local timeGroup = CreateFilterGroup("time", 236)
    CreateFilterButton(timeGroup, 0, 0, 24, "<", function() panel:StepTime(-1) end, "Previous half-hour")
    timeBox = CreateFilterBox(timeGroup, 30, 60)
    timeBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local bucket = MarketSync.ParseAnalyticsTime(self:GetText())
        if not bucket then panel:RefreshFilterControls(); return end
        panel.filter.bucketOffset = bucket
        panel:ApplyFilter()
    end)
    CreateFilterButton(timeGroup, 96, 0, 24, ">", function() panel:StepTime(1) end, "Next half-hour")
    local timeNote = timeGroup:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    timeNote:SetPoint("TOPLEFT", timeGroup, "TOPLEFT", 128, -4)
    timeNote:SetText("UTC  (type HH:MM)")

    local graph = CreateGraph(graphCard)
    graph:SetPoint("TOPLEFT", 10, -70)
    graph:SetPoint("BOTTOMRIGHT", -10, 8)
    panel.graph = graph
    -- Mouse wheel steps the event count while the Events filter is active.
    graph:EnableMouseWheel(true)
    graph:SetScript("OnMouseWheel", function(_, delta)
        if panel.filter.mode ~= "events" then return end
        local currentIndex = #EVENT_LIMITS
        for i, limit in ipairs(EVENT_LIMITS) do
            if limit == (panel.filter.count or false) then currentIndex = i; break end
        end
        local nextIndex = math.max(1, math.min(#EVENT_LIMITS, currentIndex - (delta > 0 and 1 or -1)))
        panel:SetGraphZoom(EVENT_LIMITS[nextIndex])
    end)
    graph:SetScript("OnSizeChanged", function()
        if panel.currentHistory then panel:ApplyFilter() end
    end)
    panel:RefreshFilterControls()

    -- Horizontal separator line between graph and metrics
    local sep2 = rightInset:CreateTexture(nil, "ARTWORK")
    sep2:SetHeight(1)
    sep2:SetPoint("TOPLEFT", graphCard, "BOTTOMLEFT", 10, 0)
    sep2:SetPoint("TOPRIGHT", graphCard, "BOTTOMRIGHT", -10, 0)
    sep2:SetColorTexture(MarketSync.GetThemeColor("headerBorder"))
    panel.sep2 = sep2

    -- 3. Metrics & Insights Section (Unified inside rightInset, no double-borders)
    local metricsCard = CreateFrame("Frame", nil, rightInset)
    metricsCard:SetPoint("TOPLEFT", sep2, "BOTTOMLEFT", 0, -2)
    metricsCard:SetPoint("BOTTOMRIGHT", rightInset, "BOTTOMRIGHT", 0, 0)
    panel.metricsCard = metricsCard

    -- Left Column: Market Value & Freshness
    local leftMetricsTitle = metricsCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    leftMetricsTitle:SetPoint("TOPLEFT", 14, -8)
    leftMetricsTitle:SetText("|cFFFFD100Market Value & Freshness|r")

    local metricRowH = isEmbedded and 18 or 16
    local function CreateMetricRow(parent, anchor, yOff, label)
        local row = CreateFrame("Frame", nil, parent)
        row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOff)
        row:SetPoint("RIGHT", parent, "CENTER", -15, 0)
        row:SetHeight(metricRowH)

        local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lbl:SetPoint("LEFT", 0, 0)
        lbl:SetText(label)

        local val = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        val:SetPoint("LEFT", lbl, "RIGHT", 8, 0)
        val:SetPoint("RIGHT", 0, 0)
        val:SetJustifyH("RIGHT")
        if val.SetWordWrap then val:SetWordWrap(false) end
        row.val = val
        return val
    end

    local rowOff1 = -4
    local rowOff2 = isEmbedded and -24 or -22
    local rowOff3 = isEmbedded and -44 or -40
    local rowOff4 = isEmbedded and -64 or -58

    panel.mPrice = CreateMetricRow(metricsCard, leftMetricsTitle, rowOff1, "Market Value")
    panel.mStatus = CreateMetricRow(metricsCard, leftMetricsTitle, rowOff2, "Data Confidence")
    panel.mAge = CreateMetricRow(metricsCard, leftMetricsTitle, rowOff3, "Last Scanned")
    panel.mSource = CreateMetricRow(metricsCard, leftMetricsTitle, rowOff4, "Sources")

    -- Subtle vertical divider in metrics card
    local vDivider = metricsCard:CreateTexture(nil, "BORDER")
    vDivider:SetWidth(1)
    vDivider:SetPoint("TOP", metricsCard, "TOP", 0, -8)
    vDivider:SetPoint("BOTTOM", metricsCard, "BOTTOM", 0, isEmbedded and 10 or 8)
    vDivider:SetColorTexture(MarketSync.GetThemeColor("headerBorder"))

    -- Right Column: Intraday Analytics (30-Minute Buckets)
    local rightMetricsTitle = metricsCard:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    rightMetricsTitle:SetPoint("TOPLEFT", metricsCard, "TOP", 15, -8)
    rightMetricsTitle:SetText("|cFFFFD100Intraday Analytics (30-min Buckets)|r")

    local function CreateRightMetricRow(parent, anchor, yOff, label)
        local row = CreateFrame("Frame", nil, parent)
        row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOff)
        row:SetPoint("RIGHT", parent, "RIGHT", -14, 0)
        row:SetHeight(metricRowH)

        local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lbl:SetPoint("LEFT", 0, 0)
        lbl:SetText(label)

        local val = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        val:SetPoint("LEFT", lbl, "RIGHT", 8, 0)
        val:SetPoint("RIGHT", 0, 0)
        val:SetJustifyH("RIGHT")
        if val.SetWordWrap then val:SetWordWrap(false) end
        row.val = val
        return val
    end

    panel.mBestTime = CreateRightMetricRow(metricsCard, rightMetricsTitle, rowOff1, "Best Buy Time")
    panel.mVolatility = CreateRightMetricRow(metricsCard, rightMetricsTitle, rowOff2, "Price Volatility")
    panel.mDataPoints = CreateRightMetricRow(metricsCard, rightMetricsTitle, rowOff3, "Snapshots")
    panel.mVisibleRange = CreateRightMetricRow(metricsCard, rightMetricsTitle, rowOff4, "Visible Range")

    function panel:UpdateVisibleRange()
        local history = self.currentView or {}
        local count = #history
        if count == 0 then
            self.mVisibleRange:SetText("|cff888888No history|r")
            return
        end
        local low, high = math.huge, 0
        for i = 1, count do
            local price = tonumber(history[i].price)
            if price then
                low = math.min(low, price)
                high = math.max(high, price)
            end
        end
        self.mVisibleRange:SetText(low == math.huge and "|cff888888No prices|r"
            or (FormatMoneyPlain(low) .. " - " .. FormatMoneyPlain(high)))
    end

    local debugNote = metricsCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightExtraSmall")
    debugNote:SetPoint("BOTTOMLEFT", metricsCard, "BOTTOM", 15, isEmbedded and 8 or 6)
    debugNote:SetPoint("RIGHT", -14, 0)
    debugNote:SetJustifyH("LEFT")
    debugNote:SetText("|cFF888888Intraday analytics compute cyclical price dips based on 30-minute scan snapshots across sessions.|r")

    if compactLegacy then
        -- Classic hosts are shorter than the modern AH. Reserve space for all
        -- four metric rows and the explanatory note before sizing the chart.
        local function FitLegacyChart()
            local height = rightInset:GetHeight()
            if height and height > 0 then
                graphCard:SetHeight(math.max(100, height - 58 - 158))
            end
        end
        rightInset:HookScript("OnSizeChanged", FitLegacyChart)
        panel.FitLegacyChart = FitLegacyChart
        FitLegacyChart()
    end

    -- 4. Empty State Placeholder (Visible when no item is selected)
    local emptyState = CreateFrame("Frame", nil, rightInset)
    emptyState:SetAllPoints(rightInset)
    emptyState:EnableMouse(true)
    emptyState:SetScript("OnReceiveDrag", HandleItemDrop)
    emptyState:SetScript("OnMouseUp", function() HandleItemDrop() end)
    panel.emptyState = emptyState

    local emptyIcon = emptyState:CreateTexture(nil, "ARTWORK")
    emptyIcon:SetSize(44, 44)
    emptyIcon:SetPoint("CENTER", emptyState, "CENTER", 0, 68)
    emptyIcon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    emptyIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local emptyIconBorder = emptyState:CreateTexture(nil, "OVERLAY")
    emptyIconBorder:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    emptyIconBorder:SetSize(72, 72)
    emptyIconBorder:SetPoint("CENTER", emptyIcon, "CENTER", 0, 0)

    local emptyTitle = emptyState:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    emptyTitle:SetPoint("TOP", emptyIcon, "BOTTOM", 0, -14)
    emptyTitle:SetText("|cFFFFD100Price Analytics & Historiography|r")

    local emptyMsg = emptyState:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyMsg:SetPoint("TOP", emptyTitle, "BOTTOM", 0, -6)
    emptyMsg:SetText("No Item Selected")

    local emptyDesc = emptyState:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyDesc:SetPoint("TOP", emptyMsg, "BOTTOM", 0, -12)
    emptyDesc:SetWidth(460)
    emptyDesc:SetJustifyH("CENTER")
    emptyDesc:SetText("|cFF888888Select an item from the list on the left, or drop an item from your bags here\nto inspect historical price trendlines, data confidence, and intraday purchase timing.|r")

    local function ShowEmptyState()
        emptyState:Show()
        banner:Hide()
        sep1:Hide()
        graphCard:Hide()
        sep2:Hide()
        metricsCard:Hide()
    end
    panel.ShowEmptyState = ShowEmptyState

    local function HideEmptyState()
        emptyState:Hide()
        banner:Show()
        sep1:Show()
        graphCard:Show()
        sep2:Show()
        metricsCard:Show()
    end
    panel.HideEmptyState = HideEmptyState

    -- ================================================================
    -- SHOW ITEM DATA METHOD
    -- ================================================================
    function panel:ShowItem(dbKey, itemLink, itemName, iconTex, price)
        self.currentKey, self.currentLink, self.currentName, self.currentIcon, self.currentPrice = dbKey, itemLink, itemName, iconTex, price
        if not dbKey and not itemLink and not itemName then
            ShowEmptyState()
            return
        end

        local itemInfo = ResolveItem(dbKey or itemLink or itemName)
        local key = (itemInfo and itemInfo.dbKey) or (dbKey and tostring(dbKey)) or "0"
        local nameStr = (itemInfo and itemInfo.name) or itemName or "Unknown Item"
        local iconPath = (itemInfo and itemInfo.icon) or iconTex or 134400
        local qual = (itemInfo and itemInfo.quality) or 1
        local marketPrice = (price and price > 0 and price) or (itemInfo and itemInfo.price) or 0
        local resolvedLink = (itemInfo and itemInfo.itemLink) or itemLink

        selectedDBKey = key
        panel.currentItem = {
            dbKey = key,
            itemID = itemInfo and itemInfo.itemID,
            name = nameStr,
            icon = iconPath,
            quality = qual,
            price = marketPrice,
            link = resolvedLink,
        }

        HideEmptyState()
        if self.UpdateFavBannerBtn then self:UpdateFavBannerBtn() end
        self.icon:SetTexture(iconPath)
        self.name:SetText(MarketSync.FormatColoredItemName and MarketSync.FormatColoredItemName(nameStr, qual) or nameStr)

        local subText = "Item ID: " .. tostring(key)
        if resolvedLink then
            local _, _, _, _, _, itemType, itemSubType = SafeGetItemInfo(resolvedLink)
            if itemType and itemSubType then
                subText = subText .. " | " .. itemType .. " (" .. itemSubType .. ")"
            end
        end
        self.fullSubtitle = subText
        self.subtitle:SetText(subText)

        self.mPrice:SetText(FormatMoney(marketPrice))

        -- Retrieve History Data
        local history = MarketSync.GetItemHistory and MarketSync.GetItemHistory(key, { source = self.historySource or "local" }) or {}
        self.currentHistory = history
        self:ApplyFilter()

        -- Evaluate Data Freshness & Source Distribution
        local latestAge = 0
        local personal, guild = 0, 0
        if #history > 0 then
            local curDay = MarketSync.GetCurrentScanDay and MarketSync.GetCurrentScanDay() or 0
            latestAge = math.max(0, curDay - (history[1].day or curDay))
            for i = 1, math.min(#history, 30) do
                if history[i].source == "Personal" then
                    personal = personal + 1
                else
                    guild = guild + 1
                end
            end
        end

        local total = personal + guild
        local pPct = total > 0 and math.floor(personal / total * 100) or 0
        local gPct = total > 0 and (100 - pPct) or 0
        self.mSource:SetText(string.format("Personal: %d%% | Guild: %d%%", pPct, gPct))

        local ageStr = (latestAge == 0) and "Today" or (latestAge .. "d ago")
        if latestAge == 0 and history[1] and history[1].source == "Personal" then
            local pTime = MarketSyncDB and MarketSync.GetRealmDB and MarketSync.GetRealmDB().PersonalScanTime
            if pTime and pTime > 0 and MarketSync.FormatRealmTime then
                ageStr = "Today (" .. MarketSync.FormatRealmTime(pTime) .. ")"
            end
        end

        local isStale = (latestAge > 3)
        self.mAge:SetText((isStale and "|cffff4444" or "|cff00ff00") .. ageStr .. "|r")
        self.mStatus:SetText(isStale and "|cffff4444STALE|r" or "|cff00ff00GOOD|r")

        -- Evaluate Intraday Analytics (30-Minute Buckets)
        local granular = MarketSync.GetGranularHistory and MarketSync.GetGranularHistory(key) or {}
        self.mDataPoints:SetText(#granular > 0 and (#granular .. " snapshots") or "|cff888888None|r")

        if #granular >= 3 then
            local bucketPrices = {}
            for _, pt in ipairs(granular) do
                local offs = pt.bucketOffset
                if offs then
                    if not bucketPrices[offs] then bucketPrices[offs] = { sum = 0, count = 0 } end
                    bucketPrices[offs].sum = bucketPrices[offs].sum + pt.price
                    bucketPrices[offs].count = bucketPrices[offs].count + 1
                end
            end

            local bestOffset, bestAvg = nil, math.huge
            for offs, data in pairs(bucketPrices) do
                local avg = data.sum / data.count
                if avg < bestAvg then
                    bestAvg = avg
                    bestOffset = offs
                end
            end

            if bestOffset and MarketSync.BucketOffsetToTime then
                local timeStr = MarketSync.BucketOffsetToTime(bestOffset)
                self.mBestTime:SetText("|cff00ff00" .. timeStr .. "|r (avg " .. FormatMoneyPlain(math.floor(bestAvg)) .. ")")
            else
                self.mBestTime:SetText("|cff888888Insufficient data|r")
            end

            local allSum, allMin, allMax = 0, math.huge, 0
            for _, pt in ipairs(granular) do
                allSum = allSum + pt.price
                if pt.price < allMin then allMin = pt.price end
                if pt.price > allMax then allMax = pt.price end
            end
            local mean = allSum / #granular
            if mean > 0 then
                local volatility = ((allMax - allMin) / mean) * 100
                local volColor = volatility > 25 and "|cffff4444" or (volatility > 10 and "|cffffd700" or "|cff00ff00")
                self.mVolatility:SetText(volColor .. string.format("%.1f%%", volatility) .. "|r")
            else
                self.mVolatility:SetText("|cff888888N/A|r")
            end
        else
            self.mBestTime:SetText("|cff888888Need 3+ data points|r")
            self.mVolatility:SetText("|cff888888Need 3+ data points|r")
        end

        RefreshItemsList()
        self:Show()
    end

    function panel:SelectByNameOrQuery(query)
        if not query or query == "" then return false end
        local itemInfo = ResolveItem(query)
        if itemInfo then
            self:ShowItem(itemInfo.dbKey, itemInfo.itemLink, itemInfo.name, itemInfo.icon, itemInfo.price)
            return true
        end
        local cleanQuery = query:lower()
        if itemsList and #itemsList > 0 then
            for _, itm in ipairs(itemsList) do
                if itm.name and itm.name:lower():find(cleanQuery, 1, true) then
                    self:ShowItem(tostring(itm.itemID), nil, itm.name, itm.icon, itm.price)
                    return true
                end
            end
        end
        local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
        if realmDB and realmDB.PersonalData then
            for k, _ in pairs(realmDB.PersonalData) do
                local info = ResolveItem(k)
                if info and info.name and info.name:lower():find(cleanQuery, 1, true) then
                    self:ShowItem(info.dbKey, info.itemLink, info.name, info.icon, info.price)
                    return true
                end
            end
        end
        return false
    end

    function panel:OnShow()
        -- Analytics is the only reader of older history; load it now (it stays
        -- out of memory in normal play until something opens Analytics).
        if MarketSync.LoadHistoryArchive then MarketSync.LoadHistoryArchive() end
        if self.FitLegacyChart then self.FitLegacyChart() end
        RefreshItemsList()
        if panel.currentItem then
            panel:ShowItem(panel.currentItem.dbKey, panel.currentItem.link, panel.currentItem.name, panel.currentItem.icon, panel.currentItem.price)
        elseif #itemsList > 0 then
            local first = itemsList[1]
            panel:ShowItem(tostring(first.dbKey or first.itemID), nil, first.name, first.icon, first.price)
        else
            ShowEmptyState()
        end
    end

    panel:SetScript("OnShow", panel.OnShow)

    table.insert(registeredPanels, panel)
    if MarketSync.Theme then MarketSync.Theme.Register(panel) end
    return panel
end

-- ================================================================
-- GLOBAL ENTRY POINT: MarketSync.ShowAnalytics
-- Switches to AH Analytics tab if AH is open, or MainFrame if standalone
-- ================================================================
function MarketSync.ShowAnalytics(dbKey, itemLink, name, icon, price)
    -- 1. If native AH is open, activate AH Analytics tab
    if ((AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (AuctionFrame and AuctionFrame:IsShown()))
        and MarketSync.AuctionHouse and MarketSync.AuctionHouse.ShowAuctionHousePanel then
        MarketSync.AuctionHouse.ShowAuctionHousePanel("analytics")
    elseif MarketSync.MainFrame then
        if not MarketSync.MainFrame:IsShown() then
            MarketSync.MainFrame:Show()
        end
        if MarketSync.SelectMainFrameTab then
            MarketSync.SelectMainFrameTab(3)
        elseif MarketSync.MainFrame.tabs and MarketSync.MainFrame.tabs[3] then
            MarketSync.MainFrame.tabs[3]:Click()
        end
    end

    -- 2. Dispatch to all registered analytics panels
    for _, p in ipairs(registeredPanels) do
        if p.ShowItem then
            p:ShowItem(dbKey, itemLink, name, icon, price)
        end
    end
end
