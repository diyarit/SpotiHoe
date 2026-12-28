#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-echo-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -O0 \
    -Wno-deprecated-declarations -I"$SRC" \
    "$HERE/echo-check.m" -framework UIKit -framework Foundation -framework CoreGraphics \
    -framework AudioToolbox -o "$OUT/automix-echo-check"
"$OUT/automix-echo-check"
