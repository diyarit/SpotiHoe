# Beat-matched AutoMix (Apple Music TransitionPlanner)

Status as of 2026-12-22: **working end-to-end on Spotify 9.2.6**. Apple Music's
`TransitionPlanner` (`_SonicKit_MusicKit`) plans beat-matched transitions from Apple Music
catalog analyses and feeds them straight into Spotify 9.2.6's native C++ `AutomixAuto`
(`TransformID 0xe`) audio timeline engine. Verified live on physical hardware across
playlists and albums, including multi-track pre-planning, time-varying tempo stretching
(`speed_automation`), non-linear gain curves, style/toggle switching, and graceful fallback.

Device used for live verification: **iPhone 18 Pro ("D Pro")**, UDID
`00008160-001250122ED0000A`, iOS 27.3, Spotify **9.2.6** (build `920602785`), free account
with Spoof Premium (`spotihoe.adblock.premium=true`).

Licensing note: Chroma 1.3.1 is PolyForm Strict 1.0.0. No Chroma code, assets, or binaries
are copied into SpotiHoe, and nothing calls `chroma.pw` or `spoti.pw` at runtime. All
addresses, layouts, and hook mechanisms below were independently verified against the
Spotify 9.2.6 binary.

---

## 1. Root Cause of the Previous Blocker

Earlier experiments confirmed that Spotify 9.2.6's pipeline factory (`0x107987b54`)
constructed `AutomixAuto` (`TransformID 0xe`, vtable `0x10defcba0`, transform `+0x20` at
`0x10114a970`), yet `0x10114a970` never ran and ESP queue/context metadata patching was
stripped by Spotify's server.

Static analysis of Spotify 9.2.6 revealed the exact gating chain:

1. The factory (`0x107987b54`) constructs all transform objects, then `0x1055eead8` filters
   them using per-transform predicate objects stored at `engine+0x15e0`.
2. For `TransformID 0xe`, the predicate (vtable `0x10defc900`, slot `+0x18` at `0x10defc918`,
   original `0x10789e658`) returns `false` unless Spotify's server already enabled
   `AutomixMode::Auto` (`0xf`) for the playlist, causing `AutomixAuto` to be destroyed
   immediately before it can execute.
3. Furthermore, `0x106f4faf0` builds the per-transform context proxy map once using that
   same predicate (`0x10defc918`), and `0x102ca06fc` later queries `proxyMap.at(id)`. The
   `0xe` predicate therefore must stay `true` once armed at `dyld` init so `proxyMap` always
   contains `0xe`; dynamic on/off gating belongs in the state/map/`0xd` hooks, where
   inactive `AutomixAuto` sees the original `kind != 0xf` and passes through via
   `0x10618686c`.

---

## 2. Architecture (End-to-End Flow)

```
AutoMix on + style == Beat-matched (SGAutoMixBeatMatched)
  AutoMixRuntime.m (apply / maybeStartApplePlan / maybePreplanUpcoming)
    sees current -> next (plus 2 upcoming pairs ahead)
        |
        v
ISRC + Scored Apple Music Catalog Match (SGAppleAutoMix.m + SGMotionCatalog.m)
  - Resolves real Spotify ISRC via SGSpotifyISRC (1.5 s fallback timeout)
  - Queries amp-api.music.apple.com with inline
    include=audio-analysis,flexml-analysis,genres&extend[audio-analysis]=fades,loudnessCurve
  - Ranks candidates by title/artist match, version-tag alignment (rejecting remix/live/
    acoustic/instrumental/sped up/slowed/karaoke mismatches), duration proximity, and full
    beat-grid presence (prefers entries with beats/bpm, retries top 3 + US storefront)
  - Caches analyses in memory + disk (Caches/SpotiHoe/AutoMix/apple-analyses.plist, 128
    entries / 14 days) with in-flight request coalescing
        |
        v
Apple TransitionPlanner Bridge (SGAppleAutoMixPlanner.swift + SonicKitInterface.swift)
  - Weak-links _SonicKit_MusicKit (dlopen + symbol check at runtime)
  - Runs TransitionPlanner(configuration: .default).transition(from:to:criteria: .default)
    on a serial background queue
        |
        v
Transition Math & Curve Builder (SGAppleAutoMixMetadata.m)
  - Integrates 257-point song <-> transition time maps from ts_rate
  - Wall-clock overlap = outDurationMs (Spotify plays Track A at 1.0x and stretches Track B)
  - Extracts time-varying relative speed automation rateB(sB(t)) / rateA(sA(t)) clamped to
    [0.75, 1.33], followed by a smooth 5-step ramp back to 1.0x after the blend
  - Subdivides non-linear Apple curves (exponential, logarithmic, sCurve, equalPower, hold)
    into smooth piecewise-linear segments for Spotify's curve engine
  - Clamps/validates against Spotify's actual track durations so edits never run past EOF
  - Reads BPM from audioAnalysis.attributes.bpm (fallback flexAnalysis.visualTempo * 4)
        |
        v
Spotify 9.2.6 Core AutomixAuto Bridge (SGAppleAutoMixCore.m)
  - Verifies all 4 vtable slots against slide + expected_VA before patching (full rollback
    on failure; unsupported Spotify builds skip hooks and degrade to Dual-Deck / Crossfade)
  - 0x10defc918 (0xe predicate): keeps AutomixAuto alive in the pipeline + proxy map
  - 0x10dee48d8 (Context +0x68): when LR == slide+0x10114a9c0 and active with plans,
    clears gInjectedPairs and returns static Auto(0xf) state (gFakeAutoState)
  - 0x10dee49e0 (Context +0x170): when LR == slide+0x10114ab40 and a cached plan matches
    (uriA, uriB) at x23+0x48 / x27+0x48, populates a per-thread synthetic 1-entry
    std::unordered_map + 0x508-byte node (hashed via slide+0x1072c5578) with fade windows,
    out/in gain curves, and speedPoints, and records the pair in gInjectedPairs
  - 0x10defccc0 (Automix 0xd): lock-free ARM64 trampoline branches to pass-through
    slide+0x10618686c while Apple plans are active
  - AutoMixRuntime.m nudges Spotify's core pipeline in-place (audioAutomix NO -> YES, never
    within 4 s of an active outStart) whenever a newly pre-planned pair is not yet in
    gInjectedPairs
        |
        v
Spotify Native Audio Engine
  - Renders beat-matched overlap, gain curves, and tempo-locked speed automation natively
  - Unplanned pairs continue to fall back cleanly to Tier 2 Dual-Deck / Tier 3 Echo-out /
    Crossfade
```

---

## 3. Verified Spotify 9.2.6 Core Offsets & Struct Layouts

All addresses are link-time VAs in Spotify iOS 9.2.6 (`build 920602785`, arm64, non-PAC):

| Role | Slot / Address | Expected Target | Notes |
|---|---|---|---|
| `AutomixAuto` (`0xe`) predicate | `0x10defc918` | `0x10789e658` | Vtable `0x10defc900` +0x18; `*(uint32_t*)(self+0x08) == 0xe` |
| Context `+0x68` state getter | `0x10dee48d8` | `0x100fe3818` | Caller LR `0x10114a9c0` (proxy `0x10dee4f20` tail-calls) |
| Context `+0x170` transition map | `0x10dee49e0` | `0x105d80f94` | Caller LR `0x10114ab40`; `x23` = outgoing item, `x27` = incoming item |
| `Automix` (`0xd`) transform | `0x10defccc0` | `0x1099e8f98` | Vtable `0x10defcca0` +0x20; bypassed to `0x10618686c` when active |
| Transition key hasher | `0x1072c5578` | — | `uint64_t hash(map+0x18, entry+0x10)` |
| Pass-through transform | `0x10618686c` | — | `passthrough(x0=x8, x1=x1)` |

Synthetic map node (`0x508` bytes, per-thread `pthread_key` scratch):

- `+0x00`: `next` (`NULL`), `+0x08`: `hash`
- `+0x10` / `+0x28`: 24-byte libc++ `std::string` copies of `outItem+0x18` / `inItem+0x18` (UIDs)
- `+0x40` / `+0x58`: 24-byte libc++ `std::string` copies of `outItem+0x48` / `inItem+0x48` (URIs)
- `+0x70` (`payload`, `0x460` bytes):
  - `+0x000`: `int64_t outStartMs`, `+0x008`: `int64_t outDurationMs`, `+0x010`: `outGainCurves` (`std::vector<SGCoreCurveSegment>`)
  - `+0x208`: `int64_t inStartMs`, `+0x210`: `int64_t inDurationMs`, `+0x218`: `inGainCurves`
  - `+0x3e0`: `int64_t overlapMs`, `+0x3e8`: `speedPoints` (`std::vector<{int64_t fromPositionMs; double speed;}>`)
- `+0x4d0` / `+0x4e8`: empty SSO strings; `+0x500`: `uint8_t valid = 1`

---

## 4. Source Files

| File | Role |
|---|---|
| `tweak/Support/SonicKitInterface.swift` | Shadow Swift interface for `_SonicKit_MusicKit_Packages` (`TransitionPlanner`) |
| `tweak/Frameworks/_SonicKit_MusicKit.framework` | Weak-link stub framework |
| `tweak/Sources/Shared/AutoMix/SGAppleAutoMixPlanner.swift` | `@_cdecl("SGAppleAutoMixPlan")` bridge |
| `tweak/Sources/Shared/AutoMix/SGAppleAutoMix.h` | Public plan types, planner API, and core hook API |
| `tweak/Sources/Shared/AutoMix/SGAppleAutoMixMetadata.m` | Time-map integration, wall-clock overlap math, curve subdivision, `ts_rate` speed points, duration safety, BPM extraction |
| `tweak/Sources/Shared/AutoMix/SGAppleAutoMix.m` | ISRC resolution, memory + disk analysis cache, serial planner queue, thread-safe plan cache |
| `tweak/Sources/Shared/AutoMix/SGAppleAutoMixCore.m` | Spotify 9.2.6 vtable-verified `AutomixAuto` hooks, ARM64 trampolines, per-thread synthetic map builder, `gInjectedPairs` tracking |
| `tweak/Sources/Shared/AnimatedArtwork/SGMotionCatalog.{h,m}` | Inline-analysis ISRC lookup, scored title/artist/version/duration/beat-grid ranking, storefront fallback |
| `tweak/Sources/Shared/AutoMix/AutoMixRuntime.m` | Tier 1 Apple orchestration, 2-pair pre-planning, safe pipeline nudging, full-duration mix window & preview seek |
| `tweak/Sources/Shared/AutoMix/AutoMix.x` | Core hook installation in `%ctor` and `SG_DRIVER` `automix` probe (`coreDiag`, `applePlan`) |
| `harness/automix/appleplan-check.{m,sh}` | 16 host checks for plan math, `ts_rate` stretching, curve subdivision, duration clamping, and BPM fallback |
| `harness/automix/runtime-check.{m,sh}` | 50 host checks including Apple Tier 1 activation, priority over Dual-Deck, shrunk `state.duration` window, and degradation |

---

## 5. Live Device Verification (2026-12-22)

Verified on iPhone 18 Pro ("D Pro"), iOS 27.3, Spotify 9.2.6, free account + Spoof Premium:

1. **Playlist multi-track beat-matching (`Today's Top Hits`)**:
   - Track 1 (`Stop The Wedding!`, 66 BPM) -> Track 2 (`Housewife`, 133 BPM): planned
     `out=187113/4927ms in=4555/5415ms overlap=4927ms ratio=1.0989 speedPts=6`.
   - Track 2 (`Housewife`) -> Track 3 (`BbY WOW`) and Track 3 -> Track 4 (`VOGUE`)
     pre-planned and injected in-place within 3.3 s of pressing Play (`hits=7` across 3
     consecutive pairs).
   - Seeking to `181 s` on Track 1 triggered the 4.927 s tempo-locked beat-match at
     `187.113 s` and landed seamlessly in Track 2 at `inStart = 4.555 s`, with Track 2's
     outgoing transition (`outStart = 207500`) already active in Spotify's core. Seeking to
     `202 s` on Track 2 seamlessly transitioned into Track 3.
2. **Album beat-matching (`Dua Lipa — Future Nostalgia`, `spotify:album:7fJJK56U9fHixgO0HQkhtI`)**:
   - Track 1 (`Future Nostalgia`, 114 BPM) -> Track 2 (`Don't Start Now`, 123 BPM): planned
     `out=175715/6255ms in=6065/5805ms overlap=6255ms ratio=0.9281 speedPts=6` (time-stretching
     123 BPM down to 114.15 BPM).
   - Seeking to `170 s` performed the 6.255 s beat-matched transition and landed in `Don't
     Start Now` right on `inStart = 6.065 s`, with Track 2 -> Track 3 (`Cool`) already injected.
3. **Controls & stress tests**:
   - Mod Settings -> AutoMix -> Style **Crossfade**: `coreDiag active=0`, `automix=false`,
     `crossfade=true`, status `Crossfade · 5s`.
   - Switching back to **Beat-matched**: `coreDiag active=1`, immediately re-injected all
     cached pairs (`hits` increased seamlessly).
   - Master **AutoMix Off -> On**: restored baseline cleanly with `coreDiag active=0`,
     re-armed cleanly on re-enable.
   - Rapid 3× next-track skipping: zero crashes or stuck playback (`hits=87` total across
     session).

---

## 6. Limits and Build Safety

- The 4 core vtable slots in `SGAppleAutoMixCore.m` are specific to Spotify iOS 9.2.6
  (`build 920602785`). Every slot is checked against `slide + expected_VA` before writing; on
  any other Spotify build, all 4 patches are skipped cleanly and AutoMix falls back to
  Tier 2 Dual-Deck / Tier 3 Echo-out / Crossfade without crashing.
- `_SonicKit_MusicKit` is weak-linked and checked via `dlopen`/`dlsym` at runtime so older
  iOS versions degrade cleanly.
