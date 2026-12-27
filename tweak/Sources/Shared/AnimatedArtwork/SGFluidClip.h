#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

// The cover stays fixed over a slowly drifting field of blurred copies.
CGSize SGFluidClipSize(CGFloat pixels);
CGImageRef SGFluidClipFrame(CGImageRef cover, CGSize size, CGFloat coverScale) CF_RETURNS_RETAINED;
BOOL SGFluidClipWrite(NSURL *file, CGImageRef cover, CGSize size, CGFloat coverScale, BOOL (^current)(void));
