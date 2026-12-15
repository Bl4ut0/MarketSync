param(
    [string]$WowRoot = "W:\"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Every client flavor lives beneath the same mounted WoW root. Deploy only the
# MarketSync addon, and skip product folders that are not installed there.
$resolvedWowRoot = (Resolve-Path -LiteralPath $WowRoot).Path
$products = @('_anniversary_', '_classic_', '_classic_beta_', '_classic_era_', '_classic_era_ptr_', '_forever_', '_retail_')
foreach ($product in $products) {
    $addOnsPath = Join-Path (Join-Path $resolvedWowRoot $product) 'Interface\AddOns'
    if (-not (Test-Path -LiteralPath $addOnsPath -PathType Container)) {
        Write-Host "Skipping $product (not installed under $resolvedWowRoot)"
        continue
    }
    & (Join-Path $PSScriptRoot 'install_local.ps1') -WowRoot $WowRoot -Product $product -Addon MarketSync
}
