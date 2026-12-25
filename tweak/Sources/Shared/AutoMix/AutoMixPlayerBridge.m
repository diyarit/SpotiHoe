#import "AutoMixPlayerBridge.h"
#import "Core/SGLog.h"
#import "Shared/Player/PlayerState.h"
#import <objc/message.h>

static NSHashTable *sg_players(void) {
    static NSHashTable *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = [NSHashTable weakObjectsHashTable];
    });
    return table;
}

static __weak id sg_recentPlayer;

static id safeGet(id obj, NSString *name) {
    if (!obj) return nil;
    SEL sel = NSSelectorFromString(name);
    if (![obj respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}

static void safeSet(id obj, NSString *name, id value) {
    if (!obj) return;
    SEL sel = NSSelectorFromString(name);
    if (![obj respondsToSelector:sel]) return;
    ((void (*)(id, SEL, id))objc_msgSend)(obj, sel, value);
}

void SGAutoMixPlayerBridgeRegisterPlayer(id player) {
    if (!player || player == sg_recentPlayer) return;
    dispatch_block_t work = ^{
        id target = player;
        if (target == sg_recentPlayer) return;
        Class esperanto = NSClassFromString(@"SPTEsperantoPlayer");
        if (esperanto && ![target isKindOfClass:esperanto]) {
            id inner = safeGet(target, @"player");
            if (inner && [inner isKindOfClass:esperanto]) {
                target = inner;
            } else if (![target respondsToSelector:NSSelectorFromString(@"seekTo:")] &&
                       ![target respondsToSelector:NSSelectorFromString(@"fetchQueue:on:")] &&
                       ![target respondsToSelector:NSSelectorFromString(@"setQueue:options:")] &&
                       ![target respondsToSelector:NSSelectorFromString(@"setQueue:")]) {
                return;
            }
        }
        [sg_players() addObject:target];
        sg_recentPlayer = target;
    };
    if (NSThread.isMainThread) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

id SGAutoMixPlayerBridgeActivePlayer(void) {
    id state = SGPlayerState();
    NSString *currentURI = SGURIString(safeGet(safeGet(state, @"track"), @"URI"));
    id fallback = sg_recentPlayer;
    for (id candidate in sg_players().allObjects) {
        if (!candidate) continue;
        if (!fallback) fallback = candidate;
        id cState = safeGet(candidate, @"state");
        NSString *cURI = SGURIString(safeGet(safeGet(cState, @"track"), @"URI"));
        if (currentURI.length && [cURI isEqualToString:currentURI]) {
            sg_recentPlayer = candidate;
            return candidate;
        }
        if ([candidate respondsToSelector:NSSelectorFromString(@"fetchQueue:on:")] ||
            [candidate respondsToSelector:NSSelectorFromString(@"setQueue:options:")] ||
            [candidate respondsToSelector:NSSelectorFromString(@"setQueue:")] ||
            [candidate respondsToSelector:NSSelectorFromString(@"seekTo:")]) {
            fallback = candidate;
        }
    }
    return fallback;
}

void SGAutoMixPlayerBridgeFetchQueue(void (^completion)(id currentTrack, NSArray *futureTracks, id queueObject, NSString *revision)) {
    if (!completion) return;
    dispatch_block_t run = ^{
        id player = SGAutoMixPlayerBridgeActivePlayer();
        id state = SGPlayerState() ?: safeGet(player, @"state");
        id currentTrack = safeGet(state, @"track");
        id stateFuture = safeGet(state, @"future");
        NSArray *fallbackFuture = [stateFuture isKindOfClass:NSArray.class] ? stateFuture : @[];

        SEL fetchQueueSel = NSSelectorFromString(@"fetchQueue:on:");
        SEL getQueueSel = NSSelectorFromString(@"getQueueWithCallback:");
        BOOL hasFetchQueue = player && [player respondsToSelector:fetchQueueSel];
        BOOL hasGetQueue = player && [player respondsToSelector:getQueueSel];
        if (!hasFetchQueue && !hasGetQueue) {
            completion(currentTrack, fallbackFuture, nil, nil);
            return;
        }

        __block BOOL finished = NO;
        void (^finish)(id, NSArray *, id, NSString *) = ^(id track, NSArray *future, id qObj, NSString *rev) {
            dispatch_block_t deliver = ^{
                if (finished) return;
                finished = YES;
                completion(track ?: currentTrack, future.count ? future : fallbackFuture, qObj, rev);
            };
            if (NSThread.isMainThread) deliver();
            else dispatch_async(dispatch_get_main_queue(), deliver);
        };

        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            finish(currentTrack, fallbackFuture, nil, nil);
        });

        @try {
            void (^cb)(id) = ^(id queueObj) {
                id qTrack = safeGet(queueObj, @"track") ?: currentTrack;
                id nextTracks = safeGet(queueObj, @"nextTracks");
                if (![nextTracks isKindOfClass:NSArray.class]) {
                    nextTracks = safeGet(queueObj, @"tracks");
                }
                NSArray *future = [nextTracks isKindOfClass:NSArray.class] ? nextTracks : fallbackFuture;
                id revObj = safeGet(queueObj, @"revision");
                NSString *rev = [revObj isKindOfClass:NSString.class] ? revObj : nil;
                finish(qTrack, future, queueObj, rev);
            };
            if (hasFetchQueue) {
                ((void (*)(id, SEL, id, dispatch_queue_t))objc_msgSend)(player, fetchQueueSel, cb, dispatch_get_main_queue());
            } else {
                (void)((id (*)(id, SEL, id))objc_msgSend)(player, getQueueSel, cb);
            }
        } @catch (NSException *exception) {
            SGLog(@"automix: fetchQueue failed: %@", exception.reason);
            finish(currentTrack, fallbackFuture, nil, nil);
        }
    };
    if (NSThread.isMainThread) run();
    else dispatch_async(dispatch_get_main_queue(), run);
}

void SGAutoMixPlayerBridgeApplyQueue(NSArray *reorderedFutureTracks, id queueObject, NSString *revision,
                                     void (^completion)(BOOL applied, NSString *reason)) {
    void (^done)(BOOL, NSString *) = ^(BOOL ok, NSString *reason) {
        if (!completion) return;
        if (NSThread.isMainThread) completion(ok, reason);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(ok, reason); });
    };

    dispatch_block_t run = ^{
        id player = SGAutoMixPlayerBridgeActivePlayer();
        if (!player) {
            done(NO, @"Spotify player not connected");
            return;
        }
        if (![reorderedFutureTracks isKindOfClass:NSArray.class] || reorderedFutureTracks.count == 0) {
            done(NO, @"No tracks to reorder");
            return;
        }

        if (!queueObject || !([queueObject conformsToProtocol:@protocol(NSCopying)] ||
                              [queueObject respondsToSelector:@selector(copyWithZone:)])) {
            done(NO, @"No live queue snapshot");
            return;
        }

        id mutableQueue = nil;
        @try { mutableQueue = [queueObject copy]; } @catch (NSException *e) { mutableQueue = nil; }
        if (!mutableQueue || ![mutableQueue respondsToSelector:NSSelectorFromString(@"setNextTracks:")]) {
            done(NO, @"Queue object unavailable");
            return;
        }

        @try {
            safeSet(mutableQueue, @"setNextTracks:", reorderedFutureTracks);

            // Match Spotify's own queue editor (SPTCommandOptions.overrideRestrictions = YES)
            // so setQueue:options: succeeds on playlists and Spoof Premium sessions.
            id options = nil;
            Class optionsClass = NSClassFromString(@"SPTCommandOptions");
            SEL overrideSel = NSSelectorFromString(@"setOverrideRestrictions:");
            if (optionsClass && [optionsClass instancesRespondToSelector:overrideSel]) {
                options = [optionsClass new];
                ((void (*)(id, SEL, BOOL))objc_msgSend)(options, overrideSel, YES);
            }

            SEL sel1 = NSSelectorFromString(@"setQueue:");
            SEL sel2 = NSSelectorFromString(@"setQueue:options:");
            SEL sel3 = NSSelectorFromString(@"setQueue:options:loggingParams:");
            id task = nil;
            if ([player respondsToSelector:sel2]) {
                task = ((id (*)(id, SEL, id, id))objc_msgSend)(player, sel2, mutableQueue, options);
            } else if ([player respondsToSelector:sel3]) {
                task = ((id (*)(id, SEL, id, id, id))objc_msgSend)(player, sel3, mutableQueue, options, nil);
            } else if ([player respondsToSelector:sel1]) {
                task = ((id (*)(id, SEL, id))objc_msgSend)(player, sel1, mutableQueue);
            } else {
                done(NO, @"Player does not expose setQueue");
                return;
            }

            SEL addCb = NSSelectorFromString(@"addCallback:on:");
            SEL addErr = NSSelectorFromString(@"addErrorCallback:on:");
            if (task && [task respondsToSelector:addCb]) {
                __block BOOL settled = NO;
                void (^settle)(BOOL, NSString *) = ^(BOOL ok, NSString *msg) {
                    dispatch_block_t fire = ^{
                        if (settled) return;
                        settled = YES;
                        done(ok, msg);
                    };
                    if (NSThread.isMainThread) fire();
                    else dispatch_async(dispatch_get_main_queue(), fire);
                };
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    settle(NO, @"Queue update timed out");
                });
                void (^onOK)(id) = ^(id res) {
                    settle(YES, @"Active queue reordered");
                };
                ((id (*)(id, SEL, id, id))objc_msgSend)(task, addCb, onOK, dispatch_get_main_queue());
                if ([task respondsToSelector:addErr]) {
                    void (^onErr)(NSError *) = ^(NSError *err) {
                        NSString *msg = err.localizedDescription ?: @"setQueue rejected";
                        SGLog(@"automix: setQueue SPTask error: %@", msg);
                        settle(NO, msg);
                    };
                    ((id (*)(id, SEL, id, id))objc_msgSend)(task, addErr, onErr, dispatch_get_main_queue());
                }
            } else {
                done(YES, @"Active queue reordered");
            }
        } @catch (NSException *exception) {
            SGLog(@"automix: applyQueue failed: %@", exception.reason);
            done(NO, exception.reason ?: @"setQueue exception");
        }
    };

    if (NSThread.isMainThread) run();
    else dispatch_async(dispatch_get_main_queue(), run);
}

void SGAutoMixLogLine(NSString *line) {
    if (line.length) SGLog(@"%@", line);
}

static const NSTimeInterval kSGAutoMixSkipSeekDelays[] = {0.08, 0.15, 0.22, 0.35, 0.45, 0.55, 0.65};

@interface SGAutoMixSkipSeekTask : NSObject
@property (nonatomic, strong) id player;
@property (nonatomic, copy) NSString *previousURI;
@property (nonatomic, copy) NSString *wantedURI;
@property (nonatomic) double targetSeconds;
@property (nonatomic) BOOL settled;
@property (nonatomic) BOOL issuedSeek;
@property (nonatomic) NSTimeInterval lastSeek;
@property (nonatomic, copy) void (^done)(BOOL);
- (void)attempt:(NSUInteger)index;
@end

@implementation SGAutoMixSkipSeekTask
- (void)attempt:(NSUInteger)index {
    if (self.settled) return;
    id active = SGAutoMixPlayerBridgeActivePlayer() ?: self.player;
    id state = safeGet(active, @"state") ?: SGPlayerState();
    NSString *uri = SGURIString(safeGet(safeGet(state, @"track"), @"URI"));
    BOOL onNext = uri.length && (self.wantedURI.length
        ? [uri isEqualToString:self.wantedURI]
        : !(self.previousURI.length && [uri isEqualToString:self.previousURI]));
    BOOL loading = state && [state respondsToSelector:NSSelectorFromString(@"isLoading")] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(state, NSSelectorFromString(@"isLoading"));
    SEL posSel = NSSelectorFromString(@"position");
    double pos = state && [state respondsToSelector:posSel]
        ? ((double (*)(id, SEL))objc_msgSend)(state, posSel) : 0;
    if (onNext && !loading && pos >= self.targetSeconds - 0.75) {
        self.settled = YES;
        if (self.done) self.done(YES);
        return;
    }
    if (onNext && !loading) {
        SEL seekSel = NSSelectorFromString(@"seekTo:");
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if ([active respondsToSelector:seekSel] && (!self.issuedSeek || now - self.lastSeek >= 0.45)) {
            if (index > 0) {
                SGLog(@"automix: seek after skip retry %lu: loading=%d pos=%.2f -> %.2f", (unsigned long)index, loading, pos, self.targetSeconds);
            }
            @try {
                ((id (*)(id, SEL, double))objc_msgSend)(active, seekSel, self.targetSeconds);
                self.issuedSeek = YES;
                self.lastSeek = now;
            } @catch (NSException *exception) {
                SGLog(@"automix: seekTo after skip failed: %@", exception.reason);
            }
        }
    }
    const NSUInteger attempts = sizeof(kSGAutoMixSkipSeekDelays) / sizeof(kSGAutoMixSkipSeekDelays[0]);
    if (index + 1 < attempts) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSGAutoMixSkipSeekDelays[index + 1] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self attempt:index + 1]; });
        return;
    }
    self.settled = YES;
    if (self.done) self.done(onNext && self.issuedSeek);
}
@end

void SGAutoMixPlayerBridgeSkipAndSeek(NSString *fromURI, NSString *expectedTrackURI, double targetSeconds, void (^completion)(BOOL ok)) {
    void (^done)(BOOL) = ^(BOOL ok) {
        if (!completion) return;
        if (NSThread.isMainThread) completion(ok);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(ok); });
    };

    dispatch_block_t run = ^{
        id player = SGAutoMixPlayerBridgeActivePlayer();
        if (!player) {
            done(NO);
            return;
        }
        id beforeState = safeGet(player, @"state") ?: SGPlayerState();
        NSString *previousURI = SGURIString(safeGet(safeGet(beforeState, @"track"), @"URI"));
        BOOL alreadyOnTarget = expectedTrackURI.length && [previousURI isEqualToString:expectedTrackURI];
        if (!alreadyOnTarget && fromURI.length && previousURI.length && ![previousURI isEqualToString:fromURI]) {
            SGLog(@"automix: skip refused, %@ left the pair %@ -> %@", previousURI, fromURI, expectedTrackURI);
            done(NO);
            return;
        }
        if (!alreadyOnTarget) {
            SEL skipSel = NSSelectorFromString(@"skipToNextTrack");
            SEL skipOptsSel = NSSelectorFromString(@"skipToNextTrackWithOptions:");
            BOOL skipped = NO;
            @try {
                if ([player respondsToSelector:skipOptsSel]) {
                    ((id (*)(id, SEL, id))objc_msgSend)(player, skipOptsSel, nil);
                    skipped = YES;
                } else if ([player respondsToSelector:skipSel]) {
                    ((void (*)(id, SEL))objc_msgSend)(player, skipSel);
                    skipped = YES;
                }
            } @catch (NSException *exception) {
                SGLog(@"automix: skipToNextTrack failed: %@", exception.reason);
            }
            if (!skipped) {
                done(NO);
                return;
            }
            SGLog(@"automix: skip to %@ at %.2f s", expectedTrackURI, targetSeconds);
        }
        if (targetSeconds <= 0.05) {
            done(YES);
            return;
        }
        // The next track can still be loading when the skip returns; a seek sent once 80 ms later
        // is lost on device (the next track restarted at 0 instead of continuing at the blend's
        // out point). Retry until the expected track is current, not loading, and at the target.
        SGAutoMixSkipSeekTask *task = [SGAutoMixSkipSeekTask new];
        task.player = player;
        task.previousURI = previousURI;
        task.wantedURI = expectedTrackURI;
        task.targetSeconds = targetSeconds;
        task.done = done;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSGAutoMixSkipSeekDelays[0] * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [task attempt:0]; });
    };

    if (NSThread.isMainThread) run();
    else dispatch_async(dispatch_get_main_queue(), run);
}

@implementation SGAutoMixPlayerBridge
@end
