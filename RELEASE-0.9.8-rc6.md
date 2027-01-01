# MarketSync 0.9.8-rc6

Pre-release build introducing **Protocol 3 compact guild sync**, **memory & deduplication improvements**, **gathering node tooltip pricing**, and **WoW Forever Addon Compartment support**.

## Highlights

### Protocol 3 Compact Guild Sync
- Added delimiter-safe and WoW-escape-safe **Base-82** encoding (`ToBase82` / `FromBase82`) and compact **`D3;`** frame format with chunk-level `@day:offset:` header hoisting and ascending `itemID` delta encoding.
- **70.3% smaller wire payloads** in benchmark testing (61 items: `8 frames / 1,894 B` → `3 frames / 562 B`), delivering >3× more items/sec at the exact same `640 B/s` byte budget.
- Automatic peer negotiation: Protocol 3 clients interoperate with Protocol 2 clients and fall back to `DATA;` frames when a recent listener advertises Protocol 2.
- Latest-only bootstrap on `baseRevision == 0` so fresh peers catch up quickly with current prices.
- Added Protocol 3 telemetry (`RxChunks`, `RxRecordsTotal`, `RxBytesRate`, `RxFramesRate`, `[Rx Start]` / `[Rx Progress]` logs) and excluded `WHISPER` traffic from competing-channel byte throttling.

### Memory & Storage Streamlining
- Added **`MarketSync.DeduplicateRealmStores`** (runs at login and after guild sync commits) so each item lives only in whichever store holds its newest observation while preserving missing history days.
- Built **`LatestCache` directly** from raw saved data (`BuildLatestIndexDirect`) instead of allocating both `PersonalIndex` and `GuildIndex` first (eliminating the 3× build spike).
- Tooltips (`GetAuctionPrice`, `GetAuctionAge`, `ForeverProvider.GetSnapshot`) read from `LatestCache` when resident, and single-item scans patch `LatestCache` in place without invalidating it.
- Fixed Low RAM Mode so the `Latest` tab no longer auto-loads on open, `btnLoad` and Processing both use `BuildLatestIndexDirect`, and `InvalidateIndexCache` / `PurgeIdleLowRamSources` guard `latestDirectBuilding`.
- Compacted **`ItemMetadata.days`** into packed `"source|timestamp"` strings and capped per-item day history to 2 recent days (cutting metadata footprint by ~73% in live testing).
- Updated **History kept** presets to **Light (1d hot) / Standard (7d hot, new default) / Full (14d hot, opt-in)**.

### Tooltips, Analytics & UI
- **Recipe tooltip fix:** `AddPriceLines` now prefers `TooltipDataProcessor`'s `data.id` over embedded crafted items so recipes (e.g., `Pattern: Stormrider's Leather Armor`) no longer show `Disenchant Value` or look up the crafted piece's price.
- **Herb & Mining node tooltips:** Hovering Classic / Forever / TBC / WotLK herbs and mining veins now shows `MarketSync AH (Herb/Ore):` prices before harvesting.
- **Individual scan refresh:** Single-item scans now refresh `LatestCache` in place and update `ItemMetadata.lastSource = "Personal"`.
- **Analytics parity:** `GetItemHistory` and `GetGranularHistory` now merge `PersonalData` and `GuildData`, fix Personal / Data Pack / Guild attribution, and refresh left-sidebar prices (`Recent Scans` & `Favorites`) when switching sources (`Local + Sync` / `Neutral AH` / `Data Pack`).
- **WoW Forever Addon Compartment:** Added MarketSync to the minimap Addon Compartment dropdown via `.toc` hooks sharing the minimap button's click actions and tooltip.
- **Alerts `g.s.c` input:** Alert price box now accepts dot notation (e.g. `1.1.1` → `1g 1s 1c`) and auto-formats on Enter/focus loss.
- **Exact diagnostics:** Removed extrapolated `~MB` table estimates from Debugging & Task Manager so only client-measured addon RAM and exact row counts are shown.

## Upgrade Notes
- Older Protocol 2 clients will pause data sync and print an update prompt upon seeing a Protocol 3 peer until updated.
- Restart WoW (not just `/reload`) to see MarketSync inside the minimap Addon Compartment dropdown.
- No Data Pack rebuild is required.
