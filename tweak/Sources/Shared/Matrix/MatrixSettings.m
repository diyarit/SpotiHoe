#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "MatrixDisplay.h"

static void selectFromScan(UIViewController *owner) {
    SGMatrixScanDisplays(^(NSArray<NSDictionary *> *displays) {
        if (!displays.count) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.matrix.no_displays.title", @"No displays found")
                                                                           message:SGL(@"settings.matrix.no_displays.message", @"Turn on the iDotMatrix display and scan again.")
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleDefault handler:nil]];
            UIViewController *presenter = owner.presentedViewController ?: owner;
            SGPresentDark(alert);
            [presenter presentViewController:alert animated:YES completion:nil];
            return;
        }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:SGL(@"settings.matrix.choose_display.title", @"Choose a display")
                                                                       message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        for (NSDictionary *display in displays) {
            NSString *name = display[@"name"] ?: @"iDotMatrix";
            [sheet addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                NSUUID *identifier = [[NSUUID alloc] initWithUUIDString:display[@"id"]];
                if (identifier) SGMatrixSelectDisplay(identifier, name);
            }]];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        UIViewController *presenter = owner.presentedViewController ?: owner;
        SGPresentDark(sheet);
        [presenter presentViewController:sheet animated:YES completion:nil];
    });
}

UIViewController *SGMatrixSettingsPage(void) {
    SGModRow *enabled = SGOptionRow(SGL(@"settings.matrix.stream.title", @"Stream album artwork"),
                                    SGL(@"settings.matrix.stream.subtitle", @"Send Spotify's current cover to an iDotMatrix display"), SGKeyMatrixEnabled);
    enabled.changed = ^(BOOL on) { (void)on; if (on) SGMatrixSendCurrentTrack(); };
    SGModRow *scan = SGActionRow(SGL(@"settings.matrix.choose.title", @"Choose display"),
                                 SGL(@"settings.matrix.choose.subtitle", @"Scan for an iDotMatrix or iPixel device"), ^{
        UIViewController *owner = SGTopController();
        if (!owner) return;
        selectFromScan(owner);
    });
    SGModRow *send = SGActionRow(SGL(@"settings.matrix.send.title", @"Send current artwork"),
                                 SGL(@"settings.matrix.send.subtitle", @"Update the display from the track playing now"), ^{ SGMatrixSendCurrentTrack(); });
    SGModRow *selected = SGStatRow(SGL(@"settings.matrix.selected.title", @"Selected display"),
                                   ^NSString *{ return SGMatrixSelectedDisplayName() ?: SGL(@"settings.matrix.none_selected", @"None selected"); });

    SGModRow *saturation = SGSliderRow(SGL(@"settings.matrix.saturation.title", @"Saturation boost"),
        SGL(@"settings.matrix.saturation.subtitle", @"OpenMatrix-style colour boost"),
        0, 3, 0.1,
        ^double { id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyMatrixSaturation]; return value ? [(NSNumber *)value doubleValue] : 1.0; },
        ^(double value) { [NSUserDefaults.standardUserDefaults setDouble:value forKey:SGKeyMatrixSaturation]; SGMatrixSendCurrentTrack(); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.2f×", value]; });
    SGModRow *contrast = SGSliderRow(SGL(@"settings.matrix.contrast.title", @"Contrast"),
        SGL(@"settings.matrix.contrast.subtitle", @"OpenMatrix-style tonal contrast"),
        0, 3, 0.1,
        ^double { id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyMatrixContrast]; return value ? [(NSNumber *)value doubleValue] : 1.0; },
        ^(double value) { [NSUserDefaults.standardUserDefaults setDouble:value forKey:SGKeyMatrixContrast]; SGMatrixSendCurrentTrack(); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.2f×", value]; });
    SGModRow *sharpness = SGSliderRow(SGL(@"settings.matrix.sharpness.title", @"Sharpness"),
        SGL(@"settings.matrix.sharpness.subtitle", @"Neighbour-based edge enhancement"),
        0, 3, 0.1,
        ^double { id value = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyMatrixSharpness]; return value ? [(NSNumber *)value doubleValue] : 0.0; },
        ^(double value) { [NSUserDefaults.standardUserDefaults setDouble:value forKey:SGKeyMatrixSharpness]; SGMatrixSendCurrentTrack(); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.2f", value]; });
    SGModRow *orientation = SGMenuRow(SGL(@"settings.matrix.orientation.title", @"Orientation"), @[@"0°", @"90°", @"180°", @"270°"],
        ^NSString *{ NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:SGKeyMatrixOrientation]; switch (value) { case 90: return @"90°"; case 180: return @"180°"; case 270: return @"270°"; default: return @"0°"; } },
        ^(NSInteger index) { NSInteger values[] = {0, 90, 180, 270}; [NSUserDefaults.standardUserDefaults setInteger:values[index] forKey:SGKeyMatrixOrientation]; SGMatrixSendCurrentTrack(); });
    SGModRow *mirror = SGOptionRow(SGL(@"settings.matrix.mirror.title", @"Mirror horizontally"),
                                   SGL(@"settings.matrix.mirror.subtitle", @"Flip the album artwork horizontally"), SGKeyMatrixMirrored);
    mirror.changed = ^(BOOL on) { (void)on; SGMatrixSendCurrentTrack(); };

    NSArray<SGModRow *> *connection = @[
        SGWithSymbol(enabled, @"rectangle.3.group.bubble.left"),
        SGWithSymbol(selected, @"dot.radiowaves.left.and.right"),
        SGWithSymbol(scan, @"antenna.radiowaves.left.and.right"),
        SGWithSymbol(send, @"square.and.arrow.up")
    ];
    NSArray<SGModRow *> *adjustments = @[
        SGWithSymbol(saturation, @"circle.lefthalf.filled"),
        SGWithSymbol(contrast, @"circle.hexagongrid.fill"),
        SGWithSymbol(sharpness, @"sparkles.rectangle.stack"),
        SGWithSymbol(orientation, @"rotate.right"),
        SGWithSymbol(mirror, @"rectangle.lefthalf.inset.filled")
    ];
    return [[SGModPage alloc] initWithTitle:@"iDotMatrix" intro:nil sections:@[
        SGNotedSection(SGL(@"settings.matrix.section.display", @"Display"), connection, nil),
        SGNotedSection(SGL(@"settings.matrix.section.adjustments", @"Image adjustments"), adjustments,
                       SGL(@"settings.matrix.adjustments.footer", @"Matches the OpenMatrix cover crop and post-processing controls."))
    ] footer:nil];
}
