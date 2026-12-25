// Spotify 9.2.6 core AutomixAuto (TransformID 0xe) bridge.
//
// In Spotify 9.2.6, the audio timeline transform pipeline constructs AutomixAuto (0xe)
// in 0x107987b54, then filters transforms via 0x1055eead8 using predicates stored at
// engine+0x15e0. For ordinary playlists/albums/Liked Songs/Radio, the 0xe predicate
// (vtable 0x10defc900, slot +0x18) returns false unless AutomixMode::Auto (0xf) is
// active on the server, destroying AutomixAuto before it can run.
//
// When Beat-matched Apple AutoMix is active and cached Apple TransitionPlanner plans
// exist, four version-verified vtable slots wire our plans straight into AutomixAuto:
//   1. 0x10defc918 (0xe filter predicate)  -> keep AutomixAuto alive in the pipeline
//   2. 0x10dee48d8 (Context +0x68 state)   -> supply AutomixMode::Auto (0xf) to AutomixAuto
//   3. 0x10dee49e0 (Context +0x170 map)    -> supply a synthetic 1-entry transition map for
//                                             the exact (outgoing, incoming) pair when planned
//   4. 0x10defccc0 (Automix 0xd transform) -> pass through when Apple plans are active so
//                                             legacy Automix does not conflict with AutomixAuto
//
// Every slot is checked against slide + expected_VA before patching; any mismatch on a
// different Spotify build skips all hooks cleanly and degrades to Dual-Deck / Crossfade.

#import "SGAppleAutoMix.h"
#import "Core/SGLog.h"
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <pthread.h>
#import <stdatomic.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

#if defined(__arm64__) || defined(__aarch64__)

// Verified link-time virtual addresses for Spotify iOS 9.2.6 (build 920602785).
static const uintptr_t kSlotPredicateVA     = 0x10defc918ULL;
static const uintptr_t kOrigPredicateVA     = 0x10789e658ULL;
static const uintptr_t kSlotStateVA         = 0x10dee48d8ULL;
static const uintptr_t kOrigStateVA         = 0x100fe3818ULL;
static const uintptr_t kSlotMapVA           = 0x10dee49e0ULL;
static const uintptr_t kOrigMapVA           = 0x105d80f94ULL;
static const uintptr_t kSlotAutomixVA       = 0x10defccc0ULL;
static const uintptr_t kOrigAutomixVA       = 0x1099e8f98ULL;

static const uintptr_t kCallSiteStateLR     = 0x10114a9c0ULL;
static const uintptr_t kCallSiteMapLR       = 0x10114ab40ULL;
static const uintptr_t kKeyHashFnVA         = 0x1072c5578ULL;
static const uintptr_t kPassthroughFnVA     = 0x10618686cULL;

typedef bool (*SGPredicateFn)(void *self);
typedef void *(*SGContextGetterFn)(void *self);
typedef uint64_t (*SGKeyHashFn)(void *hasher, const void *key);

static uintptr_t gCoreSlide;
static BOOL gCoreInstalled;
static SGPredicateFn gOrigPredicate;
static SGContextGetterFn gOrigState;
static SGContextGetterFn gOrigMap;
static SGKeyHashFn gCoreKeyHashFn;

// Referenced directly by ARM64 trampolines (non-static linkage).
void *gSGCoreOrigAutomixFn;
void *gSGCorePassthroughFn;
_Atomic uint32_t gSGCoreBypassAutomix;
_Atomic uint32_t gSGCoreAutomixBypassCount;

static _Atomic uint32_t gCoreActive;
static _Atomic uint32_t gCoreHasPlans;
static _Atomic uint32_t gCoreSkipHold;
static _Atomic uint32_t gCoreCurveEffects = 1;
static _Atomic uint32_t gCorePredicateAllowCount;
static _Atomic uint32_t gCoreStateInjectCount;
static _Atomic uint32_t gCoreMapLookupCount;
static _Atomic uint32_t gCoreMapHitCount;
static _Atomic uint32_t gCoreEffectInjectCount;

static NSLock *gInjectedLock;
static NSMutableSet<NSString *> *gInjectedPairs;

static void sg_injected_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gInjectedLock = [NSLock new];
        gInjectedPairs = [NSMutableSet set];
    });
}

static void sg_injected_clear(void) {
    sg_injected_init();
    [gInjectedLock lock];
    [gInjectedPairs removeAllObjects];
    [gInjectedLock unlock];
}

static void sg_injected_record(NSString *fromURI, NSString *toURI) {
    if (!fromURI.length || !toURI.length) return;
    sg_injected_init();
    NSString *key = [NSString stringWithFormat:@"%@|%@", fromURI, toURI];
    [gInjectedLock lock];
    [gInjectedPairs addObject:key];
    [gInjectedLock unlock];
}

BOOL SGAppleAutoMixCoreHasInjectedPair(NSString *fromURI, NSString *toURI) {
    if (!fromURI.length || !toURI.length) return NO;
    sg_injected_init();
    NSString *key = [NSString stringWithFormat:@"%@|%@", fromURI, toURI];
    [gInjectedLock lock];
    BOOL found = [gInjectedPairs containsObject:key];
    [gInjectedLock unlock];
    return found;
}

static inline void sg_core_update_bypass_flag(void) {
    uint32_t active = atomic_load_explicit(&gCoreActive, memory_order_relaxed);
    uint32_t hasPlans = atomic_load_explicit(&gCoreHasPlans, memory_order_relaxed);
    atomic_store_explicit(&gSGCoreBypassAutomix, (active && hasPlans) ? 1u : 0u, memory_order_release);
}

void SGAppleAutoMixCoreNotifyPlanAvailability(BOOL hasPlans) {
    atomic_store_explicit(&gCoreHasPlans, hasPlans ? 1u : 0u, memory_order_relaxed);
    sg_core_update_bypass_flag();
}

void SGAppleAutoMixCoreSetActive(BOOL active) {
    atomic_store_explicit(&gCoreActive, active ? 1u : 0u, memory_order_relaxed);
    sg_core_update_bypass_flag();
}

void SGAppleAutoMixCoreHoldSkip(BOOL hold) {
    atomic_store_explicit(&gCoreSkipHold, hold ? 1u : 0u, memory_order_relaxed);
}

BOOL SGAppleAutoMixCoreSkipHeld(void) {
    return atomic_load_explicit(&gCoreSkipHold, memory_order_relaxed) != 0;
}

void SGAppleAutoMixCoreSetCurveEffectsEnabled(BOOL enabled) {
    atomic_store_explicit(&gCoreCurveEffects, enabled ? 1u : 0u, memory_order_relaxed);
}

BOOL SGAppleAutoMixCoreCurveEffectsEnabled(void) {
    return atomic_load_explicit(&gCoreCurveEffects, memory_order_relaxed) != 0;
}

BOOL SGAppleAutoMixCoreHooksInstalled(void) {
    return gCoreInstalled;
}

#pragma mark - Synthetic C++ structures (verified against Spotify 9.2.6)

// Read-only synthetic state struct (0x108 bytes) with AutomixMode::Auto (0xf) at +0x00
// and a valid empty std::unordered_map at +0x68 (max_load_factor = 1.0f at +0x88).
static uint8_t gFakeAutoState[0x108] __attribute__((aligned(16)));

typedef struct {
    void *begin;
    void *end;
    void *cap;
} SGCoreVec; // 24 bytes (libc++ std::vector)

typedef struct {
    double x;
    double y;
} SGCoreCurvePoint; // 16 bytes

typedef struct {
    SGCoreCurvePoint *begin;
    SGCoreCurvePoint *end;
    SGCoreCurvePoint *cap;
    double startPoint;
    double endPoint;
} SGCoreCurveSegment; // 40 bytes (0x28)

typedef struct {
    int64_t fromPositionMs;
    double speed;
} SGCoreSpeedPoint; // 16 bytes

typedef struct {
    void **buckets;       // +0x00
    size_t bucketCount;   // +0x08
    void *firstNode;      // +0x10 (p1_.__next_)
    size_t size;          // +0x18
    float maxLoadFactor;  // +0x20
    uint32_t pad;         // +0x24
} SGCoreUnorderedMap; // 40 bytes (libc++ __hash_table)

enum { kSGCoreMaxCurveSlots = 32 };

typedef struct {
    SGCoreUnorderedMap map;
    void *bucket0;
    uint8_t entry[0x508] __attribute__((aligned(16)));
    SGCoreCurveSegment *curveSegs[kSGCoreMaxCurveSlots];
    SGCoreCurvePoint *curvePts[kSGCoreMaxCurveSlots];
    uint32_t curveSlotCount;
    SGCoreSpeedPoint *speedPts;
} SGCoreThreadScratch;

static pthread_key_t gScratchKey;
static pthread_once_t gScratchKeyOnce = PTHREAD_ONCE_INIT;

static void sg_free_scratch_buffers(SGCoreThreadScratch *s) {
    if (!s) return;
    for (uint32_t i = 0; i < s->curveSlotCount && i < kSGCoreMaxCurveSlots; i++) {
        free(s->curveSegs[i]); s->curveSegs[i] = NULL;
        free(s->curvePts[i]);  s->curvePts[i] = NULL;
    }
    s->curveSlotCount = 0;
    free(s->speedPts);    s->speedPts = NULL;
}

static void sg_scratch_destructor(void *ptr) {
    SGCoreThreadScratch *s = (SGCoreThreadScratch *)ptr;
    sg_free_scratch_buffers(s);
    free(s);
}

static void sg_scratch_key_init(void) {
    pthread_key_create(&gScratchKey, sg_scratch_destructor);
}

static SGCoreThreadScratch *sg_thread_scratch(void) {
    pthread_once(&gScratchKeyOnce, sg_scratch_key_init);
    SGCoreThreadScratch *s = (SGCoreThreadScratch *)pthread_getspecific(gScratchKey);
    if (!s) {
        s = (SGCoreThreadScratch *)calloc(1, sizeof(SGCoreThreadScratch));
        if (s) pthread_setspecific(gScratchKey, s);
    }
    return s;
}

// Reads a libc++ ABI v1 std::string (ARM64 little-endian: byte 23 high bit = long flag).
static BOOL sg_read_cpp_string(const void *ptr, const char **outData, size_t *outLen) {
    if (!ptr || ((uintptr_t)ptr & 7) != 0) return NO;
    const uint8_t *raw = (const uint8_t *)ptr;
    uint8_t tag = raw[23];
    if ((tag & 0x80) == 0) {
        if (tag > 22) return NO;
        *outData = (const char *)raw;
        *outLen = (size_t)tag;
        return YES;
    }
    const char *data = *(const char * const *)raw;
    size_t len = *(const size_t *)(raw + 8);
    if (!data || len == 0 || len > 512) return NO;
    *outData = data;
    *outLen = len;
    return YES;
}

static BOOL sg_fill_curve_vec(uint8_t *payload, size_t vecOffset,
                              NSArray<SGAppleAutoMixCurveSegment *> *segments,
                              SGCoreThreadScratch *scratch) {
    NSUInteger count = segments.count;
    if (!count || !scratch || scratch->curveSlotCount >= kSGCoreMaxCurveSlots) return NO;
    SGCoreCurveSegment *segs = (SGCoreCurveSegment *)calloc(count, sizeof(SGCoreCurveSegment));
    SGCoreCurvePoint *pts = (SGCoreCurvePoint *)calloc(count * 2, sizeof(SGCoreCurvePoint));
    if (!segs || !pts) {
        free(segs);
        free(pts);
        return NO;
    }
    for (NSUInteger i = 0; i < count; i++) {
        SGAppleAutoMixCurveSegment *seg = segments[i];
        SGCoreCurvePoint *pair = &pts[i * 2];
        pair[0].x = 0.0;
        pair[0].y = seg.startValue;
        pair[1].x = 1.0;
        pair[1].y = seg.endValue;
        segs[i].begin = pair;
        segs[i].end = pair + 2;
        segs[i].cap = pair + 2;
        segs[i].startPoint = seg.startPoint;
        segs[i].endPoint = seg.endPoint;
    }
    SGCoreVec vec = { segs, segs + count, segs + count };
    memcpy(payload + vecOffset, &vec, sizeof(vec));
    uint32_t slot = scratch->curveSlotCount++;
    scratch->curveSegs[slot] = segs;
    scratch->curvePts[slot] = pts;
    return YES;
}

static void sg_fill_speed_vec(uint8_t *payload, size_t vecOffset,
                              NSArray<SGAppleAutoMixSpeedPoint *> *points,
                              SGCoreSpeedPoint **outBuf) {
    NSUInteger count = points.count;
    if (!count) return;
    SGCoreSpeedPoint *buf = (SGCoreSpeedPoint *)calloc(count, sizeof(SGCoreSpeedPoint));
    if (!buf) return;
    for (NSUInteger i = 0; i < count; i++) {
        SGAppleAutoMixSpeedPoint *pt = points[i];
        buf[i].fromPositionMs = pt.fromPositionMs;
        buf[i].speed = pt.speed;
    }
    SGCoreVec vec = { buf, buf + count, buf + count };
    memcpy(payload + vecOffset, &vec, sizeof(vec));
    *outBuf = buf;
}

#pragma mark - Hook implementations & ARM64 trampolines

static bool sg_core_predicate_hook(void *self) {
    // Always keep AutomixAuto (0xe) enabled in the transform pipeline once armed at dyld init.
    // Spotify builds the per-transform context proxy map once in 0x106f4faf0 using this predicate
    // and later queries proxyMap.at(0xe) in 0x102ca0680; flipping 0xe from false -> true mid-session
    // would miss the proxy table and abort. Dynamic on/off gating happens safely in the state/map/0xd hooks
    // (when inactive, AutomixAuto sees the original state != 0xf and immediately passes through).
    if (self && *(const uint32_t *)((const uint8_t *)self + 0x08) == 0xe) {
        uint32_t n = atomic_fetch_add_explicit(&gCorePredicateAllowCount, 1, memory_order_relaxed);
        if (n < 4) SGLog(@"automix core: predicate 0xe enabled (hit %u)", n + 1);
        return true;
    }
    return gOrigPredicate(self);
}

__attribute__((used)) void *sg_core_state_hook(void *self, uintptr_t lr) {
    void *orig = gOrigState(self);
    if (lr != gCoreSlide + kCallSiteStateLR) return orig;
    if (!atomic_load_explicit(&gCoreActive, memory_order_relaxed)) return orig;
    if (!atomic_load_explicit(&gCoreHasPlans, memory_order_relaxed)) return orig;
    if (atomic_load_explicit(&gCoreSkipHold, memory_order_relaxed)) return orig;
    // Each AutomixAuto pass calls state (+0x68) once before walking every track pair, so
    // clearing gInjectedPairs here keeps it synchronized with the current live timeline.
    @autoreleasepool { sg_injected_clear(); }
    if (orig && *(const uint32_t *)orig == 0xf) return orig;
    uint32_t n = atomic_fetch_add_explicit(&gCoreStateInjectCount, 1, memory_order_relaxed);
    if (n < 12) SGLog(@"automix core: AutomixAuto state -> Auto(0xf) (orig=%u, hit %u)",
                      orig ? *(const uint32_t *)orig : 0u, n + 1);
    return gFakeAutoState;
}

__attribute__((used)) void *sg_core_map_hook(void *self, uintptr_t lr, void *outItem, void *inItem) {
    if (lr != gCoreSlide + kCallSiteMapLR) return gOrigMap(self);
    if (!atomic_load_explicit(&gCoreActive, memory_order_relaxed)) return gOrigMap(self);
    if (!atomic_load_explicit(&gCoreHasPlans, memory_order_relaxed)) return gOrigMap(self);
    if (atomic_load_explicit(&gCoreSkipHold, memory_order_relaxed)) return gOrigMap(self);
    if (!outItem || !inItem || ((uintptr_t)outItem & 7) != 0 || ((uintptr_t)inItem & 7) != 0) return gOrigMap(self);
    if (*(const uint32_t *)((const uint8_t *)outItem + 0x2a0) != 3 ||
        *(const uint32_t *)((const uint8_t *)inItem + 0x2a0) != 3) {
        return gOrigMap(self);
    }

    const char *fromBytes = NULL, *toBytes = NULL;
    size_t fromLen = 0, toLen = 0;
    if (!sg_read_cpp_string((const uint8_t *)outItem + 0x48, &fromBytes, &fromLen) ||
        !sg_read_cpp_string((const uint8_t *)inItem + 0x48, &toBytes, &toLen)) {
        return gOrigMap(self);
    }

    atomic_fetch_add_explicit(&gCoreMapLookupCount, 1, memory_order_relaxed);

    void *result = NULL;
    @autoreleasepool {
        NSString *fromURI = [[NSString alloc] initWithBytes:fromBytes length:fromLen encoding:NSUTF8StringEncoding];
        NSString *toURI = [[NSString alloc] initWithBytes:toBytes length:toLen encoding:NSUTF8StringEncoding];
        SGAppleAutoMixPlanData *plan = (fromURI.length && toURI.length) ? SGAppleAutoMixCachedPlan(fromURI, toURI) : nil;
        if (plan) {
            SGCoreThreadScratch *s = sg_thread_scratch();
            if (s) {
                sg_free_scratch_buffers(s);
                memset(s->entry, 0, sizeof(s->entry));

                // Map header: 1 bucket pointing to &map.firstNode, which points to entry.
                s->map.buckets = &s->bucket0;
                s->map.bucketCount = 1;
                s->map.firstNode = s->entry;
                s->map.size = 1;
                s->map.maxLoadFactor = 1.0f;
                s->bucket0 = &s->map.firstNode;

                // Node key: (uidA, uidB, uriA, uriB), shallow-copied for this synchronous find().
                memcpy(s->entry + 0x10, (const uint8_t *)outItem + 0x18, 24);
                memcpy(s->entry + 0x28, (const uint8_t *)inItem + 0x18, 24);
                memcpy(s->entry + 0x40, (const uint8_t *)outItem + 0x48, 24);
                memcpy(s->entry + 0x58, (const uint8_t *)inItem + 0x48, 24);
                uint64_t hash = gCoreKeyHashFn((uint8_t *)&s->map + 0x18, s->entry + 0x10);
                *(uint64_t *)(s->entry + 0x08) = hash;

                // Payload at entry + 0x70 (size 0x460), curve vector offsets verified in Spotify 9.2.6 (0x109160f8c & 0x103b5b8c0).
                uint8_t *payload = s->entry + 0x70;
                *(int64_t *)(payload + 0x000) = plan.outStartMs;
                *(int64_t *)(payload + 0x008) = plan.outDurationMs;
                sg_fill_curve_vec(payload, 0x010, plan.outGainCurves, s);

                *(int64_t *)(payload + 0x208) = plan.inStartMs;
                *(int64_t *)(payload + 0x210) = plan.inDurationMs;
                sg_fill_curve_vec(payload, 0x218, plan.inGainCurves, s);

                uint32_t fxSlots = 0;
                if (atomic_load_explicit(&gCoreCurveEffects, memory_order_relaxed)) {
                    // Outgoing EQ / Filter / Echo / Reverb curves (+0x028..+0x178)
                    fxSlots += sg_fill_curve_vec(payload, 0x028, plan.outEqLowCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x040, plan.outEqMidCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x058, plan.outEqHighCurves, s) ? 1u : 0u;
                    if (sg_fill_curve_vec(payload, 0x070, plan.outFilterCutoffCurves, s)) {
                        fxSlots++;
                        fxSlots += sg_fill_curve_vec(payload, 0x088, plan.outFilterResonanceCurves, s) ? 1u : 0u;
                    }
                    fxSlots += sg_fill_curve_vec(payload, 0x0a0, plan.outEchoSendCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x0b8, plan.outEchoDryWetCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x0d0, plan.outEchoDelayTimeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x0e8, plan.outEchoFeedbackCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x100, plan.outReverbSendCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x118, plan.outReverbDryWetCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x130, plan.outReverbRoomSizeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x148, plan.outReverbDecayTimeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x160, plan.outReverbDampingCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x178, plan.outReverbBrightnessCurves, s) ? 1u : 0u;

                    // Incoming EQ / Filter / Echo / Reverb curves (+0x230..+0x380)
                    fxSlots += sg_fill_curve_vec(payload, 0x230, plan.inEqLowCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x248, plan.inEqMidCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x260, plan.inEqHighCurves, s) ? 1u : 0u;
                    if (sg_fill_curve_vec(payload, 0x278, plan.inFilterCutoffCurves, s)) {
                        fxSlots++;
                        fxSlots += sg_fill_curve_vec(payload, 0x290, plan.inFilterResonanceCurves, s) ? 1u : 0u;
                    }
                    fxSlots += sg_fill_curve_vec(payload, 0x2a8, plan.inEchoSendCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x2c0, plan.inEchoDryWetCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x2d8, plan.inEchoDelayTimeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x2f0, plan.inEchoFeedbackCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x308, plan.inReverbSendCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x320, plan.inReverbDryWetCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x338, plan.inReverbRoomSizeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x350, plan.inReverbDecayTimeCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x368, plan.inReverbDampingCurves, s) ? 1u : 0u;
                    fxSlots += sg_fill_curve_vec(payload, 0x380, plan.inReverbBrightnessCurves, s) ? 1u : 0u;
                    if (fxSlots > 0) atomic_fetch_add_explicit(&gCoreEffectInjectCount, 1, memory_order_relaxed);
                }

                *(int64_t *)(payload + 0x3e0) = plan.overlapMs;
                sg_fill_speed_vec(payload, 0x3e8, plan.speedPoints, &s->speedPts);

                // Trailing metadata strings at entry+0x4d0/0x4e8 remain zeroed (empty SSO); valid byte at +0x500.
                s->entry[0x500] = 1;
                sg_injected_record(fromURI, toURI);

                uint32_t hit = atomic_fetch_add_explicit(&gCoreMapHitCount, 1, memory_order_relaxed);
                if (hit < 32) {
                    SGLog(@"automix core: injected %@ -> %@ out=%lld/%lldms in=%lld/%lldms overlap=%lldms speedPts=%lu ratio=%.4f fxSlots=%u fx=[%@] (hit %u)",
                          fromURI, toURI, (long long)plan.outStartMs, (long long)plan.outDurationMs,
                          (long long)plan.inStartMs, (long long)plan.inDurationMs, (long long)plan.overlapMs,
                          (unsigned long)plan.speedPoints.count, plan.speedRatio, fxSlots,
                          fxSlots ? [plan.activeEffectLabels componentsJoinedByString:@","] : @"off", hit + 1);
                }
                result = &s->map;
            }
        }
    }
    return result ? result : gOrigMap(self);
}

extern void sg_core_state_trampoline(void);
extern void sg_core_map_trampoline(void);
extern void sg_core_automix_trampoline(void);

__asm__(
    ".text\n"
    ".p2align 2\n"
    ".globl _sg_core_state_trampoline\n"
    "_sg_core_state_trampoline:\n"
    "stp x29, x30, [sp, #-0x10]!\n"
    "mov x29, sp\n"
    "mov x1, x30\n"
    "bl _sg_core_state_hook\n"
    "ldp x29, x30, [sp], #0x10\n"
    "ret\n"

    ".p2align 2\n"
    ".globl _sg_core_map_trampoline\n"
    "_sg_core_map_trampoline:\n"
    "stp x29, x30, [sp, #-0x10]!\n"
    "mov x29, sp\n"
    "mov x1, x30\n"
    "mov x2, x23\n"
    "mov x3, x27\n"
    "bl _sg_core_map_hook\n"
    "ldp x29, x30, [sp], #0x10\n"
    "ret\n"

    ".p2align 2\n"
    ".globl _sg_core_automix_trampoline\n"
    "_sg_core_automix_trampoline:\n"
    "adrp x9, _gSGCoreBypassAutomix@PAGE\n"
    "ldr  w9, [x9, _gSGCoreBypassAutomix@PAGEOFF]\n"
    "cbz  w9, 1f\n"
    "adrp x10, _gSGCoreAutomixBypassCount@PAGE\n"
    "add  x10, x10, _gSGCoreAutomixBypassCount@PAGEOFF\n"
    "2:\n"
    "ldxr w11, [x10]\n"
    "add  w11, w11, #1\n"
    "stxr w12, w11, [x10]\n"
    "cbnz w12, 2b\n"
    "mov  x0, x8\n"
    "adrp x16, _gSGCorePassthroughFn@PAGE\n"
    "ldr  x16, [x16, _gSGCorePassthroughFn@PAGEOFF]\n"
    "br   x16\n"
    "1:\n"
    "adrp x16, _gSGCoreOrigAutomixFn@PAGE\n"
    "ldr  x16, [x16, _gSGCoreOrigAutomixFn@PAGEOFF]\n"
    "br   x16\n"
);

static BOOL sg_patch_vtable_slot(uintptr_t slotAddr, void *replacement) {
    long pageSize = sysconf(_SC_PAGESIZE);
    if (pageSize <= 0) pageSize = 16384;
    uintptr_t page = slotAddr & ~((uintptr_t)pageSize - 1);
    kern_return_t kr = vm_protect(mach_task_self(), page, (vm_size_t)pageSize, false,
                                  VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (kr != KERN_SUCCESS) {
        SGLog(@"automix core: vm_protect rw failed (%d) for %#llx", kr, (unsigned long long)slotAddr);
        return NO;
    }
    *(uintptr_t *)slotAddr = (uintptr_t)replacement;
    vm_protect(mach_task_self(), page, (vm_size_t)pageSize, false, VM_PROT_READ);
    return *(uintptr_t *)slotAddr == (uintptr_t)replacement;
}

void SGAppleAutoMixInstallCoreHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        uint32_t count = _dyld_image_count();
        uint32_t mainIndex = UINT32_MAX;
        for (uint32_t i = 0; i < count; i++) {
            const char *name = _dyld_get_image_name(i);
            if (name && strstr(name, "/Spotify.app/Spotify")) { mainIndex = i; break; }
        }
        if (mainIndex == UINT32_MAX) {
            SGLog(@"automix core: Spotify main image not found");
            return;
        }
        gCoreSlide = (uintptr_t)_dyld_get_image_vmaddr_slide(mainIndex);

        uintptr_t slotPred    = gCoreSlide + kSlotPredicateVA;
        uintptr_t slotState   = gCoreSlide + kSlotStateVA;
        uintptr_t slotMap     = gCoreSlide + kSlotMapVA;
        uintptr_t slotAutomix = gCoreSlide + kSlotAutomixVA;

        uintptr_t expPred    = gCoreSlide + kOrigPredicateVA;
        uintptr_t expState   = gCoreSlide + kOrigStateVA;
        uintptr_t expMap     = gCoreSlide + kOrigMapVA;
        uintptr_t expAutomix = gCoreSlide + kOrigAutomixVA;

        if (*(uintptr_t *)slotPred != expPred ||
            *(uintptr_t *)slotState != expState ||
            *(uintptr_t *)slotMap != expMap ||
            *(uintptr_t *)slotAutomix != expAutomix) {
            SGLog(@"automix core: vtable mismatch (pred=%d state=%d map=%d automix=%d), skipping 9.2.6 core hooks",
                  *(uintptr_t *)slotPred == expPred,
                  *(uintptr_t *)slotState == expState,
                  *(uintptr_t *)slotMap == expMap,
                  *(uintptr_t *)slotAutomix == expAutomix);
            return;
        }

        // Prepare synthetic Auto(0xf) state struct once before enabling hooks.
        memset(gFakeAutoState, 0, sizeof(gFakeAutoState));
        *(uint32_t *)(gFakeAutoState + 0x00) = 0xf;
        float one = 1.0f;
        memcpy(gFakeAutoState + 0x68 + 0x20, &one, sizeof(one));

        gOrigPredicate = (SGPredicateFn)expPred;
        gOrigState = (SGContextGetterFn)expState;
        gOrigMap = (SGContextGetterFn)expMap;
        gCoreKeyHashFn = (SGKeyHashFn)(gCoreSlide + kKeyHashFnVA);
        gSGCoreOrigAutomixFn = (void *)expAutomix;
        gSGCorePassthroughFn = (void *)(gCoreSlide + kPassthroughFnVA);

        BOOL ok = sg_patch_vtable_slot(slotState, (void *)&sg_core_state_trampoline) &&
                  sg_patch_vtable_slot(slotMap, (void *)&sg_core_map_trampoline) &&
                  sg_patch_vtable_slot(slotAutomix, (void *)&sg_core_automix_trampoline) &&
                  sg_patch_vtable_slot(slotPred, (void *)&sg_core_predicate_hook);
        if (!ok) {
            // Roll back any partially patched slots so core remains untouched.
            sg_patch_vtable_slot(slotPred, (void *)expPred);
            sg_patch_vtable_slot(slotAutomix, (void *)expAutomix);
            sg_patch_vtable_slot(slotMap, (void *)expMap);
            sg_patch_vtable_slot(slotState, (void *)expState);
            SGLog(@"automix core: failed patching vtable slots, rolled back");
            return;
        }
        gCoreInstalled = YES;
        SGLog(@"automix core: Spotify 9.2.6 AutomixAuto core hooks armed (slide=%#llx)",
              (unsigned long long)gCoreSlide);
    });
}

NSString *SGAppleAutoMixCoreDiagnosticsSummary(void) {
    if (!gCoreInstalled) return @"Core AutomixAuto hooks: inactive";
    return [NSString stringWithFormat:@"Core AutomixAuto hooks: active=%u fx=%u pred=%u state=%u lookups=%u hits=%u fxHits=%u bypass=%u",
            atomic_load_explicit(&gCoreActive, memory_order_relaxed),
            atomic_load_explicit(&gCoreCurveEffects, memory_order_relaxed),
            atomic_load_explicit(&gCorePredicateAllowCount, memory_order_relaxed),
            atomic_load_explicit(&gCoreStateInjectCount, memory_order_relaxed),
            atomic_load_explicit(&gCoreMapLookupCount, memory_order_relaxed),
            atomic_load_explicit(&gCoreMapHitCount, memory_order_relaxed),
            atomic_load_explicit(&gCoreEffectInjectCount, memory_order_relaxed),
            atomic_load_explicit(&gSGCoreAutomixBypassCount, memory_order_relaxed)];
}

#else

static _Atomic uint32_t gCoreCurveEffects = 1;
void SGAppleAutoMixCoreNotifyPlanAvailability(BOOL hasPlans) { (void)hasPlans; }
void SGAppleAutoMixCoreSetActive(BOOL active) { (void)active; }
void SGAppleAutoMixCoreHoldSkip(BOOL hold) { (void)hold; }
BOOL SGAppleAutoMixCoreSkipHeld(void) { return NO; }
void SGAppleAutoMixCoreSetCurveEffectsEnabled(BOOL enabled) { atomic_store_explicit(&gCoreCurveEffects, enabled ? 1u : 0u, memory_order_relaxed); }
BOOL SGAppleAutoMixCoreCurveEffectsEnabled(void) { return atomic_load_explicit(&gCoreCurveEffects, memory_order_relaxed) != 0; }
BOOL SGAppleAutoMixCoreHooksInstalled(void) { return NO; }
BOOL SGAppleAutoMixCoreHasInjectedPair(NSString *fromURI, NSString *toURI) { (void)fromURI; (void)toURI; return NO; }
void SGAppleAutoMixInstallCoreHooks(void) {}
NSString *SGAppleAutoMixCoreDiagnosticsSummary(void) { return @"Core AutomixAuto hooks: unsupported arch"; }

#endif
