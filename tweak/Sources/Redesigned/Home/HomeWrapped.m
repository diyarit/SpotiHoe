#import "HomeWrapped.h"

NSString *const SGRKeyWrappedBannerDismissed = @"spotihoe.redesign.home.wrappedBannerDismissed";

BOOL SGRHomeWrappedBannerDismissed(void) {
    return YES;
}

void SGRHomeWrappedBannerAttach(UIViewController *page, UIView *header) {
    (void)page;
    (void)header;
}

void SGRHomeWrappedBannerAttachFromList(UIScrollView *list, UIView *header) {
    (void)list;
    (void)header;
}

void SGRHomeWrappedBannerProgress(CGFloat progress) {
    (void)progress;
}
