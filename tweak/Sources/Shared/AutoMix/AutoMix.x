// AutoMix's side of Spotify: its settings, through the preferences object Shared/SpotifyPrefs captures, its product
// state, captured as Spotify makes it, and the probe.
#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Core/SGRuntime.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/SpotifyPrefs/SpotifyPrefs.h"
#import "Shared/WireGuard/SGWGABI.h"
#import "AutoMix.h"
#import "AutoMixEchoOutDSP.h"
#import "AutoMixPlayerBridge.h"
#import "SGAppleAutoMix.h"
#import "SGAutoMixDualDeckController.h"
#import "SGTransitionFactsInternal.h"
#import <objc/runtime.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

@interface SPTCoreProductState : NSObject
- (NSString *)stringForKey:(NSString *)key;
@end

static __weak SPTCoreProductState *sg_productState;
static BOOL sg_transitionAPI;

// Made once per session, as the account is known. Its argument is the core's C++ object, not an Objective-C one.
%hook SPTCoreProductState
- (id)initWithCoreProductState:(void *)state {
    id made = %orig;
    sg_productState = made;
    return made;
}
// Smart blend checks these in the product state. Forcing them at the getter covers an account attribute
// that the Spoof Premium rewrite missed or a product state loaded before AutoMix was switched on.
- (NSString *)stringForKey:(NSString *)key {
    NSString *forced = SGAutoMixProductStateValue(key) ?: SGPremiumProductStateValue(key);
    return forced ?: %orig;
}
// 9.2 reloads cached attributes through these setters/readers; merge the forced values there too.
static NSDictionary *sg_mergedProductState(NSDictionary *values) {
    if (![values isKindOfClass:NSDictionary.class]) return values;
    NSDictionary<NSString *, NSString *> *premium = SGPremiumProductStateValues();
    NSDictionary<NSString *, NSString *> *automix = SGAutoMixProductStateValues();
    if (!premium.count && !automix.count) return values;
    NSMutableDictionary *merged = [values mutableCopy];
    [merged addEntriesFromDictionary:premium];
    [merged addEntriesFromDictionary:automix];
    return merged;
}
- (void)setOriginalValues:(NSDictionary *)values {
    NSDictionary *merged = sg_mergedProductState(values);
    %orig(merged);
}
- (void)setOverrides:(NSDictionary *)values {
    NSDictionary *merged = sg_mergedProductState(values);
    %orig(merged);
}
- (NSDictionary *)originalValues {
    NSDictionary *values = %orig;
    return sg_mergedProductState(values);
}
%end

BOOL SGTransitionSettingsRead(SGTransitionSettings *settings) {
    SPTPreferences *preferences = SGSpotifyPreferences();
    if (!sg_transitionAPI || !preferences) return NO;
    *settings = (SGTransitionSettings){preferences.audioAutomix, preferences.audioCrossfade, preferences.audioCrossfadeTime};
    return YES;
}

BOOL SGTransitionSettingsWrite(SGTransitionSettings settings) {
    SPTPreferences *preferences = SGSpotifyPreferences();
    if (!sg_transitionAPI || !preferences) return NO;
    SGAutoMixBeginInternalPreferencesWrite();
    @try {
        // The time first: under Spoof Premium Crossfade.x turns crossfade on or off with it.
        preferences.audioCrossfadeTime = settings.milliseconds;
        preferences.audioCrossfade = settings.crossfade;
        preferences.audioAutomix = settings.automix;
    } @finally {
        SGAutoMixEndInternalPreferencesWrite();
    }
    return YES;
}

BOOL SGAutoMixOriginalTransitionSettings(SGTransitionSettings *settings) {
    NSArray<NSNumber *> *saved = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved];
    if (saved.count != 3) return NO;
    if (settings) *settings = (SGTransitionSettings){saved[0].boolValue, saved[1].boolValue, saved[2].integerValue};
    return YES;
}

static NSString *describe(SGTransitionSettings s) {
    return [NSString stringWithFormat:@"automix %d, crossfade %d, %ld ms", s.automix, s.crossfade, (long)s.milliseconds];
}

#pragma mark - the switch

// Spotify's own default. A stored time of 0 would blend nothing; Spotify's slider never stores one (at 0 it turns
// crossfade off and keeps the time), but another client or an older version might.
static const NSInteger kDefaultMilliseconds = 5000;

// Both styles keep crossfade on: Beat-matched falls back to the blend length on a song with no computed transition.
// Called only once the settings have been read, so the write cannot fail.
static void applyStyle(SGAutoMixStyle style, NSInteger milliseconds) {
    SGTransitionSettings s = {style == SGAutoMixBeatMatched, YES, milliseconds > 0 ? milliseconds : kDefaultMilliseconds};
    SGTransitionSettingsWrite(s);
    SGLog(@"automix: Spotify set to %@", describe(s));
}

static void startProbe(void);

void SGAutoMixApply(BOOL on) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    SGTransitionSettings now;
    if (!SGTransitionSettingsRead(&now)) {
        SGLog(@"automix: Spotify's settings not read yet, applied once they are");
        return;
    }
    NSArray<NSNumber *> *saved = [defaults arrayForKey:SGKeyAutoMixSaved];
    if (on) {
        if (saved.count != 3) {
            [defaults setObject:@[@(now.automix), @(now.crossfade), @(now.milliseconds)] forKey:SGKeyAutoMixSaved];
            SGLog(@"automix: on, Spotify was %@", describe(now));
        }
        NSInteger milliseconds = now.milliseconds > 0 ? now.milliseconds : kDefaultMilliseconds;
        NSInteger seconds = MAX(1, MIN(12, lround(milliseconds / 1000.0)));
        SGSetInt(SGKeyAutoMixLength, seconds);
        applyStyle(SGInt(SGKeyAutoMixStyle, SGAutoMixBeatMatched), seconds * 1000);
        startProbe();
    } else if (saved.count == 3) {
        SGTransitionSettings before = {saved[0].boolValue, saved[1].boolValue, saved[2].integerValue};
        SGTransitionSettingsWrite(before);
        [defaults removeObjectForKey:SGKeyAutoMixSaved];
        SGLog(@"automix: off, Spotify back to %@", describe(before));
    }
    SGAutoMixSettingsChanged();
}

// The saved array is there exactly while the switch has taken effect, so a mismatch is a switch flipped before
// Spotify's settings were read. Reapplying an applied switch would undo a change made since in Settings > Playback.
void SGAutoMixReconcile(void) {
    BOOL on = SGFlag(SGKeyAutoMix, NO);
    if (on != ([NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved].count == 3)) SGAutoMixApply(on);
    SGAutoMixRefreshTransition();
}

SGAutoMixStyle SGAutoMixCurrentStyle(void) {
    if (SGFlag(SGKeyAutoMix, NO)) return SGInt(SGKeyAutoMixStyle, SGAutoMixBeatMatched);
    return SGInt(SGKeyAutoMixStyle, SGAutoMixBeatMatched);
}

void SGAutoMixSetStyle(SGAutoMixStyle style) {
    SGSetInt(SGKeyAutoMixStyle, style);
    if (SGFlag(SGKeyAutoMix, NO)) applyStyle(style, SGAutoMixBlendSeconds() * 1000);
    SGAutoMixSettingsChanged();
}

void SGAutoMixSetSeconds(NSInteger seconds) {
    seconds = MAX(1, MIN(12, seconds));
    SGSetInt(SGKeyAutoMixLength, seconds);
    SGTransitionSettings s;
    if (!SGTransitionSettingsRead(&s)) {
        SGLog(@"automix: Spotify's settings not read yet, %ld s not written", (long)seconds);
        SGAutoMixSettingsChanged();
        return;
    }
    s.milliseconds = seconds * 1000;
    if (SGFlag(SGKeyAutoMix, NO)) s.crossfade = YES;
    SGTransitionSettingsWrite(s);
    SGAutoMixSettingsChanged();
}

static NSString *productString(NSString *key, BOOL *compatible) {
    SPTCoreProductState *state = sg_productState;
    // An absent state (not loaded yet) or an absent key was always allowed. A changed API is not.
    BOOL valid = !state || SGWGMethodMatches(class_getInstanceMethod(object_getClass(state), @selector(stringForKey:)), "@", @[@"@"]);
    id value = valid ? [state stringForKey:key] : nil;
    valid = valid && (!value || [value isKindOfClass:NSString.class]);
    if (compatible) *compatible = valid;
    if (!valid) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"automix: product state string API unavailable"); });
    }
    return valid ? value : nil;
}

BOOL SGAutoMixAccountAllows(void) {
    if (SGHidden(SGKeyFakePremium)) return YES;
    BOOL compatible;
    NSString *type = productString(@"type", &compatible);
    return compatible && (!type || [type isEqualToString:@"premium"]);
}

NSString *SGAutoMixSummary(void) {
    return SGFlag(SGKeyAutoMix, NO) ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
}

#pragma mark - the probe

static NSString *automixKeys(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return @"no track";
    NSDictionary *metadata = ((SPTPlayerTrack *)track).metadata;
    if (![metadata isKindOfClass:NSDictionary.class]) return @"no metadata";
    NSMutableArray<NSString *> *found = [NSMutableArray array];
    for (NSString *key in [metadata.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![key isKindOfClass:NSString.class] || !([key hasPrefix:@"automix."] || [key hasPrefix:@"md_"])) continue;
        NSString *value = [metadata[key] description];
        if (value.length > 160) value = [[value substringToIndex:160] stringByAppendingString:@"…"];
        [found addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    }
    return [NSString stringWithFormat:@"%lu keys, {%@}", (unsigned long)metadata.count, [found componentsJoinedByString:@", "]];
}

static NSString *trackLine(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return @"none";
    SPTPlayerTrack *t = track;
    NSDictionary *metadata = t.metadata;
    return [NSString stringWithFormat:@"%@ \"%@\" album \"%@\" provider %@, %@", SGURIString(t.URI), t.trackTitle ?: metadata[@"title"],
            metadata[@"album_title"], t.provider, automixKeys(t)];
}

// How much of the outgoing track had played at the change says how much was left: a core crossfade swaps
// the now-playing track about half a second before the end, a track left to finish on its own swaps at
// 0.00 s. Counted from reports and seeks, since the old track's own report can already sit at its end
// when the next one takes over.
@interface SGAutoMixProbe : NSObject <SGPlayerStateObserver>
@end

@implementation SGAutoMixProbe {
    NSString *_uri;
    NSUInteger _metadataCount;
    SPTPlayerState *_last;
    double _played;
}

static NSUInteger metadataCount(id track) {
    if (![track isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) return 0;
    NSDictionary *metadata = ((SPTPlayerTrack *)track).metadata;
    return [metadata isKindOfClass:NSDictionary.class] ? metadata.count : 0;
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (!SGFlag(SGKeyAutoMix, NO)) return;
    NSString *uri = SGURIString(state.track.URI);
    id next = state.future.firstObject;
    // Counted rather than formatted, since this runs on every report; a new count is metadata that came after its track.
    NSUInteger count = metadataCount(state.track) + metadataCount(next);
    if (uri && ![uri isEqualToString:_uri]) {
        SGTransitionSettings s;
        NSString *settings = SGTransitionSettingsRead(&s) ? describe(s) : @"not read yet";
        double left = _last ? MAX(0, _last.duration - _played) : 0;
        SGLog(@"automix probe: change, %.2f s of the last track left; context %@; now %@; next %@; Spotify %@", left,
              SGURIString(state.contextURI), trackLine(state.track), trackLine(next), settings);
        _played = 0;
    } else if (uri) {
        if (_last) {
            double elapsed = [state.timestamp timeIntervalSinceDate:_last.timestamp];
            if (elapsed > 0) _played += elapsed * (_last.isPaused ? 0 : _last.playbackSpeed);
            double position = state.positionAsOfTimestamp;
            // A report holding the old track at its end when the next one takes over is the overlap,
            // not a seek, so only a position short of the end can rebase the count.
            if (position >= 0 && state.duration > 0 && position < state.duration - 0.05 && fabs(position - _played) > 1.5)
                _played = position;
        }
        if (count != _metadataCount)
            SGLog(@"automix probe: update; now %@; next %@", trackLine(state.track), trackLine(next));
    }
    _uri = uri;
    _metadataCount = count;
    _last = state;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
}

@end

static void startProbe(void) {
    static SGAutoMixProbe *probe;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        probe = [SGAutoMixProbe new];
        SGAddPlayerStateObserver(probe);
    });
}

#pragma mark - driver

NSNotificationName const SGTransitionSettingsDidChangeNotification = @"SGTransitionSettingsDidChangeNotification";

// Read after the setter batch: the facts, then whoever shows the settings.
static void settingsChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        SGAutoMixRefreshTransition();
        [NSNotificationCenter.defaultCenter postNotificationName:SGTransitionSettingsDidChangeNotification object:nil];
    });
}

// Observe Spotify's own Playback page as well as the mod's writes.
%group SGTransitionPreferenceHooks
%hook _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (id)initWithScheduler:(id)scheduler {
    id preferences = %orig;
    SGAutoMixPreferencesAvailable(preferences);
    return preferences;
}
- (BOOL)audioAutomix {
    SGAutoMixPreferencesAvailable(self);
    return %orig;
}
- (BOOL)audioCrossfade {
    SGAutoMixPreferencesAvailable(self);
    return %orig;
}
- (NSInteger)audioCrossfadeTime {
    SGAutoMixPreferencesAvailable(self);
    return %orig;
}
- (void)setAudioAutomix:(BOOL)on {
    SGAutoMixPreferenceChanged(self, @"automix", @(on));
    %orig;
    SGAutoMixPreferencesAvailable(self);
    settingsChanged();
}
- (void)setAudioCrossfade:(BOOL)on {
    SGAutoMixPreferenceChanged(self, @"crossfade", @(on));
    %orig;
    SGAutoMixPreferencesAvailable(self);
    settingsChanged();
}
- (void)setAudioCrossfadeTime:(NSInteger)milliseconds {
    SGAutoMixPreferenceChanged(self, @"time", @(milliseconds));
    %orig;
    SGAutoMixPreferencesAvailable(self);
    settingsChanged();
}
%end
%end

#pragma mark - Tier-1 & Tier-2 Runtime ABI Guards & Hooks

static BOOL sg_methodMatches(Method method, const char *retPrefix, NSArray<NSString *> *argPrefixes) {
    if (!method) return NO;
    char *retType = method_copyReturnType(method);
    BOOL retOK = retType && strncmp(retType, retPrefix, strlen(retPrefix)) == 0;
    free(retType);
    if (!retOK) return NO;
    unsigned int totalArgs = method_getNumberOfArguments(method);
    if (totalArgs != 2 + argPrefixes.count) return NO;
    for (NSUInteger i = 0; i < argPrefixes.count; i++) {
        char *argType = method_copyArgumentType(method, (unsigned int)(i + 2));
        const char *expected = argPrefixes[i].UTF8String;
        BOOL argOK = argType && strncmp(argType, expected, strlen(expected)) == 0;
        free(argType);
        if (!argOK) return NO;
    }
    return YES;
}

static BOOL sg_tier1Supported = NO;

BOOL SGAutoMixTier1Supported(void) {
    return sg_tier1Supported;
}

static BOOL sg_espMethodMatches(Class cls, SEL sel) {
    Method m = class_getInstanceMethod(cls, sel);
    return sg_methodMatches(m, "@", @[@"@", @"@"]) || sg_methodMatches(m, "v", @[@"@", @"@"]);
}

static BOOL sg_tier1ESPSupported(void) {
    Class espClient = NSClassFromString(@"ESPContextPlayerClientImpl");
    if (!espClient) return NO;
    return sg_espMethodMatches(espClient, @selector(play:onResponse:))
        && sg_espMethodMatches(espClient, @selector(preparePlay:onResponse:))
        && sg_espMethodMatches(espClient, @selector(updateContext:onResponse:));
}

static BOOL sg_tier1RemoteConfigTwoSupported(void) {
    Class remoteCfg = NSClassFromString(@"SPTRemoteConfigCoreImpl");
    if (!remoteCfg) return NO;
    Method m = class_getInstanceMethod(remoteCfg, @selector(setConfigurationProto:bootstrap:));
    return sg_methodMatches(m, "B", @[@"@", @"B"])
        || sg_methodMatches(m, "c", @[@"@", @"c"])
        || sg_methodMatches(m, "B", @[@"@", @"c"])
        || sg_methodMatches(m, "c", @[@"@", @"B"]);
}

static BOOL sg_tier1RemoteConfigOneSupported(void) {
    Class remoteCfg = NSClassFromString(@"SPTRemoteConfigCoreImpl");
    if (!remoteCfg) return NO;
    Method m = class_getInstanceMethod(remoteCfg, @selector(setConfigurationProto:));
    return sg_methodMatches(m, "B", @[@"@"]) || sg_methodMatches(m, "c", @[@"@"]);
}

BOOL SGAutoMixRuntimeABISupported(void) {
    return sg_transitionAPI && NSClassFromString(@"SPTEsperantoPlayer") != nil;
}

@interface SGAutoMixWatch : NSObject <SGPlayerStateObserver>
@end
@implementation SGAutoMixWatch
- (void)playerStateDidChange:(SPTPlayerState *)state {
    SGAutoMixPlayerStateChanged(state);
}
- (void)playerStateDidReport:(SPTPlayerState *)state {
    SGAutoMixPlayerReported(state);
}
- (void)playerUpNextDidChange:(SPTPlayerState *)state {
    SGAutoMixPlayerStateChanged(state);
}
@end

%group SGAutoMixPlayer
%hook SPTEsperantoPlayer
- (id)state {
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
    return %orig;
}
- (void)addPlayerObserver:(id)observer {
    %orig;
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
}
- (id)playContext:(id)context options:(id)options {
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
    return %orig(SGAutoMixCopyContext(context), options);
}
- (id)playContext:(id)context options:(id)options viewURI:(id)uri {
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
    return %orig(SGAutoMixCopyContext(context), options, uri);
}
- (id)playContext:(id)context options:(id)options loggingParams:(id)logging origin:(id)origin {
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
    return %orig(SGAutoMixCopyContext(context), options, logging, origin);
}
- (id)executePlayCommand:(id)context options:(id)options loggingParams:(id)logging origin:(id)origin {
    SGAutoMixPlayerAvailable(self);
    SGAutoMixPlayerBridgeRegisterPlayer(self);
    return %orig(SGAutoMixCopyContext(context), options, logging, origin);
}
- (id)preparePlaybackOfContext:(id)context options:(id)options viewURI:(id)uri playOrigin:(id)origin {
    return %orig(SGAutoMixCopyContext(context), options, uri, origin);
}
- (id)preparePlaybackOfContext:(id)context options:(id)options viewURI:(id)uri {
    return %orig(SGAutoMixCopyContext(context), options, uri);
}
- (id)updateWithContext:(id)context {
    return %orig(SGAutoMixCopyContext(context));
}
%end
%end

%group SGAutoMixTier1ESP
%hook ESPContextPlayerClientImpl
- (id)play:(id)request onResponse:(id)response {
    if (!request || (![request respondsToSelector:@selector(preparePlayRequest)] && ![request respondsToSelector:@selector(context)])) {
        return %orig;
    }
    @try {
        return %orig(SGAutoMixCopyRequest(request, YES), response);
    } @catch (NSException *exception) {
        SGLog(@"automix: ESP play guard fallback (%@)", exception.reason);
        return %orig;
    }
}
- (id)preparePlay:(id)request onResponse:(id)response {
    if (!request || ![request respondsToSelector:@selector(context)]) {
        return %orig;
    }
    @try {
        return %orig(SGAutoMixCopyRequest(request, NO), response);
    } @catch (NSException *exception) {
        SGLog(@"automix: ESP preparePlay guard fallback (%@)", exception.reason);
        return %orig;
    }
}
- (id)updateContext:(id)request onResponse:(id)response {
    if (!request || ![request respondsToSelector:@selector(context)]) {
        return %orig;
    }
    @try {
        return %orig(SGAutoMixCopyRequest(request, NO), response);
    } @catch (NSException *exception) {
        SGLog(@"automix: ESP updateContext guard fallback (%@)", exception.reason);
        return %orig;
    }
}
%end
%end

%group SGAutoMixTier1RemoteConfig
%hook SPTRemoteConfigCoreImpl
- (BOOL)setConfigurationProto:(id)configuration bootstrap:(BOOL)bootstrap {
    if (![configuration isKindOfClass:NSData.class]) return %orig;
    @try {
        return %orig(SGAutoMixConfiguration(configuration), bootstrap);
    } @catch (NSException *exception) {
        SGLog(@"automix: remoteConfig guard fallback (%@)", exception.reason);
        return %orig;
    }
}
%end
%end

%group SGAutoMixTier1RemoteConfigOne
%hook SPTRemoteConfigCoreImpl
- (BOOL)setConfigurationProto:(id)configuration {
    if (![configuration isKindOfClass:NSData.class]) return %orig;
    @try {
        return %orig(SGAutoMixConfiguration(configuration));
    } @catch (NSException *exception) {
        SGLog(@"automix: remoteConfig guard fallback (%@)", exception.reason);
        return %orig;
    }
}
%end
%end

// objectForKeyedSubscript: and values are older/other readers of the product state; only hooked when the class
// has both, as on the 9.2 builds the product-state override was written for.
%group SGAutoMixProductStateExtras
%hook SPTCoreProductState
- (id)objectForKeyedSubscript:(id)key {
    NSString *name = [key isKindOfClass:NSString.class] ? key : nil;
    NSString *forced = SGAutoMixProductStateValue(name) ?: SGPremiumProductStateValue(name);
    return forced ?: %orig;
}
- (NSDictionary *)values {
    NSDictionary *values = %orig;
    NSDictionary<NSString *, NSString *> *automix = SGAutoMixProductStateValues();
    NSDictionary<NSString *, NSString *> *premium = SGPremiumProductStateValues();
    if (!automix.count && !premium.count) return values;
    NSMutableDictionary *merged = values ? [values mutableCopy] : [NSMutableDictionary dictionary];
    [merged addEntriesFromDictionary:premium];
    [merged addEntriesFromDictionary:automix];
    return merged;
}
%end
%end

#if SG_DRIVER
#import "Diagnostics/Diagnostics.h"
// automix: Spotify's three settings and the product state; --automix, --crossfade and --ms write Spotify's.
NSDictionary *SGAutoMixProbeCommand(NSDictionary *p, NSString **error) {
    __block NSDictionary *result;
    dispatch_sync(dispatch_get_main_queue(), ^{
        SGTransitionSettings s;
        if (!SGTransitionSettingsRead(&s)) return;
        if (p[@"automix"]) s.automix = [p[@"automix"] boolValue];
        if (p[@"crossfade"]) s.crossfade = [p[@"crossfade"] boolValue];
        if (p[@"ms"]) s.milliseconds = [p[@"ms"] integerValue];
        if (p[@"automix"] || p[@"crossfade"] || p[@"ms"]) SGTransitionSettingsWrite(s);
        if (p[@"curveEffects"]) {
            SGSetEnabled(SGKeyAutoMixCurveEffects, [p[@"curveEffects"] boolValue]);
            SGAutoMixSettingsChanged();
        }
        if (p[@"smartShuffle"]) {
            SGSetEnabled(SGKeyAutoMixSmartShuffle, [p[@"smartShuffle"] boolValue]);
            SGAutoMixSettingsChanged();
        }
        if ([p[@"shuffle"] boolValue]) {
            SGAutoMixTriggerSmartShuffle(YES);
        }
        SGTransitionSettingsRead(&s);
        SPTPlayerState *st = SGPlayerState();
        id next = st.future.firstObject;
        NSString *nowURI = SGURIString(st.track.URI);
        NSString *nextURI = [next isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? SGURIString(((SPTPlayerTrack *)next).URI) : nil;
        SGAppleAutoMixPlanData *applePlan = (nowURI.length && nextURI.length) ? SGAppleAutoMixCachedPlan(nowURI, nextURI) : nil;
        SGTransitionFacts *facts = SGAutoMixCurrentTransition();
        NSMutableArray *upcoming = [NSMutableArray array];
        if ([st.future isKindOfClass:NSArray.class]) {
            NSUInteger limit = MIN((NSUInteger)8, st.future.count);
            for (NSUInteger i = 0; i < limit; i++) {
                id item = st.future[i];
                if (![item isKindOfClass:NSClassFromString(@"SPTPlayerTrack")]) continue;
                SPTPlayerTrack *tr = item;
                [upcoming addObject:@{
                    @"uri": SGURIString(tr.URI) ?: @"",
                    @"title": tr.trackTitle ?: tr.metadata[@"title"] ?: @"",
                    @"artist": tr.metadata[@"artist_name"] ?: @"",
                }];
            }
        }
        result = @{
            @"localPlayback" : @(SGPlayerPlaybackIsLocal()),
            @"status" : SGAutoMixStatus() ?: @"",
            @"coreDiag" : SGAppleAutoMixCoreDiagnosticsSummary() ?: @"",
            @"curveEffects" : @(SGAutoMixCurveEffectsEnabled()),
            @"smartShuffle" : @(SGAutoMixSmartShuffleEnabled()),
            @"shuffleStatus" : SGAutoMixShuffleStatus() ?: @"",
            @"futureCount" : @([st.future isKindOfClass:NSArray.class] ? st.future.count : 0),
            @"future" : upcoming,
            @"applePlan" : applePlan ? @{
                @"outStartMs": @(applePlan.outStartMs), @"outDurationMs": @(applePlan.outDurationMs),
                @"inStartMs": @(applePlan.inStartMs), @"inDurationMs": @(applePlan.inDurationMs),
                @"overlapMs": @(applePlan.overlapMs), @"fromBPM": @(applePlan.fromBPM), @"toBPM": @(applePlan.toBPM),
                @"speedRatio": @(applePlan.speedRatio), @"speedPoints": @(applePlan.speedPoints.count),
                @"effectSlots": @(applePlan.effectCurveSlotCount),
                @"activeEffects": applePlan.activeEffectLabels ?: @[],
                @"params": applePlan.automationParameterIDs ?: @[],
            } : (id)NSNull.null,
            @"transition" : facts ? @{
                @"fromURI": facts.fromURI, @"fromUID": facts.fromUID ?: NSNull.null,
                @"toURI": facts.toURI, @"toUID": facts.toUID ?: NSNull.null,
                @"kind": @(facts.kind), @"timesKnown": @(facts.timesKnown),
                @"outStart": @(facts.outStart), @"outEnd": @(facts.outEnd),
                @"inStart": @(facts.inStart), @"inEnd": @(facts.inEnd),
            } : (id)NSNull.null,
            @"automix" : @(s.automix), @"crossfade" : @(s.crossfade), @"ms" : @(s.milliseconds),
            @"type" : productString(@"type", NULL) ?: @"unknown",
            @"catalogue" : productString(@"catalogue", NULL) ?: @"unknown",
            @"switch" : @(SGFlag(SGKeyAutoMix, NO)), @"style" : @(SGAutoMixCurrentStyle()),
            @"saved" : [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyAutoMixSaved] ?: @[],
            @"allows" : @(SGAutoMixAccountAllows()),
            // Every metadata key of the playing track and the next, to look for what a transition carries.
            @"now" : st.track.metadata ?: @{},
            @"next" : ([next isKindOfClass:NSClassFromString(@"SPTPlayerTrack")] ? ((SPTPlayerTrack *)next).metadata : nil) ?: @{},
        };
    });
    if (!result) *error = @"Spotify's settings are not read yet";
    return result;
}
#endif

%ctor {
    %init;
    Class cls = NSClassFromString(@"_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation");
    sg_transitionAPI =
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioAutomix)), @encode(BOOL), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioCrossfade)), @encode(BOOL), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(audioCrossfadeTime)), @encode(NSInteger), @[]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioAutomix:)), "v", @[@(@encode(BOOL))]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioCrossfade:)), "v", @[@(@encode(BOOL))]) &&
        SGWGMethodMatches(class_getInstanceMethod(cls, @selector(setAudioCrossfadeTime:)), "v", @[@(@encode(NSInteger))]);
    if (sg_transitionAPI) {
        %init(SGTransitionPreferenceHooks);
    } else {
        SGLog(@"automix: transition preference API unavailable");
    }
    if (SGAutoMixRuntimeABISupported()) {
        %init(SGAutoMixPlayer);
        BOOL espOK = sg_tier1ESPSupported();
        BOOL rcTwoOK = sg_tier1RemoteConfigTwoSupported();
        BOOL rcOneOK = sg_tier1RemoteConfigOneSupported();
        BOOL rcOK = rcTwoOK || rcOneOK;
        if (espOK) %init(SGAutoMixTier1ESP);
        if (rcTwoOK) %init(SGAutoMixTier1RemoteConfig);
        else if (rcOneOK) %init(SGAutoMixTier1RemoteConfigOne);
        Class productClass = NSClassFromString(@"SPTCoreProductState");
        if (productClass && class_getInstanceMethod(productClass, @selector(objectForKeyedSubscript:)) &&
            class_getInstanceMethod(productClass, @selector(values))) {
            %init(SGAutoMixProductStateExtras);
        }
        sg_tier1Supported = espOK && rcOK;
        if (sg_tier1Supported) {
            SGLog(@"automix: Tier 1 ABI active (esp=%d rc=%d)", espOK, rcOK);
            SGFlagForcer force = ^id(NSString *key) {
                return SGAutoMixForcedFlagValue(key);
            };
            SGRegisterFlagForcer(YES, force, force);
        } else {
            SGLog(@"automix: Tier 1 ABI unavailable (esp=%d rc=%d), degrading gracefully to Tier 2/3", espOK, rcOK);
        }
        SGAppleAutoMixInstallCoreHooks();
        SGAppleAutoMixRegisterMetadataBridge();
        SGAutoMixEchoOutDSPRegister();
        SGAutoMixDualDeckSetupObservers();
        static SGAutoMixWatch *watch;
        watch = [SGAutoMixWatch new];
        SGAddPlayerStateObserver(watch);
    } else {
        SGLog(@"automix: core player/prefs ABI check failed, engine disabled");
    }
    SGRequireClasses(@[@"SPTCoreProductState", @"SPTEsperantoPlayer", @"SPTPlayerContext"]);
    if (SGFlag(SGKeyAutoMix, NO)) startProbe();
    dispatch_async(dispatch_get_main_queue(), ^{ SGAutoMixStartTransitionObserver(); });
}
