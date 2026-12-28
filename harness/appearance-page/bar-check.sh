#!/bin/sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp -d)
device=
trap 'if [ -n "$device" ]; then python3 "$here/../sim-pool.py" release "$device"; fi; rm -rf "$out"' EXIT
OUT="$out/app" sh "$here/build.sh"
/usr/libexec/PlistBuddy -c 'Add :UIDesignRequiresCompatibility bool true' "$out/app/AppearancePageHarness.app/Info.plist"
device=$(python3 "$here/../sim-pool.py" create "SpotiHoePageBar-$$" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
xcrun simctl install "$device" "$out/app/AppearancePageHarness.app"
python3 -B "$here/../sim-launch.py" "$device" com.vojta.appearancepageharness redesign menu-editor
python3 -B "$here/../sim-launch.py" "$device" com.vojta.appearancepageharness floating-bar -harness.below26 YES -spotihoe.redesign YES -spotihoe.redesign.untested YES
python3 -B "$here/../sim-launch.py" "$device" com.vojta.appearancepageharness floating-bar -harness.below26 YES -spotihoe.redesign YES -spotihoe.redesign.untested YES -spotihoe.redesign.legacyglass YES
python3 -B "$here/../sim-launch.py" "$device" com.vojta.appearancepageharness header-back -harness.below26 YES -spotihoe.redesign YES -spotihoe.redesign.untested YES -spotihoe.redesign.legacyglass YES
