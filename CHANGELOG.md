# MarketSync Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.9.8-rc5] - 2026-12-17

### Fixed
- **Auctionator Integration & Craft/Tooltip Parity**: Updated `AuctionatorProvider` to compare recency properly between Auctionator's live database and MarketSync's saved `PersonalData`/`GuildData` records (persisting `LastAuctionatorScanTime` so fresh Auctionator scans always beat older guild/personal rows while strictly newer guild syncs still win), aligned `SCAN_DAY_0` (`1577836800`) and epoch-safe age calculation, normalized `"i:<id>"` keys and cleared stale `"Data Pack"` tags in `SnapshotPersonalScan`, and refreshed Professions Crafting UI immediately when Auctionator updates prices.
- **Data Pack Loading & Error Reporting**: Pre-initializes `MarketSyncData` before `LoadAddOn()` for standalone market packs and displays clear load-failure dialogs (`DISABLED`, `DEP_MISSING`, `INCOMPATIBLE`) while resetting `DataPackPromptedTime` for retry instead of silently reporting `"Imported 0 prices"`.
- **Analytics Banner Single-Line Header & Hover Tooltip**: Disabled word-wrap (`SetWordWrap(false)`, `SetMaxLines(1)`) on the Analytics item title and subtitle so long item names condense cleanly instead of overlapping `Historical Price Trend`, and added a hover hitbox over the icon/title/subtitle that shows the full item hyperlink tooltip.
- **Recipe-List `[N]` Craftable Quantity Overlap**: Extended right-edge Gold/ROI overlap detection to inspect child frames and reserve badge width directly from Blizzard's live `numAvailable` count (`[10]`, `[11]`, etc.), keeping recipe names and craftable counts overlap-free.

## [0.9.8-rc4] - 2026-12-17

### Added
- **Profession Recipe-List Profit Indicators**: Added 1–3 stacked chevron profit/loss arrows (`1–19%`, `20–49%`, `50%+` Direct AH ROI) in the far-left gutter of every recipe row on both Forever/Modern (`ProfessionsFrame`) and Classic (`TradeSkillFrame`), with a detailed hover tooltip showing Direct AH Craft Cost, Net AH Sale (`-5%`), Direct AH Profit/ROI (including min–max yield ranges), optional Ground-Up Optimal savings, and Direct Vendor Profit.
- **Right-Edge Gold Profit & ROI % with Smart Overlap Protection**: Added optional right-aligned compact Gold Profit and ROI % columns on recipe rows (`ShowRecipeListArrows` enabled by default; `ShowRecipeListGold` and `ShowRecipeListROI` disabled by default in both Blizzard AddOn Settings and MarketSync Settings across all 15 locales). Automatically hides right-edge Gold/ROI text on rows where the full recipe name or craftable quantity (`[N]`) would collide, keeping the spell name and left-edge profit arrows clean.
- **Colorblind Accessibility Modes**: Added a live **Colorblind Mode** selector in Blizzard AddOn Settings and MarketSync Settings supporting **Off (Green / Red)**, **Auto (Match WoW `colorblindSimulator` CVar)**, **Protanopia (Red-Blind)**, **Deuteranopia (Green-Blind)**, **Tritanopia (Blue-Yellow)**, and **High Contrast (Monochrome)** across profession arrows, Gold/ROI text, profession overlays, Breakdown summaries, hover/item tooltips, and Processing tables.

### Fixed
- **Multi-Yield & Range-Yield Craft Profitability**: Fixed crafting cost, profit, and ROI calculations across item tooltips, Profession overlays, Breakdown drawer, and Processing tables to account for multi-output (`x2`, `x200`) and range-output (`x2-4`) recipes, displaying min–max profit and ROI ranges where applicable.
- **Sidecar Craft Tab Preservation on AH Buy**: Left-clicking a `BUY:` material inside the Sidecar Craft tab now searches the Auction House without kicking the Sidecar away from the Craft tab.
- **Breakdown Save Craft Override Persistence**: Clicking **Save Craft...** in Materials & Crafting Choices after switching strategy (such as **Optimal** or **Buy Finished**) now materializes every resolved node's Craft/Buy and Buy/Provide state cleanly, overwriting stale saved overrides.

## [0.9.8-rc3] - 2026-12-14

### Added
- **Sidecar Craft Tab Overhaul**: Unified the Craft tab toolbar (`[ List v ] [ Scan ] [ Actions v ]`) to match the Shopping tab, added a live-search **Add Craft Recipe** picker popup (`Actions > Add Craft...`) displaying item icons, quality-colored names, and professions across known and catalog recipes, added collapsible crafts and nested `CRAFT:` sub-categories with item icons, and wired the standard right-click item/craft context menu.
- **Profession Cache Controls**: Added a **Clear Cache** button beside **Rescan open window** in the **Professions...** dialog (`MarketSync.ClearKnownCraftingRecipes`).
- **Update Notification Backend Channel (`MSyncVer`)**: Added a dedicated lightweight addon-comm version channel across `GUILD`, `PARTY`, `RAID`, and `INSTANCE_CHAT` (with per-channel rate limiting and 2-peer viral relay confirmation) so outdated users are notified when a newer stable release is available. Beta/RC prerelease versions still advertise their own version IDs for visibility but never trigger update notifications on other clients.
- **Interface Localization & Beta Defaults**: Full UI localization with selectable interface language and localized item names; **Processing** and **Analytics** tabs are now enabled by default while marked `[BETA]` in Settings alongside the opt-in Forever disenchant Beta toggle.

### Changed
- **Materials & Crafting Choices Breakdown**: Removed row and tier checkboxes in favor of direct **Left-Click** (toggle Craft / Buy) and **Right-Click** (toggle Provide) interactions, with a compact `Craft Tier` / `Buy Tier` button and updated in-window hint text.
- **Forever Professions Overlay**: Moved **Breakdown** and **+ Craft List** cleanly below the profit/ROI block (removing the unsupported `▼` glyph), and shifted the overlay into the open right column beside `Enchant Target` on Enchanting/Salvage recipes so it never overlaps `RequiredTools` or `Select Item to Enchant`.

### Fixed
- **Guild Sync Visibility & Peer Discovery**: Fixed Forever playset market identity and peer visibility in Swarm Queue (including surfacing incompatible pre-playset peers as `Update Required (No Realm)` and logging rate-limited `[Market Mismatch]` entries), raised Swarm Queue peer expiry to `420s`, rescheduled busy-suppressed `ADV`/`NADV` broadcasts, added immediate presence pings for newly seen peers, aligned `IsTargetFresher` with `ComputeFreshness`, and added a 300s TTL to `rejectedSessions`.
- **Blizzard AddOn Settings Buttons**: Fixed **Manage Users**, **Smart Rules**, and tab-visibility toggles in Blizzard AddOn Settings so they work even before `/ms` is opened.
- **Cross-Profession Recipe Contamination**: Guarded `C_TradeSkillUI` scans against unready data sources (`IsTradeSkillReady`, `IsDataSourceChanging`), linked/guild/NPC trade skills (`IsTradeSkillLinked`, `IsTradeSkillGuild`, `IsNPCCrafting`), Mining/Smelting `GetTradeSkillLine` fallthrough, and foreign-profession recipe IDs (`GetProfessionInfoByRecipeID`), while making complete unfiltered `C_TradeSkillUI` scans self-heal contaminated caches and pruning unlearned professions.

## [0.9.8-rc2] - 2026-11-27

### Changed
- Processing page: Workbench layout with Target Material, Process Scan and Craft Profit tabs, a settings and details rail, and saved views.
- Alerts page: Watchlist and History tabs with a single price box (accepts `4g 50s`, `450s`, `4.5`), quick price buttons, sound per alert, and history details.
- Profession scanner: reads the Classic Craft window (Enchanting), expands collapsed categories, keeps saved recipes across filtered scans, and adds a Professions window showing what is scanned per character.
- One dropdown style across the addon, using the game's own button and menu.
- Forever disenchant estimates are labelled approximate.
- Data Pack prices are no longer copied into synced guild data. Tooltips read the pack only when nothing was scanned.
- Low RAM: freed indexes release their memory, Processing reads the kept Latest index, and the Debugging page shows Latest and measured memory per add-on part.
- Alert sounds use real sound kit IDs. Older choices move to the nearest working sound.

### Fixed
- The Neutral tab no longer shows "Loading scan data" while only another source is building.
- A source requested during a running index build is built afterwards instead of being skipped.
- Each index build cancels only its own timer, so a finished build no longer stops the next one.
- Idle index passes are skipped in Low RAM when nothing is needed.

## [0.9.8-rc1] - 2026-11-25

### Fixed
- Honor secret-string rejection in inventory, crafting and purchase chat handlers. A string type fallback can no longer override the safety check, preventing restricted system/loot/modifier messages from being compared or parsed. The receipt parser also rejects restricted strings directly; readable trade and purchase confirmations retain their normal routing.
- Retain refused BEGIN/DATA/END frames and queued controls until the local send API accepts them. Retries preserve payload and sequence, use bounded jittered backoff, and abort without claiming completion after six refusals, a 30-second frame retry deadline, or 120 seconds without accepted data progress.
- Advance transmitted record counts only after acceptance. Refused immediate directed PULL requests enter the bounded control queue instead of being silently lost.
- Limit controls to 64 queued entries, expire old controls and obsolete session messages, and retain deduplication and reserved control slots.

### Added
- Shopping lists import and export as `!MS1!` strings (`MarketSync/ListCodec.lua`). The payload is JSON with a CRC32 check, encoded in pure Lua 5.1, and imports are strictly validated.
- Posting warning (`MarketSync/PostingWarning.lua`): before posting, a confirmation prompt appears when the unit price is at or below 60% of the median of recent comparable listings (at least three, seen within five minutes). The player can keep the price.
- Optional **MarketSyncLedger 1.0.1** companion (`MarketSync/Ledger/`) for transactions, FIFO costs and craft jobs. It requires MarketSync and is built as its own package (`tools/package.py --ledger`) by the release workflow.

### Changed
- Split inventory tracking: character inventory snapshots for tooltips stay in the core addon (`MarketSync/InventoryTracking.lua`), while the transactional ledger lives in the Ledger companion.
- Extend Legacy styling through features added after the original releases: scanner backgrounds and checkboxes, live Search rows, category filters, chart backgrounds and grids, pagers and scrollbars, crafting headers, settings cards, breakout tabs and alert import. Use Classic knob/arrow artwork for Legacy while retaining navigation and purchase behavior.
- Restore the original Classic Auction House artwork from the 0.4-0.7 beta releases for the Legacy theme, replacing grey/slate styling. Main, crafting, ledger and wide dialogs use the archived portrait surround, borders and footer; smaller windows and the breakout panel use matching warm textured frames. Preserve the current features and Forever theme, keep artwork behind controls, and provide a complete fallback when Classic textures are unavailable.
- Normalize traffic measurements by actual elapsed time and distinguish MarketSync's accepted/refused API calls from other addons' unknown-result attempts. Report per-transport attempts and exclude all MarketSync data prefixes from external load.
- Under sustained external byte pressure, allow at most one server-checked data probe per 15 seconds below the API-flood threshold. Persistent refusal or overload terminates cleanly instead of indefinitely retaining a transfer.
- Network and task monitors now show wait reasons, retries, expiry/drop counts and API results. The gauge is labelled as a reference, not a universal WoW bandwidth limit; Battle.net traffic is explicitly excluded.

## [0.9.7-rc6] - 2026-11-11

### Changed & Added
- **Native Warcraft Interface Reskin for Crafting Manager & Item Ledger**:
  - Re-architected `MarketSyncCraftManager` and `MarketSyncItemLedger` to inherit Blizzard's native `PortraitFrameTemplate`.
  - Added authentic Blizzard NineSlice frame borders, round circular portrait ring with blacksmithing hammer / ledger book icons masked to a circle, standard title bar text, and top-right close buttons.
  - Implemented docked bottom tabs (`Materials & Planning`, `Craft History`) using `AuctionHouseFrameDisplayModeTabTemplate` matching the main MarketSync frame.
  - Preserved authentic double-wide 832x480 dimensions matching Blizzard panels (`AuctionFrame`, `TradeSkillFrame`, `MarketSyncMainFrame`).
- **Auction House Breakout Sidecar Dual-Theme Support**:
  - Reskinned the breakout sidecar drawer (`MarketSyncAHSidecarFrame`) with dynamic theme switching:
    - **Forever / Modern (`_forever_`, `_retail_`)**: Dark bronze theme with Blizzard `UI-DialogBox-Background-Dark`, authentic `UI-DialogBox-Border`, amber-gold header accents, and bronze tab framing.
    - **Legacy / Classic Era (`_classic_`, `_classic_era_`)**: Authentic parchment / slate theme with `UI-DialogBox-Background`, silver/slate borders, and slate header accents.
  - Upgraded docking tabs and open/close drawer toggle buttons to native Blizzard dialog/tooltip backdrops.
  - Wired `Sidecar.Toggle` and aliased to `MarketSync.ToggleAHSidecar` across both main frame and Auction House.
- **Unified Slash Commands (`/ms` & `/marketsync`)**:
  - Running `/ms` or `/marketsync` with no arguments now toggles the main MarketSync window instead of only printing help text.
  - Added dedicated subcommands:
    - `/ms craft` (or `/ms crafting`, `/ms crafts`, `/ms mats`) — opens/toggles the Crafting & Materials Manager.
    - `/ms sidecar` (or `/ms drawer`, `/ms breakout`) — toggles the AH shopping and bag selling drawer.
    - `/ms ledger` (or `/ms items`) — opens the Item Ledger when enabled.
    - `/ms theme [forever|legacy|auto]` — changes UI theme dynamically.
    - `/ms config` (or `/ms settings`, `/ms options`) — opens the AddOn settings panel.
  - Registered standalone slash commands: `/mscraft`, `/craftmanager`, `/crafts`, `/sidecar`, `/mssidecar`, `/ledger`, `/msledger`.
- **Modular AddOn Settings Configuration & Beta Features**:
  - Integrated with WoW's native canvas settings panel (`Settings.RegisterAddOnCategory` on 10.0+ and `InterfaceOptions_AddCategory` on Classic), organized into 8 distinct settings cards.
  - **Processing and Price Alerts Tabs**: Positioned as stable, production-ready modules nearing core release for day-to-day profit calculation and price threshold monitoring.
  - **Transactional Item Ledger Beta Auto-Disabled**: `EnableLedgerBeta` defaults to `false` (`MarketSyncDB.EnableLedgerBeta = false`) to ensure zero memory or CPU overhead for users not testing the experimental FIFO ledger.
  - When the Ledger Beta is disabled, all UI entry points (MainFrame title bar button, Craft Manager header button, row context menu option, and minimap icon shortcuts) are gracefully dimmed and disabled. Lightweight multi-character bag/bank tracking remains active for tooltips.
- **Multi-Realm Sharding & Playset Scalability (100+ Backend Realms)**:
  - Validated and documented backend realm sharding in `MarketSync.NormalizeSyncRealm`:
    - Automatically strips trailing shard numbers (`0` through `100+`) preceded by spaces, hyphens, underscores, or hash signs (e.g. `English 52`, `English-52`, `English 0`, `English 100`, `ClassicBetaPvP2`).
    - Pattern matching `%d+$` natively supports arbitrary integers with no ceiling at 100, folding all sharded instances into a single canonical playset for guild-sync communication.
    - Faction boundaries (`@Horde` / `@Alliance`) remain strictly isolated across all sharded realms.
- **Client Manifest & Release Upgrade**:
  - Promoted release candidate to `0.9.7-rc6` across all manifests and client distributions.

### Changed & Added
- **Auction House Breakout Sidecar Native Warcraft Reskin**:
  - Reskinned `MarketSyncAHSidecarFrame` to match the authentic Blizzard dialog styling instead of flat `WHITE8X8` frames.
  - Replaced sidecar backdrop with `Interface\DialogFrame\UI-DialogBox-Background-Dark` and `UI-DialogBox-Border`.
  - Replaced plain header with an authentic listbox banner (`Interface\Buttons\UI-Listbox-Highlight2`) in warm amber-gold and an authentic book emblem icon (`INV_Misc_Book_09`).
  - Styled mode tabs (`Shopping`, `Craft`, `Bags`) with `UI-DialogBox-Background`, gold hover highlights (`UI-Listbox-Highlight`), and crisp selection borders.
  - Upgraded content insets (`craftInset`, `listInset`, `sellInset`) with `UI-DialogBox-Background-Dark` and `UI-Tooltip-Border`.
  - Added Blizzard quickslot item borders (`Interface\Buttons\UI-Quickslot2`) for all item slots in the Bag Selling grid.
  - Added hover highlights to shopping list rows.

## [0.9.7-rc4-local21] - 2026-11-10

### Changed & Added
- **Crafting & Materials Window Native Warcraft Interface Reskin**:
  - Reskinned the Crafting Manager window (`MarketSyncCraftManager`) from an oversized, flat 1060px dialog box into an authentic Blizzard double-wide panel (`832x480`), matching the authentic dimensions and styling of `AuctionFrame`, `TradeSkillFrame`, and `MarketSyncMainFrame`.
  - Added native Blizzard frame embellishments: circular portrait ring (`Interface\Minimap\UI-Minimap-Border`) with blacksmithing hammer emblem, centered arched header banner plate (`Interface\DialogFrame\UI-DialogBox-Header`), and authentic `UIPanelCloseButton`.
  - Reorganized the 3 core functional panes into a balanced, uncluttered 3-column workflow within 832px:
    - **Left Pane (`panes[3]` - Craft Queue & Plans, 250px)**: Displays pending and saved crafts, status indicators, and dedicated management action buttons (`Mark Crafted`, `Record Sale`, `Remove Craft`, `Craft History`).
    - **Middle Pane (`panes[1]` - Recipe Breakdown Tree, 278px)**: Hierarchical expandable ingredient breakdown tree with item icons, quantity needed, and dropdown selection (`Buy`, `Craft`, `Provide`).
    - **Right Pane (`panes[2]` - Purchase Plan & Recorded Costs, 256px)**: Live calculated material shopping plan, right-click purchase prompt, and financial cost breakdowns.
  - Re-anchored top toolbar strip (`800x30`) with authentic Blizzard buttons for preset ground-up strategies (`Optimal`, `Buy Finished`, `Craft All Raw`), saved plan import, customer craft attribution, actual output recording, and profession popout menu.
  - Added authentic docked bottom tabs (`Materials & Planning` and `Craft History`) docked directly onto the bottom border matching the main MarketSync frame.
  - Upgraded bottom footer with a 36x36 output item icon enclosed in a `UI-Quickslot2` border, selection context text, and aligned action buttons (`Export Shopping`, `Add to Craft List` / `Update Craft`, and `Close`).
  - Updated layout verification suite (`tests/test_craft_manager_layout.js`) to assert standard double-wide 832x480 dimensions and verified all 19 test suites pass.

## [0.9.7-rc4-local20] - 2026-11-10

### Changed & Fixed
- **Clean Main Window Tabs (Reverted Icons)**:
  - Ensured all bottom tabs on the main MarketSync frame (`Personal Scan`, `Guild Sync`, `Neutral AH`, `Analytics`, `Debugging`) are rendered cleanly without embedded icon badges, matching the uncluttered look of 0.9.7.
- **Ledger Beta Feature Button & Shortcut Disabling**:
  - When the Transactional Item Ledger is disabled (`EnableLedgerBeta == false`):
    - All UI buttons opening the Item Ledger are disabled and dimmed to 50% opacity:
      - Main frame title-bar "Ledger" button (`MainFrame.LedgerButton`)
      - Craft Manager header "Item Ledger" button (`f.ledgerBtn`)
      - Craft row right-click context menu option ("Open Item Ledger" is disabled and greyed out)
    - Minimap icon shortcuts (right-click on primary icon, left-click on dedicated ledger icon) are disabled and display an informative tooltip indicating the beta feature is disabled in AddOn Settings.
    - Slash command shortcuts (`/ledger`, `/msledger`, `/ms ledger`, `/ms items`) inform the player that the feature is disabled in settings rather than opening a blank or broken ledger.
    - Direct API entry points (`MarketSync.OpenItemLedger` and `MarketSync.ToggleItemLedger`) fail safely and return `nil`.
    - Disabling the beta dynamically in AddOn Settings hides `MarketSyncItemLedger` if currently open and immediately refreshes all button states via `MarketSync.UpdateLedgerUIState()`.
- **Parallelized Multi-Realm Name Matching for Guild Sync**:
  - Enhanced `MarketSync.NormalizeSyncRealm(realm)` to support numbered backend shard realms (0-100+) with any delimiter or spacing (e.g. `English 52`, `English52`, `English-52`, `English_52`), allowing seamless guild sync across multi-realm playsets.

### Fixed
- **Item Ledger Mass Resolution Script Timeout (`UI_ItemLedger.lua:998: script ran too long`)**:
  - Fixed a watchdog script execution timeout when clicking "Clear All Bag Changes" or acknowledging large batches of storage/bag observations (100+ records).
  - Implemented batch transaction mode (`I.BeginBatch()` / `I.EndBatch()`) in [ItemLedger.lua](file:///c:/Dev%20Projects/MarketSync/MarketSync/Ledger/ItemLedger.lua) to suppress synchronous intermediate UI refresh notifications during multi-record resolutions, opening inventory snapshots, and reconciliation passes.
  - Added deferred frame refresh scheduling (`C_Timer.After(0)`) to `I.Refresh` in [UI_ItemLedger.lua](file:///c:/Dev%20Projects/MarketSync/MarketSync/Ledger/UI_ItemLedger.lua) and `L.Refresh` in [UI_CraftManager.lua](file:///c:/Dev%20Projects/MarketSync/MarketSync/Ledger/UI_CraftManager.lua), preventing cascade refresh loops when multiple transactions resolve in the same script handler.
  - Optimized catalog item collection so costly multi-character inventory and item-name scans only run when viewing the Character Stock tab rather than on every activity stream update.
  - Added unit test asserting mass observation resolution across 200+ records executes in a single UI refresh without script timeout.

## [0.9.7-rc4-local18] - 2026-11-07

### Fixed
- **Restricted / Secret String Immunity across Chat & Ledger Handlers**:
  - Fixed runtime errors occurring on modern WoW Retail (11.0+ The War Within / 12.0+ Midnight) and tainted execution environments:
    - `MarketSync/Chat.lua:1842: attempt to index local 'sender' (a secret string value, while execution tainted by 'MarketSync')`
    - `MarketSync/Ledger/InventoryTracking.lua:517: attempt to compare local 'message' (a secret string value, while execution tainted by 'MarketSync')`
    - `MarketSync/Ledger/PurchaseList.lua:126: attempt to compare local 'message' (a secret string value, while execution tainted by 'MarketSync')`
  - Added centralized detection helpers `MarketSync.IsSecretValue(val)` and `MarketSync.IsSafeString(val)` in [Config.lua](file:///c:/Dev%20Projects/MarketSync/MarketSync/Config.lua) using native Blizzard `issecretvalue()` with protected `pcall` fallbacks.
  - Guarded incoming `CHAT_MSG_GUILD`, `CHAT_MSG_PARTY`, `CHAT_MSG_RAID`, `CHAT_MSG_SAY`, `CHAT_MSG_SYSTEM`, `CHAT_MSG_LOOT`, and `CHAT_MSG_ADDON` message text, senders, and prefixes so secret strings fail closed silently without invoking indexing, string matching, or equality operators on protected values.
  - Ensured chat price check settings (`EnableChatPriceCheck`) are evaluated upfront before touching event arguments.
  - Added automated test suite coverage for secret string protection and tainted context execution across all chat and ledger event pipelines.

## [0.9.7-rc4-local17] - 2026-11-05

### Fixed
- **Mailbox Collection Lua Error (`InventoryTracking.lua:168: attempt to index local 'observation' (a nil value)`)**:
  - Fixed a Lua runtime error when retrieving items or money from mailboxes (`TakeInboxItem`, `TakeInboxMoney`, and "Open All" in Blizzard's MailFrame).
  - Added an early return check to `Collect` when the transactional ledger beta is disabled (`MarketSyncDB.EnableLedgerBeta = false`), preventing unnecessary collection tracking and record allocation while preserving lightweight mailbox inventory snapshots for tooltip holdings.
  - Added a nil guard to `token` generation (`observation and ("mail:" .. observation.id) or ...`) so even if an observation record fails to generate, mailbox collection never throws a nil-indexing error.
  - Added ledger beta check guards to `SendMail` and trade window event handlers.

## [0.9.7-rc4-local16] - 2026-11-04

### Changed
- **Restored Clean Tabs without Icons**:
  - Reverted the bottom navigation tabs on the main window to clean Warcraft-styled text tabs without icon overlays, eliminating visual clutter.
- **Backend Shard (0–100) Realm Parallelization for Guild Sync**:
  - Added full cross-shard realm normalization for Forever / Project Epoch servers where a single playstyle economy is sharded across backend realms 0 through 100 (e.g., `English 52`, `English`, `English 0`, `English 100`, `English-52`, `English_52`).
  - Updated `MarketSync.NormalizeSyncRealm` and `MarketSync.IsSameSyncRealm` to strip trailing delimiters (spaces, hyphens, underscores, hash symbols) and numeric shard identifiers (0-100+) before comparing realm markets, ensuring guild members across different backend shards match and synchronize seamlessly.
  - Enhanced `MarketSync.StripKnownRealmSuffix` to resolve hyphenated shard names (`Player-English-52`), correctly mapping them to the local sync realm and preventing players from being split into duplicate phantom entries in the Swarm Queue / Network Monitor.
  - Updated `CHAT_MSG_ADDON` sender preprocessing so guild peers communicating from backend shards 0-100 are cleanly discovered, accepted, and deduplicated.

## [0.9.7-rc4-local15] - 2026-11-04

### Added
- **Opt-In Transactional Item Ledger Beta Toggle (`MarketSyncDB.EnableLedgerBeta`)**:
  - Placed the entire transactional ledger engine behind an explicit beta toggle (`MarketSyncDB.EnableLedgerBeta = false` by default) so users are never forced into background lot reconciliation, transactional logs, or FIFO cost burn while the ledger system is undergoing active development and testing.
  - Added an in-window header toggle button `[Enable Beta]` / `[Beta: Active]` and an explanatory Warcraft-styled notice banner within the Item Ledger interface (`UI_ItemLedger`).
  - Added a toggle checkbox in AddOn Settings (`Interface Options` -> `MarketSync` -> `Beta & Experimental Features`).

### Changed
- **Lightweight Multi-Character Observation Tracking**:
  - Decoupled tooltip storage holdings (`I.Holdings(id)`) from the transactional lot/ledger engine.
  - Bag, bank, mail, and equipped item counts across all characters continue to be tracked via lightweight storage snapshots and displayed on tooltips without running transactional diffs, auto-generating vendor/mail transactions, or creating opening inventory lots.
- **Craft Tracking Decoupled from Transactional Lots**:
  - Updated `CraftLedger` and `UI_CraftManager` so crafting workflows, recipe planning, material purchase lists, and manual expense tracking remain fully operational regardless of whether the transactional ledger beta is enabled or disabled.
  - When the beta is disabled, craft creations and completions bypass transactional lot deductions and reserved cost locking without errors.

## [0.9.7-rc4-local14] - 2026-11-04

### Fixed
- **Tooltip Active Refresh on Anonymous Frames & Recipe Schematic Buttons**:
  - Fixed a Lua error (`Config.lua:1547: attempt to index a nil value`) triggered when pressing modifier keys (Shift/Ctrl) over anonymous buttons (e.g., `Blizzard_ProfessionsRecipeSchematicForm` recipe outputs and reagents in modern clients).
  - Protected `owner:GetName()` evaluation in `MarketSync.RefreshActiveTooltip()` to ensure it returns a valid string before attempting string matching (`Character.*Slot`).
  - Added slot bounds validation (`slot >= 1 and slot <= 19`) for character inventory tooltips.
  - Added support for modern Retail `tip.RefreshData()` when `tip.supportsDataRefresh` is true, falling back safely via `pcall` to `tip:SetHyperlink(link)`.
  - Added nil guards to `SkinModernScrollBar` for anonymous scroll frame / slider hierarchies.

## [0.9.7-rc4-local13] - 2026-10-24

### Fixed
- **ItemRack Gear Swapping Performance & Ledger Inventory Tracking Isolation**:
  - **Eliminated Gear Swap Ledger Pollution**: Resolved a major performance bottleneck where ItemRack set swaps (10-19 items equipped simultaneously) generated dozens of unwanted `inventory observation` transactions, unassigned ledger discrepancies, and expensive auction price queries.
  - **Character Possession Invariant ($\Delta_{\text{character}} = \Delta_{\text{bags}} + \Delta_{\text{equipped}}$)**:
    - Updated `I.Snapshot` so that moving items between bags and equipment slots on the same character evaluates to net zero possession delta ($\Delta = 0$). Internal swaps between bag slots or between bags and worn equipment are completely immune to ledger transactions.
    - Exempted `storage == "equipped"` from creating `opening inventory` lots or `inventory observation` records, while preserving `character.storage["equipped"]` for tooltip holdings display (`Bags: X, Equipped: Y`).
  - **Trailing Debounce for Rapid Inventory & Equipment Events**:
    - Replaced the naive 0.3s timer with a proper trailing debounce timer (`0.35s` quiet window). Rapid bursts of 15-20 `BAG_UPDATE_DELAYED` and `PLAYER_EQUIPMENT_CHANGED` events from ItemRack or macro swaps push the timer forward, executing only a single lightweight snapshot after the entire set swap settles.
  - **Throttled `SeedObservedStock` Execution**:
    - Removed the heavy $O(N \times M)$ `SeedObservedStock()` lot-reconciliation loop from routine bag update and equipment change event handlers. `SeedObservedStock()` now runs strictly on `PLAYER_LOGIN`, `BANKFRAME_CLOSED`, and manual "Refresh storage" button clicks.
    - Updated `SeedObservedStock()` so equipped gear is excluded from `unattributed inventory` generation, and possessed gear prevents lot destruction/loss when items are worn by the player.

## [0.9.7-rc4-local12] - 2026-10-23

### Fixed
- **Crafting Page Native Layout Preservation (Classic Era & Non-Forever Clients)**:
  - Fixed a critical layout bug where MarketSync's profession breakout in Classic Era was pushed outside the window onto the game terrain (`TOPRIGHT, 10, -40`) and caused the crafting page's reagents and contents to disappear completely.
  - **Eliminated Destructive Frame Mutations**: Removed all calls to `originalFirstLine:ClearAllPoints()` and `originalFirstLine:SetPoint(...)`. MarketSync no longer mutates Blizzard's native `TradeSkillDescription` or `TradeSkillReagentLabel`, guaranteeing that Blizzard's reagent lists (`TradeSkillReagent1..8`), labels, and craft contents are 100% intact, visible, and never displaced or clipped.
  - **Eliminated Auctionator Anchor Cycle**: Removed the emergency cycle fallback that threw `infoFrame` outside the window. MarketSync and Auctionator now run completely decoupled without circular anchor dependencies.
  - **Adaptive Layout Architecture (1-Column vs 2-Column)**:
    - **1-Column Classic Layout (Era / Vanilla / Anniversary)**: Positioned the breakout buttons (`Breakdown` and `+ Craft List`) and direct cost/profit labels neatly within the empty upper-right quadrant of `TradeSkillDetailScrollFrame` (next to `TradeSkillSkillName`), leaving the reagents and Auctionator's pane below completely untouched and unobstructed.
    - **2-Column Classic Layout (WoW Forever / WotLK / Cata)**: Positioned cleanly inside the right column without disturbing native Blizzard labels.
  - **Session State Recovery**: Added automatic self-healing on addon load to restore native Blizzard anchor points if any prior session state or older addon version moved `TradeSkillDescription` or `TradeSkillReagentLabel`.
  - **Rich Hover Tooltips**: Added interactive GameTooltip to the crafting info overlay showing direct craft cost, ground-up recursive cost with component savings, expected AH market price, profit margins, and reagent price warnings.

## [0.9.7-rc4-local11] - 2026-10-21

### Improved
- **Authentic WoW Forever Window Framework**: Completely overhauled all secondary standalone windows (`UI_CraftManager.lua`, `UI_Monitor.lua` Task Manager & Rate Limiter, `UI_ItemLedger.lua`, `UI_PurchaseList.lua`, and `UI_Main.lua` dialogs) to use Blizzard's native dialog backdrops (`Interface\DialogFrame\UI-DialogBox-Background-Dark` + `Interface\DialogFrame\UI-DialogBox-Border`), authentic circular portrait emblem rings hanging at top-left (`Interface\Minimap\UI-Minimap-Border`), centered Blizzard header banner plates (`Interface\DialogFrame\UI-DialogBox-Header`), and native `UIPanelCloseButton` widgets.
- **Restored Native Button Artwork**: Removed destructive `WHITE8X8` flat solid-color button texture overrides from `Theme.lua` (`T.Button`). Standard Blizzard `UIPanelButtonTemplate` buttons now preserve their authentic 3D beveled bronze/gold/red edges, embossed text, and proper hover/pressed states across all secondary windows.
- **Authentic Inset Styling**: Updated `CreateModernInset` to use Blizzard's stone dialog background (`Interface\DialogFrame\UI-DialogBox-Background`) with `Interface\Tooltips\UI-Tooltip-Border` and column header plates (`Interface\Buttons\UI-Listbox-Highlight2`), replacing flat 1px white pixel rectangles with rich, authentic World of Warcraft pane architecture.
- **Local Multi-Client Deployment**: Added `_forever_` client target to `.tools/install_local.ps1` and deployed `0.9.7-rc4-local11` across all local client installations (`_anniversary_`, `_classic_`, `_classic_beta_`, `_classic_era_`, `_classic_era_ptr_`, `_forever_`, and `_retail_`).


### Added
- Reorganized the Ledger modules into a dedicated `MarketSync/Ledger/` subfolder (`CraftLedger.lua`, `PurchaseList.lua`, `ItemLedger.lua`, `UI_CraftManager.lua`, `UI_ItemLedger.lua`, `UI_PurchaseList.lua`); `InventoryTracking.lua` remains at `MarketSync/InventoryTracking.lua` with dedicated entry points: Minimap Right-Click (Shift-Right-Click for Settings), optional 2nd Ledger Minimap icon (`MarketSyncDB.EnableLedgerMinimapIcon`), a `Ledger` header bar button on the main MarketSync window, and `/ledger` / `/msledger` / `/ms ledger` slash commands.
- Upgraded `UI_ItemLedger.lua` to **Design C (Progressive Hybrid)** featuring 4 top-level KPI summary cards, 3 view tabs (`In / Out Activity`, `Character Stock & Lots`, `Needs Review`), an In/Out direction filter (`Flow: In & Out`, `+In Only`, `-Out Only`), an inline Per-Item In/Out History drawer, and dedicated inspector cards for Auto-Tagged Materials, Zero-Cost Guild Crafts, Crafting Value Gained vs. Raw Mat AH Value, and Compacted Historical Rollups.
- Added automatic material tagging (`ItemLedger.AutoTagMaterials`) to automatically tag confirmed incoming materials against active craft orders needing those reagents.
- Added automatic zero-cost guild craft round-trip linking (`ItemLedger.AutoMatchGuildCraft` and `ItemLedger.LinkGuildCraft`) that detects 0-cost incoming materials from a counterparty, a matching craft, and output return to the same counterparty within 30 minutes, recording a zero-cost guild craft (`0c` material expense) and capturing any tip as service profit.
- Added Crafting Value Gained vs. Raw Material AH Sell Value (`ItemLedger.EvaluateValueGained` and enhanced `CraftLedger.Totals`) comparing realized sale net against both FIFO Paid Cost and the 95% net AH opportunity value of the raw materials.
- Added tiered logical ledger compaction (`ItemLedger.TrimLedger` and `ItemLedger.GetRollupSummary`) with configurable retention (`MarketSyncDB.LedgerRetentionDays`: 14, 30, 60, or 90 days) that compacts old settled transactions into primary `+/-` item and gold rollups while preserving unconsumed FIFO lots and unresolved items.
- Compact multi-character inventory and processing tooltip layout inspired by Syndicator, showing 1-line total stock, character locations (`Main: Bags 10, Bank 20`), 1-line AH buyout price, and 1-line disenchanting EV.
- Dynamic modifier key (`Shift` by default, configurable to `Ctrl` or `Alt`) expands tooltips instantly on keypress via `MODIFIER_STATE_CHANGED`, revealing per-storage snapshot ages, FIFO cost basis, customer craft demand, and full disenchant/milling probability tables.
- Active craft demand integration in tooltips showing items needed across active craft ledger jobs and remaining output quantities in the craft queue.
- AddOn settings configuration for tooltip modifier keys (`MarketSyncDB.TooltipModifier`) and craft demand toggling (`MarketSyncDB.EnableTooltipCraftDemand`).
- Visual inventory ledger with item icons and tooltips, quality-colored names, transaction status labels, summary cards, name/player/item search, activity filters, readable item/cost/ownership cards, and context-sensitive action menus. Technical audit fields are hidden behind an explicit toggle.
- Local item ledger with character/storage snapshots, optional ownership tooltips, confirmed mail/trade tracking, cost-preserving owned-character transfers, stock reservations, and an exchange review window.
- Customer-supplied craft links separate custody, deliveries, earned payments, deposits, refunds, and own expenses. Unknown acquisition costs remain distinct from market estimates; unpaid services do not invent income.
- Audited purchase/output corrections, inventory-verified creation receipts, and tracking for output-less profession actions through manual completion.
- Classic Search Auctions has a Purchase List hover estimate and confirmation queue for the selected craft-linked shopping list. Plans prefer cheapest unit prices, disclose whole-stack extras and higher price tiers, revalidate each stack, and stop for a new review when auctions or required quantities change. Confirmed spending is linked to the selected craft; extra units retain their actual acquisition cost in the item ledger.
- Three-pane craft manager with selectable pending jobs, editable Buy/Craft/Provide decisions, profession shortcuts, and linked temporary shopping lists that shrink as confirmed purchases arrive.
- Character-owned purchase receipts and craft history. Completed crafts leave the pending queue; history retains material spending, manually recorded sale prices and fees, and profit on sold quantities.
- Confirmed classic buyout and modern commodity/item purchase capture, localized creation-receipt tracking, manual purchase/completion fallbacks, and an explicit, repeat-safe import for previous saved craft plans.
- Compact Craft breakout now summarizes pending crafts and outstanding purchases and opens the full manager. Existing jobs use Update Craft rather than creating duplicate entries.

### Fixed
- Unified MarketSync-owned window backgrounds, buttons and scrollbars with the selected Forever/Legacy theme. Large crafting, inventory ledger and purchase dialogs now share a workspace, restoring the originating craft when a child closes and preserving save/discard/cancel handling for drafts.
- Skip the legacy CRAFT_SHOW event on clients that do not expose it, while retaining older Craft UI hooks on supported clients.
- Prevented circular crafting-panel anchors when Auctionator's panel depends directly or indirectly on MarketSync. Dependent layouts use a stable profession-frame anchor, with guarded reagent-label restoration.

## [0.9.7-rc3] - 2026-10-13

### Fixed
- Retain scan advertisements deferred while the auction house is open and retry them on close, independently of browse-cache state. Rate-limited advertisements now retry after the remaining throttle interval instead of waiting for the next periodic heartbeat.
- Personal scan records are now independent of the cumulative Guild market. Local observations contribute to both; received records update Guild only, without overwriting the player's price or observation time. Existing cumulative history is retained and records identifiable as received are removed from the Personal view.
- Incomplete native search results request remaining pages and never become saved or verified scan records. Search timeouts allow for continued paging activity.
- Native prices use per-item observation times and actual available quantities. Reading or rebuilding caches no longer imports the cumulative database into itself or fabricates current observation buckets.
- Replayed sync points do not duplicate history or activity entries, and re-merging older personal observations cannot replace a newer guild quote. Outbound snapshots use the cumulative verified market and retain the existing revision-based delta selection.

## [0.9.7-rc2] - 2026-10-13

### Fixed
- Separated saved auction prices, history, alerts, and sync freshness by faction. Guild price-sync announcements, requests, and transfers now require an explicit matching faction while retaining Forever playset matching across numbered partitions. Existing unlabelled realm prices remain archived; each faction starts a fresh price history after upgrade.

## [0.9.7-rc1] - 2026-10-13

### Fixed
- Forever guild discovery and price syncing now recognize numbered backend realms within the same playset, such as `ClassicBetaPvP` and `ClassicBetaPvP2`. Matching applies to advertisements, requests, and incoming transfers, with PvP, PvE, RP, and HC kept separate.
- Full character and sender identities retain their original realms; other WoW clients continue to require exact realm matches. Existing saved realm partitions are preserved.

### Added
- The enhanced Classic Search page now supports shopping-list and craft-material searches, collecting all matching live price/stack groups into one table while querying each item and its pages in sequence.
- Added regression coverage for Forever playset discovery and transfer routing, cross-playset rejection, and multi-item live search purchase verification.

### Changed
- Classic sidecar actions for Scan Entire List and Scan Buy Materials now open the enhanced Search page. The bulk Scanner page is unchanged.
- Local deployment now supports the installed `_classic_beta_` client alongside the existing targets.

## [0.9.6] - 2026-10-11

### Added
- Added separate saved craft-request lists with quantities, editable Buy/Craft/Provide decisions, and raw-material purchase exports.
- Added detailed runtime diagnostics and a background Task Manager, with settings centralized in the AddOns settings page.
- Added shared item actions to Scanner list items and Analytics rows/header, including contextual list removal and price alerts.

### Changed
- Broad Processing searches now use built price indexes and saved recipes, yield work across frames, and cancel when hidden or switched to another mode.
- Processing prefers fresher cached observations instead of stale lower prices from another source.
- Batched Network Monitor log/peer rendering and stopped rendering while hidden.
- Improved settings spacing, adaptive button padding, material-menu icon sizing, sidecar access, and theme coverage.
- Simplified alert controls with market-price defaults and auction-house scope checkboxes.

### Fixed
- Recovered localized Browse names and icons when item data arrives after placeholder retries end, including tooltip-triggered loads.
- Handled output-less SoD profession actions without indexing a nil output item ID.
- Corrected current-character profession filtering and improved same-name sync identity checks.
- Removed the automatic protected reload call when changing themes; users apply the saved theme with /reload.

This version is a release candidate. Processing and Alerts remain opt-in beta features; live timeout and multi-client behavior still require in-game validation.

## [0.9.5] - 2026-10-07

### Added
- Added standalone legacy Auction House scanning, grouped item search, guarded purchasing, and the MarketSync sidecar for Classic Era, Season of Discovery, Anniversary, and TBC clients. Legacy builds remain test artifacts pending in-game validation; the CurseForge upload still targets Forever.
- Added automatic legacy window styling on older clients, with a selectable window theme.
- Added cross-character cached profession selection, saved craft analyses, client-specific target materials, and item drag-and-drop in Processing.
- Added a collapsible Analytics item-list sidebar, 12/24/48/96-observation chart zoom, and the visible price range metric.

### Changed
- Simplified watched-list scanning so it uses the checked lists; a separate full-AH scan remains available.
- Preserved manual undercut recommendations on legacy clients while Forever continues to use market-price posting.
- Reworked Processing controls and results to use the available width in both the portable and Auction House windows.

### Fixed
- Fixed a cyclic Trade Skill reagent-label anchor and Processing results overflowing the legacy Auction House window.
- Resolved uncached crafting material IDs to client-localized names when item data loads.
- Improved legacy search layout, buy confirmation feedback, and scanner button spacing.

## [0.9.4] - 2026-10-05

### Changed
- Removed the global alert-discount sliders from both Settings interfaces. Alert prices remain editable per item, and the below-market preset remains in the Alerts editor.

### Fixed
- Added Forever's `16001` interface number to the TOC so the current Forever client no longer marks MarketSync incompatible. Updated the tested target build to 1.60.1.70205.

## [0.9.3] - 2026-09-29

### Added
- Reviewable mass import for alert watchlists: choose a preferred list, then set each item's price, market scope, urgency, enabled state, and inclusion before confirming. Available in both the portable window and Auction House tab.
- Low RAM mode's on-demand loading screen for scan databases, with per-tab cache loading and memory-savings estimates.
- More complete Processing views for material targets and craft profitability, including minimum, expected, and maximum yields.

### Changed
- Processing now uses conservative minimum yields for baseline profit, shows actual return on investment instead of a misleading deal rating, and includes all available data sources.
- Alerts and Processing layouts, buttons, and presets have been reorganized for clearer spacing in both windows. Analytics favorites update immediately when lists change.
- Settings use the Blizzard AddOn menu, expose beta features separately, and hide disabled tabs. Low RAM mode is enabled by default.
- Price posting uses the market price rather than automatically undercutting; unstackable items no longer show a false stack line.

### Fixed
- Scanner feed item names and icons, Processing candidate evaluation and scroll interaction, and historical-price fallback.
- Chat item-link sending and unwanted keyboard interception while MarketSync windows are open; Escape now clears edit-box focus without blocking character controls.
- Network status alignment in the portable window's title bar, duplicate tooltip metadata, and several Alerts/Processing control overlaps.

## [0.9.2] - 2026-09-25

### Added
- Authoritative server time synchronization: introduced `MarketSync.GetServerTime()` using Blizzard's `GetServerTime()` API to eliminate PC clock drift across players.
- Chronological scan tracking: `scanTime` Unix timestamp is now emitted on all `ObservationAPI.v1` batch lifecycle events (`start`, `finish`, `cancel`) and individual observations to facilitate freshness comparisons and ordering.
- Calculated realm timestamps: observations now include `observedTime` in shared realm time (exact seconds for local scans, start of 30-minute interval with $\pm 15$ min precision for synced transfers).
- Published the official `OBSERVATION_API.md` guide detailing realm time alignment and companion synchronization workflows.

## [0.9.1] - 2026-09-25

### Added
- Versioned `MarketSync.ObservationAPI.v1` callback for companion addons (e.g. ForeverLedgerSync). Native, Auctionator-backed, and verified guild-sync paths identify local versus synced observations and emit scan start/finish/cancel lifecycle events. See `OBSERVATION_API.md` for timestamp and quantity precision limits.

## [0.9.0] - 2026-09-25

### Added
- External Data Extraction & Web Import Guide (`DATA_EXTRACTION_GUIDE.md`) documenting how web services, dashboards, and bots can directly import scan data without desktop software or in-game copy limitations.
- Forever-first native Auction House scanning with optional Auctionator coexistence. MarketSync's scanner is disabled by default when Auctionator is detected and can be re-enabled in Settings.
- Exact random-suffix item capture from full scans, with separate variant prices, history, and guild-sync keys.
- Analytics for recent scans, saved shopping lists, and tiered price history. Processing and Alerts are opt-in beta tabs.
- Craft profitability based on the character's captured recipes, disenchant value ranges for supported items, and item-price threshold alerts.

### Changed
- Guild and neutral sync preserve verified-source boundaries and compact 30-minute observations. Recent history remains detailed; older observations are downsampled by the existing retention policy.
- Auctionator scan updates refresh only changed personal Browse rows. Item metadata cache validation runs in bounded slices without modifying price history.
- Analytics recent-items selection avoids resolving metadata for the entire scan database; the View Analytics action no longer covers the native buy-list header.

### Notes
- Forever is the primary release target. Older-client ports and the opt-in beta tabs need continued client validation.
- Disenchant probabilities for Forever custom gear are not independently verified; unsupported green item levels do not receive inferred TBC outcomes.

## [0.8.0-rc2] - 2026-08-03
### Changed
- **Changed**: Added native Interface 11509 metadata and validated the release candidate against the installed WoW Classic Era/Season of Discovery 1.15.9.68940 client and Auctionator 332.
- **Changed**: Confirmed the 1.15.9 Edit Mode/API transition follows the same addon API family as TBC Anniversary 2.5.6. MarketSync's Settings registration, guarded legacy fallbacks, custom frames, minimap alerts, chat transport, and Auctionator full-scan hooks remain compatible on both clients.

## [0.8.0-rc1] - 2026-07-19
### Added
- **Added**: A protocol-revision compatibility framework separates the addon's release version from its wire format. Releases on the same protocol revision may communicate; incompatible clients remain control-plane-only, advertise their version, and receive a clear update notice instead of beginning a transfer that cannot finish.
- **Added**: Session identifiers, ordered chunk numbers, and final sequence metadata now frame each guild broadcast without requiring a completion ACK from every listener.
- **Added**: Notification urgency, minimap flashing, in-addon alert banners, and per-item sound selection. Sound remains disabled by default; on TBC, 0% is a MarketSync hard mute and non-zero playback follows the game's Master volume because `PlaySound` exposes no per-alert gain.

### Changed
- **Changed**: Guild synchronization now elects the exact advertiser of the requested scan and completes one deterministic, sequential broadcast before considering the newest queued advertisement. Parallel data dumps and receiver retries can no longer block the guild queue.
- **Changed**: Main and Neutral AH sync remain independently configurable but share one physical transmitter. Main wins an idle contention window when both scopes are waiting; whichever scope owns the active session then finishes without interruption inside the same total addon-message budget.
- **Changed**: Bulk payloads use compact base-36 delta records so already-known history points are not resent. This reduces transfer size with minimal Lua CPU overhead.
- **Changed**: Incoming data is staged until the matching session finishes. An incomplete or rejected session is purged, never advances freshness, and can never become an outbound broadcast source; the client simply waits for a later normal guild broadcast.
- **Changed**: Existing pre-RC observations remain available for local browsing, but the verified-source migration fails closed: a new successful full scan or complete protocol-2 download is required before that client advertises market data.
- **Changed**: This release candidate is validated for WoW TBC Anniversary 2.5.6 and declares Interface 20506 support while retaining Interface 20505 compatibility.

### Fixed
- **Fixed**: Prospecting, milling, disenchanting, and crafting profitability now use consistent net Auction House proceeds after the 5% sale cut, preventing inflated maximum-buy and profit figures.
- **Fixed**: Variable-yield crafting recipes now use their expected output quantity instead of treating the minimum return as the guaranteed result.
- **Fixed**: Neutral AH freshness is updated only after a real neutral scan is captured; merely closing the Auction House no longer makes stale neutral data appear fresh.
- **Fixed**: Main and Neutral price updates now pass through the shared notification evaluator, and alert thresholds retain their precise copper values when edited.
- **Fixed**: Thirty-minute scan buckets are anchored to Auctionator's scan-day epoch, preventing timezone-dependent revision drift in synchronized history.

## [0.7.0] - 2026-04-02
### Added
- **Added**: **Granular Time-Series Tracking**: MarketSync now bypasses Auctionator's daily lock, enabling highly granular, 30-minute interval price tracking. Every local scan and guild sync packet now records the exact intraday bucket safely.
- **Added**: **Guild Sync Bucket Merging**: The Swarm engine now successfully decodes and merges incoming 30-minute buckets from the guild, dynamically updating your local tracker to seamlessly fill in any missing data points throughout the day.
- **Added**: **Outlier Rejection Filter (Anti-Pollution)**: Added strict price pollution prevention. The system evaluates ultra-high or ultra-low quantity-constrained spikes (under 2 quantity) and securely rejects them to prevent manipulation of the market history graphs.
- **Added**: **Memory Safe String Compressions**: The core Timeseries architecture utilizes Base-36 compressed strings allowing tracking of tens of thousands of items' hourly changes across multiple months seamlessly, using a fraction of standard Lua table memory to protect client performance. 
- **Added**: **Dynamic Purge Cycles**: A new user-controlled configuration allowing players to set automated pruning periods (e.g., 30 Days) for Intraday datasets, optimizing PC performance.

### Improved
- **Improved**: Full Backwards Compatibility: While MarketSync stores the highly granular Intraday data privately in its new arrays, it natively continues passing exactly the exact Daily Minimums to `Auctionator` unmodified natively. This ensures standard tooltips, crafting EV modules, and daily aggregates continue to perform without a hitch.
- **Improved**: Swarm Protocol bump (`ADV`, `PULL`, `BRES`) to explicitly transmit and coordinate bucket-level timestamps.

## [0.6.0] - 2026-03-15
### Added
- **Added**: **Item Detail Dashboard**: A new dedicated window for deep-dive inspection of item pricing trends, volume analysis, and historical scan attribution.
- **Added**: **Sound Customization System**: Expanded Settings with a notification sound dropdown, play button, and a dedicated Alert Volume slider.
- **Added**: **Minimap Shortcuts**: Middle-clicking the minimap button now opens the Notifications tab directly. Right-clicking still opens Settings.
- **Added**: **Batch Notification Actions**: Added "Select All" and "Select Page" to the Notification context menu for easier bulk management of alert lists.

### Improved
- **Improved**: **Unified Source Attribution**: Rewrote the attribution engine to ensure "Personal" scans are always prioritized for the current day across all UI panels (Browse, History, Analytics) and Chat queries.
- **Improved**: **Minimap Button Modernization**: Migrated the custom minimap button to `LibDBIcon-1.0`. This resolves "Custom Button" warnings in minimap managers (MBB/DBI) while preserving the unique flashing notification overlay.
- **Improved**: **UI Overlay Logic**: The History and Analytics panels now correctly handle Z-layering, blocking background clicks and hiding standard browse elements to prevent UI "ghosting."
- **Improved**: **Scan Detection Fidelity**: AH scan detection now tracks the number of items seen "today" via Auctionator, ensuring that "Last Personal Scan" updates even if no brand-new items were added.
- **Improved**: **Metadata Resolution**: Shopping List imports now automatically resolve item metadata (names/icons) even if the item hasn't been cached locally yet.

### Fixed
- **Fixed**: Z-order and layout leaks in the Notifications and Processing tabs where border lines would occasionally bleed through the main content.
- **Fixed**: Alignment of the "Back" button across all detail overlays (History, Analytics, Dashboard) to ensure a consistent navigation experience.

## [0.5.9] - 2026-03-14
### Added
- **Added**: New **Item Analytics** page (`UI_Analytics.lua`) featuring a 14-day price trend chart, detailed status breakdown (Scan Age vs. Stale Threshold), and Data Source Historiography (Personal vs. Guild percentages).
- **Added**: New **Rate Limiter Monitor** (`UI_Monitor.lua`) for real-time visibility into network health, tracking API Messages/sec and Bandwidth (B/s).
- **Added**: **Global Traffic Self-Throttling** logic in `Sync.lua`. The sync engine now monitors total outgoing server traffic (including other addons like Attune) and proactively pauses MarketSync transmissions when thresholds (40 msgs/s or 750 B/s) are met.
- **Added**: New Modular Infrastructure: 
    - `Processing.lua` & `UI_Processing.lua`: Complete backend and frontend for the Arbitrage search engine.
    - `Notifications.lua` & `UI_Notifications.lua`: Core logic for threshold-based alerts and import management.
    - `Neutral.lua`: Dedicated handling for Neutral AH partitioning and sync isolation.
- **Added**: Multi-select support for the Processing tab results. Users can now toggle specific items to track or export instead of bulk actions being the only option.

### Changed
- **Changed**: Refactored historical price logic into a shared `MarketSync.GetItemHistory` utility function in `Processing.lua` for better consistency between UI components.
- **Changed**: Improved network safety by adding a global hook on `C_ChatInfo.SendAddonMessage` to track all addon bandwidth and prevent channel saturation.
- **Changed**: Enhanced Disenchant (DE) logic for TBC Rare items (ilvl 80-114) to correctly identify Small Prismatic Shard outcomes.
- **Changed**: Re-anchored the Notifications panel buttons (Import/Lists) for pixel-perfect alignment with the pagination row.

### Fixed
- **Fixed**: A structural syntax error in `UI_History.lua` (duplicate function block) that prevented the addon from initializing.
- **Fixed**: Escape code error (`|` pipe characters) in Chat Price Check whispers that could cause taints or disconnects; messages now use hyphens for separation.
- **Fixed**: Z-layering and height issues in the Notifications import box; the UI now correctly renders consistently with the Processing panel's layout.
- **Fixed**: Red question mark icons for items not yet in the local cache by implementing a fallback to `GetItemIcon` in the visual resolver.


## [0.5.7] - 2026-03-07
### Added
- **Added**: New `Neutral AH` browse tab backed by isolated neutral data/index storage.
- **Added**: New `Processing` tab with EV arbitrage search, process scan, craft profitability scan, and Auctionator export actions.
- **Added**: New Notifications manager UI (`Notifications` tab) for adding, enabling/disabling, deleting, and importing Notification Requests.
- **Added**: Auctionator shopping-list import workflow for Notification Requests (single list or all lists).
- **Added**: Optional notification sound toggle in Settings (`Enable Notification Sounds`).
- **Added**: Initial `NeutralAHSyncPlan.md` for the neutral sync execution cycle with hard isolation requirements (neutral data never persisted in main Auctionator realm pricing tables), guild-only transport scope, and single-tab neutral UX direction.
- **Added**: Notification Request feature plan including threshold-based alerts and anti-spam re-arm behavior.
- **Added**: Auctionator Shopping List import plan for Notification Requests using Auctionator v1 shopping list APIs and list-manager integration points.

### Changed
- **Changed**: Completed core `ItemProcessingPlan` export path so profitable craft material exports now include Auctionator max-price caps (margin-preserving terms) and quantity hints.
- **Changed**: Processing profession dropdown now builds dynamically from `MarketSync.CraftingData` instead of a hardcoded list.
- **Changed**: Arbitrage/craft result rendering now surfaces stale-data warnings using Auctionator age lookups.
- **Changed**: AH lifecycle now routes neutral AH sessions through dedicated neutral handlers and skips the personal snapshot close pipeline for neutral closes.
- **Changed**: Swarm Queue status mapping expanded with neutral-aware states (`Sending Neutral`, `Receiving Neutral`, `Awaiting Neutral Data`, `Neutral Capture`) plus busy-blocked state rendering.
- **Changed**: Neutral transport handling is now explicitly guild-only at message processing time.
- **Changed**: Multi-source confirmation and scan fingerprint validation scope moved to a deferred protection phase so core neutral isolation + notifications can ship first.

### Fixed
- **Fixed**: Crafting material export previously emitted uncapped exact-name entries, which could break guaranteed margin thresholds when prices moved after scan.
- **Fixed**: Arbitrage export now de-duplicates by input item ID before list creation to avoid duplicate shopping entries.
- **Fixed**: Settings quick-open tab index mismatch after tab expansion (settings now opens the correct tab).
- **Fixed**: Pull-claim coordination could retain stale same-day claimants and block future pulls; added claim timestamping, TTL handling, and explicit claim cleanup on completion/error paths.
- **Fixed**: Neutral full-sync completion now stamps `NeutralScanTime` from the completed transfer timestamp so neutral UI status reflects synced data freshness.
- **Fixed**: Cache/event routing now captures neutral cache-processing lines into the cache stream panel instead of polluting the top network traffic panel.

## [0.5.6] - 2026-03-07
### Fixed
- **Fixed**: A sync overlap race in the Swarm coordinator could still occur after the randomized consensus delay. The responder now performs a second "busy" verification immediately before claiming/sending so only one blast is active at a time.
- **Fixed**: A pull-window gap existed between sending `PULL` and receiving the first `BRES`/`RES` chunk, allowing other work to start in that window. Added a `pullRequestPending` lock with timeout protection so the system remains busy until data starts or the request expires.
- **Fixed**: Debug Console top log noise from cache-build entries. Cache processing messages are now routed back to the **Cache Processing Stream** instead of duplicating into the upper network/traffic panel.
- **Fixed**: Debug Console title anchoring was inconsistent on some frame templates. The title now uses a robust center anchor fallback chain so it remains properly centered.
- **Fixed**: Swarm Queue status labels that included embedded color codes could render inconsistently. Status values are now plain text with centralized color mapping in the monitor renderer.

### Improved
- **Improved**: `ADV` broadcasts are now allowed during active sync activity (with interval throttling) so freshness announcements continue without triggering overlapping sync blasts.
- **Improved**: Added a hard global busy model (`send`, `receive`, `broadcast`, `pull pending`) and deferred-ADV processing hooks so fresher advertisements are queued and pulled only after the active run fully finishes.
- **Improved**: Swarm Queue now exposes richer internal state visibility with color-coded statuses: `Sending`, `Receiving`, `Awaiting Data`, `Version Mismatch`, `Paused (<reason>)`, `Error`, and `Idle`.
- **Improved**: Smart Rules transitions now publish queue-visible paused states and clear pending pull locks when sync becomes ineligible, preventing stale "waiting" state carryover.

## [0.5.5] - 2026-03-06
### Fixed
- **Fixed**: The bootup migration script was incorrectly re-snapshotting the entire live Auctionator database into the offline `PersonalData` cache on every login. Because Guild Sync continuously injects items into the live database, the migration's item count check (`auctCount > pdCount + 500`) would fire repeatedly, wiping the user's genuine personal scan and displaying a false "Today" timestamp. The migration now checks for the presence of `PersonalScanTime` first â€” if you have ever done a real Auction House scan, the bootup migration is completely skipped, preserving your sacred personal scan data.
- **Fixed**: The Browse panel (both Personal Scan and Guild Sync tabs) was only displaying ~8,000 unique items out of ~24,000 in the database. Search results were being deduplicated by `itemID`, which collapsed all variant items sharing the same base ID (e.g. "of the Monkey", "of the Eagle", "of the Bear") into a single row. The deduplication key has been changed to `dbKey`, which is unique per variant, ensuring every item and its distinct suffix enchantment is listed and paginated correctly.
- **Fixed**: The Age column on the Personal Scan tab was displaying `PersonalScanTime` (e.g. "03:17 RT") for every single item regardless of its actual auction age. An item that Auctionator reports as 7 days old would misleadingly show the same timestamp as a freshly scanned item. The precise scan time is now only shown for items scanned today; older items correctly display their real age (e.g. "7d ago").

### Improved
- **Improved**: Item row tooltips in the Browse panel now display additional scan provenance details: **Auction Age** (Today or Xd ago), **Scanned** timestamp (if available), and **Data Source** (Personal or the guild member who contributed the data). This information appears below the standard item tooltip on hover.
- **Improved**: History page bottom bar layout has been realigned. The **Back**, **History**, and **Data** buttons have been repositioned to properly fit inside the three recessed gold bar slots. The **Last Guild Sync** / **Latest Data** label, item count, and scan pagination text have been spaced out to avoid overlapping the navigation buttons and to match the alignment of the main browse tabs.
- **Improved**: The History page's guild sync status bar now uses the same logic as the Guild Sync browse tab â€” displaying **"Latest Data"** when your personal scan is the most recent, and **"Last Guild Sync"** when guild sync data is newer. The item count now shows the total live database item count (consistent with the browse panel) instead of the `ItemMetadata` attribution count, which was showing a different â€” and confusing â€” number.
- **Improved**: The Browse panel now distinguishes between **Auction Age** and **Source Scan Time** with two separate columns. The **Age** column now correctly shows how old the auction listing data is ("Today", "7d ago"), while a new **Src Age** column displays the exact time the source scanned the data (e.g. "03:17 RT"). Previously, the Age column conflated both values â€” showing the source scan time instead of the auction age on the Guild Sync tab.
- **Improved**: **Smart Rules state transitions** are now logged to the Debug Console. When entering or leaving combat, dungeons, raids, battlegrounds, or arenas, the console displays a color-coded `[Smart Rules]` entry showing whether sync was **DISABLED** (red) or **ENABLED** (green) along with the specific reason (e.g. "Entered Dungeon", "Left Combat").
- **Improved**: Cache processing events (index build progress, async item resolution, guild commit) are now also displayed in the **main Network Monitor** log panel alongside network events, not just in the separate Cache Processing Stream debug panel. This gives you visibility into cache activity without needing to open the full Debug Console.

## [0.5.4] - 2026-03-02
### Fixed
- **Fixed**: A severe UI taint issue where action bar items, macros, and tradeskills would unexpectedly darken and become "unavailable" (as if missing required reagents/tools, like a Blacksmithing Hammer). This was caused by the background cache builder aggressively requesting item data from the WoW server (up to 200 items per tick), which flooded the client's item cache event dispatcher. This blocked the default UI from receiving `GET_ITEM_INFO_RECEIVED` events for player inventory items. The cache builder requests have been drastically throttled across all cache speed presets (e.g., Maximum speed lowered from 200 to 40 items/tick), completely eliminating the client stall while maintaining fast indexing performance.

## [0.5.3] - 2026-02-25
### Improved
- **Improved**: **Hybrid Metadata Retention Policy**. Introduced a two-tier automated pruning system that prevents unbounded RAM growth from `ItemMetadata` accumulation over long-term usage. **Tier 1** caps per-item `days` attribution sub-tables to the **7 most recent scan days**, removing old day-by-day "who synced it" entries that no feature relies on. **Tier 2** removes the **entire** metadata entry for items whose `lastTime` is older than **30 days** â€” if nobody has scanned or synced an item in a month, the attribution data is stale and meaningless. On a mature dataset (~30k items with months of daily scans), this reduces `ItemMetadata` RAM usage by approximately **75-80%**. The pruning runs lazily at **Stage 2.5** (60 seconds after login), slotted between passive sync startup and search index building, with zero impact on gameplay performance. **Auctionator's price database is never touched** â€” only MarketSync's own attribution metadata is pruned.

## [0.5.2] - 2026-02-22
### Fixed
- **Fixed**: A stale `CachedScanStats` cache caused the Swarm to report an incorrect item count after receiving a sync. The cached count was written once per session by `CountRecentItems()` and never invalidated when incoming `BRES` data inserted new items into the Auctionator database. Any `ADV` broadcast that fired mid-transfer would silently advertise the pre-sync count. The cache is now eagerly invalidated on the very first `BRES` chunk of each sync session, and again when `CommitGuildSync()` finalizes the merge â€” guaranteeing the next `ADV` always re-counts from the live database.
- **Fixed**: A race condition between the 8-second idle timeout and the `END` packet that could cause a fully successful sync to be misidentified as "partial." If the idle timer fired before `END` arrived, it reset `RxCount` to 0. When `END` then checked `rxCount >= itemsSent`, it saw 0 and skipped the `PersonalScanTime` stamp â€” leaving the client eligible for a redundant re-PULL on the next ADV cycle. Introduced a `sessionRxTotal` counter that survives the timeout reset, so the `END` handler always has the true received count for completeness validation.
- **Fixed**: The Chat Price Check anti-flood system (`? [Item Link]`) was completely non-functional, causing every client on the network to reply simultaneously. Three bugs were identified and resolved: (1) **Self-reply** â€” clients replied to their own queries because the self-sender filter only applied to addon protocol messages, not chat events. Self-queries are now properly ignored. (2) **No addon-channel coordination** â€” the old system relied on detecting another client's visible *chat reply* to cancel a pending response, but chat messages have delivery latency and both random timers would fire before either reply was delivered. A new two-phase `CLAIM` protocol has been introduced: when a client's random timer fires, it broadcasts `CLAIM;itemID` on the addon prefix (near-instant, zero chat throttle) but holds its chat reply for a 300ms grace period. If a competing `CLAIM` arrives during that window, a deterministic alphabetical-name tiebreaker guarantees exactly one winner â€” even when two clients fire within milliseconds of each other. (3) **Wider lottery window** â€” the random delay has been widened from 0.5â€“2.0s to 0.5â€“3.0s to further reduce the chance of timer collisions.
- **Fixed**: The `BroadcastRecentData()` ticker never cancelled itself after the coroutine finished, causing an orphaned timer that fired indefinitely. It now self-cancels once the broadcast completes.

### Improved
- **Improved**: `UpdateLocalDBByKey()` â€” the sync hot path â€” now caches the realm database reference once per call instead of resolving `GetRealmDB()` 6 times per item. During a 2,000-item sync this eliminates ~12,000 redundant `GetNormalizedRealmName()` lookups.
- **Improved**: The passive advertisement ticker no longer performs a redundant `IsInInstance()` check. This condition is already handled by `CanSync()` inside `SendAdvertisement()`, which also covers combat, raids, dungeons, PvP, and arena â€” a strict superset.
- **Improved**: The `CLAIM` handler now evicts stale `claimContestants` entries for items no longer in play, preventing the table from growing indefinitely over long sessions with frequent `?` queries.

## [0.5.1] - 2026-02-21
### Improved
- **Improved**: Data throughput limit increased from 3 channels to **5 parallel channels**. This raises network utilization to ~1250 bytes/second (~80 items/sec), significantly dropping the time it takes to complete massive bulk syncs.
- **Improved**: **Contextual Mute (Smart Bandwidth)**. Active Swarm transfers (`ADV` polling, `PULL` requests, and seeding payloads) are now strictly suppressed if the player is in Combat, a Raid, a Dungeon, a Battleground, or an Arena. This completely guarantees MarketSync leaves 100% of network baseline available overhead for combat-critical addons (like Details! and DBM) precisely when you need it most.
- **Improved**: Added a **Smart Rules** GUI toggle button inside the Settings tab. This opens a new configuration frame that allows you to easily toggle off the Contextual Mute if you manually prefer to let MarketSync push data during combat or while inside instances.
- **Improved**: The background Swarm **Cache Indexer** is now also bound by the Smart Rules configuration. Heavy local data processing will automatically and seamlessly pause the exact moment you enter combat or an instance, and pick up exactly where it left off when you exit.
- **Improved**: Filter categories in the Browse Window no longer display a distracting scrollbar or shrink when expanded. They are permanently fixed at their native width, and players can freely scroll them up and down using their mouse wheel.
- **Improved**: Search results table sorting logic is now significantly more robust and mimics the native Auction House: Sorting by Level now prioritizes the highest rarity items first, then drops to alphabetical order. Sorting by Rarity drops to alphabetical order if rarities are identical.
- **Improved**: MarketSync now listens to the global `AUCTION_HOUSE_SHOW` event, dynamically locking its Swarm Cache Indexer and Network `ADV` broadcasts. This guarantees MarketSync will silently wait and not consume resources or advertise incomplete strings while you are actively running a fresh Auctionator page scan.
- **Fixed**: Restructured the UI bindings over on the Settings tab so the new 'Smart Rules' button doesn't visually overlap the 'Reset Data' or 'Rebuild Caches' buttons.
- **Fixed**: Corrected a deep scoping bug inside the `C_Timer.NewTicker` logic that inadvertently locked the high-speed Swarm data multiplexer strictly to `MSyncD1`, dropping its intended round-robin speed. It now mathematically guarantees iteration across all 5 channels sequentially at roughly 80 items/sec.
- **Fixed**: Stripped the forceful generic `tonumber()` conversion on inbound database keys during `BRES` chunk parsing. Items arriving as numeric strings (e.g. `"1234"`) are seamlessly stored natively to the Auctionator DB, cleanly wiping out instances of twin duplicate items displaying in the search menu.
- **Fixed**: Built a dynamic deduplication filter layer over the top of the graphical `Browse` search pipeline. If overlapping identical twin internal Auctionator keys somehow exist (or have been created previously), the rendering layer actively collapses them and strictly prints the copy with the lowest overall price.
- **Fixed**: Severed a legacy "item count tiebreaker" in the Chat engine that could trigger an infinite sync loop. If two clients share the exact identical `TSF` timestamp, the engine will mathematically guarantee their payloads match perfectly and unconditionally drop any arbitrary `< / >` exact item count disparities.

## [0.5.0] - 2026-02-20
### Improved
- **Improved**: Full `dbKey` string preservation (Protocol v4). The sync engine now safely transmits the raw Auctionator suffix formats (e.g. `11976:0:0:0:0:0:684:0`) utilizing a new `_` delimiter. This guarantees that **all** randomized enchantments and suffix items ("of the Bear", "of the Eagle") are perfectly preserved, synchronized, and accurately priced across the guild.
- **Improved**: Settings tab Auto-Refresh. The Index Cache status indicators on the Settings page now smoothly poll and update in real-time every 0.5 seconds, preventing the progress from looking "stuck" until you swap tabs.
- **Improved**: `ACK` Overload Prevention. Added a randomized 1-to-20 second jitter delay to the final `ACK` message when a client finishes downloading a full database. This completely prevents guild channel disconnection floods when massive 500-player guilds all finish a bulk transfer simultaneously.
- **Improved**: The default Minimap Icon angle was moved from 0 degrees (3 o'clock) to 215 degrees (bottom-left) to cleanly avoid overlapping with Blizzard's default tracking and zoom buttons.
- **Improved**: Added **Hard Search** capability logic to the Browse index engine. Users can now perfectly isolate massive variant pools by wrapping their query string in exact quotes (e.g., `"Runecloth"` vs just `Runecloth`), immediately hiding derivative items.

### Fixed
- **Fixed**: UI Browse Indexing Drop. Rewrote the `ParseItemID` omni-parser to intelligently locate numeric bases regardless of arbitrary Auctionator string prefixes (`item:`, `i:`, letter suffixes). This completely fixes the bug where tens of thousands of variant items correctly existed in the local cache but silently failed to appear in the Browse search list.

## [0.4.5] - 2026-02-20
### Fixed
- **Fixed**: A critical sender coroutine starvation bug that caused mid-transfer disconnects. When large stretches of items were skipped (unparseable dbKey formats), the coroutine would run for too long without yielding, causing WoW to silently kill the execution frame. A safety yield every 500 scanned entries now prevents this.
- **Fixed**: ADV item count inflation. `CountRecentItems` was counting ALL dbKeys in the Auctionator database (including unparseable suffix formats like `"12345:0:0:0"`), but `RespondToPull` could only send items with recognized key formats (`%d+`, `g:%d+`, `p:%d+`). The advertised count now matches the actual transferable count, preventing receivers from seeing partial sync percentages that never reach 100%.
- **Fixed**: Personal Scan snapshot inflation. `SnapshotPersonalScan` was cloning every entry from the Auctionator databaseâ€”including ~20,000 items with unparseable dbKey formatsâ€”into the PersonalData pool. The snapshot now filters with the same parseable-key validation used by the sync engine, so the reported item count matches what can actually be displayed in the Browse tab.
- **Fixed**: Sync freshness backwards compatibility with v0.4.3 clients. When the sender doesn't include TSF (legacy client), the system now correctly falls back to item count comparison instead of silently failing the freshness check.

### Improved
- **Improved**: Explicit `END` packet for verified sync completion. The sender now transmits a dedicated `END;itemsSent;messagesSent;senderTSF` control message when the transfer finishes, allowing the receiver to immediately commit instead of waiting for an 8-second idle timeout.
- **Improved**: Verified full-sync validation. The receiver compares its `RxCount` against `itemsSent` from the END packet. Only when `RxCount >= itemsSent` does it stamp its freshness. Partial or timed-out syncs remain eligible for re-PULL on the next ADV cycle.
- **Improved**: Sender TSF passthrough prevents ping-pong sync loops. The receiver stamps the sender's original `PersonalScanTime` (not `time()`) so both clients share the same TSF watermark and neither sees the other as "fresher."
- **Improved**: ADV and PULL suppression during active transfers. Clients no longer broadcast advertisements or initiate new PULLs while actively sending or receiving data, eliminating redundant sync cycles.
- **Improved**: Personal Scan snapshot isolation. `SnapshotPersonalScan()` is no longer called after guild sync commits â€” the Personal Scan tab only updates when the player personally visits the Auction House.
- **Improved**: Guild Sync tab redesigned as "Best Available Data" view. Instead of only showing items tagged with network metadata, the Guild Sync tab now indexes the complete live Auctionator databaseâ€”your personal scan as baseline plus any incoming guild sync data merged on top. This ensures the Guild tab always shows the most up-to-date prices regardless of source. When you scan the AH, the index is automatically invalidated and rebuilt with your fresh data.
- **Improved**: Automatic data migration on login. If existing `PersonalData` contains unparseable legacy keys from pre-0.4.5, the addon automatically re-snapshots on login to clean up inflated countsâ€”no manual data wipe required.
- **Improved**: Debug Console line caps set to 500 lines (network log, cache stream) and 50 lines (swarm queue) to prevent unbounded RAM growth during long sessions.
- **Improved**: Cache builder coroutine ticker now respects the Cache Speed slider interval instead of hardcoded 0.01s.

## [0.4.4] - 2026-02-20
### Fixed
- **Fixed**: A severe ambiguity bug in the Swarm consensus logic. Previously, if two users scanned on the exact same "day" (e.g., today), the sync receiver would aggressively reject the upload if the incoming payload had superficially *fewer* items due to natural Auction House churn over the span of a few hours. The Swarm Receiver now intelligently parses the exact Realm Timestamp (`TSF`), prioritizing absolute time freshness over volatile item count differentials.
- **Fixed**: Unregistered outgoing broadcast events. The Debug Console's Network Monitor previously ignored `CHAT_MSG_ADDON` packets matching your own character name, making it impossible to see your own data transmissions. Outgoing `[ADV]`, `[PULL]`, and `[ACCEPT]` signals are now natively hooked to safely bypass the chat filter, visually printing to your console so you know exactly when your client pings the guild.
- **Fixed**: A cross-character data leak involving `SyncStats`. The all-time database seeding leaderboards were improperly writing your network statistics directly into the global `MarketSyncDB` root instead of your isolated `MarketSync.GetRealmDB()` partition. The counters have been rerouted to prevent cross-realm data contamination.

### Improved
- **Improved**: Complete conversion of all local timestamps to Realm Time (`RT`). Timestamp displays on the Personal Scan tab, Guild Sync tab, and Chat Price Checks now uniformly reflect the server's timezone, negating confusion across different geographical locations.
- **Improved**: The Personal Scan tab date formatting was rewritten. It now dynamically calculates the physical Realm Time offset to accurately display `Today at XX:XX RT`, `Yesterday at XX:XX RT`, or `Month DD at XX:XX RT`. This replaces the static (and often incorrect) "Today at" text applied to legacy database entries. Local timezone acronyms (EST, PST, CEST, etc.) were completely stripped from the UI to match the new unified Realm Time standard.
- **Improved**: Swarm Network Protocol upgraded. The `[ADV]` broadcast data packet now transmits a discrete 5th parameter specifically representing the rigid Realm Timestamp (`TSF`) of your data cache, allowing all clients in the swarm to accurately reconstruct chronological sync timelines.

## [0.4.3] - 2026-02-20
### Improved
- **Improved**: Swarm sync engine completely rewritten for maximum throughput within WoW's documented addon message limits. The system now uses **3 parallel data channels** (`MSyncD1`, `MSyncD2`, `MSyncD3`) with round-robin dispatch at 1 msg/sec per prefix, achieving **3 messages per second** sustained (744 bytes/sec, well under the 2000 CPS safe limit). Combined with **base-36 payload encoding** (~30% compression), each message packs ~16 items into 248 bytes. Total throughput: **~48 items/sec**. A full 2355-item sync completes in **~50 seconds** in a single pass with zero drops, down from 5-6 retry cycles over 25+ minutes.
- **Improved**: The `BRES` bulk sync protocol has been upgraded to **v3**. All numeric fields (itemID, price, quantity, day) are now base-36 encoded per-item (`id:price:qty:day`), and transmitted on dedicated data channel prefixes separate from control messages. The receiver auto-detects encoding format and is fully backwards-compatible with decimal v1/v2 data from older clients.
- **Improved**: The Network Monitor window has been expanded into a full **Debug Console**. It now contains three panels: the Sync Network event log, the Swarm Queue tracker, and a new **Cache Processing Stream** that emits live timestamped entries as the index builder reads, resolves, and commits Personal and Guild data â€” so you can see exactly what the cache engine is doing at any given moment.
- **Improved**: Item history attribution has been upgraded from a single flat "last writer wins" source stamp to a **per-scan-day attribution model**. Each day in an item's history now independently credits the player who actually contributed that specific day's price data, so the History popup correctly displays the original contributor per day rather than crediting the most recent sync partner for every row. Old save data gracefully falls back to legacy attribution.

### Added
- **Added**: Sender and receiver both now emit **checkpoint progress notifications** to the Debug Console every 100 items, showing exact counts of items sent, messages transmitted, database entries scanned, and total items received â€” providing full visibility into sync progress.
- **Added**: A "Reset Data" button has been added to the Settings tab. This securely wipes all MarketSync tables and immediately processes a fresh Personal Scan snapshot, entirely without deleting or tampering with your legacy Auctionator system data.
- **Added**: A "Rebuild Caches" button has been added to the Settings tab. This lets you manually trigger a re-index of the Personal and Guild databases so you can see the cache processing status update in real-time.

### Removed
- **Removed**: The "Run Bulk Sync" button and `/ms sync` slash command have been removed. The passive sync system automatically advertises and syncs every 5 minutes, making manual triggers redundant.

## [0.4.2] - 2026-02-19
### Fixed
- **Fixed**: Decoupled the MarketSync `Personal Scan` cache from the Live Swarm database. When you visit the Auction House, the addon now takes a rigid snapshot of your data and clones it into an isolated `PersonalData` memory pool.
- **Fixed**: Personal scans and Guild Sync data are now strictly and physically separated in the Browse tabs.
  - The `Personal Scan` tab physically reconstructs its search index from your isolated snapshot pool. Incoming Guild Syncs can aggressively overwrite Live prices without ever touching or shrinking your Personal UI tab data.
  - The `Guild Sync` tab strictly builds its index by filtering the most up-to-date live Swarm metadata.
- **Fixed**: A data parsing crash where Swarm Syncs would randomly halt perfectly in the middle of a chunk transmission. This occurred when the core engine encountered a rare corrupt Auctionator item entry containing a history array `h` but completely lacking a local market price `m`.

### Improved
- **Improved**: First-launch protection. If you install MarketSync `0.4.2` and have an existing Auctionator database but no offline snapshot, the addon will automatically clone your existing live data within 5 seconds of logging in so your UI does not appear blank.
- **Improved**: `Personal Scan` tab now displays a clean, user-friendly prompt requesting the player to visit the Auction House if their offline cache is 100% empty, instead of simply saying "No results found."
- **Improved**: Leaderboard UI has been redesigned. Filter buttons have been moved into the frame layout (instead of crowding the title bar window controls), added column titles, and implemented subtle row highlights.
- **Improved**: The Version Guard system now continuously tracks legacy clients that attempt to sync with the swarm. Your client will correctly ignore their outdated data payloads, but will now explicitly list the user as "Legacy (vX.X.X)" in your real-time Swarm Queue so you can politely inform guildmates they need to update.
- **Improved**: Implemented deep Swarm Trace Logging. If the Swarm Coordinator experiences a catastrophic coroutine failure while transmitting data, the exact `dbKey` causing the database loop to crash will now be visibly pushed to the Network Monitor event log so users and developers can easily track corrupted edge-case table data. Furthermore, the broadcaster will send a network-wide `ERR` pulse instantly notifying the receiving player exactly why their sync stream halted mid-transfer.

## [0.4.1] - 2026-02-19
### Added
- **Global Network Monitor**: Added a live Tx/Rx (Send/Receive) bandwidth indicator to the top right of the main window so you can safely watch data synchronize in real-time. Also added a standalone, draggable Network Monitor popup window in the Settings tab that acts as a P2P debugging console. It features a full event log and a scrollable Swarm Queue tracker that dynamically lists all connected local and active guild peers based on their synchronization status.
- **Swarm Coordinator**: Implemented a decentralized consensus protocol for data syncing. When multiple users have the same updated data, they now automatically coordinate and elect a single "seeder" to broadcast the payload. This prevents redundant spam in the guild channel and preserves network bandwidth. Your local connection is natively shown in the new Swarm Queue so you can visibly confirm when you are idling, queuing, seeding, or downloading from the swarm.
- **Version Guard**: The passive sync system now smartly handles version mismatches. If the newest data comes from a newer version of the addon, your outdated client will safely disable its network sync and prompt you to update (your offline browsing and personal scans will continue to work perfectly). If the data comes from an older version of the addon, your client will simply ignore it, allowing the new network to persist without interruption.

### Fixed
- **Fixed**: A severe logic bug prevented clients with massive Auctionator databases (>50k items) from properly interacting with the Swarm Network. The passive detection engine used a hard-coded sample size of 200 items to determine if your data was "fresh" enough to broadcast to the guild. Because arrays are unordered in Lua, it almost entirely missed newly updated items, tricked the client into thinking its DB was empty, and resulted in complete network silence. The engine now calculates absolute data integrity safely without lagging your game: it builds a highly efficient Hash of your scan stats and caches it. The cache dynamically invalidates itself if you visit the Auction house or receive network syncs, ensuring your client announces perfectly accurate Swarm availability every time.
- **Fixed**: Hard-throttled the bulk broadcast system to send 25 items per second. Previously, the system attempted to push thousands of items per second causing the WoW client to silently drop ~98% of the data to protect from chat floods, resulting in "only 24 items synced" out of a full scan.
- **Fixed**: Swarm Network transmission throttle. Previously, the system strictly limited network packets to 20-25 items per second to avoid triggering the WoW client's AddonMessage throttle (which silently drops fast network spam). The Swarm Network has been vastly upgraded with a new `BRES` core module that chunks payloads into 220-byte arrays, compressing ~15 items into a single network API message. The throttle has been aggressively raised and safely tuned to transmit ~150 network objects per second smoothly, making Swarm P2P syncs extremely fast without encountering silent drops.
- **Fixed**: Swarm API collisions for massive guilds. If multiple Swarm seeders possessed the same Auction Data (e.g. 10 users finish a scan within 10 minutes), a random delay of 0-2 seconds was used to establish consensus over who transmits the `PULL` queue. During high concurrency, network latency often caused multiple seeders to claim the transmission queue simultaneously and mathematically saturate the Guild bandwidth constraints. The consensus delay window has been safely expanded to 0-8 seconds, giving all clients enough physical ping overhead to detect a "claiming" seeder before initiating their own redundant data floods.
- **Fixed**: Same-day silence anomaly. Previously, if you organically looked up a single item on the Auction House, it correctly logged your client's data as "Today". If a guildmate then finished a massive 20,000-item system scan that was also logged as "Today", your client would ignore their massive upload because it assumed both arrays were equally fresh. The addon now natively verifies absolute chunk sizes of same-day arrays and will actively request a Swarm push if a guildmate holds more objects than you do on the exact same timestamp.
- **Improved**: The Personal Scan display previously only showed "Today" or "0d ago". The addon now securely snapshots the exact hour and minute (e.g. `2:43 PM`) your client closed the Auction House, and cleanly displays that exact timeframe next to your locally acquired items, so you can perfectly gauge if the Guild Sync network holds future data compared to your local cache.
- **Fixed**: Sync broadcast now correctly handles items not yet cached by the game client, preventing "0 items synced" issues when pushing data to guildmates.
- **Improved**: The Leaderboard UI has been heavily refined. You can now toggle between "All Time" and "Weekly" seeding stats using buttons at the top right of the leaderboard. Because Swarm "seeders" can push hundreds of thousands of items, the raw tracker numbers became bloated and unreadable. The "Items Synced" column has been properly renamed to "Items Seeded" (to reflect P2P uploads to the guild network), and massive numbers are now cleanly formatted with `k` and `m` suffix abbreviations (e.g. `2.4m items`).

## [0.4.0-beta] - 2026-02-19
### Initial Public Beta Release
First major release for testing. Introduces the core Guild Sync functionality and Offline Browsing.

### Added
- **Passive Guild Sync**: Automatically shares Auctionator scan data between guild members in the background.
- **Offline Auction House**: Browse the entire synced database anywhere in the world via `/ms` or the minimap button.
- **Chat Price Checks**:
    - Type `? [Item Link]` in chat to query the network for the latest price.
    - Added **Anti-Flood System**: Randomized response delay (0.5s - 2.0s) to prevent chat spam when multiple users have the addon.
    - Added suppression logic: If another user replies first, your addon cancels its pending message.
- **History & Analytics**:
    - "History" button in Browse tab opens a detailed graph of price trends.
    - View individual scan data points (Price, Quantity, Scanner Name).
- **Settings Panel**:
    - **Lock Minimap Button**: Prevent accidental drags.
    - **Enable/Disable Chat Replies**: Toggle the `?` query feature.
    - **Passive Sync**: Turn background data sharing on/off.
    - **Debug Mode**: View verbose sync logs.
- **UI & Aesthetics**:
    - Custom "Paper Doll" style 2D Character Portrait in the main window.
    - Clean, tabbed interface (Browse, Personal Scan, Guild Sync, Leaderboard, Settings).
    - Minimap Button: Left-Click to open window, Right-Click to jump straight to Settings.
    - Custom Icon integration (support for `icon.tga` or `.blp` in addon folder).

### Changed
- Rebranded from "AuctionatorAnnouncer" to **MarketSync**.
- Moved "Lock Minimap Button" option from Interface Options to the main addon Settings tab for better accessibility.
- Optimized item cache building to run in the background without freezing the game client.
- Standardized background textures to official Blizzard `Browse` styling for seamless integration.

### Fixed
- Fixed "hard edge" visual artifacts on the main window background.
- Fixed overlapping text in the Settings tab layout.


## [0.3.0] - 2026-02-18 (Internal)
### Added
- Basic chat query functionality.
- Initial implementation of the Browse tab.

## [0.2.0] - 2026-02-17 (Internal)
### Added
- Core sync protocol (`ADV` / `REQ` / `PULL` / `RES`).
- Database structure for storing multi-realm data.

## [0.1.0] - 2026-02-15 (Internal)
### Added
- Project initialization.
- Auctionator API integration.
