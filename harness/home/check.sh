#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/home-following.XXXXXX")
trap 'rm -rf "$OUT"' EXIT
APP="$OUT/Following.app"
mkdir -p "$APP/Contents/MacOS"
LOGOS="${THEOS:-$HOME/theos}/bin/logos.pl"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Home/HomeHeader.x" > "$OUT/HomeHeader.m"
"$LOGOS" -c generator=internal "$SRC/Redesigned/Home/HomeSections.x" > "$OUT/HomeSections.m"
SDK=$(xcrun --sdk macosx --show-sdk-path)
cc() {
    xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" \
        -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -Wno-unused-function -I"$SRC" -I"$SRC/Redesigned/Home" -I"$HERE/.." "$@"
}
cc -DSGRHomeArtworkSlots=unusedSlots -DSGRHomeLook=unusedLook -DSGRedesignAvailable=unusedAvailability -DSGGlassPaneKind=unusedPane \
    -c "$HERE/../home-podcasts/stubs.m" -o "$OUT/glass.o"
cc "$HERE/check.m" "$HERE/../scene.m" "$OUT/glass.o" "$OUT/HomeHeader.m" "$OUT/HomeSections.m" "$SRC/Redesigned/Home/HomeShelves.m" \
    "$HERE/playing-colour.m" "$HERE/../shared/bars-player.m" "$SRC/Redesigned/Kit/SGRPlayingColour.m" \
    "$SRC/Redesigned/Kit/SGRRestyle.m" "$SRC/Redesigned/Kit/SGRTokens.m" "$SRC/Redesigned/Kit/SGRPalette.m" \
    "$SRC/Core/SGLocalize.m" "$SRC/Core/SGLog.m" "$SRC/Core/SGViewTree.m" "$SRC/Core/SGPrefs.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework CoreText -framework Foundation \
    -o "$APP/Contents/MacOS/Following"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Following</string>
<key>CFBundleIdentifier</key><string>com.d4rkit.spotihoe.home.following</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array></dict></dict>
</dict></plist>
PLIST
codesign -f -s - "$APP"
"$APP/Contents/MacOS/Following"
"$APP/Contents/MacOS/Following" -harness.legacy YES
"$APP/Contents/MacOS/Following" -harness.legacy YES -harness.material YES
"$APP/Contents/MacOS/Following" -spotihoe.redesign.home.playingColor YES
"$APP/Contents/MacOS/Following" -harness.lookOff YES -spotihoe.redesign.home.look NO
