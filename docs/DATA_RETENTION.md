# MarketSync data retention and pack imports

| Data source or preset | Detailed history | Daily summaries | Weekly summaries | Total retention | History copied at pack import |
|---|---|---|---|---|---|
| Website archive on GitHub | Hourly captures | — | — | All collected history under the current archive policy | — |
| Daily data pack | Ages 0–7 days, hourly captures | Ages 8–30 days | Ages 31–90 days | 90 days | Depends on addon preset |
| Addon Light | Ages 0–3 days, 30-minute buckets | Through day 7 | Through day 30 | 30 days | Latest price only |
| Addon Standard | Ages 0–7 days, 30-minute buckets | Through day 30 | Through day 90 | 90 days | Latest price plus 1 day per item |
| Addon Full (default) | Ages 0–7 days, 30-minute buckets | Through day 30 | Through day 180 | 180 days | Latest price plus up to 3 days per item |

The daily GitHub Actions build takes the latest 90 days of available captures and publishes the compiled packs to GitHub Releases and CurseForge. The website uses the GitHub archive directly. Moving the archive to Cloudflare D1 and R2 and deciding when to trim it are future work.

| Pack | Market boundary |
|---|---|
| Forever | Region, ruleset and faction, plus Neutral for that region and ruleset |
| Classic Progression | One shared auction house per connected realm group, covering both factions |

The market pack is a separate addon that loads on demand. At login, MarketSync reads its manifest without loading the data. It compares the newest priced observation in the character's market (X-PackLastSlot) with the newer of the local full scan and the guild's full scan. X-PackDate identifies the build for display. A newer scan prompts the player to import. Accepting fills missing price rows and updates older rows from a data pack while preserving player scans. The import applies the selected history preset and advises /reload to release the loaded pack from memory.

After reload, selecting the Data Pack source in Analytics can load its bundled history on demand. A price lookup can also load the pack. Bundled history remains available in the installed pack independently of the amount copied into saved data.

Sources: [daily build](https://github.com/Bl4ut0/MarketSyncData/blob/master/.github/workflows/data-packs.yml), [compiler](https://github.com/Bl4ut0/MarketSyncData/blob/master/scripts/compile.js), and [addon retention and import code](../MarketSync/Config.lua).
