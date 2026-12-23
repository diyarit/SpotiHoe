#import <Foundation/Foundation.h>

@interface SGAutoMixTrackFeatures : NSObject
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, copy) NSString *artistURI;
@property (nonatomic, copy) NSString *provider;
@property (nonatomic) BOOL hasServerPlan;
@property (nonatomic, copy) NSString *transitionTargetURI;
@property (nonatomic) double fadeOutTempoBPM;
@property (nonatomic) double fadeInTempoBPM;
@property (nonatomic) double mixability;
@property (nonatomic) NSInteger musicalKey;
@property (nonatomic) NSInteger musicalMode;
@property (nonatomic) double energy;
@property (nonatomic) double danceability;
@property (nonatomic) double speechiness;
@property (nonatomic, copy) NSString *camelotCode;
@property (nonatomic, copy) NSString *source;
@property (nonatomic) double durationMs;
@property (nonatomic, copy) NSString *isrc;
@property (nonatomic) double fadeOutPositionSec;
@property (nonatomic) double fadeInPositionSec;
@end

typedef NSDictionary<NSString *, NSNumber *> *(^SGAutoMixAppleSyncFeaturesBlock)(NSString *uri);
typedef void (^SGAutoMixAppleBatchFeaturesBlock)(NSArray<NSDictionary *> *trackInfos,
                                                 void (^completion)(NSDictionary<NSString *, NSDictionary<NSString *, NSNumber *> *> *results));

// Registers optional Apple Music catalog BPM/key/energy providers (wired by SGAppleAutoMix at launch).
void SGAutoMixRegisterAppleFeatureProviders(SGAutoMixAppleSyncFeaturesBlock syncLookup,
                                            SGAutoMixAppleBatchFeaturesBlock asyncBatch);

SGAutoMixTrackFeatures *SGAutoMixFeaturesForTrack(id track);
double SGAutoMixEffectiveTempoDelta(double bpmA, double bpmB,
                                    double *outFoldMultiplier,
                                    double *outStretchDelta);
double SGAutoMixPairCompatibilityScore(SGAutoMixTrackFeatures *from, SGAutoMixTrackFeatures *to, BOOL *outHasSignal);

void SGAutoMixPrefetchFeaturesForTracks(NSArray *tracks,
                                        void (^completion)(NSUInteger totalResolved, NSUInteger reccoCount,
                                                           NSUInteger deezerCount, NSUInteger cacheCount));

NSString *SGAutoMixTrackFeatureLine(id track);
NSInteger SGAutoMixAdaptiveBlendSeconds(id currentTrack, id nextTrack, NSInteger maxSeconds,
                                        NSString **outReason, BOOL *outIsClash);
NSString *SGAutoMixPairDiagnostics(id currentTrack, id nextTrack);
