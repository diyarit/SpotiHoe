# Compatibility

SpotiHoe hooks Spotify's own classes and is built against a specific decrypted IPA. Spotify changes those classes between releases, so compatibility is limited to builds that have evidence behind them.

## Declared Spotify support

From `tweak/Sources/App/Onboarding/Onboarding.h` and `Makefile`:

| Item | Value |
|---|---|
| Made for / primary target | Spotify **9.2.6** (build 920602785) |
| Declared supported versions | **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6** |
| Likely-works versions | none declared |
| Pixie checked-in profiles | 9.1.90 (919002269), 9.2.0 (920002054), 9.2.2 (920202587), 9.2.4 (920402656), 9.2.6 (920602785) |

On versions outside the supported list, SpotiHoe warns without blocking launch. The mod hooks private Spotify classes, so any other version may build and then break.

## Supplied `SpotiHoe.ipa`

| Property | Value |
|---|---|
| Base app | Spotify **9.2.6**, build **920602785** (`com.spotify.client`) — the primary declared target |
| Minimum OS in base Info.plist | iOS 16.1 |
| Architecture | arm64 |
| Tweak version | SpotiHoe 1.0.69 |
| Build options | `PIXIE=1`, `WIREGUARD=1`, `CLOVER=1`, no FLEX |
| Extensions included | Live Activity, Open in SpotiHoe, Open in SpotiHoe Safari, App Group shim dylib |
| Pixie | Included: 9.2.6 profile applied, guarded Pixie companion added, `SpotifyAudioProbe.dylib` embedded |
| WireGuard | Included: `libsgwg.dylib` embedded and `SpotiHoeWireGuardTarget` set for 9.2.6; runtime feature starts off until configured |
| Clover shaders | Included in `spotihoe.dylib` |
| Signature | Ad-hoc / fakesigned; must be re-signed with your own certificate |

**Important:** Spotify 9.2.6 is within the declared supported range, and the source tree plus IPA build/packaging were verified. SpotiHoe 1.0.69 was interactively tested on a paired iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6 and a logged-in account using a debug/driver build of the same source (corrected album and playlist track-list fade on finger scroll, Restart Spotify alerts on the Premium/ad switches, Spoof Premium attribute/remote-config rewrites with Premium product state and Your Premium row, plus the earlier minimized Circle tab glass, album/playlist ⋯ menu timing, artist artwork one-release match, SOS album and player Apple motion clip and Mod Settings/search/library/player/lyrics passes); the signed release IPA was installed and launched. 1.0.9 finished the redesign bug-fix pass (fade, minimized Circle glass, iPad Top Picks/player layout, Rounded square capsule glass, page menu cache, artist and Apple motion artwork matching); 1.0.10 corrects the track-list fade direction and adds the restart alerts; 1.0.12 ports the full Pixie Downloads page, local playlist downloads and artist concert cards, plus the lossless page header fix the default-off Track list fade switch under Albums and Playlists settings and fixes per-row gradient shading. Features depending on external accounts/services and some hardware integrations remain unverified. 1.0.13 ports Game Mode, Player title color, the AutoMix mixing pill, animated playlist covers and Device logs from taurus-3. 1.0.69 adds end-to-end beat-matched AutoMix through Apple Music's `TransitionPlanner` and Spotify 9.2.6's core `AutomixAuto` engine. See [docs/VALIDATION.md](docs/VALIDATION.md).

## Platform floors

| Feature | Minimum |
|---|---|
| Native look | iOS 16.1+ (Spotify 9.1.78's own floor) |
| Redesigned UI (Liquid Glass) | iOS 26+ |
| Live Activity | iOS 17+ |
| WireGuard proxy routing | iOS 17+ |

On iOS 26+ the Redesigned UI uses Liquid Glass. Below iOS 26 it can be enabled only after an "Untested on iOS" warning, uses blur or legacy material, and falls back to the Native look on the next launch if it cannot start. The Native look is supported from iOS 16.1.

## Component compatibility

| Component | Status |
|---|---|
| Tweak (`CLOVER=0 WIREGUARD=0`) | Built successfully from source in the audit environment |
| Tweak (`CLOVER=1`, Clover shaders) | Built successfully with Rust stable and `rust-src`; included in the supplied IPA |
| Pixie native downloads (`PIXIE=1`) | Included in the supplied IPA on Spotify 9.2.6 using the checked-in primary profile. Supported profiles: 9.1.90, 9.2.0, 9.2.2, 9.2.4, 9.2.6; other builds require successful discovery at build time or stop with an error. |
| WireGuard / proxy (`WIREGUARD=1`) | Included in the supplied IPA for Spotify 9.2.6 (transport preflight matched the 9.2.6 executable hashes); requires exactly Go 1.27.4 when rebuilding |
| Open in SpotiHoe Safari extension | Included; needs its own App ID when signing |
| Live Activity extension | Included; needs its own App ID when signing |
| AutoMix beat-matched (Apple Music `TransitionPlanner`) | Working end-to-end on Spotify 9.2.6 (verified on iOS 27.3 across playlists and albums via version-guarded core `AutomixAuto` hooks). Other Spotify builds skip the core hooks cleanly and fall back to Spotify's native crossfade / dual-deck path. See [docs/automix-beatmatch.md](docs/automix-beatmatch.md). |
| `NO_PLUGINS=1` builds | Remove all app extensions, including Live Activity and Open in SpotiHoe |

## Bundle IDs

- Source builds and the supplied IPA keep Spotify's `com.spotify.client` unless `BUNDLE_ID` is set.
- Extension bundle IDs follow the app bundle ID: `com.spotify.client.liveactivity`, `com.spotify.client.openinspotihoe`, `com.spotify.client.openinspotihoesafari`.
- They must match the signing App ID for lock screen playback handoff; mismatches still run but tapping the lock screen player does nothing.
- A custom `BUNDLE_ID` installs alongside Spotify; `com.spotify.client` replaces/updates Spotify.

## Not verified

- No physical device, simulator run of the built IPA, or logged-in Spotify session was available at audit time.
- Upstream device-test claims for Pixie, WireGuard and other features were inherited from documentation and were not re-run here.
- Several UIKit host harnesses could not run in this environment (Xcode/macOS scene-lifecycle requirement), one simulator harness hit a CoreSimulator device/runtime mismatch, and one harness needs `ffmpeg`; details are in [docs/VALIDATION.md](docs/VALIDATION.md).
