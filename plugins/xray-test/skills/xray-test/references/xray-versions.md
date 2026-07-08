# Xray-core versioning & picking 6 to test

Repo: `XTLS/Xray-core`. Docs: `XTLS/Xray-docs-next` (rendered at xtls.github.io).
There is **no CHANGELOG.md** — release notes live on the GitHub Releases page,
which the bootstrap saves to `changelogs/<tag>.md`.

## Version scheme (why the user's "26.6 / 2.3.27 / 2.2" needs mapping)

- Early/most of history: **semver-ish** `v1.x.y` (… `v1.7.5`, `v1.8.0`,
  `v1.8.24` …).
- Around **Sep 2024** it switched to **CalVer** `vYY.M.D` (… `v24.9.30`,
  `v24.11.30`, `v25.x`, and by mid-2026 `v26.x`).

So a "26.6" almost certainly means a CalVer `v26.6.*` tag. Loose numbers like
"2.3.27" or "2.2" don't map to real tags — **don't guess a tag**. Resolve real
tags from the API (`Get-XrayReleases`) and either pick the closest real ones or
ask the user which exact releases they mean.

## How the skill picks 6

`Select-VersionSpread` takes the stable releases (newest-first) and picks 6
**evenly spaced across history**, always including the newest and the oldest
available. That deliberately straddles the big feature boundaries — pre/post
REALITY (v1.8.0), pre/post CalVer — so the compatibility differences actually
show up instead of testing six near-identical recent builds.

Override any time:
```powershell
.\bootstrap.ps1 -Versions v26.6.0,v25.3.6,v24.11.30,v1.8.24,v1.8.4,v1.7.5
```

A good manual spread for compatibility testing:
- newest CalVer (current behavior),
- one mid CalVer,
- the CalVer switch (~v24.9/24.11),
- a late semver (v1.8.x, has REALITY + Vision),
- **v1.8.0** exactly (REALITY/Vision boundary),
- a pre-REALITY build (v1.7.5) to prove the boundary.

## Confirming boundaries from what you downloaded

Automatic (what `run-all.ps1` does): `Get-FeatureBoundaries` runs
`git -C <WorkDir>/repo/Xray-core log -S <token> -- '*.go'` to find the first
commit introducing a feature, then `git tag --contains <commit>` sorted with
CalVer-aware `ConvertTo-XrayVersion` to get the earliest tag. It also reports
`PresentAtHead` (false ⇒ the feature was later *removed*, e.g. legacy XTLS flows).

Manual cross-checks:
- Which releases mention a feature:
  `Select-String -Path <WorkDir>/changelogs/*.md -Pattern reality -SimpleMatch`
- Full tag list / history: `git -C <WorkDir>/repo/Xray-core tag`
- Docs for a field: search `<WorkDir>/repo/Xray-docs-next`.
