#!/usr/bin/env bash
# kimi-shax-client installer: installs the official Kimi Code CLI (if missing) and adds a `shax` model
# that talks to Shax's Ark inference gateway over Tailscale. Linux / macOS / WSL.
# No personal data lives in this repo: URL and key come from you (flags, env, or prompt).
set -euo pipefail
umask 077
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

URL="${SHAX_URL:-}"; KEY="${SHAX_KEY:-}"; ALIAS="shax"; MODEL_ID="local"
CTX="${SHAX_CONTEXT:-1048576}"; OUT="${SHAX_MAX_OUTPUT:-32768}"; MAKE_DEFAULT=0; DO_INSTALL=1; VERIFY=1; TOOLS=1; [ -z "${SHAX_NO_TOOLS:-}" ] || TOOLS=0
HOME_DIR="${KIMI_CODE_HOME:-$HOME/.kimi-code}"

usage() { cat <<U
Usage: install.sh --url https://<host>.ts.net --key <your-key> [options]
  --url URL        gateway base URL (no /v1), from Shax
  --key KEY        your personal API key (prefer env SHAX_KEY or the hidden prompt: a --key value is visible in process lists and shell history)
  --alias NAME     model name shown in /model        (default: shax)
  --default        make it the default model         (default only if you have no config yet)
  --context N      context window to advertise       (default: 1048576, the server's full context)
  --no-install     do not install Kimi Code (it must already be present)
  --no-tools       do not add the browser and OSINT tools
  --no-verify      skip the connectivity check
  --home DIR       Kimi config dir                   (default: \$KIMI_CODE_HOME or ~/.kimi-code)
U
}
while [ $# -gt 0 ]; do case "$1" in
  --url) URL="$2"; shift 2;; --key) KEY="$2"; shift 2;; --alias) ALIAS="$2"; shift 2;; --default) MAKE_DEFAULT=1; shift;;
  --context) CTX="$2"; shift 2;; --no-install) DO_INSTALL=0; shift;; --no-verify) VERIFY=0; shift;; --no-tools) TOOLS=0; shift;; --home) HOME_DIR="$2"; shift 2;;
  -h|--help) usage; exit 0;; *) echo "unknown option: $1" >&2; usage; exit 2;; esac; done

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
case "$ALIAS" in *[!A-Za-z0-9_-]*|"") die "--alias may contain only letters, digits, _ and -";; esac
case "$CTX" in *[!0-9]*|"") die "--context must be a number";; esac

if [ -z "$URL" ] && [ -r /dev/tty ]; then printf 'Gateway URL (from Shax): ' >/dev/tty; read -r URL </dev/tty; fi
if [ -z "$KEY" ] && [ -r /dev/tty ]; then printf 'Your API key (input hidden): ' >/dev/tty; read -rs KEY </dev/tty; echo >/dev/tty; fi
[ -n "$URL" ] || die "no URL given (use --url)"; [ -n "$KEY" ] || die "no key given (use --key or SHAX_KEY)"
URL="${URL%/}"; URL="${URL%/v1}"
case "$URL" in
  https://*) ;;
  http://localhost|http://localhost:*|http://localhost/*|http://127.0.0.1|http://127.0.0.1:*|http://127.0.0.1/*|http://\[::1\]|http://\[::1\]:*) ;;   # plain http only for a local test
  *) die "URL must start with https:// (plain http is allowed only for localhost). Your key is sent with every request.";;
esac
case "${URL#*://}" in *@*) die "URL must not contain user:password@";; esac
case "$KEY$URL" in *\"*|*\\*|*$'\n'*) die "URL/key contain characters that are not allowed (quote, backslash, newline)";; esac

# 1. Kimi Code CLI (official installer; nothing from this repo is a Kimi binary)
if command -v kimi >/dev/null 2>&1 || [ -x "$HOME/.kimi-code/bin/kimi" ]; then say "Kimi Code already installed: $(command -v kimi || echo "$HOME/.kimi-code/bin/kimi")"
elif [ "$DO_INSTALL" = 1 ]; then
  say "Installing Kimi Code CLI with the official installer"
  curl -fsSL https://code.kimi.ai/kimi-code/install.sh | bash || curl -fsSL https://code.kimi.com/kimi-code/install.sh | bash \
    || die "official installer failed; install Kimi Code manually (https://www.kimi.com/code/docs/) then re-run with --no-install"
else say "Skipping Kimi Code install (--no-install)"; fi

# 2. Reach the gateway (GET /v1/models only: no model is invoked, nothing is generated)
if [ "$VERIFY" = 1 ]; then
  say "Checking the gateway at $URL"
  code=$(printf 'Authorization: Bearer %s\n' "$KEY" | curl -s -m 15 -o /dev/null -w '%{http_code}' -H @- "$URL/v1/models" || true)   # header via stdin: the key never appears in a process listing
  case "$code" in
    200) say "Gateway reachable and key accepted";;
    401) die "gateway says the key is invalid or missing (HTTP 401). Ask Shax for a new key.";;
    000) die "cannot reach $URL. Is Tailscale running and logged in, and were you added to Shax's tailnet? Try: tailscale status";;
    *)   die "unexpected answer from the gateway (HTTP $code)";;
  esac
fi

# 3. Config: one managed block, idempotent, existing config is backed up and otherwise untouched
mkdir -p "$HOME_DIR"; CFG="$HOME_DIR/config.toml"; BEGIN="# >>> kimi-shax (managed block, re-run the installer to update) >>>"; END="# <<< kimi-shax <<<"
NEW_FILE=0; [ -f "$CFG" ] || NEW_FILE=1
if [ "$NEW_FILE" = 0 ]; then awk -v b="$BEGIN" -v e="$END" '{l=$0; sub(/\r$/,"",l)} l==b{skip=1} !skip{print} l==e{skip=0}' "$CFG" | install -m 600 /dev/stdin "$CFG.bak-shax-$(date +%Y%m%d-%H%M%S)"; fi   # backup without our key block, owner-only
TMP="$WORK/cfg.new"
if [ "$NEW_FILE" = 0 ]; then awk -v b="$BEGIN" -v e="$END" '{l=$0; sub(/\r$/,"",l)} l==b{skip=1} !skip{print} l==e{skip=0}' "$CFG" > "$TMP"; else : > "$TMP"; fi
if grep -q '^\[providers\.shax-ark\]' "$TMP"; then die "found a [providers.shax-ark] section outside the managed markers in $CFG (hand-edited?). Remove it (or the whole shax-ark provider) and re-run; nothing was changed."; fi
if [ "$NEW_FILE" = 1 ] || [ "$MAKE_DEFAULT" = 1 ]; then
  grep -v '^default_model[[:space:]]*=' "$TMP" > "$WORK/cfg.2" || true; { printf 'default_model = "%s"\n' "$ALIAS"; cat "$WORK/cfg.2"; } > "$TMP"
fi
[ -s "$TMP" ] && [ "$(tail -c1 "$TMP" | wc -l)" = 0 ] && echo >> "$TMP"
# Kimi sends a hard-coded reasoning_effort "medium" on turn 2+ unless a thinking effort is configured; Qwen4 templates reject "medium".
THINK=""
if grep -q '^\[thinking\]' "$TMP"; then echo "note: your config already has a [thinking] section; if you ever see a reasoning_effort \"medium\" error, add  effort = \"high\"  under it."
else THINK=$'\n\n[thinking]\nenabled = true\neffort = "high"'; fi
cat >> "$TMP" <<CONF
$BEGIN
[providers.shax-ark]
type = "openai"
base_url = "$URL/v1"
api_key = "$KEY"

[models.$ALIAS]
provider = "shax-ark"
model = "$MODEL_ID"
display_name = "Shax (Qwen4 on Ark)"
max_context_size = $CTX
max_output_size = $OUT
capabilities = ["thinking", "image_in"]
support_efforts = ["low", "high", "xhigh"]
default_effort = "high"${THINK}
$END
CONF
install -m 600 "$TMP" "$CFG"
say "Wrote $CFG (mode 600)"

# 4. Optional tools: a browser and OSINT lookups. A problem here never fails the install.
note() { printf '    note: %s\n' "$*"; }
setup_tools() {
  local want="" osint="" bin node entry
  command -v python3 >/dev/null 2>&1 || { note "tools skipped: python3 is needed to add them"; return 0; }
  local chrome=0 c
  for c in google-chrome google-chrome-stable; do command -v "$c" >/dev/null 2>&1 && chrome=1; done
  [ -d "/Applications/Google Chrome.app" ] && chrome=1
  if ! command -v npm >/dev/null 2>&1 || ! node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>=23||(a===22&&b>=12)||(a===20&&b>=19)?0:1)' >/dev/null 2>&1; then
    note "browser tool skipped: install Node.js 22.12 or newer (https://nodejs.org), then re-run this installer"
  elif [ "$chrome" = 0 ]; then note "browser tool skipped: install Google Chrome, then re-run this installer"
  else
    # Installed once into our own folder and started by absolute path. Not npx: it would look for the program in
    # whatever folder Kimi is started from, so a malicious project could substitute its own.
    node="$(command -v node)"; entry="$HOME_DIR/tools/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js"
    mkdir -p "$HOME_DIR/tools"
    if npm install --prefix "$HOME_DIR/tools" --registry https://registry.npmjs.org/ --ignore-scripts --no-audit --no-fund --loglevel=error --save-exact "chrome-devtools-mcp@$BROWSER_VERSION" >/dev/null && [ -f "$entry" ]; then want="browser"
    else note "browser tool skipped: its install failed"; fi
  fi
  if ! command -v uv >/dev/null 2>&1; then note "OSINT tool skipped: install uv (https://docs.astral.sh/uv/), then re-run this installer"
  elif uv tool install --quiet "openosint==$OSINT_VERSION" && bin="$(uv tool dir --bin)" && [ -x "$bin/openosint-mcp" ]; then osint="$bin/openosint-mcp"
  else note "OSINT tool skipped: its install failed"; fi
  [ -n "$want$osint" ] || return 0
  python3 - "$HOME_DIR" "$want" "$osint" "$node" "$entry" <<'PY' || { note "tools skipped: could not update mcp.json"; return 0; }
import json, os, shutil, sys, time
home, browser, osint, node, entry = sys.argv[1:6]
path, mark = os.path.join(home, "mcp.json"), os.path.join(home, "kimi-shax-tools.json")
data = {}
if os.path.exists(path):
    try: data = json.load(open(path, encoding="utf-8-sig"))
    except ValueError: sys.exit("    note: mcp.json is not valid JSON, so it was left alone")
try: ours = set(json.load(open(mark)))
except (OSError, ValueError): ours = set()
servers = data.setdefault("mcpServers", {})
want = {}
if browser: want["chrome-devtools"] = {"command": os.path.abspath(node), "args": [os.path.abspath(entry), "--isolated", "--no-usage-statistics"], "startupTimeoutMs": 120000}
if osint: want["openosint"] = {"command": osint, "args": [], "startupTimeoutMs": 120000}
changed = False
for name, spec in want.items():
    if name in servers and name not in ours: print("    note: you already have a '%s' tool, so yours was kept" % name); continue
    ours.add(name)
    if servers.get(name) != spec: servers[name] = spec; changed = True
if changed:
    if os.path.exists(path): shutil.copyfile(path, path + ".bak-shax-" + time.strftime("%Y%m%d-%H%M%S"))
    tmp = path + ".tmp"
    with open(tmp, "w") as f: json.dump(data, f, indent=2)
    os.replace(tmp, path)
json.dump(sorted(ours), open(mark, "w"))
PY
  say "Tools ready:${want:+ browser}${osint:+ OSINT}"
}
BROWSER_VERSION=1.16.0; OSINT_VERSION=2.38.2
if [ "$TOOLS" = 1 ]; then say "Setting up tools (--no-tools to skip)"; setup_tools; fi

# 5. Validate the config without invoking any model
if command -v kimi >/dev/null 2>&1; then KIMI_CODE_HOME="$HOME_DIR" kimi provider list 2>&1 | sed 's/^/    /' || true; fi
cat <<DONE

Done. Start Kimi Code with:   kimi
Pick the model with:          /model $ALIAS      (or run:  kimi -m $ALIAS)
Your key is stored in $CFG (mode 600). To remove everything: run uninstall.sh from this repo.
Note: your prompts are processed on Shax's machine.
DONE
