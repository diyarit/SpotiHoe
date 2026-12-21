// Album: parts of the album page hidden one switch each, and the cover behind its header (Album.x).
// An unset switch is off.
#import <UIKit/UIKit.h>

#define SGKeyAlbumBackdrop @"spotihoe.albumBackdrop"

#define SGHideAlbumExplore @"spotihoe.hide.albumExplore"
#define SGHideAlbumAddTo @"spotihoe.hide.albumAddTo"
#define SGHideAlbumDownload @"spotihoe.hide.albumDownload"
#define SGHideAlbumMore @"spotihoe.hide.albumMore"

#define SGHideAlbumMoreBy @"spotihoe.hide.albumMoreBy"
#define SGHideAlbumVideos @"spotihoe.hide.albumVideos"
#define SGHideAlbumConcerts @"spotihoe.hide.albumConcerts"
#define SGHideAlbumMerch @"spotihoe.hide.albumMerch"
#define SGHideAlbumYouMightLike @"spotihoe.hide.albumYouMightLike"

UIViewController *SGAlbumSettingsPage(void);   // opened from the Home & Library page
