// The player's open and close, told from the appearance callbacks of a controller inside the player,
// which UIKit sends as the presentation or the dismissal begins, whatever animates it; the transition
// coordinator says when it is over, a canceled swipe included. Spotify 9.1.78 presents the player
// through SPTBarInteractivePresentationController, never through NowPlaying_ViewPageImpl's
// Show/CloseFullscreenAnimatedTransitioning animators, whose hooks never once fired.
#import "Core/SGCore.h"
#import "PlayerEvents.h"

NSString *const SGPlayerTransitionNotification = @"spotihoe.playerTransition";
NSString *const SGPlayerTransitionEndedNotification = @"spotihoe.playerTransitionEnded";
static CFTimeInterval sg_transitionEnds;
static NSUInteger sg_transitionGeneration;
static BOOL sg_playerOpen;
static NSUInteger sg_dismissWatch;

// A close that never finishes leaves NowPlayingOverlayContainer in `disappearing` and its
// UITransitionView over the app, so taps land on the leftover transition instead of the screen
// underneath. Foregrounding does not clear that. Once the player is already off screen, or the
// dismissal has sat unfinished with no finger down, finish it without another animation.
static const NSTimeInterval kDismissCheck = 0.5;
static const NSTimeInterval kDismissClosed = 3.0;
static const NSTimeInterval kDismissHeld = 6.0;

static UIViewController *presentedRoot(UIViewController *unit) {
    UIViewController *presented = unit;
    while (presented.parentViewController) presented = presented.parentViewController;
    return presented;
}

static BOOL playerTouching(UIView *view) {
    if (!view) return NO;
    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)view;
        if (scroll.tracking || scroll.dragging) return YES;
    }
    for (UIGestureRecognizer *gesture in view.gestureRecognizers) {
        if (gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateChanged) return YES;
    }
    for (UIView *sub in view.subviews) {
        if (playerTouching(sub)) return YES;
    }
    return NO;
}

static BOOL playerVisuallyClosed(UIView *view) {
    if (!view.window) return YES;
    CALayer *drawn = view.layer.presentationLayer;
    if (view.alpha < 0.05 || (drawn && drawn.opacity < 0.05)) return YES;
    CGRect frame = [view convertRect:view.bounds toView:nil];
    if (drawn) frame = [view.superview convertRect:drawn.frame toView:nil];
    return frame.origin.y > view.window.bounds.size.height * 0.55;
}

static void finishStalledDismissal(UIViewController *presented, NSUInteger token, NSUInteger attempt) {
    if (token != sg_dismissWatch || !presented.isBeingDismissed) return;
    UIViewController *presenter = presented.presentingViewController;
    if (!presenter) return;
    SGLog(@"player dismissal stalled; finishing it");
    [presenter dismissViewControllerAnimated:NO completion:nil];
    if (attempt == 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (token != sg_dismissWatch || !presented.isBeingDismissed) return;
            UIViewController *again = presented.presentingViewController;
            if (!again) return;
            SGLog(@"player dismissal still stalled; finishing it again");
            [again dismissViewControllerAnimated:NO completion:nil];
        });
    }
}

static void watchDismissal(UIViewController *unit, NSUInteger token, CFTimeInterval started) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kDismissCheck * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (token != sg_dismissWatch) return;
        UIViewController *presented = presentedRoot(unit);
        if (!presented.isBeingDismissed) return;
        if (playerTouching(presented.viewIfLoaded)) {
            watchDismissal(unit, token, CACurrentMediaTime());
            return;
        }
        NSTimeInterval waited = CACurrentMediaTime() - started;
        BOOL closed = playerVisuallyClosed(presented.viewIfLoaded);
        if (waited < (closed ? kDismissClosed : kDismissHeld)) {
            watchDismissal(unit, token, started);
            return;
        }
        finishStalledDismissal(presented, token, 0);
    });
}

CFTimeInterval SGPlayerTransitionEnds(void) {
    return sg_transitionEnds > CACurrentMediaTime() ? sg_transitionEnds : 0;
}

static void announceTransition(UIViewController *unit, BOOL animated, BOOL opening, NSString *what) {
    id<UIViewControllerTransitionCoordinator> coordinator = unit.transitionCoordinator;
    NSUInteger generation = ++sg_transitionGeneration;
    BOOL wasActive = sg_transitionEnds > 0;
    BOOL stateChanged = sg_playerOpen != opening;
    sg_playerOpen = opening;
    if (!animated || !coordinator) {
        sg_transitionEnds = 0;
        if (wasActive || stateChanged)
            [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionEndedNotification object:nil];
        return;
    }
    NSTimeInterval duration = MAX(0.1, coordinator.transitionDuration);
    sg_transitionEnds = CACurrentMediaTime() + duration;
    [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionNotification object:nil];
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (generation != sg_transitionGeneration) return;
        sg_transitionEnds = 0;
        if (context.isCancelled) sg_playerOpen = !opening;
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTransitionEndedNotification object:nil];
    }];
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"player %@ over %.2fs, by its appearance callbacks", what, duration); });
}

%hook _TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    sg_dismissWatch++;
    announceTransition((UIViewController *)self, animated, YES, @"opens");
}
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    announceTransition((UIViewController *)self, animated, NO, @"closes");
    UIViewController *presented = presentedRoot((UIViewController *)self);
    if (!presented.isBeingDismissed) return;
    NSUInteger token = ++sg_dismissWatch;
    watchDismissal((UIViewController *)self, token, CACurrentMediaTime());
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC21NowPlaying_ScrollImpl27NPVBackgroundViewController"]);
}
