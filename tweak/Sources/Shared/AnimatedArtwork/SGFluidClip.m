#import <AVFoundation/AVFoundation.h>
#import <CoreImage/CoreImage.h>
#import <math.h>
#import "SGFluidClip.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"

static const struct { CGFloat side, x, y, opacity, angle; } kCopy[] = {
    {2.2, 0.25, 0.20, 1.0, 0.0},
    {2.0, 0.80, 0.35, 0.7, 1.1},
    {2.4, 0.30, 0.75, 0.7, 2.3},
    {1.8, 0.70, 0.85, 0.7, 4.0},
};
static const CGFloat kSway = 0.35, kDrift = 0.06;
static const CGFloat kBlurSide = 128, kBlurRadius = 10, kSaturation = 1.5, kBrightness = -0.08, kFieldScale = 0.125;
static const CGFloat kShadeFrom = 0.55, kShadeAlpha = 0.45;
static const CGFloat kCoverY = 0.45, kCoverRadius = 0.035, kShadowBlur = 0.08;
static const int32_t kLoopSeconds = 6, kFPS = 10;
enum { kCopies = sizeof(kCopy) / sizeof(kCopy[0]) };

typedef struct {
    CGImageRef blurred, cover;
    CGContextRef field;
    CGSize fieldSize;
    CGGradientRef shade;
} Parts;

CGSize SGFluidClipSize(CGFloat pixels) {
    return SGLyricsClipSize(MIN(pixels, SGFluidClipMaxWidthPixels));
}

static CGColorSpaceRef sRGBSpace(void) {
    static CGColorSpaceRef space;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); });
    return space;
}

static CGContextRef newContext(CGSize size, void *data, size_t bytesPerRow) {
    CGColorSpaceRef space = sRGBSpace();
    if (!space) return NULL;
    return CGBitmapContextCreate(data, (size_t)size.width, (size_t)size.height, 8, bytesPerRow, space,
                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
}

static CGImageRef newBlurred(CGImageRef cover) {
    if (!cover || !CGImageGetWidth(cover) || !CGImageGetHeight(cover)) return NULL;
    static CIContext *renderer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ renderer = [CIContext contextWithOptions:@{kCIContextUseSoftwareRenderer: @YES}]; });
    if (!renderer) return NULL;
    CIImage *input = [CIImage imageWithCGImage:cover];
    CGFloat maxSide = MAX(input.extent.size.width, input.extent.size.height);
    if (!isfinite(maxSide) || maxSide <= 0) return NULL;
    CGFloat scale = kBlurSide / maxSide;
    input = [input imageByApplyingTransform:CGAffineTransformMakeScale(scale, scale)];
    CGRect extent = input.extent;
    CIImage *output = [[[input imageByClampingToExtent]
        imageByApplyingFilter:@"CIGaussianBlur" withInputParameters:@{kCIInputRadiusKey: @(kBlurRadius)}]
        imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @(kSaturation), kCIInputBrightnessKey: @(kBrightness)}];
    return [renderer createCGImage:[output imageByCroppingToRect:extent] fromRect:extent];
}

static CGRect coverFrame(CGSize size, CGFloat coverScale) {
    CGFloat side = round(size.width * coverScale), margin = ceil(side * kShadowBlur * 1.5);
    CGFloat x = round((size.width - side) / 2), top = round(size.height * kCoverY - side / 2);
    return CGRectMake(x - margin, size.height - top - side - margin, side + 2 * margin, side + 2 * margin);
}

static CGImageRef newCover(CGImageRef cover, CGSize size, CGFloat coverScale) {
    CGRect frame = coverFrame(size, coverScale);
    CGFloat side = round(size.width * coverScale), margin = (frame.size.width - side) / 2;
    CGContextRef context = newContext(frame.size, NULL, 0);
    if (!context) return NULL;
    CGRect picture = CGRectMake(margin, margin, side, side);
    CGPathRef rounded = CGPathCreateWithRoundedRect(picture, side * kCoverRadius, side * kCoverRadius, NULL);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!rounded || !space) {
        if (rounded) CGPathRelease(rounded);
        if (space) CGColorSpaceRelease(space);
        CGContextRelease(context);
        return NULL;
    }
    CGFloat shade[] = {0, 0, 0, 0.5};
    CGColorRef shadow = CGColorCreate(space, shade);
    if (!shadow) {
        CGPathRelease(rounded);
        CGColorSpaceRelease(space);
        CGContextRelease(context);
        return NULL;
    }
    CGContextSaveGState(context);
    CGContextSetShadowWithColor(context, CGSizeMake(0, -side * 0.02), side * kShadowBlur, shadow);
    CGContextAddPath(context, rounded);
    CGContextSetRGBFillColor(context, 0, 0, 0, 1);
    CGContextFillPath(context);
    CGContextRestoreGState(context);
    CGContextAddPath(context, rounded);
    CGContextClip(context);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGFloat width = CGImageGetWidth(cover), height = CGImageGetHeight(cover);
    CGFloat scale = MAX(side / MAX(width, 1), side / MAX(height, 1));
    CGContextDrawImage(context, CGRectMake(margin + (side - width * scale) / 2, margin + (side - height * scale) / 2,
                                           width * scale, height * scale), cover);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGPathRelease(rounded);
    CGColorRelease(shadow);
    CGColorSpaceRelease(space);
    return image;
}

static Parts makeParts(CGImageRef cover, CGSize size, CGFloat coverScale) {
    Parts parts = {0};
    parts.blurred = newBlurred(cover);
    parts.cover = newCover(cover, size, coverScale);
    parts.fieldSize = CGSizeMake(ceil(size.width * kFieldScale), ceil(size.height * kFieldScale));
    parts.field = newContext(parts.fieldSize, NULL, 0);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (space) {
        CGFloat colors[] = {0, 0, 0, 0, 0, 0, 0, kShadeAlpha}, locations[] = {0, 1};
        parts.shade = CGGradientCreateWithColorComponents(space, colors, locations, 2);
        CGColorSpaceRelease(space);
    }
    return parts;
}

static void freeParts(Parts parts) {
    if (parts.blurred) CGImageRelease(parts.blurred);
    if (parts.cover) CGImageRelease(parts.cover);
    if (parts.field) CGContextRelease(parts.field);
    if (parts.shade) CGGradientRelease(parts.shade);
}

static void drawFrame(CGContextRef context, Parts parts, CGSize size, CGFloat coverScale, double phase) {
    CGContextRef field = parts.field;
    CGSize small = parts.fieldSize;
    CGFloat longer = MAX(small.width, small.height);
    CGContextSetRGBFillColor(field, 0, 0, 0, 1);
    CGContextFillRect(field, (CGRect){CGPointZero, small});
    CGContextSetInterpolationQuality(field, kCGInterpolationMedium);
    for (int i = 0; i < kCopies; i++) {
        double turn = 2 * M_PI * phase + i * M_PI_2;
        CGFloat side = longer * kCopy[i].side;
        CGFloat x = small.width * (kCopy[i].x + kDrift * cos(turn));
        CGFloat y = small.height * (1 - kCopy[i].y + kDrift * sin(turn));
        CGContextSaveGState(field);
        CGContextSetAlpha(field, kCopy[i].opacity);
        CGContextTranslateCTM(field, x, y);
        CGContextRotateCTM(field, kCopy[i].angle + (i % 2 ? -kSway : kSway) * sin(turn));
        CGContextDrawImage(field, CGRectMake(-side / 2, -side / 2, side, side), parts.blurred);
        CGContextRestoreGState(field);
    }
    if (parts.shade)
        CGContextDrawLinearGradient(field, parts.shade, CGPointMake(0, small.height * (1 - kShadeFrom)), CGPointZero,
                                    kCGGradientDrawsAfterEndLocation);
    CGImageRef drawn = CGBitmapContextCreateImage(field);
    if (drawn) {
        // The field is an 8x downsampled Gaussian blur; bilinear upscale looks identical and avoids Lanczos CPU burn.
        CGContextSetInterpolationQuality(context, kCGInterpolationLow);
        CGContextDrawImage(context, (CGRect){CGPointZero, size}, drawn);
        CGImageRelease(drawn);
    }
    CGContextDrawImage(context, coverFrame(size, coverScale), parts.cover);
}

CGImageRef SGFluidClipFrameWithCoverScale(CGImageRef cover, CGSize size, CGFloat coverScale) {
    if (!cover || size.width < 1 || size.height < 1) return NULL;
    coverScale = MIN(MAX(coverScale, 0.2), 0.9);
    Parts parts = makeParts(cover, size, coverScale);
    if (!parts.blurred || !parts.cover || !parts.field) {
        freeParts(parts);
        return NULL;
    }
    CGContextRef context = newContext(size, NULL, 0);
    if (!context) {
        freeParts(parts);
        return NULL;
    }
    drawFrame(context, parts, size, coverScale, 0);
    CGImageRef frame = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    freeParts(parts);
    return frame;
}

BOOL SGFluidClipWriteWithCoverScale(NSURL *file, CGImageRef cover, CGSize size, CGFloat coverScale, BOOL (^current)(void)) {
    if (!file || !cover || size.width < 1 || size.height < 1) return NO;
    coverScale = MIN(MAX(coverScale, 0.2), 0.9);
    Parts parts = makeParts(cover, size, coverScale);
    if (!parts.blurred || !parts.cover || !parts.field) {
        freeParts(parts);
        return NO;
    }
    NSURL *partial = [file URLByAppendingPathExtension:@"partial"];
    [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:partial fileType:AVFileTypeMPEG4 error:nil];
    if (!writer) {
        freeParts(parts);
        return NO;
    }
    NSProcessInfo *process = NSProcessInfo.processInfo;
    BOOL constrained = process.thermalState >= NSProcessInfoThermalStateFair || process.lowPowerModeEnabled;
    int32_t width = (int32_t)round(size.width), height = (int32_t)round(size.height);
    int32_t frames = constrained ? 1 : kLoopSeconds * kFPS;
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264,
        AVVideoWidthKey: @(width),
        AVVideoHeightKey: @(height),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @2000000, AVVideoMaxKeyFrameIntervalKey: @(kFPS)},
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(width),
            (id)kCVPixelBufferHeightKey: @(height),
        }];
    if (![writer canAddInput:input]) {
        freeParts(parts);
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [writer addInput:input];
    if (![writer startWriting]) {
        freeParts(parts);
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [writer startSessionAtSourceTime:kCMTimeZero];
    BOOL ok = adaptor.pixelBufferPool != NULL && (!current || current());
    for (int32_t index = 0; index < frames && ok; index++) @autoreleasepool {
        while (!input.readyForMoreMediaData && writer.status == AVAssetWriterStatusWriting && (!current || current()))
            [NSThread sleepForTimeInterval:0.01];
        CVPixelBufferRef buffer = NULL;
        ok = writer.status == AVAssetWriterStatusWriting && (!current || current())
            && CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &buffer) == kCVReturnSuccess;
        if (!ok) break;
        CVPixelBufferLockBaseAddress(buffer, 0);
        CGContextRef context = newContext(size, CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer));
        ok = context != NULL && (!current || current());
        if (context) drawFrame(context, parts, size, coverScale, (double)index / frames);
        if (context) CGContextRelease(context);
        CVPixelBufferUnlockBaseAddress(buffer, 0);
        if (ok) ok = [adaptor appendPixelBuffer:buffer withPresentationTime:CMTimeMake(index, kFPS)];
        CVPixelBufferRelease(buffer);
    }
    freeParts(parts);
    if (!ok) {
        [writer cancelWriting];
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(kLoopSeconds, 1)];
    dispatch_semaphore_t written = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(written); }];
    dispatch_semaphore_wait(written, DISPATCH_TIME_FOREVER);
    if (writer.status != AVAssetWriterStatusCompleted || (current && !current())) {
        [NSFileManager.defaultManager removeItemAtURL:partial error:nil];
        return NO;
    }
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    return [NSFileManager.defaultManager moveItemAtURL:partial toURL:file error:nil];
}

CGImageRef SGFluidClipFrame(CGImageRef cover, CGSize size) {
    if (!cover) return NULL;
    return SGLyricsClipFrame(cover, nil, nil, nil, size);
}

BOOL SGFluidClipWrite(NSURL *file, CGImageRef cover, CGSize size, BOOL (^current)(void)) {
    if (!cover) return NO;
    return SGLyricsClipWriteBackdrop(file, cover, size, SGFluidClipFPS, current);
}
