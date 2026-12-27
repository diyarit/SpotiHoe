#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

CGImageRef SGFillClipFrame(CGImageRef cover, CGSize size) CF_RETURNS_RETAINED;
BOOL SGFillClipWriteFrame(NSURL *file, CGImageRef frame, CGSize size, BOOL (^current)(void));
