// The scene every harness's window goes into. iOS 27 kills an app whose Info.plist declares a scene
// manifest without a scene delegate. The harness still makes its window in didFinishLaunching, and the
// window moves into the scene once the scene connects. Listed in a harness's build.sh with the scene
// manifest naming SGRHarnessScene.
#import <UIKit/UIKit.h>

@interface SGRHarnessScene : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SGRHarnessScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    id delegate = UIApplication.sharedApplication.delegate;
    UIWindow *window = nil;
    if ([delegate respondsToSelector:@selector(window)]) window = [delegate performSelector:@selector(window)];
    // Some harness delegates keep their windows in locals or create them on activation; a scene still needs a window
    // for the app to become active and deliver applicationDidBecomeActive.
    if (!window) {
        window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        window.rootViewController = [UIViewController new];
    }
    window.windowScene = (UIWindowScene *)scene;
    self.window = window;
    [window makeKeyAndVisible];
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    // Let UIKit finish marking the application active before harness checks read applicationState; a run-loop timer
    // (not a dispatch block) keeps nested run loops in the checks able to drain the main queue.
    [NSTimer scheduledTimerWithTimeInterval:0 repeats:NO block:^(NSTimer *timer) {
        id delegate = UIApplication.sharedApplication.delegate;
        if ([delegate respondsToSelector:@selector(applicationDidBecomeActive:)])
            [delegate applicationDidBecomeActive:UIApplication.sharedApplication];
    }];
}
- (void)sceneWillResignActive:(UIScene *)scene {
    id delegate = UIApplication.sharedApplication.delegate;
    if ([delegate respondsToSelector:@selector(applicationWillResignActive:)])
        [delegate applicationWillResignActive:UIApplication.sharedApplication];
}
@end
