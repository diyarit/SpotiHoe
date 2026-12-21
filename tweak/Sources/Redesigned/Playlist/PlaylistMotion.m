// Playlist redesign: the playing track's Canvas or animated artwork in a playlist header.
//
// PlaylistHeader.x calls these functions through dlsym so harnesses that compile the header without this file
// keep working. The footer's SGMotionFollower walks the same sources as the player and lock screen, one track at
// a time, and stops under Reduce Motion, Low Power Mode or while the app or page is not in front.
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Playlist.h"

static char kMotionControllerKey;

@interface SGRPlaylistMotionController : NSObject
@property (nonatomic, weak) UIView *hero;
@property (nonatomic, weak) UIImageView *picture;
- (instancetype)initWithHero:(UIView *)hero picture:(UIImageView *)picture;
- (void)setMotionFile:(NSURL *)file;
- (void)layout;
- (void)windowChanged;
- (void)detach;
@end

@implementation SGRPlaylistMotionController {
    AVPlayerLayer *_layer;
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    SGMotionFollower *_follower;
    id _changeObserver;
    NSArray *_lifecycleObservers;
}

static BOOL motionAllowed(SGRPlaylistMotionController *self) {
    UIView *hero = self.hero;
    UIImageView *picture = self.picture;
    return hero && picture && !picture.hidden && hero.window != nil && SGEnabled(SGRKeyPlaylistAnimatedCover)
        && UIApplication.sharedApplication.applicationState == UIApplicationStateActive
        && !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.isLowPowerModeEnabled;
}

- (instancetype)initWithHero:(UIView *)hero picture:(UIImageView *)picture {
    if (!(self = [super init])) return nil;
    _hero = hero;
    _picture = picture;
    _layer = [AVPlayerLayer layer];
    _layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _layer.hidden = YES;
    // Above the hero's picture layer: UIImageView can draw its own image above sublayers added to it.
    [hero.layer addSublayer:_layer];

    __weak SGRPlaylistMotionController *weakSelf = self;
    _follower = [[SGMotionFollower alloc] initWithBegin:^BOOL(NSString *uri, SPTPlayerState *state) {
        SGRPlaylistMotionController *strongSelf = weakSelf;
        return strongSelf ? motionAllowed(strongSelf) : NO;
    } found:^(NSString *uri, NSURL *file) {
        [weakSelf setMotionFile:file];
    }];
    _changeObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGRPlaylistMotionDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            SGRPlaylistMotionController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (!motionAllowed(strongSelf)) [strongSelf setMotionFile:nil];
            [strongSelf->_follower restart];
        }];
    NSMutableArray *lifecycle = [NSMutableArray array];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                                       NSProcessInfoPowerStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                SGRPlaylistMotionController *strongSelf = weakSelf;
                if (!strongSelf) return;
                if (!motionAllowed(strongSelf)) [strongSelf setMotionFile:nil];
                [strongSelf->_follower restart];
            }];
        [lifecycle addObject:observer];
    }
    _lifecycleObservers = [lifecycle copy];
    return self;
}

- (void)dealloc {
    if (_changeObserver) [NSNotificationCenter.defaultCenter removeObserver:_changeObserver];
    for (id observer in _lifecycleObservers) [NSNotificationCenter.defaultCenter removeObserver:observer];
    [_player pause];
}

- (void)layout {
    UIView *hero = self.hero;
    UIImageView *picture = self.picture;
    if (!hero || !picture) return;
    _layer.frame = hero.bounds;
    _layer.hidden = picture.hidden || _layer.player == nil;
    if (picture.hidden) [_player pause];
    else if (_layer.player) [_player play];
}

- (void)windowChanged {
    if (self.hero.window) {
        __weak SGRPlaylistMotionController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRPlaylistMotionController *strongSelf = weakSelf;
            if (strongSelf) [strongSelf->_follower restart];
        });
    } else {
        [self setMotionFile:nil];
    }
}

- (void)setMotionFile:(NSURL *)file {
    if (!file || !motionAllowed(self)) {
        [_player pause];
        _layer.player = nil;
        _layer.hidden = YES;
        _looper = nil;
        _player = nil;
        return;
    }
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:file];
    AVQueuePlayer *player = [AVQueuePlayer queuePlayerWithItems:@[]];
    if (!item || !player) return;
    [_player pause];
    _player = player;
    _looper = [AVPlayerLooper playerLooperWithPlayer:player templateItem:item];
    _layer.player = player;
    _layer.hidden = self.picture.hidden;
    [player play];
    SGLog(@"playlist motion: playing %@", file.lastPathComponent);
}

- (void)detach {
    [self setMotionFile:nil];
    [_layer removeFromSuperlayer];
    _layer = nil;
}

@end

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionAttach(UIView *hero, UIImageView *picture) {
    if (!hero || !picture) return;
    if (objc_getAssociatedObject(hero, &kMotionControllerKey)) return;
    SGRPlaylistMotionController *controller = [[SGRPlaylistMotionController alloc] initWithHero:hero picture:picture];
    objc_setAssociatedObject(hero, &kMotionControllerKey, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionLayout(UIView *hero) {
    SGRPlaylistMotionController *controller = objc_getAssociatedObject(hero, &kMotionControllerKey);
    [controller layout];
}

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionWindowChanged(UIView *hero) {
    SGRPlaylistMotionController *controller = objc_getAssociatedObject(hero, &kMotionControllerKey);
    [controller windowChanged];
}

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionDetach(UIView *hero) {
    SGRPlaylistMotionController *controller = objc_getAssociatedObject(hero, &kMotionControllerKey);
    [controller detach];
    objc_setAssociatedObject(hero, &kMotionControllerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
