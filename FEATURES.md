# SpotiHoe features

This is the feature inventory of the SpotiHoe 1.0.69 source tree. Features are inherited from the Retrine / Vitrine / spoti.pw lineage unless noted. Build and static verification status is recorded in [docs/VALIDATION.md](docs/VALIDATION.md); the 1.0.1–1.0.69 additions are noted below; a device pass on iPhone 18 Pro (iOS 27.3) with Spotify 9.2.6 is recorded in [docs/VALIDATION.md](docs/VALIDATION.md).

## Admin panel (Mod Settings)

- **Dashboard**: brand row with version and What's New pill, hero card with live counts (pages, quick switches on, version), a tappable look chip that switches between Redesigned and Native, Spotify and iOS status chips, and four real quick switches (Hide ads, Hide upsells, Block telemetry, Control haptics).
- **Quick access**: two-column cards for Appearance, Player, Lyrics, Audio effects, Playback & local files and Premium, ads & privacy, with current values where a page has one; single column at accessibility text sizes or narrow widths.
- **Full list and search**: the six grouped sections remain below the dashboard, with subtitles on the top pages, existing search (recents, deep results, keywords, dynamic visibility) and tile icons/new marks.
- **Mod page**: adds a Spotify Wrapped action that opens `spotify:datastories:wrapped`, falls back to the native route and explains the search route if Wrapped is not live.
- **Wrapped banner**: the redesigned Home shows a dismissible Spotify Wrapped card under the header; tapping it opens the Wrapped story and remembers the dismissal.
- **Downloaded files**: lists audio files in `Documents/Pixie Exports` and `Documents/Lossless` for sharing or exporting a folder to Files.

## Two looks

Choose under **Mod Settings → Redesigned UI** (restart required).

- **Redesigned UI** (iOS 26+, Liquid Glass): glass tab bar, search field and now playing bar; Split Tabs; decluttered Home, Search categories and Library; redesigned album, artist, playlist, profile and pages; Apple Music–style lyrics always on; redesigned player with queue; black surfaces and its own accent colour.
- **Native** (iOS 16.1+): Spotify's own screens with switches to hide interface elements, glass header buttons, Home gradient, AMOLED mode and accent colour.
- Switching looks is read at launch. Native-screen tweaks do not run under the redesign.

## Player and lyrics

- **Player backgrounds**: Still, Colors, Fluid (with GPU-rendered Smooth style), Animated (Canvas / moving cover), Visualizer (Hills, Bars, Nebula, Halo; lyric-following Lyrics, Poster, Cut), Black and Photo.
- **Queue**: Spotify layout by default; optional Apple Music–style queue with shuffle, repeat, sleep timer, AutoMix and drag-to-reorder; DJ queue with upcoming DJ tracks, Next DJ Set and fresh-mix request.
- **Lyrics display**: Apple Music–style lyrics, word-by-word timing where provided, line tap-to-seek, adjustable text size, line spacing, blur, glow and wave; live preview and presets; right-to-left support; lyric backgrounds and Picture in Picture; lock screen lyrics and full-screen lock screen artwork on iOS 26.
- **Lyrics sources**: imported local lyric files and remote sources including Spicy Lyrics, BiniLyrics, LyricsPlus, Musixmatch, Unison, Deezer, NetEase, PetitLyrics, LRCLIB, Bugs, Genie, QQ Music, KuGou, Genius and ALSong. Sources can be queried in order or together, and switched per song.
- **Offline lyrics**: save lyrics on the device for offline reading; with Pixie builds, optional automatic saving for downloaded songs.
- **Pronunciation and translation**: Latin-script or Hangul pronunciation, Romaji or Hiragana for Japanese; translation via Apple Translate, Apple Intelligence on-device translation, or optional user-supplied keys for Gemini, OpenAI, Claude, Bing, Google or DeepL; saved translations, automatic translation rules and bulk translation.
- **Karaoke**: vocal lowering on-device and spatial voice preview.
- **Lyrics extras**: lyric meanings, translation and pronunciation tools from the lyrics menu.

## Audio and playback

- **Audio effects**: 15-band graphic EQ, presets, user presets, AutoEq headphone corrections, crossfeed, balance, bass, stereo width, dynamics, tube saturation, reverb, convolution, live programs and per-output handling.
- **Speed and pitch**: adjustable playback speed and pitch with optional remembered values, reverb and speed labels.
- **Spotify controls**: configure Automix and Crossfade from one page; playback load-ahead/prefetch controls; radio modes; sleep timer.
- **AutoMix and Spoof Premium**: AutoMix's playlist Mix support and product-state overrides (`mixing-tools`, `supports_playlist_mixing`, crossfade/gapless) work with Spoof Premium, including nested remote-configuration payloads and live on/off switching.
- **AutoMix**: transitions between tracks with beat-matched mixing powered by Apple Music's `TransitionPlanner` (wired into Spotify 9.2.6's native `AutomixAuto` engine with tempo-locked speed automation, non-linear curves, and multi-track pre-planning; see [docs/automix-beatmatch.md](docs/automix-beatmatch.md)), plus Smart Shuffle, queue preservation, Echo Out, dual-deck blending and configurable crossfade fallback.
- **Audio quality badge**: shows the quality Spotify is streaming.
- **Alphabet index**: long playlists and mixes get an A–Z Liquid Glass strip with a sliding lens and letter bubble; letters with rows are lit, others dimmed. Restart Spotify after changing the switch in Settings → Search & Library.
- **Pixie Downloads page**: Mod Settings → Playback & local files → Downloads shows the companion's download state and actions (current track, album, check, cancel), request mode, quotas and offline slots, offline library, export format and auto-like, diagnostics/log, engine reload, lossless/downloaded files rows, and the **Local playlist downloads** switch.
- **Artist concerts**: the redesigned artist header shows upcoming concerts from Songkick with a full list sheet (toggle on the Artists page).
- **Local lossless files**: place FLAC or ALAC files in `Files › Spotify › Lossless`; when title, length and audio match, SpotiHoe plays the local file from about 4 seconds in or after seeking. Spotify still streams its own copy at low quality while a matching file is queued. Karaoke and non-1x speeds keep Spotify's sound.
- **Lossless downloads and Soulseek account** (optional): **Mod Settings → Playback & local files → Lossless downloads** lists downloaded lossless files and **Soulseek account** configures and verifies a Soulseek login (password stored in the iOS Keychain only after a successful login). The downloader searches Soulseek, ranks FLAC/ALAC results and downloads into the app's Lossless folder. An account is needed only for this feature; the rest of SpotiHoe works without signing in.
- **Downloaded files** (optional): **Mod Settings → Playback & local files → Downloaded files** lists audio in `Documents/Pixie Exports` and `Documents/Lossless`, with per-song sharing and whole-folder export to Files.

## Browsing and interface

- **Redesigned screens**: Home, Search, Library, Album, Artist, Playlist, Profile, Now Playing, Now Playing Bar, navigation and context menus.
- **Native tweaks**: album, artist, playlist, Home, Search, Library, tab bar and navbar tweaks, declutter options, header buttons and appearance controls.
- **Tab bar**: organiser for tabs and order, Split Tabs and backup/restore of the organiser.
- **Appearance**: 48 alternate app icons with a search field on the App icon page, custom fonts, accent colour, AMOLED/true black, Home gradient and plan label.
- **Animated artwork**: Canvas/moving covers, local cover choices, artist logos and animated cover election.
- **Custom info**: Edit info for title, artist, album and still/animated covers, stored locally.
- **SongDNA**: song facts card in the player.
- **Search and menus**: Settings search with deep links, song and album menus, Create actions, Spotify Codes scanning, album notes and credits, local file info.

## Blocking, privacy and Premium state

- **Blocking**: blocked artists and songs, skip behaviour and management pages.
- **Ads and upsells**: hide ads, hide upsells and Spoof Premium; the first-launch tour's **No ads** switch enables all three. Spoof Premium is derived from EeveeSpotify behaviour: it rewrites the 9.2 account attributes and remote configuration, requests those endpoints without cache validators on both task factories, rewrites the plan row/badge/overview responses, and supplies product-state getter fallbacks including the newer `product`, ad-frequency and logout-guard attributes. It also adds the artist-page Liked Songs row and disables the AdsPlatform `adsEnabled()` gate. It unlocks DJ, SongDNA and music-video options, playlist Mix/AutoMix and Add to Queue on album pages.
- **SponsorBlock**: podcast sponsor segments, off by default.
- **stats.fm** (optional): connect a public stats.fm profile username to see the account's 4-week, 6-month and all-time listening totals, top tracks and artists, the newest 50 plays, and optionally the current track's stats.fm play count on the full player cover. No password or token is stored; stats.fm is contacted only after a username is connected and disconnected by removing the username.
- **Privacy**: telemetry blocking, shared-link tracking removal, listening stats stored on-device, clearable stats and artwork/logo caches.
- **Maintenance**: reset settings, clear Keychain entries, export and import settings, share diagnostics, and a Storage page with a Clear cache action for downloaded artwork, lyric clips, AutoEq data, cached config and album counts.

## Gestures, input and devices

- **Gestures**: player double-tap zones, gesture hold for speed, custom gesture zones.
- **AirPods and head gestures**: nod/shake controls with chime and teaching flow.
- **Vibrations and haptics**: control haptics, iOS Music Haptics support.
- **Keyboard**: hardware keyboard commands.
- **Live Activity** (iOS 17+): current line, upcoming songs, playback/queue/sleep timer controls on the lock screen and in the Dynamic Island; Live Activity widget extension included in IPA builds.
- **Extensions**: Live Activity, **Open in SpotiHoe** share action, **Open in SpotiHoe** Safari extension (`open.spotify.com`, `spotify.link`, `spotify.app.link`), App Group shim for Spotify's widget, intents and notification extensions.
- **Connect**: local device discovery support in the app overlay.

## Downloads and network

- **Pixie native downloads** (`PIXIE=1` default): native download manager overlay with checked-in Spotify 9.1.90, 9.2.0, 9.2.2, 9.2.4 and 9.2.6 profiles, runtime target discovery for other builds, Download actions in track menus, album/playlist downloads, offline storage, audio export and diagnostics. Included in the supplied `SpotiHoe.ipa`, which uses the 9.2.6 profile. See [docs/pixie.md](docs/pixie.md).
- **WireGuard / proxy** (`WIREGUARD=1` default): app-local transport hooks for inspected Spotify paths, profile import and external proxy support. Included in the supplied IPA, but stays off until you import a profile or save a proxy, turn it on and restart Spotify. It is not a device-wide or leak-proof VPN. See [docs/wireguard.md](docs/wireguard.md).
- **Clover shaders** (`CLOVER=1` default): WGSL shader port for the visualizer/shader features; included in the supplied IPA.

## Updates and what's new

- **What's New**: the onboarding sheet, Mod page and dashboard pill read the bundled `1.0.8` notes generated from [CHANGELOG.md](CHANGELOG.md), and the Mod page also offers Spotify Wrapped.
- **Update checker**: disabled (`SGUpdateURL = nil`). The Updates page shows the local changelog and reports the status as disabled; it makes no network request. No GitHub repository URL is configured (`SGRepoURL = nil`), so repository link rows and the tour's report button stay hidden.

## Optional external services

SpotiHoe has no SpotiHoe-operated server and no telemetry. The following features contact third parties only when used or enabled:

| Feature | Service |
|---|---|
| Lyrics sources | Provider endpoints such as LRCLIB, Genius, Musixmatch, Deezer, NetEase, PetitLyrics, Bugs, Genie, QQ Music, KuGou, Spicy Lyrics, BiniLyrics, LyricsPlus, Unison, ALSong and Apple/iTunes lookup |
| Translation | Apple Translate / Apple Intelligence on-device, or the provider you configure (Gemini, OpenAI, Claude, Bing, Google, DeepL) with your own key where required |
| Pronunciation / metadata lookups | Apple/iTunes and provider endpoints as needed for readings and metadata |
| SponsorBlock | `sponsor.ajay.app` when enabled |
| Pixie downloads | Spotify's own download services and the target's native endpoints |
| WireGuard / proxy | Only the tunnel or proxy you configure |
| Lossless downloads / Soulseek | `server.slsknet.org:2242` and Soulseek peers, only when you configure an account and download |
| stats.fm | `api.stats.fm` only when you connect a public profile; optional current-track play count on the player |

Removed from the base: the app-source updater and its external gist, non-English localizations, the language picker row and the upstream release workflows.


1.0.13 adds Game Mode under Audio & playback, Player title color under Player, the AutoMix mixing pill in the redesigned player, the animated playlist cover option under Playlists, and the Device logs page under Mod. 1.0.69 adds beat-matched AutoMix powered by Apple Music's `TransitionPlanner`, wired directly into Spotify 9.2.6's core `AutomixAuto` engine with tempo-locked speed automation, non-linear gain curves, multi-track pre-planning and crossfade fallback.
