# Source project audit and feature matrix

Audit date: 2026-12-20. The seven projects in the parent workspace were inspected read-only: licenses, git history, versions, source layout, Spotify/iOS targets, build systems, feature directories, network endpoints and telemetry. None of the original project directories was modified.

## License audit

| Project | Version / HEAD | License | Reusable? |
|---|---|---|---|
| `Chroma` (working tree of `skopevoj/spoti.pw`, README title Chroma) | 0.22.0 · `031be5d` (2026-12-03) | **PolyForm Strict 1.0.0** since commit `f44abdf` (2026-09-23) | **No.** Noncommercial, no distribution; also has uncommitted local modifications and prebuilt `out/`/`kit/` artifacts that were not reused. |
| `Spotify-Taurus` | 0.60.1 · `b33f98b` (2026-10-15) | **PolyForm Strict 1.0.0** | **No.** Same restriction; not copied from. |
| `EeveeSpotifyReincarnated` | 7.5.1 · `f733e46` (2026-12-19) | GPL-3.0 | Yes, but a different product (Premium spoof + lyrics injection, no Liquid Glass UI). |
| `flytify` | 1.0.0-beta.15 · `044897e` (2026-12-18) | GPL-3.0 | Yes, but older and smaller than `taurus-automix`. |
| `PwEevee` | 3.6.2 · `24d0817` (2026-12-19) | GPL-3.0 (with CLA and third-party license notes) | Yes, but a combined EeveeSpotify package with its own update channel, stats.fm and settings model. |
| `vitrine` | 1.0.0-beta.21 · `4d77123` (2026-12-08), 811 commits | GPL-3.0 | Yes, direct ancestor of `taurus-automix`; fewer features. |
| `taurus-automix` (Retrine) | 1.0.2-beta.5 · `adf713a2` (2026-12-19), 1676 commits | GPL-3.0 | **Chosen base.** Newest, GPL-3.0, superset of Vitrine, builds successfully. |

Both `flytify` and `vitrine` fork from Vojtěch Škopek's `spoti.pw` at 0.21.1 (commit `c790445`, 2026-09-23), the last GPL-3.0 release before the PolyForm Strict change. `taurus-automix` is a fork of Vitrine and therefore carries the same GPL-3.0 lineage. SpotiHoe keeps the GPL-3.0 license and credits; see [CREDITS.md](../CREDITS.md).

## Feature matrix

Legend: ● present in source, ○ partial/optional, — absent. Cells come from directory/source inspection and each project's README, not from device testing. "Declared Spotify" is from each project's onboarding header or README.

| Area | Chroma | EeveeSpotifyReincarnated | flytify | PwEevee | Spotify-Taurus | vitrine | taurus-automix |
|---|---|---|---|---|---|---|---|
| License | PolyForm Strict | GPL-3.0 | GPL-3.0 | GPL-3.0 | PolyForm Strict | GPL-3.0 | GPL-3.0 |
| Declared Spotify | 9.2.4 docs | 9.2.2 README | 9.1.78 / 9.1.88 / 9.1.90 (9.1.92–9.2.6 likely) | 9.2.x family | 9.1.90 | 9.1.78 / 9.1.88 / 9.1.90 (9.2.0–9.2.4 likely) | 9.1.90 / 9.2.0 / 9.2.2 / 9.2.4 / 9.2.6 |
| Liquid Glass Redesigned UI + Native look | ● | — | ● | ● | ● | ● | ● |
| Redesigned player, queue, pages, navigation | ● | — | ● | ● | ● | ● | ● |
| Synced / word-by-word lyrics and lyric sources | ● | ● (4 providers) | ● | ● | ● | ● | ● |
| Lyrics translation / pronunciation / saved offline lyrics | ○ | — | ● | ● | ● | ● | ● |
| Audio effects (EQ, presets, AutoEq, crossfeed, reverb, live programs) | ● | — | ● | ● | ● | ● | ● |
| AutoMix | — | — | ● | ● | — | ● | ● |
| Clover WGSL shader port | — | — | — | — | — | — | ● |
| App-local WireGuard / proxy | — | — | — | — | — | — | ● |
| Pixie native downloads | — | — | — | ● | — | ● | ● |
| SponsorBlock | — | — | — | — | — | ● | ● |
| SongDNA | — | — | — | — | — | ● | ● |
| Lyrics Picture-in-Picture / lyric backgrounds | — | — | — | — | — | — | ● |
| Keyboard commands | — | — | — | — | — | ● | ● |
| Head gestures / AirPods | — | — | ● | ● | ● | ● | ● |
| Live Activity / app extensions | ● | — | ● | ● (extra extensions) | ● | ● | ● (Live Activity, Open in, Safari) |
| Local files / local lossless FLAC/ALAC playback | — | — | ● | ● | ● | ● | ● |
| Lossless downloads module | — | — | ● | ● | ● | ● | ● |
| Custom covers / Edit info | ● | — | ○ | ● | ○ | ● | ● |
| App icon picker / alternate icons | ● | — | ● | ● (47 icons) | ● | ● | ● (48 icons) |
| Settings export / import | — | — | — | ● | — | — | ● |
| Release/update check code | ○ | — | ● | ● (channels/alerts) | — | ● | ● (disabled in SpotiHoe) |
| stats.fm integration | — | — | — | ● | — | — | — |
| External app-source updater | — | — | — | — | — | — | ● (removed in SpotiHoe) |
| Non-English localizations in source | multi (README: 10 languages) | multi | multi | multi | multi | multi | multi (pruned to English in SpotiHoe) |

`Chroma` and `Spotify-Taurus` were not reused in any form because of their PolyForm Strict license.

## Why `taurus-automix` was chosen

1. **License:** GPL-3.0, unlike Chroma and Spotify-Taurus (PolyForm Strict).
2. **Newest and most complete:** 1.0.2-beta.5 at 2026-12-19 with 1676 commits; a direct descendant of Vitrine (811 commits) and a superset of its feature set.
3. **Broadest feature set:** adds AutoMix, Clover shader port, WireGuard, Pixie native downloads, SponsorBlock, SongDNA, lyric PiP/backgrounds, keyboard commands and more over Vitrine.
4. **Builds cleanly:** `THEOS=$HOME/theos env -u MAKELEVEL gmake -C tweak CLOVER=0` succeeded in a temporary copy, and later `CLOVER=1` succeeded with Rust installed. Vitrine's build attempt stopped only because its generated `SGFlagList.m` requires `scripts/extract-flags.py <ipa>`; it was not pursued because `taurus-automix` already included its features.
5. **Modern Spotify range:** declares 9.1.90 through 9.2.6 support with checked-in Pixie profiles and a primary target of 9.2.6.

## What SpotiHoe changed from `taurus-automix`

- Rebranded package, resource bundle, dylib, extension, preference namespace, app group and icons to SpotiHoe / D4RKIT.
- Pruned non-English localizations and the language picker row (English only).
- Kept the full inherited feature set, including lossless downloads and the optional Soulseek account page, Pixie native downloads, Clover shaders and WireGuard/proxy.
- Removed the app-source updater/gist, upstream repository links and the remote update checker (no update server).
- Restored the upstream WireGuard default (`WIREGUARD=1`) and built the supplied IPA for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`.
- Removed upstream GitHub workflows, release-please metadata, issue-translation scripts and non-English docs.
- Added the 1.0.1 Mod Settings dashboard (hero, live stats, quick switches, quick-access cards, page subtitles) and the Spotify Wrapped action; see [ui-ux.md](ui-ux.md).
- Added SpotiHoe documentation and validation reports.
- Added PwEevee's GPL-3.0 alphabet index, downloaded-files browser/export and redesigned Home Wrapped banner, plus EeveeSpotifyReincarnated's 9.2 Premium plan-endpoint, attribute and product-state fixes (1.0.5). Chroma/Spotify-Taurus code and assets were not reused; the PolyForm Strict projects were read for comparison only.
- 1.0.6 is the on-device pass on iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6: fixes the redesigned playlist alphabet index placement/refresh and the Spoof Premium plan-page spinner, and adds a small debug-driver fix; no new third-party code.
- 1.0.7 is a second parity pass from the same projects: restores Vitrine's GPL-3.0 Pixie download entry points (artist header and player menus), local-file fallback playback and fixes, PwEevee's GPL-3.0 Lyrics in the background, meaning markers and lossless Share action, EeveeSpotifyReincarnated's GPL-3.0 TrueShuffle/review-prompt hooks, plus on-device fixes found in the log-monitored E2E pass. No code or assets from Chroma or Spotify-Taurus were used.
- 1.0.8 adds PwEevee's GPL-3.0 54-preset audio effects catalogue with groups/Surprise me, EeveeSpotifyReincarnated's GPL-3.0 session-logout protection and CarPlay crash fix, Pixie reload/state/footer fixes and audit-driven correctness fixes. No code or assets from Chroma or Spotify-Taurus were used.
- 1.0.9 fixes the redesign track-list fade, minimized 48 pt Circle tab glass, iPad Top Picks/player layout, Rounded square capsule glass, page ⋯ menu caching, one-release artist artwork matching and album-artist title fallback for Apple Music animated covers.
- 1.0.10 corrects the fade direction of the track-list backdrop on scroll (1.0.9 had the ends swapped) and offers a Restart Spotify alert when toggling Spoof Premium, Hide ads or Hide upsells so the launch-time switches apply immediately.
- 1.0.11 turns the track-list fade into a default-off switch under Settings → Albums → Tracks and Playlists → Tracks, and fixes the per-row gradient shading so an enabled fade matches the page field smoothly.
- 1.0.12 ports PwEevee's Downloads page and artist concerts card, EeveeSpotifyReincarnated's local playlist downloads, ServerSidedReminder, extended ad/CMP/upsell suppression, OAuth expiry extender and URLSession download-task guard, and fixes the Lossless Downloads page header layout; see CHANGELOG.md.
- 1.0.13 ports Game Mode, Player title color, the AutoMix mixing pill, animated playlist covers and Device logs from taurus-3; see CHANGELOG.md.

## Not chosen and why

- **Chroma / Spotify-Taurus:** PolyForm Strict license forbids reuse and distribution.
- **EeveeSpotifyReincarnated:** GPL-3.0 but a different product (Premium spoof + lyrics injection for a different build layout), without the Liquid Glass redesign and player/audio feature set.
- **flytify:** GPL-3.0 and usable, but older (9.1.x targets) and lacks the newer additions in `taurus-automix`.
- **PwEevee:** GPL-3.0 but a hybrid EeveeSpotify package with its own update/alert channel, stats.fm and different settings model; not a clean standalone base and its README states 3.6.2 was not run on a device.
- **vitrine:** GPL-3.0 and the direct parent, but `taurus-automix` is newer and a superset.
