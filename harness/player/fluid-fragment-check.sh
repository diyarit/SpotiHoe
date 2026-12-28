#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src=$(cd "$here/../../tweak/Sources" && pwd)
gpu=${FLUID_SOURCE:-$src/Redesigned/Kit/SGRFluidGPU.m}
sed -n '/^static NSString \*const kShader =/,/^"}\\n";/p' "$gpu" > "$work/shader.inc"
xcrun clang -fobjc-arc -framework Metal -framework Foundation -I"$work" "$here/fluid-fragment-check.m" -o "$work/check"
"$work/check"

app=$work/FluidInk.app
mkdir -p "$app/Contents/MacOS"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>FluidInk</string>
<key>CFBundleIdentifier</key><string>com.d4rkit.spotihoe.player.fluidink</string>
<key>CFBundleVersion</key><string>1</string>
<key>UIApplicationSceneManifest</key><dict>
<key>UIApplicationSupportsMultipleScenes</key><false/>
<key>UISceneConfigurations</key><dict>
<key>UIWindowSceneSessionRoleApplication</key><array><dict>
<key>UISceneConfigurationName</key><string>Default</string>
<key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
</dict></array>
</dict></dict>

</dict></plist>
PLIST
sdk=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -DSGR_FLUID_FRAME_PROBE -fobjc-arc -target "$(uname -m)-apple-ios17.0-macabi" -isysroot "$sdk" \
    -iframework "$sdk/System/iOSSupport/System/Library/Frameworks" -I"$src" -I"$src/Redesigned/Kit" \
    "$here/fluid-ink-check.m" "$here/../scene.m" "$gpu" "$src/Redesigned/Kit/SGRFluid.m" "$src/Redesigned/Kit/SGRTokens.m" \
    "$src/Core/SGLog.m" "$src/Core/SGLocalize.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework CoreImage -framework Metal \
    -o "$app/Contents/MacOS/FluidInk"
codesign -f -s - "$app" >/dev/null
"$app/Contents/MacOS/FluidInk"
