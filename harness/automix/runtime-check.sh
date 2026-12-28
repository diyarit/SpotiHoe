#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-runtime-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
"${THEOS:-$HOME/theos}/bin/logos.pl" -c generator=internal "$SRC/Shared/AutoMix/AutoMix.x" > "$OUT/AutoMix.gen.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -O0 \
    -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-incomplete-implementation \
    -I"$SRC" -I"$SRC/Shared/AutoMix" -I"$HERE/.." \
    "$HERE/runtime-check.m" "$OUT/AutoMix.gen.m" "$SRC/Shared/AutoMix/AutoMixRuntime.m" \
    "$SRC/Shared/AutoMix/AutoMixModel.m" "$SRC/Shared/AutoMix/SGTransitionFacts.m" \
    "$SRC/Shared/AutoMix/SGAppleAutoMixMetadata.m" \
    "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework UIKit -framework Foundation -framework CoreGraphics -o "$OUT/automix-runtime-check"
"$OUT/automix-runtime-check"
