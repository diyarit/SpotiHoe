// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
// One renderer per live surface or movie job. Snapshot UIKit/player state on main; the movie
// writer can then render the same pipeline on a serial queue without touching a view or player.
#import "SGShaderPort.h"
#import "SGPortLine.h"
#import <Metal/Metal.h>

typedef struct {
    CGSize size;
    float scale, time, delta, position, duration, rate;
    uint32_t index;
    BOOL playing, reduceMotion, isTablet;
    NSInteger lineCount, focusLine;
    float sinceLine, nextLineIn;
    float bass, mid, treble;
    float tiltX, tiltY, beat, beatPhase, beatCount, bpm, motion;
    float beatConfidence, tapX, tapY, tapAge, tapStreak, tapCount, newTaps;
    float trackSeed, sinceTrackChange, focusX, focusY, focusRadius;
    float margin, anchor, em, timing, inBreak;
    simd_float4 safeArea, gyro;
} SGPortFrame;

SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale);

@interface SGPortRenderer : NSObject
@property (nonatomic, readonly) id<MTLDevice> device;
@property (nonatomic, readonly) NSString *problem;
@property (nonatomic, readonly) BOOL wantsLyrics;
@property (nonatomic, readonly) BOOL wantsWordAtlas;
@property (nonatomic, readonly) BOOL feedback, wantsClip, wantsText;
@property (nonatomic, readonly) BOOL wantsAudio, wantsSound;
@property (nonatomic, copy) NSArray<SGPortLine *> *lines;
@property (nonatomic, strong) id<MTLTexture> clip;
// Optional full-screen drawable behind the controls. Lines stay in their own stage.
@property (nonatomic, strong) id<MTLTexture> backdrop;
@property (nonatomic) CGRect stagePixels;
// Live surfaces reserve before preparing inputs. Cancel a reservation if skipping draw.
- (BOOL)beginFrame;
- (void)cancelFrame;
- (void)takeSound:(const float *)spectrum wave:(const float *)wave;
- (instancetype)initWithShader:(SGPortShader *)shader;
// Mutable feeds are used on main only. A clip receives its own immutable snapshot.
- (void)takeFeed:(SGShaderPortFeed *)feed;
- (void)takeLyrics:(NSString *)line;
// Previous, current, next and following. Player word times are absolute seconds.
- (void)takeLyricRows:(NSArray<NSArray<SGPortWord *> *> *)rows timing:(float)timing;
// Consumes a reservation, or takes one for offscreen use. Commit every non-nil result.
- (id<MTLCommandBuffer>)draw:(SGPortFrame)frame into:(id<MTLTexture>)target opaque:(BOOL)opaque;
// Drops transient offscreen render targets when hidden, backgrounded, or under memory pressure.
- (void)purgeTransientTextures;
@end
