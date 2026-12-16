#!/bin/sh
# Rebuilds Assets/Sable.icns from an icon master: a 1024-pixel app tile.
# Usage: build-icon.sh [master.png] [output.icns] [small-mark.png] [small-tile-hex]
#   (defaults: Assets/sable-icon-dark-1024.png, Assets/Sable.icns, Assets/sable-icon-small-mark.png)
# Sable Lightweight: build-icon.sh Assets/sable-lightweight-icon-sage-1024.png Assets/SableLightweight.icns
# scripts/render-icon.swift fits the tile to the macOS icon grid and swaps in the simplified mark at small sizes.
set -eu
cd "$(dirname "$0")/.."
MASTER="${1:-Assets/sable-icon-dark-1024.png}"
OUTPUT="${2:-Assets/Sable.icns}"
SMALL="${3:-Assets/sable-icon-small-mark.png}"
SMALL_TILE="${4:-}"
[ -f "$MASTER" ] || { echo "No icon master at $MASTER" >&2; exit 1; }
rm -rf build/Sable.iconset
swift scripts/render-icon.swift "$MASTER" "$SMALL" build/Sable.iconset $SMALL_TILE
python3 scripts/pack-icon.py "$OUTPUT"
