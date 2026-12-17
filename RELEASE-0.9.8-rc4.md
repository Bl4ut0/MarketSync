# MarketSync 0.9.8-rc4

Release candidate supporting **Forever (`1.60.1`)**, **Classic Era / SoD (`1.15.8`, `1.15.9`)**, **Anniversary / TBC (`2.5.5`, `2.5.6`)**, **Classic Progression (`3.8.0`, `5.5.3`)**, and **Retail (`12.0.0`, `12.0.1`)**. Auctionator is optional.

## Profession Recipe-List Profit Indicators & Accessibility

- **Stacked Profit Arrows**: Displays 1–3 stacked chevron markers (`1–19%`, `20–49%`, `50%+` Direct AH ROI) cleanly in the left gutter of every recipe row in both Modern/Forever (`ProfessionsFrame`) and Classic (`TradeSkillFrame`), shifted beside Blizzard's level-up markers with zero overlap. Hover any arrow for a full Direct AH cost, net sale, profit, and vendor breakdown.
- **Toggleable Gold Profit & ROI %**: Independently toggle **Recipe Profit Arrows** (on by default), **Recipe List Gold Profit** (off by default), and **Recipe List ROI %** (off by default) in Blizzard AddOn Settings or MarketSync Settings. Smart overlap detection automatically hides right-edge Gold/ROI text on rows where the spell name or `[N]` craft quantity would collide.
- **Colorblind Modes**: Added a live **Colorblind Mode** selector supporting **Off (Green / Red)**, **Auto (Match WoW)**, **Protanopia (Red-Blind)**, **Deuteranopia (Green-Blind)**, **Tritanopia (Blue-Yellow)**, and **High Contrast (Monochrome)** across profession arrows, ROI labels, overlays, Breakdown window, tooltips, and Processing tables.

## Crafting & Sidecar Fixes

- **Multi-Yield & Range-Yield Profitability**: Properly scales profit and ROI for multi-yield (`x2`, `x200`) and range-yield (`x2-4`) recipes across item tooltips, Profession overlays, Breakdown drawer, and Processing tables, showing full min–max ranges when yields vary.
- **Stay on Craft Tab When Buying**: Left-clicking a `BUY:` material in the AH Sidecar Craft tab now searches the Auction House while keeping the Sidecar on the Craft tab.
- **Breakdown Save Craft Persistence**: Saving from Materials & Crafting Choices after clicking **Optimal**, **Buy Finished**, or editing nodes now cleanly overwrites any stale Craft/Buy or Provide overrides in existing Craft lists.
