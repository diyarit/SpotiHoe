// Page harnesses have no accent/repaint hooks or player transitions.
#import <UIKit/UIKit.h>
UIColor *harnessPageAccent;
UIColor *SGRAccentColor(void) { return harnessPageAccent; }
__weak UIView *sgr_nowPlayingRoot = nil;
NSHashTable<UIView *> *sgr_nowPlayingPainted = nil;
__weak UIView *sgr_lyricsCardRoot = nil;
__weak UIView *sgr_lyricsPageRoot = nil;
__weak UIView *sgr_playlistRoot = nil;
__weak UIView *sgr_albumRoot = nil;
__weak UIView *sgr_artistRoot = nil;
CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    if (radius) *radius = 0;
    (void)host;
    return CGRectNull;
}
void SGRClearScrollAboveBars(UIScrollView *scroll) { (void)scroll; }
BOOL SGRPlayerIsTransitioning(void) { return NO; }
void SGRObservePlayerTransition(id owner, void (^changed)(id owner)) {}
