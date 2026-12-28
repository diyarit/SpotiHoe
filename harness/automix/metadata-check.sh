#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-metadata-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT/home"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -O0 \
    -Wno-deprecated-declarations -I"$SRC" -I"$SRC/Shared/AutoMix" \
    "$HERE/metadata-check.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/automix-metadata-check"
CFFIXED_USER_HOME="$OUT/home" HOME="$OUT/home" TMPDIR="$OUT/" "$OUT/automix-metadata-check"
