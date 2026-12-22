#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
ROOT=$(cd "$HERE/../.." && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-bridge-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -O0 \
    -Wno-deprecated-declarations -I"$SRC" -I"$ROOT/tweak" -I"$HERE/.." \
    "$HERE/bridge-check.m" "$SRC/Shared/AutoMix/AutoMixPlayerBridge.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/automix-bridge-check"
"$OUT/automix-bridge-check"
