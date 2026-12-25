#import <Foundation/Foundation.h>

// Apple Music TransitionPlanner (SonicKit) planner bridge + Spotify 9.2.6 core AutomixAuto injection.
// The planner runs in SGAppleAutoMixPlanner.swift with the shadow Swift module; the pure
// transition math lives in SGAppleAutoMixMetadata.m so it can be tested on the host.

@interface SGAppleAutoMixCurveSegment : NSObject
@property (nonatomic, readonly) double startPoint;
@property (nonatomic, readonly) double endPoint;
@property (nonatomic, readonly) double startValue;
@property (nonatomic, readonly) double endValue;
- (instancetype)initWithStartPoint:(double)startPoint endPoint:(double)endPoint
                        startValue:(double)startValue endValue:(double)endValue;
@end

@interface SGAppleAutoMixSpeedPoint : NSObject
@property (nonatomic, readonly) int64_t fromPositionMs;
@property (nonatomic, readonly) double speed;
- (instancetype)initWithFromPositionMs:(int64_t)fromPositionMs speed:(double)speed;
@end

@interface SGAppleAutoMixPlanData : NSObject
@property (nonatomic, readonly) int64_t outStartMs;
@property (nonatomic, readonly) int64_t outDurationMs;
@property (nonatomic, readonly) int64_t inStartMs;
@property (nonatomic, readonly) int64_t inDurationMs;
@property (nonatomic, readonly) int64_t overlapMs;
@property (nonatomic, readonly) double fromBPM;
@property (nonatomic, readonly) double toBPM;
@property (nonatomic, readonly) double speedRatio;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outGainCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inGainCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqLowCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqMidCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqHighCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outFilterCutoffCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outFilterResonanceCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoSendCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoDryWetCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoDelayTimeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoFeedbackCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbSendCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDryWetCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbRoomSizeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDecayTimeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDampingCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbBrightnessCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqLowCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqMidCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqHighCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inFilterCutoffCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inFilterResonanceCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoSendCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoDryWetCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoDelayTimeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoFeedbackCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbSendCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDryWetCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbRoomSizeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDecayTimeCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDampingCurves;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbBrightnessCurves;
@property (nonatomic, readonly) NSUInteger effectCurveSlotCount;
@property (nonatomic, readonly, copy) NSArray<NSString *> *activeEffectLabels;
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixSpeedPoint *> *speedPoints;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *outgoingMetadata;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *incomingMetadata;
@property (nonatomic, readonly, copy) NSArray<NSString *> *automationParameterIDs;
@end

// Converts an Apple Transition JSON object into structured transition timing, gain curves,
// verified DSP effect curves, speed automation, and metadata.
SGAppleAutoMixPlanData *SGAppleAutoMixPlanFromTransition(NSDictionary *transition, double fromBPM, double toBPM,
                                                         double fromDurationMs, double toDurationMs);

// Backwards-compatible wrapper returning @{@"outgoing": NSDictionary, @"incoming": NSDictionary} or nil.
NSDictionary *SGAppleAutoMixMetadataForTransition(NSDictionary *transition, double fromBPM, double toBPM);

// Extracts the main BPM from an Apple Music analysis JSON payload (the musicKit._0 wrapper).
double SGAppleAutoMixBPMFromAnalysis(NSString *analysisJSON);

// Extracts acoustic features (fadeOutBPM, fadeInBPM, key 0..11, mode 0/1, energy, danceability)
// from an Apple Music analysis JSON payload. Returns nil when no valid BPM is present.
NSDictionary<NSString *, NSNumber *> *SGAppleAutoMixFeaturesFromAnalysis(NSString *analysisJSON);

// Builds audio.speed_automation JSON from the incoming fade window and the transition speeds.
NSString *SGAppleAutoMixSpeedAutomationJSON(NSDictionary *incomingMetadata, double speedA, double speedB);

BOOL SGAppleAutoMixPlannerAvailable(void);

// Connects SGAppleAutoMix's analysis cache & catalog lookup to AutoMixMetadataProvider for Smart Queue Shuffle.
void SGAppleAutoMixRegisterMetadataBridge(void);

// Fetches both tracks' ISRCs + Apple analyses, runs Apple's TransitionPlanner, stores the
// resulting plan in the core AutomixAuto cache, and calls back on the main queue.
void SGAppleAutoMixPlanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                            void (^completion)(SGAppleAutoMixPlanData *plan, NSString *reason));

// Pre-warms an upcoming pair (e.g. next0 -> next1) into the core cache; completion is optional.
void SGAppleAutoMixPreplanPair(NSDictionary *fromInfo, NSDictionary *toInfo,
                               void (^completion)(SGAppleAutoMixPlanData *plan));

// Looks up a cached Apple beat-matched plan for (fromURI, toURI). Thread-safe.
SGAppleAutoMixPlanData *SGAppleAutoMixCachedPlan(NSString *fromURI, NSString *toURI);
BOOL SGAppleAutoMixHasCachedPlan(NSString *fromURI, NSString *toURI);
BOOL SGAppleAutoMixHasAnyCachedPlan(void);
void SGAppleAutoMixClearPlans(void);

// Spotify 9.2.6 core AutomixAuto vtable hook engine (SGAppleAutoMixCore.m).
void SGAppleAutoMixInstallCoreHooks(void);
BOOL SGAppleAutoMixCoreHooksInstalled(void);
void SGAppleAutoMixCoreSetActive(BOOL active);
// While a listener's skip is landing, AutomixAuto must not apply the saved transition to the next song.
void SGAppleAutoMixCoreHoldSkip(BOOL hold);
BOOL SGAppleAutoMixCoreSkipHeld(void);
void SGAppleAutoMixCoreSetCurveEffectsEnabled(BOOL enabled);
BOOL SGAppleAutoMixCoreCurveEffectsEnabled(void);
BOOL SGAppleAutoMixCoreHasInjectedPair(NSString *fromURI, NSString *toURI);
NSString *SGAppleAutoMixCoreDiagnosticsSummary(void);
