// AutoMix player bridge skip/seek handover retry (Shared/AutoMix/AutoMixPlayerBridge.m) with a fake player
// whose next track loads briefly and can ignore the first seek while buffering.
#import <UIKit/UIKit.h>
#import "Core/SGLog.h"
#import "Shared/AutoMix/AutoMixPlayerBridge.h"
#import "Shared/Player/PlayerState.h"

@class FakeState;
@class FakeTrack;

static FakeState *g_state;

NSString *SGURIString(id value) {
    return [value isKindOfClass:NSString.class] ? value :
        [value isKindOfClass:NSURL.class] ? [value absoluteString] : nil;
}
@interface FakeState : NSObject
@property (nonatomic, strong) FakeTrack *track;
@property (nonatomic) double position;
@property (nonatomic) NSTimeInterval loadingUntil;
- (BOOL)isLoading;
@end
@interface FakeTrack : NSObject
@property (nonatomic, copy) NSString *URI;
@end
@implementation FakeTrack
@end
@implementation FakeState
- (BOOL)isLoading { return NSProcessInfo.processInfo.systemUptime < self.loadingUntil; }
@end
SPTPlayerState *SGPlayerState(void) { return nil; }

@interface SPTCommandOptions : NSObject
@property (nonatomic) BOOL overrideRestrictions;
@end
@implementation SPTCommandOptions
@end

@interface FakeQueue : NSObject <NSCopying>
@property (nonatomic, strong) FakeTrack *track;
@property (nonatomic, copy) NSArray *nextTracks;
@property (nonatomic, copy) NSString *revision;
@end
@implementation FakeQueue
- (id)copyWithZone:(NSZone *)zone {
    FakeQueue *q = [FakeQueue new];
    q.track = self.track;
    q.nextTracks = self.nextTracks;
    q.revision = self.revision;
    return q;
}
@end

@interface FakeTask : NSObject
@property (nonatomic) BOOL shouldFail;
@end
@implementation FakeTask
- (id)addCallback:(void (^)(id))cb on:(dispatch_queue_t)queue {
    if (!self.shouldFail && cb) dispatch_async(queue, ^{ cb(@YES); });
    return self;
}
- (id)addErrorCallback:(void (^)(NSError *))cb on:(dispatch_queue_t)queue {
    if (self.shouldFail && cb) {
        dispatch_async(queue, ^{
            cb([NSError errorWithDomain:@"test" code:1 userInfo:@{NSLocalizedDescriptionKey: @"rejected"}]);
        });
    }
    return self;
}
@end

@interface FakePlayer : NSObject
@property (nonatomic, strong) FakeState *state;
@property (nonatomic, strong) FakeQueue *queue;
@property (nonatomic, strong) FakeQueue *lastAppliedQueue;
@property (nonatomic, strong) SPTCommandOptions *lastOptions;
@property (nonatomic) BOOL returnTaskForSetQueue;
@property (nonatomic, copy) NSString *nextURI;
@property (nonatomic) NSTimeInterval loadingSeconds;
@property (nonatomic) NSTimeInterval acceptSeekAfter;
@property (nonatomic) NSInteger seekCalls;
@property (nonatomic) double seekTarget;
@end
@implementation FakePlayer
- (void)fetchQueue:(void (^)(id))callback on:(dispatch_queue_t)queue {
    FakeQueue *snapshot = self.queue;
    dispatch_async(queue ?: dispatch_get_main_queue(), ^{
        if (callback) callback(snapshot);
    });
}
- (id)setQueue:(id)queue options:(id)options {
    self.lastAppliedQueue = queue;
    self.lastOptions = options;
    if (self.returnTaskForSetQueue) return [FakeTask new];
    return nil;
}
- (id)skipToNextTrackWithOptions:(id)options {
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    self.state.track.URI = self.nextURI;
    self.state.position = 0;
    self.state.loadingUntil = now + self.loadingSeconds;
    self.seekCalls = 0;
    self.seekTarget = 0;
    return nil;
}
- (void)seekTo:(double)position {
    self.seekCalls++;
    self.seekTarget = position;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now >= self.acceptSeekAfter && ![self.state isLoading]) self.state.position = position;
}
@end

// Override ActivePlayer's global state lookup: the real bridge calls SGPlayerState() only as a fallback,
// and the registered player's own state is used here.
static id g_fakePlayer;
SPTPlayerState *SGPlayerStateForTests(void) { return nil; }

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static void pump(NSTimeInterval seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// One registered player lives for all cases so ActivePlayer deterministically returns it.
static void runCase(FakePlayer *player, NSString *name, NSTimeInterval loading, NSTimeInterval acceptDelay,
                    NSString *nextURI, NSString *expectedURI, double target, BOOL expectSeeks, BOOL expectResult) {
    player.state.track.URI = @"spotify:track:a";
    player.state.position = 100;
    player.state.loadingUntil = 0;
    player.nextURI = nextURI;
    player.loadingSeconds = loading;
    player.acceptSeekAfter = NSProcessInfo.processInfo.systemUptime + acceptDelay;
    player.seekCalls = 0;
    player.seekTarget = 0;
    __block BOOL called = NO, result = NO;
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    SGAutoMixPlayerBridgeSkipAndSeek(@"spotify:track:a", expectedURI, target, ^(BOOL ok) {
        called = YES;
        result = ok;
    });
    pump(3.2);
    BOOL ok = called && result == expectResult &&
        (!expectSeeks || (player.seekCalls >= 1 && fabs(player.seekTarget - target) < 0.01 &&
                          fabs(player.state.position - target) < 0.75)) &&
        (expectSeeks || player.seekCalls == 0);
    check(ok, [NSString stringWithFormat:@"%@ (calls=%ld pos=%.2f called=%d result=%d in %.2fs)", name,
               (long)player.seekCalls, player.state.position, called, result, NSProcessInfo.processInfo.systemUptime - start]);
    pump(0.4);
}

int main(void) {
    @autoreleasepool {
        FakePlayer *player = [FakePlayer new];
        player.state = [FakeState new];
        player.state.track = [FakeTrack new];
        SGAutoMixPlayerBridgeRegisterPlayer(player);
        runCase(player, @"next track loads 0.35 s then seeks once at the handover target",
                0.35, 0.0, @"spotify:track:b", @"spotify:track:b", 6.35, YES, YES);
        runCase(player, @"a seek lost during buffering is retried after loading settles",
                0.35, 0.8, @"spotify:track:b", @"spotify:track:b", 6.35, YES, YES);
        runCase(player, @"a different current track is never seeked",
                0.1, 0.0, @"spotify:track:other", @"spotify:track:b", 6.35, NO, NO);

        // Spotify 9.2.6 fetchQueue:on: + setQueue:options: (with SPTCommandOptions.overrideRestrictions = YES).
        FakeTrack *t1 = [FakeTrack new]; t1.URI = @"spotify:track:1";
        FakeTrack *t2 = [FakeTrack new]; t2.URI = @"spotify:track:2";
        FakeTrack *t3 = [FakeTrack new]; t3.URI = @"spotify:track:3";
        FakeQueue *q = [FakeQueue new];
        q.track = t1;
        q.nextTracks = @[t2, t3];
        q.revision = nil; // Spotify 9.2.6 queue copies preserve revision internally even if nil string
        player.queue = q;
        player.returnTaskForSetQueue = YES;
        __block id fetchedQueue = nil;
        __block NSArray *fetchedFuture = nil;
        SGAutoMixPlayerBridgeFetchQueue(^(id cur, NSArray *future, id qObj, NSString *rev) {
            fetchedFuture = future;
            fetchedQueue = qObj;
        });
        pump(0.2);
        check(fetchedQueue == q && fetchedFuture.count == 2,
              @"fetchQueue:on: retrieves live queue snapshot on Spotify 9.2.6");

        __block BOOL applied = NO;
        SGAutoMixPlayerBridgeApplyQueue(@[t3, t2], fetchedQueue, nil, ^(BOOL ok, NSString *reason) {
            applied = ok;
        });
        pump(0.2);
        check(applied && player.lastAppliedQueue != nil && player.lastAppliedQueue != q &&
              [player.lastAppliedQueue.nextTracks isEqualToArray:@[t3, t2]] &&
              player.lastOptions.overrideRestrictions == YES,
              @"applyQueue copies queue, sets SPTCommandOptions.overrideRestrictions=YES, and confirms SPTask");

        // Also handles nil return from setQueue:options: cleanly without false failure.
        player.returnTaskForSetQueue = NO;
        player.lastAppliedQueue = nil;
        applied = NO;
        SGAutoMixPlayerBridgeApplyQueue(@[t2, t3], fetchedQueue, nil, ^(BOOL ok, NSString *reason) {
            applied = ok;
        });
        pump(0.1);
        check(applied && [player.lastAppliedQueue.nextTracks isEqualToArray:@[t2, t3]],
              @"applyQueue succeeds cleanly when setQueue:options: returns nil without throwing");

        printf("AutoMix bridge checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
