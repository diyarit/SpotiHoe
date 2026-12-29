// The lock screen's ordered artwork styles and their settings. iOS 26 and up only.
#import "Core/SGCore.h"
#import "Core/SGOptionalWork.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGSourcesPage.h"
#import "AnimatedArtwork.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LyricsBackground/LyricsBackgroundSettings.h"
#import <stdatomic.h>

static NSString *const kStarCanvas = @"canvas";
static NSString *const kStarLyrics = @"lyrics";
static NSString *const kStarMotionLyrics = @"motionLyrics";
static NSString *const kStarFill = @"fill";
static NSString *const kStarColorful = @"colorful";
static NSString *const kStarDefault = @"default";
static _Atomic(SGLockArtwork) sg_effectiveArtwork;
static _Atomic(BOOL) sg_effectiveArtworkSet;

SGModRow *SGLoadAheadRow(void) {
    return SGSwitchRow(SGL(@"settings.load_ahead.title", @"Load ahead"),
                      SGL(@"settings.load_ahead.subtitle", @"Prepare the next track's artwork and lyrics. Turning this off does not affect the current track."),
                      SGKeyLoadAhead);
}

SGLockArtwork SGLockScreenArtwork(void) {
    if (@available(iOS 26.0, *)) {
        // The old switch's YES and NO read as Moving artwork and Off, the enum's first two.
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGMigrateKey(SGKeyLockScreenMotion, SGKeyLockScreenArtwork); });
#if SG_CLOVER
        if (SGShaderPortLockOverride()) return SGLockArtworkOff;
#endif
        NSInteger choice = SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff);
        if (choice == SGLockArtworkMotionLyrics) return SGLockArtworkLyrics;
        return choice >= SGLockArtworkOff && choice <= SGLockArtworkFill
            ? (SGLockArtwork)choice : SGLockArtworkOff;
    }
    return SGLockArtworkOff;
}

SGLockArtwork SGLockScreenEffectiveArtwork(void) {
    return atomic_load(&sg_effectiveArtworkSet) ? atomic_load(&sg_effectiveArtwork) : SGLockScreenArtwork();
}

void SGLockScreenSetEffectiveArtwork(SGLockArtwork artwork) {
    SGLockArtwork previous = SGLockScreenEffectiveArtwork();
    BOOL wasSet = atomic_load(&sg_effectiveArtworkSet);
    atomic_store(&sg_effectiveArtwork, artwork);
    atomic_store(&sg_effectiveArtworkSet, YES);
    if (!wasSet || previous != artwork)
        [NSNotificationCenter.defaultCenter postNotificationName:SGNotificationLockScreenEffectiveArtworkChanged object:nil];
}

static NSArray<NSString *> *defaultStarViewOrder(void) {
    return @[kStarCanvas, kStarLyrics, kStarFill, kStarColorful, kStarDefault];
}

static NSString *starViewForArtwork(SGLockArtwork artwork) {
    switch (artwork) {
        case SGLockArtworkMotion: return kStarCanvas;
        case SGLockArtworkLyrics:
        case SGLockArtworkMotionLyrics: return kStarLyrics;
        case SGLockArtworkFill: return kStarFill;
        case SGLockArtworkEverySong: return kStarColorful;
        default: return kStarDefault;
    }
}

static SGLockArtwork artworkForStarView(NSString *view) {
    if ([view isEqualToString:kStarCanvas]) return SGLockArtworkMotion;
    if ([view isEqualToString:kStarLyrics] || [view isEqualToString:kStarMotionLyrics]) return SGLockArtworkLyrics;
    if ([view isEqualToString:kStarFill]) return SGLockArtworkFill;
    if ([view isEqualToString:kStarColorful]) return SGLockArtworkEverySong;
    return SGLockArtworkOff;
}

SGLockArtwork SGLockScreenSkipUnavailableMotion(void) {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    NSString *current = starViewForArtwork(SGLockScreenEffectiveArtwork());
    NSUInteger index = [order indexOfObject:current];
    if (index == NSNotFound) return SGLockArtworkOff;
    return index + 1 < order.count ? artworkForStarView(order[index + 1]) : SGLockArtworkOff;
}

NSArray<NSString *> *SGLockScreenStarViewOrder(void) {
    SGLockScreenArtwork();
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id saved = [store objectForKey:SGKeyLockScreenArtworkOrder];
    if (![saved isKindOfClass:NSArray.class]) {
        NSMutableArray<NSString *> *order = [defaultStarViewOrder() mutableCopy];
        if ([store objectForKey:SGKeyLockScreenArtwork]) {
            NSString *current = starViewForArtwork((SGLockArtwork)SGInt(SGKeyLockScreenArtwork, SGLockArtworkOff));
            [order removeObject:current];
            [order insertObject:current atIndex:0];
        }
        [store setObject:order forKey:SGKeyLockScreenArtworkOrder];
        return order;
    }
    NSMutableArray<NSString *> *order = [NSMutableArray array];
    for (id view in saved) {
        NSString *normalized = [view isEqual:kStarMotionLyrics] ? kStarLyrics : view;
        if ([defaultStarViewOrder() containsObject:normalized] && ![order containsObject:normalized])
            [order addObject:normalized];
    }
    if (!order.count) {
        order = [@[kStarDefault] mutableCopy];
    }
    if (![order isEqual:saved]) [store setObject:order forKey:SGKeyLockScreenArtworkOrder];
    return order;
}

NSString *SGLockScreenStarViewName(NSString *view) {
    if ([view isEqualToString:kStarCanvas])
        return SGL(@"settings.lockscreen.artwork.choice.canvas", @"Canvas");
    if ([view isEqualToString:kStarLyrics])
        return SGL(@"settings.lockscreen.artwork.choice.lyrics", @"Lyrics");
    if ([view isEqualToString:kStarFill])
        return SGL(@"settings.lockscreen.artwork.choice.fill", @"Fill");
    if ([view isEqualToString:kStarColorful])
        return SGL(@"settings.lockscreen.artwork.choice.every_song", @"Colourful");
    return SGL(@"settings.lockscreen.artwork.choice.default", @"Default");
}

CGFloat SGLockScreenCoverArtworkScale(void) {
    return MIN(0.85, MAX(0.25, (CGFloat)SGInt(SGKeyLockScreenCoverArtworkScale, 85) / 100.0));
}

void SGLockScreenStarEnsureView(void) {
#if SG_CLOVER
    if (SGShaderPortLockOverride()) return;
#endif
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    NSString *current = starViewForArtwork(SGLockScreenArtwork());
    NSString *selected = SGHidden(SGKeyLockScreenStar) && [order containsObject:current] ? current : order.firstObject;
    if (![selected isEqualToString:current])
        SGSetInt(SGKeyLockScreenArtwork, artworkForStarView(selected));
}

BOOL SGLockScreenStarOn(void) {
#if SG_CLOVER
    if (SGShaderPortLockOverride()) return NO;
#endif
    return SGHidden(SGKeyLockScreenStar) && SGLockScreenStarViewOrder().count > 1;
}

void SGLockScreenStarAdvanceView(void) {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    if (order.count < 2) return;
    SGLockArtwork configured = SGLockScreenArtwork();
    SGLockArtwork effective = SGLockScreenEffectiveArtwork();
    NSString *current = starViewForArtwork(configured == SGLockArtworkMotion && effective != configured
        ? effective : configured);
    NSUInteger index = [order indexOfObject:current];
    NSString *next = order[index == NSNotFound ? 0 : (index + 1) % order.count];
    SGSetInt(SGKeyLockScreenArtwork, artworkForStarView(next));
    SGLog(@"lock star: switched to %@", next);
}

SGModRow *SGLockScreenStarViewsRow(void) {
    SGModRow *row = SGPageRow(SGL(@"settings.lockscreen.artwork.title", @"Full-screen artwork"), ^UIViewController *{
        NSArray<SGSource *> *views = @[
            [SGSource sourceWithKey:kStarCanvas name:SGL(@"settings.lockscreen.artwork.choice.canvas", @"Canvas")
                              detail:SGL(@"settings.lockscreen.artwork.style.canvas", @"The track's Canvas or Apple Music's animated cover")],
            [SGSource sourceWithKey:kStarLyrics name:SGL(@"settings.lockscreen.artwork.choice.lyrics", @"Lyrics")
                              detail:SGL(@"settings.lockscreen.artwork.style.lyrics", @"Lyrics over moving artwork when available, otherwise the selected background")],
            [SGSource sourceWithKey:kStarFill name:SGL(@"settings.lockscreen.artwork.choice.fill", @"Fill")
                              detail:SGL(@"settings.lockscreen.artwork.style.fill", @"The cover fades into progressively blurred artwork")],
            [SGSource sourceWithKey:kStarColorful name:SGL(@"settings.lockscreen.artwork.choice.every_song", @"Colourful")
                              detail:SGL(@"settings.lockscreen.artwork.style.every_song", @"The cover over its own animated, blurred colour field; source animations are not used")],
            [SGSource sourceWithKey:kStarDefault name:SGL(@"settings.lockscreen.artwork.choice.default", @"Default")
                              detail:SGL(@"settings.lockscreen.artwork.style.off", @"Leave Spotify's full-screen artwork unchanged")],
        ];
        return SGSourcesPageMakeWithMinimumOnCount(
            SGL(@"settings.lockscreen.artwork.title", @"Full-screen artwork"),
            SGL(@"settings.lockscreen.artwork.hierarchy.note", @"Drag to set the order. The first enabled style is selected when star switching is off. If Canvas is unavailable, the next enabled style is used for that track. Move styles to Off to disable them; keep at least one enabled."),
            views, ^NSArray<NSString *> *{ return SGLockScreenStarViewOrder(); },
            ^(NSArray<NSString *> *keys) {
                [NSUserDefaults.standardUserDefaults setObject:(keys.count ? keys : @[kStarDefault])
                                                        forKey:SGKeyLockScreenArtworkOrder];
                SGLockScreenStarEnsureView();
            }, 1);
    });
    row.value = ^NSString *{
        NSArray<NSString *> *order = SGLockScreenStarViewOrder();
        NSString *current = starViewForArtwork(SGLockScreenArtwork());
        if (SGHidden(SGKeyLockScreenStar) && order.count > 1) {
            NSUInteger index = [order indexOfObject:current];
            if (index != NSNotFound)
                return [NSString stringWithFormat:@"%@ (%lu/%lu)", SGLockScreenStarViewName(current),
                        (unsigned long)index + 1, (unsigned long)order.count];
        }
        NSString *first = SGLockScreenStarViewName(order.firstObject);
        return order.count == 1 ? first : [NSString stringWithFormat:@"%@ +%lu", first, (unsigned long)order.count - 1];
    };
    return SGWithSymbol(row, @"arrow.trianglehead.2.clockwise.rotate.90");
}

NSArray<SGModSection *> *SGLockScreenMotionSections(void) {
    if (@available(iOS 26.0, *)) {
        SGLockScreenStarEnsureView();
        SGModRow *style = SGChoiceRow(SGL(@"settings.lockscreen.lyrics_style.title", @"Lyrics style"), SGL(@"settings.lockscreen.lyrics_style.subtitle", @"Still draws each line once; Animated gently moves the selected background."),
                                      SGKeyLockScreenLyricsStyle, @[SGL(@"settings.lockscreen.lyrics_style.choice.still", @"Still"), SGL(@"settings.lockscreen.lyrics_style.choice.animated", @"Animated")], 0);
        SGModRow *layout = SGChoiceRow(SGL(@"settings.lockscreen.lyrics_layout.title", @"Layout"), SGL(@"settings.lockscreen.lyrics_layout.subtitle", @"Where the lyrics sit. Poster shows the line alone, larger."),
                                       SGKeyLockScreenLyricsLayout, @[SGL(@"settings.lockscreen.lyrics_layout.choice.left", @"Left"), SGL(@"settings.lockscreen.lyrics_layout.choice.centered", @"Centered"), SGL(@"settings.lockscreen.lyrics_layout.choice.poster", @"Poster"), SGL(@"settings.lockscreen.lyrics_layout.choice.messages", @"Messages"), SGL(@"settings.lockscreen.lyrics_layout.choice.vinyl", @"Vinyl"), SGL(@"settings.lockscreen.lyrics_layout.choice.over_artwork", @"Over the artwork")], 0);
        SGModRow *dim = SGOptionRow(SGL(@"settings.lockscreen.dim_artwork.title", @"Dim the whole artwork"), SGL(@"settings.lockscreen.dim_artwork.subtitle", @"Blurs and darkens the whole artwork and floats the lyrics over it."), SGKeyLockScreenDimArtwork);
        SGModRow *size = SGChoiceRow(SGL(@"settings.lockscreen.lyrics_size.title", @"Text size"),
                                     SGL(@"settings.lockscreen.lyrics_size.subtitle", @"Size of the lyrics and translation on the lock screen."),
                                     SGKeyLockScreenLyricsSize, @[SGL(@"settings.lockscreen.lyrics_size.choice.small", @"Small"),
                                                                  SGL(@"settings.lockscreen.lyrics_size.choice.medium", @"Medium"),
                                                                  SGL(@"settings.lockscreen.lyrics_size.choice.large", @"Large")], SGLyricsClipTextMedium);
        SGModRow *translation = SGOptionRow(SGL(@"settings.lockscreen.translations.title", @"Translations"), SGL(@"settings.lockscreen.translations.subtitle", @"Under the line, when the lyrics have one or automatic translation makes one"), SGKeyLockScreenTranslation);
        SGModRow *widgetCover = SGSwitchRow(SGL(@"settings.lockscreen.keep_widget_cover.title", @"Keep original widget cover"),
            SGL(@"settings.lockscreen.keep_widget_cover.subtitle", @"Turn this off to reduce flicker between lyric changes. The original cover will no longer appear in the widget and Control Center."), SGKeyLockScreenKeepWidgetCover);
        SGModRow *star = SGOptionRow(SGL(@"settings.lockscreen.star_switch.title", @"Switch with the star"),
            SGL(@"settings.lockscreen.star_switch.subtitle", @"Cycle through the enabled full-screen artwork styles in order"),
            SGKeyLockScreenStar);
        star.changed = ^(BOOL on) { SGLockScreenStarEnsureView(); };
        SGModRow *sources = SGMotionSourcesRow();
        sources.visible = ^BOOL { return [SGLockScreenStarViewOrder() containsObject:kStarCanvas]; };
        SGModRow *colorfulSize = SGSliderRow(SGL(@"settings.lockscreen.artwork.colorful_size.title", @"Fallback cover size"),
            SGL(@"settings.lockscreen.artwork.colorful_size.subtitle", @"Size of the cover in the Colourful lock-screen style."),
            0.25, 0.85, 0.05, ^double { return SGLockScreenCoverArtworkScale(); },
            ^(double value) { SGSetInt(SGKeyLockScreenCoverArtworkScale, (NSInteger)lround(value * 100)); },
            ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value * 100]; });
        colorfulSize.visible = ^BOOL { return [SGLockScreenStarViewOrder() containsObject:kStarColorful]; };
        NSArray<SGModRow *> *lyricsRows = @[
            style, layout, dim, size, translation, widgetCover,
        ];
        NSArray<SGModRow *> *background = SGLyricsBackgroundRows(@"spotihoe.lockscreen.background");
        background.firstObject.subtitle = SGL(@"settings.background.mode.subtitle", @"Used for lyrics when moving artwork is unavailable or the selected layout uses the album background.");
        NSArray<SGModRow *> *lyricsStyleRows = [lyricsRows arrayByAddingObjectsFromArray:background];
        for (SGModRow *row in lyricsStyleRows) {
            BOOL (^prev)(void) = row.visible;
            row.visible = ^BOOL {
                return [SGLockScreenStarViewOrder() containsObject:kStarLyrics] && (!prev || prev());
            };
        }
        NSMutableArray<SGModSection *> *sections = [@[
            SGSection(SGL(@"settings.lockscreen.artwork.section", @"Styles"), @[SGLockScreenStarViewsRow(), star]),
            SGSection(SGL(@"settings.lockscreen.artwork.canvas.section", @"Canvas"), @[sources]),
            SGSection(SGL(@"settings.lockscreen.artwork.lyrics.section", @"Lyrics Style (Lockscreen)"), lyricsStyleRows),
            SGSection(SGL(@"settings.lockscreen.artwork.colorful.section", @"Colourful Style (Lockscreen)"), @[colorfulSize]),
        ] mutableCopy];
        return sections;
    }
    return @[SGSection(SGL(@"settings.player.artwork.header", @"Artwork"), @[SGLockScreenArtworkNeedsRow()])];
}

NSArray *SGLockScreenMotionRows(void) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (SGModSection *section in SGLockScreenMotionSections())
        [rows addObjectsFromArray:section.rows];
    return rows;
}

#pragma mark - downloaded covers and artist photos

// Main queue. The size shown is measured off main when the row is built and again after each clear; a measurement
// or clear that began before the epoch last changed no longer owns the row.
static NSString *sg_cacheSize;
static BOOL sg_cacheMeasuring, sg_cacheClearing;
static NSUInteger sg_cacheEpoch;

static NSString *cacheDetail(void) {
    if (sg_cacheClearing) return SGL(@"settings.artwork_clear.clearing", @"Clearing…");
    if (sg_cacheSize) return sg_cacheSize;
    if (!sg_cacheMeasuring) {
        sg_cacheMeasuring = YES;
        NSUInteger epoch = sg_cacheEpoch;
        SGMotionCacheBytes(^(uint64_t bytes) {
            if (epoch != sg_cacheEpoch) return;
            sg_cacheMeasuring = NO;
            sg_cacheSize = [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile];
        });
    }
    return SGL(@"settings.artwork_clear.calculating", @"Calculating…");
}

static void clearCache(void) {
    if (sg_cacheClearing) return;
    sg_cacheClearing = YES;
    sg_cacheEpoch++;
    sg_cacheMeasuring = NO;
    sg_cacheSize = nil;
    SGMotionCacheClear(^(BOOL complete) {
        sg_cacheClearing = NO;
        sg_cacheEpoch++;
        if (!complete)
            SGPresentInformation(SGTopController(), SGL(@"settings.artwork_clear.title", @"Clear Downloaded Covers and Artist Photos"),
                                 SGL(@"settings.artwork_clear.failed", @"Some files couldn't be removed."));
    });
}

static void confirmClearCache(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.artwork_clear.alert.title", @"Clear Downloaded Covers and Artist Photos?")
                                                                  message:SGL(@"settings.artwork_clear.alert.message", @"Animated covers and artist photos are fetched again when needed. Your songs are not touched.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.artwork_clear.alert.action", @"Clear") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { clearCache(); }]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

SGModRow *SGArtworkCacheRow(void) {
    if (!sg_cacheClearing) {   // a page opened again measures again
        sg_cacheEpoch++;
        sg_cacheMeasuring = NO;
        sg_cacheSize = nil;
    }
    return SGStatActionRow(SGL(@"settings.artwork_clear.title", @"Clear Downloaded Covers and Artist Photos"), nil, ^NSString *{ return cacheDetail(); }, ^{ confirmClearCache(); });
}

// Below iOS 26 the section stays, with one row that says why there is nothing to pick.
SGModRow *SGLockScreenArtworkNeedsRow(void) {
    return SGStatActionRow(SGL(@"settings.lockscreen.artwork.row.title", @"Full-screen artwork"), nil, ^NSString *{ return SGL(@"settings.lockscreen.needs_ios26.status", @"Needs iOS 26"); }, ^{
        NSString *message = [NSString stringWithFormat:SGL(@"settings.lockscreen.needs_ios26.alert.message", @"This iPhone has iOS %@. The lock screen takes moving artwork "
                                                       @"from apps from iOS 26 on, so the Canvas and Apple Music's animated "
                                                       @"covers can show there once the iPhone is updated."), UIDevice.currentDevice.systemVersion];
        SGPresentInformation(SGTopController(), SGL(@"settings.lockscreen.needs_ios26.alert.title", @"Needs iOS 26"), message);
    });
}
