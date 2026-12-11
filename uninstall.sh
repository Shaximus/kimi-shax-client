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
