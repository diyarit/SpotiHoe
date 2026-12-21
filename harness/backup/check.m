#import <UIKit/UIKit.h>
#import <sys/stat.h>
static NSString *exportDirectory;
static NSUInteger restartCount;
static void recordRestart(void) { restartCount++; }
#define NSTemporaryDirectory() exportDirectory
#define SGRestartSpotify recordRestart
#import "App/About/Backup.m"
#import "App/About/AboutSettings.m"
#undef SGRestartSpotify
#undef NSTemporaryDirectory
#import "../harness-fail.h"
#import "Redesigned/Navbar/Navbar.h"
#import "flag-conversions.inc"
#import "mod-state.inc"
static id oldOverride;
void SGAutoMixApply(BOOL on) {}
void SGLosslessLowerQuality(BOOL lower) {}
id SGForcedFlagValue(NSString *key) { return oldOverride; }
SGFlagCatalog SGGetFlagCatalog(void) {
    static const SGFlagDef fixture[] = {{"bad", SGFlagBool, 0, 0, 1}};
    return (SGFlagCatalog){fixture, 1};
}

@interface ExportPresenter : UIViewController
@property UIViewController *last;
@end
@implementation ExportPresenter
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.last = controller;
}
@end
static ExportPresenter *owner;
UIViewController *SGTopController(void) { return owner; }

// Model UIKit forwarding presentation from a pushed page to its navigation controller.
@interface ImportNavigation : UINavigationController
@property (nonatomic, strong) UIViewController *modal;
@end
@implementation ImportNavigation
- (UIViewController *)presentedViewController { return self.modal; }
@end

@interface ImportPresenter : UIViewController <UIAdaptivePresentationControllerDelegate>
@property (nonatomic) BOOL suppliesPresentationDelegate;
@property (nonatomic) NSUInteger alertPresentations;
@property (nonatomic, copy) void (^attach)(void);
@end
@implementation ImportPresenter
- (UIViewController *)presentedViewController { return nil; }
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if (self.suppliesPresentationDelegate && [controller isKindOfClass:UIDocumentPickerViewController.class]) {
        controller.presentationController.delegate = self;
    }
    if ([controller isKindOfClass:UIAlertController.class]) self.alertPresentations++;
    HARNESS_CHECK(!self.attach);
    ImportNavigation *nav = (ImportNavigation *)self.navigationController;
    self.attach = ^{
        nav.modal = controller;
        if (completion) completion();
    };
}
- (void)attachModal {
    HARNESS_CHECK(self.attach != nil);
    self.attach();
    self.attach = nil;
}
@end

@interface AbandoningPresenter : ImportPresenter
@property (nonatomic, weak) UIView *settingsView;
@end
@implementation AbandoningPresenter
- (UIView *)viewIfLoaded { return self.settingsView; }
@end

@interface DismissingPicker : UIDocumentPickerViewController
@property (nonatomic) BOOL remotelyDismissing;
@property (nonatomic) NSUInteger dismissalCalls;
@property (nonatomic) NSUInteger statusReads;
@end
@implementation DismissingPicker
- (BOOL)isBeingDismissed {
    self.statusReads++;
    return self.remotelyDismissing;
}
- (id<UIViewControllerTransitionCoordinator>)transitionCoordinator { return nil; }
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    self.dismissalCalls++;
}
@end

static void waitForPickerStatusRead(DismissingPicker *picker) {
    NSUInteger reads = picker.statusReads;
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 2;
    while (picker.statusReads == reads && NSProcessInfo.processInfo.systemUptime < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
    }
    HARNESS_CHECK(picker.statusReads > reads);
}

static UIDocumentPickerViewController *startImport(ImportPresenter *presenter, ImportNavigation *nav) {
    SGImportSettings(presenter);
    [presenter attachModal];
    HARNESS_CHECK([nav.modal isKindOfClass:UIDocumentPickerViewController.class]);
    UIDocumentPickerViewController *picker = (UIDocumentPickerViewController *)nav.modal;
    HARNESS_CHECK(picker.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK(((SGSettingsPicker *)picker.delegate).pending);
    return picker;
}

static void waitForAlertRequest(ImportPresenter *presenter) {
    NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + 4;
    while (!presenter.attach && NSProcessInfo.processInfo.systemUptime < deadline) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
    }
    HARNESS_CHECK(presenter.attach != nil);
}

static UIAlertController *waitForImportAlert(ImportNavigation *nav, NSString *title) {
    ImportPresenter *presenter = (ImportPresenter *)nav.topViewController;
    waitForAlertRequest(presenter);
    SGImportSettings(presenter);
    [presenter attachModal];
    HARNESS_CHECK([nav.modal isKindOfClass:UIAlertController.class]);
    UIAlertController *alert = (UIAlertController *)nav.modal;
    HARNESS_CHECK(alert.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
    HARNESS_CHECK([alert.title isEqualToString:title]);
    return alert;
}

static void chooseAlertAction(UIAlertAction *action) {
    HARNESS_CHECK(action != nil);
    void (^handler)(UIAlertAction *) = [action valueForKey:@"handler"];
    HARNESS_CHECK(handler != nil);
    handler(action);
}

static void checkImport(void) {
    ImportPresenter *presenter = [ImportPresenter new];
    ImportNavigation *nav = [[ImportNavigation alloc] initWithRootViewController:presenter];
    __attribute__((objc_precise_lifetime)) UIWindow *window = [UIWindow new];
    [window addSubview:nav.view];
    [nav.view addSubview:presenter.view];
    HARNESS_CHECK(presenter.view.window == window && presenter.parentViewController == nav);

    NSString *directory = exportDirectory;
    NSURL *valid = [NSURL fileURLWithPath:[directory stringByAppendingPathComponent:@"import.json"]];
    NSURL *invalid = [NSURL fileURLWithPath:[directory stringByAppendingPathComponent:@"invalid.json"]];
    HARNESS_CHECK([@"{\"settings\":{\"spotihoe.sponsorblock.enabled\":true}}" writeToURL:valid
        atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    HARNESS_CHECK([@"{invalid" writeToURL:invalid atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary *saved = [defaults persistentDomainForName:domain];
    [defaults setPersistentDomain:@{SGKeySponsorBlock: @NO} forName:domain];

    presenter.suppliesPresentationDelegate = YES;
    SGImportSettings(presenter);
    UIDocumentPickerViewController *picker = startImport(presenter, nav);
    HARNESS_CHECK(picker.presentationController.delegate == presenter);
    presenter.suppliesPresentationDelegate = NO;
    SGSettingsPicker *delegate = (SGSettingsPicker *)picker.delegate;
    HARNESS_CHECK(!presenter.presentedViewController && nav.presentedViewController == picker);
    [delegate documentPicker:picker didPickDocumentsAtURLs:@[valid]];
    nav.modal = nil;
    UIAlertController *alert = waitForImportAlert(nav, SGL(@"settings.mod.backup.import_confirm.alert.title", @"Import settings?"));
    HARNESS_CHECK(![defaults boolForKey:SGKeySponsorBlock] && restartCount == 0 && presenter.alertPresentations == 1);
    chooseAlertAction(alert.actions.firstObject);
    HARNESS_CHECK([defaults boolForKey:SGKeySponsorBlock] && restartCount == 1 && !delegate.pending);
    nav.modal = nil;
    NSDictionary *beforeCancel = @{SGKeySponsorBlock: @NO};
    [defaults setPersistentDomain:beforeCancel forName:domain];

    SGImportSettings(presenter);
    picker = startImport(presenter, nav);
    DismissingPicker *dismissing = [[DismissingPicker alloc] initForOpeningContentTypes:@[UTTypeJSON] asCopy:YES];
    dismissing.remotelyDismissing = YES;
    nav.modal = dismissing;
    delegate.picker = dismissing;
    NSUInteger previousAlerts = presenter.alertPresentations;
    [presenter.view removeFromSuperview];
    HARNESS_CHECK(!presenter.view.window);
    [delegate documentPicker:dismissing didPickDocumentsAtURLs:@[valid]];
    SGImportSettings(presenter);
    waitForPickerStatusRead(dismissing);
    HARNESS_CHECK(delegate.reading && nav.modal == dismissing && dismissing.dismissalCalls == 0);
    dismissing.remotelyDismissing = NO;
    waitForPickerStatusRead(dismissing);
    HARNESS_CHECK(nav.modal == dismissing && dismissing.dismissalCalls == 0);
    nav.modal = nil;
    waitForPickerStatusRead(dismissing);
    HARNESS_CHECK(delegate.reading && !nav.modal && !presenter.view.window &&
                  presenter.alertPresentations == previousAlerts);
    [nav.view addSubview:presenter.view];
    alert = waitForImportAlert(nav, SGL(@"settings.mod.backup.import_confirm.alert.title", @"Import settings?"));
    HARNESS_CHECK(presenter.alertPresentations == previousAlerts + 1 && dismissing.dismissalCalls == 0);
    chooseAlertAction(alert.actions.lastObject);
    HARNESS_CHECK(!delegate.pending);
    HARNESS_CHECK([[defaults persistentDomainForName:domain] isEqual:beforeCancel] && restartCount == 1);
    if (saved) [defaults setPersistentDomain:saved forName:domain];
    else [defaults removePersistentDomainForName:domain];
    nav.modal = nil;

    picker = startImport(presenter, nav);
    [delegate documentPicker:picker didPickDocumentsAtURLs:@[invalid]];
    nav.modal = nil;
    alert = waitForImportAlert(nav, SGL(@"settings.mod.backup.invalid_file.alert.title", @"Not a settings file"));
    chooseAlertAction(alert.actions.lastObject);
    HARNESS_CHECK(!delegate.pending && restartCount == 1);
    nav.modal = nil;

    @autoreleasepool {
        startImport(presenter, nav);
        nav.modal = nil;
    }
    HARNESS_CHECK(!delegate.picker && delegate.pending);
    picker = startImport(presenter, nav);
    UIDocumentPickerViewController *detachedPicker = picker;
    nav.modal = nil;
    HARNESS_CHECK(delegate.picker == detachedPicker && delegate.pending);
    picker = startImport(presenter, nav);
    previousAlerts = presenter.alertPresentations;
    [delegate documentPicker:detachedPicker didPickDocumentsAtURLs:@[invalid]];
    [delegate documentPickerWasCancelled:detachedPicker];
    [delegate presentationControllerDidDismiss:detachedPicker.presentationController];
    [delegate documentPicker:picker didPickDocumentsAtURLs:@[valid]];
    nav.modal = nil;
    alert = waitForImportAlert(nav, SGL(@"settings.mod.backup.import_confirm.alert.title", @"Import settings?"));
    HARNESS_CHECK(presenter.alertPresentations == previousAlerts + 1);
    nav.modal = nil;
    @autoreleasepool {
        picker = startImport(presenter, nav);
        [delegate documentPicker:picker didPickDocumentsAtURLs:@[valid]];
        nav.modal = nil;
        waitForAlertRequest(presenter);
        presenter.attach = nil;
    }
    picker = startImport(presenter, nav);
    [delegate documentPickerWasCancelled:picker];
    HARNESS_CHECK(!delegate.pending);
    nav.modal = nil;
    __attribute__((objc_precise_lifetime)) void (^abandonedPresentation)(void);
    @autoreleasepool {
        AbandoningPresenter *original = [AbandoningPresenter new];
        original.settingsView = presenter.view;
        SGImportSettings(original);
        abandonedPresentation = original.attach;
        HARNESS_CHECK(abandonedPresentation != nil);
    }
    picker = startImport(presenter, nav);
    [delegate presentationControllerDidDismiss:picker.presentationController];
    HARNESS_CHECK(!delegate.pending);
    puts("backup import: ok");
}

static void checkPresetBackups(NSUserDefaults *store, NSString *suite) {
    NSString *key = @"spotihoe.audioPresets", *gain = @"spotihoe.dsp.bass.gain";
    NSString *file = @"spotihoe.dsp.convolver.file";
    NSDictionary *old = @{@"Car": @{gain: @3}, @"Night": @{gain: @4}};
    NSDictionary *local = @{key: old, SGKeySponsorBlock: @YES};
    [store setPersistentDomain:local forName:suite];
    NSString *longName = [@"" stringByPaddingToLength:512 withString:@"é" startingAtIndex:0];
    NSString *oversized = [longName stringByAppendingString:@"2"];
    NSDictionary *input = @{@"Car": @{file: @"Hall.wav", gain: @"loud", @"spotihoe.dsp": @YES},
                            @" Desk ": @{gain: @8, file: @"../outside.wav", @"spotihoe.unknown": @2},
                            @"Desk": @{gain: @7}, @"Empty": @{}, @"Night": NSNull.null, longName: @{gain: @1},
                            oversized: @{gain: @2}, @"": @{gain: @1}, @" ": @{gain: @6}};
    NSDictionary *clean = @{@"Car": @{file: @"Hall.wav"}, @" Desk ": @{gain: @8}, @"Desk": @{gain: @7},
                            longName: @{gain: @1}, @" ": @{gain: @6}};
    HARNESS_CHECK([exportSettings(@{key: input})[key] isEqual:clean]);
    importSettings(@{key: input}, store, local);
    NSMutableDictionary *expected = [clean mutableCopy];
    expected[@"Night"] = @{gain: @4};
    NSDictionary *merged = @{key: expected};
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:merged]);
    NSMutableDictionary *tooMany = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < 1025; i++) tooMany[@(i).stringValue] = @{gain: @5};
    HARNESS_CHECK([exportSettings(@{key: tooMany})[key] isEqual:tooMany]);
    for (NSDictionary *invalid in @[@{}, @{key: @[]}, @{key: tooMany}]) {
        importSettings(invalid, store, merged);
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:merged]);
    }
    NSDictionary *foreign = @{@"foreign": @{@"preset": @"Bass boost", @"path": @"foreign/hp", @"nodes": @"GraphicEQ: 100 -3"}};
    NSDictionary *catalog = @{@"Bass boost": @{gain: @4}};
    NSDictionary *exported = exportSettings(@{key: catalog, SGKeyDSPOutputs: foreign});
    HARNESS_CHECK(([exported isEqual:@{key: catalog}]));
    NSDictionary *bindings = @{@"local1": @{@"preset": @{@"factory": @"bass_boost"}, @"path": @"local/hp", @"nodes": @"GraphicEQ: 70 4"},
                               @"local2": @{@"preset": @"Bass boost", @"path": @"", @"nodes": @""}};
    NSDictionary *destination = @{SGKeyDSPOutputs: bindings, key: @{@"Bass boost": @{gain: @1}, @"Other": @{gain: @3}}};
    for (NSDictionary *backup in @[exported, @{key: catalog, SGKeyDSPOutputs: foreign}]) {
        [store setPersistentDomain:destination forName:suite];
        importSettings(backup, store, destination);
        HARNESS_CHECK(([[store persistentDomainForName:suite] isEqual:
                        @{SGKeyDSPOutputs: bindings, key: @{@"Bass boost": @{gain: @4}, @"Other": @{gain: @3}}}]));
    }
    puts("G4: replacement import merges colliding user name and preserves only device-local routes");
    [store removePersistentDomainForName:suite];
}

// Releases hidden from an artist's page travel with the settings as they are; a file with any other shape for them
// leaves the install's list alone while the rest of the file is still applied, and a file without them shows them all.
static void checkHiddenReleaseBackups(NSUserDefaults *store, NSString *suite) {
    NSString *key = @"spotihoe.redesign.artist.hiddenReleases";
    NSString *artist = @"spotify:artist:1dfeR4HaWDbWqFHLkxsg1d", *album = @"spotify:album:6i6folBtxKV28WX3msQ4FE";
    NSDictionary *hidden = @{artist: @{album: @[@"Live Killers", @"Queen"]}};
    NSDictionary *local = @{key: hidden, SGKeySponsorBlock: @YES};
    NSDictionary *exported = exportSettings(local);
    HARNESS_CHECK([exported isEqual:local]);
    NSData *document = [NSJSONSerialization dataWithJSONObject:@{@"settings": exported} options:0 error:nil];
    [store removePersistentDomainForName:suite];
    importSettings([NSJSONSerialization JSONObjectWithData:document options:0 error:nil][@"settings"], store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:local]);
    NSArray *invalid = @[@[], @{@"spotify:artist:short": @{album: @[@"Live Killers", @"Queen"]}}, @{artist: @{}},
                         @{artist: @{album: @[@"Live Killers"]}}, @{artist: @{@"spotify:track:6i6folBtxKV28WX3msQ4FE": @[@"Live Killers", @"Queen"]}},
                         @{artist: @{album: @[@1, @"Queen"]}}, @{artist: @[album]}];
    for (id value in invalid) {
        [store setPersistentDomain:local forName:suite];
        importSettings(@{key: value, SGKeySponsorBlock: @NO}, store, local);
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:(@{key: hidden, SGKeySponsorBlock: @NO})]);
        HARNESS_CHECK(!exportSettings(@{key: value})[key]);
    }
    [store setPersistentDomain:local forName:suite];
    importSettings(@{SGKeySponsorBlock: @YES}, store, local);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:@{SGKeySponsorBlock: @YES}]);
    [store removePersistentDomainForName:suite];
    puts("backup: hidden releases round-trip; a malformed list is skipped alone");
}

void SGRRefreshTabBar(void) {}

static void checkMovingCustomTab(NSDictionary *entry, NSString *main, NSString *apart, NSString *legacy) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *domain = NSBundle.mainBundle.bundleIdentifier;
    NSDictionary *saved = [defaults persistentDomainForName:domain];
    [defaults setObject:@[entry] forKey:main];
    [defaults removeObjectForKey:apart];
    [defaults setObject:@[] forKey:legacy];
    __block BOOL lostEntry = NO;
    BOOL savedBothMoves = YES;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
        object:defaults queue:nil usingBlock:^(NSNotification *note) {
            NSDictionary *state = [defaults persistentDomainForName:domain];
            if (![state[main] containsObject:entry] && ![state[apart] containsObject:entry]) lostEntry = YES;
        }];
    for (NSNumber *place in @[@1, @0]) {
        SGRNavbarGroups *groups = @[[NSMutableArray array], [NSMutableArray array]];
        [groups[place.unsignedIntegerValue] addObject:entry];
        SGRSaveNavbarGroups(groups);
        NSDictionary *state = [defaults persistentDomainForName:domain];
        savedBothMoves &= [state[main] isEqual:groups[0]] && [state[apart] isEqual:groups[1]] && !state[legacy];
    }
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    if (saved) [defaults setPersistentDomain:saved forName:domain];
    else [defaults removePersistentDomainForName:domain];
    HARNESS_CHECK(!lostEntry && savedBothMoves);
}

static void checkCoverBackups(NSUserDefaults *store, NSString *suite) {
    NSDictionary *migrated = @{SGRKeyFullBleedCovers:@YES, SGRKeyFullCoverMigrated:@YES, SGRKeyPlaylistFullCover:@NO};
    [store removePersistentDomainForName:suite];
    importSettings(exportSettings(migrated), store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:@{SGRKeyPlaylistFullCover:@NO}]);

    NSDictionary *legacy = @{SGRKeyFullBleedCovers:@YES};
    [store setPersistentDomain:migrated forName:suite];
    importSettings(legacy, store, migrated);
    HARNESS_CHECK([store boolForKey:SGRKeyAlbumFullCover] && [store boolForKey:SGRKeyPlaylistFullCover]);

    [store setPersistentDomain:legacy forName:suite];
    importSettings(@{SGRKeyAlbumFullCover:@"invalid"}, store, legacy);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:legacy]);
    importSettings(exportSettings(migrated), store, legacy);
    HARNESS_CHECK([store boolForKey:SGRKeyFullCoverMigrated] && ![store boolForKey:SGRKeyAlbumFullCover] &&
                  [[store objectForKey:SGRKeyPlaylistFullCover] isEqual:@NO]);
    NSDictionary *mixed = @{SGRKeyFullBleedCovers:@NO, SGRKeyAlbumFullCover:@YES};
    HARNESS_CHECK(([exportSettings(mixed) isEqual:@{SGRKeyAlbumFullCover:@YES, SGRKeyPlaylistFullCover:@NO}]));
    [store removePersistentDomainForName:suite];
}

static void checkSongBackups(NSUserDefaults *store, NSString *suite) {
    NSMutableDictionary *songs = [NSMutableDictionary dictionary];
    NSDictionary *record = @{@"speed":@1.25, @"pitch":@-2, @"follows":@YES, @"reverb":@10, @"timestamp":@100};
    for (NSUInteger i = 0; i < 200; i++) songs[[NSString stringWithFormat:@"spotify:track:%lu", (unsigned long)i]] = record;
    songs[@"spotify:track:0"] = @{@"speed":@0.5, @"pitch":@-12, @"follows":@0, @"reverb":@0, @"timestamp":@1};
    songs[@"spotify:track:1"] = @{@"speed":@2, @"pitch":@12, @"follows":@1, @"reverb":@100, @"timestamp":@2};
    NSDictionary *saved = @{SGKeySpeedPitchSongs:[songs copy], SGKeyLyricsPins:@{@"first":@42}, SGKeyLyricsAlsongPins:@{@"second":@12}};
    importSettings(exportSettings(saved), store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    songs[@"extra"] = record;
    importSettings(@{SGKeySpeedPitchSongs:songs, SGKeyLyricsAlsongPins:@[]}, store, saved);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    NSMutableDictionary *invalid = [record mutableCopy];
    invalid[@"speed"] = @"fast";
    importSettings(@{SGKeySpeedPitchSongs:@{@"track":invalid}, SGKeyLyricsPins:@{@"first":@YES},
                     SGKeyLyricsAlsongPins:@{@"second":@"12"}}, store, saved);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    importSettings(@{}, store, saved);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    for (NSDictionary *change in @[@{@"speed":@3}, @{@"pitch":@13}, @{@"follows":@2}, @{@"reverb":@101}]) {
        NSMutableDictionary *bad = [record mutableCopy];
        [bad addEntriesFromDictionary:change];
        importSettings(@{SGKeySpeedPitchSongs:@{@"track":bad}}, store, saved);
        HARNESS_CHECK([[store objectForKey:SGKeySpeedPitchSongs] isEqual:saved[SGKeySpeedPitchSongs]]);
    }
    NSMutableDictionary *pins = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < 500; i++) pins[@(i).stringValue] = @(i + 1);
    for (NSDictionary *conflict in @[@{SGKeyLyricsPins:pins}, @{SGKeyLyricsAlsongPins:@{@"first":@13}},
                                     @{SGKeyLyricsPins:@{@"same":@1}, SGKeyLyricsAlsongPins:@{@"same":@2}}]) {
        importSettings(conflict, store, saved);
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    }
    [pins removeObjectForKey:@"0"];
    importSettings(@{SGKeyLyricsPins:pins}, store, saved);
    HARNESS_CHECK([[store objectForKey:SGKeyLyricsPins] isEqual:pins] &&
                  [[store objectForKey:SGKeyLyricsAlsongPins] isEqual:saved[SGKeyLyricsAlsongPins]]);
    [store removePersistentDomainForName:suite];
}

static void checkAppearanceBackups(NSUserDefaults *store, NSString *suite) {
    NSDictionary *saved = @{@"spotihoe.redesign.lyricsTextLook.translation.scale":@110,
        @"spotihoe.redesign.lyricsTextLook.pronunciation.brightness":@140,
        @"spotihoe.redesign.lyricsTextLook.lyrics.weight":@2,
        @"spotihoe.lyrics.pip.background.mode":@4, @"spotihoe.lyrics.pip.background.color":@0xFFFFFF,
        @"spotihoe.lockscreen.background.blur":@100, @"spotihoe.lockscreen.background.darkness":@85};
    importSettings(exportSettings(saved), store, @{});
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved]);
    NSDictionary *invalid = @{@"spotihoe.redesign.lyricsTextLook.translation.scale":@111,
        @"spotihoe.redesign.lyricsTextLook.pronunciation.brightness":@45,
        @"spotihoe.redesign.lyricsTextLook.lyrics.weight":@YES,
        @"spotihoe.redesign.lyricsTextLook.lyrics.brightness":@100,
        @"spotihoe.redesign.lyricsTextLook.unknown.scale":@100,
        @"spotihoe.lyrics.pip.background.mode":@1.5, @"spotihoe.lyrics.pip.background.color":@0x1000000,
        @"spotihoe.lockscreen.background.blur":@101, @"spotihoe.lockscreen.background.darkness":@86,
        @"spotihoe.lockscreen.background.other":@1, @"spotihoe.lyrics.pip.background.other":@1};
    importSettings(invalid, store, saved);
    HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:saved] && !exportSettings(invalid).count);
    [store removePersistentDomainForName:suite];
}

static void runChecks(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *domain = NSBundle.mainBundle.bundleIdentifier;
        NSDictionary *initialDomain = [defaults persistentDomainForName:domain];
        NSString *correctionsKey = @"spotihoe.redesign.lyrics.lineCorrections";
        NSDictionary *corrections = @{@"spotify:track:private123": @{@"1000|source|0": @"private edited words"}};
        [defaults setObject:@{@"currentUID":@"private"} forKey:SGKeyDJQueueSession];
        [defaults setObject:corrections forKey:correctionsKey];
        [defaults setBool:YES forKey:SGKeyDJQueuePickButton];
        NSMutableString *dump = [NSMutableString string];
        appendModState(dump);
        HARNESS_CHECK([dump containsString:SGKeyDJQueuePickButton] && ![dump containsString:SGKeyDJQueueSession]);
        HARNESS_CHECK(![dump containsString:correctionsKey] && ![dump containsString:@"private123"] && ![dump containsString:@"private edited words"]);
        HARNESS_CHECK(([exportSettings(@{correctionsKey: corrections, SGKeySponsorBlock: @YES}) isEqual:@{SGKeySponsorBlock: @YES}]));
        resetAll();
        HARNESS_CHECK(![defaults objectForKey:SGKeyDJQueueSession] && ![defaults objectForKey:correctionsKey]);
        if (initialDomain) [defaults setPersistentDomain:initialDomain forName:domain];
        else [defaults removePersistentDomainForName:domain];
        restartCount = 0;
        NSArray *messages = @[@{@"composedMessage": @"[spotihoe]"},
                              @{@"composedMessage": @"[spotihoe] settings opened"},
                              @{@"composedMessage": @"[spotihoe] screen dump 1"}];
        NSArray *exportable = [messages filteredArrayUsingPredicate:diagnosticLogPredicate()];
        HARNESS_CHECK([exportable isEqual:@[messages[1]]]);
        for (oldOverride in @[@[], @{}]) {
            @try {
                HARNESS_CHECK(boolFor(@"bad", YES) && intFor(@"bad", 0, 10, 7) == 7);
            } @catch (NSException *exception) {
                HARNESS_FAIL(@"an invalid stored flag raised an exception");
            }
        }
        NSString *suite = [@"spotihoe.backup.check." stringByAppendingString:NSUUID.UUID.UUIDString];
        NSUserDefaults *store = [[NSUserDefaults alloc] initWithSuiteName:suite];
        NSDictionary *optedIn = @{SGKeyRedesign:@YES, SGKeyRedesignUntested:@YES, SGKeyRedesignStarting:@"active", SGKeyLegacyGlass:@YES};
        NSDictionary *portableGlass = exportSettings(optedIn);
        HARNESS_CHECK(([portableGlass isEqual:@{SGKeyRedesign:@YES, SGKeyLegacyGlass:@YES}]));
        for (NSDictionary *settings in @[@{}, @{SGKeyRedesign:@NO}, @{SGKeyRedesign:@[]}]) {
            [store setPersistentDomain:optedIn forName:suite];
            importSettings(settings, store, optedIn);
            BOOL invalid = [settings[SGKeyRedesign] isKindOfClass:NSArray.class];
            HARNESS_CHECK([store boolForKey:SGKeyRedesign] == invalid && [store boolForKey:SGKeyRedesignUntested] == invalid);
            HARNESS_CHECK([[store objectForKey:SGKeyRedesignStarting] isEqual:@"active"]);
        }
        [store removePersistentDomainForName:suite];
        importSettings(portableGlass, store, @{});
        HARNESS_CHECK([store boolForKey:SGKeyRedesign] && [store boolForKey:SGKeyLegacyGlass] && ![store objectForKey:SGKeyRedesignUntested]);
        NSString *main = @"spotihoe.redesign.navbar.layout", *apart = @"spotihoe.redesign.navbar.apart";
        NSString *legacy = @"spotihoe.redesign.navbar.split", *stock = @"spotihoe.redesign.navbar.stock";
        NSDictionary *home = @{@"id":@"Home", @"hidden":@YES};
        NSDictionary *search = @{@"id":@"검색하기", @"title":@"Find music", @"icon":@"house", @"iconSet":@"symbols"};
        NSDictionary *own = @{@"id":@"7D66B003-742F-4DC3-A988-84EE985E946A", @"title":@"Queue",
                              @"uri":@"spotify:queue", @"icon":@"queue"};
        NSDictionary *old = @{main:@[home, search, own], legacy:@[@"Home", @"검색하기", @"Create"]};
        checkMovingCustomTab(own, main, apart, legacy);
        [store setPersistentDomain:old forName:suite];
        HARNESS_CHECK(([SGRReadNavbarGroups(store, @[]) isEqual:@[@[home, own], @[search, @{@"id":@"Create", @"title":@"Create"}]]]));
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:old]);
        [store setObject:@[] forKey:apart];
        HARNESS_CHECK(([SGRReadNavbarGroups(store, @[]) isEqual:@[old[main], @[]]]));
        [store setObject:@[search, search] forKey:apart];
        HARNESS_CHECK(([SGRReadNavbarGroups(store, @[@"Library"]) isEqual:@[@[home, own, @{@"id":@"Library", @"title":@"Library"}], @[search]]]));
        checkPresetBackups(store, suite);
        checkHiddenReleaseBackups(store, suite);
        checkCoverBackups(store, suite);
        checkSongBackups(store, suite);
        checkAppearanceBackups(store, suite);
        NSDictionary *switches = @{@"spotihoe.speed.remember":@NO, @"spotihoe.redesign.player.litDevice":@NO,
                                   SGKeyDJQueue:@YES, SGKeyDJQueuePickButton:@NO, SGKeyDJQueueSetMode:@1};
        NSDictionary *sliders = @{@"spotihoe.speed.savedRate":@1.75, @"spotihoe.speed.savedPitch":@3,
                                  SGKeyDJQueueSession:@{@"currentUID":@"local-only"}};
        NSMutableDictionary *player = [switches mutableCopy];
        [player addEntriesFromDictionary:sliders];
        HARNESS_CHECK([exportSettings(player) isEqual:switches]);
        [store setPersistentDomain:sliders forName:suite];
        NSMutableDictionary *incoming = [switches mutableCopy];
        incoming[SGKeyDJQueueSession] = @{@"currentUID":@"foreign"};
        importSettings(incoming, store, sliders);
        HARNESS_CHECK([[store persistentDomainForName:suite] isEqual:player]);
        NSString *wg = @"spotihoe.wireguard", *server = SGKeySponsorBlockServer;
        NSString *ordinary = SGKeySponsorBlock;
        NSDictionary *local = @{wg: @{@"host": @"local.example"}, server: @"https://local.example", ordinary: @NO};
        [store setPersistentDomain:local forName:suite];
        NSDictionary *exported = exportSettings(local);
        importSettings(@{wg: @{@"host": @"import.example"}, server: @"https://import.example", ordinary: @YES}, store, local);
        NSDictionary *after = [store persistentDomainForName:suite];
        [store removePersistentDomainForName:suite];
        BOOL exportOK = [exported isEqual:@{ordinary: @NO}];
        BOOL importOK = [after isEqual:@{wg: local[wg], server: local[server], ordinary: @YES}];
        if (!exportOK || !importOK) HARNESS_FAIL(@"private settings: export %d, import %d", exportOK, importOK);
        NSString *base = @"spotihoe.lyrics.openai.baseURL";
        NSDictionary *historyDefaults = @{SGKeySearchRecents:@[], SGKeySeenNew:@{}};
        [NSUserDefaults.standardUserDefaults registerDefaults:historyDefaults];
        [store registerDefaults:historyDefaults];
        NSDictionary *install = @{base:@"https://local.example", @"spotihoe.font.files":@[@"old.ttf"],
                                  SGKeyLyricsRouteOffsets:@{@"local-output":@50}, SGKeySpeedPitchBaseline:@{@"speed":@1.25},
                                  @"spotihoe.font.files.revision":@"installed",
                                  SGKeySearchRecents:@[@[@"page.mod"]], SGKeySeenNew:@{@"reportProblem":@YES},
                                  @"spotihoe.localFiles.lrcLinks":@{@"track":@"kept.lrc"}};
        [store setPersistentDomain:install forName:suite];
        [store registerDefaults:@{@"spotihoe.registered":@1}];
        NSData *json = [@"{\"settings\":{\"spotihoe.flag.bad\":[],\"spotihoe.amoled\":{},"
            "\"spotihoe.unrecognized\":12,\"spotihoe.registered\":\"no\","
            "\"spotihoe.lyrics.openai.baseURL\":\"https://other.example\","
            "\"spotihoe.settings.seenNew\":{},"
            "\"spotihoe.lyrics.routeOffsets\":{\"foreign\":25},\"spotihoe.speedPitch.baseline\":{\"pitch\":2},"
            "\"spotihoe.font.files\":[\"other.ttf\"],\"spotihoe.font.files.revision\":\"other\",\"spotihoe.localFiles.lrcLinks\":{},"
            "\"spotihoe.dsp.convolver.file\":\"other.wav\",\"spotihoe.redesign.untested\":true,"
            "\"spotihoe.sponsorblock.enabled\":true}}" dataUsingEncoding:NSUTF8StringEncoding];
        importSettings([NSJSONSerialization JSONObjectWithData:json options:0 error:nil][@"settings"], store, install);
        NSMutableDictionary *expected = [install mutableCopy];
        expected[ordinary] = @YES;
        BOOL safe = [[store persistentDomainForName:suite] isEqual:expected] && !exportSettings(install).count;
        [store removePersistentDomainForName:suite];
        HARNESS_CHECK(safe);
        importSettings(@{@"spotihoe.registered":@2, @"spotihoe.flag.bad":@YES,
                         @"spotihoe.artistBlock.list":@[@{@"name":@"Artist",@"uri":@"spotify:artist:test"}],
                         @"spotihoe.motion.sources":@[@"canvas",@{}]}, store, @{});
        NSDictionary *portable = [store persistentDomainForName:suite];
        [store removePersistentDomainForName:suite];
        HARNESS_CHECK([portable[@"spotihoe.registered"] isEqual:@2] && [portable[@"spotihoe.flag.bad"] isEqual:@YES] &&
            [portable[@"spotihoe.artistBlock.list"] count] == 1 && !portable[@"spotihoe.motion.sources"]);
        NSDictionary *choices = @{@"spotihoe.homeGradientTint":@3, @"spotihoe.homeGradientStrength":@2,
            main:@[own, search], apart:@[@{@"id":@"Create", @"title":@"New", @"icon":@"plus"}, home],
            @"spotihoe.lockscreen.lyricsSize":@2, @"spotihoe.lockscreen.keepWidgetCover":@YES,
            @"spotihoe.homeGradientHeight":@1, @"spotihoe.navbar.layout":@[@{@"id":@"home", @"hidden":@NO}],
            @"spotihoe.navbar.split":@[@"home"], @"spotihoe.redesign.fluid.speed":@125,
            @"spotihoe.lyrics.pip.original.size":@64, @"spotihoe.lyrics.pip.original.weight":@2,
            @"spotihoe.lyrics.pip.pronunciation.size":@16, @"spotihoe.lyrics.pip.pronunciation.weight":@0,
            @"spotihoe.lyrics.pip.translation.size":@48, @"spotihoe.lyrics.pip.translation.weight":@3,
            @"spotihoe.redesign.fluid.renderer":@1, @"spotihoe.redesign.haptics.controls.strength":@2,
            @"spotihoe.redesign.lyricsLook":@{@"size":@30.5, @"blur":@1}, @"spotihoe.redesign.lyricsTextLook.translation.scale":@110,
            @"spotihoe.redesign.lyricsSize.player":@2, @"spotihoe.redesign.lyricsStyle":@"neon", @"spotihoe.lockscreen.background.blur":@40,
            @"spotihoe.lyrics.pip.background.mode":@2, @"spotihoe.redesign.lyrics.autoTranslationOrder":@[@1, @0],
            @"spotihoe.redesign.playerMenuLayout":@{@"main":@[@"queue"], @"more":@[]},
            @"spotihoe.redesign.albumMenuLayout":@{@"main":@[@"spotify"], @"more":@[@"spotify.id:9"]},
            @"spotihoe.redesign.playlistMenuLayout":@{@"main":@[@"spotify.title:Share"], @"more":@[@"spotify"]},
            @"spotihoe.songMenu.album":@YES,
            @"spotihoe.visualizer.params":@{@"builtin:poster":@{@"ink":@"#FFFFFF", @"halftone":@NO, @"backdrop":@0.5}},
            @"spotihoe.visualizer.shader":@"builtin:poster",
            @"spotihoe.planLabel.mode":@1, @"spotihoe.planLabel.color":@0xFFD700, @"spotihoe.planLabel.text":@"Spotify Ultra",
            @"spotihoe.planLabel.backgroundColor":@0x1A1A2E,
            SGRKeyPlayerNoClipBackground:@(SGRPlayerBackgroundColours), SGRKeyPlayerHoldNoClip:@YES, @"spotihoe.redesign.liveActivity":@YES, @"spotihoe.flag.bad":@NO};
        NSMutableDictionary *snapshot = [choices mutableCopy];
        snapshot[stock] = @[@"Source install"];
        [snapshot addEntriesFromDictionary:install];
        snapshot[@"spotihoe.unknown.unschematized"] = @[];
        snapshot[@"spotihoe.redesign.album.menuCatalog"] = @[@{@"title":@"Share", @"key":@"spotify.id:9"}];
        snapshot[@"spotihoe.redesign.playlist.menuCatalog"] = @[];
        NSDictionary *full = exportSettings(snapshot);
        NSData *document = [NSJSONSerialization dataWithJSONObject:full options:0 error:nil];
        [store setObject:@[@"Local install"] forKey:stock];
        importSettings([NSJSONSerialization JSONObjectWithData:document options:0 error:nil], store, @{stock:@[@"Local install"]});
        NSMutableDictionary *restored = [choices mutableCopy];
        restored[stock] = @[@"Local install"];
        HARNESS_CHECK([full isEqual:choices] && [[store persistentDomainForName:suite] isEqual:restored]);
        NSDictionary *bulk = @{@"main":@[@"spotify"], @"more":@[@"bulkTranslate"]};
        NSDictionary *menus = @{SGRKeyAlbumMenuLayout:bulk, SGRKeyPlaylistMenuLayout:bulk};
        HARNESS_CHECK([exportSettings(menus) isEqual:menus]);
        NSDictionary *hidden = @{@"main":@[@"spotify.id:39", @"spotify"], @"more":@[], @"hidden":@[@"spotify.id:76"]};
        NSDictionary *sheets = @{SGKeyTrackMenuLayout:hidden, SGKeyNativeAlbumMenuLayout:hidden, SGKeyNativePlaylistMenuLayout:hidden};
        importSettings(exportSettings(sheets), store, choices);
        for (NSString *key in sheets) HARNESS_CHECK([[store objectForKey:key] isEqual:hidden]);
        NSMutableDictionary *customized = [sheets mutableCopy], *empty = [NSMutableDictionary dictionary];
        for (NSString *key in @[SGRKeyPlayerMenuLayout, SGRKeyAlbumMenuLayout, SGRKeyPlaylistMenuLayout]) customized[key] = choices[key];
        for (NSString *key in customized) empty[key] = @{};
        importSettings(customized, store, sheets);
        importSettings(empty, store, customized);
        for (NSString *key in customized) HARNESS_CHECK([[store objectForKey:key] isEqual:customized[key]]);
        importSettings(sheets, store, customized);
        for (id invalid in @[@"spotify.id:76", @[@7], @[@"spotify.id:"], @[@"bad"], @[@"spotify"], @[@"spotify.id:39"], @[@"spotify.id:76", @"spotify.id:76"]]) {
            NSDictionary *bad = @{@"main":@[@"spotify.id:39", @"spotify"], @"more":@[], @"hidden":invalid};
            importSettings(@{SGKeyTrackMenuLayout:bad}, store, sheets);
            HARNESS_CHECK([[store objectForKey:SGKeyTrackMenuLayout] isEqual:hidden]);
        }
        importSettings(choices, store, sheets);
        NSDictionary *oldPlayer = @{@"main":@[@"spotify"], @"more":@[@"queue"]};
        importSettings(@{SGRKeyPlayerMenuLayout:oldPlayer}, store, choices);
        HARNESS_CHECK([[store objectForKey:SGRKeyPlayerMenuLayout] isEqual:oldPlayer] &&
                      ![store objectForKey:SGRKeyAlbumMenuLayout] && ![store objectForKey:SGRKeyPlaylistMenuLayout]);
        importSettings(exportSettings(@{@"spotihoe.songMenu.album":@YES}), store, [store persistentDomainForName:suite]);
        HARNESS_CHECK(![store objectForKey:SGRKeyPlayerMenuLayout]);
        importSettings(choices, store, @{});
        importSettings(@{@"spotihoe.redesign.playerMenuLayout":@{@"main":@"queue"},
                         @"spotihoe.visualizer.params":@{@"a":@1}}, store, choices);
        HARNESS_CHECK([[store objectForKey:@"spotihoe.redesign.playerMenuLayout"] isEqual:choices[@"spotihoe.redesign.playerMenuLayout"]] &&
            [[store objectForKey:@"spotihoe.visualizer.params"] isEqual:choices[@"spotihoe.visualizer.params"]] &&
            ![store objectForKey:@"spotihoe.redesign.lyricsLook"]);
        importSettings(choices, store, @{});
        NSDictionary *boolWeights = [NSJSONSerialization JSONObjectWithData:
            [@"{\"spotihoe.lyrics.pip.original.weight\":true,\"spotihoe.lyrics.pip.translation.weight\":false}"
             dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSMutableDictionary *changedWeights = [choices mutableCopy];
        [changedWeights addEntriesFromDictionary:boolWeights];
        importSettings(changedWeights, store, choices);
        for (NSString *key in boolWeights) HARNESS_CHECK([[store objectForKey:key] isEqual:choices[key]]);
        NSDictionary *invalidRoles = @{@"spotihoe.lyrics.pip.original.size":@23, @"spotihoe.lyrics.pip.translation.size":@49,
            @"spotihoe.redesign.lyricsLook":@{@"size":@"big"}, @"spotihoe.redesign.playerMenuLayout":@{@"main":@[@"spotify"], @"more":@[@"queue"], @"hidden":@[@"queue"]},
            @"spotihoe.redesign.albumMenuLayout":@{@"main":@[@"spotify"], @"more":@[@"spotify.id:"]},
            @"spotihoe.redesign.playlistMenuLayout":@{@"main":@[@"spotify"], @"more":@[@"spotify"]},
            @"spotihoe.visualizer.params":@{@"builtin:poster":@{@"ink":@"#GGGGGG"}},
            @"spotihoe.redesign.lyricsTextLook.translation.scale":@"110", @"spotihoe.lockscreen.background.blur":@[],
            @"spotihoe.lyrics.pip.background.mode":@{}, @"spotihoe.redesign.lyrics.autoTranslationOrder":@[@1, @"0"],
            @"spotihoe.lyrics.pip.pronunciation.size":@22.5, @"spotihoe.lyrics.pip.translation.weight":@4,
            @"spotihoe.lyrics.pip.original.weight":@"2",
            @"spotihoe.planLabel.mode":@"custom", @"spotihoe.planLabel.color":@"#FFD700", @"spotihoe.planLabel.text":@123,
            @"spotihoe.planLabel.backgroundColor":@"#1A1A2E"};
        importSettings(invalidRoles, store, choices);
        for (NSString *key in invalidRoles) HARNESS_CHECK([[store objectForKey:key] isEqual:choices[key]]);
        NSString *flag = @"spotihoe.flag.bad", *background = @"spotihoe.redesign.player.background";
        [store setObject:@NO forKey:flag];
        importSettings(@{flag:@2}, store, @{flag:@NO});
        HARNESS_CHECK([[store objectForKey:flag] isEqual:@NO]);
        for (id invalid in @[@"not numeric", @[], @2]) {
            [store setObject:@(SGRPlayerBackgroundAnimated) forKey:background];
            importSettings(@{@"spotihoe.redesign.player.backdrop":invalid}, store, @{background:@(SGRPlayerBackgroundAnimated)});
            HARNESS_CHECK([store integerForKey:background] == SGRPlayerBackgroundAnimated);
        }
        [store removePersistentDomainForName:suite];
        owner = [ExportPresenter new];
        exportDirectory = NSProcessInfo.processInfo.environment[@"EXPORT_DIR"];
        NSString *path = [exportDirectory stringByAppendingPathComponent:@"spotihoe-settings.json"];
        HARNESS_CHECK([@"stale" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
        HARNESS_CHECK(chmod(exportDirectory.fileSystemRepresentation, 0500) == 0);
        SGExportSettings();
        HARNESS_CHECK(chmod(exportDirectory.fileSystemRepresentation, 0700) == 0);
        HARNESS_CHECK([owner.last isKindOfClass:UIAlertController.class]);
        HARNESS_CHECK(owner.last.overrideUserInterfaceStyle == UIUserInterfaceStyleDark);
        HARNESS_CHECK([[(UIAlertController *)owner.last message] length] > 0);
        HARNESS_CHECK([[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] isEqual:@"stale"]);
        checkImport();
        puts("backup: ok");
    }
    exit(0);
}

@interface BackupApp : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation BackupApp
- (void)runChecks { runChecks(); }
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [UIWindow new];
    self.window.rootViewController = [UIViewController new];
    [self performSelector:@selector(runChecks) withObject:nil afterDelay:0];
    return YES;
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(BackupApp.class)); }
}
