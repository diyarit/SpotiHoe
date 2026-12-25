#import <Foundation/Foundation.h>

FOUNDATION_EXPORT void SGAutoMixDualDeckSetupObservers(void);

FOUNDATION_EXPORT uint64_t SGAutoMixDualDeckArm(NSString *fromURI,
                                                NSString *fromPath,
                                                double fromDuration,
                                                double fromPos,
                                                NSString *toURI,
                                                NSString *toPath,
                                                double blendSeconds);

FOUNDATION_EXPORT void SGAutoMixDualDeckSyncPosition(double posSec);

// Cheap main-thread check (file opens and converts to stereo float) so the runtime can fall back
// before writing Dual-Deck preferences when a Lossless file is missing or unreadable.
FOUNDATION_EXPORT BOOL SGAutoMixDualDeckCanOpen(NSString *path);
// Generation of the latest arm attempt that failed after CanOpen passed (open race, unreadable body, too short).
FOUNDATION_EXPORT uint64_t SGAutoMixDualDeckFailedGeneration(void);

FOUNDATION_EXPORT void SGAutoMixDualDeckDisarm(void);
FOUNDATION_EXPORT void SGAutoMixDualDeckAbortNow(void);
FOUNDATION_EXPORT BOOL SGAutoMixDualDeckIsActive(void);
// Armed, blending, or handing over. Armed is excluded from IsActive because the blend has not started.
FOUNDATION_EXPORT BOOL SGAutoMixDualDeckIsEngaged(void);
FOUNDATION_EXPORT BOOL SGAutoMixDualDeckCurrentWindow(NSString **outFromURI,
                                                      NSString **outToURI,
                                                      double *outStart,
                                                      double *outEnd,
                                                      double *inStart,
                                                      double *inEnd);
