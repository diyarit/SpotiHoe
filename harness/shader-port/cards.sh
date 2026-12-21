#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/build"
mkdir -p "$OUT"
xcrun --sdk macosx clang -fobjc-arc -I"$HERE" -I"$HERE/../../tweak/Sources" \
    -framework AppKit -framework WebKit -framework CoreGraphics "$HERE/cards.m" -o "$OUT/clover-cards"
"$OUT/clover-cards" "${1:-$HERE/fixtures/cards}"
