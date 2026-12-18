# MarketSync 0.9.8-rc5

Release candidate supporting **Forever (`1.60.1`)**, **Classic Era / SoD (`1.15.8`, `1.15.9`)**, **Anniversary / TBC (`2.5.5`, `2.5.6`)**, **Classic Progression (`3.80.0`, `5.5.3`, `5.5.4`)**, and **Retail (`12.0.0`–`12.1.7`)**. Auctionator is optional.

## Auctionator & Data Pack Fixes

- **Auctionator Craft & Tooltip Parity**: Resolved price mixing when running Auctionator alongside MarketSync. `AuctionatorProvider` now compares recency against Auctionator's live database (persisting `LastAuctionatorScanTime` across reloads so fresh Auctionator scans beat older guild/personal entries while strictly newer guild syncs still win), normalizes `"i:<id>"` keys and day epochs in `SnapshotPersonalScan`, clears old `"Data Pack"` tags on real scans, and immediately refreshes Professions overlays and recipe-list arrows when Auctionator updates prices.
- **Standalone Data Pack Loading & Error Feedback**: Hardened `LoadMatchingPackAddon` to initialize `MarketSyncData` before `LoadAddOn()` and report exact load errors (`DISABLED`, `DEP_MISSING`, `INCOMPATIBLE`) with retry support instead of misleadingly showing `"Imported 0 prices"`.

## UI Polish

- **Analytics Single-Line Banner & Hover Tooltip**: Prevented long item names and subtitles in the Analytics banner from wrapping onto `Historical Price Trend`; hovering the icon, title, or subtitle displays the full item tooltip.
- **Recipe-List `[N]` Craftable Quantity Protection**: Right-edge Gold Profit and ROI % text now also inspects child frames and Blizzard's live `numAvailable` count (`[10]`, `[11]`, etc.) so colliding text hides cleanly without touching the recipe name or left-gutter profit arrows.
