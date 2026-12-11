#!/usr/bin/env bash
# Removes only the managed kimi-shax block from the Kimi config (leaves Kimi Code itself installed).
set -euo pipefail
HOME_DIR="${KIMI_CODE_HOME:-$HOME/.kimi-code}"; CFG="$HOME_DIR/config.toml"
BEGIN="# >>> kimi-shax (managed block, re-run the installer to update) >>>"; END="# <<< kimi-shax <<<"
[ -f "$CFG" ] || { echo "no config at $CFG"; exit 0; }
cp -p "$CFG" "$CFG.bak-shax-uninstall-$(date +%Y%m%d-%H%M%S)"
awk -v b="$BEGIN" -v e="$END" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$CFG" > "$CFG.tmp" && install -m 600 "$CFG.tmp" "$CFG" && rm -f "$CFG.tmp"
sed -i '/^default_model[[:space:]]*=[[:space:]]*"shax"/d' "$CFG"
echo "removed the kimi-shax block from $CFG (backup kept next to it)"
