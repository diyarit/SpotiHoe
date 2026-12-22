# Building SpotiHoe

SpotiHoe is built with [Theos](https://theos.dev) and injected into a decrypted Spotify IPA with [cyan](https://github.com/asdfzxcvbn/pyzule-rw).

## Prerequisites

- macOS with Xcode and an iPhoneOS 26+ SDK selected (`xcode-select`), or an iPhoneOS 26+ SDK in `$THEOS/sdks`
- Theos in `$THEOS` (default `~/theos`)
- `gmake` (`brew install make`)
- `ldid` (`brew install ldid`, or `scripts/install-ldid.sh <dir>`)
- `cyan` (`uv tool install "cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw"`)
- Python 3
- A decrypted Spotify IPA for a supported version (see [COMPATIBILITY.md](COMPATIBILITY.md))
- Rust stable with `cargo`, `rustc` and the `rust-src` component for the default Clover shaders (`CLOVER=0` omits them)
- Go **1.27.4** (the exact version pinned in `WireGuard/go.mod`; `WireGuard/build-ios.sh` enforces `GOTOOLCHAIN=local`) for the default WireGuard/proxy library (`WIREGUARD=0` omits it)

The supplied `SpotiHoe.ipa` was built with the Rust toolchain installed through rustup (`--profile minimal --component rust-src`) and the official `go1.27.4.darwin-arm64.tar.gz` toolchain placed first on `PATH`. Go modules were downloaded from the public Go proxy during the first WireGuard build.

## Build flags

| Flag | Default | Effect |
|---|---|---|
| `PIXIE` | `1` | Include Pixie native download manager. Requires a checked-in profile (Spotify 9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6) or successful profile discovery from the IPA. `0` excludes it. |
| `CLOVER` | `1` | Include Clover WGSL shader port. Requires Rust; `0` excludes shader-port sources and needs no Rust. |
| `WIREGUARD` | `1` | Include app-local WireGuard/proxy. Requires Go 1.27.4; `0` excludes WireGuard sources, the Go dylib, extra frameworks and the settings row. |
| `FLEX` | `0` | Include the AutoFLEX inspector (debug builds only). |
| `NO_PLUGINS` | `0` | Remove all app extensions from the IPA. |
| `IPA` | `ipa/Spotify-9.2.6.ipa` or the Pixie primary IPA | Input decrypted IPA. |
| `BUNDLE_ID` | unchanged (`com.spotify.client`) | Rewrite the app and extension bundle IDs to match your signing App ID. |

`WIREGUARD=0` in `tweak/Makefile` remains the default only for direct tweak development builds; the top-level `Makefile`, `scripts/pipeline.sh` and `scripts/quick.sh` default to `WIREGUARD=1`.

## Build an IPA

Put the decrypted IPA in `ipa/` (or pass its path) and run:

```sh
make release                 # Pixie, Clover and WireGuard included
make release PIXIE=0         # without Pixie
make release CLOVER=0        # without Clover (no Rust needed)
make release WIREGUARD=0     # without WireGuard (no Go needed)
make release NO_PLUGINS=1    # remove every app extension
```

`make release` runs `scripts/pipeline.sh <ipa> --no-flex` and writes the result under `out/`.

You can call the pipeline directly:

```sh
./scripts/pipeline.sh path/to/Spotify.ipa --no-flex -o out/SpotiHoe.ipa
./scripts/pipeline.sh path/to/Spotify.ipa --no-flex --no-pixie -o out/SpotiHoe.ipa
```

Other pipeline options: `--pixie` / `--require-pixie`, `--no-pixie`, `--keep-watch` (keeps Spotify's Apple Watch app, untested), `--no-plugins`, `--clean`, `--install`, `--name`, `--icon`, `--prebuilt KIT`.

`make install` signs and pushes to a connected device using `SIGN_P12`, `SIGN_PROFILE` and `SIGN_P12_PASSWORD` from `.signing.env` (copy `.signing.env.example`). `make quick` rebuilds and installs the tweak into the app from the previous full build.

### Exact command used for the supplied IPA

```sh
export PATH="/path/to/go1.27.4/bin:$HOME/.cargo/bin:$PATH"
THEOS="$HOME/theos" \
  ./scripts/pipeline.sh /Users/diyarabbas/Desktop/SpotiHoe/com.spotify.client_v9.2.6_und3fined.ipa \
  --no-flex -o out/SpotiHoe-1.0.69.ipa
```

Defaults applied: `PIXIE=1`, `WIREGUARD=1`, `CLOVER=1`, no FLEX. The pipeline applied the checked-in Pixie profile for Spotify 9.2.6, built the guarded Pixie companion and embedded **SpotifyAudioProbe.dylib**; built and embedded **libsgwg.dylib** and set `SpotiHoeWireGuardTarget` for Spotify 9.2.6 (main UUID `e6a02ac3684837989354259cb0f381e9`, shared UUID `fd45c813211d3e86a880c9df77ce0d28`); built the Clover static library into `spotihoe.dylib`; and built the Live Activity, Open in SpotiHoe and Open in SpotiHoe Safari extensions plus the App Group shim.

Tweak-only build:

```sh
THEOS="$HOME/theos" env -u MAKELEVEL gmake -C tweak CLOVER=1 WIREGUARD=0
```

`gmake -C tweak` runs `scripts/check-layers.sh` and `scripts/check-repo-rules.py --tweak-only` first. The build also generates `tweak/Sources/App/Onboarding/SGWhatsNewNotes.h` from the current release section of [CHANGELOG.md](CHANGELOG.md).

## Signing

The supplied IPA is ad-hoc signed and must be re-signed before installing on a device.

- Sign with your own certificate or Apple ID using SideStore, AltStore, Feather, RyukSign, Sideloadly or another signer.
- Match the app bundle ID to your signing App ID. Extension bundle IDs follow the app's bundle ID. If they differ, the app still runs, but tapping the lock screen player will not open it.
- Free Apple IDs expire after 7 days and can register only a limited number of App IDs. Each extension needs its own App ID; `NO_PLUGINS=1` avoids them.
- Keeping `com.spotify.client` installs as an update to Spotify if your signer allows it; a custom `BUNDLE_ID` installs alongside.

## Prebuilt kits

`scripts/prebuilt_kit.py` can package a compiled tweak into a kit and verify/extract it for assembly without compiling on the target machine. No kit is attached to this delivery; it is inherited tooling.

```sh
python3 -B scripts/prebuilt_kit.py build --help
python3 -B scripts/prebuilt_kit.py verify-extract kit.tar.gz --out kit --check-inputs
make release PREBUILT=kit
```

## Validation commands

```sh
scripts/check-layers.sh tweak/Sources
python3 scripts/check-strings.py tweak/Sources
python3 scripts/check-repo-rules.py
python3 -m unittest discover -s scripts -p 'test_*.py'
python3 scripts/harness-plan.py plan --all
python3 scripts/harness-plan.py run --names "Update offline" "Settings search"
```

After building an IPA, inspect it with standard tools:

```sh
unzip -l out/SpotiHoe-1.0.69.ipa
unzip -p out/SpotiHoe-1.0.69.ipa Payload/Spotify.app/Info.plist | plutil -p -
```

The results of these checks for this delivery are recorded in [docs/VALIDATION.md](docs/VALIDATION.md).

## Notes and limits

- `PIXIE=1` needs a known profile or successful discovery from the IPA. Spotify 9.2.6 has a checked-in profile; other builds fail closed if a patch site cannot be proven.
- `CLOVER=1` needs `cargo`, `rustc` and either the `aarch64-apple-ios` std or `rust-src` for build-std. Use `CLOVER=0` to omit it.
- `WIREGUARD=1` needs exactly Go 1.27.4 (`GOTOOLCHAIN=local`); use `WIREGUARD=0` if only another Go version is installed.
- The prebuilt IPA has no FLEX. It includes Pixie, Clover and WireGuard.
- `scripts/harness-plan.py` includes harnesses that need extra host tools (`ffmpeg`) or a macOS runtime that supports scene-lifecycle UIKit apps; see [docs/VALIDATION.md](docs/VALIDATION.md).
