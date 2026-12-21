// Artist: parts of the artist page hidden one switch each (Artist.x). An unset switch is off.
#import <UIKit/UIKit.h>

#define SGKeyArtistPhotoFade @"spotihoe.artistPhotoFade"

#define SGHideArtistExplore @"spotihoe.hide.artistExplore"
#define SGHideArtistFollow @"spotihoe.hide.artistFollow"
#define SGHideArtistMore @"spotihoe.hide.artistMore"
#define SGHideArtistShuffle @"spotihoe.hide.artistShuffle"
#define SGHideArtistVerified @"spotihoe.hide.artistVerified"
#define SGHideArtistListeners @"spotihoe.hide.artistListeners"

#define SGHideArtistTabBar @"spotihoe.hide.artistTabBar"

#define SGHideArtistLikedSongs @"spotihoe.hide.artistLikedSongs"
#define SGHideArtistPopular @"spotihoe.hide.artistPopular"
#define SGHideArtistPick @"spotihoe.hide.artistPick"
#define SGHideArtistReleases @"spotihoe.hide.artistReleases"
#define SGHideArtistFeaturing @"spotihoe.hide.artistFeaturing"
#define SGHideArtistVideos @"spotihoe.hide.artistVideos"
#define SGHideArtistAbout @"spotihoe.hide.artistAbout"
#define SGHideArtistPlaylists @"spotihoe.hide.artistPlaylists"
#define SGHideArtistFansAlsoLike @"spotihoe.hide.artistFansAlsoLike"
#define SGHideArtistAppearsOn @"spotihoe.hide.artistAppearsOn"
#define SGHideArtistDiscoveredOn @"spotihoe.hide.artistDiscoveredOn"

UIViewController *SGArtistSettingsPage(void);   // opened from the Home & Library page

// ArtistDownloads.m: the download button in Spotify's own artist action row while Pixie is loaded.
void SGArtistUpdateDownloads(UIView *header);
