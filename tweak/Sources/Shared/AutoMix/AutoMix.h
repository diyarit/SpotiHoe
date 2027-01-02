// AutoMix (Mod Settings > AutoMix), under either look: Spotify's own Automix and Crossfade, which its player core
// does by itself, set from one page. Every write goes through Spotify's preferences object, so Settings >
// Playback reads the same values. The mod keeps only what Spotify has no setting for: the switch, the style to
// apply while it is off, and the settings it found when it was turned on.
//
// Turning the switch off puts Spotify's three settings back as they were when it was turned on. While it is on,
// both pages write the same object, so a change made in Spotify's Playback page counts as AutoMix's and goes too.
//
//     AutoMix.x           Spotify's product state, captured; the switch's writes, through Shared/SpotifyPrefs;
//                         the probe, one log line per track change while the switch is on
//     AutoMixSettings.m   its page
//     SGTransitionFacts   cached, read-only facts about the playing -> next transition
#import <UIKit/UIKit.h>
#import "SGTransitionFacts.h"

#define SGKeyAutoMix @"spotihoe.automix"
// SGAutoMixStyle, applied as the switch goes on and kept while it is off.
#define SGKeyAutoMixStyle @"spotihoe.automix.style"
#define SGKeyAutoMixLength @"spotihoe.automix.length"
// Spotify's [automix, crossfade, crossfade time] from before the switch went on; set only while it is on.
#define SGKeyAutoMixSaved @"spotihoe.automix.saved"
#define SGKeyAutoMixSmartShuffle @"spotihoe.automix.smartShuffle"
#define SGKeyAutoMixPreserveQueue @"spotihoe.automix.preserveQueue"
#define SGKeyAutoMixEchoOut @"spotihoe.automix.echoOut"
#define SGKeyAutoMixDualDeck @"spotihoe.automix.dualDeck"
#define SGKeyAutoMixCurveEffects @"spotihoe.automix.curveEffects"
// Where AutoMix applies (Chroma's Where section): contexts it runs in, and whether queued/autoplay songs join in.
#define SGKeyAutoMixPlaylists @"spotihoe.automix.playlists"
#define SGKeyAutoMixLikedSongs @"spotihoe.automix.likedsongs"
#define SGKeyAutoMixAlbums @"spotihoe.automix.albums"
#define SGKeyAutoMixRadio @"spotihoe.automix.radio"
#define SGKeyAutoMixQueue @"spotihoe.automix.queue"
#define SGKeyAutoMixAutoplay @"spotihoe.automix.autoplay"

extern NSNotificationName const SGAutoMixStatusDidChangeNotification;

typedef NS_ENUM(NSInteger, SGAutoMixStyle) { SGAutoMixBeatMatched, SGAutoMixCrossfade };

// Spotify's own playback settings, read and written through its preferences object.
typedef struct {
    BOOL automix;
    BOOL crossfade;
    NSInteger milliseconds;   // the crossfade's length; Spotify's slider moves in whole seconds
} SGTransitionSettings;

// NO until Spotify has read its user's settings, a few seconds into the launch (SGSpotifyPreferences).
BOOL SGTransitionSettingsRead(SGTransitionSettings *settings);
BOOL SGTransitionSettingsWrite(SGTransitionSettings settings);
// Main thread, object nil: one of the three settings was set, by either page or by Spotify itself.
FOUNDATION_EXPORT NSNotificationName const SGTransitionSettingsDidChangeNotification;

// The switch's work: saves Spotify's settings and applies the style, or puts them back.
void SGAutoMixApply(BOOL on);
// Main thread, once Spotify's settings are read: SGAutoMixApply for a switch flipped before they were.
void SGAutoMixReconcile(void);
// The style in effect: Spotify's Automix while the switch is on, the stored one while it is off.
SGAutoMixStyle SGAutoMixCurrentStyle(void);
void SGAutoMixSetStyle(SGAutoMixStyle style);
void SGAutoMixSetSeconds(NSInteger seconds);
// YES on a Premium account, or a Free one under Spoof Premium; YES too before the product state is known.
BOOL SGAutoMixAccountAllows(void);

UIViewController *SGAutoMixSettingsPage(void);
NSString *SGAutoMixSummary(void);   // On or Off, beside the root page's row

// Tier-1 & Tier-2 AutoMix engine APIs
BOOL SGAutoMixEnabled(void);
BOOL SGAutoMixSupportedVersion(NSString *version);
BOOL SGAutoMixRuntimeABISupported(void);
BOOL SGAutoMixTier1Supported(void);
BOOL SGAutoMixContextAllowed(NSString *uri);
NSInteger SGAutoMixBlendSeconds(void);
BOOL SGAutoMixUsesBeatMatching(void);
BOOL SGAutoMixSmartShuffleEnabled(void);
BOOL SGAutoMixPreserveHandQueue(void);
BOOL SGAutoMixEchoOutEnabled(void);
BOOL SGAutoMixDualDeckEnabled(void);
BOOL SGAutoMixCurveEffectsEnabled(void);
BOOL SGAutoMixTrackAllowed(NSString *uri, NSString *provider);
BOOL SGAutoMixHasTransition(NSDictionary *metadata);
NSDictionary *SGAutoMixContextMetadata(NSString *uri, NSDictionary *metadata);
id SGAutoMixCopyContext(id context);
id SGAutoMixCopyRequest(id request, BOOL nested);
id SGAutoMixForcedFlagValue(NSString *key);
// Product-state values Spotify's Smart blend (Mixing tools) checks; non-nil while AutoMix and Spoof Premium are on.
NSDictionary<NSString *, NSString *> *SGAutoMixProductStateValues(void);
NSString *SGAutoMixProductStateValue(NSString *key);
NSData *SGAutoMixConfiguration(NSData *configuration);

// The settings Spotify had before AutoMix wrote its style, kept in SGKeyAutoMixSaved while the switch is on.
BOOL SGAutoMixOriginalTransitionSettings(SGTransitionSettings *settings);
// Bracketing AutoMix's own writes keeps the setter hook from recording them as edits from Spotify's page.
void SGAutoMixBeginInternalPreferencesWrite(void);
void SGAutoMixEndInternalPreferencesWrite(void);

void SGAutoMixPreferencesAvailable(id preferences);
void SGAutoMixPreferenceChanged(id preferences, NSString *key, id value);
void SGAutoMixPlayerStateChanged(id state);
void SGAutoMixPlayerReported(id state);
void SGAutoMixPlaybackLocationChanged(void);
void SGAutoMixPlayerAvailable(id player);
BOOL SGAutoMixApplyCurrentPlayback(void);
BOOL SGAutoMixPreviewTransition(void);
void SGAutoMixSettingsChanged(void);
void SGAutoMixRestorePreferences(void);
NSString *SGAutoMixStatus(void);
NSString *SGAutoMixLastTransition(void);
NSString *SGAutoMixTransitionDetails(void);
id SGAutoMixSpotifyPreferences(void);
void SGAutoMixTriggerSmartShuffle(BOOL interactive);
void SGAutoMixSwitchToCrossfadeFallback(void);
NSString *SGAutoMixTelemetrySummary(void);
NSString *SGAutoMixShuffleStatus(void);
BOOL SGAutoMixMixWindow(double *outStart, double *outEnd, NSString **outNext);
