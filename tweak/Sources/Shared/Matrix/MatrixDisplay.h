#import <Foundation/Foundation.h>

#define SGKeyMatrixEnabled @"spotihoe.matrix.enabled"
#define SGKeyMatrixDisplayID @"spotihoe.matrix.displayID"
#define SGKeyMatrixDisplayName @"spotihoe.matrix.displayName"
#define SGKeyMatrixSaturation @"spotihoe.matrix.saturationBoost"
#define SGKeyMatrixContrast @"spotihoe.matrix.imageContrast"
#define SGKeyMatrixSharpness @"spotihoe.matrix.imageSharpness"
#define SGKeyMatrixOrientation @"spotihoe.matrix.imageOrientation"
#define SGKeyMatrixMirrored @"spotihoe.matrix.imageMirrored"

NSString *SGMatrixSelectedDisplayName(void);
void SGMatrixSelectDisplay(NSUUID *identifier, NSString *name);
void SGMatrixScanDisplays(void (^done)(NSArray<NSDictionary *> *displays));
void SGMatrixSendCurrentTrack(void);
@class UIViewController;
UIViewController *SGMatrixSettingsPage(void);
