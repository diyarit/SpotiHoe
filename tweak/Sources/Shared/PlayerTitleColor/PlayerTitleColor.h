#import <UIKit/UIKit.h>

// The player title's solid color (0xRRGGBB) and moving finish (0 = solid, 1-11 the animated palettes).
#define SGKeyPlayerTitleColor @"spotihoe.playerTitleColor.rgb"
#define SGKeyPlayerTitleColorMode @"spotihoe.playerTitleColor.mode"
extern NSNotificationName const SGPlayerTitleColorDidChangeNotification;
UIViewController *SGPlayerTitleColorSettingsPage(void);

// Applies the stored finish to one title label; tracking keeps it applied across Spotify's own updates.
void SGPlayerTitleColorTrackLabel(UILabel *label);
void SGPlayerTitleColorTrackTitleInView(UIView *host);
void SGPlayerTitleColorRefreshAll(void);
