<#
.SYNOPSIS
  Download several Xray-core clients for THIS OS/arch, save each changelog, and
  clone the repo/docs (used for exact feature-boundary detection).
.EXAMPLE
  ./bootstrap.ps1 -Count 6
  ./bootstrap.ps1 -Versions v26.6.0,v1.8.24,v1.7.5 -SkipClone
.NOTES
  WorkDir: -WorkDir arg > $env:XRAY_TEST_HOME > $HOME/.xray-test. Requires pwsh 7+.
#>
[CmdletBinding()]
param(
    [string]$WorkDir,
    [string[]]$Versions,
    [int]$Count = 6,
    [string]$AssetName,          # override auto-detected OS/arch asset
    [switch]$SkipClone
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/lib.ps1"

$WorkDir = Resolve-WorkDir $WorkDir
$plat = Get-Platform
if (-not $AssetName) { $AssetName = $plat.Asset }
Write-Host "==> Platform: $($plat.OS)/$($plat.Arch)  asset: $AssetName  exe: $($plat.Exe)" -ForegroundColor Cyan

$clientsDir   = Join-Path $WorkDir 'clients'
$changelogDir = Join-Path $WorkDir 'changelogs'
$repoDir      = Join-Path $WorkDir 'repo'
New-Item -ItemType Directory -Force -Path $clientsDir, $changelogDir, $repoDir | Out-Null

Write-Host "==> Querying XTLS/Xray-core releases..." -ForegroundColor Cyan
$releases = Get-XrayReleases
Write-Host "    got $($releases.Count) releases."

if (-not $Versions -or $Versions.Count -eq 0) {
    $Versions = Select-VersionSpread -Releases $releases -Count $Count
    Write-Host "==> Auto-selected spread: $($Versions -join ', ')" -ForegroundColor Cyan
} else {
    Write-Host "==> Using requested versions: $($Versions -join ', ')" -ForegroundColor Cyan
}

$byTag = @{}
foreach ($r in $releases) { $byTag[$r.tag_name] = $r }

$manifest = @()
foreach ($v in $Versions) {
    Write-Host "`n--- $v ---" -ForegroundColor Yellow
    $rel = $byTag[$v]
    if (-not $rel) {
        try { $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/XTLS/Xray-core/releases/tags/$v" -Headers (Get-GitHubHeaders) }
        catch { Write-Warning "  release '$v' not found: $($_.Exception.Message)"; continue }
    }

    $notes = "# Xray-core $v`n`nPublished: $($rel.published_at)`n$($rel.html_url)`n`n" + $rel.body
    $notes | Set-Content -Path (Join-Path $changelogDir "$v.md") -Encoding UTF8

    $asset = $rel.assets | Where-Object { $_.name -eq $AssetName } | Select-Object -First 1
    if (-not $asset) {
        $pattern = ($AssetName -replace '\.zip$', '') -replace 'Xray-', ''
        $asset = $rel.assets | Where-Object { $_.name -match [regex]::Escape($pattern) -and $_.name -match '\.zip$' } | Select-Object -First 1
    }
    if (-not $asset) { Write-Warning "  no '$AssetName' asset on $v; skipping binary."; continue }

    $destDir = Join-Path $clientsDir $v
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    $zip = Join-Path $destDir $asset.name
    $exe = Join-Path $destDir $plat.Exe

    if (Test-Path $exe) {
        Write-Host "  already present: $exe"
    } else {
        Write-Host "  downloading $($asset.name) ..."
        try {
            Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -Headers (Get-GitHubHeaders)
            Expand-Archive -Path $zip -DestinationPath $destDir -Force
            Remove-Item $zip -ErrorAction SilentlyContinue
            if ($plat.OS -ne 'windows' -and (Test-Path $exe)) { & chmod +x $exe 2>$null }
        } catch { Write-Warning "  download/unzip failed for $v : $($_.Exception.Message)"; continue }
    }

    $manifest += [pscustomobject]@{ version = $v; exe = $exe; published = $rel.published_at; hasGeo = (Test-Path (Join-Path $destDir 'geoip.dat')) }
    Write-Host "  ready: $exe" -ForegroundColor Green
}

$manifest | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $WorkDir 'manifest.json') -Encoding UTF8

if (-not $SkipClone) {
    foreach ($r in @(
        @{ url = 'https://github.com/XTLS/Xray-core.git';      dir = (Join-Path $repoDir 'Xray-core') },
        @{ url = 'https://github.com/XTLS/Xray-docs-next.git'; dir = (Join-Path $repoDir 'Xray-docs-next') }
    )) {
        if (Test-Path (Join-Path $r.dir '.git')) {
            Write-Host "==> pull $($r.dir)" -ForegroundColor Cyan
            git -C $r.dir pull --ff-only 2>&1 | Out-Host
        } else {
            Write-Host "==> clone $($r.url) (full, for boundary detection)" -ForegroundColor Cyan
            git clone $r.url $r.dir 2>&1 | Out-Host
        }
    }
} else {
    Write-Host "==> -SkipClone set; boundary detection will fall back to changelogs." -ForegroundColor DarkGray
}

Write-Host "`n==> Bootstrap done. WorkDir: $WorkDir" -ForegroundColor Green
Write-Host "    Next: save the user's config, then run-all.ps1 -Config <path>"
