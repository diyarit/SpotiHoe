// Mod Settings > Downloads. Ported from PwEevee's Shared/Downloads/DownloadsSettings.m (GPL-3.0) and wired to
// SpotiHoe's bundled Pixie companion exports (Shared/Downloads/DownloadsBridge.m), plus SpotiHoe's lossless
// downloads, downloaded-files browser and EeveeSpotify's local playlist download switch.
#import "Core/SGCore.h"
#import "Core/SGGlass.h"
#import "Core/SGTopController.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lossless/SLDownloadsPage.h"
#import "Shared/LocalFiles/DownloadedFilesPage.h"
#import "Downloads.h"

static NSString *const kPixieURL = @"https://github.com/Glongq/Vitrine-Pixie";

static void say(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGDownloadsDidChangeNotification object:nil];
}

// One check or slot command at a time: the rows show "Working…" and ignore taps until it answers.
static BOOL busy;
static void setBusy(BOOL on) {
    busy = on;
    changed();
}

static NSDictionary *keyMode(void) {
    NSDictionary *snapshot = SGDownloadsSnapshot();
    NSDictionary *mode = snapshot[@"key_request_mode"];
    return [mode isKindOfClass:NSDictionary.class] ? mode : @{};
}

#pragma mark - the card

static char kCardGlassKey;

@interface SGDownloadsCard : UIView
- (void)update;
@end

@implementation SGDownloadsCard {
    UIImageView *_icon;
    UILabel *_title, *_detail, *_state;
    UIView *_dot;
    BOOL _available, _active;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = UIColor.whiteColor;
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
    _title.textColor = UIColor.whiteColor;
    _detail = [UILabel new];
    _detail.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
    _detail.textColor = [UIColor colorWithWhite:1 alpha:0.72];
    _detail.numberOfLines = 3;
    _state = [UILabel new];
    _state.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    _state.textColor = UIColor.whiteColor;
    _dot = [UIView new];
    _dot.layer.cornerRadius = 4;
    for (UIView *view in @[_icon, _title, _detail, _dot, _state]) [self addSubview:view];
    self.isAccessibilityElement = NO;
    return self;
}

- (void)update {
    _available = SGDownloadsAvailable();
    _active = _available && SGDownloadsActive();
    NSString *summary = SGDownloadsSummary();
    NSRange newline = [summary rangeOfString:@"\n"];
    if (_available && newline.location != NSNotFound) {
        _title.text = [summary substringToIndex:newline.location];
        _detail.text = [summary substringFromIndex:newline.location + 1];
    } else {
        _title.text = _available ? SGL(@"settings.downloads.title", @"Downloads") : SGL(@"settings.downloads.card.unavailable.title", @"Downloads unavailable");
        _detail.text = summary;
    }
    UIColor *tint = !_available ? UIColor.systemGrayColor : _active ? [UIColor colorWithRed:0xFF/255.0 green:0xB2/255.0 blue:0x5C/255.0 alpha:1] : SGGreen();
    _icon.image = [UIImage systemImageNamed:!_available ? @"icloud.slash.fill" : _active ? @"arrow.down.circle.fill" : @"checkmark.circle.fill"
                          withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26 weight:UIImageSymbolWeightSemibold]];
    _icon.tintColor = tint;
    _dot.backgroundColor = tint;
    _state.text = !_available ? SGL(@"settings.downloads.state.unavailable", @"Unavailable") : _active ? SGL(@"settings.downloads.state.downloading", @"Downloading") : SGL(@"settings.downloads.state.ready", @"Ready");
    self.accessibilityLabel = [NSString stringWithFormat:@"%@. %@. %@", _title.text, _detail.text, _state.text];
    self.isAccessibilityElement = YES;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect card = CGRectInset(self.bounds, 16, 6);
    UIView *glass = SGGlassFor(self, &kCardGlassKey);
    glass.frame = card;
    SGShapeGlass(glass, 30, NO);

    CGFloat pad = 18, orb = 52;
    UIView *orbGlass = SGGlassAt(self, 1);
    orbGlass.frame = CGRectMake(CGRectGetMinX(card) + pad, CGRectGetMinY(card) + pad, orb, orb);
    SGShapeGlass(orbGlass, orb / 2, YES);
    _icon.frame = orbGlass.frame;

    CGFloat textX = CGRectGetMaxX(orbGlass.frame) + 14, textW = MAX(0, CGRectGetMaxX(card) - pad - textX);
    _title.frame = CGRectMake(textX, CGRectGetMinY(card) + pad, textW, 26);
    CGSize detail = [_detail sizeThatFits:CGSizeMake(textW, CGFLOAT_MAX)];
    _detail.frame = CGRectMake(textX, CGRectGetMaxY(_title.frame) + 2, textW, MIN(ceil(detail.height), 58));

    CGSize state = [_state sizeThatFits:CGSizeMake(200, 30)];
    CGFloat pillW = ceil(state.width) + 16 + 8 + 12, pillH = 30;
    UIView *pill = SGGlassAt(self, 2);
    pill.frame = CGRectMake(CGRectGetMinX(card) + pad, CGRectGetMaxY(card) - pad - pillH, pillW, pillH);
    SGShapeGlass(pill, pillH / 2, YES);
    _dot.frame = CGRectMake(CGRectGetMinX(pill.frame) + 12, CGRectGetMidY(pill.frame) - 4, 8, 8);
    _state.frame = CGRectMake(CGRectGetMaxX(_dot.frame) + 8, CGRectGetMinY(pill.frame), ceil(state.width), pillH);
}

- (CGSize)sizeThatFits:(CGSize)size { return CGSizeMake(size.width, 160); }
@end

#pragma mark - status details

@interface SGDownloadsDetailsPage : SGModPage
@end

@implementation SGDownloadsDetailsPage {
    NSUInteger _generation;
}

- (instancetype)init {
    __block __weak SGDownloadsDetailsPage *weakSelf = nil;
    SGModRow *refresh = SGWithSymbol(SGActionRow(SGL(@"settings.downloads.details.refresh", @"Refresh status"), nil, ^{ [weakSelf load]; }), @"arrow.clockwise");
    self = [super initWithTitle:SGL(@"settings.downloads.details.title", @"Download status") intro:nil sections:@[SGSection(nil, @[refresh])] footer:nil];
    weakSelf = self;
    return self;
}

- (void)show:(NSString *)text {
    UIView *note = SGNote(text.length ? text : SGL(@"settings.downloads.details.empty", @"No data"));
    SGFitNote(self.tableView, note, 8, 12);
    self.tableView.tableHeaderView = note;
}

- (void)load {
    NSUInteger expected = ++_generation;
    BOOL diagnostics = SGDownloadsDiagnosticsEnabled();
    if (diagnostics) {
        SGDownloadsRefreshJournal();
        [self show:SGL(@"settings.downloads.details.updating", @"Updating…")];
    } else {
        [self show:SGL(@"settings.downloads.details.diagnostics_off", @"Diagnostics are off, so the log is not kept. Switch Diagnostics on (Downloads > Diagnostics) to collect download history. Checking the current track works without it.")];
    }
    __weak SGDownloadsDetailsPage *weak = self;
    void (^fetch)(void) = ^{
        SGDownloadsLoadDetails(YES, ^(NSDictionary *value) {
            SGDownloadsDetailsPage *page = weak;
            if (!page || page->_generation != expected) return;
            NSString *summary = value[@"journal_summary"];
            [page show:[summary isKindOfClass:NSString.class] ? summary : nil];
        });
    };
    if (!diagnostics) return;
    fetch();
    // The journal settles a moment after it is asked to refresh.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGDownloadsDetailsPage *page = weak;
        if (page && page->_generation == expected && page.view.window) fetch();
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self load];
}

- (void)viewWillDisappear:(BOOL)animated {
    _generation++;
    [super viewWillDisappear:animated];
}
@end

#pragma mark - the page

@interface SGDownloadsPage : SGModPage
@end

@implementation SGDownloadsPage {
    SGDownloadsCard *_card;
    NSTimer *_timer;
    BOOL _visible;
    BOOL _active;
    BOOL _lastActive;
    NSString *_lastSummary;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _active = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(appResigned) name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(appResigned) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(appBecameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    _card = [[SGDownloadsCard alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 160)];
    [_card update];
    self.tableView.tableHeaderView = _card;
}

- (void)updateTimer {
    if (_visible && _active && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        if (!_timer) {
            _timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(pollState) userInfo:nil repeats:YES];
            _timer.tolerance = 0.3;
        }
    } else {
        [_timer invalidate];
        _timer = nil;
    }
}

- (void)appResigned {
    _active = NO;
    [self updateTimer];
}

- (void)appBecameActive {
    _active = YES;
    [self updateTimer];
    if (_visible) [self pollState];
}

- (void)downloadsChanged {
    if (!self.isViewLoaded || !self.view.window) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGDownloadsPage *page = self;
        if (!page || !page.isViewLoaded || !page.view.window) return;
        [page checkState];
        [page.tableView reloadData];
    });
}

- (void)checkState {
    BOOL active = SGDownloadsAvailable() && SGDownloadsActive();
    NSString *summary = SGDownloadsSummary();
    if (active == _lastActive && [summary isEqualToString:_lastSummary]) return;
    _lastActive = active;
    _lastSummary = [summary copy];
    [_card update];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGDownloadsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(downloadsChanged) name:SGDownloadsDidChangeNotification object:nil];
    _lastActive = SGDownloadsAvailable() && SGDownloadsActive();
    _lastSummary = SGDownloadsSummary();
    [_card update];
    [self updateTimer];
    [self refreshRows];
}

- (void)pollState {
    if (!_visible || !_active || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        [self updateTimer];
        return;
    }
    BOOL active = SGDownloadsAvailable() && SGDownloadsActive();
    NSString *summary = SGDownloadsSummary();
    if (active == _lastActive && [summary isEqualToString:_lastSummary]) return;
    _lastActive = active;
    _lastSummary = [summary copy];
    [_card update];
    [self refreshRows];
}

- (void)refreshRows {
    if (!self.isViewLoaded || !self.view.window) return;
    [self.tableView reloadData];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    _visible = NO;
    [self updateTimer];
    [NSNotificationCenter.defaultCenter removeObserver:self name:SGDownloadsDidChangeNotification object:nil];
}

- (void)dealloc {
    [_timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

#pragma mark - commands

static SGModRow *symbolRow(SGModRow *row, NSString *symbol, UIColor *color) {
    row = SGWithSymbol(row, symbol);
    if (color) row.color = color;
    return row;
}

static void refreshQuotas(void) {
    if (busy) return;
    setBusy(YES);
    SGDownloadsRefreshCompatibility(^(NSDictionary *result) {
        setBusy(NO);
        say(SGL(@"settings.downloads.quota.title", @"Quota and license check"), SGDownloadsCompatibilityText(result));
    });
}

static void enableOffline(void) {
    if (busy) return;
    setBusy(YES);
    SGDownloadsEnableOffline(^(NSDictionary *result, NSString *error) {
        setBusy(NO);
        if (error) { say(SGL(@"settings.downloads.enable.title", @"Registration not confirmed"), error); return; }
        NSDictionary *licenses = result[@"sources"][@"licenses"];
        say(SGL(@"settings.downloads.enable.confirmed", @"Offline registration confirmed"),
            [NSString stringWithFormat:SGL(@"settings.downloads.enable.message", @"Spotify reports this copy as enabled for offline listening. Free device slots: %@ of %@."),
             licenses[@"free_licenses"] ?: @"?", licenses[@"max_licenses"] ?: @"?"]);
    });
}

static void confirmRelease(NSDictionary *plan, NSArray *devices) {
    NSMutableArray *names = [NSMutableArray array], *ids = [NSMutableArray array];
    for (NSDictionary *device in devices) {
        NSString *cache = device[@"cache_id"] ?: @"";
        [ids addObject:cache];
        [names addObject:[NSString stringWithFormat:@"%@ · %@", device[@"name"] ?: SGL(@"settings.downloads.device", @"Device"), [cache substringToIndex:MIN(cache.length, 8)]]];
    }
    NSString *message = [NSString stringWithFormat:SGL(@"settings.downloads.release.message", @"Only use this to fix download problems, such as a device-limit error. Do not reset slots if downloads work normally.\n\nDisable offline registration for:\n%@\n\nCached tracks in these copies may become unavailable offline. The device list and free-slot count are verified after each command."), [names componentsJoinedByString:@"\n"]];
    UIAlertController *confirm = [UIAlertController alertControllerWithTitle:SGL(@"settings.downloads.release.title", @"Release offline registrations?") message:message preferredStyle:UIAlertControllerStyleAlert];
    [confirm addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [confirm addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:SGL(@"settings.downloads.release.action", @"Release %lu registration%@"), (unsigned long)ids.count, ids.count == 1 ? @"" : @"s"]
                                                style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        setBusy(YES);
        SGDownloadsReleaseSlots(plan[@"id"], ids, ^(NSDictionary *result, NSString *error) {
            setBusy(NO);
            if (error) { say(SGL(@"settings.downloads.release.failed", @"Release not fully confirmed"), error); return; }
            UIAlertController *done = [UIAlertController alertControllerWithTitle:SGL(@"settings.downloads.release.done", @"Released slots verified")
                message:[NSString stringWithFormat:SGL(@"settings.downloads.release.done.message", @"Free device slots: %@ of %@. Enabling offline listening on this copy uses one slot."), result[@"free_licenses"], result[@"max_licenses"]]
                preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:SGL(@"common.done", @"Done") style:UIAlertActionStyleCancel handler:nil]];
            [done addAction:[UIAlertAction actionWithTitle:SGL(@"settings.downloads.enable.action", @"Enable this copy") style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { enableOffline(); }]];
            SGPresentDark(done);
            [SGTopController() presentViewController:done animated:YES completion:nil];
        });
    }]];
    SGPresentDark(confirm);
    [SGTopController() presentViewController:confirm animated:YES completion:nil];
}

static void manageSlots(void) {
    if (busy) return;
    setBusy(YES);
    SGDownloadsPreviewSlots(^(NSDictionary *plan, NSString *error) {
        setBusy(NO);
        if (error) { say(SGL(@"settings.downloads.slots.none", @"No registration changed"), error); return; }
        NSArray *devices = plan[@"active_devices"];
        UIViewController *top = SGTopController();
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.downloads.slots.title", @"Occupied offline slots")
            message:[NSString stringWithFormat:SGL(@"settings.downloads.slots.message", @"Free slots: %@ of %@. Only release registrations to fix download problems. Old copies may lose offline access. Select a registration to review; nothing changes until you confirm."), plan[@"free_licenses"], plan[@"max_licenses"]]
            preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *device in devices) {
            NSString *cache = device[@"cache_id"] ?: @"";
            NSString *name = [NSString stringWithFormat:@"%@ · %@", device[@"name"] ?: SGL(@"settings.downloads.device", @"Device"), [cache substringToIndex:MIN(cache.length, 8)]];
            [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { confirmRelease(plan, @[device]); }]];
        }
        if (devices.count > 1)
            [sheet addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:SGL(@"settings.downloads.slots.release_all", @"Release all %lu registrations…"), (unsigned long)devices.count]
                                                      style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { confirmRelease(plan, devices); }]];
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        sheet.popoverPresentationController.sourceView = top.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 1, 1);
        SGPresentDark(sheet);
        [top presentViewController:sheet animated:YES completion:nil];
    });
}

static void requestModeTapped(void) {
    NSDictionary *mode = keyMode();
    if (![mode[@"restore_zero_supported"] boolValue]) {
        say(SGL(@"settings.downloads.mode.title", @"Request mode"), [mode[@"detail"] isKindOfClass:NSString.class] ? mode[@"detail"] : SGL(@"settings.downloads.mode.detail", @"Mode 0 is the one that lets Spotify issue offline licenses. Nothing needs restoring."));
        return;
    }
    UIAlertController *choice = [UIAlertController alertControllerWithTitle:SGL(@"settings.downloads.mode.restore.title", @"Restore mode 0?")
        message:SGL(@"settings.downloads.mode.restore.message", @"The verified selector was observed returning 1. This only restores mode 0, after a fresh quota and license check. It does not guarantee that downloading will work.")
        preferredStyle:UIAlertControllerStyleAlert];
    [choice addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [choice addAction:[UIAlertAction actionWithTitle:SGL(@"settings.downloads.mode.restore.action", @"Restore mode 0") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        setBusy(YES);
        SGDownloadsRestoreKeyMode(^(BOOL didChange, NSString *reason) {
            setBusy(NO);
            say(didChange ? SGL(@"settings.downloads.mode.restored", @"Mode 0 restored") : SGL(@"settings.downloads.mode.unchanged", @"Mode unchanged"), reason);
        });
    }]];
    SGPresentDark(choice);
    [SGTopController() presentViewController:choice animated:YES completion:nil];
}

static NSString *workingOr(NSString *(^value)(void)) { return busy ? SGL(@"settings.downloads.working", @"Working…") : value(); }

static void reloadEngine(void) {
    BOOL wasAvailable = SGDownloadsAvailable();
    BOOL loaded = SGDownloadsReloadEngine();
    if (loaded && !wasAvailable) {
        changed();
        UIViewController *top = SGTopController();
        UIViewController *page = SGDownloadsSettingsPage();
        UINavigationController *nav = [top isKindOfClass:UINavigationController.class] ? (UINavigationController *)top : top.navigationController;
        if (nav && nav.viewControllers.count) {
            NSMutableArray *stack = nav.viewControllers.mutableCopy;
            [stack removeLastObject];
            [stack addObject:page];
            [nav setViewControllers:stack animated:NO];
        } else {
            UINavigationController *presented = [[UINavigationController alloc] initWithRootViewController:page];
            SGPresentDark(presented);
            [top presentViewController:presented animated:YES completion:nil];
        }
        return;
    }
    say(loaded ? SGL(@"settings.downloads.reload.done", @"Downloads engine reloaded") : SGL(@"settings.downloads.reload.failed", @"Downloads engine not found"),
        loaded ? SGL(@"settings.downloads.reload.message", @"SpotifyAudioProbe is loaded and its download bridge answers.") : SGDownloadsUnavailableReason());
    changed();
}

UIViewController *SGDownloadsSettingsPage(void) {
    if (!SGDownloadsAvailable()) SGDownloadsReloadEngine();
    if (!SGDownloadsAvailable()) {
        SGModRow *why = SGWarningRow(SGL(@"settings.downloads.unavailable.title", @"Downloads are unavailable in this build"),
                                     SGL(@"settings.downloads.unavailable.subtitle", @"Tap to see why"), ^{
            say(SGL(@"settings.downloads.title", @"Downloads"), SGDownloadsUnavailableReason());
        });
        SGModRow *reload = symbolRow(SGActionRow(SGL(@"settings.downloads.reload.title", @"Reload downloads engine"),
            SGL(@"settings.downloads.reload.subtitle", @"Tries the bundled engine again without leaving this page"), ^{ reloadEngine(); }), @"arrow.clockwise.circle", nil);
        SGModRow *downloaded = SGWithSymbol(SGPageRow(SGL(@"settings.downloaded_files.title", @"Downloaded files"), ^UIViewController *{ return SGDownloadedFilesPage(); }), @"folder.fill");
        downloaded.subtitle = SGL(@"settings.downloaded_files.subtitle", @"Browse and export Pixie and lossless downloads");
        SGModRow *lossless = SGWithSymbol(SGPageRow(SGL(@"settings.lossless.downloads.title", @"Lossless downloads"), ^UIViewController *{ return [SLDownloadsPage new]; }), @"music.note.list");
        SGModRow *local = SGSwitchRow(SGL(@"settings.downloads.local_playlist.title", @"Local playlist downloads"),
            SGL(@"settings.downloads.local_playlist.subtitle", @"Show Spotify's playlist download button for local playlist sync"), SGKeyLocalPlaylistDownload);
        return [[SGModPage alloc] initWithTitle:SGL(@"settings.downloads.title", @"Downloads") intro:nil sections:@[
            SGSection(nil, @[why, reload]),
            SGNotedSection(SGL(@"settings.downloads.files.header", @"Files"), @[downloaded, lossless], SGL(@"settings.downloads.files.footer", @"Pixie's downloaded songs are in Documents/Pixie Exports; lossless downloads are in Documents/Lossless. Both folders are also in the Files app under On My iPhone › Spotify.")),
            SGNotedSection(SGL(@"settings.downloads.local_playlist.header", @"Local playlists"), @[local], SGL(@"settings.downloads.local_playlist.footer", @"Spotify's playlist download button only syncs local files over Wi-Fi. Hide it here or keep it visible.")),
            SGSection(SGL(@"settings.downloads.about.header", @"About"), @[SGWithSymbol(SGLinkRow(SGL(@"settings.downloads.about.link", @"Pixie Download Manager"), SGL(@"settings.downloads.about.subtitle", @"Glongq/Vitrine-Pixie, the engine behind this page"), kPixieURL), @"link")]),
        ] footer:nil];
    }

    SGModRow *download = symbolRow(SGActionRow(SGL(@"settings.downloads.action.download", @"Download current track"), SGL(@"settings.downloads.action.download.subtitle", @"The song playing right now"), ^{ SGDownloadsDownloadCurrentTrack(); }), @"arrow.down.circle.fill", nil);
    download.visible = ^BOOL { return !SGDownloadsActive(); };
    NSString *downloadSummary = SGDownloadsSummary();
    NSRange summaryBreak = [downloadSummary rangeOfString:@"\n"];
    NSString *statusSubtitle = summaryBreak.location != NSNotFound ? [downloadSummary substringFromIndex:summaryBreak.location + 1] : downloadSummary;
    if (!statusSubtitle.length) statusSubtitle = SGL(@"settings.downloads.action.status.subtitle", @"A download is running");
    SGModRow *status = symbolRow(SGActionRow(SGL(@"settings.downloads.action.status", @"Track download status"), statusSubtitle, ^{ SGDownloadsDownloadCurrentTrack(); }), @"arrow.down.circle.fill", nil);
    status.visible = ^BOOL { return SGDownloadsActive(); };
    SGModRow *album = symbolRow(SGActionRow(SGL(@"settings.downloads.action.album", @"Download current track's album"), SGL(@"settings.downloads.action.album.subtitle", @"Every track on its album"), ^{ SGDownloadsDownloadCurrentAlbum(); }), @"square.stack.fill", nil);
    SGModRow *check = symbolRow(SGActionRow(SGL(@"settings.downloads.action.check", @"Check current track"), SGL(@"settings.downloads.action.check.subtitle", @"Is it saved for offline listening?"), ^{ SGDownloadsCheckCurrentTrack(); }), @"checkmark.circle.fill", nil);
    SGModRow *cancel = symbolRow(SGActionRow(SGL(@"settings.downloads.action.cancel", @"Cancel download"), nil, ^{ SGDownloadsCancelDownload(); changed(); }), @"xmark.circle.fill", UIColor.systemOrangeColor);
    cancel.visible = ^BOOL { return SGDownloadsActive(); };

    SGModRow *mode = symbolRow(SGStatActionRow(SGL(@"settings.downloads.mode.row.title", @"Configured request mode"), SGL(@"settings.downloads.mode.row.subtitle", @"Mode 0 lets Spotify issue offline licenses"), ^NSString * {
        NSInteger configured = [keyMode()[@"configured_mode"] respondsToSelector:@selector(integerValue)] ? [keyMode()[@"configured_mode"] integerValue] : -1;
        return workingOr(^NSString * { return configured < 0 ? @"?" : configured == 0 ? @"0" : @"1"; });
    }, ^{ if (!busy) requestModeTapped(); }), @"arrow.triangle.2.circlepath", nil);
    SGModRow *quotas = symbolRow(SGStatActionRow(SGL(@"settings.downloads.quota.row.title", @"Refresh quotas and licenses"), SGL(@"settings.downloads.quota.row.subtitle", @"Read only · nothing is reset"), ^NSString * { return busy ? SGL(@"settings.downloads.working", @"Working…") : @""; }, ^{ refreshQuotas(); }), @"arrow.clockwise", nil);
    SGModRow *slots = symbolRow(SGActionRow(SGL(@"settings.downloads.slots.row.title", @"Manage offline device slots"), SGL(@"settings.downloads.slots.row.subtitle", @"Troubleshooting only · may disable old copies' offline access"), ^{ manageSlots(); }), @"externaldrive.badge.person.crop", UIColor.systemOrangeColor);
    SGModRow *enable = symbolRow(SGActionRow(SGL(@"settings.downloads.enable.row.title", @"Enable offline listening on this copy"), SGL(@"settings.downloads.enable.row.subtitle", @"Uses one available device-license slot"), ^{ enableOffline(); }), @"iphone.badge.play", nil);

    SGModRow *log = symbolRow(SGPageRow(SGL(@"settings.downloads.status.title", @"Download status"), ^UIViewController *{ return [SGDownloadsDetailsPage new]; }), @"chart.bar.fill", nil);
    SGModRow *engine = symbolRow(SGStatRow(SGL(@"settings.downloads.engine.title", @"Engine"), ^NSString *{ return SGDownloadsEngineVersion() ?: SGL(@"settings.downloads.engine.missing", @"Unavailable"); }), @"bolt.horizontal.circle", nil);
    SGModRow *reload = symbolRow(SGActionRow(SGL(@"settings.downloads.reload.title", @"Reload downloads engine"), SGL(@"settings.downloads.reload.subtitle.repair", @"Repairs a signer that kept the dylib but dropped its load command"), ^{ reloadEngine(); }), @"arrow.clockwise.circle", nil);
    SGModRow *diagnostics = SGWithSymbol(SGBlockSwitchRow(SGL(@"settings.downloads.diagnostics.title", @"Diagnostics"), SGL(@"settings.downloads.diagnostics.subtitle", @"Detailed passive events, off by default"), ^BOOL {
        return SGDownloadsDiagnosticsEnabled();
    }, ^(BOOL on) {
        SGDownloadsSetDiagnosticsEnabled(on);
    }), @"slider.horizontal.3");
    SGModRow *send = symbolRow(SGActionRow(SGL(@"settings.downloads.send_log.title", @"Send log"), SGL(@"settings.downloads.send_log.subtitle", @"One package: report, events and download history"), ^{ SGDownloadsSendLog(); }), @"square.and.arrow.up", nil);
    SGModRow *resetLog = symbolRow(SGActionRow(SGL(@"settings.downloads.reset_log.title", @"Reset log"), SGL(@"settings.downloads.reset_log.subtitle", @"Clear previous logs and start a fresh history"), ^{ SGDownloadsResetLog(); }), @"trash.fill", nil);

    SGModRow *downloaded = SGWithSymbol(SGPageRow(SGL(@"settings.downloaded_files.title", @"Downloaded files"), ^UIViewController *{ return SGDownloadedFilesPage(); }), @"folder.fill");
    downloaded.subtitle = SGL(@"settings.downloaded_files.subtitle", @"Browse and export Pixie and lossless downloads");
    SGModRow *lossless = SGWithSymbol(SGPageRow(SGL(@"settings.lossless.downloads.title", @"Lossless downloads"), ^UIViewController *{ return [SLDownloadsPage new]; }), @"music.note.list");
    SGModRow *library = symbolRow(SGActionRow(SGL(@"settings.downloads.library.title", @"Offline library"), SGL(@"settings.downloads.library.subtitle", @"Browse downloaded tracks and export audio"), ^{ SGDownloadsOpenOfflineLibrary(SGTopController()); }), @"music.note.list", nil);
    library.visible = ^BOOL { return SGDownloadsHasOfflineLibrary(); };
    SGModRow *autoLike = SGWithSymbol(SGBlockSwitchRow(SGL(@"settings.downloads.auto_like.title", @"Add single-track downloads to Liked Songs"), nil, ^BOOL {
        return SGDownloadsAutoLikeEnabled();
    }, ^(BOOL on) {
        SGDownloadsSetAutoLikeEnabled(on);
    }), @"heart.fill");
    SGModRow *ogg = SGWithSymbol(SGBlockSwitchRow(SGL(@"settings.downloads.ogg.title", @"Use Ogg format"), SGL(@"settings.downloads.ogg.subtitle", @"Applies to future audio exports"), ^BOOL {
        return [SGDownloadsExportFormat() isEqualToString:@"ogg"];
    }, ^(BOOL on) {
        SGDownloadsSetExportFormat(on ? @"ogg" : @"m4a");
    }), @"waveform");
    SGModRow *local = SGSwitchRow(SGL(@"settings.downloads.local_playlist.title", @"Local playlist downloads"), SGL(@"settings.downloads.local_playlist.subtitle", @"Show Spotify's playlist download button for local playlist sync"), SGKeyLocalPlaylistDownload);
    local.symbol = @"arrow.down.doc";

    NSArray<SGModSection *> *sections = @[
        SGNotedSection(SGL(@"settings.downloads.current.header", @"Current track"), @[download, status, album, check, cancel], SGL(@"settings.downloads.current.footer", @"Tracks are saved in Spotify for offline listening.")),
        SGNotedSection(SGL(@"settings.downloads.compatibility.header", @"Download compatibility"), @[mode, quotas, slots, enable],
                       SGL(@"settings.downloads.compatibility.footer", @"5 licenses = up to 5 devices with offline music.\n\nOnly change settings in this menu if downloads are not working.")),
        SGNotedSection(SGL(@"settings.downloads.status.header", @"Status"), @[engine, log, reload], SGL(@"settings.downloads.status.footer", @"The engine is SpotifyAudioProbe.dylib, built for this exact Spotify binary. Reloading it does not touch Spotify downloads.")),
        SGNotedSection(SGL(@"settings.downloads.diagnostics.header", @"Diagnostics"), @[diagnostics, send, resetLog], SGL(@"settings.downloads.diagnostics.footer", @"Enable Diagnostics for detailed passive events.")),
        SGNotedSection(SGL(@"settings.downloads.files.header", @"Files"), @[downloaded, lossless, library, ogg],
                       SGL(@"settings.downloads.files.footer", @"Pixie's downloaded songs are in Documents/Pixie Exports; lossless downloads are in Documents/Lossless. Both folders are also in the Files app under On My iPhone › Spotify.")),
        SGNotedSection(SGL(@"settings.downloads.export.header", @"Export"), @[autoLike], nil),
        SGNotedSection(SGL(@"settings.downloads.local_playlist.header", @"Local playlists"), @[local], SGL(@"settings.downloads.local_playlist.footer", @"Spotify's playlist download button only syncs local files over Wi-Fi. Hide it here or keep it visible.")),
        SGNotedSection(SGL(@"settings.downloads.about.header", @"About"), @[symbolRow(SGLinkRow(SGL(@"settings.downloads.about.link", @"Pixie Download Manager"), SGL(@"settings.downloads.about.subtitle", @"Glongq/Vitrine-Pixie, the engine behind this page"), kPixieURL), @"link", nil)],
                       SGL(@"settings.downloads.about.footer", @"Spotify's own download buttons on playlists, albums and menus work too. Music stays in Spotify's offline storage.")),
    ];
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.downloads.title", @"Downloads") intro:nil sections:sections footer:nil];
}
