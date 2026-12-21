#pragma once
#import <Foundation/Foundation.h>

void SAPInstallNativeOffline(void);
__attribute__((visibility("default"))) NSDictionary *SAPKeyRequestModeReport(void);
__attribute__((visibility("default"))) void SAPSetKeyRequestMode(NSInteger mode, void (^completion)(BOOL changed, NSString *reason));
void SAPReadNativeOfflineQuota(void (^completion)(NSDictionary *));
void SAPPrepareNativeOffline(BOOL (^stillRequested)(void), void (^completion)(BOOL, NSString *));
BOOL SAPSubmitNativeAlbumDownload(NSString *albumURI,NSArray<NSString *> *trackURIs,NSString **reason);
// User-confirmed export refresh only. Return means invocation, not completion.
BOOL SAPResetNativeEntityDownload(NSString *uri,NSString **reason);
NSDictionary *SAPNativeOfflineReport(void);
void SAPSampleNativeOffline(void);
void SAPReadNativeTrackState(NSString *uri);
// Read-only offline state for `uri`: -1 unknown, 0 none, 1 waiting, 2 downloading, 3 downloaded, 4 error.
__attribute__((visibility("default"))) void SAPReadTrackOfflineState(NSString *uri, void (^completion)(NSInteger code));
