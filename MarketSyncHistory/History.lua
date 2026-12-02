-- MarketSync History: older price history, stored outside MarketSync's own saved
-- data. This addon is load-on-demand: MarketSync loads it when Analytics opens,
-- and it stays out of memory for the rest of normal play. MarketSync moves days
-- older than the recent-detail window here after it loads (HistoryArchive.lua).
local addonName = ...

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, _, loaded)
    if loaded ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    MarketSyncHistoryDB = type(MarketSyncHistoryDB) == "table" and MarketSyncHistoryDB or {}
    MarketSyncHistoryDB.version = MarketSyncHistoryDB.version or 1
    MarketSyncHistoryDB.realms = MarketSyncHistoryDB.realms or {}
    if MarketSync and MarketSync.AttachHistoryArchive then
        MarketSync.AttachHistoryArchive(MarketSyncHistoryDB)
    end
end)
