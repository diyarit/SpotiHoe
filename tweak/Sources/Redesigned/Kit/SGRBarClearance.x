// Page lists stay the height of the window. The now playing card and the tab bar float over them,
// and the bottom inset lets the last row scroll clear of those bars. Shortening the list leaves a
// black strip under it, and holding that height in setFrame fights the layout that puts it back.
#import "SGRBarClearance.h"
#import "Core/SGCore.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import <objc/runtime.h>

static char kBottomExtra, kBottomWritten;
static __weak UIWindow *sg_walkWindow;
static CGRect sg_walkBounds;
static CFTimeInterval sg_walkAt;
static CGFloat sg_walkCovered;

static BOOL viewShown(UIView *view, UIWindow *window) {
    if (!view || view.window != window) return NO;
    for (UIView *cursor = view; cursor; cursor = cursor.superview) {
        if (cursor.hidden || cursor.alpha < 0.01) return NO;
        if (cursor == window) return YES;
    }
    return NO;
}

static CGFloat barsCovered(UIWindow *window) {
    CGFloat covered = 0;
    UIView *glass = nil;
    SGRNowPlayingCardSource(&glass);
    if (viewShown(glass, window) && glass.bounds.size.height > 1) {
        CGRect card = [window convertRect:glass.bounds fromView:glass];
        if (CGRectGetMinY(card) >= CGRectGetMaxY(window.bounds) * 0.5 &&
            CGRectGetMinY(card) < CGRectGetMaxY(window.bounds) && CGRectGetMaxY(card) > 0)
            covered = MAX(covered, CGRectGetMaxY(window.bounds) - CGRectGetMinY(card));
    }
    CFTimeInterval now = CFAbsoluteTimeGetCurrent();
    CGFloat walked = 0;
    if (sg_walkWindow == window && CGRectEqualToRect(sg_walkBounds, window.bounds) && now - sg_walkAt < 0.2) {
        walked = sg_walkCovered;
    } else {
        Class tabClass = NSClassFromString(@"_TtC23NavigationUI_TabBarImpl10TabBarView");
        __block CGFloat barTop = CGRectGetMaxY(window.bounds);
        SGForEachView(window, ^(UIView *view) {
            BOOL tab = tabClass && [view isKindOfClass:tabClass];
            BOOL playing = [view.accessibilityIdentifier isEqualToString:@"SPTNowPlayingBar"];
            if ((!tab && !playing) || view.bounds.size.height < 8 || !viewShown(view, window)) return;
            CGFloat top = CGRectGetMinY([window convertRect:view.bounds fromView:view]);
            // Sidebars and top bars start in the upper half; only bottom chrome clears the last rows.
            if (top < CGRectGetMaxY(window.bounds) * 0.5) return;
            barTop = MIN(barTop, top);
        });
        walked = CGRectGetMaxY(window.bounds) - barTop;
        sg_walkWindow = window;
        sg_walkBounds = window.bounds;
        sg_walkAt = now;
        sg_walkCovered = walked;
    }
    return MAX(covered, walked);
}

void SGRClearScrollAboveBars(UIScrollView *scroll) {
    if (!scroll) return;
    UIWindow *window = scroll.window;
    if (!window || scroll.bounds.size.height < 80) return;
    if (scroll.bounds.size.width < window.bounds.size.width * 0.8) return;

    CGFloat clear = barsCovered(window);
    NSNumber *written = objc_getAssociatedObject(scroll, &kBottomWritten);
    CGFloat prior = [objc_getAssociatedObject(scroll, &kBottomExtra) doubleValue];
    CGFloat system = scroll.contentInset.bottom;
    if (written && fabs(scroll.contentInset.bottom - written.doubleValue) < 0.5)
        system = MAX(0, scroll.contentInset.bottom - prior);
    CGFloat extra = MAX(0, clear - system);
    CGFloat bottom = system + extra;
    if (fabs(scroll.contentInset.bottom - bottom) < 0.5 && written) return;
    UIEdgeInsets inset = scroll.contentInset;
    inset.bottom = bottom;
    scroll.contentInset = inset;
    UIEdgeInsets indicator = scroll.verticalScrollIndicatorInsets;
    indicator.bottom = inset.bottom;
    scroll.verticalScrollIndicatorInsets = indicator;
    objc_setAssociatedObject(scroll, &kBottomExtra, @(extra), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(scroll, &kBottomWritten, @(bottom), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
