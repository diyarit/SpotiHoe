#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-analyzer-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang++ -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -std=c++17 -g -O0 \
    -Wno-deprecated-declarations -I"$SRC" -I"$SRC/Shared/AutoMix" \
    "$HERE/analyzer-check.mm" "$SRC/Shared/AutoMix/SGAutoMixLocalAnalyzer.mm" \
    -framework Foundation -framework AudioToolbox -framework Accelerate -o "$OUT/automix-analyzer-check"
TMPDIR="$OUT/" "$OUT/automix-analyzer-check"
