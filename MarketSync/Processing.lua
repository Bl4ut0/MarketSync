-- =============================================================
-- MarketSync - Processing Arbitrage Module
-- EV calculator + Auctionator shopping list export
-- =============================================================

local CALLER_ID = "MarketSync"
local STALE_PRICE_DAYS = 3
local MAIN_AH_CUT_PERCENT = 5
local MAIN_AH_NET_MULTIPLIER = (100 - MAIN_AH_CUT_PERCENT) / 100
local CRAFT_RECIPE_CACHE_VERSION = 2
local PROCESS_MIN_EXPANSION = {
    DISENCHANT = 0, -- Vanilla+
    PROSPECT = 1,   -- TBC+
    MILL = 2,       -- Wrath+
}
local PROCESS_TYPE_ORDER = { "PROSPECT", "MILL", "DISENCHANT" }

local function SafeGetItemInfo(item)
    if not item then return nil end
    if MarketSync and MarketSync.GetItemInfo then
        return MarketSync.GetItemInfo(item)
    elseif C_Item and C_Item.GetItemInfo then
        return C_Item.GetItemInfo(item)
    elseif GetItemInfo then
        return GetItemInfo(item)
    end
    return nil
end

local function SafeGetDetailedItemLevelInfo(item)
    if not item then return 0 end
    if MarketSync and MarketSync.GetDetailedItemLevelInfo then
        return MarketSync.GetDetailedItemLevelInfo(item)
    elseif C_Item and C_Item.GetDetailedItemLevelInfo then
        return C_Item.GetDetailedItemLevelInfo(item)
    elseif GetDetailedItemLevelInfo then
        return GetDetailedItemLevelInfo(item)
    end
    return 0
end

local function NetMainAuctionValue(grossValue)
    return math.max(0, tonumber(grossValue) or 0) * MAIN_AH_NET_MULTIPLIER
end

local function GetClientExpansionLevel()
    -- The client build identifies the actual game ruleset. GetExpansionLevel()
    -- can report the account's expansion entitlement instead (notably on
    -- Classic-derived clients), which would leak later materials into lists.
    if type(GetBuildInfo) == "function" then
        local ok, version = pcall(GetBuildInfo)
        local major = ok and tonumber(tostring(version or ""):match("^(%d+)")) or nil
        if major then
            return math.max(0, major - 1)
        end
    end
    if type(GetExpansionLevel) == "function" then
        local ok, level = pcall(GetExpansionLevel)
        if ok then
            local n = tonumber(level)
            if n then
                return math.max(0, math.floor(n))
            end
        end
    end

    local _, _, _, tocVersion = GetBuildInfo()
    local toc = tonumber(tocVersion) or 0
    if toc >= 110000 then return 10 end -- The War Within+
    if toc >= 100000 then return 9 end  -- Dragonflight
    if toc >= 90000 then return 8 end   -- Shadowlands
    if toc >= 80000 then return 7 end   -- BFA
    if toc >= 70000 then return 6 end   -- Legion
    if toc >= 60000 then return 5 end   -- Warlords
    if toc >= 50000 then return 4 end   -- Mists
    if toc >= 40000 then return 3 end   -- Cataclysm
    if toc >= 30000 then return 2 end   -- Wrath
    if toc >= 20000 then return 1 end   -- TBC
    return 0 -- Vanilla / Classic Era
end

local CLIENT_EXPANSION_LEVEL = GetClientExpansionLevel()

local function IsProcessTypeSupported(processType)
    local processKey = tostring(processType or ""):upper()
    local requiredExpansion = PROCESS_MIN_EXPANSION[processKey]
    if requiredExpansion == nil then
        return false
    end
    if CLIENT_EXPANSION_LEVEL < requiredExpansion then
        return false
    end
    if processKey == "DISENCHANT" then
        -- Forever disenchant values are a Beta feature (see AreDisenchantValuesShown).
        return not MarketSync.AreDisenchantValuesShown or MarketSync.AreDisenchantValuesShown()
    end
    for _, def in pairs(MarketSync.ProcessingData or {}) do
        if tostring(def.type or ""):upper() == processKey then
            return true
        end
    end
    return false
end

function MarketSync.IsProcessingTypeSupported(processType)
    return IsProcessTypeSupported(processType)
end

function MarketSync.GetSupportedProcessingTypes(includeAll)
    local out = {}
    if includeAll then
        out[#out + 1] = "ALL"
    end
    for _, processType in ipairs(PROCESS_TYPE_ORDER) do
        if IsProcessTypeSupported(processType) then
            out[#out + 1] = processType
        end
    end
    return out
end

-- Auctionator stores P(exactly n drops) at index n. This fallback mirrors
-- Auctionator v329 for Classic/TBC and is used only when that table is absent.
local TBC_PROSPECT_FALLBACK = {
    [2770] = { [818] = { 0.50 }, [774] = { 0.50 }, [1210] = { 0.10 } },
    [2771] = {
        [1210] = { 0.35, 0.02 }, [1705] = { 0.36, 0.02 }, [1206] = { 0.36, 0.02 },
        [3864] = { 0.03 }, [1529] = { 0.03 }, [7909] = { 0.03 },
    },
    [2772] = {
        [3864] = { 0.35, 0.011 }, [1705] = { 0.34, 0.011 }, [1529] = { 0.34, 0.012 },
        [7909] = { 0.05 }, [7910] = { 0.05 },
    },
    [3858] = {
        [7910] = { 0.35, 0.011 }, [7909] = { 0.34, 0.011 }, [3864] = { 0.34, 0.012 },
        [12361] = { 0.03 }, [12799] = { 0.03 }, [12800] = { 0.02 }, [12364] = { 0.02 },
    },
    [10620] = {
        [12800] = { 0.28, 0.02 }, [12361] = { 0.28, 0.02 }, [12364] = { 0.28, 0.02 },
        [12799] = { 0.28, 0.02 }, [7910] = { 0.15, 0.006 },
    },
    [23424] = {
        [23077] = { 0.18, 0.003 }, [23079] = { 0.18, 0.002 }, [21929] = { 0.18, 0.004 },
        [23112] = { 0.18, 0.003 }, [23107] = { 0.18, 0.002 }, [23117] = { 0.17, 0.002 },
        [23439] = { 0.012 }, [23440] = { 0.012 }, [23436] = { 0.012 },
        [23441] = { 0.012 }, [23438] = { 0.012 }, [23437] = { 0.012 },
    },
    [23425] = {
        [24243] = { 1.00 },
        [23077] = { 0.17, 0.002 }, [23079] = { 0.18, 0.003 }, [21929] = { 0.18, 0.003 },
        [23112] = { 0.18, 0.003 }, [23107] = { 0.18, 0.003 }, [23117] = { 0.17, 0.003 },
        [23439] = { 0.04 }, [23440] = { 0.04 }, [23436] = { 0.04 },
        [23441] = { 0.04 }, [23438] = { 0.04 }, [23437] = { 0.04 },
    },
}

local PROSPECT_INPUT_MIN_EXPANSION = {
    [2770] = 1, [2771] = 1, [2772] = 1, [3858] = 1, [10620] = 1,
    [23424] = 1, [23425] = 1,
    [36909] = 2, [36912] = 2, [36910] = 2,
    [52185] = 3, [52183] = 3, [53038] = 3,
    [72092] = 4, [72093] = 4, [72094] = 4, [72103] = 4,
}

local function BuildProspectYield(itemID, distribution)
    local copied = {}
    local chance = 0
    local expected = 0
    local minQty, maxQty = nil, nil
    for quantity, probabilityValue in ipairs(distribution or {}) do
        local probability = math.max(0, tonumber(probabilityValue) or 0)
        copied[quantity] = probability
        if probability > 0 then
            chance = chance + probability
            expected = expected + (quantity * probability)
            minQty = minQty or quantity
            maxQty = quantity
        end
    end
    if expected <= 0 then return nil end
    return {
        itemID = tonumber(itemID),
        distribution = copied,
        prob = chance,
        expected = expected,
        min = minQty or 1,
        max = maxQty or 1,
    }
end

local function AddProspectDefinitions(target, source, expansion)
    for inputKey, outputTable in pairs(source or {}) do
        local inputItemID = tonumber(inputKey)
        local minExpansion = inputItemID and PROSPECT_INPUT_MIN_EXPANSION[inputItemID]
        if inputItemID and minExpansion and expansion >= minExpansion and type(outputTable) == "table" then
            local yields = {}
            for outputKey, distribution in pairs(outputTable) do
                local yield = BuildProspectYield(outputKey, distribution)
                if yield and yield.itemID then yields[#yields + 1] = yield end
            end
            table.sort(yields, function(a, b) return a.itemID < b.itemID end)
            if #yields > 0 then
                target[inputItemID] = { type = "PROSPECT", stackSize = 5, yields = yields }
            end
        end
    end
end

local function BuildProcessingDataOnce()
    local expansion = CLIENT_EXPANSION_LEVEL
    local out = {}
    local source = Auctionator and Auctionator.Prospect and Auctionator.Prospect.PROSPECT_TABLE
    if expansion == 1 then
        -- Auctionator may bundle a cross-expansion prospect table. For a TBC
        -- client, use the known TBC outcomes so later gems cannot enter the
        -- Target Material dropdown through otherwise valid TBC ore IDs.
        AddProspectDefinitions(out, TBC_PROSPECT_FALLBACK, expansion)
    elseif type(source) == "table" then
        AddProspectDefinitions(out, source, expansion)
    end
    if expansion > 1 then
        local fallbackDefinitions = {}
        AddProspectDefinitions(fallbackDefinitions, TBC_PROSPECT_FALLBACK, expansion)
        for inputItemID, def in pairs(fallbackDefinitions) do
            if not out[inputItemID] then out[inputItemID] = def end
        end
    end
    return out
end

-- Build once at load. Auctionator is optional; Classic/TBC use bundled data.
MarketSync.ProcessingData = BuildProcessingDataOnce()

-- Flattened probability rows mirror Auctionator v329. Each outcome triple is
-- probability-percent, quantity, itemID. Runtime Auctionator data is preferred.
local TBC_DISENCHANT_FALLBACK = {
    [4] = { -- Armor
        [2] = {
            {5,15,40,1,10940,40,2,10940,10,1,10938,10,2,10938},
            {16,20,37.5,2,10940,37.5,3,10940,10,1,10939,10,2,10939,5,1,10978},
            {21,25,25,4,10940,25,5,10940,25,6,10940,7.5,1,10998,7.5,2,10998,10,1,10978},
            {26,30,37.5,1,11083,37.5,2,11083,10,1,11082,10,2,11082,5,1,11084},
            {31,35,18.75,2,11083,18.75,3,11083,18.75,4,11083,18.75,5,11083,10,1,11134,10,2,11134,5,1,11138},
            {36,40,37.5,1,11137,37.5,2,11137,10,1,11135,10,2,11135,5,1,11139},
            {41,45,18.75,2,11137,18.75,3,11137,18.75,4,11137,18.75,5,11137,10,1,11174,10,2,11174,5,1,11177},
            {46,50,37.5,1,11176,37.5,2,11176,10,1,11175,10,2,11175,5,1,11178},
            {51,55,18.75,2,11176,18.75,3,11176,18.75,4,11176,18.75,5,11176,10,1,16202,10,2,16202,5,1,14343},
            {56,60,37.5,1,16204,37.5,2,16204,10,1,16203,10,2,16203,5,1,14344},
            {61,65,18.75,2,16204,18.75,3,16204,18.75,4,16204,18.75,5,16204,10,2,16203,10,3,16203,5,1,14344},
            {66,80,25,1,22445,25,2,22445,25,3,22445,7.3333333333333,1,22447,7.3333333333333,2,22447,7.3333333333333,3,22447,3,1,22448},
            {81,99,37.5,2,22445,37.5,3,22445,11,2,22447,11,3,22447,3,1,22448},
            {100,164,18.75,2,22445,18.75,3,22445,18.75,4,22445,18.75,5,22445,11,1,22446,11,2,22446,3,1,22449},
        },
        [3] = {
            {11,25,100,1,10978}, {26,30,100,1,11084}, {31,35,100,1,11138},
            {36,40,100,1,11139}, {41,45,100,1,11177}, {46,50,100,1,11178},
            {51,55,100,1,14343}, {56,65,99.5,1,14344,0.5,1,20725},
            {66,99,99.5,1,22448,0.5,1,20725}, {100,164,99.5,1,22449,0.5,1,22450},
        },
        [4] = {
            {40,45,33.333333333333,2,11177,33.333333333333,3,11177,33.333333333333,4,11177},
            {46,50,33.333333333333,2,11178,33.333333333333,3,11178,33.333333333333,4,11178},
            {51,55,33.333333333333,2,14343,33.333333333333,3,14343,33.333333333333,4,14343},
            {56,60,100,1,20725}, {61,80,50,1,20725,50,2,20725},
            {95,100,50,1,22450,50,2,22450}, {105,164,33.3,1,22450,66.6,2,22450},
        },
    },
    [2] = { -- Weapons
        [2] = {
            {6,15,10,1,10940,10,2,10940,40,1,10938,40,2,10938},
            {16,20,10,2,10940,10,3,10940,37.5,1,10939,37.5,2,10939,5,1,10978},
            {21,25,5,4,10940,5,5,10940,5,6,10940,37.5,1,10939,37.5,2,10939,10,1,10978},
            {26,30,10,1,11083,10,2,11083,37.5,1,10939,37.5,2,10939,5,1,11084},
            {31,35,5,2,11083,5,3,11083,5,4,11083,5,5,11083,37.5,1,11134,37.5,2,11134,5,1,11138},
            {36,40,10,1,11137,10,2,11137,37.5,1,11135,37.5,2,11135,5,1,11139},
            {41,45,5,2,11137,5,3,11137,5,4,11137,5,5,11137,37.5,1,11174,37.5,2,11174,5,1,11177},
            {46,50,10,1,11176,10,2,11176,37.5,1,11175,37.5,2,11175,5,1,11178},
            {51,55,5.5,2,11176,5.5,3,11176,5.5,4,11176,5.5,5,11176,37.5,1,16202,37.5,2,16202,5,1,14343},
            {56,60,11,1,16204,11,2,16204,37.5,1,16203,37.5,2,16203,5,1,14344},
            {61,65,5.5,2,16204,5.5,3,16204,5.5,4,16204,5.5,5,16204,37.5,2,16203,37.5,3,16203,5,1,14344},
            {66,99,11,2,22445,11,3,22445,37.5,2,22447,37.5,3,22447,3,1,22448},
            {100,164,5.5,2,22445,5.5,3,22445,5.5,4,22445,5.5,5,22445,37.5,1,22446,37.5,2,22446,3,1,22449},
        },
        [3] = {
            {11,25,100,1,10978}, {26,30,100,1,11084}, {31,35,100,1,11138},
            {36,40,100,1,11139}, {41,45,100,1,11177}, {46,50,100,1,11178},
            {51,55,100,1,14343}, {56,65,99.5,1,14344,0.5,1,20725},
            {66,99,99.5,1,22448,0.5,1,20725}, {100,164,99.5,1,22449,0.5,1,22450},
        },
        [4] = {
            {40,45,33.333333333333,2,11177,33.333333333333,3,11177,33.333333333333,4,11177},
            {46,50,33.333333333333,2,11178,33.333333333333,3,11178,33.333333333333,4,11178},
            {51,55,33.333333333333,2,14343,33.333333333333,3,14343,33.333333333333,4,14343},
            {56,60,100,1,20725}, {61,80,33.3,1,20725,66.6,2,20725},
            {95,100,50,1,22450,50,2,22450}, {105,164,33.3,1,22450,66.6,2,22450},
        },
    },
}

local DISENCHANT_MATERIAL_MIN_EXPANSION = {
    [10938]=0,[10939]=0,[10940]=0,[10978]=0,[10998]=0,[11082]=0,[11083]=0,[11084]=0,
    [11134]=0,[11135]=0,[11137]=0,[11138]=0,[11139]=0,[11174]=0,[11175]=0,[11176]=0,
    [11177]=0,[11178]=0,[14343]=0,[14344]=0,[16202]=0,[16203]=0,[16204]=0,[20725]=0,
    [22445]=1,[22446]=1,[22447]=1,[22448]=1,[22449]=1,[22450]=1,
    [34052]=2,[34053]=2,[34054]=2,[34055]=2,[34056]=2,[34057]=2,
    [52555]=3,[52718]=3,[52719]=3,[52720]=3,[52721]=3,[52722]=3,
    [74247]=4,[74248]=4,[74249]=4,[74250]=4,[74251]=4,[74252]=4,
    [109693]=5,[111245]=5,[113588]=5,[115502]=5,
    [124440]=6,[124441]=6,[124442]=6,
}

local function GetDisenchantRows(classID, quality)
    local fallbackClass = TBC_DISENCHANT_FALLBACK[tonumber(classID)]
    local fallbackRows = fallbackClass and fallbackClass[tonumber(quality)] or nil

    local isForever = MarketSync.Provider and MarketSync.Provider.GetActiveName
        and MarketSync.Provider.GetActiveName() == "forever"
    if isForever or CLIENT_EXPANSION_LEVEL == 0 then
        -- Forever is Classic-based. Never silently price its gear as TBC dust,
        -- essence, or shards merely because a generic Auctionator table exists.
        local classicRows = {}
        local lastKnownLevel = tonumber(quality) == 4 and 80 or 65
        for _, row in ipairs(fallbackRows or {}) do
            if (tonumber(row[2]) or math.huge) <= lastKnownLevel then
                classicRows[#classicRows + 1] = row
            end
        end
        return classicRows, false
    end

    -- Auctionator v329 ships one cross-expansion table. On TBC its 121+
    -- uncommon/rare rows point at Wrath materials, so use the sanitized TBC
    -- fallback whose final Arcane/Planar/Prismatic bracket extends to 164.
    if CLIENT_EXPANSION_LEVEL == 1 then
        return fallbackRows, false
    end

    local source = Auctionator and Auctionator.Constants and Auctionator.Constants.DisenchantingProbability
    local classRows = type(source) == "table" and source[tonumber(classID)] or nil
    local rows = type(classRows) == "table" and classRows[tonumber(quality)] or nil
    if type(rows) == "table" then return rows, true end
    return fallbackRows, false
end

local function ParseDisenchantRow(row)
    local byItemID = {}
    for index = 3, #(row or {}), 3 do
        local probability = math.max(0, tonumber(row[index]) or 0) / 100
        local quantity = math.max(0, tonumber(row[index + 1]) or 0)
        local itemID = tonumber(row[index + 2])
        if itemID and probability > 0 and quantity > 0 then
            local drop = byItemID[itemID]
            if not drop then
                drop = { itemID = itemID, chance = 0, expected = 0, outcomes = {} }
                byItemID[itemID] = drop
            end
            drop.chance = drop.chance + probability
            drop.expected = drop.expected + (probability * quantity)
            drop.outcomes[#drop.outcomes + 1] = { probability = probability, quantity = quantity }
        end
    end
    local drops = {}
    for _, drop in pairs(byItemID) do drops[#drops + 1] = drop end
    table.sort(drops, function(a, b) return a.itemID < b.itemID end)
    return drops
end

local DISENCHANT_DROP_CACHE = {}

local function GetDisenchantDropList(quality, itemLevel, classID)
    local ilvl = tonumber(itemLevel)
    local q = tonumber(quality)
    local class = tonumber(classID)
    if not ilvl or not q or not class then return {} end
    ilvl = math.floor(ilvl)
    local providerName = MarketSync.Provider and MarketSync.Provider.GetActiveName
        and MarketSync.Provider.GetActiveName() or "none"
    local cacheKey = tostring(providerName) .. ":" .. tostring(class) .. ":" .. tostring(q) .. ":" .. tostring(ilvl)
    if DISENCHANT_DROP_CACHE[cacheKey] then
        return DISENCHANT_DROP_CACHE[cacheKey]
    end

    local rows = GetDisenchantRows(classID, quality)
    if type(rows) ~= "table" then
        DISENCHANT_DROP_CACHE[cacheKey] = {}
        return DISENCHANT_DROP_CACHE[cacheKey]
    end
    for _, row in ipairs(rows) do
        if ilvl >= (tonumber(row[1]) or math.huge) and ilvl <= (tonumber(row[2]) or -math.huge) then
            DISENCHANT_DROP_CACHE[cacheKey] = ParseDisenchantRow(row)
            return DISENCHANT_DROP_CACHE[cacheKey]
        end
    end
    DISENCHANT_DROP_CACHE[cacheKey] = {}
    return DISENCHANT_DROP_CACHE[cacheKey]
end

local function GetAllDisenchantOutputIDs()
    local expansion = CLIENT_EXPANSION_LEVEL
    local seen, out = {}, {}
    for _, classID in ipairs({ 2, 4 }) do
        for quality = 2, 4 do
            local rows = GetDisenchantRows(classID, quality)
            for _, row in ipairs(rows or {}) do
                for _, drop in ipairs(ParseDisenchantRow(row)) do
                    local minExpansion = DISENCHANT_MATERIAL_MIN_EXPANSION[drop.itemID]
                    if minExpansion and expansion >= minExpansion and not seen[drop.itemID] then
                        seen[drop.itemID] = true
                        out[#out + 1] = drop.itemID
                    end
                end
            end
        end
    end
    table.sort(out)
    return out
end

-- Retain a public data handle, but all calculations consume the helpers above.
MarketSync.DisenchantTable = TBC_DISENCHANT_FALLBACK
MarketSync.GetDisenchantDropList = GetDisenchantDropList

MarketSync.CraftingData = MarketSync.CraftingData or {
    ["First Aid (Health)"] = {
        -- First Aid Bandages
        { name = "Linen Bandage", outputItemID = 1251, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2592, qty = 1 } } }, -- Linen Cloth
        { name = "Heavy Linen Bandage", outputItemID = 2581, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2592, qty = 2 } } },
        { name = "Wool Bandage", outputItemID = 3530, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2589, qty = 1 } } }, -- Wool Cloth
        { name = "Heavy Wool Bandage", outputItemID = 3531, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2589, qty = 2 } } },
        { name = "Silk Bandage", outputItemID = 6450, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 4306, qty = 1 } } }, -- Silk Cloth
        { name = "Heavy Silk Bandage", outputItemID = 6451, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 4306, qty = 2 } } },
        { name = "Mageweave Bandage", outputItemID = 8544, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 4338, qty = 1 } } }, -- Mageweave Cloth
        { name = "Heavy Mageweave Bandage", outputItemID = 8545, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 4338, qty = 2 } } },
        { name = "Runecloth Bandage", outputItemID = 14529, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 14047, qty = 1 } } }, -- Runecloth
        { name = "Heavy Runecloth Bandage", outputItemID = 14530, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 14047, qty = 2 } } },
        { name = "Netherweave Bandage", outputItemID = 21990, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 21877, qty = 1 } } }, -- Netherweave Cloth
        { name = "Heavy Netherweave Bandage", outputItemID = 21991, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 21877, qty = 2 } } },
        { name = "Anti-Venom", outputItemID = 6452, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 1475, qty = 1 } } }, -- Small Venom Sac
        { name = "Strong Anti-Venom", outputItemID = 6453, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 1476, qty = 1 } } }, -- Large Venom Sac
        -- Health & Rejuvenation Potions (secondary health craft support)
        { name = "Minor Healing Potion", outputItemID = 118, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2447, qty = 1 }, { itemID = 765, qty = 1 }, { itemID = 3371, qty = 1 } } }, -- Peacebloom, Silverleaf, Empty Vial
        { name = "Lesser Healing Potion", outputItemID = 858, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 118, qty = 1 }, { itemID = 2450, qty = 1 } } }, -- Minor Healing Potion, Briarthorn
        { name = "Healing Potion", outputItemID = 929, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2453, qty = 1 }, { itemID = 2450, qty = 1 }, { itemID = 3372, qty = 1 } } }, -- Bruiseweed, Briarthorn, Leaded Vial
        { name = "Greater Healing Potion", outputItemID = 1710, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 3355, qty = 1 }, { itemID = 3356, qty = 1 }, { itemID = 3372, qty = 1 } } }, -- Wild Steelbloom, Kingsblood, Leaded Vial
        { name = "Superior Healing Potion", outputItemID = 3928, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 8838, qty = 1 }, { itemID = 3358, qty = 1 }, { itemID = 8925, qty = 1 } } }, -- Sungrass, Khadgar's Whisker, Crystal Vial
        { name = "Major Healing Potion", outputItemID = 13446, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 13464, qty = 2 }, { itemID = 13463, qty = 1 }, { itemID = 8925, qty = 1 } } }, -- Mountain Silversage, Golden Sansam, Crystal Vial
        { name = "Super Healing Potion", outputItemID = 22829, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 22791, qty = 2 }, { itemID = 22785, qty = 1 }, { itemID = 22849, qty = 1 } } }, -- Netherbloom, Felweed, Fel Glass Vial
        { name = "Major Rejuvenation Potion", outputItemID = 18253, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 13466, qty = 4 }, { itemID = 13463, qty = 4 }, { itemID = 8925, qty = 1 } } }, -- Heart of the Wild, Golden Sansam, Crystal Vial
        { name = "Powerful Rejuvenation Potion", outputItemID = 22850, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 22793, qty = 3 }, { itemID = 22794, qty = 1 }, { itemID = 22849, qty = 1 } } }, -- Mana Thistle, Fel Lotus, Fel Glass Vial
    },
    ["First Aid"] = nil, -- points dynamically to First Aid (Health) below
    Cooking = {
        { name = "Herb Baked Eggs", outputItemID = 6888, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 6889, qty = 1 } } }, -- Small Egg
        { name = "Spiced Wolf Meat", outputItemID = 2679, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2672, qty = 1 }, { itemID = 2678, qty = 1 } } }, -- Wolf Meat, Mild Spices
        { name = "Smoked Bear Meat", outputItemID = 2681, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2673, qty = 1 }, { itemID = 2678, qty = 1 } } }, -- Bear Meat, Mild Spices
        { name = "Cooked Crab Claw", outputItemID = 2683, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2674, qty = 1 }, { itemID = 2678, qty = 1 } } }, -- Crawler Claw, Mild Spices
        { name = "Seasoned Wolf Kebab", outputItemID = 1017, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 1015, qty = 2 }, { itemID = 7371, qty = 1 } } }, -- Lean Wolf Flank, Stormwind Seasoning Herbs
        { name = "Curiously Tasty Omelet", outputItemID = 3662, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 3685, qty = 1 }, { itemID = 2692, qty = 1 } } }, -- Raptor Egg, Hot Spices
        { name = "Roast Raptor", outputItemID = 12224, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 12202, qty = 1 }, { itemID = 2692, qty = 1 } } }, -- Raptor Flesh, Hot Spices
        { name = "Monster Omelet", outputItemID = 12218, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 12207, qty = 1 }, { itemID = 3713, qty = 2 } } }, -- Giant Egg, Soothing Spices
        { name = "Spiced Chili Crab", outputItemID = 12217, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 12206, qty = 2 }, { itemID = 2692, qty = 2 } } }, -- Tender Crab Meat, Hot Spices
        { name = "Tender Wolf Steak", outputItemID = 18045, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 12208, qty = 1 }, { itemID = 3713, qty = 1 } } }, -- Tender Wolf Meat, Soothing Spices
        { name = "Ravager Dog", outputItemID = 27655, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 27671, qty = 1 } } }, -- Ravager Flesh
        { name = "Buzzard Bites", outputItemID = 27651, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 27674, qty = 1 } } }, -- Buzzard Meat
        { name = "Talbuk Steak", outputItemID = 27658, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 27677, qty = 1 } } }, -- Talbuk Venison
        { name = "Roasted Clefthoof", outputItemID = 27659, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 27678, qty = 1 } } }, -- Clefthoof Meat
    },
    Alchemy = {
        { name = "Minor Healing Potion", outputItemID = 118, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2447, qty = 1 }, { itemID = 765, qty = 1 }, { itemID = 3371, qty = 1 } } },
        { name = "Lesser Healing Potion", outputItemID = 858, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 118, qty = 1 }, { itemID = 2450, qty = 1 } } },
        { name = "Healing Potion", outputItemID = 929, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 2453, qty = 1 }, { itemID = 2450, qty = 1 }, { itemID = 3372, qty = 1 } } },
        { name = "Greater Healing Potion", outputItemID = 1710, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 3355, qty = 1 }, { itemID = 3356, qty = 1 }, { itemID = 3372, qty = 1 } } },
        { name = "Superior Healing Potion", outputItemID = 3928, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 8838, qty = 1 }, { itemID = 3358, qty = 1 }, { itemID = 8925, qty = 1 } } },
        { name = "Major Healing Potion", outputItemID = 13446, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 13464, qty = 2 }, { itemID = 13463, qty = 1 }, { itemID = 8925, qty = 1 } } },
        { name = "Super Healing Potion", outputItemID = 22829, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 22791, qty = 2 }, { itemID = 22785, qty = 1 }, { itemID = 22849, qty = 1 } } },
        { name = "Minor Mana Potion", outputItemID = 2455, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 785, qty = 1 }, { itemID = 765, qty = 1 }, { itemID = 3371, qty = 1 } } },
        { name = "Mana Potion", outputItemID = 3385, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 3820, qty = 1 }, { itemID = 2450, qty = 1 }, { itemID = 3372, qty = 1 } } },
        { name = "Greater Mana Potion", outputItemID = 3827, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 3355, qty = 1 }, { itemID = 3356, qty = 1 }, { itemID = 3372, qty = 1 } } },
        { name = "Superior Mana Potion", outputItemID = 6149, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 8838, qty = 2 }, { itemID = 8836, qty = 2 }, { itemID = 8925, qty = 1 } } },
        { name = "Major Mana Potion", outputItemID = 13444, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 13465, qty = 3 }, { itemID = 13467, qty = 2 }, { itemID = 8925, qty = 1 } } },
        { name = "Super Mana Potion", outputItemID = 22832, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 22786, qty = 2 }, { itemID = 22785, qty = 1 }, { itemID = 22849, qty = 1 } } },
        { name = "Flask of Blinding Light", outputItemID = 22861, outputQty = 1, outputQtyMin = 1, outputQtyMax = 1, mats = { { itemID = 22791, qty = 7 }, { itemID = 22793, qty = 3 }, { itemID = 22794, qty = 1 } } },
    },
    Enchanting = {
        {
            name = "Large Prismatic Shard (craft proxy)",
            outputItemID = 22449,
            outputQty = 1,
            outputQtyMin = 1,
            outputQtyMax = 1,
            mats = {
                { itemID = 22445, qty = 3 }, -- Arcane Dust
                { itemID = 22446, qty = 1 }, -- Planar Essence
            },
        },
    },
}
MarketSync.CraftingData["First Aid"] = MarketSync.CraftingData["First Aid (Health)"]

local function ParseItemIDFromLink(link)
    if type(link) ~= "string" then return nil end
    local id = link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

local function GetCraftingCharacterKey()
    local playerName, playerRealm = nil, nil
    if type(UnitFullName) == "function" then
        playerName, playerRealm = UnitFullName("player")
    end
    if not playerName or playerName == "" then
        playerName = (type(UnitName) == "function" and UnitName("player")) or "Unknown"
    end
    if not playerRealm or playerRealm == "" then
        playerRealm = (type(GetNormalizedRealmName) == "function" and GetNormalizedRealmName())
            or (type(GetRealmName) == "function" and GetRealmName())
            or "Realm"
    end
    return tostring(playerName) .. "-" .. tostring(playerRealm)
end

local function GetKnownCraftingStore(characterKey)
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or nil
    if not realmDB then return {} end
    if not realmDB.KnownCraftingRecipesByCharacter then
        realmDB.KnownCraftingRecipesByCharacter = {}
    end

    local charKey = characterKey or GetCraftingCharacterKey()
    local charStore = realmDB.KnownCraftingRecipesByCharacter[charKey]
    if type(charStore) ~= "table" or tonumber(charStore.__cacheVersion) ~= CRAFT_RECIPE_CACHE_VERSION then
        if characterKey and characterKey ~= GetCraftingCharacterKey() then
            -- Reading an alt must never overwrite its older cache.
            return {}
        end
        -- Pre-v2 recipes stored only GetTradeSkillNumMade's first return value.
        -- They cannot be repaired safely, so force a fresh profession-window scan.
        charStore = { __cacheVersion = CRAFT_RECIPE_CACHE_VERSION }
        realmDB.KnownCraftingRecipesByCharacter[charKey] = charStore
    end

    return charStore
end

local function IsCompatibleCraftingStore(store)
    if type(store) ~= "table" or tonumber(store.__cacheVersion) ~= CRAFT_RECIPE_CACHE_VERSION then
        return false
    end
    if store.__clientExpansion ~= nil and tonumber(store.__clientExpansion) ~= CLIENT_EXPANSION_LEVEL then
        return false
    end
    local faction = type(UnitFactionGroup) == "function" and UnitFactionGroup("player") or nil
    if store.__faction and faction and store.__faction ~= faction then
        return false
    end
    return true
end

local function GetKnownProfessionStore(characterKey)
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or nil
    if not realmDB then return { updatedAt = 0, professions = {} } end
    if not realmDB.KnownProfessionsByCharacter then
        realmDB.KnownProfessionsByCharacter = {}
    end

    local charKey = characterKey or GetCraftingCharacterKey()
    local payload = realmDB.KnownProfessionsByCharacter[charKey]
    if type(payload) ~= "table" then
        payload = {}
    end

    if type(payload.professions) ~= "table" then
        local migrated = {}
        for key, value in pairs(payload) do
            if type(key) == "string" and key ~= "updatedAt" and value then
                migrated[key] = true
            end
        end

        if not characterKey and next(migrated) == nil and type(realmDB.KnownProfessions) == "table" then
            for key, value in pairs(realmDB.KnownProfessions) do
                if type(key) == "string" and value then
                    migrated[key] = true
                elseif type(value) == "string" and value ~= "" then
                    migrated[value] = true
                end
            end
        end
        payload.professions = migrated
    end

    payload.updatedAt = tonumber(payload.updatedAt) or 0
    realmDB.KnownProfessionsByCharacter[charKey] = payload
    return payload
end

local function SetToSortedList(set)
    local out = {}
    for name, enabled in pairs(set or {}) do
        if enabled then
            out[#out + 1] = tostring(name)
        end
    end
    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

local function HasModernTradeSkillAPI()
    return C_TradeSkillUI ~= nil
        and (type(C_TradeSkillUI.GetAllRecipeIDs) == "function"
             or type(C_TradeSkillUI.GetFilteredRecipeIDs) == "function")
end

local function HasLegacyTradeSkillAPI()
    return type(GetTradeSkillLine) == "function"
        and type(GetNumTradeSkills) == "function"
        and type(GetTradeSkillInfo) == "function"
end

-- Classic Era and TBC show Enchanting in the older Craft window, which has
-- its own API (GetNumCrafts / GetCraftInfo) next to the trade-skill one.
local function HasCraftAPI()
    return type(GetNumCrafts) == "function" and type(GetCraftInfo) == "function"
        and type(GetCraftItemLink) == "function"
end

local function HasTradeSkillRecipeAPI()
    return HasModernTradeSkillAPI() or HasLegacyTradeSkillAPI()
end

local NON_CRAFTING_PROFESSIONS = {
    ["Skinning"] = true,
    ["Mining"] = true,
    ["Herbalism"] = true,
    ["Fishing"] = true,
    ["Riding"] = true,
    ["Lockpicking"] = true,
}

local CRAFTING_PROFESSIONS = {
    ["Alchemy"] = true,
    ["Blacksmithing"] = true,
    ["Enchanting"] = true,
    ["Engineering"] = true,
    ["Inscription"] = true,
    ["Jewelcrafting"] = true,
    ["Leatherworking"] = true,
    ["Tailoring"] = true,
    ["Cooking"] = true,
    ["First Aid"] = true,
    ["First Aid (Health)"] = true,
}

local function NormalizeProfessionName(name)
    local s = tostring(name or "")
    if s == "" then return nil end
    if s:find("First Aid") or s:find("Health") then
        return "First Aid (Health)"
    end
    for prof in pairs(CRAFTING_PROFESSIONS) do
        if prof ~= "First Aid" and prof ~= "First Aid (Health)" and s:find(prof) then
            return prof
        end
    end
    if CRAFTING_PROFESSIONS[s] then
        return s
    end
    return nil
end

local function IsCraftingProfessionName(name)
    return NormalizeProfessionName(name) ~= nil
end

local function GetOpenTradeSkillProfessionName()
    if C_TradeSkillUI then
        if C_TradeSkillUI.GetBaseProfessionInfo then
            local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
            if ok and type(info) == "table" then
                local name = info.professionName or info.parentProfessionName or info.name
                if type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then
                    -- Authoritative: if the open profession is Mining/Smelting or another
                    -- non-crafting skill, return nil instead of falling through to a stale API.
                    return NormalizeProfessionName(name)
                end
            end
        end
        if C_TradeSkillUI.GetChildProfessionInfo then
            local ok, info = pcall(C_TradeSkillUI.GetChildProfessionInfo)
            if ok and type(info) == "table" then
                local name = info.professionName or info.parentProfessionName or info.name
                if type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then
                    return NormalizeProfessionName(name)
                end
            end
        end
        if C_TradeSkillUI.GetTradeSkillLine then
            local ok, name = pcall(C_TradeSkillUI.GetTradeSkillLine)
            if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then
                local normalized = NormalizeProfessionName(name)
                if normalized then return normalized end
            end
        end
    end
    if type(GetTradeSkillLine) == "function" then
        local ok, name = pcall(GetTradeSkillLine)
        if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then
            local normalized = NormalizeProfessionName(name)
            if normalized then return normalized end
        end
    end
    return nil
end

-- Skill rank of the open trade-skill window, used to spot scans made before
-- the character learned more recipes.
local function GetOpenTradeSkillRank()
    if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and type(info) == "table" and tonumber(info.skillLevel) then
            return tonumber(info.skillLevel), tonumber(info.maxSkillLevel)
        end
    end
    if type(GetTradeSkillLine) == "function" then
        local ok, name, rank, maxRank = pcall(GetTradeSkillLine)
        if ok and name and name ~= "UNKNOWN" then return tonumber(rank), tonumber(maxRank) end
    end
    return nil
end

local function GetOpenCraftProfessionName()
    if not HasCraftAPI() then return nil end
    if CraftFrame and CraftFrame.IsShown and not CraftFrame:IsShown() then return nil end
    local name, rank, maxRank
    if type(GetCraftDisplaySkillLine) == "function" then
        local ok, n, r, m = pcall(GetCraftDisplaySkillLine)
        if ok then name, rank, maxRank = n, r, m end
    end
    if (not name or name == "") and type(GetCraftName) == "function" then
        local ok, n = pcall(GetCraftName)
        if ok then name = n end
    end
    local normalized = NormalizeProfessionName(name)
    if not normalized then return nil end
    return normalized, tonumber(rank), tonumber(maxRank)
end

local function ExpandCollapsedHeaders(count, getInfo, expand, kindIndex, expandedIndex)
    if type(expand) ~= "function" then return end
    for i = (tonumber(count()) or 0), 1, -1 do
        local info = { pcall(getInfo, i) }
        if info[1] and info[kindIndex + 1] == "header" and not info[expandedIndex + 1] then
            pcall(expand, i)
        end
    end
end

local function GetPlayerProfessionSet()
    local out = {}
    local hasLiveSnapshot = false
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local count = select("#", GetProfessions())
        for i = 1, count do
            local idx = select(i, GetProfessions())
            if idx then
                local name = GetProfessionInfo(idx)
                if type(name) == "string" and name ~= "" then
                    hasLiveSnapshot = true
                end
                local normalized = NormalizeProfessionName(name)
                if normalized then
                    out[normalized] = true
                end
            end
        end
    end

    -- Classic fallback when GetProfessions() is unavailable/unreliable.
    if next(out) == nil and type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local numLinesRaw = GetNumSkillLines() or 0
        local numLines = tonumber(numLinesRaw) or 0
        for i = 1, numLines do
            local name, isHeader = GetSkillLineInfo(i)
            if name and not isHeader then
                if NormalizeProfessionName(name) or NON_CRAFTING_PROFESSIONS[name] then
                    hasLiveSnapshot = true
                end
                local normalized = NormalizeProfessionName(name)
                if normalized then
                    out[normalized] = true
                end
            end
        end
    end

    return out, hasLiveSnapshot
end

function MarketSync.RefreshKnownProfessionCache()
    local liveSet, hasLiveSnapshot = GetPlayerProfessionSet()
    local store = GetKnownProfessionStore()

    if hasLiveSnapshot then
        store.professions = {}
        for name in pairs(liveSet) do
            local normalized = NormalizeProfessionName(name)
            if normalized then
                store.professions[normalized] = true
            end
        end
        store.updatedAt = time()
    elseif type(store.professions) ~= "table" then
        store.professions = {}
    end

    return SetToSortedList(store.professions), tonumber(store.updatedAt) or 0
end

function MarketSync.GetCachedCraftingProfessions()
    local store = GetKnownProfessionStore()
    return SetToSortedList(store.professions), tonumber(store.updatedAt) or 0
end

local function CacheVendorSell(outputItemID, linkOrID)
    local _, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(linkOrID or outputItemID)
    local vSell = tonumber(sellPrice)
    if vSell and MarketSyncDB and MarketSyncDB.ItemInfoCache then
        MarketSyncDB.ItemInfoCache[outputItemID] = MarketSyncDB.ItemInfoCache[outputItemID] or {}
        MarketSyncDB.ItemInfoCache[outputItemID].sp = vSell
    end
    return vSell
end

-- Reads the Classic Craft window (Enchanting before Wrath). Enchant spells
-- have no item output, so only rods, oils, wands and similar items count.
local function ScanCurrentCraftRecipes()
    local professionName, rank, maxRank = GetOpenCraftProfessionName()
    if not professionName then return nil, {} end
    ExpandCollapsedHeaders(GetNumCrafts, GetCraftInfo, ExpandCraftSkillLine, 3, 5)

    local recipes, seen = {}, {}
    for i = 1, (tonumber(GetNumCrafts()) or 0) do
        local recipeName, _, craftType = GetCraftInfo(i)
        if recipeName and craftType ~= "header" then
            local outputLink = GetCraftItemLink(i)
            local outputItemID = ParseItemIDFromLink(outputLink)
            local mats = {}
            local reagentCount = (type(GetCraftNumReagents) == "function" and tonumber(GetCraftNumReagents(i))) or 0
            for r = 1, reagentCount do
                local reagentLink = type(GetCraftReagentItemLink) == "function" and GetCraftReagentItemLink(i, r) or nil
                local reagentItemID = ParseItemIDFromLink(reagentLink)
                local qty = 1
                if type(GetCraftReagentInfo) == "function" then
                    local _, _, numRequired = GetCraftReagentInfo(i, r)
                    qty = tonumber(numRequired) or 1
                end
                if reagentItemID then
                    mats[#mats + 1] = { itemID = reagentItemID, qty = math.max(1, math.floor(qty)) }
                end
            end
            if outputItemID and #mats > 0 then
                local dedupeKey = tostring(outputItemID) .. ":" .. tostring(recipeName)
                if not seen[dedupeKey] then
                    seen[dedupeKey] = true
                    recipes[#recipes + 1] = {
                        name = recipeName,
                        outputItemID = outputItemID,
                        outputQty = 1, outputQtyMin = 1, outputQtyMax = 1,
                        vendorSellPrice = CacheVendorSell(outputItemID, outputLink),
                        skillType = tostring(craftType or ""),
                        mats = mats,
                        recipeIndex = i,
                    }
                end
            end
        end
    end
    return professionName, recipes, rank, maxRank
end

local function GetOpenTradeSkillBaseProfessionID()
    if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and type(info) == "table" then
            return tonumber(info.parentProfessionID) or tonumber(info.professionID)
        end
    end
    return nil
end

local function IsLinkedOrGuildTradeSkill()
    if C_TradeSkillUI then
        if C_TradeSkillUI.IsTradeSkillLinked then
            local ok, linked = pcall(C_TradeSkillUI.IsTradeSkillLinked)
            if ok and linked then return true end
        end
        if C_TradeSkillUI.IsTradeSkillGuild then
            local ok, guild = pcall(C_TradeSkillUI.IsTradeSkillGuild)
            if ok and guild then return true end
        end
        if C_TradeSkillUI.IsNPCCrafting then
            local ok, npc = pcall(C_TradeSkillUI.IsNPCCrafting)
            if ok and npc then return true end
        end
        if C_TradeSkillUI.IsRuneforging then
            local ok, rune = pcall(C_TradeSkillUI.IsRuneforging)
            if ok and rune then return true end
        end
    end
    if type(IsTradeSkillLinked) == "function" then
        local ok, linked = pcall(IsTradeSkillLinked)
        if ok and linked then return true end
    end
    return false
end

local function IsModernTradeSkillUnfiltered()
    if not C_TradeSkillUI then return false end
    if C_TradeSkillUI.GetRecipeItemNameFilter then
        local ok, filter = pcall(C_TradeSkillUI.GetRecipeItemNameFilter)
        if ok and type(filter) == "string" and filter ~= "" then return false end
    end
    if C_TradeSkillUI.GetOnlyShowMakeableRecipes then
        local ok, only = pcall(C_TradeSkillUI.GetOnlyShowMakeableRecipes)
        if ok and only then return false end
    end
    if C_TradeSkillUI.GetOnlyShowSkillUpRecipes then
        local ok, only = pcall(C_TradeSkillUI.GetOnlyShowSkillUpRecipes)
        if ok and only then return false end
    end
    return true
end

local function ScanCurrentTradeSkillRecipes(source)
    if source == "craft" then
        return ScanCurrentCraftRecipes()
    end
    if not HasTradeSkillRecipeAPI() then
        if source == nil then return ScanCurrentCraftRecipes() end
        return nil, {}
    end
    if IsLinkedOrGuildTradeSkill() then
        return nil, {}
    end

    if HasModernTradeSkillAPI() then
        if C_TradeSkillUI.IsTradeSkillReady then
            local okReady, ready = pcall(C_TradeSkillUI.IsTradeSkillReady)
            if okReady and ready == false then
                return nil, {}
            end
        end
        if C_TradeSkillUI.IsDataSourceChanging then
            local okChanging, changing = pcall(C_TradeSkillUI.IsDataSourceChanging)
            if okChanging and changing == true then
                return nil, {}
            end
        end
    end

    local professionName = GetOpenTradeSkillProfessionName()
    if not professionName then
        if source == nil then return ScanCurrentCraftRecipes() end
        return nil, {}
    end
    local baseProfID = GetOpenTradeSkillBaseProfessionID()
    local skillRank, skillMax = GetOpenTradeSkillRank()

    local recipes = {}
    local seen = {}
    local isCompleteScan = false

    -- 1. Modern C_TradeSkillUI Path
    if HasModernTradeSkillAPI() then
        local recipeIDs = nil
        if C_TradeSkillUI.GetAllRecipeIDs then
            local okIDs, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
            if okIDs and type(ids) == "table" and #ids > 0 then
                recipeIDs = ids
                isCompleteScan = true
            end
        end
        if (not recipeIDs or #recipeIDs == 0) and C_TradeSkillUI.GetFilteredRecipeIDs then
            local okFiltered, ids = pcall(C_TradeSkillUI.GetFilteredRecipeIDs)
            if okFiltered and type(ids) == "table" and #ids > 0 then
                recipeIDs = ids
                isCompleteScan = IsModernTradeSkillUnfiltered()
            end
        end

        local foreignRecipeCount = 0
        for _, recipeID in ipairs(recipeIDs or {}) do
            local belongsToOtherProfession = false
            if C_TradeSkillUI.GetProfessionInfoByRecipeID then
                local okRP, rpInfo = pcall(C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
                if okRP and type(rpInfo) == "table" then
                    local rpRaw = tostring(rpInfo.parentProfessionName or rpInfo.professionName or rpInfo.name or "")
                    local rpNorm = NormalizeProfessionName(rpRaw)
                    if rpNorm and rpNorm ~= professionName then
                        belongsToOtherProfession = true
                    elseif not rpNorm and rpRaw ~= "" then
                        if rpRaw:find("Mining") or rpRaw:find("Smelting") or NON_CRAFTING_PROFESSIONS[rpRaw] then
                            belongsToOtherProfession = true
                        end
                    end
                    if not belongsToOtherProfession and baseProfID then
                        local rpParentID = tonumber(rpInfo.parentProfessionID)
                        local rpID = tonumber(rpInfo.professionID)
                        if rpParentID and rpParentID > 0 and rpParentID ~= baseProfID and rpID ~= baseProfID then
                            belongsToOtherProfession = true
                        elseif (not rpParentID or rpParentID == 0) and rpID and rpID > 0 and rpID ~= baseProfID then
                            belongsToOtherProfession = true
                        end
                    end
                end
            end

            if belongsToOtherProfession then
                foreignRecipeCount = foreignRecipeCount + 1
            else
            local recipeInfo = nil
            if C_TradeSkillUI.GetRecipeInfo then
                local okInfo, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
                if okInfo and type(info) == "table" then
                    recipeInfo = info
                end
            end

            -- Only include learned, non-disabled recipes
            local isLearned = (not recipeInfo) or (recipeInfo.learned == nil) or (recipeInfo.learned == true)
            local isDisabled = recipeInfo and recipeInfo.disabled

            if isLearned and not isDisabled then
                local recipeName = (recipeInfo and recipeInfo.name) or ("Recipe " .. tostring(recipeID))

                -- Output Item
                local outputLink = nil
                if C_TradeSkillUI.GetRecipeItemLink then
                    local okLink, link = pcall(C_TradeSkillUI.GetRecipeItemLink, recipeID)
                    if okLink then outputLink = link end
                end
                local outputItemID = ParseItemIDFromLink(outputLink)
                if not outputItemID and recipeInfo then
                    outputItemID = tonumber(recipeInfo.productID) or tonumber(recipeInfo.outputItemID)
                end

                -- Output Quantity
                local outputQtyMin = 1
                local outputQtyMax = 1
                if recipeInfo and recipeInfo.minMade and recipeInfo.maxMade then
                    outputQtyMin = tonumber(recipeInfo.minMade) or 1
                    outputQtyMax = tonumber(recipeInfo.maxMade) or outputQtyMin
                elseif C_TradeSkillUI.GetRecipeNumMade then
                    local okMade, qMin, qMax = pcall(C_TradeSkillUI.GetRecipeNumMade, recipeID)
                    if okMade and qMin then
                        outputQtyMin = tonumber(qMin) or 1
                        outputQtyMax = tonumber(qMax) or outputQtyMin
                    end
                end

                -- Reagents
                local mats = {}
                -- Try Schematic first
                if C_TradeSkillUI.GetRecipeSchematic then
                    local okSchematic, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
                    if okSchematic and type(schematic) == "table" then
                        if not outputItemID and schematic.outputItemID and tonumber(schematic.outputItemID) > 0 then
                            outputItemID = tonumber(schematic.outputItemID)
                        end
                        if schematic.quantityMin and schematic.quantityMax then
                            outputQtyMin = tonumber(schematic.quantityMin) or outputQtyMin
                            outputQtyMax = tonumber(schematic.quantityMax) or outputQtyMax
                        end
                        if type(schematic.reagentSlotSchematics) == "table" then
                            for _, slot in ipairs(schematic.reagentSlotSchematics) do
                                local reqQty = tonumber(slot.quantityRequired) or 1
                                if type(slot.reagents) == "table" and #slot.reagents > 0 then
                                    local firstReagent = slot.reagents[1]
                                    local rItemID = firstReagent and tonumber(firstReagent.itemID)
                                    if rItemID and rItemID > 0 then
                                        mats[#mats + 1] = {
                                            itemID = rItemID,
                                            qty = math.max(1, math.floor(reqQty)),
                                        }
                                    end
                                end
                            end
                        end
                    end
                end

                -- Fallback to GetRecipeNumReagents / GetRecipeReagentInfo
                if #mats == 0 and C_TradeSkillUI.GetRecipeNumReagents then
                    local okNum, numReagents = pcall(C_TradeSkillUI.GetRecipeNumReagents, recipeID)
                    if okNum and type(numReagents) == "number" and numReagents > 0 then
                        for r = 1, numReagents do
                            local rLink = nil
                            if C_TradeSkillUI.GetRecipeReagentItemLink then
                                local okRLink, link = pcall(C_TradeSkillUI.GetRecipeReagentItemLink, recipeID, r)
                                if okRLink then rLink = link end
                            end
                            local rItemID = ParseItemIDFromLink(rLink)
                            local qty = 1
                            if C_TradeSkillUI.GetRecipeReagentInfo then
                                local okRInfo, _, _, reqCount = pcall(C_TradeSkillUI.GetRecipeReagentInfo, recipeID, r)
                                if okRInfo and reqCount then
                                    qty = tonumber(reqCount) or 1
                                end
                            end
                            if rItemID then
                                mats[#mats + 1] = {
                                    itemID = rItemID,
                                    qty = math.max(1, math.floor(tonumber(qty) or 1)),
                                }
                            end
                        end
                    end
                end

                outputQtyMin = math.max(1, math.floor(tonumber(outputQtyMin) or 1))
                outputQtyMax = math.max(outputQtyMin, math.floor(tonumber(outputQtyMax) or outputQtyMin))
                local outputQty = (outputQtyMin + outputQtyMax) / 2

                if outputItemID and #mats > 0 then
                    local dedupeKey = tostring(outputItemID) .. ":" .. tostring(recipeName)
                    if not seen[dedupeKey] then
                        seen[dedupeKey] = true
                        local _, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(outputItemID)
                        local vSell = tonumber(sellPrice)
                        if vSell and MarketSyncDB and MarketSyncDB.ItemInfoCache then
                            MarketSyncDB.ItemInfoCache[outputItemID] = MarketSyncDB.ItemInfoCache[outputItemID] or {}
                            MarketSyncDB.ItemInfoCache[outputItemID].sp = vSell
                        end
                        recipes[#recipes + 1] = {
                            name = recipeName,
                            outputItemID = outputItemID,
                            outputQty = outputQty,
                            outputQtyMin = outputQtyMin,
                            outputQtyMax = outputQtyMax,
                            vendorSellPrice = vSell,
                            skillType = tostring(recipeInfo and (recipeInfo.relativeDifficulty or recipeInfo.difficulty) or ""),
                            numSkillUps = tonumber(recipeInfo and recipeInfo.numSkillUps) or 1,
                            mats = mats,
                            recipeIndex = recipeID,
                        }
                    end
                end
            end
            end
        end

        -- If every recipe returned belonged to a different profession, GetAllRecipeIDs()
        -- was still serving stale data from the previously open profession window.
        if foreignRecipeCount > 0 and #recipes == 0 then
            return nil, {}
        end

    -- 2. Legacy GetTradeSkillInfo Path
    elseif HasLegacyTradeSkillAPI() then
        -- Collapsed categories hide their recipes from GetNumTradeSkills.
        ExpandCollapsedHeaders(GetNumTradeSkills, GetTradeSkillInfo, ExpandTradeSkillSubClass, 2, 4)
        local numSkillsRaw = (GetNumTradeSkills and GetNumTradeSkills()) or 0
        local numSkills = tonumber(numSkillsRaw) or 0
        for i = 1, numSkills do
            local recipeName, skillType, _, _, _, numSkillUps = GetTradeSkillInfo(i)
            if recipeName and skillType ~= "header" and skillType ~= "subheader" then
                local outputLink = GetTradeSkillItemLink and GetTradeSkillItemLink(i) or nil
                local outputItemID = ParseItemIDFromLink(outputLink)
                local outputQtyMinRaw, outputQtyMaxRaw = 1, 1
                if GetTradeSkillNumMade then
                    outputQtyMinRaw, outputQtyMaxRaw = GetTradeSkillNumMade(i)
                end
                local outputQtyMin = math.max(1, math.floor(tonumber(outputQtyMinRaw) or 1))
                local outputQtyMax = math.max(outputQtyMin, math.floor(tonumber(outputQtyMaxRaw) or outputQtyMin))
                local outputQty = (outputQtyMin + outputQtyMax) / 2

                local mats = {}
                local reagentCountRaw = (GetTradeSkillNumReagents and GetTradeSkillNumReagents(i)) or 0
                local reagentCount = tonumber(reagentCountRaw) or 0
                for r = 1, reagentCount do
                    local reagentLink = GetTradeSkillReagentItemLink and GetTradeSkillReagentItemLink(i, r) or nil
                    local reagentItemID = ParseItemIDFromLink(reagentLink)

                    local qty = 1
                    if GetTradeSkillReagentInfo then
                        local _, _, numRequired = GetTradeSkillReagentInfo(i, r)
                        qty = tonumber(numRequired) or qty
                    elseif GetTradeSkillReagentCount then
                        local qtyRaw = GetTradeSkillReagentCount(i, r)
                        qty = tonumber(qtyRaw) or qty
                    end

                    if reagentItemID then
                        mats[#mats + 1] = {
                            itemID = reagentItemID,
                            qty = math.max(1, math.floor(tonumber(qty) or 1)),
                        }
                    end
                end

                if outputItemID and #mats > 0 then
                    local dedupeKey = tostring(outputItemID) .. ":" .. tostring(recipeName)
                    if not seen[dedupeKey] then
                        seen[dedupeKey] = true
                        local _, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(outputLink or outputItemID)
                        local vSell = tonumber(sellPrice)
                        if vSell and MarketSyncDB and MarketSyncDB.ItemInfoCache then
                            MarketSyncDB.ItemInfoCache[outputItemID] = MarketSyncDB.ItemInfoCache[outputItemID] or {}
                            MarketSyncDB.ItemInfoCache[outputItemID].sp = vSell
                        end
                        recipes[#recipes + 1] = {
                            name = recipeName,
                            outputItemID = outputItemID,
                            outputQty = outputQty,
                            outputQtyMin = outputQtyMin,
                            outputQtyMax = outputQtyMax,
                            vendorSellPrice = vSell,
                            skillType = tostring(skillType or ""),
                            numSkillUps = tonumber(numSkillUps),
                            mats = mats,
                            recipeIndex = i,
                        }
                    end
                end
            end
        end
    end

    return tostring(professionName), recipes, skillRank, skillMax, isCompleteScan
end

local scanInProgress = false
local announcedScans = {}

-- source: "craft" (Craft window), "trade" (trade-skill window) or nil (either).
-- Opening a profession expands its collapsed headers, and expanding them fires CRAFT_UPDATE or
-- TRADE_SKILL_UPDATE again, which would start another scan. Those events arrive after the scan has
-- returned, so the in-progress flag alone does not stop the loop. A short per-source+profession
-- debounce stops event loops without blocking rapid switching between different professions.
local SCAN_DEBOUNCE_SECONDS = 2
local lastScanAt = {}

function MarketSync.RefreshKnownCraftingRecipes(source, force)
    if scanInProgress then return false end
    local now = type(GetTime) == "function" and GetTime() or nil
    local sourceKey = source or "unknown"
    local openProf = (source == "craft" and GetOpenCraftProfessionName())
        or GetOpenTradeSkillProfessionName()
        or (source == nil and GetOpenCraftProfessionName())
    local debounceKey = sourceKey .. ":" .. tostring(openProf or "none")
    if not force and now and openProf and lastScanAt[debounceKey] and now - lastScanAt[debounceKey] < SCAN_DEBOUNCE_SECONDS then
        return false
    end
    scanInProgress = true
    local ok, professionName, recipes, rank, maxRank, isCompleteScan = pcall(ScanCurrentTradeSkillRecipes, source)
    scanInProgress = false
    MarketSync.RefreshKnownProfessionCache()

    if not ok or not professionName then
        return false
    end
    if now then
        lastScanAt[sourceKey .. ":" .. tostring(professionName)] = now
    end

    local store = GetKnownCraftingStore()
    store.__clientExpansion = CLIENT_EXPANSION_LEVEL
    store.__faction = type(UnitFactionGroup) == "function" and UnitFactionGroup("player") or nil

    -- Prune any stray cached professions this character does not actually know
    -- (for example, an Enchanting profession previously captured from a chat link).
    local liveSet, hasLiveSnapshot = GetPlayerProfessionSet()
    if hasLiveSnapshot then
        for cachedName, payload in pairs(store) do
            if type(cachedName) == "string" and cachedName:sub(1, 2) ~= "__" and type(payload) == "table" then
                local norm = NormalizeProfessionName(cachedName)
                if norm and not liveSet[norm] and norm ~= professionName then
                    store[cachedName] = nil
                end
            end
        end
    end

    -- Legacy and filtered scans can miss recipes hidden by search text or
    -- "Have Materials", so they merge with prior saved recipes. Complete,
    -- unfiltered C_TradeSkillUI scans are authoritative and replace the saved
    -- list so any stale/cross-profession entries self-heal.
    local previous = store[professionName]
    local merged, index, added = {}, {}, 0
    local hadPrevious = type(previous) == "table"
        and tonumber(previous.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION
        and type(previous.recipes) == "table"
    local prevCount = hadPrevious and #previous.recipes or 0
    local replacePrevious = isCompleteScan and #(recipes or {}) > 0
    local function Key(r) return tostring(r.outputItemID) .. ":" .. tostring(r.name) end
    local prevKeys = {}
    if hadPrevious then
        for _, r in ipairs(previous.recipes) do
            if type(r) == "table" then
                prevKeys[Key(r)] = true
                if not replacePrevious and not index[Key(r)] then
                    merged[#merged + 1] = r
                    index[Key(r)] = #merged
                end
            end
        end
    end
    for _, r in ipairs(recipes or {}) do
        local k = Key(r)
        local at = index[k]
        if at then
            merged[at] = r
        else
            merged[#merged + 1] = r
            index[k] = #merged
            if not prevKeys[k] then
                added = added + 1
            end
        end
    end
    if not hadPrevious then added = #merged end
    local removed = replacePrevious and math.max(0, prevCount - #merged) or 0

    store[professionName] = {
        cacheVersion = CRAFT_RECIPE_CACHE_VERSION,
        updatedAt = time(),
        recipes = merged,
        skillRank = rank or (hadPrevious and previous.skillRank) or nil,
        skillMax = maxRank or (hadPrevious and previous.skillMax) or nil,
        lastSeen = #(recipes or {}),
        lastAdded = added,
        scanVerified = replacePrevious or nil,
    }
    if professionName == "First Aid (Health)" then
        store["First Aid"] = store[professionName]
    end

    -- One confirmation per profession per session, and again whenever a
    -- later scan finds new recipes or self-heals stale/leaked entries.
    if #merged > 0 and (not announcedScans[professionName] or added > 0 or removed > 0)
        and MarketSync.OnProfessionScanned then
        announcedScans[professionName] = true
        pcall(MarketSync.OnProfessionScanned, professionName, #merged, hadPrevious and added or 0, source)
    end
    return #merged > 0
end

function MarketSync.ClearKnownCraftingRecipes(characterKey)
    local currentKey = GetCraftingCharacterKey()
    local targetKey = characterKey or currentKey
    if not targetKey then return false end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    local byChar = (realmDB and realmDB.KnownCraftingRecipesByCharacter)
        or (MarketSyncDB and MarketSyncDB.KnownCraftingRecipesByCharacter)
    if type(byChar) == "table" then
        byChar[targetKey] = {
            __cacheVersion = CRAFT_RECIPE_CACHE_VERSION,
            __clientExpansion = CLIENT_EXPANSION_LEVEL,
            __faction = type(UnitFactionGroup) == "function" and UnitFactionGroup("player") or nil,
        }
    end
    if not characterKey or characterKey == currentKey then
        lastScanAt = {}
        announcedScans = {}
    end
    if MarketSync.RefreshProcessingProfessionPanels then
        pcall(MarketSync.RefreshProcessingProfessionPanels)
    end
    return true
end

function MarketSync.IsProfessionResyncInProgress()
    return false
end

local function BuildProfessionResyncQueue()
    local out = {}
    local seen = {}

    local function Add(name)
        local prof = NormalizeProfessionName(name)
        if not prof or seen[prof] then
            return
        end
        seen[prof] = true
        out[#out + 1] = prof
    end

    local liveSet, hasLiveSnapshot = GetPlayerProfessionSet()
    if hasLiveSnapshot then
        for prof in pairs(liveSet) do Add(prof) end
    else
        -- Only trust the saved list when the client cannot report professions.
        -- A character may have unlearned a profession since recipes were cached.
        local cached = MarketSync.GetCachedCraftingProfessions and MarketSync.GetCachedCraftingProfessions() or {}
        for _, prof in ipairs(cached) do Add(prof) end
    end

    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

local function CountIndexedResyncProfessions(queue)
    local store = GetKnownCraftingStore()
    local indexed = 0
    local missing = {}

    for _, prof in ipairs(queue or {}) do
        local cached = store[prof] or (prof == "First Aid (Health)" and store["First Aid"])
        if type(cached) == "table"
            and tonumber(cached.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION
            and type(cached.recipes) == "table"
            and #cached.recipes > 0 then
            indexed = indexed + 1
        else
            missing[#missing + 1] = prof
        end
    end

    return indexed, missing
end

function MarketSync.ResyncProfessionCache(onComplete)
    local callback = (type(onComplete) == "function") and onComplete or nil
    MarketSync.RefreshKnownProfessionCache()

    local queue = BuildProfessionResyncQueue()
    if #queue == 0 then
        local msg = "No crafting professions detected. Open your Skills window and click Resync again."
        if callback then
            pcall(callback, false, msg, 0, 0)
        end
        return false, msg
    end

    -- Protected spell-cast APIs cannot be safely invoked from addon timers.
    -- Resync now captures whichever profession window is currently open.
    local scannedNow = 0
    local openProfession = GetOpenTradeSkillProfessionName() or GetOpenCraftProfessionName()
    if openProfession and IsCraftingProfessionName(openProfession) then
        local ok, refreshed = pcall(MarketSync.RefreshKnownCraftingRecipes, nil, true)
        if ok and refreshed == true then
            scannedNow = 1
        end
    end

    local indexed, missing = CountIndexedResyncProfessions(queue)
    local success = indexed >= #queue
    local msg

    if success then
        msg = string.format("Profession cache ready: %d/%d indexed.", indexed, #queue)
    elseif scannedNow > 0 then
        local nextProf = missing[1] or "another profession"
        msg = string.format("Indexed %d/%d. Open %s and click Resync again.", indexed, #queue, tostring(nextProf))
    else
        local nextProf = missing[1] or "a crafting profession"
        msg = string.format("Open %s and click Resync while its profession window is visible.", tostring(nextProf))
    end

    if callback then
        pcall(callback, success, msg, indexed, #queue)
    end

    return success, msg, #queue
end

local GATHERING_PROFESSIONS = { Mining = true, Herbalism = true, Skinning = true, Fishing = true }
local STALE_SCAN_SECONDS = 7 * 86400

-- Live skill ranks for the current character, keyed by normalized name.
local function GetLiveProfessionRanks()
    local out = {}
    local function Add(name, rank, maxRank)
        if type(name) ~= "string" or name == "" then return end
        local normalized = NormalizeProfessionName(name)
        if normalized then
            out[normalized] = { rank = tonumber(rank), max = tonumber(maxRank) }
        elseif GATHERING_PROFESSIONS[name] then
            out[name] = { rank = tonumber(rank), max = tonumber(maxRank), gathering = true }
        end
    end
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local indexes = { GetProfessions() }
        for i = 1, select("#", GetProfessions()) do
            local idx = indexes[i]
            if idx then
                local name, _, rank, maxRank = GetProfessionInfo(idx)
                Add(name, rank, maxRank)
            end
        end
    end
    if next(out) == nil and type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        for i = 1, (tonumber(GetNumSkillLines()) or 0) do
            local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
            if name and not isHeader then Add(name, rank, maxRank) end
        end
    end
    return out
end

local function DisplayProfessionName(name)
    if name == "First Aid (Health)" then return "First Aid" end
    return name
end

-- One row per profession for a character, saying whether MarketSync has its
-- recipes and what the player should do next.
-- state: "ready" | "stale" | "missing" | "gathering"
function MarketSync.GetProfessionScanStatus(characterKey)
    local currentKey = GetCraftingCharacterKey()
    local isCurrent = not characterKey or characterKey == currentKey
    local store = GetKnownCraftingStore(isCurrent and nil or characterKey)
    local live = isCurrent and GetLiveProfessionRanks() or {}
    local names, seen = {}, {}
    local function Add(name)
        if name and not seen[name] then seen[name] = true; names[#names + 1] = name end
    end
    for name in pairs(live) do Add(name) end
    if not isCurrent or next(live) == nil then
        for name, payload in pairs(store) do
            if type(name) == "string" and name ~= "First Aid" and type(payload) == "table"
                and type(payload.recipes) == "table" then
                Add(NormalizeProfessionName(name) or name)
            end
        end
        if isCurrent then
            for _, name in ipairs(SetToSortedList(GetKnownProfessionStore().professions)) do Add(name) end
        end
    end

    local now = time()
    local rows = {}
    for _, name in ipairs(names) do
        local liveInfo = live[name] or {}
        local row = {
            name = name,
            label = DisplayProfessionName(name),
            rank = liveInfo.rank,
            maxRank = liveInfo.max,
            isCurrent = isCurrent,
        }
        if liveInfo.gathering or GATHERING_PROFESSIONS[name] then
            row.state = "gathering"
            row.hint = (name == "Mining") and "Smelting shows under Process" or "Gathering skill"
        else
            local payload = store[name] or (name == "First Aid (Health)" and store["First Aid"])
            local valid = type(payload) == "table"
                and tonumber(payload.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION
                and type(payload.recipes) == "table" and #payload.recipes > 0
            row.usesCraftWindow = name == "Enchanting" and HasCraftAPI()
            if not valid then
                row.state = "missing"
                row.recipes = 0
                row.hint = isCurrent and ("Open " .. row.label .. " to scan")
                    or "Log in on this character and open it"
            else
                row.recipes = #payload.recipes
                row.updatedAt = tonumber(payload.updatedAt) or 0
                row.scannedRank = tonumber(payload.skillRank)
                if not row.rank then row.rank = row.scannedRank end
                local rankUp = isCurrent and liveInfo.rank and row.scannedRank
                    and liveInfo.rank > row.scannedRank
                local hasExtraLegacy = (not payload.scanVerified)
                    and tonumber(payload.lastSeen) and tonumber(payload.lastSeen) > 0
                    and #payload.recipes > tonumber(payload.lastSeen)
                if rankUp then
                    row.state = "stale"
                    row.hint = string.format("Skill went up since the scan (%d to %d). Reopen it to refresh.",
                        row.scannedRank, liveInfo.rank)
                elseif hasExtraLegacy then
                    row.state = "stale"
                    row.hint = isCurrent and "Extra cached recipes detected. Reopen it to clean up."
                        or "Extra cached recipes detected. Log in and reopen it."
                elseif row.updatedAt > 0 and (now - row.updatedAt) > STALE_SCAN_SECONDS then
                    row.state = "stale"
                    row.hint = isCurrent and "Scanned over a week ago. Reopen it to refresh."
                        or "Scanned over a week ago. Log in on this character to refresh."
                else
                    row.state = "ready"
                    row.hint = "Up to date"
                end
            end
        end
        rows[#rows + 1] = row
    end
    local order = { missing = 1, stale = 2, ready = 3, gathering = 4 }
    table.sort(rows, function(a, b)
        if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
        return a.label < b.label
    end)
    return rows
end

-- Counts for the header line: crafting professions ready vs needing a scan.
function MarketSync.GetProfessionScanSummary(characterKey)
    local ready, needs = 0, 0
    for _, row in ipairs(MarketSync.GetProfessionScanStatus(characterKey)) do
        if row.state == "ready" then ready = ready + 1
        elseif row.state == "missing" or row.state == "stale" then needs = needs + 1 end
    end
    return ready, needs
end

local HEALTH_POTION_IDS = {
    [118] = true,    -- Minor Healing Potion
    [858] = true,    -- Lesser Healing Potion
    [929] = true,    -- Healing Potion
    [1710] = true,   -- Greater Healing Potion
    [3928] = true,   -- Superior Healing Potion
    [13446] = true,  -- Major Healing Potion
    [22829] = true,  -- Super Healing Potion
    [33447] = true,  -- Runic Healing Potion
    [18253] = true,  -- Major Rejuvenation Potion
    [22850] = true,  -- Powerful Rejuvenation Potion
    [34440] = true,  -- Mad Alchemist's Potion
    [40067] = true,  -- Potion of Nightmares
    [40077] = true,  -- Crazy Alchemist's Potion
}

local function IsHealthConsumableRecipe(recipe)
    if not recipe then return false end
    if recipe.outputItemID and HEALTH_POTION_IDS[recipe.outputItemID] then
        return true
    end
    local name = string.lower(tostring(recipe.name or ""))
    if name:find("healing potion")
        or name:find("health potion")
        or name:find("rejuvenation potion")
        or name:find("restorative potion")
        or name:find("healing draught") then
        return true
    end
    return false
end

local function CraftRecipeKey(recipe)
    local parts = { tostring(recipe.outputItemID), tostring(recipe.outputQty or 1) }
    for _, mat in ipairs(recipe.mats or {}) do
        parts[#parts + 1] = tostring(mat.itemID) .. "x" .. tostring(mat.qty or 1)
    end
    return table.concat(parts, ":")
end

local function GetRecipesForProfession(professionName, characterKey)
    local prof = professionName and tostring(professionName) or nil
    if not prof or prof == "" then return {} end

    local normalized = NormalizeProfessionName(prof) or prof
    local store = GetKnownCraftingStore(characterKey)
    if not IsCompatibleCraftingStore(store) then return {} end
    local out = {}
    local seen = {}

    local function AddRecipe(r)
        if type(r) ~= "table" or not r.outputItemID or not r.mats or #r.mats == 0 then
            return
        end
        local key = CraftRecipeKey(r)
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = r
        end
    end

    -- Special secondary consolidation: First Aid (Health) combines First Aid bandages with Health Potions
    if normalized == "First Aid (Health)" or normalized == "First Aid" then
        -- 1. Scanned First Aid recipes from character
        local cachedFA = store["First Aid (Health)"] or store["First Aid"]
        if cachedFA and tonumber(cachedFA.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION and type(cachedFA.recipes) == "table" then
            for _, r in ipairs(cachedFA.recipes) do
                AddRecipe(r)
            end
        end

        -- 2. Scanned health potions from character's Alchemy (if character knows Alchemy)
        local cachedAlch = store["Alchemy"]
        if cachedAlch and tonumber(cachedAlch.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION and type(cachedAlch.recipes) == "table" then
            for _, r in ipairs(cachedAlch.recipes) do
                if IsHealthConsumableRecipe(r) then
                    AddRecipe(r)
                end
            end
        end

        return out
    end

    -- Standard profession path:
    local cached = store[normalized] or store[prof]
    if cached
        and tonumber(cached.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION
        and type(cached.recipes) == "table"
        and #cached.recipes > 0 then
        return cached.recipes
    end

    -- Static recipes are not proof that this character learned them.
    return {}
end

function MarketSync.GetCraftRecipeCount(professionName, characterKey)
    if professionName == "ALL" then
        local total = 0
        local seen = {}
        for _, name in ipairs(MarketSync.GetProcessingProfessions(characterKey)) do
            for _, recipe in ipairs(GetRecipesForProfession(name, characterKey)) do
                local key = CraftRecipeKey(recipe)
                if not seen[key] then
                    seen[key] = true
                    total = total + 1
                end
            end
        end
        return total
    end
    local recipes = GetRecipesForProfession(professionName, characterKey)
    return #recipes
end

local function GetItemName(itemID)
    if not itemID then return nil end
    local name, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(itemID)
    if name and MarketSyncDB and MarketSyncDB.ItemInfoCache then
        MarketSyncDB.ItemInfoCache[itemID] = MarketSyncDB.ItemInfoCache[itemID] or {}
        MarketSyncDB.ItemInfoCache[itemID].n = name
        if tonumber(sellPrice) ~= nil then
            MarketSyncDB.ItemInfoCache[itemID].sp = tonumber(sellPrice)
        end
        return name
    end
    local cached = MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[itemID]
    return cached and cached.n or nil
end

function MarketSync.GetVendorSellPrice(itemID, cacheOnly)
    local id = tonumber(itemID)
    if not id or id <= 0 then return nil end
    local cached = MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[id]
    if cached and cached.sp ~= nil then
        return tonumber(cached.sp) or 0
    end
    if cacheOnly then return nil end
    local name, _, _, _, _, _, _, _, _, _, sellPrice = SafeGetItemInfo(id)
    if name then
        local sp = tonumber(sellPrice) or 0
        if MarketSyncDB and MarketSyncDB.ItemInfoCache then
            MarketSyncDB.ItemInfoCache[id] = MarketSyncDB.ItemInfoCache[id] or {}
            MarketSyncDB.ItemInfoCache[id].n = MarketSyncDB.ItemInfoCache[id].n or name
            MarketSyncDB.ItemInfoCache[id].sp = sp
        end
        return sp
    end
    return nil
end

local function GetPriceByItemID(itemID)
    if not itemID then return nil end
    if MarketSync.GetAuctionPrice then
        local p = MarketSync.GetAuctionPrice(itemID)
        if p and p > 0 then return p end
    end
    if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
        return nil
    end
    local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, CALLER_ID, itemID)
    if ok and type(price) == "number" and price > 0 then
        return price
    end
    return nil
end

local function GetAgeByItemID(itemID)
    if not itemID then return nil end
    if MarketSync.GetAuctionAge then
        local a = MarketSync.GetAuctionAge(itemID)
        if a and a >= 0 then return a end
    end
    if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
        return nil
    end

    local ok, age = pcall(Auctionator.API.v1.GetAuctionAgeByItemID, CALLER_ID, tonumber(itemID))
    if ok and type(age) == "number" and age >= 0 then
        return age
    end
    return nil
end

local function GetPriceInfoByItemID(itemID)
    local price = GetPriceByItemID(itemID)
    local age = GetAgeByItemID(itemID)
    local stale = (type(age) == "number" and age > STALE_PRICE_DAYS) or false
    return price, age, stale
end

-- Broad Processing searches operate on the completed Browse index, never on
-- Auctionator's raw database or uncached item IDs. The caller can yield while
-- collecting this compact item-ID view so large scans do not block a frame.
function MarketSync.BuildProcessingCacheSnapshot(yieldStep)
    local personal, guild
    if MarketSync.GetProcessingIndexSources then
        personal, guild = MarketSync.GetProcessingIndexSources()
    end
    if not personal then return nil end

    local prices = {}
    local processed = 0
    local function AddIndex(index)
        for _, entry in pairs(index or {}) do
            local id = type(entry) == "table" and tonumber(entry.itemID)
            local price = type(entry) == "table" and tonumber(entry.price)
            if id and id > 0 and price and price > 0 then
                local previous = prices[id]
                -- Prefer the newest known observation, not a stale bargain from
                -- another source. Only compare prices when freshness is equal.
                local age = tonumber(entry.age) or math.huge
                local previousAge = previous and (tonumber(previous.age) or math.huge)
                local stamp = tonumber(entry.exactTime) or 0
                local previousStamp = previous and (tonumber(previous.exactTime) or 0)
                if not previous or age < previousAge
                    or (age == previousAge and stamp > previousStamp)
                    or (age == previousAge and stamp == previousStamp and price < previous.price) then
                    prices[id] = entry
                end
            end
            processed = processed + 1
            if yieldStep and processed % 250 == 0 then yieldStep(processed) end
        end
    end
    AddIndex(personal)
    AddIndex(guild)
    return { prices = prices, indexedRows = processed }
end

-- The snapshot only holds items the Browse index has resolved, and an item
-- whose name the client has not cached yet is still "pending" there even
-- though it has a scanned price. When a search asks for the price of one
-- specific item (a recipe output, material or target), fall back to the scan
-- data itself (the same lookup the crafting window uses) so a priced item is
-- never reported as having no price. Broad searches still only walk the
-- snapshot, and each miss is looked up once per snapshot. No item requests are
-- made; the name comes from the saved item cache when it is there.
local function RawPriceEntry(snapshot, itemID)
    local id = tonumber(itemID)
    if not id then return nil end
    local memo = snapshot and snapshot.rawPrices
    if snapshot and not memo then
        memo = {}
        snapshot.rawPrices = memo
    end
    if memo and memo[id] ~= nil then return memo[id] or nil end
    local price, age = GetPriceInfoByItemID(id)
    local entry
    if price and price > 0 then
        local cached = MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[id]
        entry = { itemID = id, price = price, age = age,
            name = cached and cached.n or ("Item " .. id), fromScanData = true }
    end
    if memo then memo[id] = entry or false end
    return entry
end

function MarketSync.GetProcessingPriceEntry(snapshot, itemID)
    local entry = snapshot and snapshot.prices and snapshot.prices[tonumber(itemID)]
    return entry or RawPriceEntry(snapshot, itemID)
end

local function GetCachedPriceInfo(snapshot, itemID)
    local entry = MarketSync.GetProcessingPriceEntry(snapshot, itemID)
    if not entry then return nil, nil, false end
    local age = tonumber(entry.age)
    return tonumber(entry.price), age, age and age > STALE_PRICE_DAYS or false
end

local function GetCachedName(snapshot, itemID)
    local entry = MarketSync.GetProcessingPriceEntry(snapshot, itemID)
    return (entry and entry.name) or ("Item " .. tostring(itemID))
end

local function GetCachedVendorPrice(itemID)
    local id = tonumber(itemID)
    if not id then return nil end
    local static = MarketSync.VendorPrices and MarketSync.VendorPrices[id]
    if static then return static end
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    return realmDB and realmDB.VendorPrices and realmDB.VendorPrices[id] or nil
end

-- Estimate the disenchant EV for a generic item of given quality / ilvl / slot.
-- Returns expected main-AH proceeds after the sale cut, stale, missing-price
-- count, possible outcomes, and priced low/high proceeds.
local function EstimateDisenchantEV(quality, itemLevel, classOrWeapon, itemID, priceLookup)
    local classID = tonumber(classOrWeapon)
    if not classID then classID = classOrWeapon and 2 or 4 end
    local drops = GetDisenchantDropList(quality, itemLevel, classID)
    if #drops == 0 then return nil, false, 0, nil, false, drops end

    local directGross = 0
    local hasAnyPrice = false
    local anyStale = false
    local missingCount = 0
    local lowestGross, highestGross
    for _, drop in ipairs(drops) do
        local price, _, stale = (priceLookup or GetPriceInfoByItemID)(drop.itemID)
        if price and price > 0 then
            directGross = directGross + (price * drop.expected)
            hasAnyPrice = true
            if stale then anyStale = true end
            for _, outcome in ipairs(drop.outcomes or {}) do
                local value = price * outcome.quantity
                if not lowestGross or value < lowestGross then lowestGross = value end
                if not highestGross or value > highestGross then highestGross = value end
            end
        else
            missingCount = missingCount + 1
        end
    end

    -- The EV and range must use the same outcome table and the same prices.
    -- An external EV may describe different expansion-specific odds.
    local grossValue = hasAnyPrice and directGross or nil
    if not grossValue or grossValue <= 0 then
        return nil, anyStale, missingCount, nil, missingCount > 0, drops, nil, nil
    end
    if missingCount > 0 then lowestGross, highestGross = nil, nil end
    return math.floor(NetMainAuctionValue(grossValue)), anyStale, missingCount,
        grossValue, missingCount > 0, drops,
        lowestGross and math.floor(NetMainAuctionValue(lowestGross)) or nil,
        highestGross and math.floor(NetMainAuctionValue(highestGross)) or nil
end

-- Forever has its own disenchant odds, which MarketSync does not have yet; its
-- estimates come from the Classic/TBC table. On Forever, disenchant values are a
-- Beta feature: hidden unless the player turns on "Forever disenchant values".
MarketSync.FOREVER_DISENCHANT_NOTE = "Beta: Forever uses its own disenchant table, which MarketSync does not have yet, so these values are estimates."
function MarketSync.IsDisenchantApproximate()
    return MarketSync.GetClientFlavor ~= nil and MarketSync.GetClientFlavor() == "forever"
end

-- True when disenchant values may be shown: always outside Forever, and on
-- Forever only with the Beta setting on.
function MarketSync.AreDisenchantValuesShown()
    if not MarketSync.IsDisenchantApproximate() then return true end
    return MarketSyncDB ~= nil and MarketSyncDB.EnableForeverDisenchantBeta == true
end

-- Public API for UI or other modules; retain the existing positional returns.
function MarketSync.EstimateDisenchantEV(quality, itemLevel, classOrWeapon, itemID)
    return EstimateDisenchantEV(quality, itemLevel, classOrWeapon, itemID)
end

local function ExpectedYield(y)
    if type(y) == "table" and tonumber(y.expected) then
        return math.max(0, tonumber(y.expected) or 0)
    end
    local minV = tonumber(y.min) or 0
    local maxV = tonumber(y.max) or minV
    local prob = tonumber(y.prob) or 0
    return ((minV + maxV) / 2) * prob
end

local function FormatExpectedQuantity(value)
    local amount = math.max(0, tonumber(value) or 0)
    if amount < 0.1 then return string.format("%.3f", amount) end
    if amount < 1 then return string.format("%.2f", amount) end
    return string.format("%.1f", amount)
end

local function CalculateInputEV(inputItemID, def, priceLookup)
    local grossEV = 0
    local hasAnyPrice = false
    local hasStaleOutput = false
    local missingOutputs = 0
    for _, y in ipairs(def.yields or {}) do
        local outPrice, _, outStale = (priceLookup or GetPriceInfoByItemID)(y.itemID)
        if outPrice and outPrice > 0 then
            hasAnyPrice = true
            grossEV = grossEV + (ExpectedYield(y) * outPrice)
            if outStale then
                hasStaleOutput = true
            end
        else
            missingOutputs = missingOutputs + 1
        end
    end
    if not hasAnyPrice then
        return nil, hasStaleOutput, missingOutputs, nil, missingOutputs > 0
    end
    return NetMainAuctionValue(grossEV), hasStaleOutput, missingOutputs, grossEV, missingOutputs > 0
end

function MarketSync.GetProcessingTargets()
    local seen = {}
    local out = {}

    -- Prospect / Mill yield targets
    for _, def in pairs(MarketSync.ProcessingData or {}) do
        if IsProcessTypeSupported(def.type) then
            for _, y in ipairs(def.yields or {}) do
                if y.itemID and not seen[y.itemID] then
                    seen[y.itemID] = true
                    table.insert(out, {
                        itemID = y.itemID,
                        name = GetItemName(y.itemID) or ("Item " .. tostring(y.itemID)),
                    })
                end
            end
        end
    end

    -- Disenchant output materials (dusts, essences, shards, crystals)
    if IsProcessTypeSupported("DISENCHANT") then
        for _, id in ipairs(GetAllDisenchantOutputIDs()) do
            if not seen[id] then
                seen[id] = true
                table.insert(out, {
                    itemID = id,
                    name = GetItemName(id) or ("Item " .. tostring(id)),
                })
            end
        end
    end

    table.sort(out, function(a, b)
        local na = string.lower(a.name or "")
        local nb = string.lower(b.name or "")
        if na == nb then
            return (tonumber(a.itemID) or 0) < (tonumber(b.itemID) or 0)
        end
        return na < nb
    end)
    return out
end

function MarketSync.GetProcessingCraftingCharacters()
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or nil
    local currentKey = GetCraftingCharacterKey()
    local out = { { key = currentKey, isCurrent = true } }
    local seen = { [currentKey] = true }
    for charKey, store in pairs(realmDB and realmDB.KnownCraftingRecipesByCharacter or {}) do
        if type(charKey) == "string" and not seen[charKey]
            and IsCompatibleCraftingStore(store) then
            local latest, hasRecipes = 0, false
            for _, payload in pairs(store) do
                if type(payload) == "table" and type(payload.recipes) == "table" and #payload.recipes > 0 then
                    hasRecipes = true
                    latest = math.max(latest, tonumber(payload.updatedAt) or 0)
                end
            end
            if hasRecipes then
                out[#out + 1] = {
                    key = charKey,
                    isCurrent = false,
                    updatedAt = latest,
                    scopeKnown = store.__clientExpansion ~= nil and store.__faction ~= nil,
                }
                seen[charKey] = true
            end
        end
    end
    table.sort(out, function(a, b)
        if a.isCurrent ~= b.isCurrent then return a.isCurrent end
        return a.key < b.key
    end)
    return out
end

function MarketSync.GetProcessingProfessions(characterKey)
    local isCurrent = not characterKey or characterKey == GetCraftingCharacterKey()
    if not isCurrent and not IsCompatibleCraftingStore(GetKnownCraftingStore(characterKey)) then
        return {}
    end
    if isCurrent then MarketSync.RefreshKnownCraftingRecipes() end
    local playerProfSet, hasLiveSnapshot = {}, false
    if isCurrent then
        playerProfSet, hasLiveSnapshot = GetPlayerProfessionSet()
    end
    local cachedProfessions = isCurrent and MarketSync.RefreshKnownProfessionCache()
        or SetToSortedList(GetKnownProfessionStore(characterKey).professions)
    local knownProfessionSet = {}

    for name in pairs(playerProfSet) do
        local normalized = NormalizeProfessionName(name)
        if normalized then
            knownProfessionSet[normalized] = true
        end
    end
    if not hasLiveSnapshot then
        for _, name in ipairs(cachedProfessions or {}) do
            local normalized = NormalizeProfessionName(name)
            if normalized then
                knownProfessionSet[normalized] = true
            end
        end
    end
    local knownRecipeStore = GetKnownCraftingStore(characterKey)
    if not hasLiveSnapshot then
        for name, payload in pairs(knownRecipeStore) do
            if type(name) == "string" and type(payload) == "table"
                and tonumber(payload.cacheVersion) == CRAFT_RECIPE_CACHE_VERSION
                and type(payload.recipes) == "table" and #payload.recipes > 0 then
                local normalized = NormalizeProfessionName(name)
                if normalized then knownProfessionSet[normalized] = true end
            end
        end
    end

    if knownProfessionSet["First Aid"] then
        knownProfessionSet["First Aid (Health)"] = true
        knownProfessionSet["First Aid"] = nil
    end

    local hasKnownProfs = next(knownProfessionSet) ~= nil
    local out = {}
    local seen = {}

    local function AddProfessionIfEligible(name)
        local prof = NormalizeProfessionName(name) or tostring(name or "")
        if prof == "" then return end
        if prof == "First Aid" then prof = "First Aid (Health)" end
        if seen[prof] then return end
        if (hasLiveSnapshot or hasKnownProfs) and not knownProfessionSet[prof] then
            return
        end
        local knownRecipes = MarketSync.GetCraftRecipeCount(prof, characterKey)
        if knownRecipes > 0 or (hasKnownProfs and knownProfessionSet[prof] and IsCraftingProfessionName(prof)) then
            seen[prof] = true
            out[#out + 1] = prof
        end
    end

    for name in pairs(knownProfessionSet) do
        AddProfessionIfEligible(name)
    end

    for name, payload in pairs(knownRecipeStore) do
        if type(name) == "string" and type(payload) == "table" then
            AddProfessionIfEligible(name)
        end
    end

    table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
    return out
end

function MarketSync.GetProcessingStaleThresholdDays()
    return STALE_PRICE_DAYS
end

local function GetProcessingCustomSelectionStore()
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or nil
    if not realmDB then return {} end
    if not realmDB.ProcessingCustomSelections then
        realmDB.ProcessingCustomSelections = {}
    end
    return realmDB.ProcessingCustomSelections
end

local function NormalizeSelectionMode(mode)
    local v = tostring(mode or ""):lower()
    if v == "target" or v == "process" or v == "craft" then
        return v
    end
    return "target"
end

local function NormalizeProcessType(value)
    if value == nil then return nil end
    local v = tostring(value):upper()
    if v == "" or v == "ALL" then return nil end
    if IsProcessTypeSupported(v) then
        return v
    end
    return nil
end

function MarketSync.ListProcessingCustomSelections()
    local store = GetProcessingCustomSelectionStore()
    local out = {}
    for _, entry in ipairs(store) do
        if type(entry) == "table" and entry.id and entry.name then
            out[#out + 1] = {
                id = entry.id,
                name = entry.name,
                mode = NormalizeSelectionMode(entry.mode),
                targetItemID = tonumber(entry.targetItemID),
                processType = NormalizeProcessType(entry.processType),
                profession = entry.profession and tostring(entry.profession) or nil,
                marginPct = tonumber(entry.marginPct) or 0,
                minCraftMarginGold = tonumber(entry.minCraftMarginGold) or 0,
            }
        end
    end

    table.sort(out, function(a, b)
        local na = string.lower(a.name or "")
        local nb = string.lower(b.name or "")
        if na == nb then
            return tostring(a.id) < tostring(b.id)
        end
        return na < nb
    end)
    return out
end

function MarketSync.UpsertProcessingCustomSelection(selection)
    if type(selection) ~= "table" then return nil, "Invalid selection payload" end

    local name = tostring(selection.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then
        return nil, "Selection name is required"
    end

    local store = GetProcessingCustomSelectionStore()
    local id = selection.id
    if not id or id == "" then
        id = tostring(time()) .. "-" .. tostring(math.random(1000, 9999))
    end

    local payload = {
        id = id,
        name = name,
        mode = NormalizeSelectionMode(selection.mode),
        targetItemID = tonumber(selection.targetItemID),
        processType = NormalizeProcessType(selection.processType),
        profession = selection.profession and tostring(selection.profession) or nil,
        marginPct = tonumber(selection.marginPct) or 0,
        minCraftMarginGold = tonumber(selection.minCraftMarginGold) or 0,
    }
    if type(selection.filters) == "table" then
        local f = selection.filters
        payload.filters = {
            onlyProfitable = f.onlyProfitable == true,
            hideStale = f.hideStale == true,
            madeBy = NormalizeProcessType(f.madeBy),
            minLevel = tonumber(f.minLevel),
            maxLevel = tonumber(f.maxLevel),
        }
    end

    for i, existing in ipairs(store) do
        if existing and existing.id == id then
            store[i] = payload
            return payload
        end
    end

    table.insert(store, payload)
    return payload
end

function MarketSync.DeleteProcessingCustomSelection(selectionID)
    local id = selectionID and tostring(selectionID) or nil
    if not id or id == "" then return false end
    local store = GetProcessingCustomSelectionStore()
    for i, existing in ipairs(store) do
        if existing and tostring(existing.id) == id then
            table.remove(store, i)
            return true
        end
    end
    return false
end

local function GetProcessingCraftSetStore()
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB() or nil
    if not realmDB then return {} end
    if type(realmDB.ProcessingCraftSets) ~= "table" then
        realmDB.ProcessingCraftSets = {}
    end
    return realmDB.ProcessingCraftSets
end

local function NormalizeCraftSetItems(items)
    local out, seen = {}, {}
    for _, value in ipairs(type(items) == "table" and items or {}) do
        local id = tonumber(value)
        if id and id > 0 and id == math.floor(id) and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    table.sort(out)
    return out
end

local function NormalizeCraftSetRecipes(recipes, itemIDs)
    local result, allowed = {}, {}
    for _, id in ipairs(itemIDs or {}) do allowed[id] = true end
    for key, recipe in pairs(type(recipes) == "table" and recipes or {}) do
        local id = tonumber(key)
        if id and allowed[id] and type(recipe) == "table" and type(recipe.mats) == "table"
            and tonumber(recipe.clientExpansion) == CLIENT_EXPANSION_LEVEL then
            local mats = {}
            for _, mat in ipairs(recipe.mats) do
                local matID, qty = tonumber(mat.itemID), tonumber(mat.qty)
                if matID and qty and matID > 0 and qty > 0 then
                    mats[#mats + 1] = { itemID = matID, qty = qty }
                end
            end
            if #mats > 0 then
                local qMin = math.max(1, math.floor(tonumber(recipe.outputQtyMin) or tonumber(recipe.outputQty) or 1))
                local qMax = math.max(qMin, math.floor(tonumber(recipe.outputQtyMax) or tonumber(recipe.outputQty) or qMin))
                local qAvg = tonumber(recipe.outputQty)
                if not qAvg or qAvg <= 0 then qAvg = (qMin + qMax) / 2 end
                result[id] = { outputItemID = id, name = recipe.name,
                    outputQty = math.max(1, qAvg), outputQtyMin = qMin, outputQtyMax = qMax,
                    mats = mats, clientExpansion = CLIENT_EXPANSION_LEVEL }
            end
        end
    end
    return result
end

function MarketSync.SnapshotCraftRecipe(recipe)
    if type(recipe) ~= "table" or not tonumber(recipe.outputItemID) then return nil end
    local id = tonumber(recipe.outputItemID)
    return NormalizeCraftSetRecipes({ [id] = {
        outputItemID = id, name = recipe.name, outputQty = recipe.outputQty,
        outputQtyMin = recipe.outputQtyMin, outputQtyMax = recipe.outputQtyMax,
        mats = recipe.mats, clientExpansion = CLIENT_EXPANSION_LEVEL,
    } }, { id })[id]
end

function MarketSync.ListProcessingCraftSets()
    local out = {}
    for _, entry in ipairs(GetProcessingCraftSetStore()) do
        if type(entry) == "table" and type(entry.name) == "string" then
            local items = NormalizeCraftSetItems(entry.itemIDs)
            out[#out + 1] = { name = entry.name, itemIDs = items, checked = entry.checked or {},
                choices = entry.choices or {}, selectedBuys = entry.selectedBuys or {},
                quantities = entry.quantities or {}, recipes = NormalizeCraftSetRecipes(entry.recipes, items) }
        end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

function MarketSync.UpsertProcessingCraftSet(name, itemIDs, checked, choices, selectedBuys, quantities, recipes)
    local cleanName = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local items = NormalizeCraftSetItems(itemIDs)
    if cleanName == "" then return nil, "List name is required" end
    local store = GetProcessingCraftSetStore()
    local payload = { name = cleanName, itemIDs = items, checked = {} }
    for index, entry in ipairs(store) do
        if type(entry) == "table" and tostring(entry.name or ""):lower() == cleanName:lower() then
            local states = type(checked) == "table" and checked or entry.checked or {}
            for itemID, value in pairs(states) do
                local id = tonumber(itemID)
                if id and id > 0 and value == true then payload.checked[id] = true end
            end
            payload.choices = type(choices) == "table" and choices or entry.choices or {}
            payload.selectedBuys = type(selectedBuys) == "table" and selectedBuys or entry.selectedBuys or {}
            payload.quantities = type(quantities) == "table" and quantities or entry.quantities or {}
            payload.recipes = NormalizeCraftSetRecipes(type(recipes) == "table" and recipes or entry.recipes, items)
            store[index] = payload
            return payload
        end
    end
    payload.choices = type(choices) == "table" and choices or {}
    payload.selectedBuys = type(selectedBuys) == "table" and selectedBuys or {}
    payload.quantities = type(quantities) == "table" and quantities or {}
    payload.recipes = NormalizeCraftSetRecipes(recipes, items)
    if type(checked) == "table" then
        for itemID, value in pairs(checked) do
            local id = tonumber(itemID)
            if id and id > 0 and value == true then payload.checked[id] = true end
        end
    end
    store[#store + 1] = payload
    return payload
end

function MarketSync.SaveCraftRequest(listName, recipeOrItemID, options)
    local supplied = type(recipeOrItemID) == "table" and recipeOrItemID.mats and recipeOrItemID or nil
    local id = supplied and tonumber(supplied.outputItemID) or tonumber(recipeOrItemID)
    if not id then return nil, "Invalid crafted item" end
    local list
    for _, candidate in ipairs(MarketSync.ListProcessingCraftSets()) do
        if candidate.name == listName then list = candidate; break end
    end
    list = list or { name = listName or "Crafts", itemIDs = {}, checked = {},
        choices = {}, selectedBuys = {}, quantities = {}, recipes = {} }
    local recipe = supplied or (list.recipes and list.recipes[id]) or MarketSync.GetRecipeForOutput(id)
    if not recipe then return nil, "No known recipe for this item. Open its profession first." end
    local snapshot = MarketSync.SnapshotCraftRecipe(recipe)
    if not snapshot then return nil, "Recipe has no usable reagent data" end
    list.recipes = list.recipes or {}
    list.recipes[id] = snapshot
    local found = false
    for _, existing in ipairs(list.itemIDs) do if existing == id then found = true; break end end
    if not found then list.itemIDs[#list.itemIDs + 1] = id end
    options = type(options) == "table" and options or {}
    for key, value in pairs(options.choices or {}) do list.choices[key] = value end
    for key, value in pairs(options.selectedBuys or {}) do list.selectedBuys[key] = value end
    if options.quantity then
        list.quantities[id] = math.max(1, math.min(999, math.floor(tonumber(options.quantity) or 1)))
    end
    return MarketSync.UpsertProcessingCraftSet(list.name, list.itemIDs, list.checked,
        list.choices, list.selectedBuys, list.quantities, list.recipes)
end

function MarketSync.DeleteProcessingCraftSet(name)
    local key = tostring(name or ""):lower()
    for index, entry in ipairs(GetProcessingCraftSetStore()) do
        if type(entry) == "table" and tostring(entry.name or ""):lower() == key then
            table.remove(GetProcessingCraftSetStore(), index)
            return true
        end
    end
    return false
end

function MarketSync.HasProcessingDefinitionForTarget(targetItemID)
    local tid = tonumber(targetItemID)
    if not tid or tid <= 0 then return false end

    for _, def in pairs(MarketSync.ProcessingData or {}) do
        if IsProcessTypeSupported(def.type) then
            for _, y in ipairs(def.yields or {}) do
                if tonumber(y.itemID) == tid then
                    return true
                end
            end
        end
    end

    if IsProcessTypeSupported("DISENCHANT") then
        for _, id in ipairs(GetAllDisenchantOutputIDs()) do
            if id == tid then
                return true
            end
        end
    end

    return false
end

function MarketSync.FindArbitrageByTarget(targetItemID, marginPercent, snapshot, yieldStep)
    snapshot = snapshot or MarketSync.BuildProcessingCacheSnapshot(yieldStep)
    if not snapshot then return {} end
    local targetPrice, targetAge, targetStale = GetCachedPriceInfo(snapshot, targetItemID)
    if not targetPrice or targetPrice <= 0 then
        return {}
    end

    local margin = tonumber(marginPercent) or 0
    local marginMult = math.max(0, 1 - (margin / 100))
    local results = {}

    -- 1. Prospect / Mill sources from ProcessingData
    for inputItemID, def in pairs(MarketSync.ProcessingData or {}) do
        if IsProcessTypeSupported(def.type) then
            local expectedTarget = 0
            for _, y in ipairs(def.yields or {}) do
                if tonumber(y.itemID) == tonumber(targetItemID) then
                    expectedTarget = expectedTarget + ExpectedYield(y)
                end
            end
            if expectedTarget > 0 and snapshot.prices[tonumber(inputItemID)] then
                local stackSize = tonumber(def.stackSize) or 1
                local grossTargetValuePerAction = targetPrice * expectedTarget
                local netTargetValuePerAction = NetMainAuctionValue(grossTargetValuePerAction)
                local maxBuyPerStack = netTargetValuePerAction * marginMult
                local maxBuyPerUnit = math.floor(maxBuyPerStack / math.max(1, stackSize))
                local livePrice, liveAge, liveStale = GetCachedPriceInfo(snapshot, inputItemID)
                livePrice = livePrice or 0
                table.insert(results, {
                    inputItemID = inputItemID,
                    inputName = GetCachedName(snapshot, inputItemID),
                    processType = def.type,
                    stackSize = stackSize,
                    targetItemID = targetItemID,
                    targetName = GetCachedName(snapshot, targetItemID),
                    targetPrice = targetPrice,
                    targetAge = targetAge,
                    targetStale = targetStale,
                    expectedTarget = expectedTarget,
                    grossEVPerAction = math.floor(grossTargetValuePerAction),
                    evPerAction = math.floor(netTargetValuePerAction),
                    evPerUnit = math.floor(netTargetValuePerAction / math.max(1, stackSize)),
                    ahCutPercent = MAIN_AH_CUT_PERCENT,
                    maxBuyPerUnit = maxBuyPerUnit,
                    maxBuyPerStack = math.floor(maxBuyPerStack),
                    livePrice = livePrice,
                    liveAge = liveAge,
                    liveStale = liveStale,
                    profitable = (livePrice > 0 and livePrice <= maxBuyPerUnit),
                })
            end
        end
    end

    -- 2. Disenchant sources
    if IsProcessTypeSupported("DISENCHANT") then
        local tid = tonumber(targetItemID)
        if tid then
            local examined = 0
            for itemID, entry in pairs(snapshot.prices) do
                local quality, ilvl, classID, name =
                    tonumber(entry.rarity), tonumber(entry.ilvl), tonumber(entry.classID), entry.name
                if quality and quality >= 2 and quality <= 4 and (classID == 2 or classID == 4) and ilvl and ilvl > 0 then
                    local expectedQty = 0
                    for _, drop in ipairs(GetDisenchantDropList(quality, ilvl, classID)) do
                        if drop.itemID == tid then
                            expectedQty = expectedQty + drop.expected
                        end
                    end
                    if expectedQty > 0 then
                        local grossTargetValue = targetPrice * expectedQty
                        local netTargetValue = NetMainAuctionValue(grossTargetValue)
                        local maxBuy = math.floor(netTargetValue * marginMult)
                        local livePrice, liveAge, liveStale = GetCachedPriceInfo(snapshot, itemID)
                        livePrice = livePrice or 0
                        if livePrice > 0 then
                            table.insert(results, {
                                inputItemID = tonumber(itemID),
                                inputName = name or ("Item " .. tostring(itemID)),
                                processType = "DISENCHANT",
                                stackSize = 1,
                                targetItemID = targetItemID,
                                targetName = GetCachedName(snapshot, targetItemID),
                                targetPrice = targetPrice,
                                targetAge = targetAge,
                                targetStale = targetStale,
                                expectedTarget = expectedQty,
                                grossEVPerAction = math.floor(grossTargetValue),
                                evPerAction = math.floor(netTargetValue),
                                evPerUnit = math.floor(netTargetValue),
                                ahCutPercent = MAIN_AH_CUT_PERCENT,
                                maxBuyPerUnit = maxBuy,
                                maxBuyPerStack = maxBuy,
                                livePrice = livePrice,
                                liveAge = liveAge,
                                liveStale = liveStale,
                                profitable = (livePrice <= maxBuy),
                            })
                        end
                    end
                end
                examined = examined + 1
                if yieldStep and examined % 100 == 0 then yieldStep(examined) end
            end
        end
    end

    table.sort(results, function(a, b)
        if (a.profitable and not b.profitable) then return true end
        if (b.profitable and not a.profitable) then return false end
        return (a.maxBuyPerUnit or 0) > (b.maxBuyPerUnit or 0)
    end)

    return results
end

function MarketSync.FindArbitrageByProcess(processType, marginPercent, snapshot, yieldStep)
    local requestedProcess = processType and tostring(processType):upper() or nil
    local normalizedProcess = NormalizeProcessType(processType)
    if requestedProcess and requestedProcess ~= "" and requestedProcess ~= "ALL" and not normalizedProcess then
        return {}
    end
    processType = normalizedProcess
    snapshot = snapshot or MarketSync.BuildProcessingCacheSnapshot(yieldStep)
    if not snapshot then return {} end
    local function CachedPrice(itemID) return GetCachedPriceInfo(snapshot, itemID) end

    local margin = tonumber(marginPercent) or 0
    local marginMult = math.max(0, 1 - (margin / 100))
    local results = {}

    -- 1. Prospect / Mill entries from ProcessingData (unchanged)
    for inputItemID, def in pairs(MarketSync.ProcessingData or {}) do
        if IsProcessTypeSupported(def.type) and (not processType or def.type == processType)
            and snapshot.prices[tonumber(inputItemID)] then
            local evPerAction, evStale, missingOutputs, grossEVPerAction, partialEV =
                CalculateInputEV(inputItemID, def, CachedPrice)
            if evPerAction and evPerAction > 0 then
                local stackSize = tonumber(def.stackSize) or 1
                local evPerUnit = evPerAction / math.max(1, stackSize)
                local maxBuyPerUnit = math.floor(evPerUnit * marginMult)
                local livePrice, liveAge, liveStale = CachedPrice(inputItemID)
                livePrice = livePrice or 0
                table.insert(results, {
                    inputItemID = inputItemID,
                    inputName = GetCachedName(snapshot, inputItemID),
                    processType = def.type,
                    stackSize = stackSize,
                    evPerAction = math.floor(evPerAction),
                    grossEVPerAction = math.floor(grossEVPerAction or 0),
                    evPerUnit = math.floor(evPerUnit),
                    ahCutPercent = MAIN_AH_CUT_PERCENT,
                    evStale = evStale,
                    missingOutputs = missingOutputs,
                    partialEV = partialEV,
                    maxBuyPerUnit = maxBuyPerUnit,
                    livePrice = livePrice,
                    liveAge = liveAge,
                    liveStale = liveStale,
                    profitable = (livePrice > 0 and livePrice <= maxBuyPerUnit),
                })
            end
        end
    end

    -- 2. Disenchant entries
    if IsProcessTypeSupported("DISENCHANT") and (not processType or processType == "DISENCHANT") then
        local examined = 0
        for itemID, entry in pairs(snapshot.prices) do
            local quality, ilvl, classID, name =
                tonumber(entry.rarity), tonumber(entry.ilvl), tonumber(entry.classID), entry.name
            if quality and quality >= 2 and quality <= 4 and (classID == 2 or classID == 4) and ilvl and ilvl > 0 then
                local deEV, deStale, deMissing, deGross, dePartial, deDrops, deLow, deHigh =
                    EstimateDisenchantEV(quality, ilvl, classID, itemID, CachedPrice)

                if deEV and deEV > 0 then
                    local maxBuyPerUnit = math.floor(deEV * marginMult)
                    local livePrice, liveAge, liveStale = CachedPrice(itemID)
                    livePrice = livePrice or 0

                    if livePrice > 0 then
                        table.insert(results, {
                            inputItemID = tonumber(itemID),
                            inputName = name or ("Item " .. tostring(itemID)),
                            processType = "DISENCHANT",
                            stackSize = 1,
                            evPerAction = deEV,
                            grossEVPerAction = math.floor(tonumber(deGross) or 0),
                            evPerUnit = deEV,
                            ahCutPercent = MAIN_AH_CUT_PERCENT,
                            evStale = deStale,
                            missingOutputs = deMissing,
                            partialEV = dePartial,
                            lowNetPerAction = deLow,
                            highNetPerAction = deHigh,
                            disenchantDrops = deDrops,
                            disenchantItemLevel = ilvl,
                            maxBuyPerUnit = maxBuyPerUnit,
                            livePrice = livePrice,
                            liveAge = liveAge,
                            liveStale = liveStale,
                            profitable = (livePrice <= maxBuyPerUnit),
                        })
                    end
                end
            end
            examined = examined + 1
            if yieldStep and examined % 100 == 0 then yieldStep(examined) end
        end
    end

    table.sort(results, function(a, b)
        if (a.profitable and not b.profitable) then return true end
        if (b.profitable and not a.profitable) then return false end
        return (a.evPerUnit or 0) > (b.evPerUnit or 0)
    end)
    return results
end

local function BuildAuctionatorSearchString(name, maxPrice, quantity)
    if not name or name == "" then
        return nil
    end

    local term = {
        searchString = name,
        isExact = true,
    }
    if tonumber(maxPrice) and tonumber(maxPrice) > 0 then
        term.maxPrice = math.floor(tonumber(maxPrice))
    end
    if tonumber(quantity) and tonumber(quantity) > 0 then
        term.quantity = math.floor(tonumber(quantity))
    end

    local okConv, searchString = pcall(Auctionator.API.v1.ConvertToSearchString, CALLER_ID, term)
    if okConv and type(searchString) == "string" and searchString ~= "" then
        return searchString
    end

    return '"' .. name .. '"'
end

function MarketSync.ExportArbitrageToAuctionator(results, listName)
    if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
        return false, "Auctionator API unavailable"
    end
    if not results or #results == 0 then
        return false, "No results to export"
    end

    local exportName = listName or ("MarketSync Arbitrage " .. date("%m/%d %H:%M"))
    local searchStrings = {}
    local seenInput = {}

    for _, r in ipairs(results) do
        if r.inputItemID and not seenInput[r.inputItemID] and (r.maxBuyPerUnit or 0) > 0 then
            seenInput[r.inputItemID] = true
            local name = GetItemName(r.inputItemID)
            if name then
                local searchString = BuildAuctionatorSearchString(name, math.max(1, math.floor(r.maxBuyPerUnit)))
                if searchString then
                    table.insert(searchStrings, searchString)
                end
            end
        end
    end

    if #searchStrings == 0 then
        return false, "No valid export entries"
    end

    local okCreate, err = pcall(Auctionator.API.v1.CreateShoppingList, CALLER_ID, exportName, searchStrings)
    if not okCreate then
        return false, tostring(err)
    end
    return true, #searchStrings
end

function MarketSync.FindProfitableCrafts(professionName, minMarginCopper, characterKey, outputItemSet,
                                         snapshot, yieldStep)
    local recipeEntries = {}
    local seen = {}
    local professions = professionName == "ALL" and MarketSync.GetProcessingProfessions(characterKey) or { professionName }
    for _, profession in ipairs(professions) do
        for _, recipe in ipairs(GetRecipesForProfession(profession, characterKey)) do
            local key = CraftRecipeKey(recipe)
            if not seen[key] and (not outputItemSet or outputItemSet[tonumber(recipe.outputItemID)]) then
                seen[key] = true
                recipeEntries[#recipeEntries + 1] = { recipe = recipe, profession = profession }
            end
        end
    end

    local minMargin = tonumber(minMarginCopper) or 0
    local out = {}
    local priceLookup = snapshot and function(id) return GetCachedPriceInfo(snapshot, id) end
        or GetPriceInfoByItemID

    for index, entry in ipairs(recipeEntries) do
        local recipe = entry.recipe
        local outputPrice, outputAge, outputStale = priceLookup(recipe.outputItemID)
        outputPrice = outputPrice or 0
        local craftCost = 0
        local hasMissingMat = false
        local hasMissing = outputPrice <= 0
        local hasStaleMat = false
        local matsDetailed = {}
        for _, mat in ipairs(recipe.mats or {}) do
            local matPrice, matAge, matStale = priceLookup(mat.itemID)
            local vendorPrice
            if snapshot then
                vendorPrice = GetCachedVendorPrice(mat.itemID)
            else
                vendorPrice = MarketSync.GetVendorPrice(mat.itemID)
            end
            if vendorPrice and vendorPrice > 0 and (not matPrice or matPrice <= 0 or vendorPrice <= matPrice) then
                matPrice, matAge, matStale = vendorPrice, nil, false
            end
            local qty = tonumber(mat.qty) or 1
            if matPrice and matPrice > 0 then
                craftCost = craftCost + (matPrice * qty)
            else
                hasMissingMat = true
                hasMissing = true
            end
            matsDetailed[#matsDetailed + 1] = {
                itemID = mat.itemID,
                qty = qty,
                price = matPrice,
                age = matAge,
                stale = matStale,
            }
            if matStale then hasStaleMat = true end
        end
        local outputQty = math.max(1, tonumber(recipe.outputQty) or 1)
        local outputQtyMin = math.max(1, tonumber(recipe.outputQtyMin) or outputQty)
        local outputQtyMax = math.max(outputQtyMin, tonumber(recipe.outputQtyMax) or outputQty)
        local revenueExpected = outputPrice > 0 and math.floor(NetMainAuctionValue(outputPrice * outputQty)) or nil
        local revenueMin = outputPrice > 0 and math.floor(NetMainAuctionValue(outputPrice * outputQtyMin)) or nil
        local revenueMax = outputPrice > 0 and math.floor(NetMainAuctionValue(outputPrice * outputQtyMax)) or nil

        -- Vendor Shuffle (0% AH cut, unlimited instant liquidity at any merchant)
        local vendorUnitPrice = tonumber(recipe.vendorSellPrice)
        if vendorUnitPrice == nil and MarketSync.GetVendorSellPrice then
            vendorUnitPrice = MarketSync.GetVendorSellPrice(recipe.outputItemID, snapshot ~= nil)
        end
        vendorUnitPrice = tonumber(vendorUnitPrice) or 0
        local vendorRevenueExpected = vendorUnitPrice > 0 and math.floor(vendorUnitPrice * outputQty) or nil
        local vendorRevenueMin = vendorUnitPrice > 0 and math.floor(vendorUnitPrice * outputQtyMin) or nil
        local vendorRevenueMax = vendorUnitPrice > 0 and math.floor(vendorUnitPrice * outputQtyMax) or nil
        local vendorMarginMin = (not hasMissingMat and vendorRevenueMin) and (vendorRevenueMin - craftCost) or nil
        local vendorMarginExpected = (not hasMissingMat and vendorRevenueExpected) and (vendorRevenueExpected - craftCost) or nil
        local vendorMarginMax = (not hasMissingMat and vendorRevenueMax) and (vendorRevenueMax - craftCost) or nil
        local vendorRevenue = vendorRevenueMin or vendorRevenueExpected
        local vendorMargin = vendorMarginMin or vendorMarginExpected
        local vendorMaxCraftCost = vendorRevenue and math.max(0, vendorRevenue - minMargin) or nil
        local vendorMatCapScale = (vendorMaxCraftCost and craftCost > 0) and (vendorMaxCraftCost / craftCost) or nil

        -- Under-promise & over-deliver: conservative baseline uses outputQtyMin
        local marginMin = not hasMissing and (revenueMin - craftCost) or nil
        local marginExpected = not hasMissing and (revenueExpected - craftCost) or nil
        local marginMax = not hasMissing and (revenueMax - craftCost) or nil

        local revenue = revenueMin or revenueExpected
        local margin = marginMin or marginExpected
        local maxCraftCost = revenue and math.max(0, revenue - minMargin) or nil
        local matCapScale = (maxCraftCost and craftCost > 0) and (maxCraftCost / craftCost) or nil
        if matCapScale or vendorMatCapScale then
            for _, matInfo in ipairs(matsDetailed) do
                if matInfo.price and matInfo.price > 0 then
                    if matCapScale then
                        matInfo.capPrice = math.max(1, math.floor(matInfo.price * matCapScale))
                    end
                    if vendorMatCapScale then
                        matInfo.vendorCapPrice = math.max(1, math.floor(matInfo.price * vendorMatCapScale))
                    end
                end
            end
        end
        table.insert(out, {
            craftingCharacter = characterKey or GetCraftingCharacterKey(),
            profession = entry.profession,
            recipeName = recipe.name or ("Item " .. tostring(recipe.outputItemID)),
            outputItemID = recipe.outputItemID,
            outputName = snapshot and GetCachedName(snapshot, recipe.outputItemID)
                or GetItemName(recipe.outputItemID) or ("Item " .. tostring(recipe.outputItemID)),
            skillType = recipe.skillType,
            numSkillUps = recipe.numSkillUps,
            recipeIndex = recipe.recipeIndex,
            outputUnitPrice = outputPrice,
            outputQty = outputQty,
            outputQtyMin = outputQtyMin,
            outputQtyMax = outputQtyMax,
            ahCutPercent = MAIN_AH_CUT_PERCENT,
            craftCost = craftCost,
            revenue = revenue,
            revenueMin = revenueMin,
            revenueExpected = revenueExpected,
            revenueMax = revenueMax,
            margin = margin,
            marginMin = marginMin,
            marginExpected = marginExpected,
            marginMax = marginMax,
            hasMissingPrice = hasMissing,
            hasMissingMatPrice = hasMissingMat,
            meetsMargin = margin and (margin >= minMargin) or false,
            vendorUnitPrice = vendorUnitPrice,
            vendorRevenue = vendorRevenue,
            vendorRevenueMin = vendorRevenueMin,
            vendorRevenueExpected = vendorRevenueExpected,
            vendorRevenueMax = vendorRevenueMax,
            vendorMargin = vendorMargin,
            vendorMarginMin = vendorMarginMin,
            vendorMarginExpected = vendorMarginExpected,
            vendorMarginMax = vendorMarginMax,
            vendorMeetsMargin = vendorMargin and (vendorMargin >= minMargin) or false,
            vendorMaxCraftCost = vendorMaxCraftCost,
            outputAge = outputAge,
            outputStale = outputStale,
            hasStaleMat = hasStaleMat,
            maxCraftCost = maxCraftCost,
            matCapScale = matCapScale,
            matsDetailed = matsDetailed,
            mats = recipe.mats,
        })
        if yieldStep and index % 50 == 0 then yieldStep(index) end
    end

    table.sort(out, function(a, b)
        if a.hasMissingPrice ~= b.hasMissingPrice then return not a.hasMissingPrice end
        return (a.margin or 0) > (b.margin or 0)
    end)
    return out
end

function MarketSync.ExportCraftMatsToAuctionator(craftResults, listName)
    if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
        return false, "Auctionator API unavailable"
    end
    if not craftResults or #craftResults == 0 then
        return false, "No craft data to export"
    end

    local mats = {}
    for _, c in ipairs(craftResults) do
        local matList = c.matsDetailed or c.mats or {}
        for _, mat in ipairs(matList) do
            if mat.itemID then
                local rec = mats[mat.itemID]
                if not rec then
                    rec = { itemID = mat.itemID, qty = 0, maxPrice = nil }
                    mats[mat.itemID] = rec
                end
                rec.qty = rec.qty + (tonumber(mat.qty) or 1)

                local cap = tonumber(mat.capPrice) or tonumber(mat.price) or GetPriceByItemID(mat.itemID)
                if cap and cap > 0 then
                    if not rec.maxPrice then
                        rec.maxPrice = math.floor(cap)
                    else
                        rec.maxPrice = math.min(rec.maxPrice, math.floor(cap))
                    end
                end
            end
        end
    end

    local searchStrings = {}
    for itemID, matInfo in pairs(mats) do
        local name = GetItemName(itemID)
        if name then
            local searchString = BuildAuctionatorSearchString(name, matInfo.maxPrice, matInfo.qty)
            if searchString then
                table.insert(searchStrings, searchString)
            end
        end
    end

    if #searchStrings == 0 then
        return false, "No materials resolved for export"
    end

    local exportName = listName or ("MarketSync Craft Mats " .. date("%m/%d %H:%M"))
    local okCreate, err = pcall(Auctionator.API.v1.CreateShoppingList, CALLER_ID, exportName, searchStrings)
    if not okCreate then
        return false, tostring(err)
    end

    return true, #searchStrings
end

-- ================================================================
-- VENDOR REAGENTS & INTERMEDIATE RECIPES
-- ================================================================

-- Static table of common fixed-price vendor reagents (prices in copper)
MarketSync.VendorPrices = {
    -- Vials & Containers
    [3371]  = 40,     -- Empty Vial
    [3372]  = 300,    -- Leaded Vial
    [8925]  = 4000,   -- Crystal Vial
    [22849] = 16000,  -- Fel Glass Vial
    [39684] = 10000,  -- Imbued Vial
    -- Threads
    [2320]  = 10,     -- Coarse Thread
    [2321]  = 100,    -- Fine Thread
    [4291]  = 5000,   -- Silken Thread
    [8343]  = 2000,   -- Heavy Silken Thread
    [14341] = 5000,   -- Rune Thread
    [21892] = 30000,  -- Eternium Thread
    [44703] = 50000,  -- Frost Thread
    -- Dyes & Bleach (Tailoring / Leatherworking)
    [2324]  = 25,     -- Bleach
    [2325]  = 1000,   -- Black Dye
    [2604]  = 50,     -- Red Dye
    [2605]  = 100,    -- Green Dye
    [4340]  = 350,    -- Gray Dye
    [4341]  = 500,    -- Yellow Dye
    [4342]  = 2500,   -- Purple Dye
    [6260]  = 50,     -- Blue Dye
    [6261]  = 1000,   -- Orange Dye
    [10290] = 2500,   -- Pink Dye
    -- Flux, Coal, Stocks & Woods
    [2880]  = 20,     -- Weak Flux
    [3466]  = 2000,   -- Strong Flux
    [3857]  = 500,    -- Coal
    [4399]  = 200,    -- Wooden Stock
    [4400]  = 2000,   -- Heavy Stock
    [4470]  = 38,     -- Simple Wood
    [4471]  = 13,     -- Flint and Tinder
    [11291] = 4500,   -- Star Wood
    -- Salts
    [4289]  = 10,     -- Salt
    [3470]  = 100,    -- Coarse Salt
    [3471]  = 500,    -- Heavy Salt
    [20815] = 500,    -- Rock Salt
    -- Spices, Flour, Drinks & Cooking Reagents
    [2678]  = 10,     -- Mild Spices
    [2692]  = 100,    -- Hot Spices
    [3713]  = 200,    -- Soothing Spices
    [159]   = 25,     -- Refreshing Spring Water
    [3081]  = 25,     -- Simple Flour
    [1179]  = 125,    -- Ice Cold Milk
    [1708]  = 500,    -- Sweet Nectar
    [2593]  = 150,    -- Flask of Stormwind Tawny
    [2594]  = 150,    -- Flagon of Dwarven Honeymead
    [2596]  = 200,    -- Skin of Dwarven Stout
    [2665]  = 100,    -- Stormwind Seasoning Herbs
    [2894]  = 250,    -- Rhapsody Malt
    -- Parchment (Inscription)
    [39354] = 20,     -- Light Parchment
    [39501] = 100,    -- Common Parchment
    [39502] = 500,    -- Heavy Parchment
    [43145] = 1000,   -- Resilient Parchment
    -- Enchanting
    [38682] = 1000,   -- Enchanting Vellum
}

-- Standard intermediate recipes for multi-tier ground-up resolution
MarketSync.IntermediateRecipes = {
    -- Smelting (Mining)
    [2840]  = { name = "Copper Bar", outputItemID = 2840, outputQty = 1, mats = { { itemID = 2770, qty = 1 } } }, -- Copper Ore
    [3576]  = { name = "Tin Bar", outputItemID = 3576, outputQty = 1, mats = { { itemID = 2771, qty = 1 } } }, -- Tin Ore
    [2841]  = { name = "Bronze Bar", outputItemID = 2841, outputQty = 2, mats = { { itemID = 2840, qty = 1 }, { itemID = 3576, qty = 1 } } }, -- 1 Copper Bar + 1 Tin Bar -> 2 Bronze
    [2842]  = { name = "Silver Bar", outputItemID = 2842, outputQty = 1, mats = { { itemID = 2772, qty = 1 } } }, -- Silver Ore
    [3575]  = { name = "Iron Bar", outputItemID = 3575, outputQty = 1, mats = { { itemID = 2775, qty = 1 } } }, -- Iron Ore
    [3859]  = { name = "Steel Bar", outputItemID = 3859, outputQty = 1, mats = { { itemID = 3575, qty = 1 }, { itemID = 3857, qty = 1 } } }, -- Iron Bar + Coal
    [3577]  = { name = "Gold Bar", outputItemID = 3577, outputQty = 1, mats = { { itemID = 2776, qty = 1 } } }, -- Gold Ore
    [3860]  = { name = "Mithril Bar", outputItemID = 3860, outputQty = 1, mats = { { itemID = 3858, qty = 1 } } }, -- Mithril Ore
    [6037]  = { name = "Truesilver Bar", outputItemID = 6037, outputQty = 1, mats = { { itemID = 7911, qty = 1 } } }, -- Truesilver Ore
    [12359] = { name = "Thorium Bar", outputItemID = 12359, outputQty = 1, mats = { { itemID = 10620, qty = 1 } } }, -- Thorium Ore
    [23445] = { name = "Fel Iron Bar", outputItemID = 23445, outputQty = 1, mats = { { itemID = 23424, qty = 2 } } }, -- Fel Iron Ore x2
    [23446] = { name = "Adamantite Bar", outputItemID = 23446, outputQty = 1, mats = { { itemID = 23425, qty = 2 } } }, -- Adamantite Ore x2
    [23573] = { name = "Hardened Adamantite Bar", outputItemID = 23573, outputQty = 1, mats = { { itemID = 23446, qty = 10 } } }, -- Adamantite Bar x10
    [23571] = { name = "Eternium Bar", outputItemID = 23571, outputQty = 1, mats = { { itemID = 23426, qty = 2 } } }, -- Eternium Ore x2
    [23449] = { name = "Khorium Bar", outputItemID = 23449, outputQty = 1, mats = { { itemID = 23427, qty = 2 } } }, -- Khorium Ore x2
    [23448] = { name = "Felsteel Bar", outputItemID = 23448, outputQty = 1, mats = { { itemID = 23445, qty = 3 }, { itemID = 23571, qty = 2 } } }, -- 3 Fel Iron + 2 Eternium
    [37663] = { name = "Cobalt Bar", outputItemID = 37663, outputQty = 1, mats = { { itemID = 36909, qty = 1 } } }, -- Cobalt Ore
    [37664] = { name = "Saronite Bar", outputItemID = 37664, outputQty = 1, mats = { { itemID = 36912, qty = 2 } } }, -- Saronite Ore x2
    [41163] = { name = "Titanium Bar", outputItemID = 41163, outputQty = 1, mats = { { itemID = 36910, qty = 2 } } }, -- Titanium Ore x2

    -- Tailoring (Bolts of Cloth)
    [2996]  = { name = "Bolt of Linen Cloth", outputItemID = 2996, outputQty = 1, mats = { { itemID = 2592, qty = 2 } } }, -- Linen Cloth x2
    [2997]  = { name = "Bolt of Woolen Cloth", outputItemID = 2997, outputQty = 1, mats = { { itemID = 2589, qty = 3 } } }, -- Wool Cloth x3
    [4305]  = { name = "Bolt of Silk Cloth", outputItemID = 4305, outputQty = 1, mats = { { itemID = 4306, qty = 4 } } }, -- Silk Cloth x4
    [4339]  = { name = "Bolt of Mageweave", outputItemID = 4339, outputQty = 1, mats = { { itemID = 4338, qty = 4 } } }, -- Mageweave Cloth x4
    [10290] = { name = "Bolt of Runecloth", outputItemID = 10290, outputQty = 1, mats = { { itemID = 14047, qty = 5 } } }, -- Runecloth x5
    [21840] = { name = "Bolt of Netherweave", outputItemID = 21840, outputQty = 1, mats = { { itemID = 21877, qty = 5 } } }, -- Netherweave Cloth x5
    [21842] = { name = "Bolt of Imbued Netherweave", outputItemID = 21842, outputQty = 1, mats = { { itemID = 21840, qty = 3 }, { itemID = 22445, qty = 2 } } }, -- 3 Netherweave Bolts + 2 Arcane Dust
    [21844] = { name = "Bolt of Soulcloth", outputItemID = 21844, outputQty = 1, mats = { { itemID = 21840, qty = 1 }, { itemID = 22448, qty = 8 } } }, -- 1 Netherweave Bolt + 8 Soul Essence
    [41510] = { name = "Bolt of Frostweave", outputItemID = 41510, outputQty = 1, mats = { { itemID = 41529, qty = 5 } } }, -- Frostweave Cloth x5
    [41511] = { name = "Bolt of Imbued Frostweave", outputItemID = 41511, outputQty = 1, mats = { { itemID = 41510, qty = 2 }, { itemID = 34054, qty = 2 } } }, -- 2 Frostweave Bolts + 2 Infinite Dust
    [53643] = { name = "Bolt of Embersilk Cloth", outputItemID = 53643, outputQty = 1, mats = { { itemID = 53010, qty = 5 } } }, -- Embersilk Cloth x5

    -- Blacksmithing & Engineering (Stones, Powders, Bolts)
    [2862]  = { name = "Rough Sharpening Stone", outputItemID = 2862, outputQty = 1, mats = { { itemID = 2835, qty = 1 } } }, -- Rough Stone
    [2863]  = { name = "Rough Grinding Stone", outputItemID = 2863, outputQty = 1, mats = { { itemID = 2835, qty = 2 } } }, -- 2 Rough Stone
    [2868]  = { name = "Coarse Sharpening Stone", outputItemID = 2868, outputQty = 1, mats = { { itemID = 2836, qty = 1 } } }, -- Coarse Stone
    [2870]  = { name = "Coarse Grinding Stone", outputItemID = 2870, outputQty = 1, mats = { { itemID = 2836, qty = 2 } } }, -- 2 Coarse Stone
    [2871]  = { name = "Heavy Sharpening Stone", outputItemID = 2871, outputQty = 1, mats = { { itemID = 2838, qty = 1 } } }, -- Heavy Stone
    [3478]  = { name = "Heavy Grinding Stone", outputItemID = 3478, outputQty = 1, mats = { { itemID = 2838, qty = 3 } } }, -- 3 Heavy Stone
    [7964]  = { name = "Solid Sharpening Stone", outputItemID = 7964, outputQty = 1, mats = { { itemID = 7912, qty = 1 } } }, -- Solid Stone
    [7966]  = { name = "Solid Grinding Stone", outputItemID = 7966, outputQty = 1, mats = { { itemID = 7912, qty = 4 } } }, -- 4 Solid Stone
    [12404] = { name = "Dense Sharpening Stone", outputItemID = 12404, outputQty = 1, mats = { { itemID = 12365, qty = 1 } } }, -- Dense Stone
    [12644] = { name = "Dense Grinding Stone", outputItemID = 12644, outputQty = 1, mats = { { itemID = 12365, qty = 4 } } }, -- 4 Dense Stone
    [3239]  = { name = "Rough Weightstone", outputItemID = 3239, outputQty = 1, mats = { { itemID = 2835, qty = 1 } } },
    [3240]  = { name = "Coarse Weightstone", outputItemID = 3240, outputQty = 1, mats = { { itemID = 2836, qty = 1 } } },
    [3241]  = { name = "Heavy Weightstone", outputItemID = 3241, outputQty = 1, mats = { { itemID = 2838, qty = 1 } } },
    [7965]  = { name = "Solid Weightstone", outputItemID = 7965, outputQty = 1, mats = { { itemID = 7912, qty = 1 } } },
    [12643] = { name = "Dense Weightstone", outputItemID = 12643, outputQty = 1, mats = { { itemID = 12365, qty = 1 } } },
    [4357]  = { name = "Rough Blasting Powder", outputItemID = 4357, outputQty = 1, mats = { { itemID = 2835, qty = 1 } } },
    [4364]  = { name = "Coarse Blasting Powder", outputItemID = 4364, outputQty = 1, mats = { { itemID = 2836, qty = 1 } } },
    [4371]  = { name = "Heavy Blasting Powder", outputItemID = 4371, outputQty = 1, mats = { { itemID = 2838, qty = 1 } } },
    [10505] = { name = "Solid Blasting Powder", outputItemID = 10505, outputQty = 1, mats = { { itemID = 7912, qty = 2 } } },
    [18587] = { name = "Dense Blasting Powder", outputItemID = 18587, outputQty = 2, mats = { { itemID = 12365, qty = 2 } } },
    [4359]  = { name = "Handful of Copper Bolts", outputItemID = 4359, outputQty = 1, mats = { { itemID = 2840, qty = 1 } } },
    [23784] = { name = "Handful of Fel Iron Bolts", outputItemID = 23784, outputQty = 1, mats = { { itemID = 23445, qty = 1 } } },
    [23782] = { name = "Fel Iron Casing", outputItemID = 23782, outputQty = 1, mats = { { itemID = 23445, qty = 3 } } },
    [39690] = { name = "Handful of Cobalt Bolts", outputItemID = 39690, outputQty = 2, mats = { { itemID = 37663, qty = 2 } } },

    -- Leatherworking (Upgrades & Scraps)
    [21887] = { name = "Knothide Leather", outputItemID = 21887, outputQty = 1, mats = { { itemID = 21886, qty = 5 } } }, -- 5 Knothide Scraps
    [23793] = { name = "Heavy Knothide Leather", outputItemID = 23793, outputQty = 1, mats = { { itemID = 21887, qty = 5 } } }, -- 5 Knothide Leather
    [33568] = { name = "Borean Leather", outputItemID = 33568, outputQty = 1, mats = { { itemID = 33567, qty = 5 } } }, -- 5 Borean Scraps
    [38425] = { name = "Heavy Borean Leather", outputItemID = 38425, outputQty = 1, mats = { { itemID = 33568, qty = 6 } } }, -- 6 Borean Leather

    -- Inscription (Common Inks from Pigments)
    [39469] = { name = "Moonglow Ink", outputItemID = 39469, outputQty = 1, mats = { { itemID = 39151, qty = 2 } } },
    [39774] = { name = "Midnight Ink", outputItemID = 39774, outputQty = 1, mats = { { itemID = 39334, qty = 2 } } },
    [43116] = { name = "Lion's Ink", outputItemID = 43116, outputQty = 1, mats = { { itemID = 39338, qty = 2 } } },
    [43118] = { name = "Jadefire Ink", outputItemID = 43118, outputQty = 1, mats = { { itemID = 39339, qty = 2 } } },
    [43120] = { name = "Celestial Ink", outputItemID = 43120, outputQty = 1, mats = { { itemID = 39340, qty = 2 } } },
    [43122] = { name = "Shimmering Ink", outputItemID = 43122, outputQty = 1, mats = { { itemID = 39341, qty = 2 } } },
    [43124] = { name = "Ethereal Ink", outputItemID = 43124, outputQty = 1, mats = { { itemID = 39342, qty = 2 } } },
    [43126] = { name = "Ink of the Sea", outputItemID = 43126, outputQty = 1, mats = { { itemID = 39343, qty = 2 } } },
    [43127] = { name = "Snowfall Ink", outputItemID = 43127, outputQty = 1, mats = { { itemID = 39345, qty = 2 } } },
}

function MarketSync.GetVendorPrice(itemID)
    if not itemID then return nil end
    local id = tonumber(itemID)
    if not id then return nil end

    -- 1. Static dictionary
    if MarketSync.VendorPrices and MarketSync.VendorPrices[id] then
        return MarketSync.VendorPrices[id]
    end

    -- 2. RealmDB dynamic cache from MERCHANT_SHOW
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if realmDB and realmDB.VendorPrices and realmDB.VendorPrices[id] then
        return realmDB.VendorPrices[id]
    end

    -- 3. Auctionator API fallback
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetVendorPriceByItemID then
        local ok, price = pcall(Auctionator.API.v1.GetVendorPriceByItemID, CALLER_ID, id)
        if ok and type(price) == "number" and price > 0 then
            return price
        end
    end

    return nil
end

function MarketSync.GetRecipeForOutput(outputItemID)
    if not outputItemID then return nil end
    local id = tonumber(outputItemID)
    if not id then return nil end

    -- 1. Current character's scanned recipes
    local store = GetKnownCraftingStore()
    local charKey = GetCraftingCharacterKey()
    if charKey and store then
        for profName, profData in pairs(store) do
            if type(profData) == "table" and type(profData.recipes) == "table" then
                for _, r in ipairs(profData.recipes) do
                    if tonumber(r.outputItemID) == id then
                        return r, profName
                    end
                end
            end
        end
    end

    -- 2. Realm-wide character recipes
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if realmDB and type(realmDB.KnownCraftingRecipes) == "table" then
        for cKey, charProfs in pairs(realmDB.KnownCraftingRecipes) do
            if type(charProfs) == "table" then
                for pName, pData in pairs(charProfs) do
                    if type(pData) == "table" and type(pData.recipes) == "table" then
                        for _, r in ipairs(pData.recipes) do
                            if tonumber(r.outputItemID) == id then
                                return r, pName
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. IntermediateRecipes
    if MarketSync.IntermediateRecipes and MarketSync.IntermediateRecipes[id] then
        return MarketSync.IntermediateRecipes[id], "Intermediate"
    end

    -- 4. Built-in CraftingData
    if MarketSync.CraftingData then
        for pName, recipes in pairs(MarketSync.CraftingData) do
            if type(recipes) == "table" then
                for _, r in ipairs(recipes) do
                    if tonumber(r.outputItemID) == id then
                        return r, pName
                    end
                end
            end
        end
    end

    return nil
end

function MarketSync.GetCraftOutputForRecipeID(recipeID)
    local wanted = tonumber(recipeID)
    if not wanted then return nil end
    -- A dragged profession spell belongs to the active character. Never
    -- resolve the numeric cursor against an unrelated alt or game version.
    for _, profession in pairs(GetKnownCraftingStore()) do
        for _, recipe in ipairs(type(profession) == "table" and profession.recipes or {}) do
            if tonumber(recipe.recipeIndex) == wanted then
                return tonumber(recipe.outputItemID)
            end
        end
    end
    return nil
end

function MarketSync.SearchCraftableRecipes(query, maxResults)
    maxResults = math.max(1, tonumber(maxResults) or 60)
    local raw = tostring(query or ""):match("^%s*(.-)%s*$")
    local lower = string.lower(raw)
    local linkedID = raw:match("|Hitem:(%d+):") or raw:match("item:(%d+)")
    local numericID = tonumber(linkedID or raw)

    local byID = {}
    local function Register(recipe, professionName, priority, known)
        if type(recipe) ~= "table" then return end
        local id = tonumber(recipe.outputItemID)
        if not id or id <= 0 then return end
        local existing = byID[id]
        if existing and existing.priority <= priority then return end

        local name = recipe.name
        if (not name or name == "") and MarketSync.GetItemInfo then
            name = MarketSync.GetItemInfo(id)
        end
        if (not name or name == "") and MarketSyncDB and MarketSyncDB.ItemInfoCache and MarketSyncDB.ItemInfoCache[id] then
            name = MarketSyncDB.ItemInfoCache[id].n
        end
        name = tostring(name or ("Item #" .. id))
        byID[id] = {
            itemID = id,
            name = name,
            lowerName = string.lower(name),
            profession = tostring(professionName or "Craft"),
            lowerProf = string.lower(tostring(professionName or "")),
            recipe = recipe,
            priority = priority,
            known = known == true,
        }
    end

    -- 1. Current character's scanned recipes
    local store = GetKnownCraftingStore()
    if type(store) == "table" then
        for profName, profData in pairs(store) do
            if type(profData) == "table" and type(profData.recipes) == "table" then
                for _, r in ipairs(profData.recipes) do
                    Register(r, profName, 1, true)
                end
            end
        end
    end

    -- 2. Realm-wide / alt character recipes
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if realmDB and type(realmDB.KnownCraftingRecipes) == "table" then
        for _, charProfs in pairs(realmDB.KnownCraftingRecipes) do
            if type(charProfs) == "table" then
                for pName, pData in pairs(charProfs) do
                    if type(pData) == "table" and type(pData.recipes) == "table" then
                        for _, r in ipairs(pData.recipes) do
                            Register(r, pName, 2, true)
                        end
                    end
                end
            end
        end
    end

    -- 3. Intermediate recipes (smelting, cloth bolts, etc.)
    if type(MarketSync.IntermediateRecipes) == "table" then
        for _, r in pairs(MarketSync.IntermediateRecipes) do
            Register(r, r.profession or "Intermediate", 3, false)
        end
    end

    -- 4. Built-in CraftingData catalog
    if type(MarketSync.CraftingData) == "table" then
        for pName, recipes in pairs(MarketSync.CraftingData) do
            if type(recipes) == "table" then
                for _, r in ipairs(recipes) do
                    Register(r, pName, 4, false)
                end
            end
        end
    end

    local matches = {}
    for _, entry in pairs(byID) do
        local score = nil
        if lower == "" then
            score = 3
        elseif numericID and entry.itemID == numericID then
            score = 0
        elseif entry.lowerName == lower then
            score = 1
        elseif entry.lowerName:sub(1, #lower) == lower then
            score = 2
        elseif entry.lowerName:find(lower, 1, true) then
            score = 3
        elseif entry.lowerProf:find(lower, 1, true) then
            score = 4
        elseif numericID and tostring(entry.itemID):find(tostring(numericID), 1, true) then
            score = 5
        end
        if score then
            entry.score = score
            matches[#matches + 1] = entry
        end
    end

    table.sort(matches, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        if a.priority ~= b.priority then return a.priority < b.priority end
        if a.lowerName ~= b.lowerName then return a.lowerName < b.lowerName end
        return a.itemID < b.itemID
    end)

    local totalMatches = #matches
    if #matches > maxResults then
        local trimmed = {}
        for i = 1, maxResults do trimmed[i] = matches[i] end
        return trimmed, totalMatches
    end
    return matches, totalMatches
end

-- ================================================================
-- RECURSIVE GROUND-UP ENGINE
-- ================================================================

local function ResolveReagentNode(itemID, reqQty, visited, depth, userOverrides)
    visited = visited or {}
    depth = depth or 0
    reqQty = math.max(1, tonumber(reqQty) or 1)

    local node = {
        itemID = itemID,
        name = GetItemName(itemID) or ("Item " .. tostring(itemID)),
        qty = reqQty,
        depth = depth,
        isVendor = false,
        directUnitPrice = 0,
        directTotalPrice = 0,
        craftUnitPrice = nil,
        craftTotalPrice = nil,
        subMats = nil,
        canCraft = false,
        chooseCraft = false,
        effectiveUnitPrice = 0,
        effectiveTotalPrice = 0,
        unitSavings = 0,
        totalSavings = 0,
        hasMissing = false,
        hasStale = false,
    }

    -- 1. Direct Purchase Price
    local vendorPrice = MarketSync.GetVendorPrice(itemID)
    local ahPrice, _, ahStale = GetPriceInfoByItemID(itemID)
    if vendorPrice and vendorPrice > 0 and (not ahPrice or ahPrice <= 0 or vendorPrice <= ahPrice) then
        node.isVendor = true
        node.directUnitPrice = vendorPrice
    elseif ahPrice and ahPrice > 0 then
        node.directUnitPrice = ahPrice
        if ahStale then node.hasStale = true end
    else
        node.hasMissing = true
    end
    node.directTotalPrice = node.directUnitPrice * reqQty

    -- 2. Sub-Craft Resolution
    if depth < 6 and not visited[itemID] then
        local subRecipe = MarketSync.GetRecipeForOutput(itemID)
        if subRecipe and type(subRecipe.mats) == "table" and #subRecipe.mats > 0 then
            node.canCraft = true
            local newVisited = {}
            for k, v in pairs(visited) do newVisited[k] = v end
            newVisited[itemID] = true

            local subOutputQty = math.max(1, tonumber(subRecipe.outputQty) or 1)
            local craftActions = math.ceil(reqQty / subOutputQty)
            local subTreeList = {}
            local subCraftTotalCost = 0
            local subHasMissing = false
            local subHasStale = false

            for _, mat in ipairs(subRecipe.mats) do
                local mID = tonumber(mat.itemID)
                local mQtyPerAction = tonumber(mat.qty) or 1
                local totalMatQty = math.max(1, math.ceil(mQtyPerAction * craftActions))
                local subNode = ResolveReagentNode(mID, totalMatQty, newVisited, depth + 1, userOverrides)
                table.insert(subTreeList, subNode)
                if subNode.hasMissing then subHasMissing = true end
                if subNode.hasStale then subHasStale = true end
                subCraftTotalCost = subCraftTotalCost + (subNode.effectiveTotalPrice or 0)
            end

            local unitCostToCraft = math.floor(subCraftTotalCost / reqQty)
            node.craftUnitPrice = unitCostToCraft
            node.craftTotalPrice = subCraftTotalCost
            node.subMats = subTreeList
            node.subRecipe = subRecipe

            if subHasStale then node.hasStale = true end
            if subHasMissing then node.craftMissing = true end
        end
    end

    -- 3. Decision: Craft vs Buy
    local override = userOverrides and userOverrides[itemID]
    if override ~= nil and node.canCraft then
        node.chooseCraft = (override == true)
    elseif node.canCraft and not node.craftMissing then
        if node.directTotalPrice > 0 and node.craftTotalPrice and node.craftTotalPrice > 0 then
            node.chooseCraft = (node.craftTotalPrice < node.directTotalPrice)
        elseif node.directTotalPrice == 0 and node.craftTotalPrice and node.craftTotalPrice > 0 then
            node.chooseCraft = true
        else
            node.chooseCraft = false
        end
    else
        node.chooseCraft = false
    end

    -- 4. Effective Price
    if node.chooseCraft and node.craftTotalPrice then
        node.effectiveUnitPrice = node.craftUnitPrice
        node.effectiveTotalPrice = node.craftTotalPrice
        node.unitSavings = math.max(0, (node.directTotalPrice - node.craftTotalPrice) / reqQty)
        node.totalSavings = math.max(0, node.directTotalPrice - node.craftTotalPrice)
        node.isCrafted = true
        node.hasMissing = node.craftMissing == true
    else
        node.effectiveUnitPrice = node.directUnitPrice
        node.effectiveTotalPrice = node.directTotalPrice
        node.unitSavings = 0
        node.totalSavings = 0
        node.isCrafted = false
    end

    return node
end

function MarketSync.CalculateGroundUpCraftCost(recipeOrOutputItemID, userOverrides, targetMultiplier)
    local recipe = nil
    if type(recipeOrOutputItemID) == "table" and recipeOrOutputItemID.mats then
        recipe = recipeOrOutputItemID
    elseif tonumber(recipeOrOutputItemID) then
        recipe = MarketSync.GetRecipeForOutput(recipeOrOutputItemID)
    end
    if not recipe or type(recipe.mats) ~= "table" or #recipe.mats == 0 then
        return nil
    end

    local mult = math.max(1, tonumber(targetMultiplier) or 1)
    local baseMin = math.max(1, math.floor(tonumber(recipe.outputQtyMin) or tonumber(recipe.outputQty) or 1))
    local baseMax = math.max(baseMin, math.floor(tonumber(recipe.outputQtyMax) or tonumber(recipe.outputQty) or baseMin))
    local baseQty = tonumber(recipe.outputQty)
    if not baseQty or baseQty <= 0 then
        baseQty = (baseMin + baseMax) / 2
    end
    local outputQtyMin = baseMin * mult
    local outputQtyMax = baseMax * mult
    local outputQty = math.max(1, baseQty) * mult
    local hasYieldRange = outputQtyMax > outputQtyMin
    local directCost = 0
    local groundUpOptimalCost = 0
    local effectiveCost = 0
    local hasMissingDirect = false
    local hasMissingEffective = false
    local hasStale = false
    local reagentNodes = {}

    for _, mat in ipairs(recipe.mats) do
        local mID = tonumber(mat.itemID)
        local mQty = (tonumber(mat.qty) or 1) * mult

        local optimalNode = ResolveReagentNode(mID, mQty, {}, 0, nil)
        local userNode = userOverrides and ResolveReagentNode(mID, mQty, {}, 0, userOverrides) or optimalNode

        table.insert(reagentNodes, userNode)

        directCost = directCost + userNode.directTotalPrice
        groundUpOptimalCost = groundUpOptimalCost + (optimalNode.effectiveTotalPrice or optimalNode.directTotalPrice)
        effectiveCost = effectiveCost + userNode.effectiveTotalPrice

        if userNode.hasMissing then hasMissingEffective = true end
        if userNode.directUnitPrice == 0 then hasMissingDirect = true end
        if userNode.hasStale then hasStale = true end
    end

    local savings = math.max(0, directCost - effectiveCost)
    local savingsPct = (directCost > 0) and math.floor((savings / directCost) * 100) or 0
    local optimalSavings = math.max(0, directCost - groundUpOptimalCost)
    local optimalSavingsPct = (directCost > 0) and math.floor((optimalSavings / directCost) * 100) or 0

    return {
        recipe = recipe,
        outputItemID = recipe.outputItemID,
        outputName = GetItemName(recipe.outputItemID) or recipe.name,
        outputQty = outputQty,
        outputQtyMin = outputQtyMin,
        outputQtyMax = outputQtyMax,
        hasYieldRange = hasYieldRange,
        directCraftCost = directCost,
        groundUpCost = groundUpOptimalCost,
        effectiveCost = effectiveCost,
        savings = savings,
        savingsPct = savingsPct,
        optimalSavings = optimalSavings,
        optimalSavingsPct = optimalSavingsPct,
        reagentsTree = reagentNodes,
        hasMissingDirect = hasMissingDirect,
        hasMissing = hasMissingEffective,
        hasStale = hasStale,
    }
end

function MarketSync.CalculateRecipeProfit(recipeOrOutputItemID, userOverrides, targetMultiplier)
    local costData = MarketSync.CalculateGroundUpCraftCost(recipeOrOutputItemID, userOverrides, targetMultiplier)
    if not costData then return nil end

    local outputItemID = costData.outputItemID
    local outputPrice, outputAge, outputStale = GetPriceInfoByItemID(outputItemID)
    outputPrice = outputPrice or 0

    local outputQtyMin = costData.outputQtyMin or costData.outputQty or 1
    local outputQtyMax = costData.outputQtyMax or outputQtyMin
    local hasYieldRange = costData.hasYieldRange == true or (outputQtyMax > outputQtyMin)

    local grossRevenue = outputPrice * costData.outputQty
    local netRevenue = math.floor(NetMainAuctionValue(grossRevenue))
    local netRevenueMin = math.floor(NetMainAuctionValue(outputPrice * outputQtyMin))
    local netRevenueMax = math.floor(NetMainAuctionValue(outputPrice * outputQtyMax))

    local function CalcMarginPct(profitVal, costVal)
        return (costVal and costVal > 0) and math.floor((profitVal / costVal) * 100) or 0
    end

    local directProfit = netRevenue - costData.directCraftCost
    local groundUpProfit = netRevenue - costData.groundUpCost
    local effectiveProfit = netRevenue - costData.effectiveCost
    local directProfitMin = netRevenueMin - costData.directCraftCost
    local directProfitMax = netRevenueMax - costData.directCraftCost
    local groundUpProfitMin = netRevenueMin - costData.groundUpCost
    local groundUpProfitMax = netRevenueMax - costData.groundUpCost
    local effectiveProfitMin = netRevenueMin - costData.effectiveCost
    local effectiveProfitMax = netRevenueMax - costData.effectiveCost

    local directMarginPct = CalcMarginPct(directProfit, costData.directCraftCost)
    local groundUpMarginPct = CalcMarginPct(groundUpProfit, costData.groundUpCost)
    local effectiveMarginPct = CalcMarginPct(effectiveProfit, costData.effectiveCost)
    local directMarginPctMin = CalcMarginPct(directProfitMin, costData.directCraftCost)
    local directMarginPctMax = CalcMarginPct(directProfitMax, costData.directCraftCost)
    local groundUpMarginPctMin = CalcMarginPct(groundUpProfitMin, costData.groundUpCost)
    local groundUpMarginPctMax = CalcMarginPct(groundUpProfitMax, costData.groundUpCost)
    local effectiveMarginPctMin = CalcMarginPct(effectiveProfitMin, costData.effectiveCost)
    local effectiveMarginPctMax = CalcMarginPct(effectiveProfitMax, costData.effectiveCost)

    -- Bulk Vendor Shuffle calculation (0% AH cut, instant merchant payout)
    local vendorUnitPrice = (type(recipeOrOutputItemID) == "table" and tonumber(recipeOrOutputItemID.vendorSellPrice))
        or (MarketSync.GetVendorSellPrice and MarketSync.GetVendorSellPrice(outputItemID))
        or 0
    local vendorRevenue = math.floor(vendorUnitPrice * costData.outputQty)
    local vendorRevenueMin = math.floor(vendorUnitPrice * outputQtyMin)
    local vendorRevenueMax = math.floor(vendorUnitPrice * outputQtyMax)
    local vendorDirectProfit = vendorRevenue - costData.directCraftCost
    local vendorGroundUpProfit = vendorRevenue - costData.groundUpCost
    local vendorEffectiveProfit = vendorRevenue - costData.effectiveCost
    local vendorDirectProfitMin = vendorRevenueMin - costData.directCraftCost
    local vendorDirectProfitMax = vendorRevenueMax - costData.directCraftCost
    local vendorGroundUpProfitMin = vendorRevenueMin - costData.groundUpCost
    local vendorGroundUpProfitMax = vendorRevenueMax - costData.groundUpCost
    local vendorEffectiveProfitMin = vendorRevenueMin - costData.effectiveCost
    local vendorEffectiveProfitMax = vendorRevenueMax - costData.effectiveCost
    local vendorDirectMarginPct = CalcMarginPct(vendorDirectProfit, costData.directCraftCost)
    local vendorGroundUpMarginPct = CalcMarginPct(vendorGroundUpProfit, costData.groundUpCost)
    local vendorEffectiveMarginPct = CalcMarginPct(vendorEffectiveProfit, costData.effectiveCost)
    local vendorDirectMarginPctMin = CalcMarginPct(vendorDirectProfitMin, costData.directCraftCost)
    local vendorDirectMarginPctMax = CalcMarginPct(vendorDirectProfitMax, costData.directCraftCost)
    local vendorGroundUpMarginPctMin = CalcMarginPct(vendorGroundUpProfitMin, costData.groundUpCost)
    local vendorGroundUpMarginPctMax = CalcMarginPct(vendorGroundUpProfitMax, costData.groundUpCost)
    local vendorEffectiveMarginPctMin = CalcMarginPct(vendorEffectiveProfitMin, costData.effectiveCost)
    local vendorEffectiveMarginPctMax = CalcMarginPct(vendorEffectiveProfitMax, costData.effectiveCost)
    local isVendorShuffle = (not costData.hasMissing) and (vendorRevenueMin > 0) and (vendorEffectiveProfitMin > 0)
    local vendorBeatsAH = (vendorRevenue > 0) and (outputPrice == 0 or vendorRevenue > netRevenue)

    local warnings = {}
    if not outputItemID then
        table.insert(warnings, "Recipe has no item output")
    elseif outputPrice == 0 then
        table.insert(warnings, "No AH price for output item")
    elseif outputStale then
        table.insert(warnings, "Output price is stale (>3 days)")
    end
    if costData.hasMissing then
        table.insert(warnings, "Missing prices for some reagents")
    elseif costData.hasStale then
        table.insert(warnings, "Some reagent prices are stale")
    end

    return {
        costData = costData,
        outputItemID = outputItemID,
        outputPrice = outputPrice,
        outputAge = outputAge,
        outputStale = outputStale,
        outputQty = costData.outputQty,
        outputQtyMin = outputQtyMin,
        outputQtyMax = outputQtyMax,
        hasYieldRange = hasYieldRange,
        grossRevenue = grossRevenue,
        netRevenue = netRevenue,
        netRevenueMin = netRevenueMin,
        netRevenueMax = netRevenueMax,
        ahCutPercent = MAIN_AH_CUT_PERCENT,
        directProfit = directProfit,
        directProfitMin = directProfitMin,
        directProfitMax = directProfitMax,
        groundUpProfit = groundUpProfit,
        groundUpProfitMin = groundUpProfitMin,
        groundUpProfitMax = groundUpProfitMax,
        effectiveProfit = effectiveProfit,
        effectiveProfitMin = effectiveProfitMin,
        effectiveProfitMax = effectiveProfitMax,
        directMarginPct = directMarginPct,
        directMarginPctMin = directMarginPctMin,
        directMarginPctMax = directMarginPctMax,
        groundUpMarginPct = groundUpMarginPct,
        groundUpMarginPctMin = groundUpMarginPctMin,
        groundUpMarginPctMax = groundUpMarginPctMax,
        effectiveMarginPct = effectiveMarginPct,
        effectiveMarginPctMin = effectiveMarginPctMin,
        effectiveMarginPctMax = effectiveMarginPctMax,
        vendorUnitPrice = vendorUnitPrice,
        vendorRevenue = vendorRevenue,
        vendorRevenueMin = vendorRevenueMin,
        vendorRevenueMax = vendorRevenueMax,
        vendorDirectProfit = vendorDirectProfit,
        vendorDirectProfitMin = vendorDirectProfitMin,
        vendorDirectProfitMax = vendorDirectProfitMax,
        vendorGroundUpProfit = vendorGroundUpProfit,
        vendorGroundUpProfitMin = vendorGroundUpProfitMin,
        vendorGroundUpProfitMax = vendorGroundUpProfitMax,
        vendorEffectiveProfit = vendorEffectiveProfit,
        vendorEffectiveProfitMin = vendorEffectiveProfitMin,
        vendorEffectiveProfitMax = vendorEffectiveProfitMax,
        vendorDirectMarginPct = vendorDirectMarginPct,
        vendorDirectMarginPctMin = vendorDirectMarginPctMin,
        vendorDirectMarginPctMax = vendorDirectMarginPctMax,
        vendorGroundUpMarginPct = vendorGroundUpMarginPct,
        vendorGroundUpMarginPctMin = vendorGroundUpMarginPctMin,
        vendorGroundUpMarginPctMax = vendorGroundUpMarginPctMax,
        vendorEffectiveMarginPct = vendorEffectiveMarginPct,
        vendorEffectiveMarginPctMin = vendorEffectiveMarginPctMin,
        vendorEffectiveMarginPctMax = vendorEffectiveMarginPctMax,
        isVendorShuffle = isVendorShuffle,
        vendorBeatsAH = vendorBeatsAH,
        warnings = warnings,
        hasWarnings = (#warnings > 0),
    }
end

-- A craft request owns its recipe and choices; a shopping list receives only
-- the selected terminal purchases. Quantities are aggregated across recipes.
function MarketSync.BuildCraftPurchasePlan(craftSet)
    local plan = { recipes = {}, buys = {}, provided = {}, craftSteps = {},
        buyCount = 0, buyUnits = 0, providedCount = 0, providedUnits = 0,
        estimatedBuyCost = 0,
        hasMissingPrice = false }
    if type(craftSet) ~= "table" then return plan end
    local choices = craftSet.choices or {}
    local selected = craftSet.selectedBuys or {}
    local function Collect(nodes)
        for _, node in ipairs(nodes or {}) do
            if node.chooseCraft and node.subMats and #node.subMats > 0 then
                plan.craftSteps[node.itemID] = (plan.craftSteps[node.itemID] or 0) + (node.qty or 1)
                Collect(node.subMats)
            else
                local id = tonumber(node.itemID)
                if id then
                    local isBuy = selected[id] ~= false
                    local target = isBuy and plan.buys or plan.provided
                    local buy = target[id]
                    if not buy then
                        buy = { itemID = id, name = node.name, qty = 0,
                            unitPrice = node.directUnitPrice or 0, isVendor = node.isVendor }
                        target[id] = buy
                        if isBuy then plan.buyCount = plan.buyCount + 1
                        else plan.providedCount = plan.providedCount + 1 end
                    end
                    buy.qty = buy.qty + (tonumber(node.qty) or 1)
                    if isBuy then
                        plan.buyUnits = plan.buyUnits + (tonumber(node.qty) or 1)
                        plan.estimatedBuyCost = plan.estimatedBuyCost + (node.directTotalPrice or 0)
                        if not node.directUnitPrice or node.directUnitPrice <= 0 then
                            plan.hasMissingPrice = true
                        end
                    else
                        plan.providedUnits = plan.providedUnits + (tonumber(node.qty) or 1)
                    end
                end
            end
        end
    end
    -- Some profession actions (for example SoD tinkers/enchants) consume
    -- reagents without producing an item ID. They can still build a transient
    -- materials checklist even though item-keyed saved craft lists cannot
    -- contain them.
    if type(craftSet.recipe) == "table" and type(craftSet.recipe.mats) == "table" then
        local qty = math.max(1, math.floor(tonumber(craftSet.quantity) or 1))
        local cost = MarketSync.CalculateGroundUpCraftCost(craftSet.recipe, choices, qty)
        if cost then
            plan.recipes[#plan.recipes + 1] = { itemID = cost.outputItemID, crafts = qty,
                outputQty = cost.outputQty, cost = cost }
            Collect(cost.reagentsTree)
        end
    end
    for _, id in ipairs(craftSet.itemIDs or {}) do
        local qty = math.max(1, math.floor(tonumber((craftSet.quantities or {})[id]) or 1))
        local recipe = craftSet.recipes and craftSet.recipes[id]
        local cost = MarketSync.CalculateGroundUpCraftCost(recipe or id, choices, qty)
        if cost then
            plan.recipes[#plan.recipes + 1] = { itemID = id, crafts = qty, outputQty = cost.outputQty,
                cost = cost }
            Collect(cost.reagentsTree)
        end
    end
    return plan
end

function MarketSync.ExportCraftPurchasesToShoppingList(craftSet, listName)
    local plan = MarketSync.BuildCraftPurchasePlan(craftSet)
    if plan.buyCount == 0 then return false, "No raw materials selected for purchase" end
    if not MarketSync.Favorites then return false, "Shopping lists are unavailable" end
    local name = tostring(listName or (tostring(craftSet.name or "Crafts") .. " Materials"))
    local exists = false
    for _, existing in ipairs(MarketSync.Favorites.GetLists()) do
        if existing == name then exists = true; break end
    end
    if not exists then MarketSync.Favorites.CreateList(name) end
    -- Re-export is a snapshot of the current choices, not an accumulating
    -- union that retains materials the player has since unchecked.
    local previous = {}
    for _, id in ipairs(MarketSync.Favorites.GetList(name)) do previous[#previous + 1] = id end
    for _, id in ipairs(previous) do MarketSync.Favorites.RemoveFromList(name, id) end
    for id, buy in pairs(plan.buys) do
        MarketSync.Favorites.AddToList(name, id)
        if MarketSync.Favorites.SetQuantity then
            MarketSync.Favorites.SetQuantity(name, id, buy.qty)
        end
    end
    return true, plan.buyCount, name
end

function MarketSync.ExportCustomShoppingList(treeData, userOverrides, listName)
    if not Auctionator or not Auctionator.API or not Auctionator.API.v1 then
        return false, "Auctionator API unavailable"
    end
    if not treeData or #treeData == 0 then
        return false, "No reagents in tree to export"
    end

    local itemsToBuy = {}

    local function CollectBuys(nodes)
        for _, node in ipairs(nodes or {}) do
            if node.chooseCraft and node.subMats and #node.subMats > 0 then
                CollectBuys(node.subMats)
            else
                local mID = node.itemID
                if mID then
                    local entry = itemsToBuy[mID]
                    if not entry then
                        entry = {
                            itemID = mID,
                            name = node.name or GetItemName(mID),
                            qty = 0,
                            maxPrice = node.directUnitPrice or 0,
                        }
                        itemsToBuy[mID] = entry
                    end
                    entry.qty = entry.qty + (node.qty or 1)
                    if node.directUnitPrice and node.directUnitPrice > 0 then
                        if entry.maxPrice == 0 or node.directUnitPrice < entry.maxPrice then
                            entry.maxPrice = node.directUnitPrice
                        end
                    end
                end
            end
        end
    end

    CollectBuys(treeData)

    local searchStrings = {}
    for itemID, info in pairs(itemsToBuy) do
        local name = info.name or GetItemName(itemID)
        if name then
            local searchStr = BuildAuctionatorSearchString(name, info.maxPrice, info.qty)
            if searchStr then
                table.insert(searchStrings, searchStr)
            end
        end
    end

    if #searchStrings == 0 then
        return false, "No purchase items resolved for export"
    end

    local exportName = listName or ("MarketSync Mats " .. date("%m/%d %H:%M"))
    local okCreate, err = pcall(Auctionator.API.v1.CreateShoppingList, CALLER_ID, exportName, searchStrings)
    if not okCreate then
        return false, tostring(err)
    end
    return true, #searchStrings
end

local function GetMerchantPrice(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(index)
        if info then
            return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost, info.currencyID
        end
    elseif GetMerchantItemInfo then
        local _, _, price, quantity, available, _, _, extendedCost, currencyID = GetMerchantItemInfo(index)
        return price, quantity, available, extendedCost, currencyID
    end
end

local function CacheMerchantPrices()
    local count = GetMerchantNumItems and GetMerchantNumItems() or 0
    local realmDB = count > 0 and MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    if not realmDB then return end
    realmDB.VendorPrices = realmDB.VendorPrices or {}
    realmDB.VendorBuyQuotes = realmDB.VendorBuyQuotes or {}

    for index = 1, count do
        local itemID = (GetMerchantItemID and GetMerchantItemID(index))
            or (GetMerchantItemLink and ParseItemIDFromLink(GetMerchantItemLink(index)))
        local price, quantity, available, extendedCost, currencyID = GetMerchantPrice(index)
        if itemID and price and price > 0 and not extendedCost and (not currencyID or currencyID == 0) then
            quantity = math.max(1, tonumber(quantity) or 1)
            local old = realmDB.VendorBuyQuotes[itemID]
            if not old or old.price ~= price or old.quantity ~= quantity then
                realmDB.VendorBuyQuotes[itemID] = { price = price, quantity = quantity }
            end
            if available == -1 or available == nil then
                realmDB.VendorPrices[itemID] = math.floor(price / quantity)
            end
        end
    end
end

if CreateFrame then
    local merchantWatcher = CreateFrame("Frame")
    if merchantWatcher and merchantWatcher.RegisterEvent then
        merchantWatcher:RegisterEvent("MERCHANT_SHOW")
        merchantWatcher:RegisterEvent("MERCHANT_UPDATE")
        merchantWatcher:SetScript("OnEvent", CacheMerchantPrices)
    end
end

-- ================================================================
-- TOOLTIP HOOKS (Disenchanting, Milling, Prospecting, Crafting)
-- ================================================================
local function AddPriceLines(tooltip, data)
    if not MarketSyncDB or not tooltip then return end

    local name, link
    if tooltip.GetItem then
        name, link = tooltip:GetItem()
    end
    if MarketSync.IsSecretValue then
        if MarketSync.IsSecretValue(name) or MarketSync.IsSecretValue(link)
            or (data and MarketSync.IsSecretValue(data.id)) then return end
    end
    
    local itemID = nil
    local dataID = data and tonumber(data.id)
    if dataID and dataID > 0 then
        -- TooltipDataProcessor's data.id is the true hovered item (on recipe
        -- tooltips, tooltip:GetItem() can return the embedded crafted item).
        itemID = dataID
        if link and tonumber(link:match("item:(%d+)")) ~= dataID then
            link = nil
        end
    end
    if not itemID and link and link:match("item:(%d+)") then
        itemID = tonumber(link:match("item:(%d+)"))
    elseif not itemID and link then
        itemID = MarketSync.ParseItemIDFromDBKey(link)
    end
    if not itemID and name then
        local cleanName = name:match("%[(.-)%]") or name
        if C_Item and C_Item.GetItemInfoInstant then
            local ok, id = pcall(C_Item.GetItemInfoInstant, cleanName)
            if ok and tonumber(id) then itemID = tonumber(id) end
        elseif GetItemInfoInstant then
            local ok, id = pcall(GetItemInfoInstant, cleanName)
            if ok and tonumber(id) then itemID = tonumber(id) end
        end
    end
    if not itemID then return end

    local isShiftDetails = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
    if isShiftDetails and MarketSyncDB.EnableTooltipVendorPrice ~= false then
        local format = MarketSync.FormatMoneyColored or MarketSync.FormatMoney
        local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
        local vendorQuote = realmDB and realmDB.VendorBuyQuotes and realmDB.VendorBuyQuotes[itemID]
        if vendorQuote and vendorQuote.price and vendorQuote.price > 0 then
            local priceText = format(vendorQuote.price)
            if (vendorQuote.quantity or 1) > 1 then
                priceText = string.format("%s for %d", priceText, vendorQuote.quantity)
            end
            tooltip:AddDoubleLine("|cffffd700Vendor Sale Price:|r", priceText)
        else
            local staticBuy = (MarketSync.VendorPrices and MarketSync.VendorPrices[itemID])
                or (realmDB and realmDB.VendorPrices and realmDB.VendorPrices[itemID])
            if staticBuy and staticBuy > 0 then
                tooltip:AddDoubleLine("|cffffd700Vendor Sale Price:|r", format(staticBuy))
            end
        end
    end

    if not MarketSyncDB.EnableTooltipAuctionPrice and not MarketSyncDB.EnableTooltipProb and not MarketSyncDB.EnableTooltipCraftCost then return end

    if (not link or not link:match("item:%d+")) and itemID then
        local _, resolvedLink = SafeGetItemInfo(itemID)
        link = resolvedLink or ("item:" .. itemID)
    end

    -- 0. Native MarketSync AH Price & Scan Freshness (for Standalone or unhooked items)
    if MarketSyncDB.EnableTooltipAuctionPrice ~= false then
        local priceInfo = MarketSync.GetItemPriceAndScanInfo
            and MarketSync.GetItemPriceAndScanInfo(link or itemID, { allowDataPack = true })
        -- With the details key held, say when there is no price, so a missing line
        -- reads as "not scanned yet" rather than as a broken tooltip.
        if isShiftDetails and not (priceInfo and ((priceInfo.price or 0) > 0 or (priceInfo.neutralPrice or 0) > 0)) then
            tooltip:AddDoubleLine("|cffffd700MarketSync AH:|r", "|cff888888No scan data|r")
        end
        if priceInfo and priceInfo.price and priceInfo.price > 0 then
            local hasAuctionatorLine = false
            if Auctionator and Auctionator.API and tooltip.NumLines and tooltip.GetName then
                local tName = tooltip:GetName()
                if tName then
                    for i = 1, tooltip:NumLines() do
                        local leftLine = _G[tName .. "TextLeft" .. i]
                        local text = leftLine and leftLine.GetText and leftLine:GetText()
                        if text and (text:find("Auction:") or text:find("Auctionator:")) then
                            hasAuctionatorLine = true
                            break
                        end
                    end
                end
            end

            if not hasAuctionatorLine then
                local priceStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(priceInfo.price) or MarketSync.FormatMoney(priceInfo.price)
                local ageStr = MarketSync.FormatRelativeTime and MarketSync.FormatRelativeTime(priceInfo.scanTime, priceInfo.ageDays) or "Today"
                local sourceStr = priceInfo.source or "MarketSync"
                
                tooltip:AddDoubleLine("|cffffd700MarketSync AH:|r", priceStr)
                
                local maxStack = 1
                if itemID then
                    if C_Item and C_Item.GetItemMaxStackSizeByID then
                        local ok, s = pcall(C_Item.GetItemMaxStackSizeByID, itemID)
                        if ok and type(s) == "number" then maxStack = s end
                    end
                    if maxStack <= 1 then
                        local _, _, _, _, _, _, _, s = SafeGetItemInfo(itemID)
                        if type(s) == "number" then maxStack = s end
                    end
                end

                local stackCount = nil
                if maxStack > 1 then
                    local focus = GetMouseFoci and GetMouseFoci()[1] or (GetMouseFocus and GetMouseFocus())
                    if focus and focus.GetBagID and focus.GetID then
                        local bag = focus:GetBagID()
                        local slot = focus:GetID()
                        if bag and slot then
                            if C_Container and C_Container.GetContainerItemInfo then
                                local info = C_Container.GetContainerItemInfo(bag, slot)
                                if info and type(info.stackCount) == "number" and info.stackCount > 1 then
                                    stackCount = info.stackCount
                                end
                            elseif GetContainerItemInfo then
                                local _, count = GetContainerItemInfo(bag, slot)
                                if type(count) == "number" and count > 1 then
                                    stackCount = count
                                end
                            end
                        end
                    end
                    if not stackCount and data and type(data.stackCount) == "number" and data.stackCount > 1 then
                        stackCount = data.stackCount
                    end
                    if not stackCount and focus then
                        if type(focus.stackCount) == "number" and focus.stackCount > 1 then
                            stackCount = focus.stackCount
                        elseif type(focus.count) == "number" and focus.count > 1 and focus.count <= maxStack then
                            stackCount = focus.count
                        end
                    end
                    if stackCount and stackCount > maxStack then
                        stackCount = nil
                    end
                end

                if stackCount and stackCount > 1 then
                    local stackPrice = priceInfo.price * stackCount
                    local stackStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(stackPrice) or MarketSync.FormatMoney(stackPrice)
                    tooltip:AddDoubleLine(string.format("|cffffd700Stack (%d):|r", stackCount), stackStr)
                end
                
                local isShift = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
                if isShift then
                    tooltip:AddDoubleLine("|cff888888Scanned:|r", string.format("|cffaaaaaa%s (%s)|r", ageStr, sourceStr))
                    
                    if priceInfo.neutralPrice and priceInfo.neutralPrice > 0 and priceInfo.neutralPrice ~= priceInfo.price then
                        local nPriceStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(priceInfo.neutralPrice) or MarketSync.FormatMoney(priceInfo.neutralPrice)
                        tooltip:AddDoubleLine("|cff00ccffNeutral AH:|r", nPriceStr)
                    end
                end
            end
        end
    end

    -- 0.5. Craft Cost & Profit Tooltip (Direct vs Ground-Up)
    if MarketSyncDB.EnableTooltipCraftCost ~= false and itemID then
        local craftRecipe = MarketSync.GetRecipeForOutput and MarketSync.GetRecipeForOutput(itemID)
        if craftRecipe then
            local profitData = MarketSync.CalculateRecipeProfit and MarketSync.CalculateRecipeProfit(craftRecipe)
            if profitData and profitData.costData then
                local cost = profitData.costData
                local isShift = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
                local hasRange = profitData.hasYieldRange == true
                local yieldTag = hasRange
                    and string.format(" (x%d-%d)", profitData.outputQtyMin, profitData.outputQtyMax)
                    or ((cost.outputQty and cost.outputQty > 1) and string.format(" (x%g)", cost.outputQty) or "")
                local function TooltipProfitHex(val)
                    if MarketSync.GetProfitColorHex then
                        return MarketSync.GetProfitColorHex(val, true)
                    end
                    return (val >= 0) and "|cff00ff00" or "|cffff2020"
                end
                local gainHex = TooltipProfitHex(1)
                local function SignedMoney(val)
                    local col = TooltipProfitHex(val) .. ((val >= 0) and "+" or "-")
                    return col .. MarketSync.FormatMoney(math.abs(val)) .. "|r"
                end
                local function SignedPct(pct)
                    local col = TooltipProfitHex(pct)
                    local sign = (pct >= 0) and "+" or ""
                    return string.format("%s%s%d%%|r", col, sign, pct)
                end

                if not isShift then
                    local costStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(cost.effectiveCost) or MarketSync.FormatMoney(cost.effectiveCost)
                    local pStr = ""
                    if profitData.outputPrice and profitData.outputPrice > 0 then
                        if hasRange then
                            pStr = string.format(" (%s |cffaaaaaa-|r %s)",
                                SignedMoney(profitData.effectiveProfitMin), SignedMoney(profitData.effectiveProfitMax))
                        else
                            pStr = string.format(" (%s)", SignedMoney(profitData.effectiveProfit))
                        end
                    end
                    tooltip:AddDoubleLine("|cffffd700To Craft" .. yieldTag .. ":|r", costStr .. pStr)
                    if profitData.isVendorShuffle then
                        if hasRange then
                            tooltip:AddDoubleLine(gainHex .. "Vendor Shuffle:|r", string.format("%s |cffaaaaaa-|r %s (%s |cffaaaaaa-|r %s)",
                                SignedMoney(profitData.vendorEffectiveProfitMin), SignedMoney(profitData.vendorEffectiveProfitMax),
                                SignedPct(profitData.vendorEffectiveMarginPctMin), SignedPct(profitData.vendorEffectiveMarginPctMax)))
                        else
                            local vStr = MarketSync.FormatMoney(math.abs(profitData.vendorEffectiveProfit))
                            tooltip:AddDoubleLine(gainHex .. "Vendor Shuffle:|r", string.format("%s+%s (+%d%%)|r", gainHex, vStr, profitData.vendorEffectiveMarginPct))
                        end
                    end
                else
                    tooltip:AddLine(" ")
                    tooltip:AddLine("|cffffd700MarketSync Crafting" .. yieldTag .. "|r")

                    local costStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(cost.effectiveCost) or MarketSync.FormatMoney(cost.effectiveCost)
                    if cost.savings and cost.savings > 0 then
                        local saveStr = MarketSync.FormatMoney(cost.savings)
                        tooltip:AddDoubleLine("Ground-Up Cost:", string.format("%s %s(Save %s)|r", costStr, gainHex, saveStr))
                        local dirStr = MarketSync.FormatMoney(cost.directCraftCost)
                        tooltip:AddDoubleLine("|cff888888Direct AH Mats:|r", "|cffaaaaaa" .. dirStr .. "|r")
                    else
                        tooltip:AddDoubleLine("To Craft:", costStr)
                    end

                    if profitData.outputPrice and profitData.outputPrice > 0 then
                        if hasRange then
                            tooltip:AddDoubleLine("Craft Profit (AH):", string.format("%s |cffaaaaaa-|r %s (%s |cffaaaaaa-|r %s)",
                                SignedMoney(profitData.effectiveProfitMin), SignedMoney(profitData.effectiveProfitMax),
                                SignedPct(profitData.effectiveMarginPctMin), SignedPct(profitData.effectiveMarginPctMax)))
                        else
                            local pVal = profitData.effectiveProfit
                            local pCol = TooltipProfitHex(pVal) .. ((pVal >= 0) and "+" or "-")
                            local pStr = MarketSync.FormatMoney(math.abs(pVal))
                            local mCol = TooltipProfitHex(pVal) .. ((pVal >= 0) and "+" or "")
                            tooltip:AddDoubleLine("Craft Profit (AH):", string.format("%s%s|r (%s%d%%|r)", pCol, pStr, mCol, profitData.effectiveMarginPct))
                        end
                    end
                    if profitData.vendorRevenue and profitData.vendorRevenue > 0 and not cost.hasMissing then
                        if hasRange then
                            tooltip:AddDoubleLine("Vendor Shuffle:", string.format("%s |cffaaaaaa-|r %s (%s |cffaaaaaa-|r %s)",
                                SignedMoney(profitData.vendorEffectiveProfitMin), SignedMoney(profitData.vendorEffectiveProfitMax),
                                SignedPct(profitData.vendorEffectiveMarginPctMin), SignedPct(profitData.vendorEffectiveMarginPctMax)))
                        else
                            local vVal = profitData.vendorEffectiveProfit
                            local vCol = TooltipProfitHex(vVal) .. ((vVal >= 0) and "+" or "-")
                            local vStr = MarketSync.FormatMoney(math.abs(vVal))
                            local vmCol = TooltipProfitHex(vVal) .. ((vVal >= 0) and "+" or "")
                            local vSaleStr = MarketSync.FormatMoney(profitData.vendorRevenue)
                            tooltip:AddDoubleLine("Vendor Shuffle:", string.format("%s%s|r (%s%d%%|r |cff888888@ %s|r)", vCol, vStr, vmCol, profitData.vendorEffectiveMarginPct, vSaleStr))
                        end
                    end
                end
            end
        end
    end

    if not MarketSyncDB.EnableTooltipProb then return end

    -- 1. Check ProcessingData (Milling/Prospecting)
    if MarketSync.ProcessingData and MarketSync.ProcessingData[itemID] then
        local def = MarketSync.ProcessingData[itemID]
        local isShift = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
        local evTotal = 0
        local hasStale = false
        local missingOutputs = 0
        for _, y in ipairs(def.yields or {}) do
            local expected = ExpectedYield(y)
            local price, _, outStale = GetPriceInfoByItemID(y.itemID)
            if price and price > 0 then
                evTotal = evTotal + (price * expected)
                if outStale then hasStale = true end
            else
                missingOutputs = missingOutputs + 1
            end
        end

        if not isShift then
            if evTotal > 0 then
                tooltip:AddDoubleLine("|cffffd700" .. (def.type or "Processing") .. " Value:|r",
                    string.format("|cff00ff00%s|r", MarketSync.FormatMoney(NetMainAuctionValue(evTotal))))
            end
        else
            tooltip:AddLine(" ")
            tooltip:AddLine("|cffffd700MarketSync " .. (def.type or "Processing") .. "|r")
            for _, y in ipairs(def.yields or {}) do
                local yName = GetItemName(y.itemID) or ("Item " .. y.itemID)
                local expected = ExpectedYield(y)
                local priceInfo = ""
                local price = GetPriceInfoByItemID(y.itemID)
                if price and price > 0 then
                    priceInfo = " (" .. MarketSync.FormatMoney(price) .. ")"
                end
                
                local probStr = ""
                if y.prob and y.prob < 1.0 then
                    probStr = string.format(" %.0f%%", y.prob * 100)
                end
                
                tooltip:AddLine(string.format("- %sx %s%s%s", FormatExpectedQuantity(expected), yName, probStr, priceInfo), 0.85, 0.85, 0.85)
            end
            if evTotal > 0 then
                tooltip:AddLine(string.format("Net AH Value (-%d%%): %s", MAIN_AH_CUT_PERCENT,
                    MarketSync.FormatMoney(NetMainAuctionValue(evTotal))), 0, 1, 0)
                if hasStale then
                    tooltip:AddLine("(Based on stale data)", 1, 0.5, 0.5)
                end
            end
            if missingOutputs > 0 then
                tooltip:AddLine(string.format("(Partial value: %d output price%s missing)", missingOutputs,
                    missingOutputs == 1 and "" or "s"), 1, 0.5, 0.5)
            end
        end
    end

    -- Helper to check if another addon already printed breakdown info
    local function HasExternalBreakdown(tooltipObj, keyword)
        local tName = tooltipObj and tooltipObj.GetName and tooltipObj:GetName()
        if not tName or not tooltipObj.NumLines then return false end
        for i = 1, tooltipObj:NumLines() do
            local line = _G[tName .. "TextLeft" .. i]
            if line and line.GetText and line:GetText() and line:GetText():find(keyword) then
                return true
            end
        end
        return false
    end

    -- 2. Check Disenchanting
    if MarketSync.EstimateDisenchantEV and MarketSync.AreDisenchantValuesShown() then
        local quality, classID
        if link then
            _, _, quality, _, _, _, _, _, _, _, _, classID = SafeGetItemInfo(link)
        elseif itemID then
            _, _, quality, _, _, _, _, _, _, _, _, classID = SafeGetItemInfo(itemID)
        end

        local ilvl = 0
        if link then
            ilvl = SafeGetDetailedItemLevelInfo(link)
        elseif itemID then
            ilvl = SafeGetDetailedItemLevelInfo(itemID)
        end
        if (not ilvl or ilvl == 0) and link then
            ilvl = select(4, SafeGetItemInfo(link)) or 0
        end
        if (not ilvl or ilvl == 0) and itemID then
            ilvl = select(4, SafeGetItemInfo(itemID)) or 0
        end

        -- Never show Disenchant Value on a recipe tooltip (belt-and-suspenders for
        -- clients where GetItem/data.id points to the embedded crafted item).
        local isRecipeTooltip = (classID == 9)
        if not isRecipeTooltip and tooltip.GetName then
            local left1 = _G[tooltip:GetName() .. "TextLeft1"]
            local title = left1 and left1.GetText and left1:GetText()
            if type(title) == "string" and (title:find("^Pattern:") or title:find("^Plans:")
                or title:find("^Schematic:") or title:find("^Formula:") or title:find("^Recipe:")
                or title:find("^Manual:") or title:find("^Design:")) then
                isRecipeTooltip = true
            end
        end

        if not isRecipeTooltip and quality and quality >= 2 and quality <= 4 and (classID == 2 or classID == 4) and ilvl > 0 then
            local ev, stale, missing, _, partial, drops =
                MarketSync.EstimateDisenchantEV(quality, ilvl, classID, itemID)
            
            local isShift = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
            local approximate = MarketSync.IsDisenchantApproximate()

            if not isShift then
                if ev and ev > 0 then
                    tooltip:AddDoubleLine(approximate and "|cffffd700Disenchant Value (Beta):|r" or "|cffffd700Disenchant Value:|r",
                        string.format("|cff00ff00%s|r", MarketSync.FormatMoney(ev)))
                end
            else
                local addedHeader = false
                
                -- Only print full breakdown if Auctionator/TSM hasn't already done it
                if not HasExternalBreakdown(tooltip, "Disenchant") then
                    if type(drops) == "table" and #drops > 0 then
                        tooltip:AddLine(" ")
                        tooltip:AddLine("|cffffd700MarketSync Disenchanting|r")
                        addedHeader = true
                        local sortedDrops = {}
                        for _, drop in ipairs(drops) do
                            sortedDrops[#sortedDrops + 1] = drop
                        end
                        table.sort(sortedDrops, function(a, b)
                            local chanceA = tonumber(a.chance) or 0
                            local chanceB = tonumber(b.chance) or 0
                            if chanceA == chanceB then
                                return (tonumber(a.itemID) or 0) < (tonumber(b.itemID) or 0)
                            end
                            return chanceA > chanceB
                        end)

                        tooltip:AddLine("|cffaaaaaaChance · possible quantity|r", 0.67, 0.67, 0.67)
                        for _, drop in ipairs(sortedDrops) do
                            local yName = GetItemName(drop.itemID) or ("Item " .. tostring(drop.itemID))
                            local _, _, outputQuality = SafeGetItemInfo(drop.itemID)
                            if MarketSync.FormatColoredItemName then
                                yName = MarketSync.FormatColoredItemName(yName, outputQuality)
                            end
                            local minQty, maxQty
                            for _, outcome in ipairs(drop.outcomes or {}) do
                                local qty = tonumber(outcome.quantity)
                                if qty then
                                    minQty = minQty and math.min(minQty, qty) or qty
                                    maxQty = maxQty and math.max(maxQty, qty) or qty
                                end
                            end
                            local quantity = tostring(minQty or "?")
                            if maxQty and maxQty ~= minQty then quantity = quantity .. "-" .. tostring(maxQty) end
                            tooltip:AddLine(string.format("%.1f%%  ·  %sx %s",
                                (tonumber(drop.chance) or 0) * 100, quantity, yName), 0.85, 0.85, 0.85)
                        end
                    elseif MarketSync.Provider and MarketSync.Provider.GetActiveName
                        and MarketSync.Provider.GetActiveName() == "forever" then
                        tooltip:AddLine("|cffffaa00MarketSync: disenchant odds not verified for this item level.|r")
                    end
                end

                if ev and ev > 0 then
                    if not addedHeader then
                        tooltip:AddLine(" ")
                        tooltip:AddLine("|cffffd700MarketSync Disenchanting|r")
                    end
                    tooltip:AddLine(string.format("Net AH Value (-%d%%): %s", MAIN_AH_CUT_PERCENT,
                        MarketSync.FormatMoney(ev)), 0, 1, 0)
                    if stale then
                        tooltip:AddLine("(Based on stale data)", 1, 0.5, 0.5)
                    end
                    if partial or missing > 0 then
                        tooltip:AddLine(string.format("(Partial value: %d output price%s missing)", missing,
                            missing == 1 and "" or "s"), 1, 0.5, 0.5)
                    end
                end
                if approximate and (addedHeader or (ev and ev > 0)) then
                    tooltip:AddLine(MarketSync.FOREVER_DISENCHANT_NOTE, 1, 0.67, 0, true)
                end
            end
        end
    end
end

function MarketSync.HasExtraTooltipDetails(itemID, link)
    if not itemID then return false end
    if MarketSync.EstimateDisenchantEV and MarketSync.AreDisenchantValuesShown() then
        local quality, classID
        if link then _, _, quality, _, _, _, _, _, _, _, _, classID = SafeGetItemInfo(link)
        else _, _, quality, _, _, _, _, _, _, _, _, classID = SafeGetItemInfo(itemID) end
        local ilvl = (link and SafeGetDetailedItemLevelInfo(link)) or (itemID and SafeGetDetailedItemLevelInfo(itemID)) or 0
        if classID ~= 9 and quality and quality >= 2 and quality <= 4 and (classID == 2 or classID == 4) and ilvl > 0 then
            local ev, _, _, _, _, drops = MarketSync.EstimateDisenchantEV(quality, ilvl, classID, itemID)
            if ev and ev > 0 and drops and #drops > 0 then return true end
        end
    end
    if MarketSync.ProcessingData and MarketSync.ProcessingData[itemID] then return true end
    if MarketSync.GetRecipeForOutput and MarketSync.GetRecipeForOutput(itemID) then return true end
    return false
end

-- What the price tooltip did last, for /ms tooltip.
MarketSync.TooltipStats = MarketSync.TooltipStats or { calls = 0, installedVia = nil }

local function OnTooltipSetItem(tooltip, data)
    if not tooltip then return end
    -- Both hook paths may fire for one tooltip on some clients; add the lines once
    -- per item and details-key state. OnTooltipCleared and the details-key refresh
    -- reset this.
    local link
    if tooltip.GetItem then
        local _, itemLink = tooltip:GetItem()
        link = itemLink
    end
    if MarketSync.IsSecretValue and MarketSync.IsSecretValue(link) then link = nil end
    local id = type(link) == "string" and link:match("item:([%-%d:]+)")
    if not id and data and not (MarketSync.IsSecretValue and MarketSync.IsSecretValue(data.id)) then
        id = data.id
    end
    local stamp = tostring(id and tostring(id):match("^%-?%d+") or "") .. ((MarketSync.IsDetailsKeyDown
        and MarketSync.IsDetailsKeyDown()) and ":shift" or ":norm")
    if tooltip.MarketSyncProcessingItem == stamp then return end
    tooltip.MarketSyncProcessingItem = stamp
    local stats = MarketSync.TooltipStats
    stats.calls = stats.calls + 1
    local before = tooltip and tooltip.NumLines and tooltip:NumLines() or 0
    local ok, err = pcall(AddPriceLines, tooltip, data)
    local after = tooltip and tooltip.NumLines and tooltip:NumLines() or 0
    stats.lastLinesAdded = after - before
    stats.lastAt = GetTime and GetTime() or nil
    if not ok then
        stats.lastError = tostring(err)
        if MarketSync.Debug then MarketSync.Debug("Price tooltip error: " .. tostring(err)) end
    end
    -- Resize for the added lines (other tooltip addons may already have shown it).
    if after > before and tooltip.Show then tooltip:Show() end
end
MarketSync.PriceTooltipHook = OnTooltipSetItem

-- World-object mouseover lookup for Herbs and Mining nodes (lowercased node
-- name -> primary yielded itemID + label). Covers Classic / Forever / TBC / WotLK.
local GATHER_NODE_ITEMS = {
    -- Herbs
    ["peacebloom"] = { id = 2447, kind = "Herb" },
    ["silverleaf"] = { id = 765, kind = "Herb" },
    ["earthroot"] = { id = 2449, kind = "Herb" },
    ["mageroyal"] = { id = 785, kind = "Herb" },
    ["briarthorn"] = { id = 2450, kind = "Herb" },
    ["stranglekelp"] = { id = 3820, kind = "Herb" },
    ["bruiseweed"] = { id = 2453, kind = "Herb" },
    ["wild steelbloom"] = { id = 3355, kind = "Herb" },
    ["grave moss"] = { id = 3369, kind = "Herb" },
    ["kingsblood"] = { id = 3356, kind = "Herb" },
    ["liferoot"] = { id = 3357, kind = "Herb" },
    ["fadeleaf"] = { id = 3818, kind = "Herb" },
    ["goldthorn"] = { id = 3821, kind = "Herb" },
    ["khadgar's whisker"] = { id = 3358, kind = "Herb" },
    ["wintersbite"] = { id = 3819, kind = "Herb" },
    ["firebloom"] = { id = 4625, kind = "Herb" },
    ["purple lotus"] = { id = 8831, kind = "Herb" },
    ["arthas' tears"] = { id = 8836, kind = "Herb" },
    ["sungrass"] = { id = 8838, kind = "Herb" },
    ["blindweed"] = { id = 8839, kind = "Herb" },
    ["ghost mushroom"] = { id = 8845, kind = "Herb" },
    ["gromsblood"] = { id = 8846, kind = "Herb" },
    ["golden sansam"] = { id = 13464, kind = "Herb" },
    ["dreamfoil"] = { id = 13463, kind = "Herb" },
    ["mountain silversage"] = { id = 13465, kind = "Herb" },
    ["plaguebloom"] = { id = 13466, kind = "Herb" },
    ["icecap"] = { id = 13467, kind = "Herb" },
    ["black lotus"] = { id = 13468, kind = "Herb" },
    ["felweed"] = { id = 22785, kind = "Herb" },
    ["dreaming glory"] = { id = 22786, kind = "Herb" },
    ["ragveil"] = { id = 22787, kind = "Herb" },
    ["flame cap"] = { id = 22788, kind = "Herb" },
    ["terocone"] = { id = 22789, kind = "Herb" },
    ["ancient lichen"] = { id = 22790, kind = "Herb" },
    ["netherbloom"] = { id = 22791, kind = "Herb" },
    ["nightmare vine"] = { id = 22792, kind = "Herb" },
    ["mana thistle"] = { id = 22793, kind = "Herb" },
    ["goldclover"] = { id = 36901, kind = "Herb" },
    ["tiger lily"] = { id = 36904, kind = "Herb" },
    ["talandra's rose"] = { id = 36907, kind = "Herb" },
    ["adder's tongue"] = { id = 36903, kind = "Herb" },
    ["lichbloom"] = { id = 36905, kind = "Herb" },
    ["icethorn"] = { id = 36906, kind = "Herb" },
    ["frost lotus"] = { id = 36908, kind = "Herb" },
    -- Mining nodes
    ["copper vein"] = { id = 2770, kind = "Ore" },
    ["tin vein"] = { id = 2771, kind = "Ore" },
    ["silver vein"] = { id = 2775, kind = "Ore" },
    ["iron deposit"] = { id = 2772, kind = "Ore" },
    ["gold vein"] = { id = 2776, kind = "Ore" },
    ["mithril deposit"] = { id = 3858, kind = "Ore" },
    ["ooze covered mithril deposit"] = { id = 3858, kind = "Ore" },
    ["truesilver deposit"] = { id = 7911, kind = "Ore" },
    ["ooze covered truesilver deposit"] = { id = 7911, kind = "Ore" },
    ["small thorium vein"] = { id = 10620, kind = "Ore" },
    ["rich thorium vein"] = { id = 10620, kind = "Ore" },
    ["ooze covered thorium vein"] = { id = 10620, kind = "Ore" },
    ["ooze covered rich thorium vein"] = { id = 10620, kind = "Ore" },
    ["dark iron deposit"] = { id = 11370, kind = "Ore" },
    ["small obsidian chunk"] = { id = 22202, kind = "Ore" },
    ["large obsidian chunk"] = { id = 22203, kind = "Ore" },
    ["fel iron deposit"] = { id = 23424, kind = "Ore" },
    ["adamantite deposit"] = { id = 23425, kind = "Ore" },
    ["rich adamantite deposit"] = { id = 23425, kind = "Ore" },
    ["khorium vein"] = { id = 23426, kind = "Ore" },
    ["cobalt deposit"] = { id = 36909, kind = "Ore" },
    ["rich cobalt deposit"] = { id = 36909, kind = "Ore" },
    ["saronite deposit"] = { id = 36912, kind = "Ore" },
    ["rich saronite deposit"] = { id = 36912, kind = "Ore" },
    ["titanium vein"] = { id = 36910, kind = "Ore" },
}
MarketSync.GATHER_NODE_ITEMS = GATHER_NODE_ITEMS

local function AddGatherNodePriceLines(tooltip)
    if not MarketSyncDB or not tooltip then return end
    if MarketSyncDB.EnableTooltipAuctionPrice == false or MarketSyncDB.EnableTooltipNodePrice == false then return end
    if tooltip.GetItem then
        local _, itemLink = tooltip:GetItem()
        if itemLink then return end
    end
    if tooltip.GetUnit then
        local _, unit = tooltip:GetUnit()
        if unit then return end
    end
    local tName = tooltip.GetName and tooltip:GetName()
    if not tName then return end
    local left1 = _G[tName .. "TextLeft1"]
    local title = left1 and left1.GetText and left1:GetText()
    if not title or (MarketSync.IsSecretValue and MarketSync.IsSecretValue(title)) then return end
    local clean = tostring(title):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$"):lower()
    local node = GATHER_NODE_ITEMS[clean]
    if not node then return end
    local isShift = MarketSync.IsDetailsKeyDown and MarketSync.IsDetailsKeyDown()
    local stamp = clean .. (isShift and ":shift" or ":norm")
    if tooltip.MarketSyncNodeStamp == stamp then return end
    tooltip.MarketSyncNodeStamp = stamp

    local priceInfo = MarketSync.GetItemPriceAndScanInfo
        and MarketSync.GetItemPriceAndScanInfo(node.id, { allowDataPack = true })
    if priceInfo and priceInfo.price and priceInfo.price > 0 then
        local priceStr = MarketSync.FormatMoneyColored and MarketSync.FormatMoneyColored(priceInfo.price)
            or MarketSync.FormatMoney(priceInfo.price)
        tooltip:AddDoubleLine(string.format("|cffffd700MarketSync AH (%s):|r", node.kind), priceStr)
        if isShift then
            local ageStr = MarketSync.FormatRelativeTime and MarketSync.FormatRelativeTime(priceInfo.scanTime, priceInfo.ageDays) or "Today"
            tooltip:AddDoubleLine("|cff888888Scanned:|r", string.format("|cffaaaaaa%s (%s)|r", ageStr, priceInfo.source or "MarketSync"))
        end
        if tooltip.Show then tooltip:Show() end
    elseif isShift then
        tooltip:AddDoubleLine(string.format("|cffffd700MarketSync AH (%s):|r", node.kind), "|cff888888No scan data|r")
        if tooltip.Show then tooltip:Show() end
    end
end

-- Installed at login, after every addon has registered its own hooks.
-- Both hook paths are installed: the Anniversary client has TooltipDataProcessor,
-- but its item tooltips never run its callbacks (the hook ran 0 times there),
-- while OnTooltipSetItem still fires. The stamp in OnTooltipSetItem keeps a
-- client that fires both from adding the lines twice.
function MarketSync.InstallPriceTooltip()
    local stats = MarketSync.TooltipStats
    if stats.installedVia then return end
    local paths = {}
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, OnTooltipSetItem)
        if Enum.TooltipDataType.Object then
            TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, AddGatherNodePriceLines)
        end
        paths[#paths + 1] = "TooltipDataProcessor"
    end
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HookScript then
            -- Modern clients refuse OnTooltipSetItem; that refusal is expected.
            if pcall(tip.HookScript, tip, "OnTooltipSetItem", OnTooltipSetItem) then
                if tip == GameTooltip then paths[#paths + 1] = "OnTooltipSetItem" end
            end
            if tip == GameTooltip then
                pcall(tip.HookScript, tip, "OnShow", AddGatherNodePriceLines)
            end
            pcall(tip.HookScript, tip, "OnTooltipCleared", function(self)
                self.MarketSyncProcessingItem = nil
                self.MarketSyncNodeStamp = nil
            end)
        end
    end
    stats.installedVia = #paths > 0 and table.concat(paths, " + ") or nil
end

-- /ms tooltip: whether the price hook is installed and running, and what the
-- price lookup finds for the item in the open tooltip.
function MarketSync.PrintTooltipDiagnostics()
    local function Say(msg) print("|cffffd700[MarketSync tooltip]|r " .. msg) end
    local stats = MarketSync.TooltipStats or { calls = 0 }
    local now = GetTime and GetTime() or 0
    Say(string.format("Price hook: %s; ran %d time(s)%s.",
        stats.installedVia and ("installed via " .. stats.installedVia) or "|cffff4040not installed|r",
        stats.calls or 0,
        stats.lastAt and string.format("; last run %.0fs ago added %d line(s)", now - stats.lastAt, stats.lastLinesAdded or 0) or ""))
    if stats.lastError then Say("|cffff4040Last error:|r " .. stats.lastError) end
    local db = MarketSyncDB or {}
    Say(string.format("Settings: auction price %s, craft cost %s, details key %s.",
        db.EnableTooltipAuctionPrice == false and "off" or "on",
        db.EnableTooltipCraftCost == false and "off" or "on",
        db.TooltipModifier or "SHIFT"))
    local name, link
    if GameTooltip and GameTooltip.IsShown and GameTooltip:IsShown() and GameTooltip.GetItem then
        name, link = GameTooltip:GetItem()
    end
    if not link then
        Say("Hover an item so its tooltip is open, then run /ms tooltip again to check its price.")
        return
    end
    local itemID = tonumber(tostring(link):match("item:(%d+)"))
    local realmKey = MarketSync.GetFactionRealmKey and MarketSync.GetFactionRealmKey() or "?"
    Say(string.format("Item: %s (ID %s), realm data %s.", tostring(name), tostring(itemID), tostring(realmKey)))
    local info = MarketSync.GetItemPriceAndScanInfo and MarketSync.GetItemPriceAndScanInfo(link, { allowDataPack = true })
    if info and info.price then
        local format = MarketSync.FormatMoney or tostring
        Say(string.format("Price: %s from %s, scanned %s.", format(info.price), tostring(info.source),
            MarketSync.FormatRelativeTime and MarketSync.FormatRelativeTime(info.scanTime, info.ageDays) or "?"))
    else
        Say("No MarketSync price for this item in this realm's data.")
    end
end

do
    local installer = CreateFrame and CreateFrame("Frame")
    if installer and installer.RegisterEvent and installer.SetScript then
        installer:RegisterEvent("PLAYER_LOGIN")
        installer:SetScript("OnEvent", function(self)
            if self.UnregisterEvent then self:UnregisterEvent("PLAYER_LOGIN") end
            MarketSync.InstallPriceTooltip()
        end)
    end
    -- Loaded after login (e.g. a load-on-demand reload path): install now.
    if IsLoggedIn and IsLoggedIn() then MarketSync.InstallPriceTooltip() end
end
-- ================================================================
-- ITEM HISTORY DATA EXTRACTION
-- ================================================================

-- Convert a bucket offset (0-47) on a given scanDay to a human-readable time string
function MarketSync.BucketOffsetToTime(bucketOffset)
    local hours = math.floor(bucketOffset / 2)
    local mins = (bucketOffset % 2 == 0) and "00" or "30"
    return string.format("%d:%s", hours, mins)
end

-- Returns a flat list of data points for the graph and scan table.
-- When granular PersonalData is available, each 30-min bucket becomes
-- its own data point. Otherwise, falls back to daily Auctionator aggregates.
local function ResolveHistoryDBKey(input)
    local itemID, suffix
    if MarketSync.ParseItemIDFromDBKey then
        itemID, suffix = MarketSync.ParseItemIDFromDBKey(input)
    end
    if itemID and suffix and suffix ~= 0 then
        return string.format("p:%d:%d", itemID, suffix)
    end
    if itemID and (type(input) == "number"
        or (type(input) == "string" and (input:match("^%d+$") or input:match("item:%d+")))) then
        return tostring(itemID)
    end
    return input
end

-- Data Pack record for one item in the partition this character plays on
-- (e.g. "pvp@Alliance", "us@Commodities", or "pagle@CrossFaction"). Other
-- rulesets, regions, and factions are never mixed in. h[scanDay] holds every
-- hourly snapshot in the granular "offset:price:qty" format, so the Data Pack
-- gets the same history as in-game scans.
function MarketSync.GetDataPackRecord(dbKey)
    if not dbKey then return nil end
    local part
    if MarketSync.EnsureCurrentDataPack then
        part = MarketSync.EnsureCurrentDataPack()
    end
    local rec = type(part) == "table" and part[dbKey]
    if type(rec) == "table" and type(rec.h) == "table" then return rec end
    return nil
end

-- opts.source selects the history: "local" (Personal, Guild and Auctionator,
-- the default), "neutral" (Neutral AH only), or "datapack" (Data Pack only).
function MarketSync.GetItemHistory(dbKey, opts)
    dbKey = ResolveHistoryDBKey(dbKey)
    local source = opts and opts.source or "local"
    local pData, priceData, meta
    local defaultSource = "Personal"
    if source == "neutral" then
        local rdb = MarketSync.GetRealmDB()
        pData = rdb.NeutralData and rdb.NeutralData[dbKey]
        meta = rdb.NeutralMeta and rdb.NeutralMeta[dbKey]
        defaultSource = "Neutral"
    elseif source == "datapack" then
        pData = MarketSync.GetDataPackRecord(dbKey)
        defaultSource = "Data Pack"
    else
        local rdbLocal = MarketSyncDB and MarketSync.GetRealmDB and MarketSync.GetRealmDB() or {}
        local pRow = rdbLocal.PersonalData and rdbLocal.PersonalData[dbKey]
        local gRow = rdbLocal.GuildData and rdbLocal.GuildData[dbKey]
        if MarketSync.WithArchivedHistory then
            if pRow then pRow = MarketSync.WithArchivedHistory(pRow, "PersonalData", dbKey) end
            if gRow then gRow = MarketSync.WithArchivedHistory(gRow, "GuildData", dbKey) end
        end
        if source == "guild" then
            pData = gRow
            defaultSource = "Guild"
        elseif source == "personal" then
            pData = pRow
            defaultSource = (pRow and pRow.source) or "Personal"
        elseif pRow and gRow then
            -- Unified view: merge history days from both stores, preferring the
            -- newer row for overlapping days and attribution.
            local mergedH = {}
            local timeOf = MarketSync.GetEntryObservedTime
            local guildNewer = ((timeOf and timeOf(gRow)) or 0) > ((timeOf and timeOf(pRow)) or 0)
            local first = guildNewer and pRow or gRow
            local second = guildNewer and gRow or pRow
            for dk, hv in pairs(first.h or {}) do mergedH[dk] = hv end
            for dk, hv in pairs(second.h or {}) do mergedH[dk] = hv end
            pData = setmetatable({ h = mergedH }, { __index = second })
            defaultSource = guildNewer and "Guild" or ((pRow.source) or "Personal")
        elseif gRow then
            pData = gRow
            defaultSource = "Guild"
        else
            pData = pRow
            defaultSource = (pRow and pRow.source) or "Personal"
        end
        priceData = Auctionator and Auctionator.Database and Auctionator.Database.db and Auctionator.Database.db[dbKey]
    end
    if (not priceData or not priceData.h) and (not pData or not pData.h) then return {} end

    local history = {}
    meta = meta or (MarketSyncDB and MarketSync.GetRealmDB and MarketSync.GetRealmDB().ItemMetadata and MarketSync.GetRealmDB().ItemMetadata[dbKey])
    local FromBase36 = MarketSync.FromBase36

    -- Track which days have granular data so we don't double-count
    local granularDays = {}

    -- 1. Unpack granular timeseries strings and compact summaries from PersonalData
    if pData and pData.h then
        for dayStr, histStr in pairs(pData.h) do
            if histStr and histStr ~= "" then
                if MarketSync.IsCompactRecord and MarketSync.IsCompactRecord(histStr) then
                    local parsed = MarketSync.ParseCompactRecord and MarketSync.ParseCompactRecord(histStr)
                    if parsed then
                        local day = tonumber(dayStr)
                        local isWeekly = false
                        if not day and type(dayStr) == "string" and dayStr:sub(1, 2) == "W_" then
                            local weekNum = tonumber(dayStr:sub(3))
                            if weekNum then
                                day = weekNum * 7
                                isWeekly = true
                            end
                        end
                        if day then
                            granularDays[tostring(day)] = true
                            local timeLabel = isWeekly and "Weekly Avg" or "Daily Avg"
                            table.insert(history, {
                                day = day,
                                bucketOffset = nil,
                                sortKey = (day * 100) + 48,
                                high = parsed.max,
                                low = parsed.min,
                                price = parsed.avg,
                                quantity = parsed.volume,
                                source = (defaultSource == "Guild" and meta and meta.lastSource
                                    and (meta.lastSource:match("^([^%-]+)") or meta.lastSource))
                                    or defaultSource,
                                timeLabel = timeLabel,
                                isGranular = false,
                                isCompact = true,
                                isWeekly = isWeekly,
                            })
                        end
                    end
                else
                    local day = tonumber(dayStr)
                    if day then
                        granularDays[dayStr] = true
                        for b_offs, p_b36, q_b36 in string.gmatch(histStr, "(%d+):([%w%-]+):([%w%-]+)") do
                            local bucketOffset = tonumber(b_offs)
                            local price = FromBase36(p_b36)
                            local qty = FromBase36(q_b36)
                            if price and price > 0 then
                                -- Per-day source attribution (only override with guild metadata when
                                -- the row isn't explicitly a Data Pack row).
                                local source = defaultSource
                                if defaultSource ~= "Data Pack" and meta and meta.days and meta.days[dayStr] then
                                    local s = MarketSync.UnpackMetaDay and MarketSync.UnpackMetaDay(meta.days[dayStr])
                                    if s then source = s:match("^([^%-]+)") or s end
                                elseif defaultSource == "Guild" and meta and meta.lastSource then
                                    source = meta.lastSource:match("^([^%-]+)") or meta.lastSource
                                end

                                table.insert(history, {
                                    day = day,
                                    bucketOffset = bucketOffset,
                                    -- sortKey: scanDay * 100 + bucketOffset gives chronological ordering
                                    sortKey = (day * 100) + bucketOffset,
                                    high = price,
                                    low = price,
                                    price = price,
                                    quantity = qty,
                                    source = source,
                                    timeLabel = MarketSync.BucketOffsetToTime and MarketSync.BucketOffsetToTime(bucketOffset) or "",
                                    isGranular = true,
                                })
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2. Fill any days that DON'T have granular data with daily aggregate fallback
    if priceData and priceData.h then
        for dayStr, highPrice in pairs(priceData.h) do
            local day = tonumber(dayStr)
            if day and not granularDays[dayStr] then
                local lowPrice = priceData.l and priceData.l[dayStr] or highPrice
                local qty = priceData.a and priceData.a[dayStr] or 0

                local source = defaultSource
                if defaultSource ~= "Data Pack" and meta and meta.days and meta.days[dayStr] then
                    local s = MarketSync.UnpackMetaDay and MarketSync.UnpackMetaDay(meta.days[dayStr])
                    if s then source = s:match("^([^%-]+)") or s end
                elseif defaultSource == "Guild" and meta and meta.lastSource then
                    source = meta.lastSource:match("^([^%-]+)") or meta.lastSource
                end

                table.insert(history, {
                    day = day,
                    bucketOffset = nil,
                    sortKey = day * 100,
                    high = highPrice,
                    low = lowPrice,
                    price = highPrice,
                    quantity = qty,
                    source = source,
                    isGranular = false,
                })
            end
        end
    end

    if source == "datapack" then
        for _, entry in ipairs(history) do entry.source = "Data Pack" end
    end

    -- Sort newest first (highest sortKey first)
    table.sort(history, function(a, b) return a.sortKey > b.sortKey end)
    return history
end

-- Returns ONLY the granular 30-min data points for analytics algorithms.
-- Compact daily/weekly records are skipped to preserve intraday accuracy.
-- Each entry: { day, bucketOffset, price, quantity, timestamp }
function MarketSync.GetGranularHistory(dbKey)
    dbKey = ResolveHistoryDBKey(dbKey)
    local realmDB = MarketSync.GetRealmDB and MarketSync.GetRealmDB()
    local pRow = realmDB and realmDB.PersonalData and realmDB.PersonalData[dbKey]
    local gRow = realmDB and realmDB.GuildData and realmDB.GuildData[dbKey]
    if MarketSync.WithArchivedHistory then
        if pRow then pRow = MarketSync.WithArchivedHistory(pRow, "PersonalData", dbKey) end
        if gRow then gRow = MarketSync.WithArchivedHistory(gRow, "GuildData", dbKey) end
    end
    local mergedH = {}
    local hasAny = false
    if pRow and type(pRow.h) == "table" then
        for dayStr, histStr in pairs(pRow.h) do
            mergedH[dayStr] = histStr
            hasAny = true
        end
    end
    if gRow and type(gRow.h) == "table" then
        for dayStr, histStr in pairs(gRow.h) do
            if not mergedH[dayStr] or #tostring(histStr) > #tostring(mergedH[dayStr]) then
                mergedH[dayStr] = histStr
            end
            hasAny = true
        end
    end
    if not hasAny then return {} end
    local pData = { h = mergedH }

    local FromBase36 = MarketSync.FromBase36
    local points = {}

    for dayStr, histStr in pairs(pData.h) do
        -- Skip compact summaries (not 30-min bucket points)
        if not (MarketSync.IsCompactRecord and MarketSync.IsCompactRecord(histStr)) and not (type(dayStr) == "string" and dayStr:sub(1, 2) == "W_") then
            local day = tonumber(dayStr)
            if day and histStr and histStr ~= "" then
                for b_offs, p_b36, q_b36 in string.gmatch(histStr, "(%d+):([%w%-]+):([%w%-]+)") do
                    local bucketOffset = tonumber(b_offs)
                    local price = FromBase36(p_b36)
                    local qty = FromBase36(q_b36)
                    if price and price > 0 then
                        -- Reconstruct approximate UNIX timestamp for this data point
                        local dayTimestamp = MarketSync.ScanDayToTimestamp and MarketSync.ScanDayToTimestamp(day)
                        if not dayTimestamp then
                            local scan0 = (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0)
                                or (MarketSync and MarketSync.SCAN_DAY_0)
                                or 1577836800
                            dayTimestamp = (day > 10000 and (day * 86400)) or (scan0 + (day * 86400))
                        end
                        local pointTimestamp = dayTimestamp + (bucketOffset * 1800)

                        table.insert(points, {
                            day = day,
                            bucketOffset = bucketOffset,
                            price = price,
                            quantity = qty,
                            timestamp = pointTimestamp,
                            timeLabel = MarketSync.BucketOffsetToTime and MarketSync.BucketOffsetToTime(bucketOffset) or "",
                        })
                    end
                end
            end
        end
    end

    table.sort(points, function(a, b) return a.timestamp < b.timestamp end)
    return points
end

-- ============================================================================
-- Analytics history filter (pure functions, no frames)
-- ============================================================================
-- Filters the newest-first list from GetItemHistory. Modes:
--   events  filter.count = number of newest observations (nil = all)
--   date    filter.fromDay / filter.toDay = unix days, inclusive (nil = open end)
--   week    filter.weekIndex = week from AnalyticsWeekIndex (Monday-based)
--   time    filter.bucketOffset = 0..47, one half-hour slot on every day
-- Day values use unix days, the same scale as MarketSync.ScanDayToTimestamp.

local ANALYTICS_DAYS_BEFORE_MONTH = { 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334 }
local ANALYTICS_MONTH_LENGTH = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- Unix day for a Gregorian date (days since 1970-01-01, UTC).
local function CivilToUnixDay(y, m, d)
    local yy = m <= 2 and (y - 1) or y
    local era = math.floor(yy / 400)
    local yoe = yy - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

-- Unix day for a scan day in either scale (small values are Auctionator-epoch days).
function MarketSync.UnixDayOfScanDay(scanDay)
    local day = tonumber(scanDay)
    if not day then return nil end
    if day > 10000 then return day end
    return math.floor(MarketSync.ScanDayToTimestamp(day) / 86400)
end

-- Parses "YYYY-MM-DD" to a unix day, or nil when the text is not a real date.
function MarketSync.ParseAnalyticsDate(text)
    local y, m, d = tostring(text or ""):match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    if m < 1 or m > 12 or d < 1 then return nil end
    local leap = (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
    local maxDay = ANALYTICS_MONTH_LENGTH[m] + ((m == 2 and leap) and 1 or 0)
    if d > maxDay then return nil end
    return CivilToUnixDay(y, m, d)
end

-- Parses "HH:MM" (UTC) to a half-hour bucket offset 0..47, or nil.
function MarketSync.ParseAnalyticsTime(text)
    local h, mi = tostring(text or ""):match("^(%d%d?):(%d%d)$")
    if not h then return nil end
    h, mi = tonumber(h), tonumber(mi)
    if h > 23 or mi > 59 then return nil end
    return h * 2 + math.floor(mi / 30)
end

-- Monday-based week index for a unix day (1970-01-01 was a Thursday).
function MarketSync.AnalyticsWeekIndex(unixDay)
    return math.floor((unixDay + 3) / 7)
end

-- Unix day of the Monday that starts a week index.
function MarketSync.AnalyticsWeekStartDay(weekIndex)
    return weekIndex * 7 - 3
end

-- Sorted list of week indexes that have at least one observation.
function MarketSync.ListAnalyticsWeeks(history)
    local seen, weeks = {}, {}
    for _, entry in ipairs(history or {}) do
        local unixDay = MarketSync.UnixDayOfScanDay(entry.day)
        if unixDay then
            local w = MarketSync.AnalyticsWeekIndex(unixDay)
            if not seen[w] then
                seen[w] = true
                weeks[#weeks + 1] = w
            end
        end
    end
    table.sort(weeks)
    return weeks
end

function MarketSync.FilterAnalyticsHistory(history, filter)
    history = history or {}
    filter = filter or {}
    local mode = filter.mode or "events"
    local out = {}

    if mode == "events" then
        local limit = filter.count or #history
        for i = 1, math.min(limit, #history) do
            out[#out + 1] = history[i]
        end
        return out
    end

    for _, entry in ipairs(history) do
        local unixDay = MarketSync.UnixDayOfScanDay(entry.day)
        local keep = false
        if unixDay then
            if mode == "date" then
                keep = (not filter.fromDay or unixDay >= filter.fromDay)
                    and (not filter.toDay or unixDay <= filter.toDay)
            elseif mode == "week" then
                keep = filter.weekIndex ~= nil and MarketSync.AnalyticsWeekIndex(unixDay) == filter.weekIndex
            elseif mode == "time" then
                keep = entry.isGranular == true and entry.bucketOffset == filter.bucketOffset
            end
        end
        if keep then out[#out + 1] = entry end
    end
    return out
end
