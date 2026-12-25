// Apple Music TransitionPlanner bridge, analysis cache (memory + disk), ISRC resolution,
// and thread-safe plan cache read by Spotify 9.2.6's core AutomixAuto transform hook.

#import "SGAppleAutoMix.h"
#import "AutoMixMetadataProvider.h"
#import "Core/SGDataRoot.h"
#import "Core/SGLog.h"
#import "Shared/AnimatedArtwork/SGMotionCatalog.h"
#import "Shared/Haptics/Haptics.h"
#import <dlfcn.h>
#include <stdlib.h>
#include <string.h>

extern char *SGAppleAutoMixPlan(const char *fromJSON, const char *toJSON, char **errorOut);
extern void SGAppleAutoMixCoreNotifyPlanAvailability(BOOL hasPlans);

static NSString *sg_string(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

// Every weak-imported Swift symbol SGAppleAutoMixPlan calls. A missing one is bound to address 0 by
// dyld, so checking only TransitionPlannerVMn let iOS 26.1 enter the planner and jump to 0 on the
// FailureReason metadata accessor. Fail closed unless every symbol is actually exported.
static const char *const kSonicKitRequiredSymbols[] = {
    "$s015_SonicKit_MusicB9_Packages10TransitionVMa",
    "$s015_SonicKit_MusicB9_Packages10TransitionVMn",
    "$s015_SonicKit_MusicB9_Packages10TransitionVSEAAMc",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV10transition4from2to8criterias6ResultOyAA0E0VAC13FailureReasonOGAC4SongV_ApC8CriteriaVtKF",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV13ConfigurationV7defaultAEvgZ",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV13FailureReasonOMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV13FailureReasonOMn",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV13configurationA2C13ConfigurationV_tKcfC",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV2IDVyAGSScfC",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV2id8duration8analysis7contextA2E2IDV_SdSgAE8AnalysisOSgAE7ContextVSgtKcfC",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV7ContextVMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV7ContextVMn",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV8AnalysisOMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV8AnalysisOMn",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongV8AnalysisOSeAAMc",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV4SongVMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV8CriteriaV7defaultAEvgZ",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerV8CriteriaVMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerVMa",
    "$s015_SonicKit_MusicB9_Packages17TransitionPlannerVMn",
};

static NSString *sg_first_missing_sonickit_symbol(void *handle) {
    for (size_t i = 0; i < sizeof(kSonicKitRequiredSymbols) / sizeof(kSonicKitRequiredSymbols[0]); i++) {
        if (!dlsym(handle, kSonicKitRequiredSymbols[i])) return @(kSonicKitRequiredSymbols[i]);
    }
    return nil;
}

BOOL SGAppleAutoMixPlannerAvailable(void) {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // The weak imports are bound to _SonicKit_MusicKit itself. RTLD_FIRST keeps dlsym from finding a
        // symbol in a dependency while the weak stub is still null; the planner ABI is only verified on 27.
        if (@available(iOS 27.0, *)) {
            void *handle = dlopen("/System/Library/PrivateFrameworks/_SonicKit_MusicKit.framework/_SonicKit_MusicKit",
                                  RTLD_LAZY | RTLD_GLOBAL | RTLD_FIRST);
            if (!handle) {
                SGLog(@"automix apple: planner unavailable (framework not loaded)");
                return;
            }
            NSString *missing = sg_first_missing_sonickit_symbol(handle);
            available = missing == nil;
            SGLog(@"automix apple: planner %@%@", available ? @"available" : @"unavailable",
                  missing ? [NSString stringWithFormat:@" (missing %@)", missing] : @"");
        } else {
            SGLog(@"automix apple: planner unavailable (needs iOS 27)");
        }
    });
    return available;
}

#pragma mark - Thread-safe transition plan cache (read on Spotify's core timeline thread)

static const NSUInteger kMaxCachedPlans = 48;
static NSLock *sg_planLock;
static NSMutableDictionary<NSString *, SGAppleAutoMixPlanData *> *sg_planCache;
static NSMutableArray<NSString *> *sg_planOrder;

static void sg_plan_cache_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_planLock = [NSLock new];
        sg_planCache = [NSMutableDictionary dictionary];
        sg_planOrder = [NSMutableArray array];
    });
}

static NSString *sg_pair_key(NSString *fromURI, NSString *toURI) {
    if (!fromURI.length || !toURI.length) return nil;
    return [NSString stringWithFormat:@"%@|%@", fromURI, toURI];
}

static void sg_store_plan(NSString *fromURI, NSString *toURI, SGAppleAutoMixPlanData *plan) {
    NSString *key = sg_pair_key(fromURI, toURI);
    if (!key.length || !plan) return;
    sg_plan_cache_init();
    [sg_planLock lock];
    [sg_planOrder removeObject:key];
    [sg_planOrder addObject:key];
    sg_planCache[key] = plan;
    while (sg_planOrder.count > kMaxCachedPlans) {
        NSString *oldest = sg_planOrder.firstObject;
        [sg_planOrder removeObjectAtIndex:0];
        [sg_planCache removeObjectForKey:oldest];
    }
    BOOL hasAny = sg_planCache.count > 0;
    [sg_planLock unlock];
    SGAppleAutoMixCoreNotifyPlanAvailability(hasAny);
}

SGAppleAutoMixPlanData *SGAppleAutoMixCachedPlan(NSString *fromURI, NSString *toURI) {
    NSString *key = sg_pair_key(fromURI, toURI);
    if (!key.length) return nil;
    sg_plan_cache_init();
    [sg_planLock lock];
    SGAppleAutoMixPlanData *plan = sg_planCache[key];
    [sg_planLock unlock];
    return plan;
}

BOOL SGAppleAutoMixHasCachedPlan(NSString *fromURI, NSString *toURI) {
    return SGAppleAutoMixCachedPlan(fromURI, toURI) != nil;
}

BOOL SGAppleAutoMixHasAnyCachedPlan(void) {
    sg_plan_cache_init();
    [sg_planLock lock];
    BOOL any = sg_planCache.count > 0;
    [sg_planLock unlock];
    return any;
}

void SGAppleAutoMixClearPlans(void) {
    sg_plan_cache_init();
    [sg_planLock lock];
    [sg_planCache removeAllObjects];
    [sg_planOrder removeAllObjects];
    [sg_planLock unlock];
    SGAppleAutoMixCoreNotifyPlanAvailability(NO);
}

#pragma mark - Analysis cache (memory + disk, with in-flight request coalescing)

static const NSUInteger kMaxCachedAnalyses = 128;
static const NSTimeInterval kDiskAnalysisMaxAge = 14 * 24 * 3600;

static NSLock *sg_analysisLock;
static NSMutableDictionary<NSString *, NSDictionary *> *sg_analysisCache; // key -> @{@"json": ..., @"at": NSDate}
static NSMutableDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *sg_parsedFeatureCache;
static NSMutableArray<NSString *> *sg_analysisOrder;
static NSMutableDictionary<NSString *, NSMutableArray<void (^)(NSString *)> *> *sg_analysisWaiters;
static BOOL sg_analysisDiskLoaded;

static void sg_analysis_lock_init(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_analysisLock = [NSLock new];
    });
}

static dispatch_queue_t sg_disk_queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("spotihoe.automix.applecache", DISPATCH_QUEUE_SERIAL);
    });
    return q;
}

static NSURL *sg_analysis_cache_file(void) {
    return [SGDataRoot(NSCachesDirectory) URLByAppendingPathComponent:@"AutoMix/apple-analyses.plist"];
}

static void sg_analysis_cache_setup(void) {
    sg_analysis_lock_init();
    [sg_analysisLock lock];
    if (sg_analysisCache) {
        [sg_analysisLock unlock];
        return;
    }
    sg_analysisCache = [NSMutableDictionary dictionary];
    sg_parsedFeatureCache = [NSMutableDictionary dictionary];
    sg_analysisOrder = [NSMutableArray array];
    sg_analysisWaiters = [NSMutableDictionary dictionary];
    BOOL shouldLoad = !sg_analysisDiskLoaded;
    sg_analysisDiskLoaded = YES;
    [sg_analysisLock unlock];
    if (!shouldLoad) return;

    NSURL *file = sg_analysis_cache_file();
    dispatch_async(sg_disk_queue(), ^{
        NSDictionary *stored = [NSDictionary dictionaryWithContentsOfURL:file];
        if (![stored isKindOfClass:NSDictionary.class] || !stored.count) return;
        NSDate *now = NSDate.date;
        NSMutableDictionary *valid = [NSMutableDictionary dictionary];
        for (id key in stored) {
            if (![key isKindOfClass:NSString.class]) continue;
            NSDictionary *entry = stored[key];
            if (![entry isKindOfClass:NSDictionary.class]) continue;
            NSString *json = sg_string(entry[@"json"]);
            NSDate *at = [entry[@"at"] isKindOfClass:NSDate.class] ? entry[@"at"] : nil;
            if (!json.length || !at || [now timeIntervalSinceDate:at] > kDiskAnalysisMaxAge) continue;
            valid[key] = entry;
        }
        if (!valid.count) return;
        [sg_analysisLock lock];
        for (NSString *key in valid) {
            if (!sg_analysisCache[key]) {
                sg_analysisCache[key] = valid[key];
                [sg_analysisOrder addObject:key];
            }
        }
        while (sg_analysisOrder.count > kMaxCachedAnalyses) {
            NSString *oldest = sg_analysisOrder.firstObject;
            [sg_analysisOrder removeObjectAtIndex:0];
            [sg_analysisCache removeObjectForKey:oldest];
            [sg_parsedFeatureCache removeObjectForKey:oldest];
        }
        [sg_analysisLock unlock];
    });
}

static void sg_persist_analysis_cache(void) {
    NSURL *file = sg_analysis_cache_file();
    dispatch_async(sg_disk_queue(), ^{
        // Snapshot on the disk queue after the queued initial load has merged the existing entries.
        [sg_analysisLock lock];
        NSDictionary *snapshot = [sg_analysisCache copy];
        [sg_analysisLock unlock];
        [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:nil error:nil];
        [snapshot writeToURL:file atomically:YES];
    });
}

static NSString *sg_analysis_cache_key(NSDictionary *info) {
    NSString *uri = sg_string(info[@"uri"]);
    if (uri.length) return uri;
    NSString *isrc = sg_string(info[@"isrc"]);
    if (isrc.length) return isrc;
    return [NSString stringWithFormat:@"%@|%@|%.0f", info[@"title"] ?: @"", info[@"artist"] ?: @"", [info[@"durationMs"] doubleValue]];
}

static void sg_cache_analysis(NSString *key, NSString *json) {
    if (!key.length || !json.length) return;
    sg_analysis_cache_setup();
    NSDictionary<NSString *, NSNumber *> *parsed = SGAppleAutoMixFeaturesFromAnalysis(json);
    [sg_analysisLock lock];
    [sg_analysisOrder removeObject:key];
    [sg_analysisOrder addObject:key];
    sg_analysisCache[key] = @{ @"json": json, @"at": NSDate.date };
    if (parsed) sg_parsedFeatureCache[key] = parsed;
    else [sg_parsedFeatureCache removeObjectForKey:key];
    while (sg_analysisOrder.count > kMaxCachedAnalyses) {
        NSString *oldest = sg_analysisOrder.firstObject;
        [sg_analysisOrder removeObjectAtIndex:0];
        [sg_analysisCache removeObjectForKey:oldest];
        [sg_parsedFeatureCache removeObjectForKey:oldest];
    }
    [sg_analysisLock unlock];
    sg_persist_analysis_cache();
}

static NSDictionary<NSString *, NSNumber *> *sg_cached_features_for_uri(NSString *uri) {
    if (!uri.length) return nil;
    sg_analysis_cache_setup();
    [sg_analysisLock lock];
    NSDictionary<NSString *, NSNumber *> *parsed = sg_parsedFeatureCache[uri];
    NSString *json = parsed ? nil : sg_string(sg_analysisCache[uri][@"json"]);
    [sg_analysisLock unlock];
    if (parsed) return parsed;
    if (!json.length) return nil;
    parsed = SGAppleAutoMixFeaturesFromAnalysis(json);
    if (parsed) {
        [sg_analysisLock lock];
        sg_parsedFeatureCache[uri] = parsed;
        [sg_analysisLock unlock];
    }
    return parsed;
}

static void sg_fetch_analysis(NSDictionary *info, void (^done)(NSString *json)) {
    sg_analysis_cache_setup();
    NSString *key = sg_analysis_cache_key(info);
    NSString *cached = nil;
    if (key.length) {
        [sg_analysisLock lock];
        cached = sg_string(sg_analysisCache[key][@"json"]);
        [sg_analysisLock unlock];
    }
    if (cached.length) {
        done(cached);
        return;
    }
    if (key.length) {
        NSMutableArray *waiters = sg_analysisWaiters[key];
        if (waiters) {
            [waiters addObject:[done copy]];
            return;
        }
        sg_analysisWaiters[key] = [NSMutableArray arrayWithObject:[done copy]];
    }

    void (^finish)(NSString *) = ^(NSString *json) {
        if (json.length && key.length) sg_cache_analysis(key, json);
        if (key.length) {
            NSArray *callbacks = [sg_analysisWaiters[key] copy];
            [sg_analysisWaiters removeObjectForKey:key];
            for (void (^cb)(NSString *) in callbacks) cb(json);
        } else {
            done(json);
        }
    };

    NSString *uri = sg_string(info[@"uri"]) ?: @"";
    NSString *metaISRC = sg_string(info[@"isrc"]) ?: @"";
    NSString *title = sg_string(info[@"title"]) ?: @"";
    NSString *artist = sg_string(info[@"artist"]) ?: @"";
    double durationMs = [info[@"durationMs"] respondsToSelector:@selector(doubleValue)] ? [info[@"durationMs"] doubleValue] : 0;

    void (^queryApple)(NSString *) = ^(NSString *resolvedISRC) {
        SGMotionSongAnalysis(resolvedISRC ?: @"", title, artist, durationMs, finish);
    };

    // Spotify track metadata rarely carries ISRC directly; query SpotiHoe's shared ISRC cache
    // (from Spotify extended metadata) so Apple Music matches the exact master recording.
    if (metaISRC.length || ![uri hasPrefix:@"spotify:track:"]) {
        queryApple(metaISRC);
        return;
    }
    __block BOOL resolved = NO;
    SGSpotifyISRC(uri, 1, ^(NSString *isrc) {
        if (resolved) return;
        resolved = YES;
        queryApple(isrc);
    });
    // Do not stall planning if Spotify extended-metadata ISRC takes too long; fall back to scored search.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (resolved) return;
        resolved = YES;
        queryApple(@"");
    });
}

#pragma mark - Planner pipeline (serial background worker + pair coalescing)

static dispatch_queue_t sg_plan_queue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("spotihoe.automix.appleplan", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static NSMutableDictionary<NSString *, NSMutableArray<void (^)(SGAppleAutoMixPlanData *, NSString *)> *> *sg_pairWaiters;

static void sg_run_plan_pair(NSDictionary *fromInfo, NSDictionary *toInfo, BOOL prewarm,
                             void (^completion)(SGAppleAutoMixPlanData *plan, NSString *reason)) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_run_plan_pair(fromInfo, toInfo, prewarm, completion);
        });
        return;
    }
    NSString *fromURI = sg_string(fromInfo[@"uri"]) ?: @"";
    NSString *toURI = sg_string(toInfo[@"uri"]) ?: @"";
    NSString *pairKey = sg_pair_key(fromURI, toURI);
    if (!pairKey.length) {
        if (completion) completion(nil, @"missing track URI");
        return;
    }
    if ([fromURI isEqualToString:toURI]) {
        if (completion) completion(nil, @"same track");
        return;
    }
    if (!SGAppleAutoMixPlannerAvailable()) {
        if (completion) completion(nil, @"planner unavailable");
        return;
    }
    SGAppleAutoMixPlanData *existing = SGAppleAutoMixCachedPlan(fromURI, toURI);
    if (existing) {
        if (completion) completion(existing, @"cached");
        return;
    }

    if (!sg_pairWaiters) sg_pairWaiters = [NSMutableDictionary dictionary];
    NSMutableArray *waiters = sg_pairWaiters[pairKey];
    if (waiters) {
        if (completion) [waiters addObject:[completion copy]];
        return;
    }
    NSMutableArray *list = [NSMutableArray array];
    if (completion) [list addObject:[completion copy]];
    sg_pairWaiters[pairKey] = list;

    void (^finish)(SGAppleAutoMixPlanData *, NSString *) = ^(SGAppleAutoMixPlanData *plan, NSString *reason) {
        NSArray *callbacks = [sg_pairWaiters[pairKey] copy];
        [sg_pairWaiters removeObjectForKey:pairKey];
        for (void (^cb)(SGAppleAutoMixPlanData *, NSString *) in callbacks) cb(plan, reason);
    };

    NSString *fromTitle = sg_string(fromInfo[@"title"]) ?: @"", *fromArtist = sg_string(fromInfo[@"artist"]) ?: @"";
    NSString *toTitle = sg_string(toInfo[@"title"]) ?: @"", *toArtist = sg_string(toInfo[@"artist"]) ?: @"";
    double fromDurMs = [fromInfo[@"durationMs"] respondsToSelector:@selector(doubleValue)] ? [fromInfo[@"durationMs"] doubleValue] : 0;
    double toDurMs = [toInfo[@"durationMs"] respondsToSelector:@selector(doubleValue)] ? [toInfo[@"durationMs"] doubleValue] : 0;
    SGLog(@"automix apple: %@ %@ (%@) -> %@ (%@)", prewarm ? @"preplan" : @"plan",
          fromTitle, fromArtist, toTitle, toArtist);

    __block NSString *fromJSON = nil, *toJSON = nil;
    __block NSInteger pending = 2;
    __block BOOL launched = NO;

    dispatch_block_t check = ^{
        if (launched || pending > 0) return;
        launched = YES;
        if (!fromJSON.length || !toJSON.length) {
            NSString *why = !fromJSON.length && !toJSON.length ? @"no Apple analysis for either track"
                : (!fromJSON.length ? @"no Apple analysis for current track" : @"no Apple analysis for next track");
            SGLog(@"automix apple: %@ (%@)", why, pairKey);
            finish(nil, why);
            return;
        }
        double fromBPM = SGAppleAutoMixBPMFromAnalysis(fromJSON);
        double toBPM = SGAppleAutoMixBPMFromAnalysis(toJSON);
        dispatch_async(sg_plan_queue(), ^{
            char *errorOut = NULL;
            char *planCS = SGAppleAutoMixPlan(fromJSON.UTF8String, toJSON.UTF8String, &errorOut);
            NSDictionary *rawPlan = nil;
            NSString *error = nil;
            if (planCS) {
                NSData *data = [NSData dataWithBytes:planCS length:strlen(planCS)];
                id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                rawPlan = [parsed isKindOfClass:NSDictionary.class] ? parsed : nil;
                if (!rawPlan) error = @"planner JSON did not parse";
                free(planCS);
            } else if (errorOut) {
                error = [NSString stringWithUTF8String:errorOut];
                free(errorOut);
            } else {
                error = @"planner returned no result";
            }
            SGAppleAutoMixPlanData *plan = rawPlan
                ? SGAppleAutoMixPlanFromTransition(rawPlan, fromBPM, toBPM, fromDurMs, toDurMs) : nil;
            if (!plan && !error) error = @"plan has no usable overlap";

            dispatch_async(dispatch_get_main_queue(), ^{
                if (!plan) {
                    SGLog(@"automix apple: plan failed for %@ (%@)", pairKey, error ?: @"unknown");
                    finish(nil, error ?: @"plan failed");
                    return;
                }
                sg_store_plan(fromURI, toURI, plan);
                SGLog(@"automix apple: plan ready %@ out=%lld/%lldms in=%lld/%lldms overlap=%lldms bpm=%.1f->%.1f ratio=%.4f speedPts=%lu fx=[%@] params=[%@]",
                      pairKey, (long long)plan.outStartMs, (long long)plan.outDurationMs,
                      (long long)plan.inStartMs, (long long)plan.inDurationMs, (long long)plan.overlapMs,
                      plan.fromBPM, plan.toBPM, plan.speedRatio, (unsigned long)plan.speedPoints.count,
                      [plan.activeEffectLabels componentsJoinedByString:@","],
                      [plan.automationParameterIDs componentsJoinedByString:@","]);
                finish(plan, @"ok");
            });
        });
    };

    sg_fetch_analysis(fromInfo, ^(NSString *json) {
        fromJSON = json;
        pending--;
        check();
    });
    sg_fetch_analysis(toInfo, ^(NSString *json) {
        toJSON = json;
        pending--;
        check();
    });
}

void SGAppleAutoMixPlanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                            void (^completion)(SGAppleAutoMixPlanData *plan, NSString *reason)) {
    sg_run_plan_pair(fromInfo, toInfo, NO, completion);
}

void SGAppleAutoMixPreplanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                               void (^completion)(SGAppleAutoMixPlanData *plan)) {
    sg_run_plan_pair(fromInfo, toInfo, YES, ^(SGAppleAutoMixPlanData *plan, NSString *reason) {
        if (completion) completion(plan);
    });
}

#pragma mark - Metadata provider bridge (Apple BPM/key/energy for Smart Queue Shuffle)

@interface SGAppleFeatureBatchPump : NSObject
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic) NSUInteger nextIndex;
@property (nonatomic) NSUInteger active;
@property (nonatomic) BOOL finished;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *results;
@property (nonatomic, copy) void (^onDone)(NSDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *results);
- (void)start;
- (void)finishIfNeeded;
@end

@implementation SGAppleFeatureBatchPump
- (void)finishIfNeeded {
    if (self.finished) return;
    self.finished = YES;
    NSDictionary *snapshot = [self.results copy];
    void (^done)(NSDictionary *) = self.onDone;
    self.onDone = nil;
    if (done) done(snapshot);
}
- (void)start {
    if (self.finished) return;
    while (self.active < 4 && self.nextIndex < self.items.count) {
        NSDictionary *info = self.items[self.nextIndex++];
        NSString *uri = sg_string(info[@"uri"]);
        if (!uri.length) continue;
        self.active++;
        sg_fetch_analysis(info, ^(NSString *json) {
            if (!self.finished && json.length) {
                NSDictionary<NSString *, NSNumber *> *feat = sg_cached_features_for_uri(uri) ?: SGAppleAutoMixFeaturesFromAnalysis(json);
                if (feat) self.results[uri] = feat;
            }
            if (self.active > 0) self.active--;
            if (self.nextIndex >= self.items.count && self.active == 0) {
                [self finishIfNeeded];
            } else {
                [self start];
            }
        });
    }
    if (self.nextIndex >= self.items.count && self.active == 0) {
        [self finishIfNeeded];
    }
}
@end

void SGAppleAutoMixRegisterMetadataBridge(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_analysis_cache_setup();
        SGAutoMixRegisterAppleFeatureProviders(
            ^NSDictionary<NSString *, NSNumber *> *(NSString *uri) {
                return sg_cached_features_for_uri(uri);
            },
            ^(NSArray<NSDictionary *> *trackInfos, void (^completion)(NSDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *results)) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (!trackInfos.count) {
                        if (completion) completion(@{});
                        return;
                    }
                    SGAppleFeatureBatchPump *pump = [SGAppleFeatureBatchPump new];
                    pump.items = trackInfos;
                    pump.results = [NSMutableDictionary dictionary];
                    pump.onDone = completion;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        [pump finishIfNeeded];
                    });
                    [pump start];
                });
            });
    });
}
