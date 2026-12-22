# Credits and licensing

SpotiHoe 1.0.69 is by **D4RKIT**. It is free software under the [GNU General Public License v3.0](LICENSE).

## Upstream lineage

SpotiHoe is a rebranded, pruned fork of **Retrine** (`taurus-automix` 1.0.2-beta.5, commit `adf713a2`, 2026-12-19), which is a fork of **Vitrine**, which forked Vojtěch Škopek's **spoti.pw** at 0.21.1 (commit `c790445`, 2026-09-23), the last GPL-3.0 release.

- Retrine / taurus-automix: <https://github.com/Xues-1/taurus-automix> (GPL-3.0)
- Vitrine: <https://github.com/My-Name-Is-Jeff/vitrine> (GPL-3.0)
- spoti.pw by Vojtěch Škopek: <https://github.com/skopevoj/spoti.pw> (0.21.1 and earlier under GPL-3.0)

The original seven project directories in the audit workspace were left untouched.

## Third-party components retained in the source tree

- **EeveeSpotify Reincarnated** (<https://github.com/SideloadLabs/EeveeSpotifyReincarnated>, GPL-3.0): ad blocking, Premium state behaviour and some alternate app icons.
- **Pixie native downloads** from Glongq/Vitrine-Pixie at commit `2632bdf9081665b9fd78e71cea2878edc6aae73c` (GPL-3.0). See [docs/pixie.md](docs/pixie.md) for full attribution and limits.
- **Clover WGSL shader port**: portions adapted from SpyGdev/Clover at commit `3c1fc529d5a4b653ba562360229e7c3407057da1` (GPL-3.0). License text is in `vendor/clover-wgsl/THIRD_PARTY_LICENSES.txt`.
- **Audio effects third-party code** in `vendor/audio/`: libbs2b (MIT-style, `vendor/audio/libbs2b/COPYING`), Cockos WDL EEL2 (`vendor/audio/wdl/LICENSE`), and Signalsmith Stretch (`vendor/audio/signalsmith-stretch/LICENSE.txt`). Their notices are retained alongside their sources.
- **WireGuard companion library** (included in the supplied IPA but off until configured; `WIREGUARD=0` omits it): provenance and third-party license inventory are in `WireGuard/UPSTREAM.md` and `WireGuard/THIRD_PARTY_LICENSES.txt`.
- **Admin dashboard and parity UX**: the Mod Settings dashboard was informed by **Flytify**'s Mod Settings home (hero, live stats, quick toggles, quick-access cards; GPL-3.0, https://github.com/dmanase2030/flytify), implemented independently for SpotiHoe's page and search systems. The Spotify Wrapped action and Home banner, app icon search, Storage cache-clear, stats.fm page/player badge, Alphabet index, Downloaded files browser and the AutoMix/Premium spoofing fixes follow **PwEevee**'s features (GPL-3.0, https://github.com/codeboy2012/PwEevee), adapted for SpotiHoe. The 1.0.5 Premium plan-endpoint patches, newer account attributes and product-state/AdsPlatform fallbacks follow **EeveeSpotifyReincarnated** (GPL-3.0, https://github.com/SideloadLabs/EeveeSpotifyReincarnated). The 1.0.7 ports include PwEevee's GPL-3.0 Lyrics in the background, Genius meaning markers and lossless Share action, Vitrine's GPL-3.0 Pixie download entry points, toast timer and Made For You covers, and EeveeSpotifyReincarnated's GPL-3.0 TrueShuffle and rating-prompt fixes; flytify's GPL-3.0 Premium getter hooks informed the client-side Premium hooks. 1.0.8 adds PwEevee's GPL-3.0 built-in audio preset catalogue/groups and EeveeSpotifyReincarnated's GPL-3.0 SessionProtection and CarPlay crash-prevention hooks. 1.0.12 ports PwEevee's GPL-3.0 Downloads settings page and artist concerts card, EeveeSpotifyReincarnated's GPL-3.0 ServerSidedReminder/local playlist download rules, extended ad-service/CMP/upsell suppression, periodic OAuth expiry extender, URLSession download-task guard and lyrics check bypass, plus PwEevee's GPL-3.0 audio source failure silence handling. 1.0.13 adds Game Mode, Player title color, the AutoMix mixing pill, animated playlist covers and the Device logs page, ported from the taurus-3 project at the user's request.
- **FLEX / AutoFLEX** in `vendor/` (inspector used only for debug builds).
- Build tools: [Theos](https://theos.dev), [cyan](https://github.com/asdfzxcvbn/pyzule-rw), `ldid`, `zsign`.

## Projects not used

**Chroma** (the `skopevoj/spoti.pw` working tree at 0.22.0) and **Spotify-Taurus** (0.60.1) are licensed under **PolyForm Strict License 1.0.0**, which does not permit commercial use or distribution. No code, assets, prebuilt kits or documentation from those two directories were copied into SpotiHoe. See [docs/feature-matrix.md](docs/feature-matrix.md) for the full audit.

## License

SpotiHoe is distributed under [GPL-3.0](LICENSE). If you distribute a modified version, you must provide the corresponding source and keep the GPL-3.0 license and notices. SpotiHoe is not affiliated with Spotify. Spotify is a trademark of Spotify AB.
