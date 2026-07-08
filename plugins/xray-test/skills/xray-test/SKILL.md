---
name: xray-test
description: >-
  Test one Xray (XTLS/Xray-core) client config across many Xray-core versions to
  find which versions can actually open sites through it, record the exit-node IP
  (with geo + tunnel latency) when it works, and diagnose — using the exact
  feature boundary from Xray-core git history — why it fails when it does not.
  Use when the user gives an Xray/VLESS/VMess/Trojan/Reality config and asks
  "which Xray versions does this work on", "why does my config not connect on
  version X", "compare Xray versions", or wants an exit-IP / compatibility matrix.
  Triggers: xray, xray-core, xtls, reality, vless, vmess, "выходная нода",
  "какая версия xray".
---

# xray-test

Goal: take **one user-provided Xray client config** and answer, per Xray-core
version: does it open sites, what is the exit-node IP (+ geo, latency), and — if
not — why, with a fix grounded in the exact version where the offending feature
entered Xray-core. Final table: `version | exit IP / error | geo | latency | comment`.

Cross-platform: the scripts are **pwsh 7+** and auto-detect OS/arch
(Windows / Linux / macOS, x64 / arm64). On Linux/macOS the user needs
PowerShell 7 installed (`pwsh`).

## Inputs you need from the user

1. **The Xray client config** (the JSON from v2rayN / Nekoray / etc.). Save it
   verbatim to `<workdir>/user-config.json`. Do **not** rewrite the
   proxy/outbound — the point is to test *their* config unchanged. The scripts
   only inject a local `socks` inbound if the config lacks one.
2. (Optional) which versions to test. If they name versions (e.g. `v26.6.0`,
   `v1.8.24`, `v1.7.5`), use them. Otherwise auto-pick a spread of 6 across the
   real release history (see `references/xray-versions.md`).

If the config isn't provided yet, ask for it before running step 2+.

## WorkDir

No hardcoded path. Resolution order everywhere: `-WorkDir` arg >
`$env:XRAY_TEST_HOME` > `$HOME/.xray-test`. Set `$env:XRAY_TEST_HOME` once to
pin a location (the scratchpad dir is fine).

## Procedure

Let `SKILL=<this skill dir>`.

### 1. Bootstrap (download clients + docs + changelog)

```powershell
pwsh "$SKILL/scripts/bootstrap.ps1" -Count 6
# or pin exact versions:
pwsh "$SKILL/scripts/bootstrap.ps1" -Versions v26.6.0,v25.3.6,v24.11.30,v1.8.24,v1.8.0,v1.7.5
```

This: queries the GitHub Releases API for `XTLS/Xray-core`, picks the versions,
downloads the **right asset for this OS/arch** into `clients/<tag>/`
(chmod +x on Unix), saves each release's notes to `changelogs/<tag>.md`
(Xray-core has no CHANGELOG.md — notes live on Releases), and **full-clones**
`XTLS/Xray-core` + `XTLS/Xray-docs-next` into `repo/` (needed for exact boundary
detection; skip with `-SkipClone` to fall back to changelog grep).
Set `$env:GITHUB_TOKEN` first if you hit API rate limits.

### 2. Test the config on every version (parallel)

```powershell
pwsh "$SKILL/scripts/run-all.ps1" -Config <workdir>/user-config.json
# knobs: -MaxParallel 6 (1 = sequential), -BasePort 10810, -MaskIp (shareable), -TimeoutSec 12
```

Per version it: ensures a local socks inbound, runs `xray run -c` with
`WorkingDirectory` set so it finds its own geoip/geosite, waits for the port,
then via the proxy probes a few URLs (`generate_204`, cloudflare trace, …),
measures **tunnel latency** (TTFB), and fetches the **exit IP + geo**
(ipinfo.io, ip-api fallback). Versions run **concurrently on distinct ports**
(`BasePort + index`). Artifacts land under `results/<tag>/`.

Single version while iterating:
```powershell
pwsh "$SKILL/scripts/test-config.ps1" -Version v1.8.24 -Config <workdir>/user-config.json
```

### 3. Diagnose the failures

For any failing version, the reason is already computed and **redacted**. Deepen it:
- Read `results/<tag>/xray.err.log`. A config the version can't parse makes xray
  **exit immediately** with a clear line — that's a schema/feature gap (shape A).
- If it started but every probe timed out, the config is valid for that version;
  egress failed (server / credentials / transport / routing) — shape B. Rerun
  that one version at `loglevel debug` to see dial errors.
- Boundaries are **auto-resolved from git**: `run-all` runs `git log -S <token>`
  in the clone to find the exact tag that introduced each feature in the config,
  so the suggestion says e.g. *"reality introduced in v1.8.0 (git); client v1.7.5
  is older → upgrade"*. Confirm/extend with `references/common-failures.md`.

### 4. Record exit IP + geo on success

`results/<tag>/result.json` holds `ExitIp`, `Geo` (country/city/org), `LatencyMs`.
Report the exit-node IP (the server traffic leaves from) plus geo/latency.

### 5. Final table

`run-all.ps1` writes and prints:
- `results/summary.md` — IPs visible (the deliverable)
- `results/summary.public.md` — IPs masked (fully shareable)
- `results/summary.csv`

```
| Xray version | Exit node IP / error                 | Geo                       | Latency | Comment                          |
|--------------|--------------------------------------|---------------------------|---------|----------------------------------|
| v26.6.0      | 203.0.113.7                          | NL, Amsterdam — Cloudflare| 142 ms  | OK (generate_204=204)            |
| v1.8.24      | 203.0.113.7                          | NL, Amsterdam — Cloudflare| 151 ms  | OK                               |
| v1.7.5       | ERROR: unknown flow xtls-rprx-vision | —                         | —       | vision introduced in v1.8.0 (git); upgrade |
```

Present this table plus a one-line grounded reason + fix per failing version.

## Sanitization / guardrails

- All summaries and printed reasons run through `Protect-Secrets` (masks UUIDs,
  REALITY keys, `password`/`id`/`shortId`/… values). `summary.public.md` and
  `results/<tag>/run-config.public.json` also mask IPs — those are safe to share.
  The live `run-config.json` keeps real creds; keep the WorkDir private.
- Never paste the user's creds into chat or any external service.
- Only test configs the user owns/controls. This is a compatibility/diagnostic
  tool, not for evading anyone's controls.
- `references/common-failures.md` = diagnosis playbook.
  `references/xray-versions.md` = versioning + how to pick 6.
