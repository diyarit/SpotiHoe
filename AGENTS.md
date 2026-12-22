# SpotiHoe developer guide

SpotiHoe is an Objective-C and Logos Theos tweak injected into the decrypted Spotify iOS app. The user-facing overview is in [README.md](README.md); the full build guide is in [BUILD.md](BUILD.md).

## Source layout

Layers under `tweak/Sources/`:

- `Core`, `Headers`, `Diagnostics`: infrastructure and shared helpers
- `Settings`: settings UI primitives
- `Shared`: behaviour and data used by either look (lyrics, audio effects, privacy, blocking, Live Activity, local lossless files and downloads, Pixie bridge, WireGuard)
- `Native`: tweaks on Spotify's own screens
- `Redesigned`: the Liquid Glass redesign (iOS 26+)
- `App`: Mod Settings dashboard and root, combined pages, onboarding and the tour

`Native` and `Redesigned` never import each other. Shared lower layers reach higher layers through registries in `Core`. See `scripts/check-layers.sh`.

Other top-level directories:

- `extension/`: Live Activity, Open in SpotiHoe, Safari extension, App Group shim
- `NativeDownloads/`: Pixie native download manager sources, profiles, tools and tests
- `vendor/`: third-party audio DSP code, Clover WGSL shader port, AutoFLEX
- `WireGuard/`: Go companion library (included by default in IPA builds; `WIREGUARD=0` omits it)
- `harness/`: host, simulator and Theos harnesses
- `scripts/`: build, packaging, validation and maintenance scripts

## Checks

From the repository root:

```sh
scripts/check-layers.sh
scripts/check-strings.py
scripts/check-repo-rules.py
```

`check-strings.py` verifies that the single English `Localizable.strings` table matches every `SGL(...)` literal. Run `python3 scripts/check-strings.py --sync` only when intentionally adding or removing keys.

Unit tests for the scripts:

```sh
python3 -m unittest discover -s scripts -p 'test_*.py'
```

Harness plan and runs:

```sh
python3 scripts/harness-plan.py plan --all
python3 scripts/harness-plan.py run --names "Settings search" "Update offline"
```

The complete harness run and its environment limitations are recorded in [docs/VALIDATION.md](docs/VALIDATION.md). Several UIKit host harnesses need an older Xcode/macOS runtime, and one needs `ffmpeg`; see that report before treating a harness failure as a code regression.

## Build

Build the tweak without installing it on a device (`tweak/Makefile` defaults to `WIREGUARD=0`; set `WIREGUARD=1` to match the full IPA):

```sh
THEOS="$HOME/theos" env -u MAKELEVEL gmake -C tweak CLOVER=1 WIREGUARD=0
```

Build an IPA from a decrypted Spotify IPA:

```sh
./scripts/pipeline.sh path/to/Spotify.ipa --no-flex -o out/SpotiHoe.ipa
```

Defaults: `PIXIE=1`, `CLOVER=1`, `WIREGUARD=1`, `FLEX=0`. The default IPA build needs Rust (`rust-src`) for Clover and exactly Go 1.27.4 for WireGuard; pass `CLOVER=0` or `WIREGUARD=0` to omit either. See [BUILD.md](BUILD.md) for prerequisites and flag details. Do not commit build outputs, `.theos/`, `out/`, generated flag lists or generated What's New notes.

## Project rules

- English only: keep one `en.lproj` string table and no other UI localizations.
- No telemetry, no update server, no account requirement for the tweak. `SGUpdateURL` and `SGRepoURL` stay `nil`.
- Keep GPL-3.0 headers and third-party notices intact; see [CREDITS.md](CREDITS.md).
- Version lives in `version.txt`. `SGSpotifyMadeFor` in `tweak/Sources/App/Onboarding/Onboarding.h` must match the primary IPA in `Makefile` and the Pixie primary profile (`9.2.6`).
