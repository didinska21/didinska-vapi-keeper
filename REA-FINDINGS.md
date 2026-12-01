# vAPI Network — REA Analysis (1 Dec 2026)

Targets analysed with REA (`analyze-javascript-application`, rea-agents latest):
- npm package `vapi-network@0.17.0` (`dist/cli.js` 4.0 MB + `dist/index.js`) — REA run finished exit 0, Evidence `ev_3a29d2c759a43e7192907e817e238eaa6867c9400f7ba0cb1977f6b7e87773d5` (summary delivery; full bundle in local REA cache).
- Web app `api.vapinetwork.ai` — 143 JS chunks, 3.1 MB, downloaded live 1 Dec 21:11–21:19 WIB (an earlier draft of this report said 169 chunks / 30 MB — wrong, corrected after the download completed). REA run over the tree in progress at delivery time; all findings below were additionally extracted directly from the bundles (endpoint inventory + string/flow reads), so they do not depend on the REA web run alone. Full-bundle re-scan after download completion: 38 `/api/` paths (auth variants incl. `/api/auth/google/start`, `/api/auth/siwe`, `/api/auth/embedded/bind`, and `/api/protection/challenge` — the Turnstile protection endpoint); no change to any conclusion.
- Marketing site `vapinetwork.ai` is a static Astro site — no app logic, skipped.

## How CoConnect verification actually works (the key finding)

- vAPI has a built-in partner page: `https://api.vapinetwork.ai/partners/coconnect?cc_id=ck_...` (client chunk `coconnect-DoQwslzR.js`, route `loyalty/client/pages/coconnect`).
- Page states: `sign-in` → `not-ready` (account setup unfinished: "Finish setting up your vAPI account, then come back to this link") → `connect` ("Connect CoConnect account <maskedId>?") → `connected` (masked ID stored). POST intents: `connect` (with `cc_id`), `disconnect`.
- A server cron route `api/cron/coconnect-events` pushes completion events to CoConnect. Hub side confirms with `POST /api/partner/verify {taskId}` (found in Hub JS `js3/1q4x3ytfxhk27.js`).
- Partner actions in Hub catalogue for campaign `c_e1vh3u8eag`: `account_created` (t_ey0v0itbad, 100), `agent_connected` (t_wlt8cyw04k, 100), `agent_run` (t_7ctlaxxl0v, 300), `verified_paid_call` (t_4legqx223v, 500 — PAID, skipped by rule).
- Consequence: identity matching is via the cc_id link, NOT via wallet address. Signup method does not need to be the garap wallet.
- "Connecting a different CoConnect ID will not resend old one-off completions" — connect CoConnect BEFORE doing the agent steps so events fire after connection.

## Signup / account (web bundle + docs)

- Endpoints: `POST /api/auth/sign-in-email/send-code`, `POST /api/auth/sign-in-email/verify`, SIWE nonce loader `api/auth/siwe-nonce`, `GET/POST /api/account`, `GET /api/id/me`, `POST /api/id/mint`, `GET /api/id/access`.
- Email sign-in UI embeds Cloudflare Turnstile (`data-protection-turnstile-slot`, `turnstileSiteKey` from server config) — scripted signup would need a Turnstile token; per Bos's rule this is a human step, never faked.
- Setup order: picture → safety word (4–32 chars, immutable) → username → Create vAPI ID (sponsored mint on Base).
- ID verification signals (any one): Google signup, real email passing domain checks, $1 Router top-up (paid), used wallet (≥1 SENT tx on Base/ETH/BSC/OP/Arb), existing ID.
- CHECKED on-chain 1 Dec 21:1x WIB: garap wallet 0x1946372dE456325427b627Ec4626Ff24a203273E nonce = 0 on Base, Ethereum, BSC, Optimism, Arbitrum → "used wallet" signal FAILS. Email mr.didinska1@gmail.com (also the Hub profile email, verified there) passes by itself. → Sign up with EMAIL, not wallet.

## Agent link (CLI, from cli.js source strings)

- `startDeviceLink`: GET `/api/auth/siwe-nonce?purpose=link` → SIWE message (domain api host, chainId 8453, statement "Link this wallet to a vAPI account as an agent.") signed by the LOCAL vault wallet → POST `/oauth/device_authorization` → `{device_code, user_code, verification_uri_complete, expires_in, interval, auto_approved}` → poll POST `/oauth/token` handling `authorization_pending` / `slow_down` (+5s) / `access_denied` / `expired_token`.
- Default scopes: `mcp:call`, `router.use` (allowed also `call.publish`, `tasks:read`, `tasks:write`). Code valid 20 min. Owner must have a READY account (setup + confirmed ID) to approve.
- This is fully scriptable on the VPS; only the approval click is human.

## MCP install (CLI)

- `npm i -g vapi-network@latest` then `vapi mcp install claude-code|claude-desktop|cursor|codex`; generic stdio config: `npx -y vapi-network@latest mcp`.
- Headless Linux: no OS keyring → vault uses encrypted `secrets.json`; `VAPI_VAULT_PASSWORD` must be set in the MCP server env / shell env.

## Agent run — the pay wall (CLI, verbatim from code)

- `runAgent` executes locally and calls the Router (router.vapinetwork.ai) with the agent's Router key.
- Code constant: `ROUTER_NO_COMPUTE_MESSAGE = "The owner account has no Compute today and no Router balance is left. Compute comes from vAPI staked on the owner account (vapi stake open). Without stake, buy Router balance with vapi router buy 1."`
- Quickstart's own order confirms: fund agent wallet with USDC on Base → `vapi router buy 1` → run.
- CONCLUSION: there is NO free path to a completed agent run in client 0.17.0. agent_run (300 pts) requires ~$1 of real money (plus USDC funding of the agent wallet). Under Bos's no-spend rule: attempt the run, capture the wall, STOP.
- Free things that DO work without any balance: `vapi search` (Call discovery), `docs.search`/`docs.read`, public Tasks board reads, whoami/status.

## Deliverable

- `scripts/vapi_setup.sh` — idempotent VPS script implementing everything above: install, init, human gate (signup + CoConnect connect), device link, MCP install, free search proof, agent create + link, run attempt with pay-wall detection, optional Hub verify when `HUB_JAR` is provided. It contains no buy/fund/stake/paid-call commands at all.
