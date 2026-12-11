#!/usr/bin/env bash
# Removes only the managed kimi-shax block from the Kimi config (leaves Kimi Code itself installed).
set -euo pipefail
umask 077
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
HOME_DIR="${KIMI_CODE_HOME:-$HOME/.kimi-code}"; CFG="$HOME_DIR/config.toml"
BEGIN="# >>> kimi-shax (managed block, re-run the installer to update) >>>"; END="# <<< kimi-shax <<<"
[ -f "$CFG" ] || { echo "no config at $CFG"; exit 0; }
awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$CFG" > "$WORK/cfg.new" && install -m 600 "$WORK/cfg.new" "$CFG" && install -m 600 "$WORK/cfg.new" "$CFG.bak-shax-uninstall-$(date +%Y%m%d-%H%M%S)"
sed -i '/^default_model[[:space:]]*=[[:space:]]*"shax"/d' "$CFG"
echo "removed the kimi-shax block and your key from $CFG (key-free backup kept next to it). Ask Shax to revoke your key."
