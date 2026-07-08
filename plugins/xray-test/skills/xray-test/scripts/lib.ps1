# lib.ps1 — shared helpers for the xray-test skill (cross-platform: pwsh 7+).
# Dot-source from bootstrap.ps1 / test-config.ps1 / run-all.ps1.

# --------------------------------------------------------------------------
# Paths & platform
# --------------------------------------------------------------------------

# WorkDir precedence: explicit arg > $env:XRAY_TEST_HOME > $HOME/.xray-test.
function Resolve-WorkDir {
    param([string]$WorkDir)
    if ($WorkDir)              { return $WorkDir }
    if ($env:XRAY_TEST_HOME)   { return $env:XRAY_TEST_HOME }
    return (Join-Path $HOME '.xray-test')
}

function Get-Platform {
    if ($script:CachedPlatform) { return $script:CachedPlatform }
    $isWin = if ($null -ne $IsWindows) { [bool]$IsWindows } else { $env:OS -eq 'Windows_NT' }
    $isMac = if ($null -ne $IsMacOS)   { [bool]$IsMacOS }   else { $false }
    $arch  = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
    $os    = if ($isWin) { 'windows' } elseif ($isMac) { 'macos' } else { 'linux' }
    $suffixMap = @{
        'windows|X64'   = 'windows-64';      'windows|Arm64' = 'windows-arm64-v8a'; 'windows|X86' = 'windows-32'
        'linux|X64'     = 'linux-64';        'linux|Arm64'   = 'linux-arm64-v8a';   'linux|Arm'   = 'linux-arm32-v7a'; 'linux|X86' = 'linux-32'
        'macos|X64'     = 'macos-64';        'macos|Arm64'   = 'macos-arm64-v8a'
    }
    $key = "$os|$arch"
    $suffix = if ($suffixMap.ContainsKey($key)) { $suffixMap[$key] } else { "$os-64" }
    $script:CachedPlatform = [pscustomobject]@{
        OS    = $os
        Arch  = $arch
        Exe   = if ($isWin) { 'xray.exe' } else { 'xray' }
        Curl  = if ($isWin) { 'curl.exe' } else { 'curl' }
        Asset = "Xray-$suffix.zip"
    }
    return $script:CachedPlatform
}

# --------------------------------------------------------------------------
# GitHub releases
# --------------------------------------------------------------------------

function Get-GitHubHeaders {
    $h = @{ 'User-Agent' = 'xray-test-skill'; 'Accept' = 'application/vnd.github+json' }
    if ($env:GITHUB_TOKEN) { $h['Authorization'] = "Bearer $($env:GITHUB_TOKEN)" }
    return $h
}

function Get-XrayReleases {
    param([int]$PerPage = 100, [int]$Pages = 4)
    $all = @()
    for ($p = 1; $p -le $Pages; $p++) {
        $url = "https://api.github.com/repos/XTLS/Xray-core/releases?per_page=$PerPage&page=$p"
        $batch = Invoke-RestMethod -Uri $url -Headers (Get-GitHubHeaders) -ErrorAction Stop
        if (-not $batch) { break }
        $all += $batch
        if ($batch.Count -lt $PerPage) { break }
    }
    return $all
}

# Pick $Count stable tags evenly spaced across history (newest+oldest always in).
function Select-VersionSpread {
    param([object[]]$Releases, [int]$Count = 6)
    $stable = @($Releases | Where-Object { -not $_.prerelease -and -not $_.draft })
    if ($stable.Count -eq 0) { $stable = @($Releases) }
    $n = $stable.Count
    if ($n -le $Count) { return @($stable | ForEach-Object { $_.tag_name }) }
    $idx = 0..($Count - 1) | ForEach-Object { [int][math]::Round($_ * ($n - 1) / ($Count - 1)) }
    $idx = @($idx | Select-Object -Unique)
    return @($idx | ForEach-Object { $stable[$_].tag_name })
}

# --------------------------------------------------------------------------
# Version comparison (handles both v1.8.24 semver and v26.6.0 CalVer)
# --------------------------------------------------------------------------

function ConvertTo-XrayVersion {
    param([string]$Tag)
    $s = "$Tag" -replace '^v', ''
    $s = $s -replace '[^0-9.].*$', ''      # drop -rc / -beta suffixes
    if ($s -notmatch '\.') { $s = "$s.0" }
    $ver = $null
    if ([version]::TryParse($s, [ref]$ver)) { return $ver }
    return [version]'0.0'
}

# --------------------------------------------------------------------------
# Config helpers
# --------------------------------------------------------------------------

function Set-Prop {
    param($Obj, [string]$Name, $Value)
    if ($Obj.PSObject.Properties.Name -contains $Name) { $Obj.$Name = $Value }
    else { $Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
}

# Conservative JSONC -> object: strip /* */ blocks and whole-line // comments.
function ConvertFrom-Jsonc {
    param([string]$Text)
    $noBlock = [regex]::Replace($Text, '/\*[\s\S]*?\*/', '')
    $kept = foreach ($line in ($noBlock -split "`n")) {
        if ($line -match '^\s*//') { '' } else { $line }
    }
    return (($kept -join "`n") | ConvertFrom-Json -Depth 100)
}

function Get-ConfigFeatures {
    param([string]$ConfigText)
    $f = @()
    if ($ConfigText -match '"security"\s*:\s*"reality"' -or $ConfigText -match 'realitySettings') { $f += 'reality' }
    if ($ConfigText -match 'xtls-rprx-vision')                     { $f += 'vision' }
    if ($ConfigText -match 'xtls-rprx-(direct|splice|origin)')     { $f += 'legacy-xtls' }
    if ($ConfigText -match '"network"\s*:\s*"xhttp"')              { $f += 'xhttp' }
    if ($ConfigText -match '"network"\s*:\s*"splithttp"')          { $f += 'splithttp' }
    if ($ConfigText -match '2022-blake3')                          { $f += 'ss2022' }
    if ($ConfigText -match 'mldsa|ml-dsa|ml-kem|post[-_]?quantum') { $f += 'pq-reality' }
    return , $f
}

# --------------------------------------------------------------------------
# Secret redaction (for anything printed or written to summaries)
# --------------------------------------------------------------------------

function Protect-Secrets {
    param([string]$Text, [switch]$MaskIp)
    if (-not $Text) { return $Text }
    $t = $Text
    $t = [regex]::Replace($t, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '***UUID***')
    $t = [regex]::Replace($t, '("(?:password|psk|id|privateKey|publicKey|shortId|serverName|Host|path)"\s*:\s*")[^"]+(")', '$1***$2')
    $t = [regex]::Replace($t, '[A-Za-z0-9_\-+/]{40,}={0,2}', '***KEY***')
    if ($MaskIp) {
        $t = [regex]::Replace($t, '\b\d{1,3}(\.\d{1,3}){3}\b', 'x.x.x.x')
        $t = [regex]::Replace($t, '\b([0-9a-fA-F]{1,4}:){3,}[0-9a-fA-F:]+\b', 'x:x::x')
    }
    return $t
}

# --------------------------------------------------------------------------
# Exact feature boundaries from the cloned Xray-core git history
# --------------------------------------------------------------------------

$Global:XrayFeatureTokens = @{
    'reality'     = 'realitySettings'
    'vision'      = 'xtls-rprx-vision'
    'legacy-xtls' = 'xtls-rprx-direct'
    'xhttp'       = 'xhttp'
    'splithttp'   = 'splithttp'
    'ss2022'      = '2022-blake3'
    'pq-reality'  = 'mldsa'
}

# Fallback prose if the repo isn't cloned. Prefer the git-derived boundary.
$Global:XrayFeatureNote = @{
    'reality'     = 'REALITY added ~v1.8.0; older clients cannot parse it.'
    'vision'      = 'flow xtls-rprx-vision requires ~>=v1.8.0.'
    'legacy-xtls' = 'xtls-rprx-direct/splice/origin removed ~v1.8.0; only run on older clients.'
    'xhttp'       = 'xhttp transport added ~v24.11 (renamed from splithttp).'
    'splithttp'   = 'splithttp added ~v1.8.16, later renamed xhttp.'
    'ss2022'      = 'Shadowsocks-2022 ciphers need a newer client (~v1.5.5+).'
    'pq-reality'  = 'Post-quantum REALITY (ML-DSA/ML-KEM) added ~v25.x.'
}

# For one feature token, find the first tag whose history introduced it, and
# whether it still exists at HEAD (distinguishes "added in X" from "removed").
function Find-FeatureIntroVersion {
    param([string]$Repo, [string]$Token)
    $coreRepo = Join-Path $Repo 'Xray-core'
    if (-not (Test-Path (Join-Path $coreRepo '.git'))) {
        if (Test-Path (Join-Path $Repo '.git')) { $coreRepo = $Repo } else { return $null }
    }
    $commits = & git -C $coreRepo log --reverse --format=%H -S $Token -- '*.go' 2>$null
    if (-not $commits) { return $null }
    $first = @($commits)[0]
    $tags = @(& git -C $coreRepo tag --contains $first 2>$null | Where-Object { $_ })
    $earliest = $null
    if ($tags.Count) { $earliest = ($tags | Sort-Object { ConvertTo-XrayVersion $_ })[0] }
    $present = [bool](& git -C $coreRepo grep -l $Token -- '*.go' 2>$null)
    return [pscustomobject]@{ Intro = $earliest; Commit = $first; PresentAtHead = $present }
}

function Get-FeatureBoundaries {
    param([string]$Repo, [string[]]$Features)
    $map = @{}
    foreach ($f in $Features) {
        if (-not $Global:XrayFeatureTokens.ContainsKey($f)) { continue }
        try { $r = Find-FeatureIntroVersion -Repo $Repo -Token $Global:XrayFeatureTokens[$f] } catch { $r = $null }
        if ($r) { $map[$f] = $r }
    }
    return $map
}

function Find-FeatureIntro {
    param([string]$Keyword, [string]$ChangelogDir)
    if (-not (Test-Path $ChangelogDir)) { return @() }
    $files = Get-ChildItem -Path $ChangelogDir -Filter *.md -ErrorAction SilentlyContinue
    if (-not $files) { return @() }
    $hits = Select-String -Path $files.FullName -Pattern $Keyword -SimpleMatch -ErrorAction SilentlyContinue
    if (-not $hits) { return @() }
    return @($hits | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Path) } | Sort-Object -Unique)
}

function Resolve-FailureReason {
    param(
        [bool]$StartedOk, [string]$LogText, [string[]]$Features,
        [string]$Version, [hashtable]$Boundaries, [string]$ChangelogDir
    )
    $firstErr = ($LogText -split "`n" |
        Where-Object { $_ -match '(?i)(fail|error|invalid|unknown|unable|cannot|panic|reject)' } |
        Select-Object -First 1)
    if ($firstErr) { $firstErr = $firstErr.Trim() }
    $clientV = ConvertTo-XrayVersion $Version

    if (-not $StartedOk) {
        $suggest = @()
        foreach ($feat in $Features) {
            $b = if ($Boundaries) { $Boundaries[$feat] } else { $null }
            if ($b -and $b.Intro) {
                $introV = ConvertTo-XrayVersion $b.Intro
                if ($clientV -lt $introV) {
                    $suggest += "$feat introduced in $($b.Intro) (git); client $Version is older -> upgrade to >= $($b.Intro)."
                } elseif (-not $b.PresentAtHead) {
                    $suggest += "$feat was later removed from Xray-core; this client may be past its removal -> use a matching-era client or migrate the config."
                }
            } elseif ($Global:XrayFeatureNote.ContainsKey($feat)) {
                $intro = Find-FeatureIntro -Keyword $feat -ChangelogDir $ChangelogDir
                $ev = if ($intro.Count) { " (changelog: $($intro -join ', '))" } else { '' }
                $suggest += ($Global:XrayFeatureNote[$feat] + $ev)
            }
        }
        $reason = if ($firstErr) { $firstErr } else { 'xray exited during startup (config not accepted by this version)' }
        $suggestion = if ($suggest.Count) { $suggest -join ' | ' } else { 'Compare config against changelogs/ and repo git tags to find the introducing version.' }
        return [pscustomobject]@{ Reason = $reason; Suggestion = $suggestion }
    }

    $reason = 'Started OK but no test URL opened (timeout/reset on all).'
    $suggestion = 'Config is valid for this version; failure is egress-side: server unreachable/blocked, expired or wrong credentials, or routing to a wrong outbound. Verify the server and transport; rerun this version at loglevel debug.'
    if ($firstErr) { $reason += " First log signal: $firstErr" }
    return [pscustomobject]@{ Reason = $reason; Suggestion = $suggestion }
}

# --------------------------------------------------------------------------
# Networking probes (latency + geo)
# --------------------------------------------------------------------------

function ConvertTo-Ms {
    param($Value)
    $d = 0.0
    if ([double]::TryParse("$Value", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) {
        return [int][math]::Round($d * 1000)
    }
    return 0
}

function Invoke-Probe {
    param([string]$Url, [string]$Proxy, [int]$TimeoutSec, [string]$Curl)
    $fmt = '%{http_code} %{time_connect} %{time_starttransfer} %{time_total}'
    $out = & $Curl -s -o NUL -w $fmt --max-time $TimeoutSec -x $Proxy $Url 2>$null
    $p = ("$out".Trim() -split '\s+')
    return [pscustomobject]@{
        Url = $Url; Code = if ($p.Count -ge 1) { $p[0] } else { '000' }
        ConnectMs = ConvertTo-Ms ($p[1]); TtfbMs = ConvertTo-Ms ($p[2]); TotalMs = ConvertTo-Ms ($p[3])
    }
}

function Get-ExitGeo {
    param([string]$Proxy, [int]$TimeoutSec, [string]$Curl)
    foreach ($u in @('https://ipinfo.io/json', 'http://ip-api.com/json')) {
        try {
            $raw = & $Curl -s --max-time $TimeoutSec -x $Proxy $u 2>$null
            if (-not $raw) { continue }
            $j = "$raw" | ConvertFrom-Json -ErrorAction Stop
            if ($u -like '*ipinfo*') {
                if (-not $j.ip) { continue }
                return [pscustomobject]@{ Ip = $j.ip; Country = $j.country; City = $j.city; Org = ($j.org -replace '^AS\d+\s*', '') }
            } else {
                if ($j.status -ne 'success') { continue }
                return [pscustomobject]@{ Ip = $j.query; Country = $j.countryCode; City = $j.city; Org = $j.isp }
            }
        } catch { continue }
    }
    return $null
}

function Get-ExitIp {
    param([string]$Proxy, [int]$TimeoutSec, [string]$Curl)
    foreach ($e in @('https://api.ipify.org', 'https://ifconfig.me/ip', 'https://ipinfo.io/ip')) {
        try {
            $ip = "$(& $Curl -s --max-time $TimeoutSec -x $Proxy $e 2>$null)".Trim()
            if ($ip -match '^\d{1,3}(\.\d{1,3}){3}$' -or ($ip -match ':' -and $ip.Length -lt 60)) { return $ip }
        } catch {}
    }
    return $null
}

# --------------------------------------------------------------------------
# Core: run ONE version against the config -> result object
# --------------------------------------------------------------------------

function Invoke-XrayTest {
    param(
        [Parameter(Mandatory)][string]$Version,
        [Parameter(Mandatory)][string]$Config,
        [Parameter(Mandatory)][string]$WorkDir,
        [int]$SocksPort = 10810,
        [string[]]$TestUrls = @('https://www.google.com/generate_204', 'https://www.cloudflare.com/cdn-cgi/trace', 'https://www.youtube.com/'),
        [int]$TimeoutSec = 12,
        [int]$StartupWaitSec = 12,
        [hashtable]$Boundaries
    )
    $plat = Get-Platform
    $clientDir = Join-Path $WorkDir "clients/$Version"
    $exe = Join-Path $clientDir $plat.Exe
    $resDir = Join-Path $WorkDir "results/$Version"
    $changelogDir = Join-Path $WorkDir 'changelogs'
    $repoDir = Join-Path $WorkDir 'repo'
    New-Item -ItemType Directory -Force -Path $resDir | Out-Null

    $result = [ordered]@{
        Version = $Version; Success = $false; ExitIp = $null; GeoText = $null; Geo = $null
        LatencyMs = $null; SocksPort = $SocksPort; Platform = "$($plat.OS)/$($plat.Arch)"
        Sites = @{}; Reason = $null; Suggestion = $null; Comment = $null
        LogPath = (Join-Path $resDir 'xray.err.log')
    }

    if (-not (Test-Path $exe)) {
        $result.Reason = "$($plat.Exe) not found for $Version (run bootstrap first)"; return [pscustomobject]$result
    }

    $rawCfg = Get-Content -Path $Config -Raw
    $features = Get-ConfigFeatures -ConfigText $rawCfg
    try { $cfg = ConvertFrom-Jsonc -Text $rawCfg }
    catch { $result.Reason = "Could not parse user config JSON: $($_.Exception.Message)"; return [pscustomobject]$result }

    $proxyScheme = 'socks5h'; $usePort = $SocksPort; $existing = $null
    if ($cfg.PSObject.Properties.Name -contains 'inbounds' -and $cfg.inbounds) {
        $existing = @($cfg.inbounds | Where-Object { $_.protocol -eq 'socks' }) | Select-Object -First 1
        if (-not $existing) {
            $httpIn = @($cfg.inbounds | Where-Object { $_.protocol -eq 'http' }) | Select-Object -First 1
            if ($httpIn) { $existing = $httpIn; $proxyScheme = 'http' }
        }
    }
    if ($existing) {
        $usePort = [int]$existing.port
    } else {
        $socksIn = [pscustomobject]@{ tag = 'socks-xray-test'; listen = '127.0.0.1'; port = $SocksPort; protocol = 'socks'; settings = [pscustomobject]@{ udp = $true } }
        if ($cfg.PSObject.Properties.Name -contains 'inbounds' -and $cfg.inbounds) { $cfg.inbounds = @($socksIn) + @($cfg.inbounds) }
        else { Set-Prop -Obj $cfg -Name 'inbounds' -Value @($socksIn) }
    }
    $result.SocksPort = $usePort
    $proxy = "${proxyScheme}://127.0.0.1:$usePort"

    Set-Prop -Obj $cfg -Name 'log' -Value ([pscustomobject]@{ loglevel = 'warning' })
    $runCfgPath = Join-Path $resDir 'run-config.json'
    $cfgJson = $cfg | ConvertTo-Json -Depth 100
    $cfgJson | Set-Content -Path $runCfgPath -Encoding UTF8
    # shareable redacted copy
    (Protect-Secrets $cfgJson) | Set-Content -Path (Join-Path $resDir 'run-config.public.json') -Encoding UTF8

    $stdout = Join-Path $resDir 'xray.out.log'
    $stderr = Join-Path $resDir 'xray.err.log'
    $proc = $null; $probes = @()
    try {
        # WorkingDirectory = clientDir so xray finds its own geoip/geosite (no env race in parallel).
        $proc = Start-Process -FilePath $exe -ArgumentList @('run', '-c', $runCfgPath) `
            -WorkingDirectory $clientDir -PassThru -NoNewWindow `
            -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $started = Wait-Port -Port $usePort -TimeoutSec $StartupWaitSec -Proc $proc

        if ($started) {
            foreach ($u in $TestUrls) {
                $pr = Invoke-Probe -Url $u -Proxy $proxy -TimeoutSec $TimeoutSec -Curl $plat.Curl
                $probes += $pr; $result.Sites[$u] = $pr.Code
            }
            $good = @($probes | Where-Object { $_.Code -match '^(2|3)\d\d$' })
            if ($good.Count -gt 0) {
                $lat = @($good | Where-Object { $_.TtfbMs -gt 0 } | Sort-Object TtfbMs | Select-Object -First 1)
                $result.LatencyMs = if ($lat) { $lat.TtfbMs } else { ($good | Sort-Object TotalMs | Select-Object -First 1).TotalMs }
                $geo = Get-ExitGeo -Proxy $proxy -TimeoutSec $TimeoutSec -Curl $plat.Curl
                if ($geo) {
                    $result.Geo = $geo; $result.ExitIp = $geo.Ip
                    $city = if ($geo.City) { ", $($geo.City)" } else { '' }
                    $org = if ($geo.Org) { " — $($geo.Org)" } else { '' }
                    $result.GeoText = "$($geo.Country)$city$org"
                } else {
                    $result.ExitIp = Get-ExitIp -Proxy $proxy -TimeoutSec $TimeoutSec -Curl $plat.Curl
                }
                $result.Success = $true
                $codes = ($good | ForEach-Object { "$([IO.Path]::GetFileName($_.Url.TrimEnd('/')))=$($_.Code)" }) -join ', '
                $result.Comment = "OK ($codes)"
            }
        }
    } finally {
        if ($proc -and -not $proc.HasExited) { try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {} }
    }

    if (-not $result.Success) {
        $logText = ''
        foreach ($f in @($stderr, $stdout)) { if (Test-Path $f) { $logText += "`n" + (Get-Content -Path $f -Raw -ErrorAction SilentlyContinue) } }
        $startedOk = ($result.Sites.Count -gt 0)
        $diag = Resolve-FailureReason -StartedOk $startedOk -LogText $logText -Features $features -Version $Version -Boundaries $Boundaries -ChangelogDir $changelogDir
        $result.Reason = Protect-Secrets $diag.Reason
        $result.Suggestion = $diag.Suggestion
    }

    ($result | ConvertTo-Json -Depth 6) | Set-Content -Path (Join-Path $resDir 'result.json') -Encoding UTF8
    return [pscustomobject]$result
}

function Wait-Port {
    param([int]$Port, [int]$TimeoutSec = 12, [System.Diagnostics.Process]$Proc)
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($Proc -and $Proc.HasExited) { return $false }
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $iar = $c.BeginConnect('127.0.0.1', $Port, $null, $null)
            if ($iar.AsyncWaitHandle.WaitOne(300)) { $c.EndConnect($iar); $c.Close(); return $true }
            $c.Close()
        } catch {}
        Start-Sleep -Milliseconds 250
    }
    return $false
}

function ConvertTo-Cell {
    param([string]$Text)
    if (-not $Text) { return '—' }
    return ($Text -replace '\r?\n', ' ' -replace '\|', '\|').Trim()
}

function Format-ResultTable {
    param([object[]]$Results, [switch]$MaskIp)
    $lines = @('| Xray version | Exit node IP / error | Geo | Latency | Comment |', '|---|---|---|---|---|')
    foreach ($r in $Results) {
        if ($r.Success) {
            $ip = if ($MaskIp) { Protect-Secrets $r.ExitIp -MaskIp } else { $r.ExitIp }
            $geo = ConvertTo-Cell (Protect-Secrets $r.GeoText -MaskIp:$MaskIp)
            $lat = if ($r.LatencyMs) { "$($r.LatencyMs) ms" } else { '—' }
            $comment = ConvertTo-Cell (Protect-Secrets $r.Comment -MaskIp:$MaskIp)
            $lines += "| $($r.Version) | $ip | $geo | $lat | $comment |"
        } else {
            $reason = ConvertTo-Cell (Protect-Secrets ('ERROR: ' + $r.Reason) -MaskIp:$MaskIp)
            $comment = ConvertTo-Cell (Protect-Secrets $r.Suggestion -MaskIp:$MaskIp)
            $lines += "| $($r.Version) | $reason | — | — | $comment |"
        }
    }
    return ($lines -join "`n")
}
