// Player > Buttons (Chroma 1.3.0's hideChat and hideBan): Spotify's AI chat entry point and its X
// "Don't play this" button on the title row.
//
// The chat entry point is driven by Spotify's Martini player flags and drawn by a view carrying an id
// with npv_agent_button / floating_chat in it; both are put away while hideChat is on, and the view is
// hidden again on each player layout pass so Spotify drawing it back does not show it. hideBan keeps the
// X out of the player's title-row menu (PlayerMenu.m), where the ⋯ already stands in its slot.
#import "Core/SGCore.h"
#import "Core/SGFlagForce.h"
#import "Core/SGViewTree.h"
#import "Player.h"

NSNotificationName const SGRPlayerButtonsDidChangeNotification = @"spotihoe.redesign.player.buttons.didChange";

static char kHiddenByChatKey;

static BOOL chatEntryView(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier.lowercaseString;
    if (identifier.length && ([identifier containsString:@"npv_agent_button"] ||
                              [identifier containsString:@"floating_chat"] ||
                              [identifier containsString:@"chat_entry"] ||
                              [identifier containsString:@"agent_button"]))
        return YES;
    NSString *cls = NSStringFromClass(view.class);
    return [cls containsString:@"NPVAgentButton"] || [cls containsString:@"FloatingChat"];
}

static void applyChatButton(UIView *root) {
    if (!root) return;
    BOOL on = SGFlag(SGRKeyPlayerHideChat, NO);
    SGForEachView(root, ^(UIView *view) {
        if (on) {
            if (!chatEntryView(view)) return;
            objc_setAssociatedObject(view, &kHiddenByChatKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.hidden = YES;
            view.alpha = 0;
            view.userInteractionEnabled = NO;
        } else if (objc_getAssociatedObject(view, &kHiddenByChatKey)) {
            objc_setAssociatedObject(view, &kHiddenByChatKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.hidden = NO;
            view.alpha = 1;
            view.userInteractionEnabled = YES;
        }
    });
}

static void applyAllWindows(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) applyChatButton(window);
    }
}

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    applyChatButton(((UIViewController *)self).viewIfLoaded);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGFlagForcer force = ^id(NSString *key) {
        if (!SGFlag(SGRKeyPlayerHideChat, NO)) return nil;
        if ([key isEqualToString:@"ios-martini-npvcardprovider-impl.floating_chat_entry_point_enabled"] ||
            [key isEqualToString:@"ios-martini-npvcardprovider-impl.npv_agent_button_enabled"])
            return @NO;
        return nil;
    };
    SGRegisterFlagForcer(YES, force, force);
    [NSNotificationCenter.defaultCenter addObserverForName:SGRPlayerButtonsDidChangeNotification object:nil queue:[NSOperationQueue mainQueue]
                                                usingBlock:^(NSNotification *note) { applyAllWindows(); }];
    SGRequireClasses(@[@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController"]);
}
