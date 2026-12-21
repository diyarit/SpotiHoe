// A single Lossless download row lives in Spotify's context-menu footer.
#import <UIKit/UIKit.h>

static NSString *const kSGLosslessFooterID = @"SGLosslessFooter";

// Places a mod row in the menu footer, stacking several of the mod's own rows in one container (for
// example Pixie's Download and Lossless's Download lossless in the native player menu). A footer Spotify
// owns, or one of another unknown class, still takes precedence.
static inline BOOL SGContextFooterPlace(UITableView *table, UIView *row, CGFloat width, CGFloat rowHeight) {
    UIView *box = row.superview;
    if (![box.accessibilityIdentifier isEqualToString:kSGLosslessFooterID]) {
        UIView *footer = table.tableFooterView;
        if ([footer.accessibilityIdentifier isEqualToString:kSGLosslessFooterID]) {
            box = footer;
        } else if (!footer || footer.bounds.size.height < 1) {
            box = [UIView new];
            box.accessibilityIdentifier = kSGLosslessFooterID;
            box.backgroundColor = UIColor.clearColor;
        } else if ([NSStringFromClass(footer.class) hasPrefix:@"SG"]) {
            box = [UIView new];
            box.accessibilityIdentifier = kSGLosslessFooterID;
            box.backgroundColor = UIColor.clearColor;
            [footer removeFromSuperview];
            footer.frame = CGRectMake(0, 0, width, MAX(footer.bounds.size.height, 1));
            [box addSubview:footer];
        } else {
            return NO;
        }
        [box addSubview:row];
    }
    CGFloat total = 0;
    for (UIView *child in box.subviews) total += (child == row ? rowHeight : MAX(child.bounds.size.height, 1));
    BOOL changed = table.tableFooterView != box || fabs(box.bounds.size.width - width) > 0.5 ||
        fabs(box.bounds.size.height - total) > 0.5 || fabs(row.frame.size.width - width) > 0.5 ||
        fabs(row.frame.size.height - rowHeight) > 0.5;
    BOOL childChanged = NO;
    CGFloat y = 0;
    for (UIView *child in box.subviews) {
        CGFloat h = child == row ? rowHeight : MAX(child.bounds.size.height, 1);
        CGRect frame = CGRectMake(0, y, width, h);
        if (!CGRectEqualToRect(child.frame, frame)) { childChanged = YES; break; }
        y += h;
    }
    if (changed || childChanged) {
        [UIView performWithoutAnimation:^{
            CGFloat offset = 0;
            for (UIView *child in box.subviews) {
                CGFloat h = child == row ? rowHeight : MAX(child.bounds.size.height, 1);
                child.frame = CGRectMake(0, offset, width, h);
                offset += h;
            }
            box.frame = CGRectMake(0, 0, width, offset);
            table.tableFooterView = box;
            [table invalidateIntrinsicContentSize];
            [table layoutIfNeeded];
        }];
    }
    return YES;
}

static inline BOOL SGLosslessFooterPlace(UITableView *table, UIControl *row, CGFloat width, CGFloat rowHeight) {
    return SGContextFooterPlace(table, row, width, rowHeight);
}
