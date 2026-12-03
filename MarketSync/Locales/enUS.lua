-- =============================================================
-- MarketSync - English (US) strings
-- This is the reference language. Every other language file must
-- define every key found here (tests/test_locales.js enforces this).
-- Keep the placeholders (%s, %d, %.1f) in the same order in every
-- translation.
-- =============================================================

MarketSync.Locale.Register("enUS", {
    -- Language row (Configuration panel)
    LANG_HEADER = "Interface Language:",
    LANG_HINT = "Pick the language for MarketSync's windows and settings. Auto follows your game client. Type /reload after changing.",
    LANG_AUTO = "Auto (game client)",

    -- Configuration panel (Blizzard AddOns options)
    PANEL_TITLE = "MarketSync Configuration",
    PANEL_OPEN_WINDOW = "Open MarketSync Window",
    PANEL_SUBTITLE = "Memory, scanning, crafting, notifications, and peer sync.",

    -- Minimap button tooltip
    MINIMAP_LEFT = "|cFF00FF00Left-Click|r to Open Window",
    MINIMAP_RIGHT_LEDGER = "|cFF00FF00Right-Click|r to Open Item Ledger",
    MINIMAP_SHIFT_RIGHT_SETTINGS = "|cFF00FF00Shift-Right-Click|r for Settings",
    MINIMAP_RIGHT_SETTINGS = "|cFF00FF00Right-Click|r for Settings",
    MINIMAP_MIDDLE = "|cFF00FF00Middle-Click|r for Notifications",
    MINIMAP_SHIFT_LEFT = "|cFF00FF00Shift-Left-Click|r to toggle alerts for this session",
    MINIMAP_MUTED = "|cffffaa00Alerts muted until logout|r",

    -- Confirmation dialogs and messages
    POPUP_MUTE_TEXT = "Mute all MarketSync alerts for this session? You can turn them back on with Shift-Left-Click on the minimap button. This confirmation appears only once.",
    POPUP_RESET_TEXT = "Delete all MarketSync auction scan and synchronized market data for this realm? This cannot be undone. Shopping lists, alerts, professions, and settings will be kept. The UI will reload afterward.",
    POPUP_RESET_BUTTON = "Delete Market Data",
    MSG_RESET_CANCELED = "Reset canceled because a sync is active.",

    -- Performance & Memory
    MEM_HEADER = "Performance & Memory Management",
    MEM_DESC = "Configure RAM conservation, on-demand loading, and background caching rate.",
    LOWRAM = "Enable Low RAM Mode (Default: ON)",
    LOWRAM_DESC = "Builds search data only when a page needs it, and frees a source after 5 minutes unused and off screen. Saved scan data is not affected.",
    KEEP_MAIN = "Keep Main Tab Source Loaded",
    KEEP_MAIN_DESC = "In Low RAM mode, keep the source shown on the Main tab (Latest, Personal or Guild) loaded so it opens instantly. For Latest, Personal and Guild are built once, merged, then freed; new scans and syncs are added to Latest as they arrive. Everything else still loads on demand.",
    KEEP_GUILD = "Keep Guild Index Loaded",
    KEEP_GUILD_DESC = "In Low RAM mode, keep the Guild page's search index loaded so it opens instantly. Guild sync does not need this: it always reads your saved guild data directly.",
    PREBUILD = "Pre-Build Search Index on Startup",
    PREBUILD_DESC = "Pre-indexes stored auction data shortly after login. When Low RAM mode is enabled, on-demand indexing is recommended instead.",
    SPEED_HEADER = "Cache Build Speed:",

    -- Saved history
    HIST_HEADER = "Saved History",
    HIST_DESC = "How much price history MarketSync keeps in your saved data. Smaller settings use less disk and memory.",
    HIST_KEPT = "History Kept:",

    -- Professions & crafting
    PROF_HEADER = "Professions & Crafting",
    PROF_DESC = "Direct in-game trade skill margin calculations, vendor pricing, and materials tree.",
    PROF_TRADESKILL = "TradeSkill Costs & Profitability (Production)",
    PROF_TRADESKILL_DESC = "Show crafting costs, net profit margins (with 5% AH cut), vendor materials, and recursive component trees directly in the Blizzard TradeSkill window.",

    -- Auction house & scanning
    AH_HEADER = "Auction House & Scanning",
    AH_DESC = "Auction House integration, tooltip prices, yields, and chat price answering.",
    AH_ANALYTICS = "Enable Analytics Tab",
    AH_ANALYTICS_DESC = "Show price history charts, volume trends, and item stats in both main window and Auction House.",
    AH_AUCTIONATOR = "Use Auctionator Scanning (if present)",
    AH_AUCTIONATOR_DESC = "Let Auctionator perform full AH scans and import its price database. If disabled or Auctionator is absent, MarketSync uses its native high-speed scanner.",
    AH_TOOLTIP_PRICES = "Show Auction Prices on Tooltips",
    AH_TOOLTIP_PRICES_DESC = "Display buyout prices, stack totals, and scan freshness directly on item tooltips.",
    AH_EV = "Show Expected Values (EV) on Tooltips",
    AH_EV_DESC = "Show expected yields and EV values for Prospecting, Milling, and Disenchanting.",
    AH_CHAT = "Enable Chat Price Check ('? [item]')",
    AH_CHAT_DESC = "Automatically answer queries from other players using '? [Item Link]'.",
    AH_INVENTORY = "Track Character Inventory and Show Tooltip Counts",
    AH_INVENTORY_DESC = "Track bags, equipped items, bank, and mail across your characters. Turn this off to stop MarketSync tracking and item counts if you use Syndicator or Baganator.",
    MOD_KEY = "Details Modifier Key:",

    -- Audio & notifications
    AUDIO_HEADER = "Audio & Notifications",
    AUDIO_DESC = "Audible alert triggers and visual deal notifications.",
    AUDIO_LOCKED = "|cffffaa00[BETA LOCKED]|r Audio and visual notifications require the |cffffd700Price Alerts|r module.\nTurn on |cffffd700[BETA] Enable Price Alerts Tab|r under Beta Features below to unlock audio and alert settings.",
    AUDIO_UNLOCK = "Enable Price Alerts (Beta)",
    NOTIF_SOUND = "Enable Notification Sounds",
    NOTIF_SOUND_DESC = "Play a sound when a tracked notification request triggers.",
    SOUND_PREVIEW = "Preview selected alert sound.",
    ALERT_VOLUME = "Alert Volume",
    FLASH_MINIMAP = "Flash Minimap for Alerts",
    FLASH_MINIMAP_DESC = "Flash the MarketSync minimap button until notifications are acknowledged.",
    RAID_ALERTS = "Show On-Screen Alert Banner",
    RAID_ALERTS_DESC = "Display triggered notifications in the on-screen raid-warning banner.",

    -- Data sync & swarm
    SWARM_HEADER = "Data Sync & Swarm",
    SWARM_DESC = "Peer-to-peer guild network synchronization, privacy, and latency management.",
    SYNC_GUILD = "Enable Guild Sync",
    SYNC_GUILD_DESC = "Enable or disable guild data syncing. When disabled, the Guild Sync tab is hidden and swarm status shows as 'Disabled'.",
    SYNC_NEUTRAL = "Enable Neutral AH Sync",
    SYNC_NEUTRAL_DESC = "Enable or disable Neutral AH data syncing.",
    LOCK_MINIMAP = "Lock Minimap Button",
    LOCK_MINIMAP_DESC = "Prevent the minimap button from being dragged.",
    HIDE_MINIMAP = "Hide Minimap Icon",
    HIDE_MINIMAP_DESC = "Hide the MarketSync minimap button. Use AddOns settings or /ms to open MarketSync again.",
    MANAGE_USERS = "Manage Users",
    MANAGE_USERS_DESC = "Block or unblock sync partners.",
    SMART_RULES = "Smart Rules",
    SMART_RULES_DESC = "Configure where background sync and cache indexing are allowed.",

    -- Beta
    BETA_HEADER = "Beta & Experimental Features",
    BETA_DESC = "Modules currently under active development.",
    BETA_PROCESSING = "|cffff6600[BETA]|r Enable Processing Tab",
    BETA_PROCESSING_DESC = "Show the Processing tab (recursive solver, vendor arbitrage, and batch shopping list) on MainFrame and Auction House.",
    BETA_ALERTS = "|cffff6600[BETA]|r Enable Price Alerts Tab",
    BETA_ALERTS_DESC = "Show the Alerts tab (price alerts, watchlist, and deal triggers) on both portable window and Auction House.",

    -- Window theme
    THEME_HEADER = "Window Theme",
    THEME_HINT = "Auto uses Legacy on older clients and Forever on modern clients. Type /reload after changing.",
    THEME_AUTO = "Auto (game version)",
    THEME_FOREVER = "Forever",
    THEME_LEGACY = "Legacy",

    -- Debugging & diagnostics
    DEBUG_HEADER = "Debugging & Diagnostics",
    DEBUG_DESC = "Optional portable tab, diagnostic messages, and maintenance tools.",
    DEBUG_TAB = "Show Debugging Tab in MarketSync Window",
    DEBUG_TAB_DESC = "Keep the Debugging tab visible in the portable MarketSync window.",
    DEBUG_DIAG = "Enable Debug Diagnostics",
    DEBUG_DIAG_DESC = "Print verbose synchronization, retention, and scanning diagnostics in chat.",
    DEBUG_OPEN = "Open Debugging Window",

    -- Main window tab names
    TAB_MAIN = "Main",
    TAB_NEUTRAL = "Neutral AH",
    TAB_ANALYTICS = "Analytics",
    TAB_PROCESSING = "Processing",
    TAB_ALERTS = "Alerts",
    TAB_DEBUG = "Debugging",

    -- Slash command help (/ms with no arguments). Command names stay in English.
    HELP_HEADER = "Commands:",
    HELP_OPEN = "/ms [search|browse] (also /marketsync, /aucann) - Toggle main MarketSync window.",
    HELP_CRAFT = "/ms craft (or /mscraft, /crafts) - Open Crafting & Materials Manager.",
    HELP_LEDGER = "/ms ledger (or /msledger, /ledger) - Open Item & Gold Ledger.",
    HELP_SIDECAR = "/ms sidecar (or /sidecar, /mssidecar) - Toggle Shopping Lists & Bag Selling drawer.",
    HELP_IMPORT = "/ms import [string] - Import a !MS1! shopping list string (or open dialog).",
    HELP_EXPORT = "/ms export [list] - Export a shopping list to a !MS1! string.",
    HELP_THEME = "/ms theme [legacy|forever|auto] - Switch UI theme.",
    HELP_CONFIG = "/ms config (or /ms stats) - Open settings panel.",
    HELP_TOOLTIP = "/ms tooltip - Check the price tooltip (hover an item first).",
    HELP_DEBUG = "/ms debug - Turn debug messages in chat on or off.",
    HELP_BLOCK = "/ms block [name] - Block a sender.",
    HELP_UNBLOCK = "/ms unblock [name] - Unblock a sender.",
    HELP_DATA = "/msdata - Review MarketSync data.",
})
