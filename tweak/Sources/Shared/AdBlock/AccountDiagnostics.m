// Per-launch account-state diagnostics: which hooks installed or skipped, rewrite/session counters,
// the raw server account attributes seen before the Spoof Premium rewrite, and the live-config viewer.
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "AdBlock.h"

static NSLock *diagLock(void) {
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

static NSMutableDictionary<NSString *, NSDictionary *> *hookGroups;
static NSMutableDictionary<NSString *, NSNumber *> *rewriteCounts;
static NSMutableDictionary<NSString *, NSNumber *> *sessionCounts;
static NSMutableDictionary<NSString *, NSString *> *rawAccount;
static NSArray<NSString *> *rawOrder;
static NSDate *lastRewrite;

static NSDictionary<NSString *, NSNumber *> *bump(NSMutableDictionary<NSString *, NSNumber *> *counts, NSString *kind) {
    if (!kind.length) return nil;
    counts[kind] = @([counts[kind] unsignedLongLongValue] + 1);
    return counts;
}

void SGAccountDiagSetHooks(NSString *group, NSArray<NSString *> *installed, NSArray<NSString *> *skipped) {
    if (!group.length) return;
    NSDictionary *entry = @{@"installed" : installed ?: @[], @"skipped" : skipped ?: @[]};
    [diagLock() lock];
    if (!hookGroups) hookGroups = [NSMutableDictionary dictionary];
    hookGroups[group] = entry;
    [diagLock() unlock];
}

void SGAccountDiagNoteRewrite(NSString *kind) {
    if (!kind.length) return;
    [diagLock() lock];
    if (!rewriteCounts) rewriteCounts = [NSMutableDictionary dictionary];
    bump(rewriteCounts, kind);
    lastRewrite = [NSDate date];
    [diagLock() unlock];
}

void SGAccountDiagNoteSession(NSString *kind) {
    if (!kind.length) return;
    [diagLock() lock];
    if (!sessionCounts) sessionCounts = [NSMutableDictionary dictionary];
    bump(sessionCounts, kind);
    [diagLock() unlock];
}

void SGAccountDiagCaptureRawAccount(NSString *product, NSString *catalogue, NSString *type, NSString *ads) {
    if (!product.length && !catalogue.length && !type.length && !ads.length) return;
    [diagLock() lock];
    if (!rawAccount) rawAccount = [NSMutableDictionary dictionary];
    if (product.length) rawAccount[@"product"] = product;
    if (catalogue.length) rawAccount[@"catalogue"] = catalogue;
    if (type.length) rawAccount[@"type"] = type;
    if (ads.length) rawAccount[@"ads"] = ads;
    [diagLock() unlock];
}

NSDictionary<NSString *, id> *SGAccountDiagSnapshot(void) {
    [diagLock() lock];
    NSDictionary *hooks = [hookGroups copy] ?: @{};
    NSDictionary *rewrites = [rewriteCounts copy] ?: @{};
    NSDictionary *session = [sessionCounts copy] ?: @{};
    NSDictionary *raw = [rawAccount copy] ?: @{};
    NSDate *when = lastRewrite;
    [diagLock() unlock];
    return @{@"hooks" : hooks, @"rewrites" : rewrites, @"session" : session, @"raw" : raw,
             @"lastRewrite" : when ?: NSNull.null};
}

static NSString *rawAccountSummary(NSDictionary *raw) {
    if (!raw.count) return SGL(@"settings.privacy.diagnostics.server_unknown", @"Not observed yet");
    NSString *type = raw[@"type"], *product = raw[@"product"], *catalogue = raw[@"catalogue"];
    NSString *main = type ?: product ?: catalogue ?: @"";
    // Messaging nil returns 0 (NSOrderedSame), so only compare non-empty values.
    if ((type.length && [type caseInsensitiveCompare:@"premium"] == NSOrderedSame)
        || (product.length && [product caseInsensitiveCompare:@"premium"] == NSOrderedSame)
        || (catalogue.length && [catalogue caseInsensitiveCompare:@"premium"] == NSOrderedSame))
        return SGL(@"settings.privacy.diagnostics.server_premium", @"Premium");
    if (main.length) return [NSString stringWithFormat:SGL(@"settings.privacy.diagnostics.server_free", @"Free (%@)"), main];
    return SGL(@"settings.privacy.diagnostics.server_other", @"Other");
}

static NSString *rawAccountDetail(NSDictionary *raw) {
    if (!raw.count) return @"—";
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *key in @[@"type", @"product", @"catalogue", @"ads"]) {
        if (raw[key]) [parts addObject:[NSString stringWithFormat:@"%@=%@", key, raw[key]]];
    }
    return parts.count ? [parts componentsJoinedByString:@" · "] : @"—";
}

static UIViewController *hookDetailPage(NSString *group) {
    NSDictionary *state = SGAccountDiagSnapshot();
    NSDictionary *entry = state[@"hooks"][group] ?: @{};
    NSArray<NSString *> *installed = entry[@"installed"] ?: @[];
    NSArray<NSString *> *skipped = entry[@"skipped"] ?: @[];
    NSMutableArray<SGModRow *> *installedRows = [NSMutableArray array];
    NSMutableArray<SGModRow *> *skippedRows = [NSMutableArray array];
    for (NSString *name in installed) [installedRows addObject:SGStatRow(name, ^NSString *{ return SGL(@"settings.privacy.diagnostics.hook_installed", @"Installed"); })];
    for (NSString *name in skipped) [skippedRows addObject:SGStatRow(name, ^NSString *{ return SGL(@"settings.privacy.diagnostics.hook_skipped", @"Skipped"); })];
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (installedRows.count) [sections addObject:SGSection(SGL(@"settings.privacy.diagnostics.hooks.installed", @"Installed"), installedRows)];
    if (skippedRows.count) [sections addObject:SGSection(SGL(@"settings.privacy.diagnostics.hooks.skipped_header", @"Skipped"), skippedRows)];
    if (!sections.count) [sections addObject:SGSection(nil, @[SGStatRow(SGL(@"settings.privacy.diagnostics.hooks.none", @"No hooks recorded"), ^NSString *{ return @"—"; })])];
    return [[SGModPage alloc] initWithTitle:group intro:nil sections:sections footer:nil];
}

static NSUInteger liveConfigLineCount(void) {
    NSURL *folder = SGDataRoot(NSCachesDirectory);
    NSURL *url = folder ? [folder URLByAppendingPathComponent:@"live-config.txt"] : nil;
    NSString *text = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
    if (!text.length) return 0;
    __block NSUInteger count = 0;
    [text enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        (void)line; (void)stop; count++;
    }];
    return count;
}

UIViewController *SGAccountDiagnosticsPage(void) {
    NSDictionary *state = SGAccountDiagSnapshot();
    NSDictionary *raw = state[@"raw"] ?: @{};
    NSDictionary *hooks = state[@"hooks"] ?: @{};
    NSDictionary *rewrites = state[@"rewrites"] ?: @{};
    NSDictionary *session = state[@"session"] ?: @{};
    NSMutableArray<SGModRow *> *accountRows = [NSMutableArray arrayWithObjects:
        SGStatRow(SGL(@"settings.privacy.diagnostics.spoof_premium", @"Spoof Premium"), ^NSString *{ return SGHidden(SGKeyFakePremium) ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off"); }),
        SGStatRow(SGL(@"settings.privacy.diagnostics.server_account", @"Server account"), ^NSString *{ return rawAccountSummary(SGAccountDiagSnapshot()[@"raw"]); }),
        SGStatRow(SGL(@"settings.privacy.diagnostics.raw_account", @"Raw attributes"), ^NSString *{ return rawAccountDetail(SGAccountDiagSnapshot()[@"raw"]); }),
        nil];

    NSMutableArray<SGModRow *> *hookRows = [NSMutableArray array];
    for (NSString *group in [hooks.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        SGModRow *row = SGStatRow(group, ^NSString *{
            NSDictionary *entry = SGAccountDiagSnapshot()[@"hooks"][group] ?: @{};
            return [NSString stringWithFormat:SGL(@"settings.privacy.diagnostics.hooks.format", @"%lu installed · %lu skipped"),
                    (unsigned long)[entry[@"installed"] count], (unsigned long)[entry[@"skipped"] count]];
        });
        row.page = ^{ return hookDetailPage(group); };
        [hookRows addObject:row];
    }
    if (!hookRows.count) {
        [hookRows addObject:SGStatRow(SGL(@"settings.privacy.diagnostics.hooks.none", @"No hooks recorded"), ^NSString *{ return @"—"; })];
    }

    NSArray<NSString *> *rewriteKinds = @[@"Attributes", @"Remote config", @"Plan overview", @"Plan row", @"Plan badge",
                                          @"Bootstrap/customize", @"Subscription page", @"Client messages", @"Feeds"];
    NSMutableArray<SGModRow *> *rewriteRows = [NSMutableArray array];
    for (NSString *kind in rewriteKinds) {
        [rewriteRows addObject:SGStatRow(kind, ^NSString *{
            return @([SGAccountDiagSnapshot()[@"rewrites"][kind] unsignedLongLongValue]).stringValue;
        })];
    }
    [rewriteRows addObject:SGStatRow(SGL(@"settings.privacy.diagnostics.last_rewrite", @"Last rewrite"), ^NSString *{
        id value = SGAccountDiagSnapshot()[@"lastRewrite"];
        if (![value isKindOfClass:NSDate.class]) return @"—";
        static NSDateFormatter *formatter;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            formatter = [NSDateFormatter new];
            formatter.dateStyle = NSDateFormatterNoStyle;
            formatter.timeStyle = NSDateFormatterMediumStyle;
        });
        return [formatter stringFromDate:(NSDate *)value];
    })];

    NSArray<NSString *> *sessionKinds = @[@"Blocked logouts", @"Blocked Ably actions", @"Token expiry extensions"];
    NSMutableArray<SGModRow *> *sessionRows = [NSMutableArray array];
    for (NSString *kind in sessionKinds) {
        [sessionRows addObject:SGStatRow(kind, ^NSString *{
            return @([SGAccountDiagSnapshot()[@"session"][kind] unsignedLongLongValue]).stringValue;
        })];
    }

    SGModRow *live = SGPageRow(SGL(@"settings.privacy.diagnostics.live.title", @"Live configuration"),
                               ^UIViewController *{ return SGAccountLiveConfigPage(); });
    live.subtitle = SGL(@"settings.privacy.diagnostics.live.subtitle", @"Search, copy or share Caches/SpotiHoe/live-config.txt");
    live.value = ^{
        NSUInteger count = liveConfigLineCount();
        return count ? [NSString stringWithFormat:SGL(@"settings.privacy.diagnostics.live.count", @"%lu entries"), (unsigned long)count] : SGL(@"settings.privacy.diagnostics.live.missing", @"Not written yet");
    };

    (void)state; (void)raw; (void)rewrites; (void)session;
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.privacy.diagnostics.title", @"State diagnostics") intro:nil sections:@[
        SGSection(SGL(@"settings.privacy.diagnostics.account.header", @"Account"), accountRows),
        SGNotedSection(SGL(@"settings.privacy.diagnostics.hooks.header", @"Hooks"), hookRows,
                       SGL(@"settings.privacy.diagnostics.hooks.footer", @"Per-selector installation status from this launch.")),
        SGSection(SGL(@"settings.privacy.diagnostics.rewrites.header", @"Rewrites"), rewriteRows),
        SGSection(SGL(@"settings.privacy.diagnostics.session.header", @"Session"), sessionRows),
        SGSection(nil, @[live]),
    ] footer:SGL(@"settings.privacy.diagnostics.footer", @"Counts are for this launch and reset on the next app start.")];
}

@interface SGAccountLiveConfigController : UIViewController <UISearchBarDelegate>
@end

@implementation SGAccountLiveConfigController {
    UISearchBar *_search;
    UITextView *_text;
    NSString *_raw;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = SGL(@"settings.privacy.diagnostics.live.title", @"Live configuration");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = UIColor.blackColor;
    _search = [UISearchBar new];
    _search.searchBarStyle = UISearchBarStyleMinimal;
    _search.placeholder = SGL(@"settings.privacy.diagnostics.live.search", @"Filter configuration keys and values");
    _search.delegate = self;
    _search.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    [self.view addSubview:_search];
    _text = [UITextView new];
    _text.backgroundColor = UIColor.clearColor;
    _text.textColor = UIColor.whiteColor;
    _text.editable = NO;
    _text.selectable = YES;
    _text.alwaysBounceVertical = YES;
    _text.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    _text.textContainerInset = UIEdgeInsetsMake(8, 12, 16, 12);
    [self.view addSubview:_text];
    NSURL *folder = SGDataRoot(NSCachesDirectory);
    NSURL *url = folder ? [folder URLByAppendingPathComponent:@"live-config.txt"] : nil;
    _raw = (url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil) ?: @"";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(closePage)];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.privacy.diagnostics.live.copy", @"Copy") style:UIBarButtonItemStylePlain target:self action:@selector(copyText)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(shareText)],
    ];
    [self reload];
}

- (void)closePage {
    if (self.navigationController.presentingViewController)
        [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    else
        [self.navigationController popViewControllerAnimated:YES];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat width = self.view.bounds.size.width;
    CGFloat top = safe.top;
    _search.frame = CGRectMake(safe.left, top, width - safe.left - safe.right, 44);
    CGFloat y = CGRectGetMaxY(_search.frame);
    _text.frame = CGRectMake(safe.left, y, width - safe.left - safe.right, self.view.bounds.size.height - y - safe.bottom);
}

- (void)reload {
    NSString *query = [_search.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    if (!query.length) {
        _text.text = _raw.length ? _raw : SGL(@"settings.privacy.diagnostics.live.missing", @"Not written yet");
        return;
    }
    NSMutableArray<NSString *> *matched = [NSMutableArray array];
    [_raw enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
        (void)stop;
        if ([line.lowercaseString containsString:query]) [matched addObject:line];
    }];
    _text.text = matched.count ? [matched componentsJoinedByString:@"\n"] : SGL(@"settings.privacy.diagnostics.live.no_match", @"No matching configuration entries.");
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    (void)searchBar; (void)text;
    [self reload];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

- (void)copyText {
    UIPasteboard.generalPasteboard.string = _text.text ?: @"";
    [_search resignFirstResponder];
}

- (void)shareText {
    NSString *text = _text.text ?: @"";
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = self.view.bounds;
    [self presentViewController:share animated:YES completion:nil];
}
@end

UIViewController *SGAccountLiveConfigPage(void) {
    return [SGAccountLiveConfigController new];
}
