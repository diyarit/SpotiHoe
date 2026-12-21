// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "SGShaderPort.h"
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"

UIImage *SGCloverTile(void) {
    static UIImage *tile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        CGRect box = CGRectMake(0, 0, 29, 29);
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:box.size];
        tile = [[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [[UIColor colorWithRed:.045 green:.075 blue:.065 alpha:1] setFill];
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:7] fill];
            CGContextRef c = ctx.CGContext;
            CGContextTranslateCTM(c, 14.5, 14.5);
            CGContextRotateCTM(c, -M_PI / 12);
            UIBezierPath *leaf = [UIBezierPath bezierPath];
            [leaf moveToPoint:CGPointMake(0, -.55)];
            [leaf addCurveToPoint:CGPointMake(0, -9.5) controlPoint1:CGPointMake(-10, -7)
                     controlPoint2:CGPointMake(-3.2, -14)];
            [leaf addCurveToPoint:CGPointMake(0, -.55) controlPoint1:CGPointMake(3.2, -14)
                     controlPoint2:CGPointMake(10, -7)];
            [leaf closePath];
            for (int i = 0; i < 4; i++) {
                [[UIColor colorWithRed:.18 green:i % 2 ? .78 : .95 blue:.48 alpha:1] setFill];
                [leaf fill];
                CGContextRotateCTM(c, M_PI_2);
            }
        }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    });
    return tile;
}

static NSString *spotTitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.settings.player", @"Player shader");
        case SGShaderPortSpotTabBar: return nil;
        case SGShaderPortSpotLyrics: return SGL(@"clover.settings.lyrics", @"Lyrics shader");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.settings.lock", @"Lock Screen shader");
    }
}

static NSString *spotSubtitle(SGShaderPortSpot spot) {
    switch (spot) {
        case SGShaderPortSpotPlayer: return SGL(@"clover.settings.player_note", @"Draws over the player background");
        case SGShaderPortSpotTabBar: return nil;
        case SGShaderPortSpotLyrics: return SGL(@"clover.settings.lyrics_note", @"Styles lyrics or their background in the player, full screen and landscape");
        case SGShaderPortSpotLockScreen: return SGL(@"clover.settings.lock_note", @"Replaces Lock Screen artwork and lyrics until turned off");
    }
    return nil;
}

static UIViewController *parameters(SGShaderPortSpot spot) {
    SGPortShader *shader = SGShaderPortPick(spot);
    NSMutableArray *rows = [NSMutableArray array];
    for (SGPortShaderParam *p in shader.params) {
        void (^change)(double) = ^(double value) {
            if (p.value == (float)value) return;
            p.value = value;
            [NSUserDefaults.standardUserDefaults setDouble:value forKey:p.preference];
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        };
        SGModRow *row = nil;
        if (p.color) {
            row = SGStatActionRow(p.label, nil, ^{ return [NSString stringWithFormat:@"#%06X",(unsigned)p.value]; }, ^{
                SGPickColor(p.label,p.value,^(NSInteger rgb) { change(rgb); });
            });
            row.swatch = ^{ return SGColorRGB(p.value); };
        } else if (p.toggle || p.options.count) {
            NSArray *choices = p.toggle ? @[SGL(@"common.off", @"Off"), SGL(@"common.on", @"On")] : p.options;
            row = SGMenuRow(p.label,choices,^{
                return choices[MIN((NSUInteger)MAX(0,p.value),choices.count-1)];
            },^(NSInteger index) { change(index); });
        } else if (p.maximum > p.minimum && p.step > 0) {
            row = SGSliderRow(p.label,nil,p.minimum,p.maximum,p.step,^{ return (double)p.value; },change,
                ^(double value) { return [NSString stringWithFormat:@"%.4g",value]; });
        }
        if (row) [rows addObject:row];
    }
    if (rows.count) {
        [rows addObject:SGActionRow(SGL(@"clover.settings.reset", @"Reset to defaults"),nil,^{
            for (SGPortShaderParam *p in shader.params) {
                [NSUserDefaults.standardUserDefaults removeObjectForKey:p.preference];
                p.value = p.initial;
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortDidChangeNotification object:@(spot)];
        })];
    }
    NSString *title = shader.name ?: spotTitle(spot);
    NSString *intro = rows.count ? nil : SGL(@"clover.settings.no_params", @"Select a shader with adjustable parameters first.");
    NSArray *sections = rows.count ? @[SGSection(nil,rows)] : @[];
    return [[SGModPage alloc] initWithTitle:title intro:intro sections:sections footer:nil];
}

// The spot's picker: Off, then the imported shaders of that kind with a checkmark against the one
// in use. A file the store marked broken shows grayed out with the reason, whatever its kind, so
// an import that did not take says why without leaving the app.
static UIViewController *pickPage(SGShaderPortSpot spot) {
    // SGModPage's readValues updates value labels, not checked accessories.
    __block __weak SGModPage *picker;
    void (^select)(SGPortShader *) = ^(SGPortShader *shader) {
        SGShaderPortPrepare(spot, SGShaderPortOn() ? shader : nil);
        SGShaderPortSetPick(spot, shader.identifier);
        [UIView performWithoutAnimation:^{ [picker.tableView reloadData]; }];
    };
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    SGModRow *off = SGActionRow(SGL(@"common.off", @"Off"), nil, ^{
        select(nil);
    });
    off.checked = ^{
        return [SGShaderPortPickIdentifier(spot) isEqualToString:@"off"];
    };
    [rows addObject:off];
    for (SGPortShader *shader in SGShaderPortLibrary()) {
        BOOL broken = shader.problem.length > 0;
        if (shader.spot != spot) continue;
        SGModRow *row = SGActionRow(shader.name, broken ? shader.problem : shader.lockStyle ? SGL(@"clover.settings.card", @"Synced Lock Screen card") : nil, ^{
            if (broken) return;
            select(shader);
        });
        row.checked = ^{
            return [SGShaderPortPickIdentifier(spot) isEqualToString:shader.identifier];
        };
        if (broken) row.color = UIColor.secondarySystemFillColor;
        [rows addObject:row];
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (spot != SGShaderPortSpotLockScreen)
        [sections addObject:SGSection(nil,@[SGPageRow(SGL(@"clover.settings.adjust", @"Adjust selected shader"),^{ return parameters(spot); })])];
    [sections addObject:SGSection(nil, rows)];
    NSString *intro = nil;
    SGModPage *page = [[SGModPage alloc] initWithTitle:spotTitle(spot) intro:intro sections:sections footer:nil];
    picker = page;
    return page;
}

static SGModRow *pickRow(SGShaderPortSpot spot, NSString *symbol, UIColor *tint) {
    SGModRow *row = SGPageRow(spotTitle(spot), ^UIViewController *{ return pickPage(spot); });
    row.subtitle = spotSubtitle(spot);
    row.symbol = symbol;
    row.tint = tint;
    row.value = ^NSString *{
        if (spot == SGShaderPortSpotLockScreen && SGShaderPortOn()) {
            NSString *status = SGShaderPortPick(spot).clipStatus;
            if (status) return status;
        }
        return SGShaderPortPickName(spot);
    };
    row.waitsOn = SGKeyShaderPort;
    return row;
}

NSArray<SGModSection *> *SGShaderPortSections(void) {
    SGModRow *toggle = SGOptionRow(SGL(@"clover.settings.enable", @"Enable Clover"), SGRedesignedUI()
        ? SGL(@"clover.settings.select", @"Select a shader for each surface below")
        : SGL(@"clover.settings.redesign", @"Enable Redesigned UI and restart Spotify for in-app shaders"), SGKeyShaderPort);
    toggle.changed = ^(BOOL on) {
        SGShaderPortPrepare(SGShaderPortSpotPlayer, on ? SGShaderPortPick(SGShaderPortSpotPlayer) : nil);
        SGShaderPortPrepare(SGShaderPortSpotLyrics, on ? SGShaderPortPick(SGShaderPortSpotLyrics) : nil);
        SGShaderPortChanged();
    };
    toggle.symbol = SGCloverSymbol;
    toggle.tint = UIColor.systemGreenColor;
    toggle.tileImage = SGCloverTile();
    toggle.info = SGL(@"clover.settings.info", @"Import a WGSL draft ZIP, Workshop JSON package or Metal file from Files. Clover compiles shaders on your device. They can react to the music, playback position and cover colors. Lock Screen videos are prepared while Spotify is active.");

    SGModRow *rescan = SGActionRow(SGL(@"clover.settings.rescan", @"Rescan library"), nil, ^{
        SGShaderPortReloadLibrary();
    });
    rescan.value = ^NSString *{
        NSUInteger imported = 0, broken = 0;
        for (SGPortShader *shader in SGShaderPortLibrary()) {
            if (![shader.identifier hasPrefix:@"builtin:"]) imported++;
            if (shader.problem) broken++;
        }
        return broken ? [NSString stringWithFormat:SGL(@"clover.settings.issues", @"Issues: %lu"), (unsigned long)broken]
                      : [NSString stringWithFormat:SGL(@"clover.settings.count", @"Imported: %lu"), (unsigned long)imported];
    };

    NSMutableArray *rows = [@[
        pickRow(SGShaderPortSpotPlayer, @"music.note.house.fill", UIColor.systemPurpleColor),
        pickRow(SGShaderPortSpotLyrics, @"music.quarternote.3", UIColor.systemPinkColor),
    ] mutableCopy];
    if (@available(iOS 26.0, *))
        [rows addObject:pickRow(SGShaderPortSpotLockScreen, @"lock.fill", UIColor.systemBlueColor)];
    SGModRow *import = SGActionRow(SGL(@"clover.settings.import", @"Import shader from Files"),
        SGL(@"clover.settings.formats", @"WGSL draft ZIP, Workshop JSON or Metal source"),
        ^{ SGShaderPortImport(); });
    import.symbol = @"square.and.arrow.down";
    import.tint = UIColor.systemGreenColor;
    rescan.symbol = @"arrow.clockwise";
    rescan.tint = UIColor.systemOrangeColor;
    SGModRow *version = SGStatRow(SGL(@"settings.mod.version.title", @"Version"), ^NSString *{ return SGCloverVersion; });
    version.symbol = @"info.circle";
    return @[
        SGSection(nil, @[toggle]),
        SGSection(nil, rows),
        SGNotedSection(nil, @[import, rescan], SGL(@"clover.settings.power", @"Low Power Mode pauses shaders.")),
        SGSection(nil, @[version,
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.github", @"GitHub"), nil, @"https://github.com/SpyGdev/Clover"), @"chevron.left.forwardslash.chevron.right"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.telegram", @"Telegram"), nil, @"https://t.me/spyg_vault"), @"paperplane"),
            SGWithSymbol(SGLinkRow(SGL(@"clover.settings.discord", @"Discord"), nil, @"https://discord.gg/JsJBJE4AvX"), @"bubble.left.and.bubble.right")
        ])
    ];
}
