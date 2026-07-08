# Xray-core: common per-version failures & fixes (diagnosis playbook)

Two failure shapes, told apart by whether `xray.exe` **stayed up**:

| Shape | Signal | Meaning |
|---|---|---|
| **A. Won't start** | process exits immediately; `xray.err.log` has one `infra/conf: ...` / `unknown ... ` / `invalid ...` line; local port never opens | This version can't *parse* the config — a feature/field it doesn't know. Version-compat problem. |
| **B. Starts, no egress** | port opens, but every test URL times out / resets; no exit IP | Config is valid for this version. Failure is server-side, credentials, blocked transport, or routing. |

**Boundaries are auto-resolved from git, not memory.** `run-all.ps1` calls
`git log -S <token> -- '*.go'` in the cloned `repo/Xray-core` to find the exact
commit that introduced each feature present in the config, then maps it to the
earliest tag containing that commit (`git tag --contains`). So the tool reports
the *real* introducing version (e.g. `reality -> v1.8.0 (git)`), and compares it
against each client tag with CalVer-aware version sorting. The versions below are
only fallback hints for when the repo wasn't cloned (`-SkipClone`); then it falls
back to `Select-String -Path <WorkDir>/changelogs/*.md -Pattern reality`.

## Feature → boundary → fix

- **REALITY** (`"security":"reality"`, `realitySettings`) — added **v1.8.0**.
  Older clients: shape A. *Fix:* upgrade client to ≥ v1.8.0; there's no REALITY
  backport. If you must use an old client, the server needs a plain-TLS inbound.

- **XTLS Vision** (`"flow":"xtls-rprx-vision"`) — needs **≥ v1.8.0**. Older
  clients reject the flow (shape A). *Fix:* upgrade, or drop `flow` / use a flow
  the old client supports.

- **Legacy XTLS flows** (`xtls-rprx-direct` / `-splice` / `-origin`) — **removed
  in v1.8.0**. On *modern* clients these fail (shape A). *Fix:* change the config
  to `xtls-rprx-vision` (or no flow). This is the mirror image of Vision: legacy
  flows work *only* on old clients, Vision *only* on new ones.

- **xhttp transport** (`"network":"xhttp"`) — added **~v24.11** (the CalVer
  rename of `splithttp`). Older clients: shape A. *Fix:* upgrade; or on an older
  client that has `splithttp`, rename `network` to `splithttp`.

- **splithttp transport** (`"network":"splithttp"`) — added **~v1.8.16**, later
  renamed **xhttp**. On very new clients `splithttp` may be gone. *Fix:* rename
  to `xhttp` for new clients; upgrade past v1.8.16 for old ones.

- **Shadowsocks-2022** ciphers (`2022-blake3-aes-128-gcm`, etc.) — need a newer
  client (**~v1.5.5+**). Older: shape A on the cipher name.

- **Post-quantum REALITY** (ML-DSA / ML-KEM, `mldsa65`, seedable keys) — 2025
  additions (**v25.x**). Older clients: shape A parsing the new fields.

- **DNS / routing objects** referencing `geosite:` / `geoip:` — need the
  `geosite.dat` / `geoip.dat` next to the binary. The skill points
  `XRAY_LOCATION_ASSET` at each version's bundled dats, so a *"failed to load
  geosite"* error usually means the download was incomplete — re-run bootstrap.

## Shape-B checklist (started but no traffic)

1. Wrong/expired credentials — UUID, password, or short-id/pbk for REALITY.
2. Server down / IP or SNI blocked from this network.
3. Transport mismatch — server expects `ws`/`grpc`/`xhttp` path/host the config
   doesn't match; TLS SNI/ALPN mismatch.
4. Routing rule sends the test traffic to a `direct`/`block` outbound instead of
   the proxy — check the effective `results\<tag>\run-config.json`.
5. UDP-only or 443-only server while the test used TCP/other — inspect logs at
   `loglevel: "debug"` (rerun that one version with debug to see dial errors).

## Reporting

For each failing version give: **shape (A/B)**, the **exact log line**, the
**feature/boundary** it maps to *with the changelog evidence you grepped*, and
the **concrete fix** (target version or config edit). For each passing version
give the **exit-node IP** (the server the traffic leaves from).
