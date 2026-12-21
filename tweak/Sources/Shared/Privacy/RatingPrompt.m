// Blocks StoreKit rating prompts (ported from EeveeSpotifyReincarnated's GPL-3.0 RatingPromptBlock.x.swift).
// On unless switched off under Privacy; read at launch.
#import <UIKit/UIKit.h>
#import <StoreKit/StoreKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Privacy.h"

static void SGRatingPromptBlocked(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
}

__attribute__((constructor)) static void SGInstallRatingPromptBlock(void) {
    if (!SGEnabled(SGKeyBlockRating)) return;
    Class cls = NSClassFromString(@"SKStoreReviewController");
    if (!cls) return;
    for (NSString *name in @[@"requestReview", @"requestReviewInScene:"]) {
        SEL selector = NSSelectorFromString(name);
        Method method = class_getClassMethod(cls, selector);
        if (!method) continue;
        method_setImplementation(method, (IMP)SGRatingPromptBlocked);
    }
}
