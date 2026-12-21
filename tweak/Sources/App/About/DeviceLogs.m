#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "About.h"

@interface SGDeviceLogsPageController : SGPage
@property (nonatomic, copy) NSString *contents;
@end

@implementation SGDeviceLogsPageController

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = SGL(@"settings.mod.device_logs.title", @"Device logs");
    self.contents = SGLogContents();
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:SGL(@"settings.mod.device_logs.copy", @"Copy")
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self action:@selector(copyLogs)];
    UIBarButtonItem *share = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
                                                                           target:self action:@selector(shareLogs)];
    UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                                                                             target:self action:@selector(refreshLogs)];
    self.navigationItem.rightBarButtonItems = @[share, refresh];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    UIView *note = SGNote(SGL(@"settings.mod.device_logs.note", @"Logs are stored locally and keep the most recent lines. They may contain diagnostic details; nothing is shared unless you choose Copy or Share."));
    self.tableView.tableHeaderView = note;
    SGFitNote(self.tableView, note, 12, 8);
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshLogs];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return 1;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    return CGFLOAT_MIN;
}

- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    return MAX(280, table.bounds.size.height - table.adjustedContentInset.top - table.adjustedContentInset.bottom - 48);
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"device-logs");
    UITextView *text = (UITextView *)[cell.contentView viewWithTag:7101];
    if (!text) {
        text = [[UITextView alloc] initWithFrame:CGRectZero];
        text.tag = 7101;
        text.translatesAutoresizingMaskIntoConstraints = NO;
        text.backgroundColor = UIColor.clearColor;
        text.textColor = UIColor.whiteColor;
        text.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
        text.textContainerInset = UIEdgeInsetsZero;
        text.textContainer.lineFragmentPadding = 0;
        text.editable = NO;
        text.selectable = YES;
        text.scrollEnabled = YES;
        text.showsVerticalScrollIndicator = YES;
        [cell.contentView addSubview:text];
        [NSLayoutConstraint activateConstraints:@[
            [text.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:8],
            [text.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-8],
            [text.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
            [text.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12],
        ]];
    }
    text.text = self.contents.length ? self.contents : SGL(@"settings.mod.device_logs.empty", @"No diagnostics have been recorded yet.");
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    return cell;
}

- (void)refreshLogs {
    self.contents = SGLogContents();
    [self.tableView reloadData];
}

- (void)copyLogs {
    UIPasteboard.generalPasteboard.string = self.contents ?: @"";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.device_logs.copied.title", @"Logs copied")
                                                                   message:SGL(@"settings.mod.device_logs.copied.message", @"The recent diagnostics are on the clipboard.")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)shareLogs {
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[self.contents ?: @""] applicationActivities:nil];
    UIView *anchor = self.navigationController.navigationBar ?: self.view;
    share.popoverPresentationController.sourceView = anchor;
    share.popoverPresentationController.sourceRect = CGRectMake(anchor.bounds.size.width - 1, anchor.bounds.size.height - 1, 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}

@end

UIViewController *SGDeviceLogsPage(void) {
    return [SGDeviceLogsPageController new];
}
