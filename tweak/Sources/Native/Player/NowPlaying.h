// The native look's player: Spotify's full screen player with the artwork background and glass header
// buttons (Player.x), the glass lyrics card (LyricsCard.x), the gestures' hookup (PlayerGestures.x), the parts of it to hide (PlayerDeclutter.x)
// and its pull held off while the progress bar is scrubbed (PlayerScrub.x). The glass
// lyrics page is Native/Lyrics/LyricsPage.x's and shares SGKeyLyricsCard ("Glass lyrics").
#import <UIKit/UIKit.h>

#define SGKeyPlayer @"spotihoe.player"
#define SGKeyPlayerBackdrop @"spotihoe.playerBackdrop"
#define SGKeyLyricsCard @"spotihoe.lyricsCard"

// Whether the view belongs to one of the player's artwork cells, rather than an album header.
BOOL SGInPlayerCover(UIView *view);

// Parts of the player to hide, one switch each (PlayerDeclutter.x). An unset switch is off.
#define SGHideShuffle @"spotihoe.hide.shuffle"
#define SGHideRepeat @"spotihoe.hide.repeat"
#define SGHideConnect @"spotihoe.hide.connect"
#define SGHideShare @"spotihoe.hide.share"
#define SGHideQueue @"spotihoe.hide.queue"
#define SGHideAddTo @"spotihoe.hide.addTo"
#define SGHideLyricsInline @"spotihoe.hide.lyricsInline"
#define SGHideLyricsCard @"spotihoe.hide.lyricsCard"
#define SGHideAboutArtist @"spotihoe.hide.aboutArtist"
#define SGHideRelatedVideos @"spotihoe.hide.relatedVideos"
#define SGHideSongDNA @"spotihoe.hide.songDNA"
#define SGHideLiveEvents @"spotihoe.hide.liveEvents"
#define SGHideExploreArtist @"spotihoe.hide.exploreArtist"
#define SGHideCredits @"spotihoe.hide.credits"
#define SGHideMerch @"spotihoe.hide.merch"
#define SGHideRecommendations @"spotihoe.hide.recommendations"

@class SGModRow, SGModSection;
// PlayerSettings.m: the player screen's sections of the Player page, the Queue & devices page and the
// "Glass lyrics" row of the Lyrics page.
NSArray<SGModSection *> *SGNativePlayerScreenSections(void);
UIViewController *SGQueueSettingsPage(void);
SGModRow *SGGlassLyricsRow(void);
