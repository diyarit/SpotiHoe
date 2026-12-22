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
@property (nonatomic, readonly, copy) NSArray<SGAppleAutoMixSpeedPoint *> *speedPoints;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *outgoingMetadata;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *incomingMetadata;
@property (nonatomic, readonly, copy) NSArray<NSString *> *automationParameterIDs;
@end

// Converts an Apple Transition JSON object into structured transition timing, gain curves,
// speed automation, and metadata. Optional Spotify durations clamp/validate against EOF mismatches.
SGAppleAutoMixPlanData *SGAppleAutoMixPlanFromTransition(NSDictionary *transition, double fromBPM, double toBPM,
                                                         double fromDurationMs, double toDurationMs);

// Backwards-compatible wrapper returning @{@"outgoing": NSDictionary, @"incoming": NSDictionary} or nil.
NSDictionary *SGAppleAutoMixMetadataForTransition(NSDictionary *transition, double fromBPM, double toBPM);

// Extracts the main BPM from an Apple Music analysis JSON payload (the musicKit._0 wrapper).
double SGAppleAutoMixBPMFromAnalysis(NSString *analysisJSON);

// Builds audio.speed_automation JSON from the incoming fade window and the transition speeds.
NSString *SGAppleAutoMixSpeedAutomationJSON(NSDictionary *incomingMetadata, double speedA, double speedB);

BOOL SGAppleAutoMixPlannerAvailable(void);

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
BOOL SGAppleAutoMixCoreHasInjectedPair(NSString *fromURI, NSString *toURI);
NSString *SGAppleAutoMixCoreDiagnosticsSummary(void);
