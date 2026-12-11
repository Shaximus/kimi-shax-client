#!/usr/bin/env bash
# Removes the managed kimi-shax block (and your key) from the Kimi config AND scrubs the key from earlier backups.
# Kimi Code itself stays installed.
set -euo pipefail
umask 077
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
HOME_DIR="${KIMI_CODE_HOME:-$HOME/.kimi-code}"; CFG="$HOME_DIR/config.toml"
BEGIN="# >>> kimi-shax (managed block, re-run the installer to update) >>>"; END="# <<< kimi-shax <<<"
strip() { awk -v b="$BEGIN" -v e="$END" '{l=$0; sub(/\r$/,"",l)} l==b{skip=1} !skip{print} l==e{skip=0}' "$1" | grep -v '^default_model[[:space:]]*=[[:space:]]*"shax"' || true; }
clean_ok() { ! grep -q '^\[providers\.shax-ark\]' "$1"; }
# tools this installer added (listed in kimi-shax-tools.json); yours are kept
if [ -f "$HOME_DIR/kimi-shax-tools.json" ] && command -v python3 >/dev/null 2>&1; then
  python3 - "$HOME_DIR" <<'PY' || echo "warning: could not remove the tools from mcp.json" >&2
import json, os, sys
home = sys.argv[1]; path, mark = os.path.join(home, "mcp.json"), os.path.join(home, "kimi-shax-tools.json")
names = json.load(open(mark))
if os.path.exists(path):
    data = json.load(open(path, encoding="utf-8-sig"))
    for n in names: data.get("mcpServers", {}).pop(n, None)
    tmp = path + ".tmp"
    with open(tmp, "w") as f: json.dump(data, f, indent=2)
    os.replace(tmp, path)
import shutil; shutil.rmtree(os.path.join(home, "tools", "node_modules", "chrome-devtools-mcp"), ignore_errors=True)
os.remove(mark); print("removed tools: " + ", ".join(names))
PY
fi
[ -f "$CFG" ] || { echo "no config at $CFG"; exit 0; }
strip "$CFG" > "$WORK/cfg.new"
clean_ok "$WORK/cfg.new" || { echo "error: a [providers.shax-ark] section is still present outside the managed markers (hand-edited?). Nothing was changed. Delete that section by hand, then re-run." >&2; exit 1; }
install -m 600 "$WORK/cfg.new" "$CFG"
install -m 600 "$WORK/cfg.new" "$CFG.bak-shax-uninstall-$(date +%Y%m%d-%H%M%S)"
n=0; bad=0
for f in "$HOME_DIR"/config.toml.bak-shax-*; do
  [ -f "$f" ] || continue
  strip "$f" > "$WORK/b.new"
  if clean_ok "$WORK/b.new"; then install -m 600 "$WORK/b.new" "$f"; n=$((n+1)); else echo "warning: could not clean $f (hand-edited?); delete it yourself" >&2; bad=$((bad+1)); fi
done
echo "removed the kimi-shax block and your key from $CFG; key-free backup kept next to it; scrubbed $n older backup(s)."
[ "$bad" = 0 ] || exit 1
echo "Ask Shax to revoke your key."
