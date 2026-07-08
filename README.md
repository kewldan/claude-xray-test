# claude-xray-test

A [Claude Code](https://claude.com/claude-code) plugin that adds the **`xray-test`**
skill: give it one [Xray](https://github.com/XTLS/Xray-core) (XTLS/Xray-core)
client config and it tells you, per Xray-core version, whether the config opens
sites, the **exit-node IP + geo + tunnel latency** when it works, and a
**git-grounded reason + fix** when it doesn't.

Final deliverable is a table:

| Xray version | Exit node IP / error | Geo | Latency | Comment |
|---|---|---|---|---|
| v26.6.0 | 203.0.113.7 | NL, Amsterdam — Cloudflare | 142 ms | OK (generate_204=204) |
| v1.8.24 | 203.0.113.7 | NL, Amsterdam — Cloudflare | 151 ms | OK |
| v1.7.5 | ERROR: unknown flow xtls-rprx-vision | — | — | vision introduced in v1.8.0 (git); upgrade |

## What it does

1. **Bootstrap** — downloads ~6 Xray-core client builds for your OS/arch, saves
   each release's changelog, and full-clones `Xray-core` + `Xray-docs-next`.
2. **Test** — runs your config on every version **in parallel** (each on its own
   local socks port), probes real sites through the tunnel, measures latency, and
   fetches the exit IP + geo.
3. **Diagnose** — for failures, distinguishes "config won't parse on this version"
   (feature/schema gap) from "starts but no egress" (server/creds/transport), and
   pins the **exact** version a feature was introduced by grepping Xray-core git
   history (`git log -S`), not from memory.
4. **Report** — writes `summary.md`, a masked shareable `summary.public.md`, and
   `summary.csv`.

## Requirements

- [Claude Code](https://claude.com/claude-code)
- **PowerShell 7+** (`pwsh`) — Windows has it or install from Microsoft; on
  Linux/macOS install `pwsh`.
- `git` and `curl` on `PATH` (Windows 10+ ships `curl.exe`).

## Install (as a Claude Code plugin)

```
/plugin marketplace add kewldan/claude-xray-test
/plugin install xray-test@kewldan-xray-tools
```

Or install the skill directly without the marketplace — copy
`plugins/xray-test/skills/xray-test/` into `~/.claude/skills/xray-test/`
(personal) or `<project>/.claude/skills/xray-test/` (per-project).

## Usage

In Claude Code, paste your Xray client config and ask e.g.
*"which Xray versions does this config work on?"* — the skill triggers and drives
the scripts. Or run them directly:

```powershell
pwsh scripts/bootstrap.ps1 -Count 6
# save your config to  $HOME/.xray-test/user-config.json
pwsh scripts/run-all.ps1 -Config $HOME/.xray-test/user-config.json -MaxParallel 6
```

Working dir resolves as `-WorkDir` arg > `$env:XRAY_TEST_HOME` > `$HOME/.xray-test`.
Set `$env:GITHUB_TOKEN` if you hit GitHub API rate limits.

## Privacy

Configs contain secrets (UUIDs, REALITY keys, passwords). The scripts redact
those from every summary; `summary.public.md` and `run-config.public.json` also
mask IPs and are safe to share. The live `run-config.json` under the working dir
keeps real credentials — keep the working dir private. `.gitignore` already
excludes all runtime output.

## Scope

For testing configs **you own or are authorized to test**. It's a compatibility
and diagnostics tool, not a means to evade anyone's controls.

## License

MIT — see [LICENSE](LICENSE).
