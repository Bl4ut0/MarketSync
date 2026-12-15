# MarketSync agent instructions

## Local World of Warcraft deployment

- The user's development checkout deploys to the Tailscale-connected WoW network share at `W:\`. All installed WoW flavors use this same root, with one product subfolder per flavor.
- Known product folders include `_anniversary_`, `_classic_`, `_classic_beta_`, `_classic_era_`, `_classic_era_ptr_`, `_forever_`, and `_retail_`.
- Use `.tools/install_local.ps1` for one explicitly named product or `.tools/deploy_all.ps1` to deploy MarketSync to every installed product under `W:\`. The multi-deploy script skips product folders that are not installed. Both scripts stage the copy, retain a backup, and verify installed files by SHA-256.
- Never assume the default local `C:\Program Files (x86)\World of Warcraft` install path.
- After deployment, report each exact target and verified version. The player must `/reload` or restart the client to load changed addon files.
