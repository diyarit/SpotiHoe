#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import "SGFillClip.h"
#import "Shared/LyricsBackground/LyricsBackground.h"

static const int32_t kFillFPS = 24;
static const int32_t kFillSeconds = 4;

CGImageRef SGFillClipFrame(CGImageRef cover, CGSize size) {
    if (!cover || !isfinite(size.width) || !isfinite(size.height) || size.width < 1 || size.height < 1) return NULL;
    size_t coverWidth = CGImageGetWidth(cover), coverHeight = CGImageGetHeight(cover);
    size_t width = (size_t)round(size.width), height = (size_t)round(size.height);
    if (!coverWidth || !coverHeight || !width || !height) return NULL;

    CGImageRef backdrop = SGLyricsBackgroundCreate(cover, CGSizeMake(width, height),
        (SGLyricsBackgroundStyle){SGLyricsBackgroundBlur, 0, 34, 0});
    if (!backdrop) return NULL;

    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!colorSpace) {
        CGImageRelease(backdrop);
        return NULL;
    }
    CGContextRef sharpContext = CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    if (!sharpContext) {
        CGColorSpaceRelease(colorSpace);
        CGImageRelease(backdrop);
        return NULL;
    }

    CGFloat scale = MAX((CGFloat)width / (CGFloat)coverWidth, (CGFloat)height / (CGFloat)coverHeight);
    CGSize drawn = CGSizeMake((CGFloat)coverWidth * scale, (CGFloat)coverHeight * scale);
    CGContextDrawImage(sharpContext, CGRectMake((width - drawn.width) / 2, (height - drawn.height) / 2, drawn.width, drawn.height), cover);

    CGFloat components[] = {1, 1, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0};
    CGFloat locations[] = {0, 0.2, 0.8, 1};
    CGGradientRef fade = CGGradientCreateWithColorComponents(colorSpace, components, locations, 4);
    if (fade) {
        CGContextSetBlendMode(sharpContext, kCGBlendModeDestinationIn);
        CGContextDrawLinearGradient(sharpContext, fade, CGPointMake(0, 0), CGPointMake(0, height), 0);
        CGGradientRelease(fade);
    }
    CGImageRef sharp = CGBitmapContextCreateImage(sharpContext);
    CGContextRelease(sharpContext);
    if (!sharp) {
        CGColorSpaceRelease(colorSpace);
        CGImageRelease(backdrop);
        return NULL;
    }

    CGContextRef resultContext = CGBitmapContextCreate(NULL, width, height, 8, width * 4, colorSpace,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!resultContext) {
        CGImageRelease(sharp);
        CGImageRelease(backdrop);
        return NULL;
    }
    CGContextDrawImage(resultContext, CGRectMake(0, 0, width, height), backdrop);
    CGContextDrawImage(resultContext, CGRectMake(0, 0, width, height), sharp);
    CGImageRef frame = CGBitmapContextCreateImage(resultContext);
    CGContextRelease(resultContext);
    CGImageRelease(sharp);
    CGImageRelease(backdrop);
    return frame;
}

BOOL SGFillClipWriteFrame(NSURL *file, CGImageRef frame, CGSize size, BOOL (^current)(void)) {
    if (!file || !frame || !isfinite(size.width) || !isfinite(size.height) || size.width < 1 || size.height < 1) return NO;
    int32_t width = (int32_t)round(size.width), height = (int32_t)round(size.height);
    if (width < 1 || height < 1) return NO;

    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeMPEG4 error:nil];
    if (!writer) {
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(width),
        AVVideoHeightKey: @(height),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @2000000,
                                           AVVideoMaxKeyFrameIntervalKey: @(kFillFPS)},
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width),
            (id)kCVPixelBufferHeightKey: @(height),
        }];
    if (![writer canAddInput:input]) {
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [writer addInput:input];
    if (![writer startWriting]) {
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [writer startSessionAtSourceTime:kCMTimeZero];

    // Static fill cover: one H.264 frame held for kFillSeconds (matches SGLyricsClip's still clips).
    BOOL ok = adaptor.pixelBufferPool != NULL && (!current || current());
    if (ok) @autoreleasepool {
        while (!input.readyForMoreMediaData && writer.status == AVAssetWriterStatusWriting && (!current || current()))
            [NSThread sleepForTimeInterval:0.002];
        CVPixelBufferRef buffer = NULL;
        ok = writer.status == AVAssetWriterStatusWriting && (!current || current())
            && CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buffer) == kCVReturnSuccess;
        if (ok) {
            CVPixelBufferLockBaseAddress(buffer, 0);
            CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGContextRef context = colorSpace ? CGBitmapContextCreate(CVPixelBufferGetBaseAddress(buffer), (size_t)width, (size_t)height,
                8, CVPixelBufferGetBytesPerRow(buffer), colorSpace,
                kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little) : NULL;
            if (colorSpace) CGColorSpaceRelease(colorSpace);
            ok = context != NULL;
            if (context) {
                CGContextDrawImage(context, CGRectMake(0, 0, width, height), frame);
                CGContextRelease(context);
            }
            CVPixelBufferUnlockBaseAddress(buffer, 0);
            if (ok) ok = [adaptor appendPixelBuffer:buffer withPresentationTime:kCMTimeZero];
            CVPixelBufferRelease(buffer);
        }
    }
    if (!ok) {
        [writer cancelWriting];
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(kFillSeconds, 1)];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(finished); }];
    dispatch_semaphore_wait(finished, DISPATCH_TIME_FOREVER);
    if (writer.status != AVAssetWriterStatusCompleted || (current && !current())) {
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}
