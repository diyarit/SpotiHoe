# SpotiHoe status — beat-matched AutoMix (2026-12-22)

Full technical write-up: [docs/automix-beatmatch.md](docs/automix-beatmatch.md).

## Summary

- **End-to-end beat-matched AutoMix is working on Spotify 9.2.6.**
- Root cause resolved: Spotify 9.2.6's `AutomixAuto` (`TransformID 0xe`) transform was being
  filtered out and destroyed by its enable predicate (`0x10defc918`) before it could execute,
  and ESP/queue metadata patching was stripped by Spotify's server.
- Implemented `SGAppleAutoMixCore.m` with 4 version-verified Spotify 9.2.6 vtable hooks
  (`0x10defc918` predicate kept armed at `dyld` init so `proxyMap` always contains `0xe`,
  `0x10dee48d8` Context `+0x68` Auto state, `0x10dee49e0` Context `+0x170` per-thread
  synthetic 1-entry transition map, and `0x10defccc0` lock-free `Automix` `0xd` bypass).
- Upgraded Apple Music catalog matching (`SGMotionCatalog.m`), `ts_rate` time-varying speed
  automation + non-linear curve subdivision + Spotify duration safety (`SGAppleAutoMixMetadata.m`),
  disk-backed analysis caching + ISRC resolution (`SGAppleAutoMix.m`), and multi-track
  pre-planning + safe core pipeline nudging (`AutoMixRuntime.m`). Removed obsolete
  `SGTransformProbe.m` and ESP wire-patching hacks.

## Live device verification

- Tested on iPhone 18 Pro ("D Pro"), iOS 27.3, Spotify 9.2.6, free account + Spoof Premium:
  - **Playlist (`Today's Top Hits`)**: Track 1 -> Track 2 (`Stop The Wedding!` 66 BPM ->
    `Housewife` 133 BPM, 4.927 s beat-match @ `1.0989x` speed), Track 2 -> Track 3, and
    Track 3 -> Track 4 all pre-planned and injected in-place; consecutive transitions
    verified live.
  - **Album (`Dua Lipa — Future Nostalgia`)**: Track 1 -> Track 2 (`Future Nostalgia`
    114 BPM -> `Don't Start Now` 123 BPM, 6.255 s beat-match @ `0.9281x` speed) verified live,
    with Track 2 -> Track 3 pre-injected.
  - **Controls & resilience**: Style switching (Beat-matched <-> Crossfade), AutoMix Off/On
    baseline restore, and rapid next-track skipping all verified with zero crashes (`87` core
    hits).

## Validation

- `scripts/check-layers.sh`
- `scripts/check-strings.py`
- `scripts/check-repo-rules.py`
- `sh harness/automix/check.sh` (all 7 harnesses including 16 Apple plan checks + 50 runtime checks)
- `python3 -m unittest discover -s scripts -p 'test_*.py'`
- Release tweak build (`SG_DRIVER=0`) and debug IPA build (`SG_DRIVER=1`)
