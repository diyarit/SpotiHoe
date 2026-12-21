#import <Foundation/Foundation.h>
#import <os/log.h>
#import <dlfcn.h>

// %{public}s so idevicesyslog on the Mac sees the text instead of <private>.
// SGLog.m keeps a bounded diagnostics log on disk (Device logs), and in a driver build (SG_DRIVER=1, FLEX
// builds) also the last lines in memory for Diagnostics/Driver.m. The release path looks SGLogPersist up
// at run time so a harness that compiles a source using SGLog without SGLog.m still links.
#if SG_DRIVER
#define SGLog(fmt, ...) do { \
    NSString *sg_log_line_ = [NSString stringWithFormat:(fmt), ##__VA_ARGS__]; \
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotihoe] %{public}s", sg_log_line_.UTF8String); \
    SGLogRemember(sg_log_line_); \
} while (0)
void SGLogRemember(NSString *line);
// The remembered lines numbered after `after`, oldest first, each {seq, t (seconds since 1970), text}.
NSArray<NSDictionary *> *SGLogRecent(uint64_t after);
uint64_t SGLogLastSeq(void);
#else
static inline void SGLogWrite(NSString *line) {
    static void (*persist)(NSString *);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        void *symbol = NULL;
        if (dladdr((void *)&SGLogWrite, &info) && info.dli_fname) {
            void *handle = dlopen(info.dli_fname, RTLD_NOLOAD | RTLD_LAZY);
            if (handle) symbol = dlsym(handle, "SGLogPersist");
        }
        if (!symbol) symbol = dlsym(RTLD_DEFAULT, "SGLogPersist");
        persist = (void (*)(NSString *))symbol;
    });
    if (persist) persist(line);
}
#define SGLog(fmt, ...) do { \
    NSString *sg_log_line_ = [NSString stringWithFormat:(fmt), ##__VA_ARGS__]; \
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotihoe] %{public}s", sg_log_line_.UTF8String); \
    SGLogWrite(sg_log_line_); \
} while (0)
#endif
// The bounded diagnostics log in Application Support/SpotiHoe/diagnostics.log, old lines rotated out.
NSString *SGLogContents(void);

// Long dumps, split into numbered parts under the unified log's size cap.
void SGLogLong(NSString *tag, NSString *text);
// Main-thread only. Lazily creates the caller-owned set; inserts key and returns YES only the first time.
// Keep a separate set for each independent once-per-message domain.
BOOL SGLogFirst(NSMutableSet<NSString *> *__strong *logged, NSString *key);
// Keep fmt literal at the call site for compiler format checking; evaluate key exactly once.
#define SGLogOnce(logged, key, fmt) do { \
    NSString *sg_once_key_ = (key); \
    if (SGLogFirst((logged), sg_once_key_)) SGLog(fmt, sg_once_key_); \
} while (0)
// Logs every class of the list that this Spotify does not have; a feature calls it from its %ctor.
void SGRequireClasses(NSArray<NSString *> *names);
