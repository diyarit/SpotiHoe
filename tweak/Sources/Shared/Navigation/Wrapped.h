#import <Foundation/Foundation.h>

// Opens Spotify's Wrapped story through the in-process dispatcher, then the native story route,
// then the system opener. If none accepts it, says what to search for instead.
// Adapted from PwEevee's Wrapped route (GPL-3.0).
void SGRunSpotifyWrapped(void);
