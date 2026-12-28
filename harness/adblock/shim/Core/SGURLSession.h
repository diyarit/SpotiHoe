// AVFoundation's aggregate download tasks inherit NSURLSessionTask but throw from its request getters.
// Ported from PwEevee Core/SGURLSession.h (GPL-3.0).
#import <Foundation/Foundation.h>

static inline NSURLRequest *SGURLSessionTaskRequest(NSURLSessionTask *task, BOOL original) {
    if (!task) return nil;
    Class asset = NSClassFromString(@"AVAssetDownloadTask");
    Class aggregate = NSClassFromString(@"AVAggregateAssetDownloadTask");
    if ((asset && [task isKindOfClass:asset]) ||
        (aggregate && [task isKindOfClass:aggregate])) return nil;
    @try {
        return original ? task.originalRequest : task.currentRequest;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static inline NSURL *SGURLSessionTaskURL(NSURLSessionTask *task) {
    return SGURLSessionTaskRequest(task, NO).URL ?: SGURLSessionTaskRequest(task, YES).URL;
}
