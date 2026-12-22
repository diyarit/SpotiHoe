<p align="center"><img src="docs/icon.png" width="128" alt="SpotiHoe app icon"></p>

<h1 align="center">SpotiHoe</h1>

<p align="center">
  <strong>A Liquid Glass player, synced lyrics and audio tools for Spotify on iOS.</strong><br>
  A standalone GPL-3.0 Theos tweak by <strong>D4RKIT</strong>, injected into a decrypted Spotify IPA.
</p>

SpotiHoe is a rebranded, English-only and trimmed fork of **Retrine** (`taurus-automix` 1.0.2-beta.5), which descends from **Vitrine** and Vojtěch Škopek's **spoti.pw** at 0.21.1 (commit `c790445`, the last GPL-3.0 release). It is not affiliated with Spotify.

The tweak itself needs no sign-in, account or API key. Optional third-party features only contact their own services when you turn them on. SpotiHoe runs no telemetry and no update server.

## What is in this delivery

| File | What it is |
|---|---|
| `SpotiHoe.zip` | Complete source tree, build scripts, harnesses and documentation |
| `SpotiHoe.ipa` | Prebuilt arm64 IPA injected into Spotify **9.2.6** (build 920602785), the primary supported target. Built with Pixie downloads, Clover shaders and WireGuard/proxy included. Ad-hoc signed and ready to re-sign. Device-tested for the 1.0.69 feature set on an iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6, including beat-matched AutoMix; see [COMPATIBILITY.md](COMPATIBILITY.md) and [docs/VALIDATION.md](docs/VALIDATION.md). |

## Two looks

Choose a look under **Mod Settings → Redesigned UI**, then reopen Spotify. Hold **Home** in the tab bar, tap the first row in the side drawer, or scroll to the last row of Spotify's Settings to open Mod Settings.

| | Redesigned UI | Spotify's own look (Native) |
|---|---|---|
| Platform | iOS 26+ · Liquid Glass | iOS 16.1+ · Spotify's native screens |
| Navigation | Glass tab bar, search field and now playing bar, with Split Tabs | Switches to hide interface elements, glass header buttons |
| Browsing | A simpler Home, Search categories on tinted glass and one large Library title. Album, playlist and artist pages keep a ⋯ button in reach. | Choose a Home gradient, AMOLED mode and an accent colour. |
| Player | Apple Music–style lyrics, an optional Apple Music–style queue, black surfaces and a Spotify, Apple Music or custom accent | Keeps Spotify's player and navigation. |

The redesign turns off native-screen tweaks. Both looks share ad and privacy controls, lyrics sources, gestures, blocklists, vibrations, speed and pitch, the Live Activity, and the shared audio and playback tools.

The full feature inventory is in [FEATURES.md](FEATURES.md).

## Highlights

- **Lyrics**: Apple Music–style lyrics in the redesign, 16 lyrics sources, word-by-word timing where the source provides it, offline saved lyrics, pronunciation (Latin, Hangul, Romaji, Hiragana), translation with Apple Translate, Apple Intelligence or your own Gemini/OpenAI/Claude/Bing/Google/DeepL key, karaoke vocal lowering, lock screen lyrics and full-screen lock screen artwork.
- **Player**: still, fluid, animated, visualizer, black or photo backgrounds; Apple Music–style or Spotify queue; shuffle, repeat, sleep timer, AutoMix, speed and pitch, graphic EQ, presets, AutoEq headphone corrections, crossfeed, reverb and live programs.
- **Browsing**: redesigned Home, Search, Library, album, artist, playlist, profile, pages and navigation; 48 alternate app icons; custom fonts; tab bar organiser.
- **Blocking and privacy**: blocked artists and songs, ad and upsell hiding, Premium state spoofing, SponsorBlock for podcasts (off by default), listening stats stored on-device, telemetry blocking and shared-link tracking removal.
- **Local files and lossless**: play your own FLAC or ALAC files in place of Spotify's stream when title, length and sound match, or use **Lossless downloads** with an optional Soulseek account to search and download lossless files.
- **Live Activity**: current line, upcoming songs, queue and sleep timer on the lock screen and in the Dynamic Island (iOS 17+).
- **Extensions**: Live Activity widget and controls, **Open in SpotiHoe** share action and Safari extension, App Group shim for Spotify's widget and notification extensions.
- **Listening stats**: on-device listening history plus an optional **stats.fm** page that reads a public stats.fm profile (4 weeks, 6 months, all time, top tracks/artists, recent plays) and can show the playing track's stats.fm play count on the player cover. No password or token is stored; nothing contacts stats.fm until you connect a public username.
- **Admin dashboard**: Mod Settings opens with a hero card (live counts, look/Spotify/iOS chips, quick switches for ads, upsells, telemetry blocking and control haptics), a What's New pill, page subtitles and a two-column Quick access grid, with the full searchable settings list below.
- **Included build components**: Pixie native download manager (`PIXIE=1`), Clover shader port (`CLOVER=1`, needs Rust), app-local WireGuard/proxy (`WIREGUARD=1`, needs Go; off until configured). All three are included in the supplied IPA.

## Requirements

| Component | Supported versions |
|---|---|
| Spotify | SpotiHoe declares support for decrypted IPAs of **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4** and **9.2.6**. The supplied `SpotiHoe.ipa` was built from **9.2.6** (build 920602785), the primary target; 1.0.69 was tested on an iPhone 18 Pro (iOS 27.3) as noted above. |
| Redesign | **iOS 26+** |
| Native look | iOS 16.1+ |
| Live Activity | iOS 17+ |
| Pixie downloads | Spotify 9.1.90, 9.2.0, 9.2.2, 9.2.4 or 9.2.6; other builds require successful profile discovery at build time |
| WireGuard / proxy | Included; proxy routing needs iOS 17+ and the feature stays off until you configure and enable it |
| Build tools | Xcode with iPhoneOS 26+ SDK, Theos, `gmake`, `ldid`, `cyan`; Rust with `rust-src` for Clover; Go 1.27.4 for WireGuard |

See [COMPATIBILITY.md](COMPATIBILITY.md) for the exact compatibility and verification status.

## Build it yourself

Source builds need a decrypted Spotify IPA, Theos with an iPhoneOS 26+ SDK, Xcode, `gmake`, `ldid` and `cyan`. The default build includes Pixie, Clover and WireGuard: Rust with `rust-src` and the exact Go version pinned in `WireGuard/go.mod` (`1.27.4`) are required unless those components are turned off.

```sh
make release                 # Pixie, Clover and WireGuard included; output in out/
make release PIXIE=0         # without Pixie
make release CLOVER=0        # without Clover (no Rust needed)
make release WIREGUARD=0     # without WireGuard (no Go needed)
```

On a Mac, `make release` keeps Spotify's `com.spotify.client` bundle ID unless you pass `BUNDLE_ID=<your App ID>`. Full prerequisites, options and the exact command used for this delivery are in [BUILD.md](BUILD.md).

### Signing

The supplied `SpotiHoe.ipa` is ad-hoc signed and must be re-signed with your own certificate or Apple ID (SideStore, AltStore, Feather, RyukSign, Sideloadly or your own signer). Extension bundle IDs follow the app's bundle ID; if they do not match your signing App ID, the app still runs but tapping the lock screen player will not open it. Free Apple ID signatures last 7 days and limit how many App IDs and extensions you can register. See [BUILD.md](BUILD.md#signing) for details.

## English only

SpotiHoe ships one UI language: English. All non-English `.lproj` and browser-extension locale folders were removed, the language picker row was removed, and `SGLocalize` falls back to the single English string table. Korean text that remains in source comments or test fixtures is either matching data for Spotify's own localized titles, lyric samples, or test data; it is not UI copy.

## Privacy and optional services

- No SpotiHoe telemetry, analytics, crash reporting or update checks are built in. The upstream update checker is disabled (`SGUpdateURL = nil`).
- The tweak works without signing in anywhere. Spotify itself still needs an account, as usual.
- The optional **Soulseek account** page (for Lossless downloads) stores credentials in the iOS Keychain and only connects to Soulseek when you use that feature. Everything else works without it.
- Features that fetch external data contact third-party services only when you use or enable them: lyrics providers, Apple/iTunes metadata, SponsorBlock, translation providers (Apple Translate, Apple Intelligence, or your own keys), Soulseek for lossless downloads, an optional public stats.fm profile for the stats.fm page/play count, and similar lookups. Review the providers in [FEATURES.md](FEATURES.md).
- WireGuard/proxy is compiled in but starts off; it enables only after you import a profile or save a proxy, turn it on, and restart Spotify. It is not a device-wide or leak-proof VPN; see [docs/wireguard.md](docs/wireguard.md).
- Removed from the base: the app-source updater and its external gist, non-English localizations, the language picker row and the upstream release workflows.

## Documentation

- [BUILD.md](BUILD.md): prerequisites, build flags, IPA pipeline, signing, validation commands
- [FEATURES.md](FEATURES.md): complete feature list and optional external services
- [COMPATIBILITY.md](COMPATIBILITY.md): supported Spotify/iOS versions, build targets, known limits
- [CHANGELOG.md](CHANGELOG.md): SpotiHoe 1.0.8 changes
- [docs/VALIDATION.md](docs/VALIDATION.md): what was actually built and tested, and what was not
- [docs/feature-matrix.md](docs/feature-matrix.md): audit of the seven source projects and why `taurus-automix` was chosen
- [docs/ui-ux.md](docs/ui-ux.md): admin-panel research, feature parity against Chroma, Flytify, PwEevee and others
- [CREDITS.md](CREDITS.md): upstream projects, authors and licenses
- [docs/pixie.md](docs/pixie.md): Pixie native download manager details and limits
- [docs/wireguard.md](docs/wireguard.md): WireGuard/proxy design and limits
- [docs/automix-beatmatch.md](docs/automix-beatmatch.md): beat-matched AutoMix (Apple Music planner) design, Spotify 9.2.6 findings and current status
- [AGENTS.md](AGENTS.md): source layout and developer commands
- [LICENSE](LICENSE): GNU General Public License v3.0

## License

[GPL-3.0](LICENSE). SpotiHoe is free software: you can use, study, share and modify it under the GPL-3.0 terms. It is not affiliated with Spotify. The PolyForm Strict projects in the source audit were not copied from or used as a base; see [CREDITS.md](CREDITS.md) and [docs/feature-matrix.md](docs/feature-matrix.md).
