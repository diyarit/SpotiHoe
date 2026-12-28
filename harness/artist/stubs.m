#import "../shared/redesigned-page-stubs.m"
#import "../shared/no-music-spectrum.h"

#import "../album/motion-player-double.h"
#import "Shared/Haptics/Haptics.h"

void SGPlayFeedback(SGFeedback feedback) {}
NSURL *artistHarnessRoute;
BOOL SGOpenSpotifyURI(NSURL *uri) { artistHarnessRoute = uri; return YES; }

// Shared/AlbumQueue/AlbumQueueMenu.x: a tapped album header ⋯ records its album for the menu; no menu here.
void SGAlbumQueueMarkSource(UIView *view) {}
// Album/AlbumField.x: the page is in no navigation controller here.
void SGRClearPageNavigationBar(UIView *view) {}
BOOL SGMotionAppleMusicOn(void) { return YES; }
// ArtistHeader.x's download row and concerts line live outside this harness.
BOOL SGPixieCanShowArtistDownloads(void) { return NO; }
void SGPixieShowArtistDownloads(NSString *uri, NSString *name, UIViewController *presenter) { (void)uri; (void)name; (void)presenter; }
void SGRArtistConcerts(id info, UIView *page, NSString *name, void (^changed)(void)) { (void)info; (void)page; (void)name; (void)changed; }
