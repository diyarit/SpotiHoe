#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "GameMode.h"

NSNotificationName const SGGameModeDidChangeNotification = @"spotihoe.gamemode.didChange";

BOOL SGGameModeEnabled(void) {
    return SGFlag(SGKeyGameMode, NO);
}

NSString *SGGameModeSummary(void) {
    return SGGameModeEnabled() ? SGL(@"settings.gamemode.summary.on", @"Audio mixing on") : SGL(@"common.off", @"Off");
}

UIViewController *SGGameModeSettingsPage(void) {
    SGModRow *enabled = SGOptionRow(SGL(@"settings.gamemode.toggle.title", @"Game Mode"),
        SGL(@"settings.gamemode.toggle.subtitle", @"Allow Spotify audio to mix with other apps when iOS permits it"), SGKeyGameMode);
    // The policy sentence is too long for a value beside the title: a stat row squeezes "Audio policy" to one letter a line.
    SGModRow *status = [SGModRow new];
    status.title = SGL(@"settings.gamemode.audio_policy.title", @"Audio policy");
    NSString *(^policy)(void) = ^NSString *{
        return SGGameModeEnabled()
            ? SGL(@"settings.gamemode.audio_policy.on", @"SpotiHoe requests Mix With Others. Games can still interrupt or silence Spotify; iOS does not allow SpotiHoe to override another app's audio policy.")
            : SGL(@"settings.gamemode.audio_policy.off", @"Spotify uses its normal audio-session settings.");
    };
    status.subtitle = policy();
    enabled.changed = ^(BOOL on) {
        SGGameModeSettingsChanged();
        status.subtitle = policy();
        [NSNotificationCenter.defaultCenter postNotificationName:SGGameModeDidChangeNotification object:nil];
    };
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.gamemode.title", @"Game Mode")
        intro:SGL(@"settings.gamemode.intro", @"Game Mode asks Spotify's audio session to mix with other apps instead of automatically ducking them. It cannot force playback over a game that takes exclusive audio control.")
        sections:@[SGSection(nil, @[enabled]),
                   SGSection(SGL(@"settings.gamemode.changes.header", @"What it changes"), @[status])]
        footer:SGL(@"settings.gamemode.footer", @"Some games and iOS audio routes still stop background music. If a game interrupts playback, resume Spotify from Control Center or the app. This setting does not bypass iOS restrictions.")];
}
