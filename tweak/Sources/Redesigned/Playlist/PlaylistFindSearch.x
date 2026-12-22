#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Playlist.h"

static BOOL sg_pullFindKeyboard;
void SGRPlaylistPullFindFocus(void) { sg_pullFindKeyboard = YES; }

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGBelowiOS26()) return;
    SGRPassController(NSClassFromString(@"ListUXPlatform_FreeTierPlaylistImpl.FTPSearchViewController"), ^(UIViewController *page) {
        if (!sg_pullFindKeyboard) return;
        static char key;
        UIView *field = SGRFindByIdentifier(page.viewIfLoaded, @"PL.SearchViewController.SearchBar", &key);
        if (![field isKindOfClass:UITextField.class] || !field.window) return;
        sg_pullFindKeyboard = NO;
        [(UITextField *)field becomeFirstResponder];
    });
    SGRPassView(NSClassFromString(@"SPTSearchBar"), ^(UIView *bar) {
        if (![bar isKindOfClass:UISearchBar.class] || ![bar.accessibilityIdentifier isEqual:@"PL.SearchViewController.SearchBar"]) return;
        UIView *field = ((UISearchBar *)bar).searchTextField;
        SGForEachView(bar, ^(UIView *view) {
            if ([view isKindOfClass:NSClassFromString(@"_UISearchBarSearchFieldBackgroundView")])
                SGRGlassFlatBox(view, NO);
            else if ([view isKindOfClass:NSClassFromString(@"_UISearchBarBackground")]) view.alpha = 0;
            else if ([view isKindOfClass:UIButton.class] && ![view isDescendantOfView:field]) SGRGlassFlatBox(view, NO);
        });
    });
}
