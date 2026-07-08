<#
.SYNOPSIS
  Test the user's Xray config against every downloaded version (in parallel) and
  emit the results table with exit IP, geo and tunnel latency.
.EXAMPLE
  ./run-all.ps1 -Config $HOME/.xray-test/user-config.json
  ./run-all.ps1 -Config ./cfg.json -MaxParallel 6 -MaskIp
.NOTES
  Requires pwsh 7+. WorkDir: -WorkDir > $env:XRAY_TEST_HOME > $HOME/.xray-test.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Config,
    [string]$WorkDir,
    [string[]]$Versions,          # default: every folder under clients/
    [int]$BasePort = 10810,       # each version gets BasePort + index
    [int]$MaxParallel = 4,        # set 1 to force sequential
    [int]$TimeoutSec = 12,
    [switch]$MaskIp               # also mask IPs in the summary (fully shareable)
)
$ErrorActionPreference = 'Stop'
$libPath = Join-Path $PSScriptRoot 'lib.ps1'
. $libPath

$WorkDir = Resolve-WorkDir $WorkDir
if (-not (Test-Path $Config)) { throw "Config not found: $Config" }
$clientsDir = Join-Path $WorkDir 'clients'
if (-not (Test-Path $clientsDir)) { throw "No clients dir under $WorkDir. Run bootstrap.ps1 first." }

$plat = Get-Platform
if (-not $Versions -or $Versions.Count -eq 0) {
    $Versions = @(Get-ChildItem -Path $clientsDir -Directory |
        Where-Object { Test-Path (Join-Path $_.FullName $plat.Exe) } |
        Select-Object -ExpandProperty Name)
}
if ($Versions.Count -eq 0) { throw "No installed clients found under $clientsDir." }
$Versions = @($Versions | Sort-Object { ConvertTo-XrayVersion $_ })
Write-Host "==> Testing $($Versions.Count) versions ($($plat.OS)/$($plat.Arch)): $($Versions -join ', ')" -ForegroundColor Cyan

# Exact feature boundaries from the cloned git history, computed ONCE.
$rawCfg = Get-Content -Path $Config -Raw
$features = Get-ConfigFeatures -ConfigText $rawCfg
$boundaries = @{}
if ($features.Count) {
    Write-Host "==> Config features: $($features -join ', '); resolving boundaries from git..." -ForegroundColor Cyan
    $boundaries = Get-FeatureBoundaries -Repo (Join-Path $WorkDir 'repo') -Features $features
    foreach ($k in $boundaries.Keys) { Write-Host "    $k -> introduced $($boundaries[$k].Intro) (present@head=$($boundaries[$k].PresentAtHead))" }
}

$jobs = 0..($Versions.Count - 1) | ForEach-Object { [pscustomobject]@{ V = $Versions[$_]; Port = $BasePort + $_ } }

if ($MaxParallel -le 1) {
    $results = foreach ($j in $jobs) {
        Write-Host "`n--- $($j.V) ---" -ForegroundColor Yellow
        Invoke-XrayTest -Version $j.V -Config $Config -WorkDir $WorkDir -SocksPort $j.Port -TimeoutSec $TimeoutSec -Boundaries $boundaries
    }
} else {
    $results = $jobs | ForEach-Object -ThrottleLimit $MaxParallel -Parallel {
        . $using:libPath
        Invoke-XrayTest -Version $_.V -Config $using:Config -WorkDir $using:WorkDir -SocksPort $_.Port -TimeoutSec $using:TimeoutSec -Boundaries $using:boundaries
    }
}

$results = @($results | Sort-Object { ConvertTo-XrayVersion $_.Version })
foreach ($r in $results) {
    if ($r.Success) { Write-Host ("  {0,-14} OK  {1}  {2}  {3}ms" -f $r.Version, $r.ExitIp, $r.GeoText, $r.LatencyMs) -ForegroundColor Green }
    else            { Write-Host ("  {0,-14} FAIL  {1}" -f $r.Version, $r.Reason) -ForegroundColor Red }
}

$resultsDir = Join-Path $WorkDir 'results'
New-Item -ItemType Directory -Force -Path $resultsDir | Out-Null

(Format-ResultTable -Results $results)          | Set-Content -Path (Join-Path $resultsDir 'summary.md')        -Encoding UTF8
(Format-ResultTable -Results $results -MaskIp)  | Set-Content -Path (Join-Path $resultsDir 'summary.public.md') -Encoding UTF8

$results |
    Select-Object Version,
        @{n = 'ExitIp'; e = { if ($_.Success) { $_.ExitIp } else { 'ERROR' } } },
        @{n = 'Geo'; e = { $_.GeoText } },
        @{n = 'LatencyMs'; e = { $_.LatencyMs } },
        @{n = 'Detail'; e = { if ($_.Success) { $_.Comment } else { (Protect-Secrets $_.Reason) + ' :: ' + $_.Suggestion } } } |
    Export-Csv -Path (Join-Path $resultsDir 'summary.csv') -NoTypeInformation -Encoding UTF8

Write-Host "`n================ SUMMARY ================" -ForegroundColor Cyan
Write-Host (Format-ResultTable -Results $results)
Write-Host "`nSaved: summary.md (IPs visible), summary.public.md (IPs masked), summary.csv"
Write-Host "Shareable per-version config: results/<ver>/run-config.public.json"
