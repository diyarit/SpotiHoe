## [1.0.79] - 2027-01-02

### Fixes

- **Clover contrast** (`Shared/ShaderPort/SGShaderPortEngine.m`, `Redesigned/Kit/SGRField.m`, `Redesigned/Kit/SGRRestyle.m`, `Redesigned/Player/PlayerField.x`, `Redesigned/ShaderPort/SGRShaderPlayer.m`, `Redesigned/Player/PlayerTitle.x`, `Redesigned/Player/PlayerControls.x`): player ink reads the shader frame, including while the field is covered, and light shader fields such as brat draw the title, transport, bars and small text in dark ink so white chrome no longer disappears.
- **Settings switches** (`Settings/SGModPage.m`): tapping a switch row turns the feature on or off, the way Settings does.
- **Bottom clearance** (`Settings/SGPageStyle.m`, `Redesigned/Kit/SGRBarClearance.x`): iPad sidebars and top bars are not counted as bottom chrome, so settings and page lists can scroll clear of the mini player.
- **Player settings on a narrow phone** (`Redesigned/Player/PlayerSettings.m`): the five background names use a smaller segment type on an SE-width card, and the clip preview control reads Preview without a clip.

## [1.0.78] - 2027-01-01

### Fixes & Performance

- **Background battery drain & timer lifecycle fixes** (`Redesigned/Player/PlayerLyricsBackdrop.m`, `Redesigned/Player/PlayerMixing.x`, `Redesigned/Player/PlayerArtwork.x`, `Redesigned/Player/PlayerMotionView.inc`, `PlayerMotionViewPlayback.inc`, `Redesigned/Kit/SGRFlow.m`, `Redesigned/Kit/SGRRestyle.m`, `Redesigned/Player/PlayerVisualiser.m`, `Shared/Sing/SGSingCard.m`, `Shared/Downloads/DownloadsSettings.m`):
  - Stopped `SGRLyricsBackdropView`'s 10 Hz timer and `_shine` animation immediately on app/scene background, resign, and when the Now Playing sheet is minimized (`!SGRPlayerIsVisible()`), and guarded `SGKaraokeLinesKeptNotification` refreshes in background.
  - Stopped `PlayerMixing.x`'s `CADisplayLink` whenever AutoMix is off or the app/scene resigns or enters background.
  - Added direct resign/background lifecycle teardown, foreground-active self-guards, and coalescing tolerances across `SGRFlowLayer` (15 Hz), `SGRPlayerMotionView` (`_liveTimer` 15 Hz, plus synchronous pause on main thread), `SGSingCard` (30 Hz), `SGDownloadsPage` (1 Hz), and `SGRRestyle` backdrop ink timers.
  - Guarded `SGRPlayerArtworkWatcher`'s `playerStateDidReport:` on `coverActive()` so background player reports skip view binding and cover-spin refreshes.
  - Added a hard foreground-active lifecycle gate inside `SGRNeedSpectrumReader()` so the audio output reader is detached immediately in background.
- **Audio-thread spectrum SIMD & seqlock optimizations** (`Shared/Player/SGMusicSpectrum.x`, `Redesigned/Player/SGRSpectrum.m`):
  - Added an atomic `sg_appActive` background gate to `SGMusicSpectrum.x`'s render-notify callback so background audio skips resampling and FFT completely.
  - Replaced the 32-tap polyphase sinc resampler's modulo ring buffer with a mirrored contiguous ring buffer (`2 * kHeld`) and dual-accumulator 4-wide ARM64 NEON SIMD (`vfmaq_f32`), and replaced the 1,024-bin scalar band loop with precomputed bin slices summed via `vDSP_sve` and a single reciprocal (`1.0f / total`).
  - Replaced per-sample `memory_order_seq_cst` atomics inside `SGRSpectrum.m`'s waveform seqlock with relaxed sample accesses bracketed by release/acquire sequence counters and fences.

## [1.0.77] - 2027-01-01

### Added

- **Bundled Clover shaders** (`CloverShaders/`, `scripts/pipeline.sh`): bundled 229 shaders (163 Player, 39 Lyrics including Iris/Levels/Trace, 27 Lock Screen) and 77 fonts directly into IPA builds when `CLOVER=1`.

### Fixes & Performance

- **Volume Bar with Animated / Full-screen cover** (`Redesigned/Player/PlayerArtwork.x`): lowered `kCoverMinWidth` for `CoverArtCellImpl` covers and tracked `AccessibleCollectionView` / placeholder tilts in `SGRPlayerCoverList()` so enabling the Volume Bar no longer leaves the square cover visible over animated or full-screen fallback backgrounds.
- **Spotify Connect multi-device playback with AutoMix & Game Mode** (`Shared/AutoMix/AutoMixRuntime.m`, `AutoMix.x`, `Redesigned/Player/PlayerMotionViewPlayback.inc`, `Kit/SGRAnimatedCovers.m`, `Kit/SGRHeaderClip.m`, `Playlist/PlaylistMotion.m`): gated AutoMix on `SGPlayerPlaybackIsLocal()` and disarmed cleanly without touching preferences, seeking, or reordering remote Connect queues; stripped audio tracks and disabled external playback on muted animated artwork `AVQueuePlayer`s so opening the player on a controlling device with Game Mode off no longer pauses the host device.
- **Album download loading & queued icons** (`Redesigned/Album/AlbumRows.x`, `Redesigned/Kit/SGRDownload.m`): translated the live `Components.UI.DownloadIcon` view in front of the track title instead of a static bitmap snapshot so album download animations play like playlists and queued icons stay in native proportion from download start; initialized `SGRDownloadGlyph` ring geometry in `initWithFrame:`.
- **Clover thermal throttling & memory leak fixes** (`Shared/ShaderPort/SGShaderPortEngine.m`, `SGPortRenderer.m`, `SGPortLockScreen.m`, `SGShaderPortClip.m`, `SGShaderPortStore.m`): added thermal-state throttling (30 fps / 1.5× under Fair, full stand-down under Serious/Critical), capped ProMotion display link rate to shader fps (≤ 60 Hz) and ambient render scale to 2×, broke the `CADisplayLink` retain cycle with a weak proxy, flushed `CVMetalTextureCache`, released CoreVideo/CoreMotion resources in `dealloc`, shared a single `MTLCommandQueue`, purged transient VRAM targets on stop/memory warning, and lazy-loaded shader MSL sources.

## [1.0.76] - 2026-12-31

### Fixes

- **Beat-matched AutoMix natural transitions** (`Shared/AutoMix/AutoMixRuntime.m`): updated `sg_lastPosition`/`sg_lastDuration` on player reports and extrapolated the outgoing track's elapsed position before `earlySkip` checks so natural transitions no longer false-trigger skip holds or seek the incoming track back to `0:00`; also preserved deferred core pipeline nudges for pre-planned upcoming pairs (`future[0]|future[1]`).
- **AutoMix progress-bar transition indicators** (`Redesigned/Player/PlayerMix.x`, `Shared/AutoMix/SGTransitionFacts.m`): anchored outgoing transition bands when Spotify's core `AutomixAuto` shrinks `state.duration` to `outStart`, re-laid out sliders when `state.duration` updates on reports, preferred timed Apple beat-matched facts over untimed native cuepoint facts, and enabled timed Apple beat-matched transitions on the cover stage.

## [1.0.75] - 2026-12-30

### Added

- **Live Lock Screen style preview** (`Shared/AnimatedArtwork/AnimatedArtworkSettings.m`): interactive preview card at the top of Lock Screen Styles (iOS 26+) showing Fill, Colourful (live-updating cover size), Lyrics, Canvas, and Default styles; tap to cycle enabled styles.
- **Customizable Dashboard quick toggles** (`App/ModDashboard.m`, `App/About/Backup.m`): pick and reorder quick-toggle chips on the Taurus dashboard hero card (`Hide ads`, `Hide upsells`, `Block telemetry`, `Spoof Premium`, `Control haptics`, `AutoMix`, `Game mode`, `Live Activity`) with live height resizing and backup support.
- **Last 30 Days shareable Recap with real artwork** (`Shared/ListeningStats/SGRecap.h`, `SGRecap.m`, `SGTopCharts.h`, `SGTopCharts.m`, `RecapStory.m`): added a Last 30 Days story recap with real artist portraits, album/track covers, 3-cover collage, ambient artwork backdrop, dominant-color gradient tinting, and frosted Top 5 thumbnails (all included in 9:16 Share PNG exports).
- **Smooth animated playlist cover crossfade** (`Redesigned/Playlist/PlaylistMotion.m`): added 0.25 s opacity fade on animated cover reveal and clear, muted `AVQueuePlayer`, and cleaned up layer detachment in `-dealloc`.

### Fixes & Performance

- **Tab bar scroll hang** (`Redesigned/Navbar/TabBar.x`): scaled minimized 48 pt tab platters via `transform` (with inverse-scaled inner button) instead of mutating `platter.bounds` inside `layoutSubviews`, eliminating the 1,090× iOS 26/27 `_UICornerProvider` Swift Observation feedback loop and 181–258 ms Home scroll hang.
- **Dropped Home sections** (`Redesigned/Home/HomeSections.x`): replaced `absoluteDimension:0` with `0.001` and collapsed/hid dropped section attributes to zero height, eliminating 29× `CollectionViewCore` invalid-dimension errors.
- **Home Top Picks & spacing** (`Redesigned/Home/HomeWrapped.m`, `HomeHeader.x`, `HomeTopPicks.x`): removed the injected Spotify Wrapped banner and its top-inset void, added clean +8 pt header breathing room, and fixed 2-line and 3-line Album/Single cards so the bold title always leads over `"Album • Artist"`.
- **Premium badge accent color** (`Shared/AdBlock/Premium.m`): switched the `Taurus` plan pill/row/overview color from hardcoded `#FFD2D7` to `#1ED760` so the live accent system tints it to the active accent color.
- **CoreHaptics & artwork crash hardening** (`Shared/Haptics/MusicHaptics.x`, `Shared/AnimatedArtwork/SGFillClip.m`, `SGFluidClip.m`, `LockScreenMotion.x`, `Shared/ListeningStats/RecapStory.m`): guarded CoreHaptics `stopRumble`/player calls with `!sg_engineRunning` and `@try/@catch` to prevent uncaught `NSException` aborts, guarded zero-sized/non-finite bitmap inputs, added missing `SGLockArtworkFill` metadata upgrade check, and guarded empty recap cards / nil streak dates.
- **Harness compatibility** (`harness/home-header/stubs.m`, `harness/mod-settings/stubs.m`, `harness/adblock/offline-check.m`): synced stubs and assertions with the updated sources.

## [1.0.74] - 2026-12-24

### Fixes

- **Bottom strip and frozen touches** (`Redesigned/Kit/SGRBarClearance.x`, `Settings/SGPageStyle.m`): Home, playlist, album, artist, library, search, and settings lists stay the height of the window. The last row scrolls clear of the visible now playing card and tab bar. A hidden card no longer shortens the page, and the list frame is left alone so a layout pass cannot stall the screen.

### Verification

- Release IPA `out/SpotiHoe-1.0.74-sideload.ipa` (no Flex), SHA-256 `de7cfcc895a0876495a6df8377bdceadd32f29d7e8e24eb0ca71332f059587a6`. Sideloaded on the iPhone 18 Pro. The bottom black strip is gone and the screen responds.

## [1.0.73] - 2026-12-24

### Fixes

- **AutoMix skip** (`Shared/AutoMix/AutoMixRuntime.m`, `SGAppleAutoMixCore.m`): a skip well before the mix window holds the saved transition off the song that lands, and that song starts from the beginning when it did not land there. A handoff at the end of the song still mixes.
- **AutoMix tempo** (`Shared/AutoMix/SGAppleAutoMixMetadata.m`): Apple speed automation stays within 6% of the song's own tempo, so a relaxed track is not raced.
- **Bar clearance** (`Redesigned/Kit/SGRBarClearance.x`, `Settings/SGPageStyle.m`): Home, playlist, album, artist, library, search, and settings lists, including Downloads, end 12 points above the now playing card and tab bar.

## [1.0.71] - 2026-12-24

### Fixes

- **Mod Settings brand icon** (`Settings/SGModPage.m`): the green SpotiHoe tile on the Mod Settings header is no longer clipped at the top-left by the inset grouped row's corner.

## [1.0.70] - 2026-12-24

Sideload build of the current tree after the 1.0.69 AutoMix work.

### Fixes

- **Page zoom on iOS 27** (`Redesigned/Navigation/PageZoom.m`): destination chrome is taken from `UIKit.NavigationBarPlatterContainer`, including a shared container that also holds the outgoing page. A transition that ends without its animation completion restores the chrome.
- **Navigation bar content view** (`Redesigned/Pages/PageBar.m`, `PageAppearance.x`): iOS 27's `UIKit.NavigationBarContentView` is laid out with the existing bar content view.
- **Game Mode audio policy** (`Shared/GameMode/GameMode.m`): the policy sentence is a full-width subtitle, so the Audio policy title is no longer squeezed beside it.

### Verification

- Player harness rebuild is clean. AutoMix facts and the Player AutoMix UI harness pass. On an iPhone 18 Pro, AutoMix reported Tier 1 Apple beat-matched during Home playback, and Rein Me In reported offline downloaded.

## [1.0.69] - 2026-12-22

Beat-matched AutoMix using Apple Music's `TransitionPlanner` integrated directly into Spotify 9.2.6's core `AutomixAuto` engine. Technical write-up and verification details: [docs/automix-beatmatch.md](docs/automix-beatmatch.md); session summary: [HANDOFF.md](HANDOFF.md).

### Features and improvements

- **Spotify 9.2.6 core `AutomixAuto` bridge** (`Shared/AutoMix/SGAppleAutoMixCore.m`): hooks four version-verified vtable slots (`0x10defc918` enable predicate, `0x10dee48d8` Context `+0x68` state, `0x10dee49e0` Context `+0x170` transition map, `0x10defccc0` legacy `Automix` bypass) with `slide + expected_VA` guards, rollback on error, and per-thread synthetic transition map construction. Unsupported Spotify versions skip all core patches cleanly and degrade to Dual-Deck / Crossfade.
- **Apple Music planner bridge** (`Shared/AutoMix/SGAppleAutoMixPlanner.swift`, `tweak/Support/SonicKitInterface.swift`, `tweak/Makefile`): weak-links `_SonicKit_MusicKit` and runs `TransitionPlanner` on a serial queue from Apple Music catalog analyses.
- **Improved transition math, curves, and tempo stretching** (`Shared/AutoMix/SGAppleAutoMixMetadata.m`): fixes wall-clock overlap calculation (`overlapMs = outDurationMs`), extracts time-varying relative `ts_rate` speed automation with a smooth 5-step ramp back to `1.0x`, subdivides non-linear Apple curves (`exponential`, `logarithmic`, `sCurve`, `equalPower`, `hold`) into piecewise-linear segments, validates/clamps against Spotify track durations, and adds `flexAnalysis.visualTempo` BPM fallback.
- **Improved Apple catalog matching & disk caching** (`Shared/AnimatedArtwork/SGMotionCatalog.m`, `Shared/AutoMix/SGAppleAutoMix.m`): resolves Spotify ISRCs via `SGSpotifyISRC`, fetches inlined `audio-analysis`/`flexml-analysis` in a single request across device/US storefronts, ranks candidates by title/artist/version-tag alignment/duration/beat-grid presence, coalesces in-flight lookups, and persists analyses to disk (`Caches/SpotiHoe/AutoMix/apple-analyses.plist`).
- **Multi-track runtime orchestration** (`Shared/AutoMix/AutoMixRuntime.m`, `AutoMix.x`): pre-plans two pairs ahead, safely nudges Spotify's core pipeline in-place when newly planned pairs are not yet injected, accounts for Spotify's trimmed `state.duration` in `SGAutoMixMixWindow` and preview seek, and removes obsolete ESP wire-patching and diagnostic probe hacks.
- **Flat RCS remote-config patch** (`Shared/AutoMix/AutoMixModel.m`): recognises flat repeated-field-1 RCS configurations as well as UCS wrappers and sets AutoMix/crossfade flags.

### Device verification

- iPhone 18 Pro (iOS 27.3), Spotify 9.2.6, free account + Spoof Premium:
  - Verified live beat-matched transitions with tempo stretching on **Today's Top Hits** (`Stop The Wedding!` 66 BPM -> `Housewife` 133 BPM: `4.927 s` overlap @ `1.0989x`, landing on `inStart = 4.555 s`, plus consecutive Track 2 -> Track 3 pre-injection and transition).
  - Verified live beat-matched transition on **Dua Lipa — Future Nostalgia** album (`Future Nostalgia` 114 BPM -> `Don't Start Now` 123 BPM: `6.255 s` overlap @ `0.9281x`, landing on `inStart = 6.065 s`, with Track 2 -> Track 3 pre-injected).
  - Verified Mod Settings Style switching (Beat-matched <-> Crossfade), AutoMix Off/On restore, and rapid next-track skipping with zero crashes (`87` core injections).

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, `sh harness/automix/check.sh` (including 16 `appleplan-check` and 50 `runtime-check` assertions), `python3 -m unittest discover -s scripts -p 'test_*.py'`, and clean release (`SG_DRIVER=0`) + debug (`SG_DRIVER=1`) builds.

## [1.0.13] - 2026-12-21

Feature pass porting five taurus-3 additions: Game Mode, Player title color, the AutoMix mixing pill, animated playlist covers and Device logs.

### Features and ports

- **Game Mode** (`Shared/GameMode`, from taurus-3): Mod Settings → Audio & playback → Game Mode. Requests `Mix With Others`, removes ducking, keeps remote-control commands and the now-playing playback rate alive, and reapplies the session when an interruption ends. It only adjusts Spotify's own audio-session request and does not override iOS or an exclusive game.
- **Player title color** (`Shared/PlayerTitleColor`, from taurus-3): Player → Player title color. Pick a solid title color or one of eleven animated gradient finishes (Rainbow, Neon Flow, Ocean, Sunset, Aurora, Fire, Ice, Candy, Gold, Emerald, Cyber). Applies to the full player's title and the redesigned mini-player title under either look, and updates live when the setting changes.
- **AutoMix mixing pill** (`Redesigned/Player/PlayerMixing.x`, from taurus-3/PwEevee): a glass capsule under the player header naming the incoming song with a hairline progress rail during the AutoMix/crossfade window. It hides while the player is transitioning or the lyrics/queue overlay is open, and hangs in the player's own view so Spotify's header-row moves do not carry it away.
- **Animated playlist cover** (`Redesigned/Playlist/PlaylistMotion.m`, `PlaylistHeader.x`, `PlaylistSettings.m`, from taurus-3): the redesigned playlist header shows the playing track's Canvas or supported animated artwork while a playlist is open. Switched on by default under Playlists → Cover → Animated playlist cover; respects Reduce Motion, Low Power Mode, background/inactive state and window visibility, and pauses while the hero is hidden in Card cover layout.
- **Device logs** (`Core/SGLog.m`, `App/About/DeviceLogs.m`, from taurus-3/PwEevee): SGLog lines are kept in a bounded 256 KB rotating diagnostics file under Application Support/SpotiHoe, written off the main thread; Mod → Device logs shows the recent lines with Copy, Share and Refresh. The release path resolves the writer at run time so harnesses that compile SGLog users without `SGLog.m` still link.
- **Harness stubs** updated for the new Mod rows (`Game Mode`, `Player title color`, `Device logs`) and the earlier Downloads page.

### Fixes

- **Playlist motion visibility**: adding the AVPlayerLayer as a sublayer of the hero's `UIImageView` let the image draw over it on iOS 27; the layer now sits on the hero view above the picture. It also hides and pauses when the hero switches to Spotify's square (`squareOnly`) in Card cover layout.

### Device verification

- iPhone 18 Pro (iOS 27.3), Spotify 9.2.6, debug build with FLEX + phone driver:
  - **Game Mode**: Audio & playback row and page render; toggling writes `spotihoe.gamemode` and applies the session without errors.
  - **Device logs**: Mod → Device logs lists the persisted launch lines; Copy produces the “Logs copied” alert; Refresh on appearance works.
  - **Player title color**: Player page row opens the color/effect page; Neon Flow renders a live blue-purple-pink gradient title in the player; solid red renders after a track change.
  - **Animated playlist cover**: opening “My Shazam Tracks” displays the playing track's 3:4 Canvas across the hero (real device captures 1 s apart differ across 61% of the hero pixels); switching the setting off leaves the cover static and logs no motion walk.
  - **AutoMix mixing pill**: with AutoMix on and a 6 s blend, seeking into the transition shows the “Mixing into Low” capsule under the header and the next track blends in; no crash on open/close or overlay toggles.
  - **Release check**: signed 1.0.13 release IPA validated and installed after the debug pass.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py` (4,247 keys), `scripts/check-repo-rules.py`, 119 script tests, `Settings search`, `Update offline`, `AutoMix facts`, `prefs` (including logging), `driver/command-check`, `audio-quality-report`, `appearance-page/rows-check`, `now-playing-bar` check, `playlist/build.sh` and `mod-settings/build.sh` pass.

## [1.0.12] - 2026-12-21

Fourth project-parity pass across PwEevee, EeveeSpotifyReincarnated, flytify and Vitrine, plus an on-device E2E pass with a dedicated log-monitoring agent.

### Features and ports

- **Downloads page** (Mod Settings → Playback & local files → Downloads; ported from PwEevee's `Shared/Downloads`, GPL-3.0, adapted to SpotiHoe's bundled Pixie companion exports): availability card, download current track/album, check and cancel, request mode and quota/license checks, offline device slots, offline library browser, Ogg export format, auto-like downloads, Download status journal page, Diagnostics toggle, Send log, Reset log, engine version and Reload downloads engine, plus rows for SpotiHoe's Lossless downloads and Downloaded files. Companion exports used by the bridge are now exported for runtime lookup.
- **Local playlist downloads** (from EeveeSpotifyReincarnated's `ServerSidedReminder`, GPL-3.0): switch under Downloads; when on Spotify's playlist download button is mirrored in the redesigned header and the account attributes claim offline only when no offline value exists; when off the button is hidden in both looks. Tapping the button without Pixie or Spoof Premium explains the server-sided limit and offers Download local playlist; server-sided Very high quality rows explain the limit instead of dead-ending.
- **Artist concerts** (from PwEevee's `Shared/Concerts` and `Redesigned/Artist/ArtistConcerts.m`, GPL-3.0): upcoming shows from Songkick's public pages on the redesigned artist header under the buttons, with a full list sheet, ticket links and the **Upcoming concerts** switch on the Artists page. Shared header gained the optional `showCard:` slot.
- **Ad/upsell and session hardening** from EeveeSpotifyReincarnated (GPL-3.0): extended ad service suppression targets, CMP fullscreen/modal/bottom-sheet/banner and upsell-element hide-in-place fallbacks (own-method guarded), `enable_has_lyrics_check_bypass` remote-config rule, periodic OAuth expiry extender, safe URLSession task-request getters (AVFoundation download-task guard replaced direct request access), and the extra `x-client-id`/`time-zone` spclient headers.
- **Audio pipeline stability** (from PwEevee, GPL-3.0, issue #25): a source render error now zero-fills the rest of the slice and returns `noErr` instead of failing the output callback.

### Fixes

- **Lossless Downloads page header**: the header's layout guard checked only its width, which UIKit had already stretched to the table width, so the frame stayed zero-height and the Soulseek search, Overwrite Official Song switch and library totals were invisible. The guard now checks height as well; verified on device with the header laid out.

### Device verification

- iPhone 18 Pro (`D Pro`, iOS 27.3), Spotify 9.2.6, debug build with FLEX + phone driver, dedicated log-monitoring agent:
  - **Downloads**: Downloads page card/rows opened; Pixie Check current track reported `not_downloaded (0)` then after Download current track reported `downloaded (3)`; offline lyrics saved for the track (`57 lines from BiniLyrics`); Offline library modal listed the downloaded artist/track; Download status, quota/license check (4 of 5 device slots free, local quota 1/1000000), Reload downloads engine, Diagnostics switch, Ogg format and auto-like switches, local playlist switch on/off and Downloaded files/Lossless downloads pages all worked.
  - **Local playlist**: download button hidden in the redesigned playlist header when off and visible when on; preference persisted.
  - **Concerts**: artist header pass queried Songkick with no errors (Tyler, The Creator returned 0 upcoming); the Artists page shows the Upcoming concerts switch.
  - **Lyrics**: player and lyrics page displayed 56 synced lines, track skip loaded 49 lines for the next track from BiniLyrics; offline lyrics saved during a Pixie download.
  - **Canvases / animated covers / lock screen artwork**: motion clip downloaded/kept from Canvas (`cnvs.mp4`) and cut for the lock screen as 3:4; next-track clip prefetched; animated covers everywhere setting remained on.
  - **Live Activity**: enabled at launch, cover fetched, `liveactivity.action repeat` changed Spotify's repeat mode; push action handled.
  - **Local files**: Local files page, Local Library page and Import audio files picker opened cleanly.
  - **Playback/UX**: play, pause, next, seek, speed 1.25/1.0, Sing on/off, player open/close, redesigned player ⋯ menu and queue, Audio effects presets (Bass boost applied, DSP engine started), background/foreground app switch and two app restarts all completed without hook failures, exceptions, constraint errors or crashes. No error lines in the app log ring after filtering known debug sampler/driver noise.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, 119 script tests, `harness/adblock/build.sh` (extended fixtures/gates for the new ad services and local-playlist offline attribute), `Settings search`, `Update offline` and `AutoMix facts` pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

# Changelog

## [1.0.11] - 2026-12-21

Track-list fade is now off by default and can be switched on in Settings.

### Fixes

- **Track list fade**: each row in the fade zone now paints only the part of the page field's gradient it covers, instead of running the whole colour-to-black ramp inside every row. When the fade is on, rows match the page field across hairlines and gaps; when off, rows stay a flat colour.
- **Track list fade switch**: **Track list fade** is in Mod Settings → Albums → Tracks and Playlists → Tracks. It is off by default; turn it on (restart Spotify) to restore the fade to black on album and playlist track lists.

### Device verification

- iPhone 18 Pro (iOS 27.3), Spotify 9.2.6: album and playlist settings pages show the Track list fade switch; with it off the album track list scrolled flat to the foot, and with it on the fade ran smoothly from the field colour to black with no per-row bands.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py` and the release build checks pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

## [1.0.10] - 2026-12-21

Follow-up fixes for the 1.0.9 redesign pass: the track-list fade direction and applying the Premium/ad switches on restart.

### Fixes

- **Track list fade**: rows above the page field's fade now keep the field colour and rows toward the foot darken to black. The 1.0.9 gradient tested the two ends backwards, so playlist and album track lists went dark at the top and coloured at the bottom. Scroll updates now also fire on bounds changes, keeping the fade aligned during finger scrolling.
- **Premium & ad switches**: toggling **Spoof Premium**, **Hide ads** or **Hide upsells** now offers a Restart Spotify alert (Later / Restart now) right where it is switched, so the launch-time hooks take effect straight away; Spoof Premium's warning is shown in the same alert. With Spoof Premium on, the account attributes and remote config are rewritten to Premium (the side drawer shows **Your Premium** with the SpotiHoe badge), while Hide ads/Hide upsells keep the extra request and feed filtering.

### Device verification

- iPhone 18 Pro (iOS 27.3), Spotify 9.2.6: fixed album and playlist lists scrolled by finger kept the field colour above the fade and darkened smoothly toward the foot; toggling Hide ads and Spoof Premium showed the Restart Spotify alert and saved the preference; after relaunch with Spoof Premium on, the attributes/remote-config rewrites ran and the side drawer showed Your Premium.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, `harness/adblock/settings-check.sh` (updated for the restart alerts) and the release build checks pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

## [1.0.9] - 2026-12-21

Bug-fix pass for the redesigned UI: track-list fade, minimized Circle glass, iPad layout, cover corners, page menu speed and Apple Music motion artwork.

### Fixes

- **Track list fade**: playlist and album track rows now paint the page field's fade to black, aligned to the window and refreshed while scrolling, instead of a flat row colour.
- **Minimized tab bar**: the minimized single-tab glass uses UIKit's 48 pt Circle variant (centred in its 104 pt bar), so the circles and the now playing card relax with spacing; expanding restores the 62 pt split circle and row. Works with split tabs set apart on the right too.
- **iPad layout**: Top Picks cards cap at 1.7× Spotify's native card width; fullscreen player controls, lyrics Translate/Sing and the ⋯ row sit lower, with the wide lyrics column extended to the safe area.
- **iPad capsule cover**: choosing Rounded square keeps the Liquid Glass capsule a rounded rectangle (24 pt) with the cover's 8 pt corners inside it instead of a circle.
- **Album & playlist menus**: a page's ⋯ sheet opens at once with the stored rows from its previous sheet, then swaps in the live rows; picking a stored row waits for the live sheet. Player and quick menus keep their existing flow.
- **Artist animated artwork**: one verified release title is enough when only one exact-name artist matches (two still vote where an artist page has them); the lookup no longer waits for a second matching title.
- **Apple Music animated covers in the player**: title lookup retries with the album's own artists when a song's credits differ (features, remixes, multiple artists), and the player reuses the verified Apple animated artwork.

### Device verification

- iPhone 18 Pro (iOS 27.3), Spotify 9.2.6: album and playlist track-list fade scrolled; minimized bar 48×48 circles at 28 pt inset with 15 pt gaps to the card, expanding restores the 360/62 pt platters; album and playlist ⋯ menus opened in 0.01 s with rows read in 0–1 ms; SZA artist page accepted 1 verified release (SOS) and matched Apple artist 605800394; SOS album animated cover and player motion played through the Apple Music clip.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, 119 script tests, `harness/tabbar/bar-check.sh`, `harness/artist-artwork/build.sh`, `harness/motion/build.sh`, `harness/now-playing-bar/check.sh`, system-menu stored-rows scenarios and player iPad adaptive checks pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

## [1.0.8] - 2026-12-21

Third project-parity pass: missed features from PwEevee/Vitrine/EeveeSpotifyReincarnated/flytify and fixes from a fresh audit plus phone log monitoring.

### Features and ports

- **54 built-in audio presets in 8 groups** (ported from PwEevee, GPL-3.0): Bass, Vocals, Warmth, Space, Loudness, Headphones, Lo-fi and Fun, with **Surprise me**, keeping SpotiHoe's seven stable factory identifiers and its preset share/import support.
- **Session logout protection** (ported from EeveeSpotifyReincarnated, GPL-3.0): blocks automated auth/session logout and destroy paths, legacy login-controller logout and Ably revocation/product-state frames while Spoof Premium is on; extends OAuth token expiry and allows a user-initiated logout briefly.
- **Pixie download polish**: the companion engine reloads at launch if a signer dropped its load command (`RTLD_GLOBAL`); offline states map waiting/downloading correctly; the native player footer stacks Pixie's Download and Lossless's Download lossless rows; the redesigned player menu also has **Download lossless**.
- **Even more parity**: CarPlay crash-prevention hooks (Eevee), dynamic server cohort ad/upsell flag kill and native lyrics-share flags in Premium remote config, `firebaselogging-pa.googleapis.com` telemetry host, share links cleaned for other apps' deep links and archived-URL pasteboard data, fullscreen native lyrics footer credit links, automatic-translation gates visible in Native look, legacy lock-screen translation settings redirect, local-file fallback playback stopping when Spotify resumes and not pruning imports when Documents cannot open, lossless toast text/timer fixes, and Lyrics-in-the-background hidden behind Visualizer/Pure Black/Photo.

### Fixes

- Spotify's ad/upsell view fallback now hides views in place instead of detaching constraint-managed views (`AdServices.x`), avoiding `NSLayoutConstraint` exceptions on attach.
- Pixie's state reader mapping and native footer collision corrected; test E2E verified both rows in the Native player menu and the Download lossless action sheet in Redesigned.

### Device verification

- Log-monitoring agent watched the debug build through the E2E pass (40/40 driver polls reachable, 546 unique log lines, zero errors/exceptions/crashes/timeouts/stuck loaders; two observed restarts were the test driver's own). The final debug build was exercised across Settings (Audio presets groups, Lock screen, Player, Playback & local files), artist download picker, redesigned player menu download/lossless action sheet, native artist download button and native player download/lossless rows; no error logs.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, 119 script tests, `harness/adblock/build.sh`, Mod Settings harness build, `AutoMix facts`, `Settings search`, `Update offline` pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

## [1.0.7] - 2026-12-21

Second project-parity pass and on-device testing fixes.

### Features and ports

- **Pixie download entry points** (restored from Vitrine, GPL-3.0): a download button on the redesigned artist header and Spotify's native artist action row opens Pixie's artist download picker; the redesigned and native player ⋯ menus now include Pixie's **Download** row (shows Downloading…/Downloaded and starts the track download through the companion's exported `SAPDownloadTrack`/`SAPReadTrackOfflineState`); and Pixie's remote-download flags are forced on when the companion is present. Verified on device: SZA artist picker opened and downloading the playing track showed the Pixie toast and changed the player menu row to Downloaded.
- **Local Library playback**: unverified imported files now play directly through `SLLocalPlayer` (local AVAudioPlayer, lock screen card and controls) instead of being browse-only; group Play/Shuffle and row taps use Spotify's native local playback when available and fall back to the local player otherwise. The Spotify local-playback contract now accepts Spotify 9.2.2, 9.2.4 and 9.2.6.
- **Lyrics in the background** (ported from PwEevee, GPL-3.0): the current line is drawn behind the redesigned player cover with the next line and word-by-word highlighting where timed; toggle under Player → Lyrics in the background.
- **More lyrics and lossless touches**: Genius meaning-marker toggle under Lyrics (PwEevee); native lyric hooks now install when Live Activity or PiP needs lyrics; **Share** in the Lossless downloads ⋯ menu (PwEevee); **Overwrite Official Song** now actually remembers the downloaded file for the official track; the lossless Download row now only appears in the player's menu.
- **Premium and privacy parity**: client-side Premium getter hooks (flytify, GPL-3.0), Siri "play as radio" identifier fix and **TrueShuffle** switch (EeveeSpotifyReincarnated, GPL-3.0), review-prompt blocking switch under Privacy, the toast timer runs in common run-loop modes (Vitrine), Made For You covers get the redesign radius (Vitrine), and the settings backup now includes the missed keys (Alphabet index, stats.fm, Live Activity explicit badge, lossless overwrite, Wrapped dismissal, meaning markers, TrueShuffle, rating prompt, lyrics backdrop).

### Fixes

- **SLDownloadToast use-after-free**: replacing a toast (or its timer dismissing it) could release the last reference to the toast inside `-dismissAnimated:` before reading its view, crashing the app. The view is now retained before clearing the current toast; confirmed fixed by a repeated Pixie download on device.
- **stats.fm player badge**: hooked `layoutSubviews` instead of the nonexistent `viewDidLayoutSubviews` on `CoverArtTiltView`, restricted to the player cover so album/playlist headers are not badged.
- **Player progress rail** model binding now covers Spotify 9.2.6 (build 920602785).

### Device verification

- On the paired iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6, a dedicated log-monitoring agent watched the debug build throughout an E2E pass: no errors, exceptions, crashes, stuck loaders or driver resets in its 716-line window; subsequent checks found and fixed the SLDownloadToast crash (crash report `Spotify-2026-12-21-003613.ips`, `SGPixieDownloadTrack` → `SLDownloadToast`), after which repeated Pixie downloads and song state stayed alive.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py`, `scripts/check-repo-rules.py`, 119 script tests, `harness/adblock/build.sh`, Mod Settings harness build, `AutoMix facts`, `Settings search`, `Update offline` pass; release IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex` and installed on the device.

## [1.0.6] - 2026-12-21

On-device testing pass on a paired iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6, fixing what it found.

### Fixes

- **Alphabet index on redesigned playlists** (1.0.5 regression): the strip was placed below the full playlist header inset (141 pt left) and hidden by its 220 pt floor, and the pinned header foreground/chips row was not accounted for. It now reads the header foreground's height (`_foregroundViewContainer`) plus the pinned chips toolbar, follows header collapse and scrolling through the playlist list's `layoutSubviews`, and jumps land the chosen row just below the header and chips. Confirmed on device: the strip shows at 394 pt when the header is collapsed and tapping S jumps to the first S row.
- **Your Premium page under Spoof Premium**: Spotify 9.2.6's Tome plan page (`subscription-view-service/v1/getpage`) answers the spoofed Free account with an empty gRPC response, which left the loader spinning forever. An empty response on that path now becomes the template's normal error screen with Back and Refresh; non-empty pages pass through unchanged.
- **Debug phone driver**: `player.more` now finds the redesign's `SGRMenuFront` menu button, not only the old `Context menu` id.

### Device validation

- Installed the 1.0.5 debug (FLEX + driver) build on the paired iPhone 18 Pro over USB and drove Spotify 9.2.6: all 25 top-level Mod Settings pages and the tested nested pages/modals opened without crashes or error logs; Settings search, dashboard toggle persistence, Welcome tour and What's New dismissal, side drawer, Premium plan row/badge, AutoMix probe and switch, Live Activity preview/toggle/actions (`repeat`, `shuffle`, `tab`), Downloaded files (empty state, listing, share sheet, folder export picker), Wrapped banner (open and dismiss), search (recent plus autocomplete results), Library, album/artist/playlist pages, the redesigned player (menu, queue sheet, lyrics, full-screen lyrics, karaoke, landscape, speed/gain) and playback state worked.
- Known limits: external-account services (Soulseek, stats.fm, SponsorBlock, WireGuard, live downloads, lyrics providers) were checked for UI/disabled states only; the HUB-builder Liked Songs row did not appear on the redesigned artist page because 9.2.6 uses the CreativeWorkPlatform entity page there; lossless-anchor logging is enabled only in `SG_DRIVER` builds.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py` (3979 keys, 0 problems), `scripts/check-repo-rules.py`, 119 script tests, `harness/adblock/build.sh`, Mod Settings harness build, `AutoMix facts`, `Settings search` and `Update offline` pass; IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1 --no-flex`.

## [1.0.5] - 2026-12-20

Premium spoofing follow-up and more GPL-3.0 parity features.

### Fixes

- **Spoof Premium on Spotify 9.2.6**:
  - the 9.2 account-attribute and remote-config request hook now also covers `dataTaskWithRequest:completionHandler:` and the `__NSURLSessionLocal` completion-handler override, and always reloads those endpoints with `NSURLRequestReloadIgnoringLocalCacheData` even when no validator header was set yet, so a 304 cannot leave the core on cached Free attributes;
  - account attributes now include `product`, ad-frequency/ad-format overrides, `shuffle`/`shuffle-mode` and the forced-logout/session-invalidation guards from EeveeSpotifyReincarnated's GPL-3.0 Premium policy;
  - `SPTCoreProductState` string/dictionary getters answer Premium while Spoof Premium is on, covering a cached product state, and the AdsPlatform product state's `adsEnabled()` gate is turned off;
  - the `GetPremiumPlanRow`, `GetYourPremiumBadge` and `GetPlanOverview` PAM responses are rewritten so Account shows the SpotiHoe Premium plan instead of Free and its upsells;
  - the artist page's HUB builder receives the Liked Songs row while Spoof Premium is on.
- **Premium diagnostic evidence**: the installed 1.0.4 build's persisted product state on the test iPhone already showed Premium values (`type=premium`, `catalogue=premium`, `ads=0`, `on-demand=1`, `supports_playlist_mixing=1`); the remaining 9.2 gaps above are plan surfaces, missing newer attributes and the completion-handler/validator request path.

### Features

- **Alphabet index** (ported from PwEevee, GPL-3.0): a Liquid Glass A–Z strip with a sliding lens and letter bubble along the edge of long playlists and mixes in either look. Settings → Search & Library. Off or on applies after restarting Spotify.
- **Downloaded files** (ported from PwEevee, GPL-3.0): Mod Settings → Playback & local files → Downloaded files lists audio files in `Documents/Pixie Exports` and `Documents/Lossless`, with a share sheet per song and folder export through the Files picker.
- **Wrapped banner** (ported from PwEevee, GPL-3.0): the redesigned Home shows a Spotify Wrapped card under the header; tapping it dismisses the banner for good and opens the Wrapped story. Wrapped remains in Mod → Spotify Wrapped.

### Licence note

Chroma and Spotify-Taurus remain PolyForm Strict 1.0.0 and no code or assets from them were copied. Their non-infrastructure features were re-audited and are already present in SpotiHoe's Retrine base (word-by-word lyrics, translations, line meanings, animated covers/Canvas/Apple artwork, lock-screen artwork, audio effects, Live Activity, landscape player, tab bar, app icons, fonts, etc.); Chroma's usage telemetry (chroma.pw backend) and ten-language UI remain intentionally out of scope.

### Verification

- `scripts/check-layers.sh`, `scripts/check-strings.py` (3979 keys, 0 problems), `scripts/check-repo-rules.py`, 119 script tests, `AutoMix facts`, `Settings search`, `Update offline`, `harness/adblock/build.sh` (network, offline attributes, security, services, settings and audit checks), and the Mod Settings harness build pass; IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`; 1.0.5 not device-tested.

## [1.0.4] - 2026-12-20

Premium spoofing and AutoMix fixes.

### Fixes

- **Spoof Premium**: added the `supports_playlist_mixing` account attribute and enabled `premium_gated_start_jam_buttons_enabled` for Premium-parity playlist Mix/AutoMix support and Jam start buttons, matching PwEevee's GPL-3.0 Premium fixes.
- **AutoMix** (already imported from the Retrine base, with its settings page, preview, runtime, dual-deck, echo-out and player integration):
  - raises the product-state values `mixing-tools`, `supports_playlist_mixing`, `supports_crossfade` and `supports_gapless` while AutoMix and Spoof Premium are on, covering account attributes the spoof rewrite may miss or a product state loaded before AutoMix was switched on;
  - patches nested remote-configuration wrappers (ResolveResponse/UcsResponse) instead of only flat configs;
  - supports the single-argument `setConfigurationProto:` remote-config hook as well as `setConfigurationProto:bootstrap:`;
  - registers the AutoMix flag forcer at launch and reads the switch live, so turning AutoMix on or off in Settings takes effect without restarting Spotify.

### Verification

- Source checks, script tests, `AutoMix facts` and the Mod Settings harness build pass; IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`; not device-tested.

## [1.0.3] - 2026-12-20

stats.fm and further PwEevee parity.

### Features

- **stats.fm** page on the Mod Settings root (Audio & playback): connect a public stats.fm profile username (no password or token stored), view 4-week, 6-month and all-time listening time, plays, top tracks and top artists, the newest 50 plays, and optionally show the current track's stats.fm play count on the full player cover. Nothing contacts stats.fm until a public profile is connected; disconnect removes the username.
- Ported from PwEevee's GPL-3.0 stats.fm implementation, with SpotiHoe preference keys (`spotihoe.statsfm.*`) and SpotiHoe page styling.

### Verification

- Source checks, script tests and the Mod Settings simulator harness pass; network access to stats.fm was not exercised. Rebuilt IPA for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`; not device-tested.

## [1.0.2] - 2026-12-20

More GPL-3.0 parity features.

### Features

- App icon picker: a search field filters the alternate icons by name; Default stays at the top (PwEevee GPL-3.0 idea).
- Storage: a Clear cache action shows the size of regenerable cache items (motion clips, lock-screen lyric clips, AutoEq data, cached remote config and album counts) and removes them after confirmation, keeping settings, saved lyrics, covers, logos, translations and downloads.

### Verification

- Source checks, script tests and the Mod Settings simulator harness pass; IPA rebuilt for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`; not device-tested.

## [1.0.1] - 2026-12-20

Admin panel and parity update.

### Features

- New Mod Settings dashboard: brand row with What's New, hero card with live counts (pages, quick switches, version), a tappable look chip that switches between Redesigned and Native, Spotify/iOS chips and four real quick switches (Hide ads, Hide upsells, Block telemetry, Control haptics), plus a two-column Quick access grid for the main pages.
- Page subtitles for Appearance, Player, Lyrics, Audio effects, Playback & local files, Premium ads & privacy and Mod.
- Spotify Wrapped action on the Mod page (dispatcher, system/native fallbacks and instructions alert), ported in spirit from PwEevee (GPL-3.0).
- Simulator harness (`harness/mod-settings`) updated for restored Lossless/Soulseek rows and a new `dashboard-check` action.
- Added `docs/ui-ux.md` with the admin-panel research and feature parity audit.

### Verification

- Mod Settings simulator harness checks pass on iPhone 17 / iOS 27.0 (`dashboard-check`, `search-controller`, `search-places`, `refactor-check`, `background-check`), with dashboard layouts verified in both looks.
- Rebuilt IPA for Spotify 9.2.6 with `PIXIE=1 WIREGUARD=1 CLOVER=1`; not device-tested.

## [1.0.0] - 2026-12-20

First SpotiHoe release by D4RKIT, based on Retrine (`taurus-automix` 1.0.2-beta.5).

### Features

- Liquid Glass Redesigned UI and Native look, player, lyrics, audio effects, privacy and blocking tools inherited from the Retrine / Vitrine / spoti.pw lineage.
- Rebranded to SpotiHoe: package `com.d4rkit.spotihoe`, resource bundle `SpotiHoe.bundle`, tweak dylib `spotihoe.dylib`, preference namespace `spotihoe.`, app-group shim `SpotiHoeAppGroups.dylib`.
- English-only UI: one `en.lproj` string table, no other `.lproj` or browser locale folders, language picker removed.
- Full inherited feature set kept, including Lossless downloads with the optional Soulseek account page and local FLAC/ALAC playback.
- Pixie native downloads included by default (`PIXIE=1`) and built into the supplied IPA for Spotify 9.2.6.
- Clover shaders included by default (`CLOVER=1`).
- App-local WireGuard / proxy included by default (`WIREGUARD=1`) and built into the supplied IPA; off until configured.
- Updates page shows the bundled changelog; update checker and repository links are disabled (`SGUpdateURL = nil`, `SGRepoURL = nil`).

### Removed

- Upstream app-source gist and updater delivery code.
- Non-English localizations and the language selector row.
- GitHub Actions workflows, release-please config, issue translation scripts, Korean README and upstream release metadata.
- Upstream repository, release and issue links.

### Verification

- Tweak compiled and IPA built for Spotify 9.2.6 (920602785) with `PIXIE=1 WIREGUARD=1 CLOVER=1`; not device-tested.
- Source checks pass: `check-layers.sh`, `check-strings.py`, `check-repo-rules.py`; script unit tests pass; 66 of 72 non-Theos host harnesses pass, with 5 environment/pre-existing failures documented in `docs/VALIDATION.md`.
