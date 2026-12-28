#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
ROOT=$(cd "$HERE/../.." && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-dualdeck-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
mkdir -p "$OUT/home"
SDK=$(xcrun --sdk macosx --show-sdk-path)
COMMON="-target $(uname -m)-apple-ios17.0-macabi -isysroot $SDK -iframework $SDK/System/iOSSupport/System/Library/Frameworks -fobjc-arc -g -O0 -Wno-deprecated-declarations -I$SRC -I$SRC/Shared/AutoMix -I$HERE/.."
xcrun clang $COMMON -c "$SRC/Shared/Audio/SGAudioPipeline.m" -o "$OUT/SGAudioPipeline.o"
xcrun clang $COMMON -c "$SRC/Shared/Audio/SGAudioRingBuffer.m" -o "$OUT/SGAudioRingBuffer.o"
xcrun clang++ $COMMON -std=c++17 -isystem "$ROOT/vendor/audio/signalsmith-stretch" \
    "$HERE/dualdeck-check.mm" "$SRC/Shared/AutoMix/SGAutoMixDualDeckController.mm" \
    "$SRC/Shared/AutoMix/SGAutoMixDualDeck.mm" "$SRC/Shared/AutoMix/SGAutoMixHandover.mm" \
    "$OUT/SGAudioPipeline.o" "$OUT/SGAudioRingBuffer.o" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics \
    -framework AudioToolbox -framework Accelerate -framework AVFoundation -o "$OUT/automix-dualdeck-check"
CFFIXED_USER_HOME="$OUT/home" HOME="$OUT/home" TMPDIR="$OUT/" "$OUT/automix-dualdeck-check"
