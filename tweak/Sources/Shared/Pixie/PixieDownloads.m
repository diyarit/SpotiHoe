// Ported from Vitrine (GPL-3.0), Shared/Pixie/PixieDownloads.m. Adapted to SpotiHoe's NativeDownloads exports.
#import <dlfcn.h>
#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Shared/Lossless/SLDownloadToast.h"
#import "PixieDownloads.h"

typedef void (*SGPixieTrackDownloader)(NSString *, NSString *, void (^)(NSString *));
typedef void (*SGPixieStateReader)(NSString *, void (^)(NSInteger));

BOOL SGPixieReloadEngine(void) {
    if (dlsym(RTLD_DEFAULT, "SAPDownloadTrack")) return YES;
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSURL *frameworks = NSBundle.mainBundle.privateFrameworksURL;
    if (frameworks) [paths addObject:[frameworks URLByAppendingPathComponent:@"SpotifyAudioProbe.dylib"].path];
    [paths addObject:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/SpotifyAudioProbe.dylib"]];
    [paths addObject:@"@rpath/SpotifyAudioProbe.dylib"];
    for (NSString *path in paths) {
        if (!path.length || !dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL)) continue;
        if (dlsym(RTLD_DEFAULT, "SAPDownloadTrack")) {
            SGLog(@"pixie: companion loaded from %@", path);
            return YES;
        }
    }
    return NO;
}

static void registerRemoteDownloadFlags(void) {
    static BOOL registered;
    if (registered) return;
    registered = YES;
    // Pixie's own Manage downloads screen and device list need these Spotify flags.
    SGRegisterFlagForcer(NO, ^id(NSString *key) {
        return [key isEqualToString:@"ios-feature-remotedownloads-ui.enable_remote_downloads"] ||
               [key isEqualToString:@"ios-feature-remotedownloads-offline2.enable_manager"] ||
               [key isEqualToString:@"ios-feature-remotedownloads-offline2.enable_all_devices"] ? @YES : nil;
    }, nil);
}

static SGPixieTrackDownloader downloader(void) {
    static SGPixieTrackDownloader download;
    // A signer can drop the load command. Reload downloads engine maps the companion later, so a
    // miss is looked up again instead of staying cached for the rest of the launch.
    if (!download) {
        SGPixieReloadEngine();
        download = dlsym(RTLD_DEFAULT, "SAPDownloadTrack");
        if (download) registerRemoteDownloadFlags();
    }
    return download;
}

typedef void (*SGPixieArtistPicker)(NSString *, NSString *, UIViewController *);
static SGPixieArtistPicker artistPicker(void) {
    static SGPixieArtistPicker show;
    if (!show) show = dlsym(RTLD_DEFAULT, "SAPShowArtistDownloads");
    return show;
}

BOOL SGPixieCanShowArtistDownloads(void) {
    return artistPicker() != NULL;
}

void SGPixieShowArtistDownloads(NSString *uri, NSString *name, UIViewController *presenter) {
    SGPixieArtistPicker show = artistPicker();
    if (show) show(uri, name, presenter);
}

// With Pixie in the IPA, Spotify's own Manage downloads screen and its list of devices. An override from the
// All flags page still wins. dyld maps every image before running initializers, so Pixie is found here.
// A late reload registers the same flags from downloader().
__attribute__((constructor)) static void forceRemoteDownloads(void) {
    if (!downloader()) return;
}

BOOL SGPixieCanDownloadTrack(NSString *uri) {
    return downloader() && [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:track:"];
}

void SGPixieDownloadTrack(NSString *uri, NSString *title) {
    if (!SGPixieCanDownloadTrack(uri)) return;
    // Pixie reports progress and the final line through its message block from its worker; copy the strings
    // before hopping to main so nothing depends on the caller's lifetime, then show each in the mod's toast.
    NSString *name = [title isKindOfClass:NSString.class] ? [title copy] : nil;
    downloader()(uri, title, ^(NSString *message) {
        NSString *text = [message isKindOfClass:NSString.class] ? [message copy] : nil;
        if (!text.length) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [SLDownloadToast showNoticeWithTitle:(name.length ? name : SGL(@"common.download", @"Download")) message:text failed:NO tap:nil];
        });
    });
}

void SGPixieReadTrackState(NSString *uri, NSTimeInterval timeout, void (^done)(SGPixieTrackState state)) {
    static SGPixieStateReader read;
    if (!read) read = dlsym(RTLD_DEFAULT, "SAPReadTrackOfflineState");
    if (!read || !SGPixieCanDownloadTrack(uri)) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(SGPixieTrackUnknown); });
        return;
    }
    __block BOOL answered = NO;
    void (^answer)(SGPixieTrackState) = ^(SGPixieTrackState state) {
        if (answered) return;
        answered = YES;
        done(state);
    };
    // Pixie's read gives up only after 8 s; a menu cannot wait that long.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        answer(SGPixieTrackUnknown);
    });
    // Spotify's codes, as Pixie's header lists them.
    read(uri, ^(NSInteger code) {
        // Legacy Offline state codes: 0 none, 1 waiting, 2 downloading, 3 downloaded, 4 error.
        answer(code < 0 ? SGPixieTrackUnknown : code == 3 ? SGPixieTrackDownloaded
             : (code == 1 || code == 2) ? SGPixieTrackDownloading : SGPixieTrackNotDownloaded);
    });
}
