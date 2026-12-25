// EeveeSpotifyReincarnated's ServerSidedReminder (GPL-3.0), adapted to SpotiHoe: the local playlist
// download button can be hidden (Playlist.x / PlaylistHeader.x), the account attributes claim offline
// only while it is on (AdBlock/Premium.m), and a tap on the playlist download button explains the
// server-sided limit instead of opening a dead end when neither Pixie nor Spoof Premium can handle it.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Downloads.h"

static BOOL sg_forwardPlaylistDownload;

static void sg_localDownloadPopup(UIButton *button, SEL action, id target, UIEvent *event) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"downloads.local_playlist.popup.title", @"Playlist downloading")
        message:SGL(@"downloads.local_playlist.popup.message", @"Native playlist downloading is server-sided and is not available with this tweak. You can download podcast episodes and local playlists though.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    __weak UIButton *weakButton = button;
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"downloads.local_playlist.popup.action", @"Download local playlist") style:UIAlertActionStyleDefault handler:^(UIAlertAction *picked) {
        (void)picked;
        UIButton *live = weakButton;
        if (!live) return;
        // The tap was held back so Spotify would not start a server-sided playlist download.
        // Local playlist sync is Spotify's own button, so send that tap through.
        sg_forwardPlaylistDownload = YES;
        [live sendAction:action to:target forEvent:event];
        sg_forwardPlaylistDownload = NO;
    }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void sg_highQualityPopup(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"downloads.high_quality.popup.title", @"Very high audio quality")
        message:SGL(@"downloads.high_quality.popup.message", @"Very high audio quality is server-sided and is not available with this tweak.")
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static BOOL sg_isPlaylistDownloadButton(UIView *view) {
    Class actionView = NSClassFromString(@"_TtC35ListUXPlatform_FreeTierPlaylistImplP33_0FBF7F603415652909A2EEC13496CA7D10ActionView");
    if (!actionView) return NO;
    BOOL hasDownload = NO;
    for (UIView *current = view; current; current = current.superview) {
        NSString *identifier = current.accessibilityIdentifier;
        NSString *label = current.accessibilityLabel;
        NSString *hint = current.accessibilityHint;
        if ([identifier hasPrefix:@"DownloadButton.Granular."] ||
            [label caseInsensitiveCompare:@"Download"] == NSOrderedSame ||
            [hint rangeOfString:@"tap to download and make available offline" options:NSCaseInsensitiveSearch].location != NSNotFound)
            hasDownload = YES;
        if ([current isKindOfClass:actionView]) return hasDownload;
        if ([current isKindOfClass:UIStackView.class]) return NO;
    }
    return NO;
}

%hook UIButton
- (void)sendAction:(SEL)action to:(id)target forEvent:(UIEvent *)event {
    if (!sg_forwardPlaylistDownload && action == NSSelectorFromString(@"performAction") && sg_isPlaylistDownloadButton(self)) {
        if (!SGEnabled(SGKeyLocalPlaylistDownload)) return;
        if (!SGDownloadsAvailable() && !SGHidden(SGKeyFakePremium)) {
            sg_localDownloadPopup(self, action, target, event);
            return;
        }
    }
    %orig;
}
%end

// Server-sided quality and download reminders from EeveeSpotifyReincarnated's ServerSidedReminder.
__attribute__((constructor)) static void SGInstallServerSidedReminders(void) {
    Method quality = class_getInstanceMethod(NSClassFromString(@"StreamQualitySettingsSection"), NSSelectorFromString(@"shouldResetSelection"));
    if (quality && method_getNumberOfArguments(quality) == 2) {
        char type[2] = {0}; method_getReturnType(quality, type, sizeof(type));
        if (type[0] == 'B') method_setImplementation(quality, imp_implementationWithBlock(^BOOL(id self) {
            (void)self;
            sg_highQualityPopup();
            return YES;
        }));
    }
    Class row = NSClassFromString(@"_TtC15Settings_ECMKit30ListRowInteractionListenerView");
    Method perform = class_getInstanceMethod(row, NSSelectorFromString(@"performAction"));
    if (perform && method_getNumberOfArguments(perform) == 2) {
        IMP original = method_getImplementation(perform);
        SEL selector = NSSelectorFromString(@"performAction");
        method_setImplementation(perform, imp_implementationWithBlock(^(id self) {
            UILabel *label = [[(UIView *)self subviews].firstObject isKindOfClass:UILabel.class] ? (UILabel *)[(UIView *)self subviews].firstObject : nil;
            if (label.accessibilityLabel.length && [label.accessibilityLabel hasSuffix:@"Premium"]) {
                sg_highQualityPopup();
                return;
            }
            ((void (*)(id, SEL))original)(self, selector);
        }));
    }
}
