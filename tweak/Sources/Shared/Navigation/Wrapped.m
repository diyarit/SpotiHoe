#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Links.h"
#import "Wrapped.h"

static NSURL *wrappedRoute(void) {
    return [NSURL URLWithString:@"spotify:datastories:wrapped"];
}

static NSURL *nativeWrappedRoute(void) {
    return [NSURL URLWithString:@"spotify:datastories:wrapped:native"];
}

static void sayHowToFindIt(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ sayHowToFindIt(); });
        return;
    }
    UIViewController *top = SGTopController();
    if (!top || top.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.wrapped.unavailable.title", @"Couldn't open Wrapped")
        message:SGL(@"settings.mod.wrapped.unavailable.message", @"Open Spotify's search and enter spotify:datastories:wrapped. If Wrapped is live for your account, the story opens directly.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [top presentViewController:alert animated:YES completion:nil];
}

void SGRunSpotifyWrapped(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ SGRunSpotifyWrapped(); });
        return;
    }
    NSURL *primary = wrappedRoute(), *native = nativeWrappedRoute();
    if (SGOpenSpotifyURI(primary) || SGOpenSpotifyURI(native)) return;
    [UIApplication.sharedApplication openURL:primary options:@{} completionHandler:^(BOOL opened) {
        if (opened) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:native options:@{} completionHandler:^(BOOL nativeOpened) {
                if (!nativeOpened) sayHowToFindIt();
            }];
        });
    }];
}
