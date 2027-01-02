#import "AutoMix.h"
#import "AutoMixEchoOutDSP.h"
#import "SGAutoMixDualDeckController.h"
#import "AutoMixMetadataProvider.h"
#import "AutoMixPlayerBridge.h"
#import "SGAppleAutoMix.h"
#import "AutoMixQueueEngine.h"
#import "AutoMixTelemetry.h"
#import "SGTransitionFacts.h"
#import "SGTransitionFactsInternal.h"
#import "Core/SGPrefs.h"
#import "Core/SGLog.h"
#import "Shared/Lossless/SGLosslessStore.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Sing/Sing.h"
#import <objc/message.h>
#include <math.h>

BOOL SGAutoMixSingIsOn(void) {
    return SGSingOn();
}

static id sg_preferences;
static id sg_state;
static __weak id sg_player;
static NSUInteger sg_writeDepth;
static BOOL sg_shuffling;
static NSUInteger sg_shuffleGeneration;
static NSString *sg_applied;
static NSString *sg_lastShuffledContextURI;
static NSString *sg_shuffleRetryContextURI;
static NSUInteger sg_shuffleRetryCount;
static NSString *sg_shuffleGiveUpContextURI;
static NSTimeInterval sg_shuffleGiveUpUntil;
static NSString *sg_expectedNextURI;
static NSTimeInterval sg_expectedNextUntil;
static NSString *sg_lastPrefetchPairKey;
static NSString *sg_promptedContextURI;
static NSString *sg_armedPairKey;
static NSString *sg_status = @"Waiting for Spotify's player";
static NSString *sg_lastTransition, *sg_lastTrackURI, *sg_lastTrackUID, *sg_lastEngine;
static NSString *const kLegacySavedPreferences = @"spotihoe.automix.savedPreferences";
static BOOL sg_preserveEchoTail;
static NSTimeInterval sg_echoArmedAt;
static double sg_echoArmedRemaining, sg_echoArmedRate;
static BOOL sg_dualDeckRetryScheduled;
static uint64_t sg_dualDeckArmGeneration;
static NSMutableSet<NSString *> *sg_dualDeckFailedPairs;
static double sg_lastPosition;
static double sg_lastDuration;
static NSUInteger sg_skipHoldGeneration;

static NSString *sg_reportURI, *sg_reportUID;
static double sg_reportPosition;
static NSTimeInterval sg_reportTimestamp;
static double sg_reportRate;
static BOOL sg_reportPaused;

void SGAutoMixBeginInternalPreferencesWrite(void) {
    sg_writeDepth++;
}

void SGAutoMixEndInternalPreferencesWrite(void) {
    if (sg_writeDepth > 0) sg_writeDepth--;
}

static BOOL writingPreferences(void) {
    return sg_writeDepth > 0;
}

id SGAutoMixSpotifyPreferences(void) {
    return sg_preferences;
}

static id get(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return [object respondsToSelector:selector] ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static BOOL available(id preferences) {
    for (NSString *selector in @[@"audioAutomix", @"setAudioAutomix:", @"audioCrossfade", @"setAudioCrossfade:",
                                 @"audioCrossfadeTime", @"setAudioCrossfadeTime:"]) {
        if (![preferences respondsToSelector:NSSelectorFromString(selector)]) return NO;
    }
    return YES;
}

static BOOL readBool(id preferences, NSString *name) {
    return ((BOOL (*)(id, SEL))objc_msgSend)(preferences, NSSelectorFromString(name));
}

static NSInteger readTime(id preferences) {
    return ((NSInteger (*)(id, SEL))objc_msgSend)(preferences, NSSelectorFromString(@"audioCrossfadeTime"));
}

static void setStatus(NSString *status) {
    if ([sg_status isEqualToString:status]) return;
    sg_status = [status copy];
    SGLog(@"automix: %@", status);
    [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixStatusDidChangeNotification object:nil];
}

static NSString *sg_lastWriteKey;
static NSTimeInterval sg_lastWriteTime = 0;

static BOOL writePreferences(BOOL automix, BOOL crossfade, NSInteger time) {
    if (!available(sg_preferences)) return NO;
    SGAutoMixBeginInternalPreferencesWrite();
    @try {
        if (readTime(sg_preferences) != time)
            ((void (*)(id, SEL, NSInteger))objc_msgSend)(sg_preferences, NSSelectorFromString(@"setAudioCrossfadeTime:"), time);
        if (readBool(sg_preferences, @"audioCrossfade") != crossfade)
            ((void (*)(id, SEL, BOOL))objc_msgSend)(sg_preferences, NSSelectorFromString(@"setAudioCrossfade:"), crossfade);
        if (readBool(sg_preferences, @"audioAutomix") != automix)
            ((void (*)(id, SEL, BOOL))objc_msgSend)(sg_preferences, NSSelectorFromString(@"setAudioAutomix:"), automix);
        return YES;
    } @catch (NSException *exception) {
        SGLog(@"automix: preferences failed: %@", exception.reason);
        return NO;
    } @finally {
        SGAutoMixEndInternalPreferencesWrite();
    }
}

static void restoreOriginalPreferences(void) {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:kLegacySavedPreferences];
    SGTransitionSettings saved;
    if (!SGAutoMixOriginalTransitionSettings(&saved)) return;
    if (writePreferences(saved.automix, saved.crossfade, saved.milliseconds)) sg_applied = nil;
}

void SGAutoMixRestorePreferences(void) {
    if (NSThread.isMainThread) restoreOriginalPreferences();
}

static NSDictionary *metadata(id track) {
    id value = get(track, @"metadata");
    return [value isKindOfClass:NSDictionary.class] ? value : @{};
}

static BOOL repeatingTrack(id state) {
    id options = get(state, @"options");
    SEL selector = @selector(repeatingTrack);
    if (!options || ![options respondsToSelector:selector]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(options, selector);
}

static BOOL eligibleState(id state) {
    if (!SGPlayerPlaybackIsLocal()) return NO;
    if (repeatingTrack(state)) return NO;
    NSString *context = SGURIString(get(state, @"contextURI"));
    id track = get(state, @"track");
    if (!SGAutoMixContextAllowed(context) || !SGAutoMixTrackAllowed(SGURIString(get(track, @"URI")), get(track, @"provider"))) return NO;
    id future = get(state, @"future");
    if ([future isKindOfClass:NSArray.class] && [future count]) {
        id next = [future firstObject];
        if (!SGAutoMixTrackAllowed(SGURIString(get(next, @"URI")), get(next, @"provider"))) return NO;
    }
    return YES;
}

static void apply(void);
static void refreshAudioPath(void);

#pragma mark - Apple Music planner AutoMix

static NSMutableDictionary<NSString *, NSNumber *> *sg_appleFailedAt;
static NSMutableSet<NSString *> *sg_appleInFlight;
static NSMutableDictionary<NSString *, NSNumber *> *sg_coreNudgeAt;
static NSMutableDictionary<NSString *, NSNumber *> *sg_coreNudgeCount;
static NSTimeInterval sg_lastAutomixOnAt;
static BOOL sg_coreNudging;

static double metadataNumber(NSDictionary *metadata, NSString *key);

static NSDictionary *appleTrackInfo(id track, double fallbackDurationMs) {
    if (!track) return nil;
    NSDictionary *meta = metadata(track);
    NSString *uri = SGURIString(get(track, @"URI")) ?: @"";
    if (![uri hasPrefix:@"spotify:track:"]) return nil;
    id rawTitle = get(track, @"trackTitle");
    NSString *title = [rawTitle isKindOfClass:NSString.class] ? rawTitle : ([meta[@"title"] isKindOfClass:NSString.class] ? meta[@"title"] : @"");
    id rawArtist = get(track, @"artistName");
    NSString *artist = [rawArtist isKindOfClass:NSString.class] ? rawArtist : ([meta[@"artist_name"] isKindOfClass:NSString.class] ? meta[@"artist_name"] : @"");
    double durationMs = fallbackDurationMs;
    id rawDuration = meta[@"duration"];
    if ([rawDuration respondsToSelector:@selector(doubleValue)]) {
        double value = [rawDuration doubleValue];
        if (isfinite(value) && value > 0) durationMs = value;
    }
    if (!(durationMs > 0)) {
        SEL durationSel = NSSelectorFromString(@"duration");
        if ([track respondsToSelector:durationSel]) {
            double seconds = ((double (*)(id, SEL))objc_msgSend)(track, durationSel);
            if (isfinite(seconds) && seconds > 0) durationMs = seconds > 10000.0 ? seconds : seconds * 1000.0;
        }
    }
    NSString *isrc = [meta[@"isrc"] isKindOfClass:NSString.class] ? meta[@"isrc"] : @"";
    return @{ @"uri": uri, @"title": title ?: @"", @"artist": artist ?: @"", @"durationMs": @(durationMs), @"isrc": isrc ?: @"" };
}

static NSString *trackUID(id track) {
    id value = get(track, @"UID");
    return [value isKindOfClass:NSString.class] ? value : @"";
}

// Nudges Spotify's core conductor to re-run the transform pipeline in-place (zero audio restart)
// when a freshly computed or pre-planned Apple plan is not yet in the active timeline.
// Never nudges within 4 s of an already-injected outgoing transition window.
static void maybeNudgeCorePipeline(NSString *nudgeKey, BOOL allowNearEnd) {
    if (!SGPlayerPlaybackIsLocal() || sg_coreNudging || !available(sg_preferences) || !nudgeKey.length) return;
    if (!readBool(sg_preferences, @"audioAutomix")) return;
    if (!allowNearEnd && sg_state) {
        id curTrack = get(sg_state, @"track");
        id curFuture = get(sg_state, @"future");
        id curNext = [curFuture isKindOfClass:NSArray.class] ? [(NSArray *)curFuture firstObject] : nil;
        NSString *curURI = SGURIString(get(curTrack, @"URI")) ?: @"";
        NSString *nextURI = SGURIString(get(curNext, @"URI")) ?: @"";
        SGAppleAutoMixPlanData *curPlan = (curURI.length && nextURI.length) ? SGAppleAutoMixCachedPlan(curURI, nextURI) : nil;
        if (curPlan && SGAppleAutoMixCoreHasInjectedPair(curURI, nextURI)) {
            BOOL paused = [sg_state respondsToSelector:@selector(isPaused)] && [(SPTPlayerState *)sg_state isPaused];
            SEL posSel = NSSelectorFromString(paused ? @"positionAsOfTimestamp" : @"position");
            double pos = [sg_state respondsToSelector:posSel] ? ((double (*)(id, SEL))objc_msgSend)(sg_state, posSel) : 0;
            double outStart = curPlan.outStartMs / 1000.0;
            if (isfinite(pos) && pos >= outStart - 4.0) return;
        }
    }
    if (!sg_coreNudgeAt) sg_coreNudgeAt = [NSMutableDictionary dictionary];
    if (!sg_coreNudgeCount) sg_coreNudgeCount = [NSMutableDictionary dictionary];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - sg_lastAutomixOnAt < 0.65) {
        NSString *keyCopy = [nudgeKey copy];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!SGPlayerPlaybackIsLocal() || !SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching()) return;
            NSArray<NSString *> *parts = [keyCopy componentsSeparatedByString:@"|"];
            if (parts.count == 2 && SGAppleAutoMixCoreHasInjectedPair(parts[0], parts[1])) return;
            id live = SGPlayerState() ?: sg_state;
            id curFuture = get(live, @"future");
            NSArray *futureArr = [curFuture isKindOfClass:NSArray.class] ? (NSArray *)curFuture : nil;
            NSString *curURI = SGURIString(get(get(live, @"track"), @"URI")) ?: @"";
            NSString *next0URI = futureArr.count > 0 ? (SGURIString(get(futureArr[0], @"URI")) ?: @"") : @"";
            NSString *next1URI = futureArr.count > 1 ? (SGURIString(get(futureArr[1], @"URI")) ?: @"") : @"";
            NSString *liveKey = [NSString stringWithFormat:@"%@|%@", curURI, next0URI];
            NSString *upcomingKey = (next0URI.length && next1URI.length)
                ? [NSString stringWithFormat:@"%@|%@", next0URI, next1URI] : @"";
            if (![liveKey isEqualToString:keyCopy] && ![upcomingKey isEqualToString:keyCopy]) return;
            maybeNudgeCorePipeline(keyCopy, allowNearEnd);
        });
        return;
    }
    NSNumber *last = sg_coreNudgeAt[nudgeKey];
    if (last && now - last.doubleValue < 2.0) return;
    NSInteger count = [sg_coreNudgeCount[nudgeKey] integerValue];
    if (count >= 2) return;
    if (sg_coreNudgeAt.count > 48) {
        [sg_coreNudgeAt removeAllObjects];
        [sg_coreNudgeCount removeAllObjects];
    }
    sg_coreNudgeAt[nudgeKey] = @(now);
    sg_coreNudgeCount[nudgeKey] = @(count + 1);
    sg_coreNudging = YES;

    SGAutoMixBeginInternalPreferencesWrite();
    @try {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(sg_preferences, NSSelectorFromString(@"setAudioAutomix:"), NO);
    } @catch (NSException *exception) {
    } @finally {
        SGAutoMixEndInternalPreferencesWrite();
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sg_coreNudging = NO;
        if (!available(sg_preferences)) return;
        if (!SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching()) {
            sg_applied = nil;
            apply();
            return;
        }
        SGAutoMixBeginInternalPreferencesWrite();
        @try {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(sg_preferences, NSSelectorFromString(@"setAudioAutomix:"), YES);
            sg_lastAutomixOnAt = NSProcessInfo.processInfo.systemUptime;
        } @catch (NSException *exception) {
        } @finally {
            SGAutoMixEndInternalPreferencesWrite();
        }
    });
}

static void noteApplePlanFailure(NSString *pairKey) {
    if (!pairKey.length) return;
    if (!sg_appleFailedAt) sg_appleFailedAt = [NSMutableDictionary dictionary];
    if (sg_appleFailedAt.count >= 64 && !sg_appleFailedAt[pairKey]) {
        NSString *oldestKey = nil;
        NSTimeInterval oldest = DBL_MAX;
        for (NSString *key in sg_appleFailedAt) {
            NSTimeInterval at = sg_appleFailedAt[key].doubleValue;
            if (at < oldest) { oldest = at; oldestKey = key; }
        }
        if (oldestKey) [sg_appleFailedAt removeObjectForKey:oldestKey];
    }
    sg_appleFailedAt[pairKey] = @(NSProcessInfo.processInfo.systemUptime);
}

static void maybePreplanUpcoming(NSArray *future) {
    if (![future isKindOfClass:NSArray.class] || future.count < 2) return;
    if (!SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching() || !SGAutoMixAccountAllows()) return;
    if (!SGAppleAutoMixCoreHooksInstalled() || !SGAppleAutoMixPlannerAvailable()) return;
    if (!sg_appleInFlight) sg_appleInFlight = [NSMutableSet set];
    NSUInteger pairsToWarm = MIN((NSUInteger)2, future.count - 1);
    for (NSUInteger i = 0; i < pairsToWarm; i++) {
        id t0 = future[i], t1 = future[i + 1];
        if (!SGAutoMixTrackAllowed(SGURIString(get(t0, @"URI")), get(t0, @"provider")) ||
            !SGAutoMixTrackAllowed(SGURIString(get(t1, @"URI")), get(t1, @"provider"))) continue;
        NSDictionary *info0 = appleTrackInfo(t0, 0);
        NSDictionary *info1 = appleTrackInfo(t1, 0);
        if (!info0 || !info1) continue;
        NSString *u0 = info0[@"uri"], *u1 = info1[@"uri"];
        if ([u0 isEqualToString:u1]) continue;
        NSString *pairKey = [NSString stringWithFormat:@"%@|%@", u0, u1];
        if (SGAppleAutoMixHasCachedPlan(u0, u1)) {
            if (i == 0 && !SGAppleAutoMixCoreHasInjectedPair(u0, u1)) {
                maybeNudgeCorePipeline(pairKey, NO);
            }
            continue;
        }
        if ([sg_appleInFlight containsObject:pairKey]) continue;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        NSNumber *failed = sg_appleFailedAt[pairKey];
        if (failed && now - failed.doubleValue < 60.0) continue;
        [sg_appleInFlight addObject:pairKey];
        SGAppleAutoMixPreplanPair(info0, info1, ^(SGAppleAutoMixPlanData *plan) {
            [sg_appleInFlight removeObject:pairKey];
            if (!plan) {
                noteApplePlanFailure(pairKey);
                return;
            }
            if (i == 0 && SGAutoMixEnabled() && SGAutoMixUsesBeatMatching() && !SGAppleAutoMixCoreHasInjectedPair(u0, u1)) {
                maybeNudgeCorePipeline(pairKey, NO);
            }
        });
    }
}

static void maybeStartApplePlan(id state, id track, id nextTrack, double duration) {
    if (!SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching() || !SGAutoMixAccountAllows()) return;
    if (!SGAppleAutoMixCoreHooksInstalled() || !SGAppleAutoMixPlannerAvailable()) return;
    if (!track || !nextTrack) return;
    if (!sg_appleFailedAt) sg_appleFailedAt = [NSMutableDictionary dictionary];
    if (!sg_appleInFlight) sg_appleInFlight = [NSMutableSet set];

    NSDictionary *fromInfo = appleTrackInfo(track, duration > 0 ? duration * 1000.0 : 0);
    NSDictionary *toInfo = appleTrackInfo(nextTrack, 0);
    if (!fromInfo || !toInfo) return;
    NSString *fromURI = fromInfo[@"uri"], *toURI = toInfo[@"uri"];
    NSString *fromUID = trackUID(track), *toUID = trackUID(nextTrack);
    // The same song twice in a row is a real pair when the queue UIDs differ. Repeat-one and a
    // missing UID still plan nothing, so the planner is not asked to mix a song into itself.
    BOOL sameOccurrence = [fromURI isEqualToString:toURI] &&
        (!fromUID.length || !toUID.length || [fromUID isEqualToString:toUID]);
    if (sameOccurrence) {
        maybePreplanUpcoming(get(state, @"future"));
        return;
    }
    id future = get(state, @"future");
    if (SGAppleAutoMixHasCachedPlan(fromURI, toURI)) {
        maybePreplanUpcoming(future);
        return;
    }
    NSString *pairKey = [NSString stringWithFormat:@"%@|%@", fromURI, toURI];
    if ([sg_appleInFlight containsObject:pairKey]) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSNumber *lastFail = sg_appleFailedAt[pairKey];
    if (lastFail && now - lastFail.doubleValue < 45.0) return;

    [sg_appleInFlight addObject:pairKey];
    SGAppleAutoMixPlanPair(fromInfo, toInfo, ^(SGAppleAutoMixPlanData *plan, NSString *reason) {
        [sg_appleInFlight removeObject:pairKey];
        if (!plan) {
            noteApplePlanFailure(pairKey);
            return;
        }
        [sg_appleFailedAt removeObjectForKey:pairKey];
        if (!SGAutoMixEnabled()) return;
        BOOL wasAutomixOn = available(sg_preferences) && readBool(sg_preferences, @"audioAutomix");
        sg_state = SGPlayerState() ?: sg_state;
        sg_applied = nil;
        apply();
        // If apply() did not toggle audioAutomix (because it was already ON from a prior pair),
        // nudge Spotify's core conductor so AutomixAuto runs immediately with the new plan.
        if (wasAutomixOn && !SGAppleAutoMixCoreHasInjectedPair(fromURI, toURI)) {
            maybeNudgeCorePipeline(pairKey, YES);
        }
        SGAutoMixRefreshTransition();
        maybePreplanUpcoming(get(sg_state, @"future"));
    });
}

static void prefetchActivePairIfNeeded(id state) {
    if (!state || !SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching() || !eligibleState(state)) return;
    id track = get(state, @"track");
    id future = get(state, @"future");
    id nextTrack = [future isKindOfClass:NSArray.class] ? [(NSArray *)future firstObject] : nil;
    NSString *curURI = SGURIString(get(track, @"URI")) ?: @"";
    NSString *nextURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
    if (!curURI.length && !nextURI.length) return;

    SGAutoMixTrackFeatures *a = track ? SGAutoMixFeaturesForTrack(track) : nil;
    SGAutoMixTrackFeatures *b = nextTrack ? SGAutoMixFeaturesForTrack(nextTrack) : nil;
    BOOL needA = track && (!a || !isfinite(a.fadeOutTempoBPM) || a.fadeOutTempoBPM <= 0);
    BOOL needB = nextTrack && (!b || !isfinite(b.fadeInTempoBPM) || b.fadeInTempoBPM <= 0);
    if (!needA && !needB) return;

    NSString *pairKey = [NSString stringWithFormat:@"%@|%@", curURI, nextURI];
    if ([pairKey isEqualToString:sg_lastPrefetchPairKey]) return;
    sg_lastPrefetchPairKey = [pairKey copy];

    NSMutableArray *pair = [NSMutableArray arrayWithCapacity:2];
    if (track) [pair addObject:track];
    if (nextTrack) [pair addObject:nextTrack];
    SGAutoMixPrefetchFeaturesForTracks(pair, ^(NSUInteger totalResolved, NSUInteger reccoCount, NSUInteger deezerCount, NSUInteger cacheCount) {
        dispatch_block_t done = ^{
            id latest = SGPlayerState() ?: sg_state;
            if (latest && SGAutoMixEnabled() && eligibleState(latest)) {
                sg_state = latest;
                apply();
            }
        };
        if (NSThread.isMainThread) done();
        else dispatch_async(dispatch_get_main_queue(), done);
    });
}

static void scheduleDualDeckRetry(void) {
    if (sg_dualDeckRetryScheduled) return;
    sg_dualDeckRetryScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.95 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sg_dualDeckRetryScheduled = NO;
        if (SGAutoMixEnabled() && sg_state && eligibleState(sg_state)) apply();
    });
}

static void refreshAudioPath(void) {
    BOOL dual = SGAutoMixDualDeckIsEngaged() || [sg_armedPairKey hasPrefix:@"T2|"];
    BOOL echo = sg_echoArmedAt > 0 || SGAutoMixEchoOutDSPIsArmed();
    SGPlayerSetAutoMixAudioPath(SGAutoMixEnabled() && (dual || echo));
}

static void applyBody(void);

static void apply(void) {
    applyBody();
    refreshAudioPath();
}

static void applyBody(void) {
    if (writingPreferences() || sg_coreNudging) return;
    SGAutoMixDualDeckSetupObservers();
    if (!SGAutoMixEnabled()) {
        SGAppleAutoMixCoreSetActive(NO);
        SGAppleAutoMixCoreHoldSkip(NO);
        [sg_coreNudgeAt removeAllObjects];
        [sg_coreNudgeCount removeAllObjects];
        SGAutoMixEchoOutDSPDisarm();
        SGAutoMixDualDeckDisarm();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        [sg_dualDeckFailedPairs removeAllObjects];
        sg_echoArmedAt = 0;
        restoreOriginalPreferences();
        SGAutoMixUpdateTransitionFacts(nil, SGTransitionKindNone, NO, 0, 0, 0, 0);
        setStatus(@"Off · Spotify's playback settings");
        return;
    }
    if (!sg_state) { SGAppleAutoMixCoreSetActive(NO); setStatus(@"Waiting for Spotify's player"); return; }
    if (!SGPlayerPlaybackIsLocal()) {
        SGAppleAutoMixCoreSetActive(NO);
        SGAppleAutoMixCoreHoldSkip(NO);
        [sg_coreNudgeAt removeAllObjects];
        [sg_coreNudgeCount removeAllObjects];
        SGAutoMixEchoOutDSPDisarm();
        SGAutoMixDualDeckDisarm();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        [sg_dualDeckFailedPairs removeAllObjects];
        sg_echoArmedAt = 0;
        sg_applied = nil;
        SGAutoMixUpdateTransitionFacts(nil, SGTransitionKindNone, NO, 0, 0, 0, 0);
        setStatus(SGPlayerPlaybackIsRemote() ? @"Paused · playing on another device" : @"Waiting for local playback");
        return;
    }
    if (!eligibleState(sg_state)) {
        SGAppleAutoMixCoreSetActive(NO);
        SGAutoMixEchoOutDSPDisarm();
        SGAutoMixDualDeckDisarm();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        [sg_dualDeckFailedPairs removeAllObjects];
        sg_echoArmedAt = 0;
        restoreOriginalPreferences();
        SGAutoMixUpdateTransitionFacts(nil, SGTransitionKindNone, NO, 0, 0, 0, 0);
        setStatus(repeatingTrack(sg_state) ? @"Spotify's settings · repeat one" : @"Spotify's settings · outside selected music contexts");
        return;
    }
    if (!available(sg_preferences)) { SGAppleAutoMixCoreSetActive(NO); setStatus(@"Waiting for Spotify's playback preferences"); return; }

    id state = sg_state;
    id track = get(state, @"track");
    id future = get(state, @"future");
    id nextTrack = [future isKindOfClass:NSArray.class] ? [(NSArray *)future firstObject] : nil;
    NSString *curURI = SGURIString(get(track, @"URI")) ?: @"";
    NSString *nextURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
    BOOL beat = SGAutoMixUsesBeatMatching();
    BOOL coreActive = beat && SGAutoMixAccountAllows() && SGAppleAutoMixCoreHooksInstalled() && SGAppleAutoMixPlannerAvailable();
    SGAppleAutoMixCoreSetActive(coreActive);
    SGAppleAutoMixCoreSetCurveEffectsEnabled(SGAutoMixCurveEffectsEnabled());

    SGAppleAutoMixPlanData *applePlan = (coreActive && curURI.length && nextURI.length)
        ? SGAppleAutoMixCachedPlan(curURI, nextURI) : nil;
    BOOL nativePlan = SGAutoMixHasTransition(metadata(track));
    BOOL planned = nativePlan || (applePlan != nil);
    BOOL paused = [state respondsToSelector:@selector(isPaused)] && [(SPTPlayerState *)state isPaused];
    SEL posSel = NSSelectorFromString(paused ? @"positionAsOfTimestamp" : @"position");
    double pos = [state respondsToSelector:posSel] ? ((double (*)(id, SEL))objc_msgSend)(state, posSel) : 0;
    if (!isfinite(pos)) pos = 0;
    SEL speedSel = NSSelectorFromString(@"playbackSpeed");
    double rate = paused ? 0 : ([state respondsToSelector:speedSel] ? ((double (*)(id, SEL))objc_msgSend)(state, speedSel) : 1);
    if (!isfinite(rate) || rate < 0) rate = paused ? 0 : 1;

    SEL durSel = NSSelectorFromString(@"duration");
    double duration = [state respondsToSelector:durSel] ? ((double (*)(id, SEL))objc_msgSend)(state, durSel) : 0;
    if (!isfinite(duration) || duration < 0) duration = 0;
    double remaining = (duration > 0 && isfinite(pos)) ? (duration - pos) : 0;
    NSTimeInterval nowUptime = NSProcessInfo.processInfo.systemUptime;
    BOOL waitingForReorderedFuture = sg_expectedNextURI.length && nowUptime < sg_expectedNextUntil &&
        ![nextURI isEqualToString:sg_expectedNextURI];
    if (sg_expectedNextURI.length && ([nextURI isEqualToString:sg_expectedNextURI] || nowUptime >= sg_expectedNextUntil)) {
        sg_expectedNextURI = nil;
        sg_expectedNextUntil = 0;
    }
    if (!waitingForReorderedFuture) {
        maybeStartApplePlan(state, track, nextTrack, duration);
    } else {
        // The live future still names the track from before the shuffle. Do not arm Dual-Deck,
        // echo-out, or a crossfade against that stale next song.
        nextTrack = nil;
        nextURI = @"";
    }

    NSString *dualPairKey = [NSString stringWithFormat:@"T2|%@|%@", curURI, nextURI];
    uint64_t failedGeneration = SGAutoMixDualDeckFailedGeneration();
    if ([sg_armedPairKey hasPrefix:@"T2|"] && sg_dualDeckArmGeneration &&
        failedGeneration == sg_dualDeckArmGeneration) {
        if (!sg_dualDeckFailedPairs) sg_dualDeckFailedPairs = [NSMutableSet set];
        [sg_dualDeckFailedPairs addObject:sg_armedPairKey];
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
    }
    if (sg_dualDeckFailedPairs.count > 16) [sg_dualDeckFailedPairs removeAllObjects];
    BOOL dualPairFailed = [sg_dualDeckFailedPairs containsObject:dualPairKey];
    BOOL dualPairArmed = [dualPairKey isEqualToString:sg_armedPairKey];

    NSString *curTitle = metadata(track)[@"title"] ?: @"";
    NSString *nextTitle = metadata(nextTrack)[@"title"] ?: @"";
    double nextDuration = [nextTrack respondsToSelector:durSel] ? ((double (*)(id, SEL))objc_msgSend)(nextTrack, durSel) : 0;
    BOOL dualDeckAvailable = beat && !planned && SGAutoMixDualDeckEnabled() && !SGSingOn() && nextURI.length;
    NSString *toPath = (dualDeckAvailable && !dualPairFailed)
        ? SGLosslessStoreFile(nextURI, nextTitle, nextDuration) : nil;
    // Once armed, keep the deck through the final seconds and pause/resume so the blend is not cut short.
    BOOL dualDeckEligible = (dualPairArmed && dualDeckAvailable) ||
        (toPath.length > 0 && duration > 1.5 && remaining > 1.5);
    if (dualDeckEligible && !dualPairArmed && !SGAutoMixDualDeckCanOpen(toPath)) {
        if (!sg_dualDeckFailedPairs) sg_dualDeckFailedPairs = [NSMutableSet set];
        [sg_dualDeckFailedPairs addObject:dualPairKey];
        dualDeckEligible = NO;
    }
    // Dual-Deck can stretch the incoming deck only within 0.92–1.08. A wider tempo gap cannot
    // lock, and treating the pair as Dual-Deck would also skip echo-out.
    if (dualDeckEligible && !dualPairArmed) {
        SGAutoMixTrackFeatures *fromFeatures = track ? SGAutoMixFeaturesForTrack(track) : nil;
        SGAutoMixTrackFeatures *toFeatures = nextTrack ? SGAutoMixFeaturesForTrack(nextTrack) : nil;
        double bpmA = fromFeatures.fadeOutTempoBPM, bpmB = toFeatures.fadeOutTempoBPM;
        if (isfinite(bpmA) && isfinite(bpmB) && bpmA > 20.0 && bpmB > 20.0) {
            double ratio = bpmA / bpmB;
            if (ratio < 0.92 || ratio > 1.08) dualDeckEligible = NO;
        }
    }

    NSString *blendReason = nil;
    BOOL isClash = NO;
    NSInteger blendSecs = SGAutoMixBlendSeconds();
    if (beat && !planned && !dualDeckEligible) {
        blendSecs = SGAutoMixAdaptiveBlendSeconds(track, nextTrack, blendSecs, &blendReason, &isClash);
    }
    BOOL echoMode = (beat && !planned && !dualDeckEligible && isClash && SGAutoMixEchoOutEnabled());
    if (echoMode) blendSecs = 1;

    // Spotify's core only blends through its crossfade (at the crossfade time) while Automix is off; with
    // Automix left on for a song that has no server or Apple plan, it plays to the end with no overlap.
    BOOL spotifyPlan = beat && planned;
    BOOL desiredAutomix = spotifyPlan;
    BOOL fade = !spotifyPlan && !dualDeckEligible;
    // Echo-out writes a 1 s crossfade for the dry overlap. Tier 1 does not use that time, but
    // keeping whatever Spotify currently has left the user's blend stuck at 1 s after the plan
    // returned. Restore the stored blend length once a plan is active again. Echo-out itself
    // still writes 1 s while it is the transition in progress.
    NSInteger time = spotifyPlan ? SGAutoMixBlendSeconds() * 1000 : (fade ? blendSecs * 1000 : 0);
    NSString *signature = [NSString stringWithFormat:@"%d:%d:%ld", desiredAutomix, fade, (long)time];
    NSString *writeKey = [NSString stringWithFormat:@"%@|%@|%@", curURI, nextURI, signature];
    NSTimeInterval nowTime = NSProcessInfo.processInfo.systemUptime;
    BOOL recentlyWroteSamePair = [writeKey isEqualToString:sg_lastWriteKey] && (nowTime - sg_lastWriteTime) < 1.5;
    BOOL prevAutomixOn = readBool(sg_preferences, @"audioAutomix");
    if (![signature isEqualToString:sg_applied]) {
        if (!recentlyWroteSamePair) {
            if (!writePreferences(desiredAutomix, fade, time)) { setStatus(@"Spotify's playback preferences unavailable"); return; }
            if (!prevAutomixOn && desiredAutomix) sg_lastAutomixOnAt = nowTime;
            sg_lastWriteKey = writeKey;
            sg_lastWriteTime = nowTime;
        }
        sg_applied = signature;
    }

    BOOL tailing = SGAutoMixEchoOutDSPIsTailing();
    BOOL keepTail = sg_preserveEchoTail && tailing;
    if (beat && planned) {
        // Strict Tier 1 DSP bypass: never layer custom DSP over core beat-matched mix
        if (keepTail) SGAutoMixEchoOutDSPCancelPending();
        else SGAutoMixEchoOutDSPDisarm();
        SGAutoMixDualDeckDisarm();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        sg_echoArmedAt = 0;
        if (applePlan) {
            if (prevAutomixOn && !SGAppleAutoMixCoreHasInjectedPair(curURI, nextURI) && remaining > 3.0) {
                maybeNudgeCorePipeline([NSString stringWithFormat:@"%@|%@", curURI, nextURI], YES);
            }
            double outStart = applePlan.outStartMs / 1000.0;
            double outEnd = (applePlan.outStartMs + applePlan.outDurationMs) / 1000.0;
            double inStart = applePlan.inStartMs / 1000.0;
            double inEnd = (applePlan.inStartMs + applePlan.inDurationMs) / 1000.0;
            SGAutoMixUpdateTransitionFacts(state, SGTransitionKindSpotifyAutomix, YES, outStart, outEnd, inStart, inEnd);
            sg_lastEngine = @"Tier 1 (Apple)";
            setStatus([NSString stringWithFormat:@"Tier 1 · Apple beat-matched (%.1fs)", applePlan.overlapMs / 1000.0]);
        } else {
            SGAutoMixUpdateTransitionFacts(state, SGTransitionKindSpotifyAutomix, NO, 0, 0, 0, 0);
            sg_lastEngine = @"Tier 1 (Spotify)";
            setStatus(@"Tier 1 · Spotify beat-matched");
        }
        return;
    } else if (beat && SGAutoMixDualDeckEnabled() && !SGSingOn()) {
        NSString *activeFrom = nil, *activeTo = nil;
        BOOL activeOther = SGAutoMixDualDeckCurrentWindow(&activeFrom, &activeTo, NULL, NULL, NULL, NULL) &&
            !([activeFrom isEqualToString:curURI] && [activeTo isEqualToString:nextURI]);
        if (activeOther) {
            scheduleDualDeckRetry();
            setStatus(@"Tier 2 · Dual-Deck (handover)");
            return;
        }
        if (dualDeckEligible) {
            if (keepTail) SGAutoMixEchoOutDSPCancelPending();
            else SGAutoMixEchoOutDSPDisarm();
            sg_echoArmedAt = 0;
            if (!dualPairArmed) {
                SGAutoMixDualDeckDisarm();
                NSString *fromPath = curURI.length ? SGLosslessStoreFile(curURI, curTitle, duration) : nil;
                uint64_t armGeneration = SGAutoMixDualDeckArm(curURI, fromPath, duration, pos, nextURI, toPath, blendSecs);
                if (!armGeneration) {
                    if (!sg_dualDeckFailedPairs) sg_dualDeckFailedPairs = [NSMutableSet set];
                    [sg_dualDeckFailedPairs addObject:dualPairKey];
                    sg_dualDeckArmGeneration = 0;
                    sg_applied = nil;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (SGAutoMixEnabled() && sg_state) apply();
                    });
                    setStatus(@"Tier 2 · Dual-Deck unavailable");
                    return;
                }
                sg_dualDeckArmGeneration = armGeneration;
                sg_armedPairKey = [dualPairKey copy];
            } else {
                SGAutoMixDualDeckSyncPosition(pos);
            }
            SGAutoMixUpdateTransitionFacts(state, SGTransitionKindDualDeck, duration > blendSecs,
                                           MAX(0, duration - blendSecs), duration, 0, blendSecs);
            sg_lastEngine = @"Tier 2 (Dual-Deck)";
            setStatus([NSString stringWithFormat:@"Tier 2 · Dual-Deck (%lds)", (long)blendSecs]);
            return;
        }
        SGAutoMixDualDeckDisarm();
        sg_dualDeckArmGeneration = 0;
    } else {
        // Crossfade style, Spotify's plan, Sing or Dual-Deck switched off: never leave a deck armed.
        SGAutoMixDualDeckDisarm();
        sg_dualDeckArmGeneration = 0;
    }
    if (echoMode) {
        NSString *pairKey = [NSString stringWithFormat:@"%@|%@", curURI, nextURI];
        BOOL samePair = [pairKey isEqualToString:sg_armedPairKey];
        double now = NSProcessInfo.processInfo.systemUptime;
        if (!paused && remaining > 0.5) {
            double expected = sg_echoArmedAt > 0 && samePair ? sg_echoArmedRemaining - (now - sg_echoArmedAt) * sg_echoArmedRate : remaining;
            BOOL drifted = samePair && sg_echoArmedAt > 0 && fabs(remaining - expected) > 0.75;
            if (!samePair || drifted) {
                SGAutoMixTrackFeatures *a = track ? SGAutoMixFeaturesForTrack(track) : nil;
                double beatSec = (a && isfinite(a.fadeOutTempoBPM) && a.fadeOutTempoBPM > 0) ? (60.0 / a.fadeOutTempoBPM) : 0.50;
                SGAutoMixEchoOutDSPArm(remaining, beatSec);
                sg_armedPairKey = [pairKey copy];
                sg_echoArmedAt = now;
                sg_echoArmedRemaining = remaining;
                sg_echoArmedRate = rate > 0 ? rate : 1;
            }
        } else if (paused) {
            SGAutoMixEchoOutDSPDisarm();
            sg_armedPairKey = nil;
            sg_echoArmedAt = 0;
        }
        SGAutoMixUpdateTransitionFacts(state, SGTransitionKindEchoOut, duration > 1.0, MAX(0, duration - 1.0), duration, 0, 1.0);
        sg_lastEngine = @"Tier 3B (Echo-Out)";
        setStatus(@"Tier 3B · Echo-out (dry Track B)");
    } else {
        if (keepTail) SGAutoMixEchoOutDSPCancelPending();
        else SGAutoMixEchoOutDSPDisarm();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        sg_echoArmedAt = 0;
        SGAutoMixUpdateTransitionFacts(state, SGTransitionKindCrossfade, duration > blendSecs,
                                       MAX(0, duration - blendSecs), duration, 0, blendSecs);
        sg_lastEngine = @"Tier 3A (Fade)";
        if (beat) {
            setStatus([NSString stringWithFormat:@"Tier 3A · %lds (%@)", (long)blendSecs, blendReason ?: @"bar-aligned"]);
        } else {
            setStatus([NSString stringWithFormat:@"Crossfade · %lds", (long)blendSecs]);
        }
    }
}

void SGAutoMixPlaybackLocationChanged(void) {
    dispatch_block_t update = ^{
        sg_state = SGPlayerState() ?: sg_state;
        if (!SGPlayerPlaybackIsLocal()) {
            sg_lastTrackURI = nil;
            sg_lastTrackUID = nil;
            sg_lastPosition = 0;
            sg_lastDuration = 0;
            sg_lastEngine = nil;
        }
        sg_applied = nil;
        apply();
    };
    if (NSThread.isMainThread) update();
    else dispatch_async(dispatch_get_main_queue(), update);
}

void SGAutoMixPlayerAvailable(id player) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixPlayerAvailable(player); });
        return;
    }
    sg_player = player;
}

BOOL SGAutoMixApplyCurrentPlayback(void) {
    if (!NSThread.isMainThread) return NO;
    id activePlayer = SGAutoMixPlayerBridgeActivePlayer() ?: sg_player;
    id state = SGPlayerState() ?: get(activePlayer, @"state") ?: sg_state;
    if (state) sg_state = state;
    sg_applied = nil;
    sg_armedPairKey = nil;
    sg_lastShuffledContextURI = nil;
    apply();
    SGLog(@"automix: Apply enabled=%d state=%@ player=%@ preferences=%@ result=%@", SGAutoMixEnabled(),
        NSStringFromClass([state class]), NSStringFromClass([activePlayer class]), NSStringFromClass([sg_preferences class]), sg_status);
    BOOL ok = SGAutoMixEnabled() && state && eligibleState(state) && available(sg_preferences) && sg_applied != nil;
    if (ok) {
        prefetchActivePairIfNeeded(state);
        if (SGAutoMixUsesBeatMatching() && SGAutoMixSmartShuffleEnabled()) {
            SGAutoMixTriggerSmartShuffle(YES);
        }
    }
    return ok;
}

BOOL SGAutoMixPreviewTransition(void) {
    if (!SGAutoMixApplyCurrentPlayback()) return NO;
    id player = SGAutoMixPlayerBridgeActivePlayer() ?: sg_player;
    SEL durationSelector = NSSelectorFromString(@"duration");
    SEL seekSelector = NSSelectorFromString(@"seekTo:");
    id future = get(sg_state, @"future");
    if (![player respondsToSelector:seekSelector] || ![sg_state respondsToSelector:durationSelector]
        || ![future isKindOfClass:NSArray.class] || ![future count]) return NO;
    double duration = ((double (*)(id, SEL))objc_msgSend)(sg_state, durationSelector);
    id track = get(sg_state, @"track");
    double metaDuration = metadataNumber(metadata(track), @"duration") / 1000.0;
    double fullDuration = MAX(isfinite(duration) && duration > 0 ? duration : 0,
                              isfinite(metaDuration) && metaDuration > 0 ? metaDuration : 0);
    if (!isfinite(fullDuration) || fullDuration <= 15) return NO;
    id nextTrack = [(NSArray *)future firstObject];
    NSString *curURI = SGURIString(get(track, @"URI")) ?: @"";
    NSString *nextURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
    SGAppleAutoMixPlanData *applePlan = (SGAutoMixUsesBeatMatching() && SGAppleAutoMixCoreHooksInstalled() && curURI.length && nextURI.length)
        ? SGAppleAutoMixCachedPlan(curURI, nextURI) : nil;
    double targetPos = fullDuration - 15.0;
    if (applePlan && applePlan.outStartMs > 0) {
        double mixStart = applePlan.outStartMs / 1000.0;
        targetPos = MAX(0.0, MIN(fullDuration - 5.0, mixStart - 6.0));
    }
    ((id (*)(id, SEL, double))objc_msgSend)(player, seekSelector, targetPos);
    sg_armedPairKey = nil;
    BOOL planned = SGAutoMixHasTransition(metadata(track)) || (applePlan != nil);
    BOOL isClash = NO;
    SGAutoMixAdaptiveBlendSeconds(track, nextTrack, SGAutoMixBlendSeconds(), NULL, &isClash);
    if (!planned && SGAutoMixUsesBeatMatching() && isClash && SGAutoMixEchoOutEnabled()) {
        SGAutoMixTrackFeatures *a = track ? SGAutoMixFeaturesForTrack(track) : nil;
        double beatSec = (a && isfinite(a.fadeOutTempoBPM) && a.fadeOutTempoBPM > 0) ? (60.0 / a.fadeOutTempoBPM) : 0.50;
        SGAutoMixEchoOutDSPArm(15.0, beatSec);
    }
    return YES;
}

void SGAutoMixPreferencesAvailable(id preferences) {
    dispatch_block_t update = ^{
        if (sg_preferences == preferences || !available(preferences)) return;
        sg_applied = nil;
        sg_preferences = preferences;
        SGLog(@"automix: captured playback preferences from %@", NSStringFromClass([preferences class]));
        apply();
    };
    if (NSThread.isMainThread) update(); else dispatch_async(dispatch_get_main_queue(), update);
}

void SGAutoMixPreferenceChanged(id preferences, NSString *key, id value) {
    if (!NSThread.isMainThread || writingPreferences() || preferences != sg_preferences) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray<NSNumber *> *saved = [defaults arrayForKey:SGKeyAutoMixSaved];
    if (saved.count != 3 || ![value isKindOfClass:NSNumber.class]) return;
    NSInteger slot = [key isEqualToString:@"automix"] ? 0 : ([key isEqualToString:@"crossfade"] ? 1 : ([key isEqualToString:@"time"] ? 2 : NSNotFound));
    if (slot == NSNotFound) return;
    NSMutableArray<NSNumber *> *changed = [saved mutableCopy];
    changed[slot] = value;
    [defaults setObject:changed forKey:SGKeyAutoMixSaved];
    if ([key isEqualToString:@"time"]) {
        NSInteger milliseconds = [value integerValue];
        if (milliseconds > 0) SGSetInt(SGKeyAutoMixLength, MAX(1, MIN(12, lround(milliseconds / 1000.0))));
    }
    sg_applied = nil;
}

static NSString *reportTrackURI(id state) {
    return SGURIString(get(get(state, @"track"), @"URI"));
}

static NSString *reportTrackUID(id state) {
    id value = get(get(state, @"track"), @"UID");
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

static void captureReportBaseline(id state, NSString *uri) {
    sg_reportURI = [uri copy];
    sg_reportUID = [reportTrackUID(state) copy];
    id timestamp = get(state, @"timestamp");
    sg_reportTimestamp = [timestamp isKindOfClass:NSDate.class] ? [(NSDate *)timestamp timeIntervalSinceReferenceDate] : NAN;
    SEL positionSel = NSSelectorFromString(@"positionAsOfTimestamp");
    double position = [state respondsToSelector:positionSel] ? ((double (*)(id, SEL))objc_msgSend)(state, positionSel) : 0;
    sg_reportPosition = isfinite(position) ? position : 0;
    sg_reportPaused = [state respondsToSelector:@selector(isPaused)] && [(SPTPlayerState *)state isPaused];
    SEL speedSel = NSSelectorFromString(@"playbackSpeed");
    double speed = !sg_reportPaused && [state respondsToSelector:speedSel] ? ((double (*)(id, SEL))objc_msgSend)(state, speedSel) : (sg_reportPaused ? 0 : 1);
    sg_reportRate = isfinite(speed) && speed >= 0 ? speed : (sg_reportPaused ? 0 : 1);
}

static BOOL reportJumped(id state, NSString *uri) {
    if (!sg_reportURI.length || ![sg_reportURI isEqualToString:uri] || !isfinite(sg_reportTimestamp)) return NO;
    id timestamp = get(state, @"timestamp");
    SEL positionSel = NSSelectorFromString(@"positionAsOfTimestamp");
    if (![timestamp isKindOfClass:NSDate.class] || ![state respondsToSelector:positionSel]) return NO;
    double now = [(NSDate *)timestamp timeIntervalSinceReferenceDate];
    double position = ((double (*)(id, SEL))objc_msgSend)(state, positionSel);
    double elapsed = now - sg_reportTimestamp;
    if (!isfinite(position) || !isfinite(elapsed) || elapsed < 0 || elapsed > 10.0) return NO;
    double expected = sg_reportPosition + elapsed * (sg_reportPaused ? 0 : sg_reportRate);
    return fabs(position - expected) > 1.0;
}

void SGAutoMixPlayerReported(id state) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixPlayerReported(state); });
        return;
    }
    if (!state) return;
    NSString *uri = reportTrackURI(state), *uid = reportTrackUID(state);
    BOOL sameURI = uri.length && [uri isEqualToString:sg_lastTrackURI];
    BOOL sameUID = !uid.length || !sg_lastTrackUID.length || [uid isEqualToString:sg_lastTrackUID];
    BOOL sameTrack = sameURI && sameUID;
    BOOL newOccurrence = sameURI && !sameUID;
    BOOL jumped = sameTrack && reportJumped(state, uri);
    captureReportBaseline(state, uri);
    if (sameTrack) {
        sg_lastPosition = sg_reportPosition;
        SEL repDurSel = NSSelectorFromString(@"duration");
        double repDur = [state respondsToSelector:repDurSel] ? ((double (*)(id, SEL))objc_msgSend)(state, repDurSel) : 0;
        if (isfinite(repDur) && repDur > 0) sg_lastDuration = repDur;
    }
    if (newOccurrence) {
        SGAutoMixPlayerStateChanged(state);
        return;
    }
    if (!sameTrack || !SGAutoMixEnabled() || !eligibleState(state)) return;
    if (jumped) {
        SGAutoMixEchoOutDSPDisarm();
        SGAutoMixDualDeckAbortNow();
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        [sg_dualDeckFailedPairs removeAllObjects];
        sg_echoArmedAt = 0;
    }
    sg_state = state;
    apply();
    if (jumped) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGAutoMixRefreshTransition();
        });
    }
}

void SGAutoMixPlayerStateChanged(id state) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixPlayerStateChanged(state); });
        return;
    }
    sg_state = state;
    NSString *prevReportURI = [sg_reportURI copy];
    double prevReportPosition = sg_reportPosition;
    NSTimeInterval prevReportTimestamp = sg_reportTimestamp;
    double prevReportRate = sg_reportRate;
    BOOL prevReportPaused = sg_reportPaused;
    captureReportBaseline(state, reportTrackURI(state));
    BOOL trackChanged = NO;
    // A track change reports the outgoing selection, not proof of an audible mix.
    if (SGAutoMixEnabled() && eligibleState(state)) {
        prefetchActivePairIfNeeded(state);
        id track = get(state, @"track");
        NSString *uri = SGURIString(get(track, @"URI"));
        NSString *uid = reportTrackUID(state);
        trackChanged = uri.length && sg_lastTrackURI.length &&
            (![uri isEqualToString:sg_lastTrackURI] ||
             (uid.length && sg_lastTrackUID.length && ![uid isEqualToString:sg_lastTrackUID]));
        if (trackChanged) {
            BOOL wasServer = [sg_lastEngine containsString:@"Tier 1"];
            BOOL wasEcho = [sg_lastEngine isEqualToString:@"Tier 3B (Echo-Out)"];
            if (wasEcho) SGAutoMixEchoOutDSPOnTrackSwitch();
            else SGAutoMixEchoOutDSPDisarm();
            if (SGAutoMixDualDeckIsEngaged()) {
                NSString *windowTo = nil;
                BOOL window = SGAutoMixDualDeckCurrentWindow(NULL, &windowTo, NULL, NULL, NULL, NULL);
                // The deck's own handover lands on the armed target. Any other track means the listener skipped.
                if (!window || ![uri isEqualToString:windowTo]) SGAutoMixDualDeckAbortNow();
            }
            sg_armedPairKey = nil;
            sg_dualDeckArmGeneration = 0;
            [sg_dualDeckFailedPairs removeAllObjects];
            sg_echoArmedAt = 0;
            SGAutoMixTelemetryRecordTransition(wasServer, wasEcho);
            NSString *landedFrom = [sg_lastTrackURI copy];
            SGAppleAutoMixPlanData *leaving = (landedFrom.length && uri.length) ? SGAppleAutoMixCachedPlan(landedFrom, uri) : nil;
            double mixStart = leaving ? leaving.outStartMs / 1000.0 : MAX(0, sg_lastDuration - 12.0);
            BOOL deckHandover = NO;
            if (SGAutoMixDualDeckCurrentWindow(NULL, NULL, NULL, NULL, NULL, NULL)) {
                NSString *windowTo = nil;
                deckHandover = SGAutoMixDualDeckCurrentWindow(NULL, &windowTo, NULL, NULL, NULL, NULL) && [uri isEqualToString:windowTo];
            }
            // Estimate where the outgoing track stood when the change arrived: Spotify does not emit
            // per-second reports, so extrapolate from the last report baseline unless paused.
            double outgoingPos = sg_lastPosition;
            if (landedFrom.length && [prevReportURI isEqualToString:landedFrom]) {
                outgoingPos = prevReportPosition;
                id ts = get(state, @"timestamp");
                double nowTs = [ts isKindOfClass:NSDate.class] ? [(NSDate *)ts timeIntervalSinceReferenceDate] : NAN;
                if (!prevReportPaused && isfinite(nowTs) && isfinite(prevReportTimestamp)) {
                    double elapsed = nowTs - prevReportTimestamp;
                    if (elapsed >= 0 && elapsed < 36000.0) {
                        outgoingPos = prevReportPosition + elapsed * prevReportRate;
                    }
                }
            }
            // A skip well before the mix window must not keep the saved fade-in, cue, or speed on the song that lands.
            BOOL earlySkip = sg_lastDuration > 15.0 && outgoingPos + 1.5 < mixStart;
            if (earlySkip && !deckHandover) {
                SGAppleAutoMixCoreHoldSkip(YES);
                NSUInteger generation = ++sg_skipHoldGeneration;
                id player = SGAutoMixPlayerBridgeActivePlayer() ?: sg_player;
                SEL seekSel = NSSelectorFromString(@"seekTo:");
                SEL posSel = NSSelectorFromString(@"position");
                double landed = [state respondsToSelector:posSel] ? ((double (*)(id, SEL))objc_msgSend)(state, posSel) : 0;
                if ([player respondsToSelector:seekSel] && isfinite(landed) && landed > 0.35) {
                    ((id (*)(id, SEL, double))objc_msgSend)(player, seekSel, 0);
                    SGLog(@"automix: skip left %@ at %.2fs, starting it from the beginning", uri, landed);
                }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    if (generation != sg_skipHoldGeneration) return;
                    SGAppleAutoMixCoreHoldSkip(NO);
                    [sg_coreNudgeAt removeAllObjects];
                    [sg_coreNudgeCount removeAllObjects];
                    sg_applied = nil;
                    apply();
                });
            } else {
                SGAppleAutoMixCoreHoldSkip(NO);
            }
        }
        sg_lastTrackURI = [uri copy];
        sg_lastTrackUID = [uid copy];
        SEL lastPosSel = NSSelectorFromString(@"position");
        double lastPos = [state respondsToSelector:lastPosSel] ? ((double (*)(id, SEL))objc_msgSend)(state, lastPosSel) : 0;
        sg_lastPosition = isfinite(lastPos) ? lastPos : 0;
        SEL lastDurSel = NSSelectorFromString(@"duration");
        double lastDur = [state respondsToSelector:lastDurSel] ? ((double (*)(id, SEL))objc_msgSend)(state, lastDurSel) : 0;
        sg_lastDuration = isfinite(lastDur) ? lastDur : 0;
        id future = get(state, @"future");
        id nextTrack = [future isKindOfClass:NSArray.class] ? [(NSArray *)future firstObject] : nil;
        NSString *nextURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
        BOOL hasApple = SGAutoMixUsesBeatMatching() && SGAppleAutoMixCoreHooksInstalled() && uri.length && nextURI.length &&
            SGAppleAutoMixHasCachedPlan(uri, nextURI);
        BOOL planned = SGAutoMixUsesBeatMatching() && (SGAutoMixHasTransition(metadata(track)) || hasApple);
        BOOL isClash = NO;
        if (SGAutoMixUsesBeatMatching() && !planned) {
            SGAutoMixAdaptiveBlendSeconds(track, nextTrack, SGAutoMixBlendSeconds(), NULL, &isClash);
        }
        BOOL isDualDeck = SGAutoMixUsesBeatMatching() && !planned && SGAutoMixDualDeckEnabled()
            && !SGSingOn() && SGAutoMixDualDeckIsActive();
        sg_lastEngine = hasApple ? @"Tier 1 (Apple)"
            : (planned ? @"Tier 1 (Spotify)"
            : (isDualDeck ? @"Tier 2 (Dual-Deck)"
            : ((SGAutoMixUsesBeatMatching() && isClash && SGAutoMixEchoOutEnabled()) ? @"Tier 3B (Echo-Out)" : @"Tier 3A (Fade)")));

        BOOL paused = [state respondsToSelector:@selector(isPaused)] && [(SPTPlayerState *)state isPaused];
        NSString *ctxURI = SGURIString(get(state, @"contextURI"));
        id opts = get(state, @"options");
        BOOL shufflingCtx = opts && [opts respondsToSelector:@selector(shufflingContext)]
            && ((BOOL (*)(id, SEL))objc_msgSend)(opts, @selector(shufflingContext));
        BOOL isUnshuffledAlbum = [ctxURI hasPrefix:@"spotify:album:"] && !shufflingCtx;
        if (!paused && !isUnshuffledAlbum && SGAutoMixUsesBeatMatching() && SGAutoMixSmartShuffleEnabled()
            && ctxURI.length && ![ctxURI isEqualToString:sg_lastShuffledContextURI]) {
            SGAutoMixTriggerSmartShuffle(NO);
        }
    } else {
        sg_lastTrackURI = nil;
        sg_lastTrackUID = nil;
        sg_lastPosition = 0;
        sg_lastDuration = 0;
        sg_lastEngine = nil;
        sg_armedPairKey = nil;
        sg_dualDeckArmGeneration = 0;
        [sg_dualDeckFailedPairs removeAllObjects];
        sg_echoArmedAt = 0;
        SGAutoMixEchoOutDSPDisarm();
    }
    BOOL preserved = sg_preserveEchoTail;
    sg_preserveEchoTail = trackChanged;
    apply();
    sg_preserveEchoTail = preserved;
    if (trackChanged) {
        // After apply() has picked the engine for this pair, so the label names what actually ran.
        NSString *engine = sg_lastEngine ?: @"Tier 3A (Fade)";
        NSString *shortEngine = [engine containsString:@"Tier 1"] ? @"Tier 1 Plan" :
            ([engine containsString:@"Tier 2"] ? @"Tier 2 Dual-Deck" :
            ([engine containsString:@"3B"] ? @"Tier 3B Echo" : @"Tier 3A Fade"));
        NSDateFormatter *clock = [NSDateFormatter new];
        clock.dateFormat = @"HH:mm";
        sg_lastTransition = [NSString stringWithFormat:@"%@ · %@",
            [clock stringFromDate:NSDate.date], shortEngine];
        [NSNotificationCenter.defaultCenter postNotificationName:SGAutoMixStatusDidChangeNotification object:nil];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        SGAutoMixRefreshTransition();
    });
}

void SGAutoMixSwitchToCrossfadeFallback(void) {
    SGLog(@"automix: context fell back to Crossfade (preserving beat-matched style)");
    SGAutoMixSettingsChanged();
}

// Reordered tracks were chosen from an earlier queue read. Spotify's write has to use the
// track objects from the queue that is live now, or the revision on that write is stale.
static NSArray *sg_tracksMatchingOrder(NSArray *ordered, NSArray *live) {
    if (![ordered isKindOfClass:NSArray.class] || ![live isKindOfClass:NSArray.class]) return nil;
    if (ordered.count == 0 || ordered.count != live.count) return nil;
    NSMutableDictionary<NSString *, NSMutableArray *> *buckets = [NSMutableDictionary dictionary];
    for (id track in live) {
        NSString *uri = SGURIString(get(track, @"URI")) ?: @"";
        NSMutableArray *bucket = buckets[uri];
        if (!bucket) {
            bucket = [NSMutableArray array];
            buckets[uri] = bucket;
        }
        [bucket addObject:track];
    }
    NSMutableArray *mapped = [NSMutableArray arrayWithCapacity:ordered.count];
    for (id track in ordered) {
        NSString *uri = SGURIString(get(track, @"URI")) ?: @"";
        NSMutableArray *bucket = buckets[uri];
        if (bucket.count == 0) return nil;
        NSString *uid = trackUID(track);
        NSUInteger index = 0;
        if (uid.length) {
            NSUInteger matched = NSNotFound;
            for (NSUInteger i = 0; i < bucket.count; i++) {
                if ([trackUID(bucket[i]) isEqualToString:uid]) { matched = i; break; }
            }
            if (matched != NSNotFound) index = matched;
        }
        [mapped addObject:bucket[index]];
        [bucket removeObjectAtIndex:index];
    }
    return mapped;
}

static BOOL sg_scheduleSmartShuffleRetry(NSString *ctxURI) {
    if (!ctxURI.length) return NO;
    if (![ctxURI isEqualToString:sg_shuffleRetryContextURI]) {
        sg_shuffleRetryContextURI = [ctxURI copy];
        sg_shuffleRetryCount = 0;
    }
    if (++sg_shuffleRetryCount >= 3) {
        // A failed rewrite is not a finished shuffle. Hold automatic retries briefly so a
        // stuck queue does not rewrite on every player update, then let the context try again.
        sg_shuffleGiveUpContextURI = [ctxURI copy];
        sg_shuffleGiveUpUntil = NSProcessInfo.processInfo.systemUptime + 45.0;
        sg_shuffleRetryCount = 0;
        return NO;
    }
    NSUInteger retryGen = sg_shuffleGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (sg_shuffleGeneration != retryGen || sg_shuffling) return;
        if (!SGPlayerPlaybackIsLocal() || !SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching() || !SGAutoMixSmartShuffleEnabled()) return;
        SGAutoMixTriggerSmartShuffle(NO);
    });
    return YES;
}

void SGAutoMixTriggerSmartShuffle(BOOL interactive) {
    dispatch_block_t run = ^{
        if (sg_shuffling) return;
        if (!SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching()) return;
        id state = SGPlayerState() ?: sg_state;
        if (!state || !eligibleState(state)) return;

        NSString *ctxURI = SGURIString(get(state, @"contextURI")) ?: @"";
        if (!interactive && ctxURI.length && [ctxURI isEqualToString:sg_lastShuffledContextURI]) return;
        if (!interactive && ctxURI.length && [ctxURI isEqualToString:sg_shuffleGiveUpContextURI] &&
            NSProcessInfo.processInfo.systemUptime < sg_shuffleGiveUpUntil) return;

        sg_shuffling = YES;
        NSUInteger gen = ++sg_shuffleGeneration;
        SGAutoMixTelemetrySetShuffling(YES);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(18.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_shuffling && sg_shuffleGeneration == gen) {
                sg_shuffling = NO;
                sg_shuffleGeneration++;
                if (ctxURI.length && !interactive) {
                    sg_shuffleGiveUpContextURI = [ctxURI copy];
                    sg_shuffleGiveUpUntil = NSProcessInfo.processInfo.systemUptime + 45.0;
                }
                SGAutoMixTelemetrySetShuffling(NO);
                SGLog(@"automix: smart shuffle watchdog reset after 18s");
            }
        });
        SGAutoMixPlayerBridgeFetchQueue(^(id currentTrack, NSArray *futureTracks, id queueObject, NSString *revision) {
            (void)queueObject;
            (void)revision;
            SGAutoMixEngineComputeOrder(currentTrack, futureTracks, SGAutoMixPreserveHandQueue(), ^(SGAutoMixEngineResult *result) {
                if (sg_shuffleGeneration != gen) return;
                if (result.status == SGAutoMixPreflightReady) {
                    if (result.hasAcousticSignals && result.orderChanged) {
                        // BPM lookup can take long enough for Spotify to publish a new queue.
                        // Read it again and write against that revision.
                        SGAutoMixPlayerBridgeFetchQueue(^(id freshCurrent, NSArray *freshFuture, id freshQueue, NSString *freshRevision) {
                            if (sg_shuffleGeneration != gen) return;
                            NSArray *liveOrder = sg_tracksMatchingOrder(result.reorderedTracks, freshFuture);
                            if (!freshQueue || !liveOrder) {
                                sg_shuffling = NO;
                                sg_scheduleSmartShuffleRetry(ctxURI);
                                SGAutoMixTelemetryRecordShuffle(result, NO, @"Queue changed while mixing");
                                SGLog(@"automix: smart shuffle deferred, queue changed before write (%lu -> %lu)",
                                      (unsigned long)futureTracks.count, (unsigned long)freshFuture.count);
                                apply();
                                return;
                            }
                            SGAutoMixPlayerBridgeApplyQueue(liveOrder, freshQueue, freshRevision, ^(BOOL applied, NSString *reason) {
                            if (sg_shuffleGeneration != gen) return;
                            sg_shuffling = NO;
                            // Spotify rejects a queue write whose revision moved. That is temporary:
                            // leave the context unmarked and try again.
                            BOOL conflict = !applied && [reason localizedCaseInsensitiveContainsString:@"Conflict"];
                            BOOL transientFail = !applied &&
                                (conflict ||
                                 [reason isEqualToString:@"Spotify player not connected"] ||
                                 [reason isEqualToString:@"No live queue snapshot"] ||
                                 [reason isEqualToString:@"Queue update timed out"]);
                            if (transientFail && ctxURI.length) {
                                sg_scheduleSmartShuffleRetry(ctxURI);
                            } else if (ctxURI.length) {
                                sg_lastShuffledContextURI = [ctxURI copy];
                                sg_shuffleRetryContextURI = nil;
                                sg_shuffleRetryCount = 0;
                                sg_shuffleGiveUpContextURI = nil;
                                sg_shuffleGiveUpUntil = 0;
                            }
                            SGAutoMixTelemetryRecordShuffle(result, applied, reason);
                            SGLog(@"automix: smart shuffle applied=%d (%@) %@ -> next=%@", applied, reason ?: @"ok",
                                  result.summary ?: @"", SGURIString(get(liveOrder.firstObject, @"URI")) ?: @"none");
                            if (applied && liveOrder.count) {
                                // Queue order changed: reset stale pair state and immediately plan + inject
                                // Apple's beat-matched transition for the newly ordered next track(s).
                                sg_armedPairKey = nil;
                                sg_applied = nil;
                                sg_lastPrefetchPairKey = nil;
                                [sg_coreNudgeAt removeAllObjects];
                                [sg_coreNudgeCount removeAllObjects];
                                id liveState = SGPlayerState() ?: sg_state;
                                id curTrack = get(liveState, @"track") ?: freshCurrent ?: currentTrack;
                                id newNext = liveOrder.firstObject;
                                SEL durSel = NSSelectorFromString(@"duration");
                                double dur = (liveState && [liveState respondsToSelector:durSel])
                                    ? ((double (*)(id, SEL))objc_msgSend)(liveState, durSel) : 0;
                                if (!isfinite(dur) || dur < 0) dur = 0;
                                NSString *curURI = SGURIString(get(curTrack, @"URI")) ?: @"";
                                NSString *newNextURI = SGURIString(get(newNext, @"URI")) ?: @"";
                                sg_expectedNextURI = [newNextURI copy];
                                sg_expectedNextUntil = NSProcessInfo.processInfo.systemUptime + 2.0;
                                maybeStartApplePlan(liveState, curTrack, newNext, dur);
                                maybePreplanUpcoming(liveOrder);
                                if (curURI.length && newNextURI.length && SGAppleAutoMixHasCachedPlan(curURI, newNextURI)) {
                                    maybeNudgeCorePipeline([NSString stringWithFormat:@"%@|%@", curURI, newNextURI], YES);
                                }
                            }
                            apply();
                            });
                        });
                    } else {
                        sg_shuffling = NO;
                        if (ctxURI.length) sg_lastShuffledContextURI = [ctxURI copy];
                        NSString *reason = !result.hasAcousticSignals ? @"no BPM data" : @"already optimal";
                        SGAutoMixTelemetryRecordShuffle(result, NO, reason);
                        apply();
                    }
                } else {
                    sg_shuffling = NO;
                    // The first queue snapshot can arrive before Spotify has listed the upcoming songs.
                    if (result.status == SGAutoMixPreflightInsufficientTracks && sg_scheduleSmartShuffleRetry(ctxURI)) {
                        SGAutoMixTelemetryRecordShuffle(result, NO, result.shortSummary);
                        return;
                    }
                    if (ctxURI.length) sg_lastShuffledContextURI = [ctxURI copy];
                    SGAutoMixTelemetryRecordShuffle(result, NO, result.shortSummary);
                    if (result.status == SGAutoMixPreflightInsufficientTracks || result.status == SGAutoMixPreflightLowMixability) {
                        BOOL shouldPrompt = interactive || (ctxURI.length && ![ctxURI isEqualToString:sg_promptedContextURI]);
                        if (shouldPrompt) {
                            if (ctxURI.length) sg_promptedContextURI = [ctxURI copy];
                            SGAutoMixSwitchToCrossfadeFallback();
                        }
                    }
                }
            });
        });
    };
    if (NSThread.isMainThread) run();
    else dispatch_async(dispatch_get_main_queue(), run);
}

NSString *SGAutoMixShuffleStatus(void) {
    return SGAutoMixTelemetryShuffleStatus();
}

void SGAutoMixSettingsChanged(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixSettingsChanged(); }); return; }
    BOOL prevCurveFX = SGAppleAutoMixCoreCurveEffectsEnabled();
    BOOL nextCurveFX = SGAutoMixCurveEffectsEnabled();
    SGAppleAutoMixCoreSetCurveEffectsEnabled(nextCurveFX);
    sg_applied = nil;
    // An explicit change (a draggable slider fires many in a row) must reach Spotify even when the
    // adaptive blend it resolves to matches the last write.
    sg_lastWriteKey = nil;
    sg_lastWriteTime = 0;
    apply();
    if (prevCurveFX != nextCurveFX && SGAutoMixEnabled() && SGAutoMixUsesBeatMatching() && sg_state) {
        id curTrack = get(sg_state, @"track");
        id curFuture = get(sg_state, @"future");
        id curNext = [curFuture isKindOfClass:NSArray.class] ? [(NSArray *)curFuture firstObject] : nil;
        NSString *curURI = SGURIString(get(curTrack, @"URI")) ?: @"";
        NSString *nextURI = SGURIString(get(curNext, @"URI")) ?: @"";
        if (curURI.length && nextURI.length && SGAppleAutoMixHasCachedPlan(curURI, nextURI)) {
            [sg_coreNudgeAt removeAllObjects];
            [sg_coreNudgeCount removeAllObjects];
            maybeNudgeCorePipeline([NSString stringWithFormat:@"%@|%@", curURI, nextURI], NO);
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        SGAutoMixRefreshTransition();
    });
}

NSString *SGAutoMixStatus(void) {
    return sg_status;
}

NSString *SGAutoMixLastTransition(void) {
    return sg_lastTransition;
}

// Spotify writes fade times in milliseconds on long songs and seconds on short ones. Decide the
// unit once for the whole plan: judging each value alone turns a 100 s start + 5 s overlap into
// 100 s..1,005 s.
static double planScale(double start, double length, double duration) {
    if (duration > 0) return (start > duration || (length > duration && length > 12)) ? 1000.0 : 1.0;
    return (start > 3600.0 || length > 3600.0) ? 1000.0 : 1.0;
}

static double metadataNumber(NSDictionary *metadata, NSString *key) {
    id value = metadata[key];
    if ([value isKindOfClass:NSNumber.class]) return [value doubleValue];
    if (![value isKindOfClass:NSString.class]) return NAN;
    double number;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    return [scanner scanDouble:&number] && scanner.isAtEnd ? number : NAN;
}

BOOL SGAutoMixMixWindow(double *outStart, double *outEnd, NSString **outNext) {
    // The newest report, not the last one AutoMix applied: a skip or a queue edit can land between
    // observer callbacks, and the pill must follow the song that is actually current.
    id state = SGPlayerState() ?: sg_state;
    if (!SGAutoMixEnabled() || !state || !eligibleState(state)) return NO;
    id track = get(state, @"track");
    NSDictionary *details = metadata(track);
    id future = get(state, @"future");
    id nextTrack = [future isKindOfClass:NSArray.class] ? [(NSArray *)future firstObject] : nil;
    NSString *fromURI = SGURIString(get(track, @"URI")) ?: @"";
    NSString *toURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
    SEL durationSelector = NSSelectorFromString(@"duration");
    double duration = [state respondsToSelector:durationSelector]
        ? ((double (*)(id, SEL))objc_msgSend)(state, durationSelector) : 0;
    if (!isfinite(duration) || duration < 0) duration = 0;
    // Once Spotify's core applies an AutomixAuto transition, state.duration shrinks to outStart
    // while track metadata keeps the true un-trimmed track length.
    double metaDuration = metadataNumber(details, @"duration") / 1000.0;
    double fullDuration = MAX(duration, (isfinite(metaDuration) && metaDuration > 0) ? metaDuration : 0);
    SGAppleAutoMixPlanData *applePlan = (SGAutoMixUsesBeatMatching() && SGAppleAutoMixCoreHooksInstalled() && fromURI.length && toURI.length)
        ? SGAppleAutoMixCachedPlan(fromURI, toURI) : nil;
    // apply()'s rule: Apple/Spotify beat-matched plan when available; every other case is the
    // configured crossfade over the song's end, so the pill and the sound always name one window.
    BOOL planned = SGAutoMixUsesBeatMatching() && (applePlan != nil || SGAutoMixHasTransition(details));
    double start, length;
    BOOL isClash = NO;
    if (applePlan) {
        start = applePlan.outStartMs / 1000.0;
        length = applePlan.outDurationMs / 1000.0;
        if (!isfinite(length) || length <= 0) return NO;
    } else if (planned) {
        double rawLength = metadataNumber(details, @"audio.fade_out_duration");
        if (!isfinite(rawLength) || rawLength <= 0) rawLength = metadataNumber(details, @"audio.fade_overlap");
        if (details[@"audio.fade_out_start_time"] != nil) {
            double rawStart = metadataNumber(details, @"audio.fade_out_start_time");
            double scale = planScale(rawStart, rawLength, duration);
            start = rawStart / scale;
            length = rawLength / scale;
        } else {
            double rawStop = metadataNumber(details, @"media.stop_position");
            if (isfinite(rawStop) && rawStop > 0 && isfinite(rawLength) && rawLength > 0) {
                double scale = planScale(rawStop, rawLength, duration);
                length = rawLength / scale;
                start = (rawStop / scale) - length;
            } else if (duration > 0 && isfinite(rawLength) && rawLength > 0) {
                double scale = planScale(0, rawLength, duration);
                length = rawLength / scale;
                start = duration - length;
            } else {
                return NO;
            }
        }
        if (!isfinite(length) || length <= 0) return NO;
    } else {
        SGTransitionFacts *facts = SGAutoMixCurrentTransition();
        BOOL exact = facts && facts.timesKnown && facts.outEnd > facts.outStart &&
            [facts.fromURI isEqualToString:fromURI] && [facts.toURI isEqualToString:toURI];
        if (exact) {
            start = facts.outStart;
            length = facts.outEnd - facts.outStart;
        } else {
            length = SGAutoMixUsesBeatMatching()
                ? SGAutoMixAdaptiveBlendSeconds(track, nextTrack, SGAutoMixBlendSeconds(), NULL, &isClash)
                : SGAutoMixBlendSeconds();
            if (duration <= length) return NO;
            start = duration - length;
        }
    }
    if (!isfinite(start) || start < 0 || (fullDuration > 0 && start >= fullDuration)) return NO;
    NSString *next = nil;
    NSArray *tracks = [future isKindOfClass:NSArray.class] ? future : @[];
    id transition = details[@"automix.transition_uri"];
    BOOL named = !applePlan && planned && [transition isKindOfClass:NSString.class];
    for (id track in tracks) {
        if (named && ![SGURIString(get(track, @"URI")) isEqualToString:transition]) continue;
        id title = get(track, @"trackTitle");
        if ([title isKindOfClass:NSString.class]) next = title;
        break;   // the plan's own song, or the next one for the crossfade
    }
    if (outStart) *outStart = start;
    if (outEnd) *outEnd = MIN(start + length, fullDuration > 0 ? fullDuration : start + length);
    if (outNext) *outNext = next;
    return YES;
}

NSString *SGAutoMixTransitionDetails(void) {
    id state = SGPlayerState() ?: sg_state;
    NSDictionary *details = metadata(get(state, @"track"));
    NSMutableArray *lines = [NSMutableArray array];
    [lines addObject:(sg_player ?: SGAutoMixPlayerBridgeActivePlayer()) ? @"Playback controls: connected" : @"Playback controls: waiting for the player"];
    if (available(sg_preferences)) {
        [lines addObject:[NSString stringWithFormat:@"Spotify AutoMix: %@", readBool(sg_preferences, @"audioAutomix") ? @"on" : @"off"]];
        [lines addObject:[NSString stringWithFormat:@"Spotify crossfade: %@ · %.1f s", readBool(sg_preferences, @"audioCrossfade") ? @"on" : @"off", readTime(sg_preferences) / 1000.0]];
    } else [lines addObject:@"Playback settings: waiting for Spotify"];
    [lines addObject:SGAppleAutoMixCoreDiagnosticsSummary()];
    NSArray *future = get(state, @"future");
    id nextTrack = [future isKindOfClass:NSArray.class] ? future.firstObject : nil;
    NSString *curURI = SGURIString(get(get(state, @"track"), @"URI")) ?: @"";
    NSString *nextURI = SGURIString(get(nextTrack, @"URI")) ?: @"";
    SGAppleAutoMixPlanData *applePlan = (curURI.length && nextURI.length) ? SGAppleAutoMixCachedPlan(curURI, nextURI) : nil;
    if (applePlan) {
        NSString *fxDesc = (SGAutoMixCurveEffectsEnabled() && applePlan.activeEffectLabels.count)
            ? [applePlan.activeEffectLabels componentsJoinedByString:@", "]
            : (SGAutoMixCurveEffectsEnabled() ? @"none" : @"disabled");
        [lines addObject:[NSString stringWithFormat:@"\nApple beat-matched plan: out %.2fs..%.2fs, in %.2fs..%.2fs, overlap %.2fs, tempo %.1f -> %.1f BPM (speed %.3fx, fx: %@)",
                          applePlan.outStartMs / 1000.0, (applePlan.outStartMs + applePlan.outDurationMs) / 1000.0,
                          applePlan.inStartMs / 1000.0, (applePlan.inStartMs + applePlan.inDurationMs) / 1000.0,
                          applePlan.overlapMs / 1000.0, applePlan.fromBPM, applePlan.toBPM, applePlan.speedRatio, fxDesc]];
    }
    [lines addObject:@"\nTransition metadata:"];
    NSUInteger before = lines.count;
    for (NSString *key in @[@"automix.mode", @"automix.transition_uri", @"audio.fade_overlap", @"audio.fade_out_start_time",
                            @"audio.fade_out_duration", @"media.stop_position", @"audio.speed_automation"]) {
        id value = details[key];
        if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) [lines addObject:[NSString stringWithFormat:@"%@: %@", key, value]];
    }
    if (lines.count == before) [lines addObject:@"Spotify has supplied no transition metadata for this song."];
    NSString *curFeat = SGAutoMixTrackFeatureLine(get(state, @"track"));
    NSString *nextFeat = SGAutoMixTrackFeatureLine(nextTrack);
    NSString *pairDiag = SGAutoMixPairDiagnostics(get(state, @"track"), nextTrack);
    if (curFeat.length || nextFeat.length || pairDiag.length) {
        [lines addObject:@"\nAcoustic features:"];
        if (curFeat.length) [lines addObject:[NSString stringWithFormat:@"Current: %@", curFeat]];
        if (nextFeat.length) [lines addObject:[NSString stringWithFormat:@"Next: %@", nextFeat]];
        if (pairDiag.length) [lines addObject:pairDiag];
    }
    [lines addObject:SGAutoMixEchoOutDSPStatus()];
    [lines addObject:SGAutoMixTelemetryDetailsBlock()];
    return [lines componentsJoinedByString:@"\n"];
}

static NSString *contextURI(id context) {
    for (NSString *sel in @[@"URI", @"uri", @"URL", @"url"]) {
        NSString *value = SGURIString(get(context, sel));
        if (value.length > 0) return value;
    }
    id pages = get(context, @"pages");
    if ([pages isKindOfClass:NSArray.class] && [pages count] > 0) {
        id firstPage = [pages firstObject];
        for (NSString *sel in @[@"pageURL", @"pageURI", @"URI", @"URL"]) {
            NSString *value = SGURIString(get(firstPage, sel));
            if (value.length > 0) return value;
        }
    }
    return nil;
}

// The request side, which nothing else reports on: whether Spotify was asked for a transition on a context
// at all, and where it could not be, why. Once per context and reason -- a play request is rebuilt often.
static void askedOnce(NSString *uri, NSString *what) {
    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *mark = [NSString stringWithFormat:@"%@ %@", uri.length ? uri : @"(no context)", what];
    if ([logged containsObject:mark]) return;
    [logged addObject:mark];
    SGLog(@"automix: %@", mark);
}

id SGAutoMixCopyContext(id context) {
    if (!SGAutoMixEnabled() || SGPlayerPlaybackIsRemote()) return context;
    NSString *uri = contextURI(context);
    if (![context conformsToProtocol:@protocol(NSCopying)]
        || ![context respondsToSelector:NSSelectorFromString(@"metadata")]
        || ![context respondsToSelector:NSSelectorFromString(@"setMetadata:")]) {
        askedOnce(uri, [NSString stringWithFormat:@"cannot ask for a transition, %@ carries no context metadata",
                        NSStringFromClass(object_getClass(context))]);
        return context;
    }
    @try {
        if (!uri.length) {
            askedOnce(nil, @"cannot ask for a transition, the context has no URI");
            return context;
        }
        NSDictionary *patched = SGAutoMixContextMetadata(uri, get(context, @"metadata"));
        if (!patched) return context;
        id copy = [context copy];
        if (!copy || copy == context) {
            askedOnce(uri, @"cannot ask for a transition, the context does not copy");
            return context;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(copy, NSSelectorFromString(@"setMetadata:"), [patched mutableCopy]);
        askedOnce(uri, @"asked for a transition");
        return copy;
    } @catch (NSException *exception) {
        SGLog(@"automix: context left unchanged: %@", exception.reason);
        return context;
    }
}

id SGAutoMixCopyRequest(id request, BOOL nested) {
    if (!SGAutoMixEnabled() || SGPlayerPlaybackIsRemote() || ![request conformsToProtocol:@protocol(NSCopying)]) return request;
    @try {
        id owner = nested ? get(request, @"preparePlayRequest") : request;
        id context = get(owner, @"context");
        id changed = SGAutoMixCopyContext(context);
        if (!context || changed == context) return request;
        id copy = [request copy];
        if (!copy || copy == request) return request;
        id copiedOwner = nested ? get(copy, @"preparePlayRequest") : copy;
        if (!copiedOwner || copiedOwner == owner || ![copiedOwner respondsToSelector:NSSelectorFromString(@"setContext:")]) {
            askedOnce(nil, [NSString stringWithFormat:@"the transition was dropped, %@ cannot carry a patched context",
                            NSStringFromClass(object_getClass(request))]);
            return request;
        }
        ((void (*)(id, SEL, id))objc_msgSend)(copiedOwner, NSSelectorFromString(@"setContext:"), changed);
        return copy;
    } @catch (NSException *exception) {
        SGLog(@"automix: request left unchanged: %@", exception.reason);
        return request;
    }
}
