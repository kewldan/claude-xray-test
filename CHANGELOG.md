# Changelog

## 0.1.0 — 2026-07-08

Initial release of the `xray-test` skill.

- Bootstrap: download 6 Xray-core clients for the current OS/arch, save each
  release's changelog, full-clone `Xray-core` + `Xray-docs-next`.
- Test one user config across all versions **in parallel** (distinct ports).
- On success: exit-node IP + geo (country/city/org) + tunnel latency (TTFB).
- On failure: reason from the xray log + fix grounded in the **exact** feature
  boundary resolved from Xray-core git history (`git log -S`).
- Cross-platform: pwsh 7+ on Windows / Linux / macOS (x64 / arm64).
- Secret redaction on all summaries; masked, shareable outputs.
- Configurable working dir: `-WorkDir` > `$env:XRAY_TEST_HOME` > `$HOME/.xray-test`.
