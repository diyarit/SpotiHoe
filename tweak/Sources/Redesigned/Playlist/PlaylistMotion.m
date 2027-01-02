// Playlist artwork motion is an opt-in replacement for the playlist's own cover, only while that playlist plays.
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Player/PlayerState.h"
#import "Playlist.h"

extern void SGRPlaylistHeroSetMotionPoster(UIView *hero, UIImage *poster);
extern void SGRPlaylistHeroClearMotionPoster(UIView *hero);

static char kMotionControllerKey;

@interface SGRPlaylistMotionController : NSObject <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *hero;
@property (nonatomic, weak) UIImageView *picture;
@property (nonatomic, copy) NSString *playlistURI;
- (instancetype)initWithHero:(UIView *)hero picture:(UIImageView *)picture;
- (void)setPlaylistContext:(NSString *)playlistURI;
- (BOOL)canShowMotionForState:(SPTPlayerState *)state;
- (BOOL)canShowMotion;
- (void)clearMotion;
- (void)setMotionFile:(NSURL *)file;
- (void)layout;
- (void)windowChanged;
- (void)detach;
- (CALayer *)motionLayer;
@end

@implementation SGRPlaylistMotionController {
    AVPlayerLayer *_layer;
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    SGMotionFollower *_follower;
    id _changeObserver;
    NSArray *_lifecycleObservers;
    NSUInteger _generation;
    NSString *_observedContextURI;
    BOOL _observedPlaying;
    BOOL _hasObservedPlayerState;
}

- (BOOL)canShowMotionForState:(SPTPlayerState *)state {
    UIView *hero = self.hero;
    UIImageView *picture = self.picture;
    return hero && picture && !picture.hidden && hero.window != nil &&
        SGHidden(SGRKeyPlaylistAnimatedCover) &&
        UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        !UIAccessibilityIsReduceMotionEnabled() && !NSProcessInfo.processInfo.isLowPowerModeEnabled &&
        state && state.isPlaying && !state.isPaused && self.playlistURI.length &&
        [SGURIString(state.contextURI) isEqualToString:self.playlistURI];
}

- (BOOL)canShowMotion {
    return [self canShowMotionForState:SGPlayerState()];
}

- (instancetype)initWithHero:(UIView *)hero picture:(UIImageView *)picture {
    if (!(self = [super init])) return nil;
    _hero = hero;
    _picture = picture;
    _layer = [AVPlayerLayer layer];
    _layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _layer.hidden = YES;
    _layer.opacity = 0;
    [picture.superview.layer addSublayer:_layer];

    __weak SGRPlaylistMotionController *weakSelf = self;
    _follower = [[SGMotionFollower alloc] initWithBegin:^BOOL(NSString *uri, SPTPlayerState *state) {
        SGRPlaylistMotionController *strongSelf = weakSelf;
        if (!strongSelf) return NO;
        [strongSelf clearMotion];
        return uri.length && [strongSelf canShowMotionForState:state];
    } found:^(NSString *uri, NSURL *file) {
        [weakSelf setMotionFile:file];
    }];
    SGAddPlayerStateObserver(self);
    [self playerStateDidChange:SGPlayerState()];
    _changeObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGRPlaylistMotionDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            SGRPlaylistMotionController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (![strongSelf canShowMotion]) [strongSelf clearMotion];
            [strongSelf->_follower restart];
        }];
    NSMutableArray *lifecycle = [NSMutableArray array];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                                       NSProcessInfoPowerStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification]) {
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
            usingBlock:^(NSNotification *note) {
                SGRPlaylistMotionController *strongSelf = weakSelf;
                if (!strongSelf) return;
                if (![strongSelf canShowMotion]) [strongSelf clearMotion];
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
    _layer.player = nil;
    [_layer removeFromSuperlayer];
}

- (void)setPlaylistContext:(NSString *)playlistURI {
    if (_playlistURI == playlistURI || [_playlistURI isEqualToString:playlistURI]) return;
    _playlistURI = [playlistURI copy];
    [_follower restart];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!state) return;
    NSString *contextURI = SGURIString(state.contextURI);
    BOOL playing = state.isPlaying && !state.isPaused;
    BOOL contextChanged = !(_observedContextURI == contextURI || [_observedContextURI isEqualToString:contextURI]);
    BOOL playbackChanged = !_hasObservedPlayerState || _observedPlaying != playing;
    _observedContextURI = [contextURI copy];
    _observedPlaying = playing;
    _hasObservedPlayerState = YES;
    if (!contextChanged && !playbackChanged) return;
    if (![self canShowMotionForState:state]) [self clearMotion];
    [_follower restart];
}

- (void)layout {
    UIImageView *picture = self.picture;
    if (!picture || picture.hidden || ![self canShowMotion]) {
        [self clearMotion];
        return;
    }
    _layer.frame = picture.frame;
}

- (void)windowChanged {
    if (self.hero.window) {
        __weak SGRPlaylistMotionController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRPlaylistMotionController *strongSelf = weakSelf;
            if (strongSelf) [strongSelf->_follower restart];
        });
    } else {
        [self clearMotion];
    }
}

- (void)clearMotion {
    _generation++;
    BOOL wasVisible = _layer && !_layer.hidden && _layer.opacity > 0;
    [_player pause];
    _layer.player = nil;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_layer removeAnimationForKey:@"sgr_motionFade"];
    _layer.opacity = 0;
    _layer.hidden = YES;
    [CATransaction commit];
    _looper = nil;
    _player = nil;
    if (wasVisible && self.picture.window) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.25;
        [self.picture.layer addAnimation:fade forKey:@"sgr_motionFade"];
    }
    if (self.hero) SGRPlaylistHeroClearMotionPoster(self.hero);
}

static AVPlayerItem *playlistMotionTemplateItem(NSURL *file) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
    if ([asset tracksWithMediaType:AVMediaTypeAudio].count > 0) {
        AVAssetTrack *video = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        if (video) {
            AVMutableComposition *composition = [AVMutableComposition composition];
            AVMutableCompositionTrack *track = [composition addMutableTrackWithMediaType:AVMediaTypeVideo preferredTrackID:kCMPersistentTrackID_Invalid];
            if ([track insertTimeRange:video.timeRange ofTrack:video atTime:kCMTimeZero error:nil]) {
                track.preferredTransform = video.preferredTransform;
                return [AVPlayerItem playerItemWithAsset:composition];
            }
        }
    }
    return [AVPlayerItem playerItemWithAsset:asset];
}

- (void)setMotionFile:(NSURL *)file {
    if (!file || ![self canShowMotion]) {
        [self clearMotion];
        return;
    }
    [self clearMotion];
    NSUInteger generation = ++_generation;
    AVPlayerItem *item = playlistMotionTemplateItem(file);
    AVQueuePlayer *player = [AVQueuePlayer queuePlayerWithItems:@[]];
    if (!item || !player) return;
    player.muted = YES;
    player.volume = 0;
    player.allowsExternalPlayback = NO;
    player.usesExternalPlaybackWhileExternalScreenIsActive = NO;
    player.preventsDisplaySleepDuringVideoPlayback = NO;
    player.automaticallyWaitsToMinimizeStalling = NO;
    if (@available(iOS 15.0, *)) {
        player.audiovisualBackgroundPlaybackPolicy = AVPlayerAudiovisualBackgroundPlaybackPolicyPauses;
    }
    _player = player;
    _looper = [AVPlayerLooper playerLooperWithPlayer:player templateItem:item];
    _layer.player = player;
    _layer.frame = self.picture.frame;
    __weak SGRPlaylistMotionController *weakSelf = self;
    SGMotionPoster(file, ^(UIImage *poster) {
        SGRPlaylistMotionController *strongSelf = weakSelf;
        if (!strongSelf || generation != strongSelf->_generation || !poster || ![strongSelf canShowMotion]) {
            if (strongSelf && generation == strongSelf->_generation) [strongSelf clearMotion];
            return;
        }
        if (strongSelf.picture.window) {
            CATransition *fade = [CATransition animation];
            fade.type = kCATransitionFade;
            fade.duration = 0.25;
            [strongSelf.picture.layer addAnimation:fade forKey:@"sgr_motionFade"];
        }
        SGRPlaylistHeroSetMotionPoster(strongSelf.hero, poster);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        strongSelf->_layer.hidden = NO;
        strongSelf->_layer.opacity = 1;
        [CATransaction commit];
        CABasicAnimation *reveal = [CABasicAnimation animationWithKeyPath:@"opacity"];
        reveal.fromValue = @0;
        reveal.toValue = @1;
        reveal.duration = 0.25;
        reveal.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [strongSelf->_layer addAnimation:reveal forKey:@"sgr_motionFade"];
        [strongSelf->_player play];
        SGLog(@"playlist motion: replacing cover with %@", file.lastPathComponent);
    });
}

- (void)detach {
    [self clearMotion];
    [_layer removeFromSuperlayer];
    _layer = nil;
}

- (CALayer *)motionLayer {
    return _layer;
}

@end

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionAttach(UIView *hero, UIImageView *picture) {
    if (!hero || !picture || objc_getAssociatedObject(hero, &kMotionControllerKey)) return;
    SGRPlaylistMotionController *controller = [[SGRPlaylistMotionController alloc] initWithHero:hero picture:picture];
    objc_setAssociatedObject(hero, &kMotionControllerKey, controller, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

__attribute__((visibility("default"))) void SGRPlaylistHeroMotionContext(UIView *hero, NSString *playlistURI) {
    SGRPlaylistMotionController *controller = objc_getAssociatedObject(hero, &kMotionControllerKey);
    [controller setPlaylistContext:playlistURI];
}

__attribute__((visibility("default"))) CALayer *SGRPlaylistHeroMotionLayer(UIView *hero) {
    SGRPlaylistMotionController *controller = objc_getAssociatedObject(hero, &kMotionControllerKey);
    return [controller motionLayer];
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
