<#
.SYNOPSIS
  Test the user's Xray config against ONE downloaded version (with geo + latency).
.EXAMPLE
  ./test-config.ps1 -Version v1.8.24 -Config $HOME/.xray-test/user-config.json
.NOTES
  WorkDir: -WorkDir > $env:XRAY_TEST_HOME > $HOME/.xray-test. Requires pwsh 7+.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Config,
    [string]$WorkDir,
    [int]$SocksPort = 10810,
    [int]$TimeoutSec = 12
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/lib.ps1"

$WorkDir = Resolve-WorkDir $WorkDir
if (-not (Test-Path $Config)) { throw "Config not found: $Config" }

$rawCfg = Get-Content -Path $Config -Raw
$features = Get-ConfigFeatures -ConfigText $rawCfg
$boundaries = Get-FeatureBoundaries -Repo (Join-Path $WorkDir 'repo') -Features $features

$r = Invoke-XrayTest -Version $Version -Config $Config -WorkDir $WorkDir -SocksPort $SocksPort -TimeoutSec $TimeoutSec -Boundaries $boundaries

Write-Host ""
if ($r.Success) {
    Write-Host "[$Version] OK  exit-ip=$($r.ExitIp)  geo=$($r.GeoText)  latency=$($r.LatencyMs)ms" -ForegroundColor Green
} else {
    Write-Host "[$Version] FAIL  $($r.Reason)" -ForegroundColor Red
    Write-Host "         fix: $($r.Suggestion)" -ForegroundColor DarkYellow
}
Write-Host "  sites: $((($r.Sites.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join '  '))"
Write-Host "  logs:  $($r.LogPath)"
$r
