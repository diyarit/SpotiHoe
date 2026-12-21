#import <Foundation/Foundation.h>

#define SGRKeyMenuIcons @"spotihoe.redesign.menuIcons"
#define SGRKeyPlayerMenuLayout @"spotihoe.redesign.playerMenuLayout"
#define SGRKeyPlayerMenuRows @"spotihoe.redesign.player.menuRows"
#define SGRKeyPlayerMenuCatalog @"spotihoe.redesign.player.menuCatalog"
#define SGRKeyAlbumMenuLayout @"spotihoe.redesign.albumMenuLayout"
#define SGRKeyPlaylistMenuLayout @"spotihoe.redesign.playlistMenuLayout"
#define SGRKeyAlbumMenuCatalog @"spotihoe.redesign.album.menuCatalog"
#define SGRKeyPlaylistMenuCatalog @"spotihoe.redesign.playlist.menuCatalog"
#define SGKeyTrackMenuLayout @"spotihoe.trackMenuLayout"
#define SGKeyNativeAlbumMenuLayout @"spotihoe.native.albumMenuLayout"
#define SGKeyNativePlaylistMenuLayout @"spotihoe.native.playlistMenuLayout"
#define SGKeyTrackMenuCatalog @"spotihoe.track.menuCatalog"
#define SGRSpotifyIDPrefix @"spotify.id:"
#define SGRMenuBulkTranslate @"bulkTranslate"

typedef NSDictionary<NSString *, NSArray<NSString *> *> SGRMenuLayout;
BOOL SGIsMenuLayoutKey(NSString *key);
BOOL SGMenuHasMore(NSString *layoutKey);
SGRMenuLayout *SGRMenuLayoutForKey(NSString *layoutKey);
BOOL SGRMenuLayoutIsDefault(NSString *layoutKey, SGRMenuLayout *layout);
BOOL SGRMenuLayoutValid(NSString *layoutKey, NSDictionary *layout);
NSCountedSet *SGRMenuIdentifiers(NSString *layoutKey);
NSCountedSet *SGRStoredMenuIdentifiers(NSString *layoutKey, NSArray *groups, NSCountedSet *titles);
NSString *SGRSpotifyMenuKey(NSString *layoutKey, NSString *title, NSString *identifier, NSCountedSet *identifiers);
void SGRRecordMenuRows(NSString *layoutKey, NSArray *groups);
SGRMenuLayout *SGRMenuEditorLayout(NSString *layoutKey, NSMutableDictionary<NSString *, NSString *> *spotifyTitles);
BOOL SGRShowMenuIcons(void);
