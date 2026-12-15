---
description: Safely deploy MarketSync to the user's installed WoW clients on W:\
---

# /local — Local Build & Install Workflow

This workflow copies MarketSync from the development project to the user's Tailscale-connected WoW share at `W:\`. All client flavors use subfolders beneath that shared root. Use the single-client installer for a named flavor or the deploy-all script to update every installed product folder.

## Prerequisites

- PowerShell available.
- The WoW network share is mounted at `W:\`, or an explicit `-WowRoot` supplied.
- `MarketSync/MarketSync.toc` present in the project source.

## Step-by-Step Procedure

1. **Deploy to a client**:
   Deploy to Forever (the single-client default):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .tools/install_local.ps1 -Product _forever_
   ```

   Deploy to Era with `-Product _classic_era_`, or deploy to every installed client under `W:\` with:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .tools/deploy_all.ps1
   ```

2. **Verify Installation**:
   The installer stages the source, compares every file's length and SHA256 hash, retains the previous install under `.tools/backups/<product>/`, and restores it automatically if deployment or verification fails. Confirm the installed version if desired:
   ```powershell
   Get-Content "W:\_forever_\Interface\AddOns\MarketSync\MarketSync.toc" | Select-String "^## Version:"
   Get-Content "W:\_classic_era_\Interface\AddOns\MarketSync\MarketSync.toc" | Select-String "^## Version:"
   ```

3. **Confirm**:
   ```
   ✅ MarketSync deployed locally!

     Reload your WoW UI (/reload) to pick up the changes.
   ```
