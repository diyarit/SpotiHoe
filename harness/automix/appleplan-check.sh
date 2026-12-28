#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/automix-appleplan-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
xcrun clang -fobjc-arc -fblocks -I"$SRC" "$HERE/appleplan-check.m" "$SRC/Shared/AutoMix/SGAppleAutoMixMetadata.m" -framework Foundation -o "$OUT/automix-appleplan-check"
"$OUT/automix-appleplan-check"
