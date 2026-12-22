# Admin panel UI/UX research and feature parity

Date: 2026-12-20. This pass focused on SpotiHoe's Mod Settings home (the admin panel) and a feature parity check against Chroma, Flytify, PwEevee, EeveeSpotifyReincarnated, Vitrine and Spotify-Taurus.

## Licence boundary

Chroma (`skopevoj/spoti.pw` working tree) and Spotify-Taurus are **PolyForm Strict 1.0.0**. Their code, assets and layouts were read for feature comparison only; none of their code or assets was copied or ported. Features from GPL-3.0 projects (Flytify, PwEevee, EeveeSpotifyReincarnated, Vitrine) can be ported with attribution; the dashboard below is an independent implementation adapted to SpotiHoe's page framework and search index rather than a copy of Flytify's larger replacement settings stack.

## Admin panel changes in 1.0.1

- **Dashboard header** (`App/ModDashboard.m` + a generic `customView` row in `Settings/SGModPage`): the Mod Settings home now opens with a brand row (SpotiHoe mark, version and What's New pill when the changelog has notes), followed by:
  - a hero card with the live counts (number of page rows, quick switches on, app version), a tappable look chip that switches between Redesigned and Native, Spotify/iOS status chips, and four real quick switches (`Hide ads`, `Hide upsells`, `Block telemetry`, `Control haptics`);
  - a two-column **Quick access** card grid for Appearance, Player, Lyrics, Audio effects, Playback & local files and Premium, ads & privacy, with each card's current value as a pill where it has one;
  - the existing six settings sections below the dashboard so every page and switch remains reachable and searchable exactly as before.
- **Subtitles** added to the top page rows (Appearance, Player, Lyrics, Audio effects, Playback & local files, Premium, ads & privacy, Mod) so the rows and cards explain what is inside.
- **Accessibility**: Dynamic Type fonts, VoiceOver labels and values for stats, chips and cards, Reduce Motion respected for card press animation, and single-column cards at accessibility text sizes or narrow widths.
- **What's New** opens from the dashboard pill when the current CHANGELOG section has notes.
- **Search** keeps SpotiHoe's existing indexed search (recents, deep results, keywords, dynamic visibility); the redesigned look still opens at the top with the search field pulled out of sight and the native look still shows the field above the dashboard.

Verified in the iPhone 17 / iOS 27.0 simulator with `harness/mod-settings` (`dashboard-check`, `search-controller`, `search-places`, `refactor-check`, `background-check`, `page-style-check`, `information-check`, `prompt-check`, `search-pull` in both looks) and screenshots in both looks.

## Other UI/UX changes

- **Alphabet index, Downloaded files and Wrapped banner** (1.0.5): ported from PwEevee (GPL-3.0) into SpotiHoe's existing framework. Alphabet index sits under Settings → Search & Library and works in both looks; Downloaded files sits under Playback & local files and exports/share Pixie and Lossless files; the redesigned Home shows a dismissible Wrapped banner under the header. No Chroma or Spotify-Taurus code or assets were copied (PolyForm Strict 1.0.0); their non-infrastructure features were re-audited and are already covered by the inherited Retrine base.

- **Third parity pass** (1.0.8): 54 built-in audio presets in eight groups with Surprise me (PwEevee, GPL-3.0), SessionProtection and CarPlay crash fixes (EeveeSpotifyReincarnated, GPL-3.0), Pixie engine reload/state mapping/native footer stacking, redesigned player Download lossless action, clean deep links, dynamic ad/upsell cohort flag kill, native fullscreen lyrics footer credits, and audit fixes.
- **Redesign bug-fix pass** (1.0.9): track-list rows follow the page field's fade to black; the minimized tab bar uses 48 pt Circle glass with relaxed spacing to the now playing card; Top Picks cap at 1.7× Spotify's card width; iPad player controls and lyric extras sit lower; Rounded square keeps the iPad capsule glass a rounded rectangle; album/playlist ⋯ menus open immediately from stored rows; one verified release title is enough for a unique exact-name artist match; and player title lookup falls back to the album's own artists for Apple Music animated covers.
- **Fade and ad-switch fix** (1.0.10): track-list rows stay in the field colour above the fade and darken to black toward the foot, refreshed on bounds changes while finger scrolling; toggling Spoof Premium, Hide ads or Hide upsells offers a Restart Spotify alert right away (with the Spoof Premium warning included).
- **Track list fade option** (1.0.11): **Track list fade** (default off) in Mod Settings → Albums → Tracks and Playlists → Tracks keeps album/playlist track lists flat when off; when on, rows paint the exact portion of the page field gradient they cover, so the fade is smooth across rows instead of per-row bands.

- **Second parity pass** (1.0.7): restored Vitrine's Pixie download entry points (redesigned artist header button, native artist action row, player Download rows, remote-download flags), local-file playback fallback through SLLocalPlayer with 9.2.6 local-playback support, PwEevee's Lyrics in the background and Genius meaning-marker toggle, lossless Share and Overwrite fix, Premium/privacy hooks (client-side getters, Siri radio fix, TrueShuffle, review-prompt block), Vitrine's toast timer and Made For You cover corners, and the SLDownloadToast crash/#1.0.6 device fixes (stats.fm badge hook, 9.2.6 progress rail, settings backup keys).

- **On-device fixes** (1.0.6): the alphabet index now follows the redesigned playlist's collapsing header foreground and pinned chips toolbar and stays visible at full height on the list; Spoof Premium's empty `subscription-view-service/v1/getpage` reply shows Spotify's error screen with Back instead of an endless spinner; the debug driver's `player.more` finds the redesigned `SGRMenuFront` button.

- **Premium spoofing follow-up** (1.0.5): the 9.2 attribute/remote-config request strip now covers `dataTaskWithRequest:completionHandler:` and `__NSURLSessionLocal` overrides and always reloads without validators; added EeveeSpotifyReincarnated's newer attributes (`product`, ad frequencies/formats, shuffle, logout guards), `GetPremiumPlanRow`/`GetYourPremiumBadge`/`GetPlanOverview` rewrites, `SPTCoreProductState` getter fallbacks, AdsPlatform `adsEnabled()` off, and the artist-page Liked Songs row.

- **Premium spoofing + AutoMix fixes** (1.0.4): playlist mixing attribute (`supports_playlist_mixing`), Premium Jam start button flag, nested remote-config flags, single-argument `setConfigurationProto:` support, product-state overrides for `mixing-tools`/`supports_playlist_mixing`/crossfade/gapless, and live AutoMix flag-forcer registration, ported from PwEevee (GPL-3.0).

- **stats.fm** (1.0.3): Mod Settings → Audio & playback → stats.fm, ported from PwEevee (GPL-3.0) with SpotiHoe keys (`spotihoe.statsfm.*`) and page styling. Optional, requires a public stats.fm username; player badge switch defaults on but only runs while connected.

- **App icon search** in the App icon page: a search field filters the alternate icons by label or identifier; Default stays pinned at the top. Adapted from PwEevee's icon picker search (GPL-3.0).
- **Clear cache** in Mod → Storage: shows the size of regenerable cache items (`Motion`, lock-screen `Lyrics` clips, `AutoEq`, cached `live-config.txt` and `AlbumCounts.plist`) and clears them after confirmation without touching settings, saved lyrics, covers, logos, translations or downloads. Adapted from PwEevee's Maintenance cache action (GPL-3.0).

- **Spotify Wrapped** action ported from PwEevee (GPL-3.0): opens `spotify:datastories:wrapped` through Spotify's link dispatcher, falls back to the system opener and then the native route, and explains the `spotify:datastories:wrapped` search route if Wrapped is not live for the account. Added to the Mod page links.
- Harness support restored for the lossless/Soulseek rows and extended with `dashboard-check`.

## Feature parity against the other projects

| Project | Notable features | Status in SpotiHoe |
|---|---|---|
| **Chroma** (PolyForm Strict; comparison only) | Word-by-word lyrics, translations, romanised/furigana, source picker, timing, RTL, lock screen lyrics styles | Present: `Shared/Lyrics`, `Shared/LyricsSources`, `Shared/LyricsTranslation`, `Shared/Lyrics/Romanise.m`, `Shared/LockScreenLyrics`, `Redesigned/Lyrics` |
| Chroma | Animated covers, hold-cover picker, artist/album logo editor, CD sliding from its case | Present: `Shared/AnimatedArtwork`, `Redesigned/CoverArt`, `Redesigned/Player/PlayerCoverCD.*`, `PlayerArtwork.x` |
| Chroma | Shaders behind the player and tab bar, built-in or shared on chroma.pw | Partial: Clover port supports Player, Lyrics and Lock Screen shaders; tab bar shader is explicitly unsupported by Clover import and no chroma.pw gallery/backend exists in SpotiHoe. Not copied. |
| Chroma | Music-app tab bar, mini player controls, Split Tabs | Present: `Redesigned/Navbar`, `Redesigned/NowPlayingBar`, `Shared/Navigation` |
| Chroma | EQ, bass, balance, headphone corrections, presets, speed, pitch, reverb | Present and expanded: `Shared/AudioEffects`, `Shared/Player/SpeedPitch.x` |
| Chroma | Podcasts in the redesign, episode pages, landscape player | Episode pages are covered by `Redesigned/Album/AlbumField.x`; landscape player/lyrics live in `Redesigned/Player/PlayerLandscape.x`. No separate Chroma code exists in its working tree to port. |
| Chroma | Ten UI languages | Intentionally not ported: SpotiHoe is English-only by requirement. |
| **Flytify** (GPL-3.0) | Mod Settings home with hero card, live stats, quick toggles, 2-column cards, sticky search pill, seal toggles, Done pill, restart banner | UX ported as SpotiHoe's dashboard (independent implementation on SpotiHoe's existing page, search, tile and switch system). Sticky search pill/seal toggles/Done pill/restart banner were not adopted because SpotiHoe already uses Spotify-style pages, glow switches, tiles and its own indexed search. |
| **PwEevee** (GPL-3.0) | Wrapped story | Ported to the Mod page with dispatcher, system/native fallbacks and instructions alert; 1.0.5 adds the dismissible redesigned Home banner. |
| PwEevee | Alphabet index on long playlists | Ported in 1.0.5 under Settings → Search & Library, with the look's accent colour. |
| PwEevee | Downloaded files browser and folder export | Ported in 1.0.5 under Playback & local files for `Documents/Pixie Exports` and `Documents/Lossless`. |
| PwEevee | stats.fm public profile stats | Ported in 1.0.3: optional public stats.fm profile page (no password/token, no requests until connected) plus optional current-track play count badge on the player. |
| PwEevee | Regular Spotify Mode (disable all tweaks, keep settings) | Not ported: SpotiHoe's `SGKeyStock` reset marker is not an all-hook gate, and a real gate needs an audit of every hook before it can be labelled safe. |
| PwEevee | Concerts, update channels/alerts, custom covers/edit info, audio effects, app icons, Pixie downloads, settings backup | Already present in SpotiHoe (custom covers/edit info, audio effects, 48 icons, Pixie, Backup) or intentionally absent (external update channels/alerts, concerts data). |
| **EeveeSpotifyReincarnated** (GPL-3.0) | Premium state behaviour, ad blocking, custom lyrics providers | Premium 9.2 plan surfaces, newer attributes, product-state fallbacks, AdsPlatform gate and Liked Songs row applied in 1.0.5 (`Shared/AdBlock/Premium.m`, `PremiumUI.m`, `PremiumHubs.x`); base `Shared/AdBlock` and 15 lyric sources remain. |
| **Vitrine / taurus-automix** (GPL-3.0) | Base project features (AutoMix, Clover, WireGuard, Pixie, SponsorBlock, SongDNA, lyric PiP/backgrounds, keyboard commands, lossless files/downloads) | Fully retained in 1.0.1; lossless/Soulseek downloads restored in the previous pass. |
| **Spotify-Taurus** (PolyForm Strict) | Chroma-derived glass UI and premium state | Excluded from reuse by licence. |

## Not ported and why

- Chroma/Taurus code or assets: licence (PolyForm Strict). Their feature list was re-read in 1.0.5; the non-infrastructure features are already present in the Retrine base, while chroma.pw usage telemetry and ten-language UI are intentionally excluded.
- Online shader gallery (chroma.pw): no such backend is part of SpotiHoe and Chroma's checker code cannot be reused.
- Clover tab bar shader: the Clover engine/import path in SpotiHoe rejects tab bar shaders; adding it is a shader-engine project of its own and untestable without a device.
- stats.fm, concerts and update channels: additional third-party accounts/services, intentionally avoided.
- Regular Spotify Mode: needs a complete hook-level disable audit before it is honest to offer.
