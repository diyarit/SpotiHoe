// Runtime bridge to the bundled Pixie companion (SpotifyAudioProbe.dylib). The tweak never links it: every
// entry point is looked up with dlsym or ObjC runtime lookup, so a build without Pixie reports unavailable.
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Pixie/PixieDownloads.h"
#import "Shared/Player/PlayerState.h"
#import "Downloads.h"

NSNotificationName const SGDownloadsDidChangeNotification = @"spotihoe.downloads.changed";

static void *SGDownloadsSymbol(const char *name) {
    return dlsym(RTLD_DEFAULT, name);
}

static Class SGDownloadsActionsClass(void) {
    Class cls = NSClassFromString(@"SAPSettingsActions");
    return cls;
}

BOOL SGDownloadsAvailable(void) {
    return SGDownloadsSymbol("SAPDownloadCurrentTrack") != NULL || SGDownloadsActionsClass() != nil;
}

BOOL SGDownloadsReloadEngine(void) {
    if (SGDownloadsAvailable()) return YES;
    BOOL loaded = SGPixieReloadEngine();
    if (loaded) [NSNotificationCenter.defaultCenter postNotificationName:SGDownloadsDidChangeNotification object:nil];
    return loaded;
}

static id SGDownloadsAction(const char *selectorName) {
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName(selectorName);
    if (!cls || ![cls respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)((id)cls, selector);
}

BOOL SGDownloadsActive(void) {
    BOOL (*fn)(void) = SGDownloadsSymbol("SAPTrackDownloadActive");
    if (fn) return fn() ? YES : NO;
    NSDictionary *snapshot = SGDownloadsAction("snapshot");
    return [snapshot isKindOfClass:NSDictionary.class] ? [snapshot[@"download_active"] boolValue] : NO;
}

NSString *SGDownloadsSummary(void) {
    NSString * (*fn)(void) = SGDownloadsSymbol("SAPTrackDownloadSummary");
    if (fn) {
        NSString *summary = fn();
        if (summary.length) return summary;
    }
    return SGL(@"settings.downloads.summary.idle", @"No download started");
}

NSString *SGDownloadsEngineVersion(void) {
    NSDictionary *(*report)(void) = SGDownloadsSymbol("SAPTrackDownloadReport");
    id value = report ? report()[@"pixie_build"] : nil;
    if ([value isKindOfClass:NSString.class] && [value length]) return value;
    BOOL (*backupPatched)(void) = SGDownloadsSymbol("SAPOfflineBackupPatched");
    if (backupPatched && backupPatched()) return @"Pixie 1.5";
    return SGDownloadsAvailable() ? @"Pixie 1.4" : nil;
}

NSString *SGDownloadsUnavailableReason(void) {
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"?";
    return [NSString stringWithFormat:SGL(@"settings.downloads.unavailable.reason", @"The Pixie companion (SpotifyAudioProbe.dylib) is missing or could not load for Spotify %@. Install an IPA built with Pixie, or tap Reload downloads engine."), version];
}

static void SGDownloadsSyncPlayer(void) {
    void (*reg)(id, id) = SGDownloadsSymbol("SAPRegisterCurrentPlayer");
    if (reg) reg(SGPlayer() ?: SGPlayerInstance(), SGPlayerState());
}

void SGDownloadsDownloadCurrentTrack(void) {
    SGDownloadsSyncPlayer();
    void (*fn)(void (^)(NSString *)) = SGDownloadsSymbol("SAPDownloadCurrentTrack");
    if (fn) {
        Class cls = SGDownloadsActionsClass();
        SEL perform = sel_registerName("perform:");
        if (cls && [cls respondsToSelector:perform]) {
            ((void (*)(id, SEL, NSInteger))objc_msgSend)((id)cls, perform, 0);
            return;
        }
        fn(^(NSString *text) { if (text.length) SGLog(@"downloads: %@", text); });
    }
}

void SGDownloadsDownloadCurrentAlbum(void) {
    SGDownloadsSyncPlayer();
    Class cls = SGDownloadsActionsClass();
    SEL perform = sel_registerName("perform:");
    if (cls && [cls respondsToSelector:perform]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)((id)cls, perform, 10);
        return;
    }
    void (*fn)(void (^)(NSString *)) = SGDownloadsSymbol("SAPDownloadCurrentAlbum");
    if (fn) fn(^(NSString *text) { if (text.length) SGLog(@"downloads: %@", text); });
}

void SGDownloadsCheckCurrentTrack(void) {
    SGDownloadsSyncPlayer();
    Class cls = SGDownloadsActionsClass();
    SEL perform = sel_registerName("perform:");
    if (cls && [cls respondsToSelector:perform]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)((id)cls, perform, 1);
        return;
    }
    void (*fn)(void (^)(NSString *)) = SGDownloadsSymbol("SAPVerifyCurrentTrack");
    if (fn) fn(^(NSString *text) { if (text.length) SGLog(@"downloads: %@", text); });
}

void SGDownloadsCancelDownload(void) {
    void (*fn)(void) = SGDownloadsSymbol("SAPCancelTrackDownload");
    if (fn) fn();
    [NSNotificationCenter.defaultCenter postNotificationName:SGDownloadsDidChangeNotification object:nil];
}

BOOL SGDownloadsDiagnosticsEnabled(void) {
    bool (*fn)(void) = SGDownloadsSymbol("SAPDiagnosticsEnabled");
    if (fn) return fn();
    NSDictionary *snapshot = SGDownloadsAction("snapshot");
    return [snapshot isKindOfClass:NSDictionary.class] ? [snapshot[@"diagnostics_enabled"] boolValue] : NO;
}

void SGDownloadsSetDiagnosticsEnabled(BOOL enabled) {
    void (*fn)(bool) = SGDownloadsSymbol("SAPDiagnosticsSetEnabled");
    if (fn) fn(enabled ? true : false);
    [NSNotificationCenter.defaultCenter postNotificationName:SGDownloadsDidChangeNotification object:nil];
}

void SGDownloadsSendLog(void) {
    Class cls = SGDownloadsActionsClass();
    SEL perform = sel_registerName("perform:");
    if (cls && [cls respondsToSelector:perform]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)((id)cls, perform, 11);
        return;
    }
    NSDictionary *(*report)(void) = SGDownloadsSymbol("SAPTrackDownloadReport");
    void (*send)(NSDictionary *, void (^)(NSURL *, NSError *)) = SGDownloadsSymbol("SAPExportSupportLog");
    if (send && report) send(report(), ^(NSURL *url, NSError *error) {
        (void)error;
        if (!url) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            UIViewController *top = SGTopController();
            if (!top || top.presentedViewController) return;
            UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            sheet.popoverPresentationController.sourceView = top.view;
            sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 1, 1);
            [top presentViewController:sheet animated:YES completion:nil];
        });
    });
}

void SGDownloadsResetLog(void) {
    Class cls = SGDownloadsActionsClass();
    SEL perform = sel_registerName("perform:");
    if (cls && [cls respondsToSelector:perform]) {
        ((void (*)(id, SEL, NSInteger))objc_msgSend)((id)cls, perform, 5);
    }
}

void SGDownloadsRefreshJournal(void) {
    void (*fn)(NSString *) = SGDownloadsSymbol("SAPJournalRefresh");
    if (fn) fn(@"downloads_page");
}

NSDictionary *SGDownloadsSnapshot(void) {
    id snapshot = SGDownloadsAction("snapshot");
    if ([snapshot isKindOfClass:NSDictionary.class]) return snapshot;
    NSString * (*summary)(void) = SGDownloadsSymbol("SAPTrackDownloadSummary");
    NSDictionary *(*mode)(void) = SGDownloadsSymbol("SAPKeyRequestModeReport");
    return @{
        @"diagnostics_enabled": @(SGDownloadsDiagnosticsEnabled()),
        @"download_active": @(SGDownloadsActive()),
        @"download_summary": summary ? summary() ?: @"" : @"",
        @"key_request_mode": mode ? mode() ?: @{} : @{},
        @"journal_summary": @"",
    };
}

NSString *SGDownloadsCompatibilityText(NSDictionary *report) {
    NSString * (*fn)(NSDictionary *) = SGDownloadsSymbol("SAPDownloadCompatibilityText");
    if (fn && report) return fn(report);
    return report.description ?: @"No data";
}

void SGDownloadsRefreshCompatibility(void (^completion)(NSDictionary *report)) {
    void (*fn)(void (^)(NSDictionary *)) = SGDownloadsSymbol("SAPRefreshDownloadCompatibility");
    if (fn) { fn(completion); return; }
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("refreshDownloadCompatibility:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, void (^)(NSDictionary *)))objc_msgSend)((id)cls, selector, completion);
        return;
    }
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(@{}); });
}

void SGDownloadsPreviewSlots(void (^completion)(NSDictionary *plan, NSString *error)) {
    void (*fn)(void (^)(NSDictionary *, NSString *)) = SGDownloadsSymbol("SAPPreviewOfflineDeviceSlots");
    if (fn) { fn(completion); return; }
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("previewOfflineDeviceSlots:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, void (^)(NSDictionary *, NSString *)))objc_msgSend)((id)cls, selector, completion);
        return;
    }
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, @"The downloads engine is unavailable."); });
}

void SGDownloadsReleaseSlots(NSString *planID, NSArray *cacheIDs, void (^completion)(NSDictionary *result, NSString *error)) {
    void (*fn)(NSString *, NSArray *, void (^)(NSDictionary *, NSString *)) = SGDownloadsSymbol("SAPReleaseOfflineDeviceSlots");
    if (fn) { fn(planID, cacheIDs, completion); return; }
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("releaseOfflineDeviceSlots:cacheIDs:completion:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, NSString *, NSArray *, void (^)(NSDictionary *, NSString *)))objc_msgSend)((id)cls, selector, planID, cacheIDs, completion);
        return;
    }
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, @"The downloads engine is unavailable."); });
}

void SGDownloadsEnableOffline(void (^completion)(NSDictionary *result, NSString *error)) {
    void (*fn)(void (^)(NSDictionary *, NSString *)) = SGDownloadsSymbol("SAPEnableOfflineOnCurrentDevice");
    if (fn) { fn(completion); return; }
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("enableOfflineOnCurrentDevice:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, void (^)(NSDictionary *, NSString *)))objc_msgSend)((id)cls, selector, completion);
        return;
    }
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, @"The downloads engine is unavailable."); });
}

void SGDownloadsRestoreKeyMode(void (^completion)(BOOL changed, NSString *reason)) {
    void (*fn)(NSInteger, void (^)(BOOL, NSString *)) = SGDownloadsSymbol("SAPSetKeyRequestMode");
    if (fn) { fn(0, completion); return; }
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("setKeyRequestMode:completion:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, NSInteger, void (^)(BOOL, NSString *)))objc_msgSend)((id)cls, selector, 0, completion);
        return;
    }
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(NO, @"The downloads engine is unavailable."); });
}

void SGDownloadsLoadDetails(BOOL journal, void (^completion)(NSDictionary *value)) {
    Class cls = SGDownloadsActionsClass();
    SEL selector = sel_registerName("loadDetails:completion:");
    if (cls && [cls respondsToSelector:selector]) {
        ((void (*)(id, SEL, BOOL, void (^)(NSDictionary *)))objc_msgSend)((id)cls, selector, journal, completion);
        return;
    }
    NSString * (*summary)(void) = SGDownloadsSymbol("SAPJournalSummaryText");
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{
        completion(@{@"journal_summary": summary ? summary() ?: @"" : @""});
    });
}

BOOL SGDownloadsHasOfflineLibrary(void) {
    return SGDownloadsSymbol("SAPShowOfflineLibrary") != NULL;
}

void SGDownloadsOpenOfflineLibrary(UIViewController *presenter) {
    void (*fn)(UIViewController *) = SGDownloadsSymbol("SAPShowOfflineLibrary");
    if (fn && presenter) fn(presenter);
}

BOOL SGDownloadsAutoLikeEnabled(void) {
    BOOL (*fn)(void) = SGDownloadsSymbol("SAPAutoLikeDownloadsEnabled");
    return fn ? fn() : NO;
}

void SGDownloadsSetAutoLikeEnabled(BOOL enabled) {
    void (*fn)(BOOL) = SGDownloadsSymbol("SAPSetAutoLikeDownloadsEnabled");
    if (fn) fn(enabled);
}

NSString *SGDownloadsExportFormat(void) {
    return [[NSUserDefaults.standardUserDefaults stringForKey:@"PixieExportFormat"] isEqualToString:@"ogg"] ? @"ogg" : @"m4a";
}

void SGDownloadsSetExportFormat(NSString *format) {
    [NSUserDefaults.standardUserDefaults setObject:[format isEqualToString:@"ogg"] ? @"ogg" : @"m4a" forKey:@"PixieExportFormat"];
}
