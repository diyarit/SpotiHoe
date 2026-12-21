// Downloads (Mod Settings > Playback & local files > Downloads): Spotify's own offline downloads through the
// bundled Pixie companion, the lossless downloader's folder and the locally saved playlist feature. Ported and
// adapted from PwEevee's Shared/Downloads/Downloads.h (GPL-3.0) for SpotiHoe's NativeDownloads exports.
#import <UIKit/UIKit.h>

// Posted on main when a download starts, ends or changes state so the page refreshes.
extern NSNotificationName const SGDownloadsDidChangeNotification;

// EeveeSpotifyReincarnated's local playlist download (GPL-3.0): when off, Spotify's playlist download button
// is hidden and the account attributes do not claim offline entitlement. On unless switched off.
#define SGKeyLocalPlaylistDownload @"spotihoe.downloads.localPlaylist"

BOOL SGDownloadsAvailable(void);
BOOL SGDownloadsActive(void);
NSString *SGDownloadsSummary(void);
NSString *SGDownloadsEngineVersion(void);
BOOL SGDownloadsReloadEngine(void);
void SGDownloadsDownloadCurrentTrack(void);
void SGDownloadsDownloadCurrentAlbum(void);
void SGDownloadsCheckCurrentTrack(void);
void SGDownloadsCancelDownload(void);
BOOL SGDownloadsDiagnosticsEnabled(void);
void SGDownloadsSetDiagnosticsEnabled(BOOL enabled);
void SGDownloadsSendLog(void);
void SGDownloadsResetLog(void);
void SGDownloadsRefreshJournal(void);
NSDictionary *SGDownloadsSnapshot(void);
NSString *SGDownloadsCompatibilityText(NSDictionary *report);
void SGDownloadsRefreshCompatibility(void (^completion)(NSDictionary *report));
void SGDownloadsPreviewSlots(void (^completion)(NSDictionary *plan, NSString *error));
void SGDownloadsReleaseSlots(NSString *planID, NSArray *cacheIDs, void (^completion)(NSDictionary *result, NSString *error));
void SGDownloadsEnableOffline(void (^completion)(NSDictionary *result, NSString *error));
void SGDownloadsRestoreKeyMode(void (^completion)(BOOL changed, NSString *reason));
void SGDownloadsLoadDetails(BOOL journal, void (^completion)(NSDictionary *value));
BOOL SGDownloadsHasOfflineLibrary(void);
void SGDownloadsOpenOfflineLibrary(UIViewController *presenter);
BOOL SGDownloadsAutoLikeEnabled(void);
void SGDownloadsSetAutoLikeEnabled(BOOL enabled);
NSString *SGDownloadsExportFormat(void);
void SGDownloadsSetExportFormat(NSString *format);
NSString *SGDownloadsUnavailableReason(void);

UIViewController *SGDownloadsSettingsPage(void);
