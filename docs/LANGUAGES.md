# MarketSync language support

Last updated: 2026-12-03. This covers the addon (`MarketSync/`), the website (`MarketSyncWeb`) and the data pack CurseForge descriptions (`MarketSyncData/docs/curseforge-descriptions/`).

## 1. Languages the game clients use

World of Warcraft ships 12 client locales. Blizzard has no separate Portugal client, so Portuguese players in the EU play on `ptBR`. enGB uses the English strings.

| Client | Language | Regions it serves (this project) |
| --- | --- | --- |
| enUS | English (US) | US, Oceanic, EU |
| enGB | English (UK) | EU (uses the English strings) |
| deDE | German | EU |
| frFR | French | EU |
| esES | Spanish (Spain) | EU |
| esMX | Spanish (Latin America) | US (Latin American players) |
| itIT | Italian | EU |
| ptBR | Portuguese (Brazil) | EU Portuguese players, and Brazil |
| ruRU | Russian | EU |
| koKR | Korean | KR |
| zhTW | Traditional Chinese | TW |
| zhCN | Simplified Chinese | Not a data region here (China) |

These languages have no WoW client, so players use the English client. The addon and the website offer them as choices, and they are picked by hand:

| Language | Why | Source of the choice |
| --- | --- | --- |
| Japanese (jaJP) | Major market with no WoW client | Added by hand |
| Polish (plPL) | Large European market with no WoW client | Added by hand |
| Turkish (trTR) | Large market with no WoW client | Added by hand |
| Pirate (English) | Fun option | Added by hand, never chosen automatically |

Candidates not built yet: Portuguese (Portugal) as its own file, Arabic, Thai and Vietnamese. Each would be a new locale file plus a settings entry.

## 2. Support by system

Status key: **Full** means every text in the listed area is translated. **Partial** means the listed area is translated and the rest stays English. Every other language file is complete for its listed area.

| Language | Addon | Website | Pack descriptions (CurseForge) |
| --- | --- | --- | --- |
| English (enUS) | Full (reference) | Partial | Yes |
| English (UK) | Uses enUS | Uses enUS | Uses enUS |
| Deutsch (deDE) | Partial | Partial | Yes |
| Français (frFR) | Partial | Partial | Yes |
| Español España (esES) | Partial | Partial | Yes |
| Español Latinoamérica (esMX) | Partial | Partial | Yes |
| Italiano (itIT) | Partial | Partial | Yes |
| Português Brasil (ptBR) | Partial | Partial | Yes |
| Русский (ruRU) | Partial | Partial | Yes |
| 한국어 (koKR) | Partial | Partial | Yes |
| 简体中文 (zhCN) | Partial | Partial | Yes |
| 繁體中文 (zhTW) | Partial | Partial | Yes |
| 日本語 (jaJP) | Partial | Partial | Yes |
| Polski (plPL) | Partial | Partial | Yes |
| Türkçe (trTR) | Partial | Partial | Yes |
| Pirate (English) | Partial | Partial | Yes |

### What is translated

**Addon** (`MarketSync/Locales/`, one file per language, loaded by the TOC):
- Interface Language picker in the Window Theme card of the Configuration panel (`/ms config`). Use `/reload` to apply changes to open windows.
- The whole Configuration panel (Blizzard AddOns options): section headers, option names, tooltips, and buttons.
- Minimap button tooltip, the two confirmation popups, the reset message, the six main window tab names, and the `/ms` command list.

**Website** (`client/src/i18n/`, one file per language):
- Header download button and the workspace navigation.
- The Auction House browser: search, level and rarity filters, sort options, category header, market capture selector, and the "Simulated" badge.
- Language picker in the site header. "Auto" follows the browser language.
- Azeroth Experience has a Language selector in the Escape menu and a second selector in Project & Help. Both share the site's saved choice.
- Azeroth Experience translates controls and messages across Project & Help, the Auction House, the character sheet, professions, analytics, chat, the HUD, and game menus. Static text is marked with `data-i18n` and page scripts use the lookup in `client/azerothexperience/js/i18n.js`. Item, realm, city and pack names stay in English.

**Pack descriptions** (`MarketSyncData/docs/curseforge-descriptions/<locale>.json`): summary and description for each language. Paste them into the CurseForge project page for each pack. The pack upload script does not send descriptions.

### What is still English

**Addon** (not yet moved to translation files): most of the window content. This includes the Browse, Processing, Analytics, Alerts, History, Monitor, and Debugging tab bodies; the Main tab settings in `UI_Main.lua`; the Neutral AH and Sync messages; chat messages printed with `print`; scanner and posting messages; and the Data review window.

**Website**: the standard dashboard still has English text in Analytics, Professions, Shopping Lists, Alerts, item detail and history, and the mobile layout (`MobileApp.tsx`). Azeroth Experience uses English where a translation is unavailable. The Harbor page and server errors also have English text.

Item names, Auction House names, realm names, character names and data pack keys are game data. They are never translated, because the data keys are built from them.

## 3. Missing and planned

- Addon: move the strings listed above into `Locales/enUS.lua` and the other files. Then extend `tests/test_locales.js` if you add a new file type.
- Website: move the strings listed above into `client/src/i18n/locales/`. TypeScript already fails the build if a locale misses a key.
- Pack descriptions: no Portugal (pt-PT) file yet.
- Languages not yet available anywhere: see the candidates in section 1.

## 4. How the parts stay in step

- **Addon**: `tests/test_locales.js` (run by `npm test`) fails if any language misses a key that English has, if placeholders do not match English, if a file is missing from `MarketSync.toc`, or if a file is not offered in settings. The key lookup is `MarketSync.L(key, ...)`; it falls back to English for missing keys.
- **Website**: `client/src/i18n/locales/*.ts` are typed `Messages`, so `tsc` fails when a key is missing. `client/tests/i18n.test.ts` checks the same and the browser-language mapping. `client/tests/azerothexperience-i18n.test.ts` checks the page's marked keys against the English file.
- **Pack descriptions**: `MarketSyncData/tests/test_pack_descriptions.js` checks the fields, locale codes, summary length and paragraph count.

## 5. Adding a language

1. Copy `MarketSync/Locales/enUS.lua` to `<code>.lua`, named with the client code where there is one (for example `deDE`) or a language code plus country otherwise (for example `jaJP`). Translate each value and keep the placeholders in the same order.
2. Add the file to `MarketSync/MarketSync.toc` after the other `Locales` lines.
3. Add the language to `Locale.LANGUAGES` in `Locale.lua`. If it is a WoW client locale, also add it to the client list in `tests/test_locales.js`.
4. Copy `client/src/i18n/locales/enUS.ts` to `<code>.ts`, add it to `MESSAGES` and `LANGUAGE_OPTIONS` in `client/src/i18n/index.ts`, and add a `BROWSER_TAGS` entry.
5. Add `MarketSyncData/docs/curseforge-descriptions/<code>.json`.
6. Run `npm test` in MarketSync, `npx vitest run client/tests/i18n.test.ts` in MarketSyncWeb, and `node tests/test_pack_descriptions.js` in MarketSyncData.
