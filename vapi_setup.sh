#!/usr/bin/env bash
# =============================================================================
# vAPI Network x CoConnect — setup script for Bos's VPS
# Built from REA analysis of: api.vapinetwork.ai web bundle (169 chunks) and
# the npm package vapi-network@0.17.0 (dist/cli.js), 1 Dec 2026.
#
# What it does (all FREE steps only):
#   1. Installs/updates the vapi CLI and creates the local vault wallet.
#   2. Pauses for the ONE human step that cannot be scripted: creating the
#      owner account in a browser (Cloudflare Turnstile guards email sign-in;
#      account setup + sponsored vAPI ID mint happen there), then connecting
#      CoConnect on https://api.vapinetwork.ai/partners/coconnect?cc_id=...
#   3. Links this machine as an agent (OAuth device flow: the CLI signs a
#      SIWE message with the LOCAL wallet, you approve in the browser).
#   4. Installs the vAPI MCP server into Claude Code / Codex when present.
#   5. Runs a free proof search (no payment).
#   6. Creates the "researcher" agent, links it, and ATTEMPTS a first run.
#      A real run needs Router credit: owner Compute (staking) or a $1 Router
#      balance bought with USDC. The script NEVER buys/funds/stakes anything.
#      If the run hits the no-compute wall it stops and reports it verbatim.
#   7. Optionally verifies the 3 CoConnect partner tasks if a Hub cookie jar
#      is provided via HUB_JAR=/path/to/jar.txt.
#
# Hard rules baked in: no deposits, no approvals, no transfers, no paid calls.
# The vault password is read interactively and never written to disk.
# Re-running is safe: finished steps are detected and skipped.
# =============================================================================
set -u
cd "$(dirname "$0")"
LOG="$PWD/vapi_setup.log"
STATUS="$PWD/vapi_status.json"
exec > >(tee -a "$LOG") 2>&1

# Route Node's DNS through public resolvers (see dns-fix.cjs). The vapi CLI
# aborts an in-flight agent link on any transient DNS failure; the VPS's
# local resolver has proven flaky for api.vapinetwork.ai.
if [ -f "$PWD/dns-fix.cjs" ]; then
  export NODE_OPTIONS="--require $PWD/dns-fix.cjs ${NODE_OPTIONS:-}"
fi

wait_for_dns() {
  # Wait until api.vapinetwork.ai resolves 3 times in a row (max ~90s),
  # so the login polling window does not start during a resolver hiccup.
  local ok=0 tries=0
  while [ "$ok" -lt 3 ] && [ "$tries" -lt 30 ]; do
    if node -e "require('dns').lookup('api.vapinetwork.ai',e=>process.exit(e?1:0))" 2>/dev/null; then
      ok=$((ok+1))
    else
      ok=0
    fi
    tries=$((tries+1))
    [ "$ok" -lt 3 ] && sleep 3
  done
  [ "$ok" -ge 3 ]
}

say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }
die()  { printf '\n!! %s\n' "$*" >&2; exit 1; }

install_node22() {
  # Official Node.js tarball into /usr/local (works on Debian/Ubuntu, root or sudo).
  local arch ver tar url tmp
  case "$(uname -m)" in
    x86_64)        arch=x64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo "!! unsupported CPU arch: $(uname -m)" >&2; return 1 ;;
  esac
  ver="$(curl -fsSL https://nodejs.org/dist/index.json | grep -o '"version":"v22\.[0-9.]*"' | head -1 | cut -d'"' -f4)"
  [ -n "$ver" ] || { echo "!! could not resolve latest Node 22 version" >&2; return 1; }
  tar="node-${ver}-linux-${arch}.tar.xz"
  url="https://nodejs.org/dist/${ver}/${tar}"
  tmp="$(mktemp -d)"
  echo "   installing Node ${ver} (${arch}) from nodejs.org ..."
  curl -fsSL "$url" -o "$tmp/$tar" || { rm -rf "$tmp"; return 1; }
  if [ "$(id -u)" -eq 0 ]; then
    tar -xJf "$tmp/$tar" -C /usr/local --strip-components=1 || { rm -rf "$tmp"; return 1; }
  elif command -v sudo >/dev/null; then
    sudo tar -xJf "$tmp/$tar" -C /usr/local --strip-components=1 || { rm -rf "$tmp"; return 1; }
  else
    echo "!! need root or sudo to install Node into /usr/local" >&2; rm -rf "$tmp"; return 1
  fi
  rm -rf "$tmp"
  hash -r
}

NODE_MAJOR=0
command -v node >/dev/null && NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
if [ "$NODE_MAJOR" -lt 22 ]; then
  say "Node.js >= 22 required (found: $(command -v node >/dev/null && node -v || echo none)) — installing"
  install_node22 || die "automatic Node 22 install failed; install Node 22+ manually: https://nodejs.org"
  NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
  [ "$NODE_MAJOR" -ge 22 ] || die "Node still < 22 after install ($(node -v)) — check PATH order: which node = $(command -v node)"
  info "node now: $(node -v) at $(command -v node)"
fi

# Headless Linux usually has no OS keyring: the vapi vault then uses an
# encrypted secrets file and needs VAPI_VAULT_PASSWORD in the environment.
VAPI_VAULT_PASSWORD="${VAPI_VAULT_PASSWORD:-}"
if [ "${#VAPI_VAULT_PASSWORD}" -lt 12 ]; then
  say "Vault password"
  info "On a headless VPS the vapi vault is password-encrypted."
  info "Use the SAME password every run. It is never saved by this script."
  info "The vapi CLI requires at least 12 characters."
  while [ "${#VAPI_VAULT_PASSWORD}" -lt 12 ]; do
    read -r -s -p "   VAPI_VAULT_PASSWORD (min 12 chars): " VAPI_VAULT_PASSWORD; echo
    [ "${#VAPI_VAULT_PASSWORD}" -ge 12 ] || info "!! too short — minimum 12 characters, try again"
  done
  export VAPI_VAULT_PASSWORD
fi

say "1/7  vapi CLI"
if command -v vapi >/dev/null; then
  info "found: $(vapi version 2>/dev/null || echo unknown)"
fi
npm i -g vapi-network@latest >/dev/null 2>&1 || die "npm install of vapi-network failed"
info "installed: $(npm view vapi-network version 2>/dev/null) (global)"

say "2/7  Local vault wallet (vapi init)"
if vapi whoami --json 2>/dev/null | grep -q '"address"'; then
  info "vault already exists, skipping init"
else
  vapi init --no-link || die "vapi init failed (see log above)"
fi
vapi whoami --json 2>/dev/null | tee "$PWD/whoami_before_link.json" >/dev/null || true
info "whoami snapshot: $PWD/whoami_before_link.json"

say "3/7  HUMAN STEP — owner account + CoConnect link (browser, once)"
cat <<'EOF'
   Do this in your browser now (script is paused):
   a) Open https://api.vapinetwork.ai and Sign in with EMAIL
      mr.didinska1@gmail.com (6-digit code). Wallet sign-up with the garap
      wallet will NOT work for the ID: that wallet has 0 sent transactions
      on every mainnet, so it fails vAPI's "used wallet" verification.
      Email sign-up passes verification by itself. Turnstile there is a
      human check — the script does not touch it.
   b) Finish setup: pick a picture, set a safety word (cannot be changed),
      username: didinska, then "Create your vAPI ID" (sponsored, free).
      Wait until the account shows Ready / Continue.
   c) Connect CoConnect: in the Hub (hub.coconnect.co) open the vAPI
      campaign and follow the Sign-up task's personal link, which lands on
      https://api.vapinetwork.ai/partners/coconnect?cc_id=ck_...
      Click "Connect my CoConnect account". (If you already have the full
      URL, just open it directly.) This link is what makes CoConnect
      events (account_created / agent_connected / agent_run) count.
EOF
read -r -p "   Press ENTER when the account is Ready AND CoConnect shows connected... " _

say "4/7  Link this machine as an agent (vapi login)"
# Preflight: the CLI does its own DNS resolution; check the API is reachable
# at all before blaming the link flow (seen in the wild: VPS resolver hiccup
# or IPv6-first Node DNS on a VPS without an IPv6 route).
if ! curl -fsS --max-time 15 https://api.vapinetwork.ai/api/earn -o /dev/null 2>/dev/null; then
  info "WARNING: curl cannot reach https://api.vapinetwork.ai from this VPS."
  info "Diagnostics: getent hosts api.vapinetwork.ai ; curl -v https://api.vapinetwork.ai"
  info "Continuing anyway — the login retries below may still succeed."
fi
if vapi whoami --json 2>/dev/null | grep -q '"linked": *true'; then
  info "already linked, skipping"
else
  info "A browser URL + code will appear. Approve it from your READY owner"
  info "account and set the daily Router allowance (default \$1 limit — a"
  info "limit, not a payment). The code is valid for 20 minutes."
  LOGIN_OK=0
  for attempt in 1 2 3; do
    if [ "$attempt" -gt 1 ]; then
      info "retry $attempt/3 in 5s (approve only the NEWEST code shown)..."
      sleep 5
    fi
    info "waiting for stable DNS before starting the link window..."
    wait_for_dns || info "DNS still unstable — trying anyway"
    if vapi login; then LOGIN_OK=1; break; fi
  done
  [ "$LOGIN_OK" -eq 1 ] || die "vapi login did not complete after 3 attempts; re-run the script to retry"
fi
vapi whoami --json | tee "$PWD/whoami_after_link.json"
grep -q '"linked": *true' "$PWD/whoami_after_link.json" || die "whoami does not show linked:true — link not approved yet; re-run script"

say "5/7  MCP install"
if command -v claude >/dev/null; then vapi mcp install claude-code || true; else info "claude CLI not on this VPS, skipping claude-code target"; fi
if command -v codex  >/dev/null; then vapi mcp install codex       || true; else info "codex CLI not on this VPS, skipping codex target"; fi
cat > "$PWD/vapi-mcp-config.json" <<'JSON'
{ "mcpServers": { "vapi": { "command": "npx", "args": ["-y", "vapi-network@latest", "mcp"] } } }
JSON
info "generic MCP config written: $PWD/vapi-mcp-config.json (for Cursor etc.)"

say "6/7  Free proof + first agent"
vapi search "weather forecast" --limit 5 --json > "$PWD/free_search.json" 2>/dev/null \
  && info "free search OK -> free_search.json" || info "free search failed (non-fatal)"

cat > researcher.md <<'EOF'
Find current, verifiable data. Prefer primary sources, cite every factual claim, and explain when the available evidence is incomplete.
EOF
if vapi agent list 2>/dev/null | grep -q researcher; then
  info "agent 'researcher' already exists, skipping create"
else
  vapi agent create researcher \
    --model venice/deepseek-v4-flash \
    --instructions researcher.md \
    --call-budget 2 --router-budget 2 || die "agent create failed"
fi
if vapi whoami --account researcher --json 2>/dev/null | grep -q '"linked": *true'; then
  info "researcher already linked"
else
  info "Approve the researcher link in your browser (new code, 20 min):"
  wait_for_dns || info "DNS still unstable — trying anyway"
  vapi login --account researcher || die "researcher login did not complete; re-run script"
fi

say "7/7  Attempt first agent run (NO funding — stops at the pay wall)"
RUN_OUT="$PWD/agent_run_output.txt"
timeout 300 vapi agent run researcher "Summarise today's Base DEX volume with sources" 2>&1 | tee "$RUN_OUT"
RUN_RC=${PIPESTATUS[0]}
AGENT_RUN="attempted_rc_${RUN_RC}"
if grep -qi 'no Compute today and no Router balance' "$RUN_OUT"; then
  AGENT_RUN="blocked_no_compute"
  info "RESULT: agent run is BLOCKED by the pay wall — the owner account has"
  info "no Compute (needs staking vAPI) and no Router balance (needs a \$1"
  info "USDC top-up from the agent wallet, which itself needs USDC funding)."
  info "Per Bos's rule (nothing paid, ever) the script stops here. The 300-pt"
  info "agent_run event can only fire after a real, funded run."
fi

# Optional CoConnect verification (needs a Hub cookie jar from a logged-in
# Hub session; login is wallet-sign based and is NOT done by this script).
HUB_DONE="skipped_no_jar"
if [ -n "${HUB_JAR:-}" ] && [ -f "${HUB_JAR}" ]; then
  say "CoConnect partner verify (HUB_JAR provided)"
  for tid in t_ey0v0itbad t_wlt8cyw04k t_7ctlaxxl0v; do
    printf '   %s -> ' "$tid"
    curl -sS -A "Mozilla/5.0" -b "$HUB_JAR" -c "$HUB_JAR" \
      -H "Origin: https://hub.coconnect.co" -H "Referer: https://hub.coconnect.co/" \
      -H "content-type: application/json" \
      --data "{\"taskId\":\"$tid\"}" \
      https://hub.coconnect.co/api/partner/verify | head -c 300; echo
  done
  curl -sS -A "Mozilla/5.0" -b "$HUB_JAR" -X POST \
    -H "Origin: https://hub.coconnect.co" -H "Referer: https://hub.coconnect.co/" \
    https://hub.coconnect.co/api/verify/poll >/dev/null 2>&1 || true
  HUB_DONE="verify_called_poll_done"
fi

cat > "$STATUS" <<EOF
{ "linked": true, "mcp_config": "vapi-mcp-config.json",
  "agent": "researcher", "agent_run": "$AGENT_RUN",
  "hub_verify": "$HUB_DONE", "log": "vapi_setup.log" }
EOF
say "DONE"
info "status: $STATUS"
info "Events that should now exist on vAPI's side: account_created (signup),"
info "agent_connected (this machine + researcher linked). agent_run only if"
info "the run above actually completed. Tell Potato to run the Hub verify"
info "(or re-run this script with HUB_JAR=... ) to claim the points."
