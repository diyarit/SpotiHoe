#import "SGLog.h"
#import <os/lock.h>

// The diagnostics log kept for Device logs: one rotating file, written off the main thread so a log line
// never blocks the caller. 256 KB keeps roughly the last few thousand lines without growing without bound.
static const NSUInteger kLogLimit = 256 * 1024;
static dispatch_queue_t sg_logQueue;
static const void *sg_logQueueKey = &sg_logQueueKey;

static dispatch_queue_t logQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_logQueue = dispatch_queue_create("spotihoe.diagnostics.log", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(sg_logQueue, sg_logQueueKey, (void *)sg_logQueueKey, NULL);
    });
    return sg_logQueue;
}

static NSURL *logFile(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                          inDomains:NSUserDomainMask].firstObject;
    return [[support URLByAppendingPathComponent:@"SpotiHoe" isDirectory:YES]
            URLByAppendingPathComponent:@"diagnostics.log"];
}

static const NSUInteger kFlushBytes = 16 * 1024;
static NSMutableData *sg_pendingLog;
static BOOL sg_flushScheduled;

static void flushLog(void);

static void scheduleFlush(void) {
    if (sg_flushScheduled) return;
    sg_flushScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), logQueue(), ^{
        sg_flushScheduled = NO;
        flushLog();
    });
}

static void appendLog(NSString *message) {
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    }
    NSString *line = [NSString stringWithFormat:@"%@ [spotihoe] %@\n", [formatter stringFromDate:NSDate.date], message];
    if (!sg_pendingLog) sg_pendingLog = [NSMutableData data];
    [sg_pendingLog appendData:[line dataUsingEncoding:NSUTF8StringEncoding]];
    if (sg_pendingLog.length >= kFlushBytes) flushLog();
    else scheduleFlush();
}

static void flushLog(void) {
    if (!sg_pendingLog.length) return;
    NSData *addition = [sg_pendingLog copy];
    sg_pendingLog = [NSMutableData data];
    NSURL *url = logFile();
    NSError *error = nil;
    if (![NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
                               withIntermediateDirectories:YES attributes:nil error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot create diagnostics directory: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
        return;
    }
    if (![NSFileManager.defaultManager fileExistsAtPath:url.path] &&
        ![NSFileManager.defaultManager createFileAtPath:url.path contents:nil attributes:nil]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot create diagnostics log");
        return;
    }
    NSNumber *size = nil;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot inspect diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
        return;
    }
    if (size.unsignedIntegerValue + addition.length > kLogLimit) {
        NSMutableData *data = [[NSData dataWithContentsOfURL:url options:0 error:&error] mutableCopy];
        if (!data) {
            os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot rotate diagnostics log: %{public}s",
                             error.localizedDescription.UTF8String ?: "unknown error");
            return;
        }
        [data appendData:addition];
        NSUInteger discard = data.length - kLogLimit;
        const uint8_t *bytes = data.bytes;
        while (discard < data.length && bytes[discard] != '\n') discard++;
        if (discard < data.length) {
            discard++;
        } else {
            discard = data.length - kLogLimit;
            while (discard < data.length && (bytes[discard] & 0xC0) == 0x80) discard++;
        }
        [data replaceBytesInRange:NSMakeRange(0, discard) withBytes:NULL length:0];
        if (![data writeToURL:url options:NSDataWritingAtomic error:&error]) {
            os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot save diagnostics log: %{public}s",
                             error.localizedDescription.UTF8String ?: "unknown error");
        }
        return;
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:url.path];
    if (!handle) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot open diagnostics log");
        return;
    }
    [handle seekToEndOfFile];
    if (![handle writeData:addition error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot append diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
    }
    error = nil;
    if (![handle closeAndReturnError:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotihoe] cannot close diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
    }
}

static void persistLog(NSString *line) {
    if (!line.length) return;
    NSString *text = [line copy];
    dispatch_async(logQueue(), ^{ appendLog(text); });
}

__attribute__((visibility("default"))) void SGLogPersist(NSString *line) {
    persistLog(line);
}

NSString *SGLogContents(void) {
    __block NSString *contents = @"";
    dispatch_block_t read = ^{
        flushLog();
        NSError *error = nil;
        NSString *text = [NSString stringWithContentsOfURL:logFile() encoding:NSUTF8StringEncoding error:&error];
        if (text) contents = text;
        else if (error && error.code != NSFileReadNoSuchFileError)
            contents = [NSString stringWithFormat:@"Could not read the diagnostics log: %@", error.localizedDescription];
    };
    dispatch_queue_t queue = logQueue();
    if (dispatch_get_specific(sg_logQueueKey)) read();
    else dispatch_sync(queue, read);
    return contents;
}

#if SG_DRIVER
// The last lines, for the phone driver. They come from any thread, so a lock, never the main queue.
static const NSUInteger kRemembered = 2000;
static os_unfair_lock sg_logLock = OS_UNFAIR_LOCK_INIT;
static NSMutableArray<NSDictionary *> *sg_logLines;
static uint64_t sg_logSeq;

void SGLogRemember(NSString *line) {
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    os_unfair_lock_lock(&sg_logLock);
    if (!sg_logLines) sg_logLines = [NSMutableArray array];
    [sg_logLines addObject:@{@"seq" : @(++sg_logSeq), @"t" : @(now), @"text" : line ?: @""}];
    if (sg_logLines.count > kRemembered) [sg_logLines removeObjectAtIndex:0];
    os_unfair_lock_unlock(&sg_logLock);
    persistLog(line);
}

NSArray<NSDictionary *> *SGLogRecent(uint64_t after) {
    os_unfair_lock_lock(&sg_logLock);
    NSIndexSet *newer = [sg_logLines indexesOfObjectsPassingTest:^BOOL(NSDictionary *entry, NSUInteger i, BOOL *stop) {
        return [entry[@"seq"] unsignedLongLongValue] > after;
    }];
    NSArray<NSDictionary *> *lines = [sg_logLines objectsAtIndexes:newer] ?: @[];
    os_unfair_lock_unlock(&sg_logLock);
    return lines;
}

uint64_t SGLogLastSeq(void) {
    os_unfair_lock_lock(&sg_logLock);
    uint64_t seq = sg_logSeq;
    os_unfair_lock_unlock(&sg_logLock);
    return seq;
}
#endif

// The unified log cuts a message at about 1 KB, so long dumps go out as numbered parts.
void SGLogLong(NSString *tag, NSString *text) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSMutableString *current = [NSMutableString string];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if (current.length && [current lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + [line lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 900) {
            [parts addObject:[current copy]];
            [current setString:@""];
        }
        [current appendFormat:@"%@\n", line];
    }
    if (current.length) [parts addObject:current];
    [parts enumerateObjectsUsingBlock:^(NSString *part, NSUInteger i, BOOL *stop) {
        SGLog(@"%@ %lu/%lu\n%@", tag, (unsigned long)i + 1, (unsigned long)parts.count, part);
    }];
}

BOOL SGLogFirst(NSMutableSet<NSString *> *__strong *logged, NSString *key) {
    if (!*logged) *logged = [NSMutableSet set];
    if ([*logged containsObject:key]) return NO;
    [*logged addObject:key];
    return YES;
}

void SGRequireClasses(NSArray<NSString *> *names) {
    for (NSString *name in names) {
        if (!NSClassFromString(name)) SGLog(@"class %@ not found, its hooks are inactive", name);
    }
}
