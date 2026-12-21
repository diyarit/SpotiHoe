#import <math.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "PlayerTitleColor.h"

NSNotificationName const SGPlayerTitleColorDidChangeNotification = @"spotihoe.playerTitleColor.didChange";

static NSInteger titleColorRGB(void) {
    return SGInt(SGKeyPlayerTitleColor, 0xFFFFFF);
}

UIViewController *SGPlayerTitleColorSettingsPage(void) {
    __block __weak SGModPage *weakPage = nil;
    NSString *pickTitle = SGL(@"settings.player_title_color.pick.title", @"Title color");
    SGModRow *colorRow = SGStatActionRow(pickTitle,
        SGL(@"settings.player_title_color.pick.subtitle", @"Pick any solid color for the Now Playing title"), ^NSString *{
            return [NSString stringWithFormat:@"#%06lX", (long)titleColorRGB()];
        }, ^{
            SGPickColor(pickTitle, titleColorRGB(), ^(NSInteger rgb) {
                SGSetInt(SGKeyPlayerTitleColor, rgb);
                [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTitleColorDidChangeNotification object:nil];
                [weakPage.tableView reloadData];
            });
        });
    colorRow.swatch = ^UIColor *{ return SGColorRGB(titleColorRGB()); };

    NSArray<NSString *> *effects = @[
        SGL(@"settings.player_title_color.effect.solid", @"Solid"),
        SGL(@"settings.player_title_color.effect.rainbow", @"Rainbow"),
        SGL(@"settings.player_title_color.effect.neon_flow", @"Neon Flow"),
        SGL(@"settings.player_title_color.effect.ocean", @"Ocean"),
        SGL(@"settings.player_title_color.effect.sunset", @"Sunset"),
        SGL(@"settings.player_title_color.effect.aurora", @"Aurora"),
        SGL(@"settings.player_title_color.effect.fire", @"Fire"),
        SGL(@"settings.player_title_color.effect.ice", @"Ice"),
        SGL(@"settings.player_title_color.effect.candy", @"Candy"),
        SGL(@"settings.player_title_color.effect.gold", @"Gold"),
        SGL(@"settings.player_title_color.effect.emerald", @"Emerald"),
        SGL(@"settings.player_title_color.effect.cyber", @"Cyber"),
    ];
    SGModRow *mode = SGChoiceRow(SGL(@"settings.player_title_color.effect.title", @"Color effect"), nil,
                                 SGKeyPlayerTitleColorMode, effects, 0);
    mode.chosen = ^(NSInteger index) {
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerTitleColorDidChangeNotification object:nil];
    };

    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.player_title_color.title", @"Player title color")
        intro:SGL(@"settings.player_title_color.intro", @"Choose a solid title color or a moving finish. The same effect follows the track in the full player and the mini player.")
        sections:@[SGSection(nil, @[colorRow, mode])]
        footer:SGL(@"settings.player_title_color.footer", @"Eleven animated finishes are available. Solid uses the color selected above.")];
    weakPage = page;
    return page;
}
