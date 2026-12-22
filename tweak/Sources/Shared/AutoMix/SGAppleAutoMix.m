// Apple Music TransitionPlanner bridge, analysis cache (memory + disk), ISRC resolution,
// and thread-safe plan cache read by Spotify 9.2.6's core AutomixAuto transform hook.

#import "SGAppleAutoMix.h"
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

BOOL SGAppleAutoMixPlannerAvailable(void) {
    static BOOL available;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *handle = dlopen("/System/Library/PrivateFrameworks/_SonicKit_MusicKit.framework/_SonicKit_MusicKit", RTLD_LAZY | RTLD_GLOBAL);
        if (!handle) handle = dlopen("/System/Library/PrivateFrameworks/_SonicKit_MusicKit_Packages.framework/_SonicKit_MusicKit_Packages", RTLD_LAZY | RTLD_GLOBAL);
        if (handle && dlsym(handle, "$s015_SonicKit_MusicB9_Packages17TransitionPlannerVMn")) available = YES;
        SGLog(@"automix apple: planner %@", available ? @"available" : @"unavailable");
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

static NSMutableDictionary<NSString *, NSDictionary *> *sg_analysisCache; // key -> @{@"json": ..., @"at": NSDate}
static NSMutableArray<NSString *> *sg_analysisOrder;
static NSMutableDictionary<NSString *, NSMutableArray<void (^)(NSString *)> *> *sg_analysisWaiters;
static BOOL sg_analysisDiskLoaded;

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
    if (sg_analysisCache) return;
    sg_analysisCache = [NSMutableDictionary dictionary];
    sg_analysisOrder = [NSMutableArray array];
    sg_analysisWaiters = [NSMutableDictionary dictionary];
    if (sg_analysisDiskLoaded) return;
    sg_analysisDiskLoaded = YES;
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
        dispatch_async(dispatch_get_main_queue(), ^{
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
            }
        });
    });
}

static void sg_persist_analysis_cache(void) {
    NSDictionary *snapshot = [sg_analysisCache copy];
    NSURL *file = sg_analysis_cache_file();
    dispatch_async(sg_disk_queue(), ^{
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
    [sg_analysisOrder removeObject:key];
    [sg_analysisOrder addObject:key];
    sg_analysisCache[key] = @{ @"json": json, @"at": NSDate.date };
    while (sg_analysisOrder.count > kMaxCachedAnalyses) {
        NSString *oldest = sg_analysisOrder.firstObject;
        [sg_analysisOrder removeObjectAtIndex:0];
        [sg_analysisCache removeObjectForKey:oldest];
    }
    sg_persist_analysis_cache();
}

static void sg_fetch_analysis(NSDictionary *info, void (^done)(NSString *json)) {
    sg_analysis_cache_setup();
    NSString *key = sg_analysis_cache_key(info);
    NSString *cached = key.length ? sg_string(sg_analysisCache[key][@"json"]) : nil;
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
    if (!SGAppleAutoMixPlannerAvailable()) {
        if (completion) completion(nil, @"planner unavailable");
        return;
    }
    NSString *fromURI = sg_string(fromInfo[@"uri"]) ?: @"";
    NSString *toURI = sg_string(toInfo[@"uri"]) ?: @"";
    NSString *pairKey = sg_pair_key(fromURI, toURI);
    if (!pairKey.length) {
        if (completion) completion(nil, @"missing track URI");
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
                SGLog(@"automix apple: plan ready %@ out=%lld/%lldms in=%lld/%lldms overlap=%lldms bpm=%.1f->%.1f ratio=%.4f speedPts=%lu params=[%@]",
                      pairKey, (long long)plan.outStartMs, (long long)plan.outDurationMs,
                      (long long)plan.inStartMs, (long long)plan.inDurationMs, (long long)plan.overlapMs,
                      plan.fromBPM, plan.toBPM, plan.speedRatio, (unsigned long)plan.speedPoints.count,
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
