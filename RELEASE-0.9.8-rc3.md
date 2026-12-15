# MarketSync 0.9.8-rc3

Release candidate supporting **Forever (`1.60.1`)**, **Classic Era / SoD (`1.15.8`, `1.15.9`)**, **Anniversary / TBC (`2.5.5`, `2.5.6`)**, **Classic Progression (`3.8.0`, `5.5.3`)**, and **Retail (`12.0.0`, `12.0.1`)**. Auctionator is optional.

## Guild Sync & Settings Fixes

- Improved Forever peer discovery and Swarm Queue visibility: compatible guild peers advertise cleanly across playset markets, pre-playset peers surface as `Update Required (No Realm)` with rate-limited `[Market Mismatch]` logs, peer expiry increased to `420s`, busy-suppressed `ADV`/`NADV` broadcasts reschedule automatically, freshness comparisons align with `ComputeFreshness`, and `rejectedSessions` now expire after 300s.
- Wired **Manage Users**, **Smart Rules**, and tab-visibility toggles in Blizzard AddOn Settings to work before `/ms` is opened.
- **Update Notification Channel (`MSyncVer`)**: Added a dedicated backend version channel across `GUILD`, `PARTY`, `RAID`, and `INSTANCE_CHAT` that notifies outdated clients when a newer **stable** release is available (strictly ignoring all beta/RC/alpha prerelease builds while allowing prerelease clients to continue advertising their own version ID).
- **Processing** and **Analytics** tabs are now enabled by default (marked `[BETA]` in Settings alongside the opt-in Forever Disenchant Values Beta setting).

## Crafting, Sidecar & Professions Overhaul

- **Unified Sidecar Craft Tab**: Matched the Shopping tab's compact `[ List v ] [ Scan ] [ Actions v ]` toolbar and full-height list, added collapsible crafts and nested `CRAFT:` sub-categories with item icons and the full right-click context menu, and added a live-search **Add Craft Recipe** popup (`Actions > Add Craft...`).
- **Click-Driven Breakdown Window**: Removed checkboxes from **Materials & Crafting Choices** in favor of direct **Left-Click** (toggle Craft / Buy) and **Right-Click** (toggle Provide), with compact `Craft Tier` / `Buy Tier` actions.
- **Forever Professions Layout**: Anchored **Breakdown** and **+ Craft List** cleanly below the profit/ROI lines and shifted Enchanting/Salvage overlays beside **Enchant Target** to avoid overlapping `RequiredTools` or `Select Item to Enchant`.
- **Clean Profession Scanning**: Prevented cross-profession, Mining/Smelting, and linked chat trade-skill recipes from contaminating cached professions; complete unfiltered `C_TradeSkillUI` scans now self-heal old caches, and **Professions...** includes a one-click **Clear Cache** button.
