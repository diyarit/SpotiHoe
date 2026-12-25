#import <Foundation/Foundation.h>

@interface SGAutoMixPlayerBridge : NSObject
@end

#ifdef __cplusplus
extern "C" {
#endif

void SGAutoMixPlayerBridgeRegisterPlayer(id player);
id SGAutoMixPlayerBridgeActivePlayer(void);

void SGAutoMixPlayerBridgeFetchQueue(void (^completion)(id currentTrack, NSArray *futureTracks, id queueObject, NSString *revision));
void SGAutoMixPlayerBridgeApplyQueue(NSArray *reorderedFutureTracks, id queueObject, NSString *revision,
                                     void (^completion)(BOOL applied, NSString *reason));
// Skips only while `fromURI` is still current. If the listener already left that track, the skip is refused
// so a Dual-Deck handover cannot advance one extra song. Already on `expectedTrackURI` seeks without skipping.
void SGAutoMixPlayerBridgeSkipAndSeek(NSString *fromURI, NSString *expectedTrackURI, double targetSeconds, void (^completion)(BOOL ok));
// SGLog line from a C++ file (AutoMix's Dual-Deck controller), where SGLogRemember is C++-mangled.
FOUNDATION_EXPORT void SGAutoMixLogLine(NSString *line);

#ifdef __cplusplus
}
#endif
