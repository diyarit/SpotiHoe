#!/bin/sh
# Cached release selection and the language of the notes only: no simulator, app UI or network request.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
OUT=$(mktemp -d "${TMPDIR:-/tmp}/spotihoe-update-check.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
SDK=$(xcrun --sdk macosx --show-sdk-path)
# In an app with the mod's bundle, so the string table is found.
CHECK_APP="$OUT/Update.app"
mkdir -p "$CHECK_APP/Contents/MacOS" "$CHECK_APP/Contents/Resources"
cp -R "$SRC/../layout/Library/Application Support/SpotiHoe.bundle" "$CHECK_APP/Contents/Resources/"
xcrun clang -target $(uname -m)-apple-ios17.0-macabi -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
    -I"$SRC" -DSG_VERSION='"1.0.0"' \
    "$SRC/App/About/Update.m" "$SRC/Core/SGPrefs.m" "$SRC/Core/SGLocalize.m" \
    "$HERE/offline-check.m" \
    -framework UIKit -framework Foundation -o "$CHECK_APP/Contents/MacOS/check"
"$CHECK_APP/Contents/MacOS/check" en -spotihoe.language 1
APP="$OUT/Language.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp -R "$SRC/../layout/Library/Application Support/SpotiHoe.bundle" "$APP/Contents/Resources/"
xcrun clang -fobjc-arc -fblocks -I"$SRC" \
    "$SRC/Core/SGLocalize.m" "$HERE/language-check.m" \
    -framework Foundation -o "$APP/Contents/MacOS/Language"
# English only: every app language and every stored choice resolves to the one shipped table.
for choice in absent 0 1 2 3 9 -1; do
    "$APP/Contents/MacOS/Language" "$choice" en en
done
"$APP/Contents/MacOS/Language" absent en ko
"$APP/Contents/MacOS/Language" absent en zh-Hans
"$APP/Contents/MacOS/Language" absent en es-MX
"$APP/Contents/MacOS/Language" 0 en fr-FR
