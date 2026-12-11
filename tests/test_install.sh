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
U="http://127.0.0.1:$PORT"; export KIMI_CODE_HOME="$T/home"; fail() { echo "FAIL: $*"; exit 1; }
# 1 fresh install writes config, mode 600, default model set
./install.sh --url "$U" --key testkey-123 --no-install >/dev/null
grep -q 'default_model = "shax"' "$KIMI_CODE_HOME/config.toml" || fail "default_model missing"
grep -q '^\[models.shax\]' "$KIMI_CODE_HOME/config.toml" || fail "model block missing"
[ "$(stat -c %a "$KIMI_CODE_HOME/config.toml")" = 600 ] || fail "mode not 600"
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
echo "all client installer tests passed"
