#!/usr/bin/env bash
# Self-contained: fake gateway on localhost, temp Kimi home. Sends no model request anywhere.
set -euo pipefail
cd "$(dirname "$0")/.."; T="$(mktemp -d)"; trap 'kill $SRV 2>/dev/null || true; rm -rf "$T"' EXIT
cat > "$T/stub.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        ok = s.headers.get('Authorization') == 'Bearer testkey-123'
        s.send_response(200 if (s.path == '/v1/models' and ok) else 401); s.send_header('Content-Type','application/json'); s.end_headers(); s.wfile.write(b'{"data":[]}')
    def log_message(*a): pass
http.server.HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
PY
PORT=$((20000 + RANDOM % 20000)); python3 "$T/stub.py" $PORT & SRV=$!; sleep 0.5
U="http://127.0.0.1:$PORT"; export KIMI_CODE_HOME="$T/home" SHAX_NO_TOOLS=1; fail() { echo "FAIL: $*"; exit 1; }
# 1 fresh install writes config, mode 600, default model set
./install.sh --url "$U" --key testkey-123 --no-install >/dev/null
grep -q 'default_model = "shax"' "$KIMI_CODE_HOME/config.toml" || fail "default_model missing"
grep -q '^\[models.shax\]' "$KIMI_CODE_HOME/config.toml" || fail "model block missing"
[ "$(stat -c %a "$KIMI_CODE_HOME/config.toml")" = 600 ] || fail "mode not 600"
grep -q 'default_effort = "high"' "$KIMI_CODE_HOME/config.toml" || fail "default_effort missing"
grep -q '^\[thinking\]' "$KIMI_CODE_HOME/config.toml" && grep -q 'effort = "high"' "$KIMI_CODE_HOME/config.toml" || fail "[thinking] effort missing"
# 2 idempotent: re-run does not duplicate
./install.sh --url "$U" --key testkey-123 --no-install >/dev/null
[ "$(grep -c '^\[models.shax\]' "$KIMI_CODE_HOME/config.toml")" = 1 ] || fail "block duplicated"
# 3 wrong key refused, config untouched
before=$(md5sum "$KIMI_CODE_HOME/config.toml"); if ./install.sh --url "$U" --key wrong --no-install >/dev/null 2>&1; then fail "bad key accepted"; fi
[ "$before" = "$(md5sum "$KIMI_CODE_HOME/config.toml")" ] || fail "config changed on failure"
# 4 unreachable gateway refused
if ./install.sh --url http://127.0.0.1:9 --key testkey-123 --no-install >/dev/null 2>&1; then fail "unreachable accepted"; fi
# 5 existing user config is preserved, backed up, not made default
H2="$T/home2"; mkdir -p "$H2"; printf 'default_model = "mine"\n[providers.mine]\ntype = "openai"\nbase_url = "http://x/v1"\napi_key = "k"\n' > "$H2/config.toml"
KIMI_CODE_HOME="$H2" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null
grep -q 'default_model = "mine"' "$H2/config.toml" || fail "user default changed"; grep -q '^\[providers.mine\]' "$H2/config.toml" || fail "user provider lost"
ls "$H2"/config.toml.bak-shax-* >/dev/null || fail "no backup"
# 6 uninstall removes only our block
KIMI_CODE_HOME="$H2" ./uninstall.sh >/dev/null; grep -q 'shax-ark' "$H2/config.toml" && fail "block not removed"; grep -q '^\[providers.mine\]' "$H2/config.toml" || fail "uninstall damaged user config"
# 7 the real Kimi CLI parses the result (no model is invoked)
if command -v kimi >/dev/null; then ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null; KIMI_CODE_HOME="$KIMI_CODE_HOME" kimi provider list 2>&1 | grep -q 'shax-ark' || fail "kimi does not list the provider"; fi
# 8 plain http to a non-local host is refused before any key is sent; userinfo refused
if ./install.sh --url http://example.com --key testkey-123 --no-install --no-verify >/dev/null 2>&1; then fail "plain http to remote host accepted"; fi
if ./install.sh --url https://u:p@example.com --key testkey-123 --no-install --no-verify >/dev/null 2>&1; then fail "userinfo URL accepted"; fi
# 9 the key never appears in curl's argv (header goes via stdin): stub curl records its arguments
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$@" >> %s/argv.log\ncat >/dev/null\nprintf 200\n' "$T" > "$T/bin/curl"; chmod +x "$T/bin/curl"
PATH="$T/bin:$PATH" KIMI_CODE_HOME="$T/home3" ./install.sh --url https://example.com --key SECRETKEY-999 --no-install >/dev/null 2>&1 || true
grep -q SECRETKEY-999 "$T/argv.log" && fail "key leaked into curl arguments"
# 10 uninstall scrubs the key from older backups and tolerates CRLF markers
H4="$T/home4"; mkdir -p "$H4"; ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null 2>&1 || true
KIMI_CODE_HOME="$H4" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null
cp "$H4/config.toml" "$H4/config.toml.bak-shax-old"            # simulate a backup made by an earlier version (contains the key)
sed -i 's/$/\r/' "$H4/config.toml"                              # CRLF line endings, as an editor on Windows would leave
KIMI_CODE_HOME="$H4" ./uninstall.sh >/dev/null || fail "uninstall failed on CRLF config"
grep -rq testkey-123 "$H4" && fail "key still present somewhere in $H4 after uninstall"
# 11 hand-edited markers: refuse instead of claiming success
H5="$T/home5"; mkdir -p "$H5"; printf '[providers.shax-ark]\ntype = "openai"\napi_key = "leftover"\n' > "$H5/config.toml"
if KIMI_CODE_HOME="$H5" ./uninstall.sh >/dev/null 2>&1; then fail "uninstall claimed success with key still present"; fi
if KIMI_CODE_HOME="$H5" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null 2>&1; then fail "install overwrote a hand-edited shax-ark section"; fi
# 12 an existing [thinking] section is respected: never a duplicate table
H6="$T/home6"; mkdir -p "$H6"; printf '[thinking]\nenabled = true\n' > "$H6/config.toml"
KIMI_CODE_HOME="$H6" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null 2>&1
[ "$(grep -c '^\[thinking\]' "$H6/config.toml")" = 1 ] || fail "duplicate [thinking] table"
# 13 tools: added next to the user's own, idempotent, user's same-named tool kept, removed by uninstall
B="$T/tbin"; mkdir -p "$B" "$T/uvbin"
printf '#!/bin/sh\nexit 0\n' > "$B/node"; cat > "$B/npm" <<'NPM'
#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = --prefix ] && p=$2; shift; done
d="$p/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin"; mkdir -p "$d"; : > "$d/chrome-devtools-mcp.js"
NPM
cp "$B/node" "$B/google-chrome"; cp "$B/node" "$T/uvbin/openosint-mcp"
printf '#!/bin/sh\n[ "$2" = dir ] && echo %s\nexit 0\n' "$T/uvbin" > "$B/uv"; chmod +x "$B"/* "$T/uvbin"/*
H7="$T/home7"; mkdir -p "$H7"; printf '{"mcpServers":{"mine":{"command":"x"},"openosint":{"command":"my-own"}}}' > "$H7/mcp.json"
tool_install() { PATH="$B:$PATH" SHAX_NO_TOOLS= KIMI_CODE_HOME="$H7" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null 2>&1; }
q() { python3 -c "import json,sys;d=json.load(open('$H7/mcp.json'))['mcpServers'];sys.exit(0 if ($1) else 1)"; }
tool_install || fail "install with tools failed"
q "d['mine']['command']=='x' and d['openosint']['command']=='my-own' and d['chrome-devtools']['command']=='$B/node' and d['chrome-devtools']['args'][0]=='$H7/tools/node_modules/chrome-devtools-mcp/out/Default/gen/src/bin/chrome-devtools-mcp.js'" || fail "tools merge wrong"
s1=$(md5sum < "$H7/mcp.json"); tool_install; [ "$s1" = "$(md5sum < "$H7/mcp.json")" ] || fail "tools not idempotent"
KIMI_CODE_HOME="$H7" ./uninstall.sh >/dev/null; q "sorted(d)==['mine','openosint']" || fail "uninstall removed the wrong tools"
H7="$T/home8"; tool_install; q "d['openosint']['command'].endswith('openosint-mcp') and 'chrome-devtools' in d" || fail "fresh tools install wrong"
# 14 a broken mcp.json is left alone and does not fail the install
H7="$T/home9"; mkdir -p "$H7"; echo '{broken' > "$H7/mcp.json"; tool_install || fail "broken mcp.json failed the install"; [ "$(cat "$H7/mcp.json")" = '{broken' ] || fail "broken mcp.json changed"
# 15 nothing available: install still succeeds
mkdir -p "$T/none"; printf '#!/bin/sh\nexit 1\n' > "$T/none/node"; cp "$T/none/node" "$T/none/uv"; chmod +x "$T/none"/*
PATH="$T/none:$PATH" SHAX_NO_TOOLS= KIMI_CODE_HOME="$T/home10" ./install.sh --url "$U" --key testkey-123 --no-install >/dev/null 2>&1 || fail "missing prerequisites failed the install"
[ ! -e "$T/home10/mcp.json" ] || fail "mcp.json written with no tools available"
echo "all client installer tests passed"
