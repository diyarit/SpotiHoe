// AutoMix runtime state machine (Shared/AutoMix/AutoMixRuntime.m, AutoMixModel.m, SGTransitionFacts.m) with
// Spotify's player and preferences as fixtures. Checks the preference restore baseline, internal write guard,
// position-report sync and seek recovery, echo tail carry-over and Dual-Deck handover gating.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/AutoMixQueueEngine.h"
#import "Shared/AutoMix/AutoMixPlayerBridge.h"
#import "Shared/AutoMix/AutoMixEchoOutDSP.h"
#import "Shared/AutoMix/AutoMixTelemetry.h"
#import "Shared/AutoMix/SGAutoMixDualDeckController.h"
#import "Shared/AutoMix/AutoMixMetadataProvider.h"
#import "Shared/AutoMix/SGAppleAutoMix.h"
#import "Shared/Player/PlayerState.h"
#import "../harness-fail.h"

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

#pragma mark - Spotify-shaped fixtures

@interface SPTPlayerTrack ()
@property (nonatomic, strong) id URI;
@property (nonatomic, copy) NSString *UID;
@property (nonatomic, copy) NSString *trackTitle;
@property (nonatomic, copy) NSString *provider;
@property (nonatomic, copy) NSDictionary *metadata;
@end
@implementation SPTPlayerTrack
@end

@interface SPTPlayerOptions ()
@property (nonatomic) BOOL repeatingTrack;
@property (nonatomic) BOOL repeatingContext;
@property (nonatomic) BOOL shufflingContext;
@end
@implementation SPTPlayerOptions
@end

@interface SPTPlayerState ()
@property (nonatomic, strong) SPTPlayerTrack *track;
@property (nonatomic, strong) id contextURI;
@property (nonatomic, strong) SPTPlayerOptions *options;
@property (nonatomic, copy) NSArray *future;
@property (nonatomic, strong) NSDate *timestamp;
@property (nonatomic) double position;
@property (nonatomic) double positionAsOfTimestamp;
@property (nonatomic) double duration;
@property (nonatomic) double playbackSpeed;
@property (nonatomic) BOOL isPaused;
@property (nonatomic) BOOL isPlaying;
@end
@implementation SPTPlayerState
@end

static SPTPlayerState *g_state;
static BOOL g_singOn;
static NSMutableDictionary<NSString *, NSString *> *g_losslessFiles;
static BOOL g_clash;
static SPTPlayerState *g_lastShuffleState;

NSNotificationName const SGPlayerPlaybackLocationDidChangeNotification = @"local";
NSString *SGL(NSString *key, NSString *english) { return english; }
NSString *SGURIString(id value) {
    return [value isKindOfClass:NSString.class] ? value :
        [value isKindOfClass:NSURL.class] ? [value absoluteString] : nil;
}
SPTPlayerState *SGPlayerState(void) { return g_state; }
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {}
static BOOL g_localPlayback = YES;
BOOL SGPlayerPlaybackIsLocal(void) { return g_localPlayback; }
BOOL SGPlayerPlaybackIsRemote(void) { return !g_localPlayback; }
BOOL SGSingOn(void) { return g_singOn; }
NSString *SGLosslessStoreFile(NSString *uri, NSString *title, double duration) {
    return g_losslessFiles[uri];
}

BOOL SGFlag(NSString *key, BOOL fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value boolValue] : fallback;
}
BOOL SGEnabled(NSString *key) { return SGFlag(key, YES); }
BOOL SGHidden(NSString *key) { return SGFlag(key, NO); }
void SGSetEnabled(NSString *key, BOOL on) { [NSUserDefaults.standardUserDefaults setBool:on forKey:key]; }
NSInteger SGInt(NSString *key, NSInteger fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value integerValue] : fallback;
}
void SGSetInt(NSString *key, NSInteger value) { [NSUserDefaults.standardUserDefaults setInteger:value forKey:key]; }
void SGPrefsChanged(void) {}

@implementation SGAutoMixTrackFeatures
@end
static NSInteger g_adaptiveSeconds;
static SGAutoMixTrackFeatures *g_features;
SGAutoMixTrackFeatures *SGAutoMixFeaturesForTrack(id track) {
    NSString *uri = SGURIString([track respondsToSelector:@selector(URI)] ? [track valueForKey:@"URI"] : nil);
    if (!uri.length) return nil;
    SGAutoMixTrackFeatures *f = [SGAutoMixTrackFeatures new];
    f.uri = uri;
    f.title = [track respondsToSelector:@selector(trackTitle)] ? [track valueForKey:@"trackTitle"] : nil;
    f.fadeOutTempoBPM = 120;
    f.fadeInTempoBPM = 120;
    f.hasServerPlan = NO;
    return f;
}
NSInteger SGAutoMixAdaptiveBlendSeconds(id currentTrack, id nextTrack, NSInteger maxSeconds,
                                        NSString **outReason, BOOL *outIsClash) {
    if (outIsClash) *outIsClash = g_clash;
    if (outReason) *outReason = g_clash ? @"clash" : @"tempo";
    if (g_adaptiveSeconds > 0) return MIN(g_adaptiveSeconds, maxSeconds);
    return g_clash ? 1 : maxSeconds;
}
void SGAutoMixPrefetchFeaturesForTracks(NSArray *tracks, void (^completion)(NSUInteger, NSUInteger, NSUInteger, NSUInteger)) {
    if (completion) completion(0, 0, 0, 0);
}
NSString *SGAutoMixTrackFeatureLine(id track) { return nil; }
NSString *SGAutoMixPairDiagnostics(id currentTrack, id nextTrack) { return nil; }
static BOOL g_applePlannerAvailable;
static BOOL g_appleCoreHooksInstalled;
static BOOL g_appleCoreActive;
static BOOL g_appleCoreCurveEffects = YES;
static NSInteger g_applePlanPairCalls;
static NSString *g_appleLastPlanToURI;
static NSMutableDictionary<NSString *, SGAppleAutoMixPlanData *> *g_applePlans;
static NSMutableSet<NSString *> *g_appleInjectedPairs;

BOOL SGAppleAutoMixPlannerAvailable(void) { return g_applePlannerAvailable; }
BOOL SGAppleAutoMixCoreHooksInstalled(void) { return g_appleCoreHooksInstalled; }
void SGAppleAutoMixInstallCoreHooks(void) {}
void SGAppleAutoMixRegisterMetadataBridge(void) {}
void SGAppleAutoMixCoreSetActive(BOOL active) { g_appleCoreActive = active; }
static BOOL g_appleSkipHeld;
void SGAppleAutoMixCoreHoldSkip(BOOL hold) { g_appleSkipHeld = hold; }
BOOL SGAppleAutoMixCoreSkipHeld(void) { return g_appleSkipHeld; }
void SGAppleAutoMixCoreSetCurveEffectsEnabled(BOOL enabled) { g_appleCoreCurveEffects = enabled; }
BOOL SGAppleAutoMixCoreCurveEffectsEnabled(void) { return g_appleCoreCurveEffects; }
BOOL SGAppleAutoMixCoreHasInjectedPair(NSString *fromURI, NSString *toURI) {
    if (!fromURI.length || !toURI.length) return NO;
    return [g_appleInjectedPairs containsObject:[NSString stringWithFormat:@"%@|%@", fromURI, toURI]];
}
NSString *SGAppleAutoMixCoreDiagnosticsSummary(void) { return @"Core AutomixAuto hooks: fixture"; }
SGAppleAutoMixPlanData *SGAppleAutoMixCachedPlan(NSString *fromURI, NSString *toURI) {
    if (!fromURI.length || !toURI.length) return nil;
    return g_applePlans[[NSString stringWithFormat:@"%@|%@", fromURI, toURI]];
}
BOOL SGAppleAutoMixHasCachedPlan(NSString *fromURI, NSString *toURI) {
    return SGAppleAutoMixCachedPlan(fromURI, toURI) != nil;
}
BOOL SGAppleAutoMixHasAnyCachedPlan(void) { return g_applePlans.count > 0; }
void SGAppleAutoMixClearPlans(void) { [g_applePlans removeAllObjects]; }
void SGAppleAutoMixPlanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                            void (^completion)(SGAppleAutoMixPlanData *plan, NSString *reason)) {
    g_applePlanPairCalls++;
    g_appleLastPlanToURI = [toInfo[@"uri"] copy];
    if (completion) completion(nil, @"fixture");
}
void SGAppleAutoMixPreplanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                               void (^completion)(SGAppleAutoMixPlanData *plan)) {
    if (completion) completion(nil);
}

#pragma mark - preferences and original-settings baseline

// The Spotify preferences object under its real class name so AutoMix.x's Logger hooks install on it.
@interface _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation : NSObject
@property (nonatomic) BOOL automix;
@property (nonatomic) BOOL crossfade;
@property (nonatomic) NSInteger time;
@property (nonatomic) NSInteger playbackSpeed;
@end
@implementation _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (instancetype)initWithScheduler:(id)scheduler { return [super init]; }
- (BOOL)audioAutomix { return self.automix; }
- (BOOL)audioCrossfade { return self.crossfade; }
- (NSInteger)audioCrossfadeTime { return self.time; }
- (void)setAudioAutomix:(BOOL)on { self.automix = on; }
- (void)setAudioCrossfade:(BOOL)on { self.crossfade = on; }
- (void)setAudioCrossfadeTime:(NSInteger)ms { self.time = ms; }
@end
static _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation *g_prefs;
static SGTransitionSettings g_settingsBaseline = {NO, NO, 0};

static void syncSettingsBaseline(void) {
    if (!g_prefs) return;
    g_settingsBaseline = (SGTransitionSettings){g_prefs.automix, g_prefs.crossfade, g_prefs.time};
}
id SGSpotifyPreferences(void) {
    return (id)g_prefs;
}
void SGRequireClasses(NSArray<NSString *> *names) {}
void SGRegisterFlagForcer(BOOL beats, SGFlagForcer atLaunch, SGFlagForcer locked) {}
NSDictionary<NSString *, NSString *> *SGPremiumProductStateValues(void) { return nil; }
NSString *SGPremiumProductStateValue(NSString *key) { return nil; }
@interface SPTEsperantoPlayer : NSObject
@end
@implementation SPTEsperantoPlayer
@end

#pragma mark - fake engines

static NSString *g_echoMode = @"idle";
static NSInteger g_echoArmCalls, g_echoOnSwitchCalls, g_echoDisarmCalls, g_echoCancelCalls;
static BOOL g_echoPending;
static double g_echoLastArm;
void SGAutoMixEchoOutDSPRegister(void) {}
void SGAutoMixEchoOutDSPArm(double secondsUntilEnd, double beatSeconds) {
    g_echoArmCalls++;
    g_echoLastArm = secondsUntilEnd;
    if ([g_echoMode isEqualToString:@"tail"]) g_echoPending = YES;
    else { g_echoMode = secondsUntilEnd > 2.5 ? @"armed" : @"capturing"; g_echoPending = NO; }
}
void SGAutoMixEchoOutDSPOnTrackSwitch(void) {
    g_echoOnSwitchCalls++;
    if ([g_echoMode isEqualToString:@"capturing"]) g_echoMode = @"tail";
    else if ([g_echoMode isEqualToString:@"armed"]) { g_echoMode = @"idle"; g_echoPending = NO; }
}
void SGAutoMixEchoOutDSPDisarm(void) { g_echoDisarmCalls++; g_echoMode = @"idle"; g_echoPending = NO; }
void SGAutoMixEchoOutDSPCancelPending(void) { g_echoCancelCalls++; g_echoPending = NO; }
BOOL SGAutoMixEchoOutDSPIsTailing(void) { return [g_echoMode isEqualToString:@"tail"]; }
BOOL SGAutoMixEchoOutDSPIsArmed(void) { return g_echoMode.length && ![g_echoMode isEqualToString:@"idle"]; }
void SGPlayerSetAutoMixAudioPath(BOOL on) { (void)on; }
NSString *SGAutoMixEchoOutDSPStatus(void) { return g_echoMode; }

static BOOL g_dualActive, g_dualCanOpen;
static NSString *g_dualFrom, *g_dualTo;
static double g_dualOutStart, g_dualOutEnd, g_dualInStart, g_dualInEnd;
static NSInteger g_dualArmCalls, g_dualDisarmCalls, g_dualAbortCalls, g_dualSyncCalls, g_dualCanOpenCalls;
static double g_dualLastSyncPos, g_dualLastArmBlend;
static NSString *g_dualLastArmTo;
static uint64_t g_dualFailedGeneration;
void SGAutoMixDualDeckSetupObservers(void) {}
BOOL SGAutoMixDualDeckCanOpen(NSString *path) {
    g_dualCanOpenCalls++;
    return g_dualCanOpen && path.length > 0;
}
uint64_t SGAutoMixDualDeckFailedGeneration(void) { return g_dualFailedGeneration; }
uint64_t SGAutoMixDualDeckArm(NSString *fromURI, NSString *fromPath, double fromDuration, double fromPos,
                              NSString *toURI, NSString *toPath, double blendSeconds) {
    if (!toPath.length || fromDuration <= 0 || blendSeconds <= 0) return 0;
    g_dualArmCalls++;
    g_dualLastArmTo = [toURI copy];
    g_dualLastArmBlend = blendSeconds;
    g_dualActive = YES;
    g_dualFrom = [fromURI copy];
    g_dualTo = [toURI copy];
    g_dualOutStart = MAX(0, fromDuration - blendSeconds);
    g_dualOutEnd = g_dualOutStart + blendSeconds;
    g_dualInStart = 0;
    g_dualInEnd = blendSeconds;
    return (uint64_t)g_dualArmCalls;
}
void SGAutoMixDualDeckSyncPosition(double posSec) { g_dualSyncCalls++; g_dualLastSyncPos = posSec; }
void SGAutoMixDualDeckDisarm(void) { g_dualDisarmCalls++; g_dualActive = NO; }
void SGAutoMixDualDeckAbortNow(void) { g_dualAbortCalls++; g_dualActive = NO; }
BOOL SGAutoMixDualDeckIsActive(void) { return g_dualActive; }
BOOL SGAutoMixDualDeckIsEngaged(void) { return g_dualActive; }
BOOL SGAutoMixDualDeckCurrentWindow(NSString **outFrom, NSString **outTo, double *outStart, double *outEnd,
                                    double *inStart, double *inEnd) {
    if (!g_dualActive) return NO;
    if (outFrom) *outFrom = g_dualFrom;
    if (outTo) *outTo = g_dualTo;
    if (outStart) *outStart = g_dualOutStart;
    if (outEnd) *outEnd = g_dualOutEnd;
    if (inStart) *inStart = g_dualInStart;
    if (inEnd) *inEnd = g_dualInEnd;
    return YES;
}

static NSInteger g_shuffleFetchCalls, g_shuffleComputeCalls, g_shuffleApplyCalls;
static BOOL g_applyQueueSucceeds;
static NSString *g_applyQueueReason;
static NSArray *g_shuffleReorderedTracks;
static NSArray *g_lastAppliedTracks;
void SGAutoMixPlayerBridgeRegisterPlayer(id player) {}
id SGAutoMixPlayerBridgeActivePlayer(void) { return nil; }
void SGAutoMixPlayerBridgeFetchQueue(void (^completion)(id, NSArray *, id, NSString *)) {
    g_shuffleFetchCalls++;
    if (completion) completion(g_state.track, g_state.future, [NSObject new], @"rev");
}
void SGAutoMixPlayerBridgeApplyQueue(NSArray *reordered, id queueObject, NSString *revision, void (^completion)(BOOL, NSString *)) {
    g_shuffleApplyCalls++;
    g_lastAppliedTracks = reordered;
    NSString *reason = g_applyQueueSucceeds ? @"Active queue reordered" : (g_applyQueueReason ?: @"fixture");
    if (completion) completion(g_applyQueueSucceeds, reason);
}
void SGAutoMixLogLine(NSString *line) {}
void SGAutoMixPlayerBridgeSkipAndSeek(NSString *fromURI, NSString *expectedTrackURI, double targetSeconds, void (^completion)(BOOL)) {
    (void)fromURI; (void)expectedTrackURI; (void)targetSeconds;
    if (completion) completion(YES);
}
@implementation SGAutoMixEngineResult
@end
static SGAutoMixPreflightStatus g_shuffleStatus = SGAutoMixPreflightReady;
static BOOL g_shuffleOrderChanged, g_shuffleHasSignals;
void SGAutoMixEngineComputeOrder(id currentTrack, NSArray *futureTracks, BOOL preserveHandQueue,
                                 void (^completion)(SGAutoMixEngineResult *result)) {
    g_shuffleComputeCalls++;
    SGAutoMixEngineResult *result = [SGAutoMixEngineResult new];
    result.status = g_shuffleStatus;
    result.reorderedTracks = g_shuffleReorderedTracks ?: futureTracks;
    result.orderChanged = g_shuffleOrderChanged;
    result.hasAcousticSignals = g_shuffleHasSignals;
    result.shortSummary = @"test";
    if (completion) completion(result);
}
void SGAutoMixTelemetrySetShuffling(BOOL active) {}
void SGAutoMixTelemetryRecordTransition(BOOL server, BOOL echo) {}
void SGAutoMixTelemetryRecordDualDeckTransition(BOOL locked, float ncc) {}
void SGAutoMixTelemetryRecordShuffle(SGAutoMixEngineResult *result, BOOL applied, NSString *reason) {}
NSString *SGAutoMixTelemetrySummary(void) { return @""; }
NSString *SGAutoMixTelemetryShuffleStatus(void) { return @""; }
NSString *SGAutoMixTelemetryDetailsBlock(void) { return @""; }

#pragma mark - scenario helpers

static SPTPlayerTrack *track(NSString *uri, NSString *title) {
    SPTPlayerTrack *value = [SPTPlayerTrack new];
    value.URI = uri;
    value.UID = [uri stringByAppendingString:@"#uid"];
    value.trackTitle = title;
    value.provider = @"context";
    value.metadata = @{@"title": title};
    return value;
}

static SPTPlayerState *state(NSString *current, NSString *next, NSString *context,
                             double duration, double position, double t) {
    SPTPlayerState *value = [SPTPlayerState new];
    value.track = track(current, current);
    value.future = next ? @[track(next, @"Next")] : @[];
    value.contextURI = context;
    value.options = [SPTPlayerOptions new];
    value.duration = duration;
    value.position = position;
    value.positionAsOfTimestamp = position;
    value.playbackSpeed = 1;
    value.isPaused = NO;
    value.isPlaying = YES;
    value.timestamp = [NSDate dateWithTimeIntervalSinceReferenceDate:100000 + t];
    return value;
}

static void resetScenario(void) {
    for (NSString *key in @[SGKeyAutoMix, SGKeyAutoMixStyle, SGKeyAutoMixLength, SGKeyAutoMixSmartShuffle,
                            SGKeyAutoMixPreserveQueue, SGKeyAutoMixEchoOut, SGKeyAutoMixDualDeck, SGKeyAutoMixCurveEffects,
                            SGKeyAutoMixSaved, SGKeyAutoMixPlaylists, SGKeyAutoMixLikedSongs, SGKeyAutoMixAlbums,
                            SGKeyAutoMixRadio, SGKeyAutoMixQueue, SGKeyAutoMixAutoplay])
        [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixSmartShuffle];
    [NSUserDefaults.standardUserDefaults setInteger:SGAutoMixBeatMatched forKey:SGKeyAutoMixStyle];
    [NSUserDefaults.standardUserDefaults setInteger:5 forKey:SGKeyAutoMixLength];
    [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixEchoOut];
    g_prefs = [_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation new];
    g_prefs.automix = NO;
    g_prefs.crossfade = NO;
    g_prefs.time = 0;
    g_prefs.playbackSpeed = 1;
    syncSettingsBaseline();
    g_echoMode = @"idle";
    g_echoPending = NO;
    g_echoArmCalls = g_echoOnSwitchCalls = g_echoDisarmCalls = g_echoCancelCalls = 0;
    g_echoLastArm = 0;
    g_dualActive = NO;
    g_dualCanOpen = YES;
    g_dualFrom = g_dualTo = nil;
    g_dualArmCalls = g_dualDisarmCalls = g_dualAbortCalls = g_dualSyncCalls = 0;
    g_dualCanOpenCalls = 0;
    g_dualFailedGeneration = 0;
    g_dualLastSyncPos = 0;
    g_dualLastArmBlend = 0;
    g_shuffleStatus = SGAutoMixPreflightReady;
    g_shuffleOrderChanged = g_shuffleHasSignals = NO;
    g_shuffleFetchCalls = g_shuffleComputeCalls = g_shuffleApplyCalls = 0;
    g_applyQueueSucceeds = NO;
    g_applyQueueReason = nil;
    g_shuffleReorderedTracks = nil;
    g_lastAppliedTracks = nil;
    g_losslessFiles = [NSMutableDictionary dictionary];
    g_applePlans = [NSMutableDictionary dictionary];
    g_appleInjectedPairs = [NSMutableSet set];
    g_applePlannerAvailable = NO;
    g_appleCoreHooksInstalled = NO;
    g_appleCoreActive = NO;
    g_appleCoreCurveEffects = YES;
    g_applePlanPairCalls = 0;
    g_appleLastPlanToURI = nil;
    g_clash = NO;
    g_adaptiveSeconds = 0;
    g_state = nil;
    SGAutoMixPlayerStateChanged(nil);
    SGAutoMixSettingsChanged();
    SGAutoMixPreferencesAvailable(g_prefs);
}

static void setSaved(BOOL automix, BOOL crossfade, NSInteger milliseconds) {
    [NSUserDefaults.standardUserDefaults setObject:@[@(automix), @(crossfade), @(milliseconds)] forKey:SGKeyAutoMixSaved];
}

static void simulateApplyStyle(BOOL automix, BOOL crossfade, NSInteger milliseconds) {
    SGAutoMixBeginInternalPreferencesWrite();
    g_prefs.audioCrossfadeTime = milliseconds;
    g_prefs.audioCrossfade = crossfade;
    g_prefs.audioAutomix = automix;
    SGAutoMixEndInternalPreferencesWrite();
}

static NSArray<NSNumber *> *savedArray(void) {
    return [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved];
}

int main(void) {
    @autoreleasepool {
        static NSString *const playlist = @"spotify:playlist:test";
        static NSString *const show = @"spotify:show:test";

        // 1. Enabling applies its style; internal writes never corrupt the saved original settings.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:a1", @"spotify:track:b1", playlist, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 5000,
              @"enabled AutoMix turns Spotify Automix off so the fallback crossfade is not ignored");
        check([savedArray() isEqualToArray:@[@NO, @NO, @0]],
              @"AutoMix's own preference writes do not overwrite the saved original settings");

        // 1b. A song with a Spotify transition plan keeps Automix on and crossfade off (Tier 1).
        g_state = state(@"spotify:track:a1", @"spotify:track:b1", playlist, 200, 0, 1.5);
        g_state.track.metadata = @{@"title": @"a1", @"automix.transition_uri": @"spotify:track:b1"};
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == YES && g_prefs.crossfade == NO && [SGAutoMixStatus() hasPrefix:@"Tier 1"],
              [NSString stringWithFormat:@"a Spotify transition plan turns Automix back on and crossfade off (prefs=%d/%d/%ld status=%@)",
               g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time, SGAutoMixStatus()]);

        // 1c. Crossfade style turns Spotify Automix off even when Spotify's own Automix preference was on.
        g_prefs.automix = YES; g_prefs.crossfade = NO; g_prefs.time = 5000;
        SGAutoMixSetStyle(SGAutoMixCrossfade);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 5000 &&
              [SGAutoMixStatus() hasPrefix:@"Crossfade"],
              @"Crossfade style overrides Spotify's own Automix preference");
        SGAutoMixSetStyle(SGAutoMixBeatMatched);

        // 2. An edit from Spotify's page updates the saved restore baseline and the blend length.
        [g_prefs setAudioCrossfadeTime:7000];
        check([savedArray()[2] isEqual:@7000] && SGInt(SGKeyAutoMixLength, 5) == 7,
              @"external crossfade length updates the restore baseline and stored blend length");
        SPTPlayerState *nextReport = state(@"spotify:track:a1", @"spotify:track:b1", playlist, 200, 1, 2);
        SGAutoMixPlayerReported(nextReport);
        check(g_prefs.time == 7000, @"position report keeps the externally chosen 7 s length");
        check([savedArray() isEqualToArray:@[@NO, @NO, @7000]],
              @"the runtime's reapply leaves the external baseline alone");

        // 3. Turning AutoMix off restores Spotify's original settings and never the style it left.
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMix];
        SGTransitionSettings original;
        check(SGAutoMixOriginalTransitionSettings(&original) && original.automix == NO && original.crossfade == NO &&
              original.milliseconds == 7000, @"original settings survive until switch-off");
        SGAutoMixApply(NO);
        SGAutoMixSettingsChanged();
        check(g_prefs.automix == NO && g_prefs.crossfade == NO && g_prefs.time == 7000,
              @"switch-off keeps Spotify's restored original settings");

        // 4. Outside selected music contexts Spotify's baseline is active; re-entering re-applies AutoMix.
        resetScenario();
        g_prefs.automix = NO; g_prefs.crossfade = YES; g_prefs.time = 8000;
        syncSettingsBaseline();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:a2", @"spotify:track:b2", show, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 8000,
              @"outside selected contexts Spotify's saved settings are restored while AutoMix stays on");
        check(savedArray().count == 3, @"restoring outside contexts keeps the switch-on baseline");
        g_state = state(@"spotify:track:a2", @"spotify:track:b2", playlist, 200, 0, 2);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 8000,
              @"returning to a playlist re-applies AutoMix's style");

        // 4b. Switch-on takes Spotify's existing blend length; style and slider changes keep it without
        // overwriting the saved original settings.
        resetScenario();
        g_prefs.automix = NO; g_prefs.crossfade = YES; g_prefs.time = 8000;
        syncSettingsBaseline();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        check(SGInt(SGKeyAutoMixLength, 5) == 8 && g_prefs.automix == YES && g_prefs.crossfade == YES &&
              g_prefs.time == 8000 && [savedArray() isEqualToArray:@[@NO, @YES, @8000]],
              [NSString stringWithFormat:@"switch-on adopts Spotify's 8 s blend and keeps the original saved (len=%ld prefs=%d/%d/%ld saved=%@)",
               (long)SGInt(SGKeyAutoMixLength, 5), g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time, savedArray()]);
        SGAutoMixSetStyle(SGAutoMixCrossfade);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 8000 &&
              [savedArray() isEqualToArray:@[@NO, @YES, @8000]],
              @"style change writes Spotify's AutoMix flag at the stored 8 s blend without corrupting the baseline");
        SGAutoMixSetSeconds(6);
        check(SGInt(SGKeyAutoMixLength, 5) == 6 && g_prefs.time == 6000 &&
              [savedArray() isEqualToArray:@[@NO, @YES, @8000]],
              @"blend-length change updates Spotify's time and the stored length only");
        g_prefs.audioCrossfadeTime = 9000;
        check([savedArray() isEqualToArray:@[@NO, @YES, @9000]] && SGInt(SGKeyAutoMixLength, 5) == 9,
              @"a Playback-page time edit updates the baseline and stored blend length");

        // 4c. Dragging the blend length in Beat-matched style leaves Spotify at the adaptive length, not the
        // slider's raw seconds, even when several values arrive inside the write throttle window.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixEchoOut];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_adaptiveSeconds = 3;
        g_state = state(@"spotify:track:l1", @"spotify:track:l2", playlist, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 3000,
              @"Beat-matched fallback writes the adaptive blend length");
        SGAutoMixSetSeconds(6);
        SGAutoMixSetSeconds(9);
        SGAutoMixSetSeconds(12);
        check(SGInt(SGKeyAutoMixLength, 5) == 12 && g_prefs.time == 3000 &&
              g_prefs.automix == NO && g_prefs.crossfade == YES,
              [NSString stringWithFormat:@"rapid blend-length drags keep Spotify at the adaptive length (len=%ld prefs=%d/%d/%ld)",
               (long)SGInt(SGKeyAutoMixLength, 5), g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time]);

        // 5. Echo-Out tail survives the next track and a pending arm for a clashing or non-clashing pair.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setInteger:5 forKey:SGKeyAutoMixLength];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_clash = YES;
        g_state = state(@"spotify:track:e1", @"spotify:track:e2", playlist, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_echoArmCalls == 1 && [g_echoMode isEqualToString:@"armed"] &&
              g_prefs.time == 1000 && g_prefs.crossfade == YES && g_prefs.automix == NO &&
              [savedArray() isEqualToArray:@[@NO, @NO, @0]],
              @"clashing pair arms echo-out at a 1 s crossfade without corrupting the baseline");
        g_echoMode = @"capturing";
        g_echoDisarmCalls = 0;
        g_echoCancelCalls = 0;
        g_state = state(@"spotify:track:e2", @"spotify:track:e3", playlist, 200, 0, 2);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_echoOnSwitchCalls == 1 && [g_echoMode isEqualToString:@"tail"] &&
              g_echoDisarmCalls == 0 && g_echoArmCalls == 2 && g_echoPending,
              [NSString stringWithFormat:@"the echo tail keeps decaying under the next track while its own pair arms pending (switch=%ld mode=%@ disarm=%ld arm=%ld pending=%d)",
               (long)g_echoOnSwitchCalls, g_echoMode, (long)g_echoDisarmCalls, (long)g_echoArmCalls, g_echoPending]);
        g_clash = NO;
        g_state = state(@"spotify:track:e3", @"spotify:track:e4", playlist, 200, 0, 3);
        SGAutoMixPlayerStateChanged(g_state);
        check([g_echoMode isEqualToString:@"tail"] && g_echoDisarmCalls == 0 && g_echoCancelCalls == 1,
              [NSString stringWithFormat:@"a non-echo next pair cancels a queued arm but lets the current tail finish (mode=%@ disarm=%ld cancel=%ld)",
               g_echoMode, (long)g_echoDisarmCalls, (long)g_echoCancelCalls]);

        // 5b. A plan that arrives after echo-out must put the user's blend length back.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setInteger:5 forKey:SGKeyAutoMixLength];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_clash = YES;
        g_state = state(@"spotify:track:e5", @"spotify:track:e6", playlist, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.time == 1000 && [g_echoMode isEqualToString:@"armed"],
              @"echo-out still uses the 1 s overlap while the pair has no plan");
        g_state.track.metadata = @{@"title": @"e5", @"audio.fade_overlap": @"2400"};
        SGAutoMixPlayerStateChanged(g_state);
        check(g_prefs.time == 5000 && g_prefs.automix == YES &&
              [SGAutoMixStatus() hasPrefix:@"Tier 1"],
              [NSString stringWithFormat:@"Tier 1 restores the user's 5 s blend after echo-out (time=%ld automix=%d status=%@)",
               (long)g_prefs.time, g_prefs.automix, SGAutoMixStatus()]);

        // 6. Position reports sync Dual-Deck; a seek aborts the old blend and re-arms at the new position.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixEchoOut];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_losslessFiles[@"spotify:track:d2"] = @"/tmp/automix-b.flac";
        g_state = state(@"spotify:track:d1", @"spotify:track:d2", playlist, 200, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 1 && g_dualActive && [g_dualLastArmTo isEqualToString:@"spotify:track:d2"],
              @"Dual-Deck arms for the Lossless next track");
        g_state = state(@"spotify:track:d1", @"spotify:track:d2", playlist, 200, 11, 2);
        SGAutoMixPlayerReported(g_state);
        check(g_dualSyncCalls == 1 && fabs(g_dualLastSyncPos - 11) < 0.001 && g_dualAbortCalls == 0,
              @"a normal position report syncs Dual-Deck instead of re-arming it");
        // Remaining time under 1.5 s must not disarm the blend that is already running.
        NSInteger disarmsBeforeNearEnd = g_dualDisarmCalls;
        g_state = state(@"spotify:track:d1", @"spotify:track:d2", playlist, 13, 12, 3);
        SGAutoMixPlayerReported(g_state);
        check(g_dualActive && g_dualDisarmCalls == disarmsBeforeNearEnd && g_dualSyncCalls == 2 &&
              fabs(g_dualLastSyncPos - 12) < 0.001,
              @"an armed Dual-Deck keeps blending through the final seconds");
        g_state = state(@"spotify:track:d1", @"spotify:track:d2", playlist, 200, 150, 4);
        SGAutoMixPlayerReported(g_state);
        check(g_dualAbortCalls == 1 && g_dualArmCalls == 2 && g_dualActive,
              @"a seek aborts the old Dual-Deck and re-arms at the new position");
        double start = 0, end = 0;
        NSString *nextTitle = nil;
        BOOL hasWindow = SGAutoMixMixWindow(&start, &end, &nextTitle);
        check(hasWindow && fabs(start - g_dualOutStart) < 0.001 && fabs(end - g_dualOutEnd) < 0.001 &&
              [nextTitle isEqualToString:@"Next"],
              @"the mixing pill uses Dual-Deck's controller window, not a guessed song-end window");

        // 7. A handover for another pair is not disarmed or replaced while it is still running.
        g_dualFrom = @"spotify:track:old1";
        g_dualTo = @"spotify:track:old2";
        NSInteger armsBefore = g_dualArmCalls, disarmsBefore = g_dualDisarmCalls;
        g_state = state(@"spotify:track:d1", @"spotify:track:d2", playlist, 200, 151, 5);
        SGAutoMixPlayerReported(g_state);
        check(g_dualArmCalls == armsBefore && g_dualDisarmCalls == disarmsBefore,
              @"an active handover for another pair blocks arming and disarming");

        // 8. Unreadable or failed Dual-Deck media falls back to Tier 3A instead of leaving AutoMix idle.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixEchoOut];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_losslessFiles[@"spotify:track:f2"] = @"/tmp/automix-missing.flac";
        g_dualCanOpen = NO;
        g_state = state(@"spotify:track:f1", @"spotify:track:f2", playlist, 200, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 0 && g_dualCanOpenCalls == 1 &&
              g_prefs.automix == NO && g_prefs.crossfade == YES && g_prefs.time == 5000 &&
              [SGAutoMixStatus() hasPrefix:@"Tier 3A"],
              [NSString stringWithFormat:@"an unreadable Lossless file falls back to crossfade (arm=%ld can=%ld prefs=%d/%d/%ld status=%@)",
               (long)g_dualArmCalls, (long)g_dualCanOpenCalls, g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time, SGAutoMixStatus()]);
        SGAutoMixPlayerReported(state(@"spotify:track:f1", @"spotify:track:f2", playlist, 200, 11, 2));
        check(g_dualArmCalls == 0 && g_dualCanOpenCalls == 1,
              @"a failed pair is not re-probed on every position report");

        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixEchoOut];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_losslessFiles[@"spotify:track:g2"] = @"/tmp/automix-b.flac";
        g_state = state(@"spotify:track:g1", @"spotify:track:g2", playlist, 200, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 1 && g_dualActive, @"a readable Lossless file arms Dual-Deck");
        g_dualActive = NO;
        g_dualFailedGeneration = 1;
        SGAutoMixPlayerReported(state(@"spotify:track:g1", @"spotify:track:g2", playlist, 200, 11, 2));
        check(g_dualActive == NO && g_prefs.automix == NO && g_prefs.crossfade == YES &&
              g_prefs.time == 5000 && [SGAutoMixStatus() hasPrefix:@"Tier 3A"],
              [NSString stringWithFormat:@"an arm that fails after opening falls back to crossfade and clears Tier 2 (arm=%ld active=%d prefs=%d/%d/%ld status=%@)",
               (long)g_dualArmCalls, g_dualActive, g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time, SGAutoMixStatus()]);
        g_losslessFiles[@"spotify:track:g3"] = @"/tmp/automix-c.flac";
        g_state = state(@"spotify:track:g2", @"spotify:track:g3", playlist, 200, 0, 3);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 2 && g_dualActive,
              @"a new track clears the failed-pair cache and can arm Dual-Deck again");

        // 8b. Switching style or disabling Dual-Deck disarms an armed deck and uses Crossfade settings.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixEchoOut];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_losslessFiles[@"spotify:track:h2"] = @"/tmp/automix-b.flac";
        g_state = state(@"spotify:track:h1", @"spotify:track:h2", playlist, 200, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 1 && g_dualActive,
              @"Dual-Deck arms for the Lossless next track before the style change");
        SGAutoMixSetStyle(SGAutoMixCrossfade);
        check(g_dualActive == NO && g_prefs.crossfade == YES && g_prefs.time == 5000 &&
              g_prefs.automix == NO && [SGAutoMixStatus() hasPrefix:@"Crossfade"],
              [NSString stringWithFormat:@"switching to Crossfade disarms Dual-Deck and writes Crossfade settings (%d/%d/%ld %@)",
               g_prefs.automix, g_prefs.crossfade, (long)g_prefs.time, SGAutoMixStatus()]);
        SGAutoMixSetStyle(SGAutoMixBeatMatched);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == 2 && g_dualActive,
              @"switching back to Beat-matched arms a fresh Dual-Deck");
        g_losslessFiles[@"spotify:track:h3"] = @"/tmp/automix-c.flac";
        g_state = state(@"spotify:track:h2", @"spotify:track:h3", playlist, 200, 0, 2);
        NSInteger abortsBefore = g_dualAbortCalls;
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualAbortCalls == abortsBefore &&
              [SGAutoMixLastTransition() containsString:@"Tier 2 Dual-Deck"],
              [NSString stringWithFormat:@"the next track change keeps the Dual-Deck handover alive (aborts=%ld last=%@)",
               (long)(g_dualAbortCalls - abortsBefore), SGAutoMixLastTransition()]);

        // 9. Smart Shuffle runs once per context for non-interactive triggers, including failures.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixSmartShuffle];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        static NSString *const playlist2 = @"spotify:playlist:test2";
        g_state = state(@"spotify:track:s1", @"spotify:track:s2", playlist, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        SGAutoMixPlayerStateChanged(state(@"spotify:track:s1", @"spotify:track:s2", playlist, 200, 1, 2));
        check(g_shuffleFetchCalls == 1 && g_shuffleComputeCalls == 1,
              @"an already-ordered playlist is evaluated once in its context");
        g_state = state(@"spotify:track:s1", @"spotify:track:s2", playlist2, 200, 1, 3);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_shuffleFetchCalls == 2 && g_shuffleComputeCalls == 2,
              @"a new context triggers one Smart Shuffle pass");
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixSmartShuffle];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_shuffleStatus = SGAutoMixPreflightLowMixability;
        static NSString *const playlist3 = @"spotify:playlist:test3";
        g_state = state(@"spotify:track:t1", @"spotify:track:t2", playlist3, 200, 0, 1);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:t1", @"spotify:track:t2", playlist3, 200, 1, 2);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_shuffleFetchCalls == 1 && g_shuffleComputeCalls == 1,
              @"a low-mixability context is not re-evaluated on every player state change");
        // 10. Where settings (Chroma): contexts gate AutoMix, and queued/autoplay request flags follow theirs.
        resetScenario();
        check(SGAutoMixContextAllowed(@"spotify:playlist:p") && SGAutoMixContextAllowed(@"spotify:album:a") &&
              SGAutoMixContextAllowed(@"spotify:collection:tracks") && SGAutoMixContextAllowed(@"spotify:station:s") &&
              SGAutoMixContextAllowed(@"spotify:artist:r") && SGAutoMixContextAllowed(@"spotify:user:u:playlist:p") &&
              SGAutoMixContextAllowed(@"spotify:user:u:collection"),
              @"Where switches default to every music context");
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixPlaylists];
        check(!SGAutoMixContextAllowed(@"spotify:playlist:p") &&
              !SGAutoMixContextAllowed(@"spotify:user:u:playlist:p") &&
              SGAutoMixContextAllowed(@"spotify:album:a"),
              @"turning Playlists off leaves albums on");
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixAlbums];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixLikedSongs];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixRadio];
        check(!SGAutoMixContextAllowed(@"spotify:album:a") &&
              !SGAutoMixContextAllowed(@"spotify:collection:tracks") &&
              !SGAutoMixContextAllowed(@"spotify:artist:r") &&
              !SGAutoMixContextAllowed(@"spotify:station:s"),
              @"each Where switch gates its own contexts");
        for (NSString *key in @[SGKeyAutoMixPlaylists, SGKeyAutoMixAlbums, SGKeyAutoMixLikedSongs, SGKeyAutoMixRadio])
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        NSDictionary *contextMeta = SGAutoMixContextMetadata(@"spotify:playlist:p", nil);
        check([contextMeta[@"automix.queue"] isEqual:@"true"] &&
              [contextMeta[@"automix.autoplay"] isEqual:@"true"],
              @"queued and autoplay request flags default on");
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixQueue];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixAutoplay];
        contextMeta = SGAutoMixContextMetadata(@"spotify:playlist:p", nil);
        check([contextMeta[@"automix.queue"] isEqual:@"false"] &&
              [contextMeta[@"automix.autoplay"] isEqual:@"false"],
              @"queue and autoplay switches turn the request flags off");
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixLikedSongs];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:w1", @"spotify:track:w2", @"spotify:collection:tracks", 200, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check([SGAutoMixStatus() containsString:@"outside selected music contexts"],
              [NSString stringWithFormat:@"AutoMix does not write Spotify preferences in a context switched off (status=%@)",
               SGAutoMixStatus()]);

        // 11. Apple Music Beat-matched core hook integration, priority over Dual-Deck, shrunk duration window, and fallback.
        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixDualDeck];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        NSDictionary *appleTransition = @{
            @"summary": @{ @"outgoingSongTimeRange": @[@187.113, @192.040], @"incomingSongTimeRange": @[@4.555, @9.970] },
            @"schedule": @{ @"continuous": @{ @"_0": @{
                @"outgoingSongSchedule": @{
                    @"startPlaybackSongTime": @187.113,
                    @"playbackTransitionTimeRange": @[@0, @4.927],
                    @"automations": @[
                        @{ @"parameter": @{ @"styleParameterID": @"ts_rate" }, @"points": @[@{ @"songTime": @187.113, @"value": @1.0 }] },
                        @{ @"parameter": @{ @"styleParameterID": @"out_gain" }, @"points": @[@{ @"songTime": @187.113, @"value": @1.0 }, @{ @"songTime": @192.040, @"value": @0.0 }] },
                    ],
                },
                @"incomingSongSchedule": @{
                    @"startPlaybackSongTime": @4.555,
                    @"playbackTransitionTimeRange": @[@0, @4.927],
                    @"automations": @[
                        @{ @"parameter": @{ @"styleParameterID": @"ts_rate" }, @"points": @[@{ @"songTime": @4.555, @"value": @1.0989 }] },
                        @{ @"parameter": @{ @"styleParameterID": @"out_gain" }, @"points": @[@{ @"songTime": @4.555, @"value": @0.0 }, @{ @"songTime": @9.970, @"value": @1.0 }] },
                    ],
                },
            } } },
        };
        SGAppleAutoMixPlanData *applePlan = SGAppleAutoMixPlanFromTransition(appleTransition, 66.0, 133.0, 198840.0, 208800.0);
        g_applePlans[@"spotify:track:am1|spotify:track:am2"] = applePlan;
        [g_appleInjectedPairs addObject:@"spotify:track:am1|spotify:track:am2"];
        g_losslessFiles[@"spotify:track:am2"] = @"/tmp/automix-b.flac";
        // Simulate Spotify shrinking state.duration down to outStart (187.1 s) after AutomixAuto injects the plan,
        // while track.metadata[@"duration"] retains the full 198840 ms length.
        g_state = state(@"spotify:track:am1", @"spotify:track:am2", playlist, 187.1, 10, 1);
        g_state.track.metadata = @{ @"title": @"Stop The Wedding!", @"duration": @"198840" };
        SGAutoMixPlayerStateChanged(g_state);
        check(g_appleCoreActive == YES && g_prefs.automix == YES && g_prefs.crossfade == NO &&
              g_dualArmCalls == 0 && [SGAutoMixStatus() hasPrefix:@"Tier 1 · Apple beat-matched"],
              [NSString stringWithFormat:@"Apple beat-matched plan activates core AutomixAuto and takes priority over Dual-Deck (core=%d prefs=%d/%d dual=%ld status=%@)",
               g_appleCoreActive, g_prefs.automix, g_prefs.crossfade, (long)g_dualArmCalls, SGAutoMixStatus()]);
        double amStart = 0, amEnd = 0;
        NSString *amNext = nil;
        BOOL amHasWindow = SGAutoMixMixWindow(&amStart, &amEnd, &amNext);
        check(amHasWindow && fabs(amStart - 187.113) < 0.005 && fabs(amEnd - 192.040) < 0.005 &&
              [amNext isEqualToString:@"Next"],
              [NSString stringWithFormat:@"SGAutoMixMixWindow uses full metadata duration when Spotify shrinks state.duration to outStart (has=%d %.3f..%.3f)",
               amHasWindow, amStart, amEnd]);
        SGAutoMixSetStyle(SGAutoMixCrossfade);
        check(g_appleCoreActive == NO && g_prefs.automix == NO && g_prefs.crossfade == YES,
              @"switching to Crossfade deactivates Apple core AutomixAuto hooks");
        SGAutoMixSetStyle(SGAutoMixBeatMatched);
        // Unplanned pair falls back cleanly to Crossfade even when core hooks are armed.
        g_state = state(@"spotify:track:am3", @"spotify:track:am4", playlist, 200, 10, 2);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_appleCoreActive == YES && g_prefs.automix == NO && g_prefs.crossfade == YES &&
              [SGAutoMixStatus() hasPrefix:@"Tier 3A"],
              @"unplanned pair degrades cleanly to Tier 3A crossfade fallback");
        // Missing core hooks (unsupported Spotify build) degrades cleanly without activating core hooks.
        g_appleCoreHooksInstalled = NO;
        g_state = state(@"spotify:track:am1", @"spotify:track:am2", playlist, 198.84, 10, 3);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_appleCoreActive == NO && g_dualArmCalls == 1 && g_dualActive,
              @"when Spotify core hooks are not installed, runtime degrades to Dual-Deck/Crossfade without stalling");

        // 11b. Same current/next URI never reaches the Apple planner (repeat-one / same-track queue edge).
        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:same", @"spotify:track:same", playlist, 230, 10, 1);
        SGAutoMixPlayerStateChanged(g_state);
        check(g_applePlanPairCalls == 0,
              @"same current/next URI skips the Apple planner instead of planning a transition to itself");

        SPTPlayerTrack *repeatCopy = (SPTPlayerTrack *)g_state.future.firstObject;
        repeatCopy.UID = @"spotify:track:same#other";
        g_applePlanPairCalls = 0;
        SGAutoMixPlayerStateChanged(g_state);
        check(g_applePlanPairCalls == 1,
              @"the same URI with a different queue UID is planned as its own transition");

        // 12. Smart Shuffle album order preservation + immediate Apple re-plan after reorder + curveEffects toggle.
        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixSmartShuffle];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        SPTPlayerState *albumSeq = state(@"spotify:track:alb1", @"spotify:track:alb2", @"spotify:album:seq1", 200, 10, 1);
        albumSeq.options.shufflingContext = NO;
        g_state = albumSeq;
        SGAutoMixPlayerStateChanged(g_state);
        check(g_shuffleFetchCalls == 0,
              @"unshuffled album playback keeps sequential album order instead of auto-shuffling");
        SPTPlayerState *albumShuf = state(@"spotify:track:alb1", @"spotify:track:alb2", @"spotify:album:seq1", 200, 10, 2);
        albumShuf.options.shufflingContext = YES;
        g_state = albumShuf;
        SGAutoMixPlayerStateChanged(g_state);
        check(g_shuffleFetchCalls == 1,
              @"shuffled album playback triggers Smart Queue Shuffle");

        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixSmartShuffle];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        SPTPlayerTrack *reordFirst = track(@"spotify:track:bestMatch", @"Best Match");
        SPTPlayerTrack *reordSecond = track(@"spotify:track:origNext", @"Orig Next");
        g_shuffleHasSignals = YES;
        g_shuffleOrderChanged = YES;
        g_applyQueueSucceeds = YES;
        g_shuffleReorderedTracks = @[reordFirst, reordSecond];
        g_state = state(@"spotify:track:cur1", @"spotify:track:origNext", @"spotify:playlist:reorderTest", 200, 10, 1);
        g_state.future = @[reordSecond, reordFirst];
        SGAutoMixPlayerStateChanged(g_state);
        check(g_shuffleApplyCalls == 1 && g_shuffleFetchCalls == 2 &&
              [SGURIString([g_lastAppliedTracks.firstObject valueForKey:@"URI"]) isEqualToString:@"spotify:track:bestMatch"],
              [NSString stringWithFormat:@"Smart Queue Shuffle rereads the live queue and writes the new order (fetch=%ld apply=%ld)",
               (long)g_shuffleFetchCalls, (long)g_shuffleApplyCalls]);
        check([g_appleLastPlanToURI isEqualToString:@"spotify:track:bestMatch"],
              [NSString stringWithFormat:@"successful Smart Queue Shuffle immediately triggers Apple plan for newly ordered next track (got=%@)",
               g_appleLastPlanToURI]);

        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixSmartShuffle];
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_shuffleHasSignals = YES;
        g_shuffleOrderChanged = YES;
        g_applyQueueSucceeds = NO;
        g_applyQueueReason = @"Request failed with error Conflict";
        g_shuffleReorderedTracks = @[reordFirst, reordSecond];
        g_state = state(@"spotify:track:cur2", @"spotify:track:origNext", @"spotify:playlist:conflictTest", 200, 10, 1);
        g_state.future = @[reordSecond, reordFirst];
        SGAutoMixPlayerStateChanged(g_state);
        NSInteger fetchesAfterConflict = g_shuffleFetchCalls;
        g_state = state(@"spotify:track:cur2", @"spotify:track:origNext", @"spotify:playlist:conflictTest", 200, 11, 2);
        g_state.future = @[reordSecond, reordFirst];
        SGAutoMixPlayerStateChanged(g_state);
        check(fetchesAfterConflict == 2 && g_shuffleFetchCalls > fetchesAfterConflict,
              [NSString stringWithFormat:@"a Conflict write leaves the playlist eligible for another Smart Queue Shuffle (first=%ld later=%ld)",
               (long)fetchesAfterConflict, (long)g_shuffleFetchCalls]);

        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixCurveEffects];
        SGAutoMixSettingsChanged();
        check(g_appleCoreCurveEffects == NO, @"disabling Apple curve effects propagates to core AutomixAuto hook");
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMixCurveEffects];
        SGAutoMixSettingsChanged();
        check(g_appleCoreCurveEffects == YES, @"enabling Apple curve effects propagates to core AutomixAuto hook");

        // Repeat-one must not arm Dual-Deck, echo, or a crossfade into the same song.
        resetScenario();
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:rep", @"spotify:track:rep", playlist, 200, 10, 1);
        g_state.options.repeatingTrack = YES;
        NSInteger armsBeforeRepeat = g_dualArmCalls;
        SGAutoMixPlayerStateChanged(g_state);
        check(g_dualArmCalls == armsBeforeRepeat && !g_dualActive && g_prefs.automix == NO &&
              [SGAutoMixStatus() containsString:@"repeat one"],
              [NSString stringWithFormat:@"repeat-one leaves Spotify's own settings and does not arm Dual-Deck (arms=%ld status=%@)",
               (long)g_dualArmCalls, SGAutoMixStatus()]);

        // A skip well before the mix window must not leave the saved transition on the song that lands.
        resetScenario();
        g_applePlannerAvailable = YES;
        g_appleCoreHooksInstalled = YES;
        [NSUserDefaults.standardUserDefaults setBool:YES forKey:SGKeyAutoMix];
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMixDualDeck];
        SGAutoMixApply(YES);
        g_state = state(@"spotify:track:skipA", @"spotify:track:skipB", playlist, 200, 20, 1);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:skipB", @"spotify:track:skipC", playlist, 180, 4.5, 2);
        SGAutoMixPlayerStateChanged(g_state);
        check(SGAppleAutoMixCoreSkipHeld(), @"an early skip holds the saved transition off the song that lands");
        g_state = state(@"spotify:track:skipB", @"spotify:track:skipC", playlist, 180, 190, 3);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:skipC", @"spotify:track:skipD", playlist, 180, 0, 4);
        SGAutoMixPlayerStateChanged(g_state);
        check(!SGAppleAutoMixCoreSkipHeld(), @"a handoff at the end of the song keeps the mix");

        // Natural playthrough from position 0 without intermediate state changes must not false-trigger earlySkip.
        g_state = state(@"spotify:track:natA", @"spotify:track:natB", playlist, 180, 0, 10);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:natB", @"spotify:track:natC", playlist, 180, 4.5, 185);
        SGAutoMixPlayerStateChanged(g_state);
        check(!SGAppleAutoMixCoreSkipHeld(), @"natural playthrough to the end of a track keeps the incoming mix");

        // Seeking near the end via playerStateDidReport followed by natural handoff must not trigger earlySkip.
        g_state = state(@"spotify:track:repA", @"spotify:track:repB", playlist, 180, 0, 190);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:repA", @"spotify:track:repB", playlist, 180, 170, 195);
        SGAutoMixPlayerReported(g_state);
        g_state = state(@"spotify:track:repB", @"spotify:track:repC", playlist, 180, 4.5, 205);
        SGAutoMixPlayerStateChanged(g_state);
        check(!SGAppleAutoMixCoreSkipHeld(), @"handoff after a reported seek near the end keeps the incoming mix");

        // Waiting while paused well before the mix window and then skipping still triggers earlySkip.
        g_state = state(@"spotify:track:pauseA", @"spotify:track:pauseB", playlist, 180, 20, 210);
        g_state.isPaused = YES;
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:pauseB", @"spotify:track:pauseC", playlist, 180, 4.5, 380);
        SGAutoMixPlayerStateChanged(g_state);
        check(SGAppleAutoMixCoreSkipHeld(), @"skipping after a long pause well before the mix window holds the transition");

        // Remote Connect playback (playing on another device): AutoMix must disarm without touching
        // Spotify preferences, holding skip, seeking, or shuffling the remote queue.
        g_localPlayback = NO;
        SGAutoMixPlaybackLocationChanged();
        NSInteger queueFetchesBefore = g_shuffleFetchCalls;
        g_state = state(@"spotify:track:remA", @"spotify:track:remB", playlist, 200, 25, 400);
        SGAutoMixPlayerStateChanged(g_state);
        g_state = state(@"spotify:track:remB", @"spotify:track:remC", playlist, 180, 12.0, 405);
        SGAutoMixPlayerStateChanged(g_state);
        check(!SGAppleAutoMixCoreSkipHeld() && !g_appleCoreActive && g_shuffleFetchCalls == queueFetchesBefore,
              @"remote Connect playback leaves host track, preferences, and queue untouched");
        g_localPlayback = YES;
        SGAutoMixPlaybackLocationChanged();

        // Leave pending timers harmless for the rest of the process.
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:SGKeyAutoMix];
        SGAutoMixSettingsChanged();

        printf("AutoMix runtime checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
