#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#define SGKeyGameMode @"spotihoe.gamemode"
extern NSNotificationName const SGGameModeDidChangeNotification;
BOOL SGGameModeEnabled(void);
void SGGameModeSettingsChanged(void);
NSString *SGGameModeSummary(void);
UIViewController *SGGameModeSettingsPage(void);
