#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

static const int32_t SGFluidClipFPS = 30;
static const CGFloat SGFluidClipMaxWidthPixels = 576;

// Legacy lyric-free backdrop clip API.
CGSize SGFluidClipSize(CGFloat pixels);
CGImageRef SGFluidClipFrame(CGImageRef cover, CGSize size) CF_RETURNS_RETAINED;
BOOL SGFluidClipWrite(NSURL *file, CGImageRef cover, CGSize size, BOOL (^current)(void));
// A cover over a slowly drifting field of blurred copies, with a configurable cover scale.
CGImageRef SGFluidClipFrameWithCoverScale(CGImageRef cover, CGSize size, CGFloat coverScale) CF_RETURNS_RETAINED;
BOOL SGFluidClipWriteWithCoverScale(NSURL *file, CGImageRef cover, CGSize size, CGFloat coverScale, BOOL (^current)(void));
