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
#import <QuartzCore/QuartzCore.h>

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

#pragma mark - live style preview

// Compact lock-screen preview card showing the active style from the hierarchy and updating live
// as the user drags the Colourful cover size slider or reorders styles. Tapping cycles enabled styles.
@interface SGLockScreenStylePreviewView : UIView
@end

@implementation SGLockScreenStylePreviewView {
    UIView *_phone;
    CAGradientLayer *_backdrop;
    UIView *_fillSharp;
    CAGradientLayer *_fillMask;
    UIView *_coverShadow;
    UIView *_cover;
    CAGradientLayer *_coverArt;
    UILabel *_clock, *_lyricPrev, *_lyricNow, *_badge, *_caption;
    UIView *_widget;
    NSUInteger _previewIndex;
    id _defaultsObserver;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;

    _phone = [UIView new];
    _phone.clipsToBounds = YES;
    _phone.layer.cornerRadius = 22;
    _phone.layer.cornerCurve = kCACornerCurveContinuous;
    _phone.layer.borderWidth = 1;
    _phone.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
    _phone.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:1];
    [self addSubview:_phone];

    _backdrop = [CAGradientLayer layer];
    _backdrop.startPoint = CGPointMake(0.1, 0);
    _backdrop.endPoint = CGPointMake(0.9, 1);
    [_phone.layer addSublayer:_backdrop];

    _fillSharp = [UIView new];
    _fillSharp.userInteractionEnabled = NO;
    CAGradientLayer *fillArt = [CAGradientLayer layer];
    fillArt.colors = @[
        (id)[UIColor colorWithRed:0.95 green:0.36 blue:0.52 alpha:1].CGColor,
        (id)[UIColor colorWithRed:0.36 green:0.22 blue:0.78 alpha:1].CGColor,
        (id)[UIColor colorWithRed:0.12 green:0.58 blue:0.76 alpha:1].CGColor,
    ];
    fillArt.startPoint = CGPointMake(0, 0);
    fillArt.endPoint = CGPointMake(1, 1);
    [_fillSharp.layer addSublayer:fillArt];
    _fillMask = [CAGradientLayer layer];
    _fillMask.colors = @[
        (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
        (id)[UIColor colorWithWhite:1 alpha:1].CGColor,
        (id)[UIColor colorWithWhite:1 alpha:1].CGColor,
        (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
    ];
    _fillMask.locations = @[@0, @0.22, @0.78, @1];
    _fillSharp.layer.mask = _fillMask;
    [_phone addSubview:_fillSharp];

    _coverShadow = [UIView new];
    _coverShadow.userInteractionEnabled = NO;
    _coverShadow.layer.shadowColor = UIColor.blackColor.CGColor;
    _coverShadow.layer.shadowOpacity = 0.45;
    _coverShadow.layer.shadowOffset = CGSizeMake(0, 4);
    _coverShadow.layer.shadowRadius = 8;
    [_phone addSubview:_coverShadow];

    _cover = [UIView new];
    _cover.clipsToBounds = YES;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _coverArt = [CAGradientLayer layer];
    _coverArt.colors = fillArt.colors;
    _coverArt.startPoint = CGPointMake(0, 0);
    _coverArt.endPoint = CGPointMake(1, 1);
    [_cover.layer addSublayer:_coverArt];
    [_coverShadow addSubview:_cover];

    _clock = [UILabel new];
    _clock.text = @"9:41";
    _clock.textColor = [UIColor colorWithWhite:1 alpha:0.92];
    _clock.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    _clock.textAlignment = NSTextAlignmentCenter;
    [_phone addSubview:_clock];

    _lyricPrev = [UILabel new];
    _lyricPrev.text = SGL(@"settings.lockscreen.preview.lyric_prev", @"Chasing the midnight glow");
    _lyricPrev.textColor = [UIColor colorWithWhite:1 alpha:0.42];
    _lyricPrev.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
    _lyricPrev.textAlignment = NSTextAlignmentCenter;
    _lyricPrev.numberOfLines = 1;
    [_phone addSubview:_lyricPrev];

    _lyricNow = [UILabel new];
    _lyricNow.text = SGL(@"settings.lockscreen.preview.lyric_now", @"Turn the lights down low");
    _lyricNow.textColor = UIColor.whiteColor;
    _lyricNow.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    _lyricNow.textAlignment = NSTextAlignmentCenter;
    _lyricNow.numberOfLines = 2;
    [_phone addSubview:_lyricNow];

    _badge = [UILabel new];
    _badge.textColor = [UIColor colorWithWhite:1 alpha:0.9];
    _badge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.38];
    _badge.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
    _badge.textAlignment = NSTextAlignmentCenter;
    _badge.clipsToBounds = YES;
    _badge.layer.cornerRadius = 9;
    [_phone addSubview:_badge];

    _widget = [UIView new];
    _widget.backgroundColor = [UIColor colorWithWhite:0.1 alpha:0.55];
    _widget.layer.cornerRadius = 11;
    _widget.layer.cornerCurve = kCACornerCurveContinuous;
    _widget.layer.borderWidth = 0.5;
    _widget.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.15].CGColor;
    [_phone addSubview:_widget];

    _caption = [UILabel new];
    _caption.textColor = SGGrey();
    _caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    _caption.textAlignment = NSTextAlignmentCenter;
    _caption.numberOfLines = 2;
    [self addSubview:_caption];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cyclePreview)];
    [self addGestureRecognizer:tap];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;

    __weak typeof(self) weakSelf = self;
    _defaultsObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil
                                                                         queue:nil
                                                                    usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
    }];
    [self refresh];
    return self;
}

- (void)dealloc {
    if (_defaultsObserver) [NSNotificationCenter.defaultCenter removeObserver:_defaultsObserver];
}

- (void)cyclePreview {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    if (order.count > 1) _previewIndex = (_previewIndex + 1) % order.count;
    [self refresh];
}

- (NSString *)shownStyle {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    if (!order.count) return kStarDefault;
    if (_previewIndex >= order.count) _previewIndex = 0;
    return order[_previewIndex];
}

- (void)refresh {
    NSArray<NSString *> *order = SGLockScreenStarViewOrder();
    NSString *style = [self shownStyle];
    NSString *name = SGLockScreenStarViewName(style);
    _badge.text = name;
    BOOL isFill = [style isEqualToString:kStarFill];
    BOOL isColorful = [style isEqualToString:kStarColorful];
    BOOL isLyrics = [style isEqualToString:kStarLyrics];
    BOOL isCanvas = [style isEqualToString:kStarCanvas];

    if (isFill || isColorful || isCanvas) {
        _backdrop.colors = @[
            (id)[UIColor colorWithRed:0.46 green:0.15 blue:0.32 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.16 green:0.12 blue:0.38 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.06 green:0.20 blue:0.30 alpha:1].CGColor,
        ];
    } else if (isLyrics) {
        _backdrop.colors = @[
            (id)[UIColor colorWithRed:0.14 green:0.10 blue:0.24 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.08 green:0.14 blue:0.22 alpha:1].CGColor,
        ];
    } else {
        _backdrop.colors = @[
            (id)[UIColor colorWithRed:0.12 green:0.12 blue:0.14 alpha:1].CGColor,
            (id)[UIColor colorWithRed:0.07 green:0.07 blue:0.09 alpha:1].CGColor,
        ];
    }
    _fillSharp.hidden = !isFill;
    _coverShadow.hidden = !(isColorful || (!isFill && !isLyrics && !isCanvas));
    _lyricPrev.hidden = !isLyrics;
    _lyricNow.hidden = !isLyrics;

    if (order.count > 1) {
        _caption.text = [NSString stringWithFormat:SGL(@"settings.lockscreen.preview.caption_cycle", @"Preview: %@ · Tap to preview next enabled style"), name];
    } else {
        _caption.text = [NSString stringWithFormat:SGL(@"settings.lockscreen.preview.caption_single", @"Preview: %@"), name];
    }
    self.accessibilityLabel = _caption.text;
    [self setNeedsLayout];
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width > 0 ? size.width : 320, 224);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 1) return;
    CGFloat phoneH = 180, phoneW = round(phoneH * 0.75);
    _phone.frame = CGRectMake(round((width - phoneW) / 2), 10, phoneW, phoneH);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _backdrop.frame = _phone.bounds;
    _fillSharp.frame = _phone.bounds;
    _fillSharp.layer.sublayers.firstObject.frame = _fillSharp.bounds;
    _fillMask.frame = _fillSharp.bounds;

    NSString *style = [self shownStyle];
    BOOL isColorful = [style isEqualToString:kStarColorful];
    CGFloat scale = isColorful ? SGLockScreenCoverArtworkScale() : 0.62;
    CGFloat side = round(phoneW * scale);
    CGFloat coverY = round(phoneH * 0.47 - side / 2);
    _coverShadow.frame = CGRectMake(round((phoneW - side) / 2), coverY, side, side);
    _cover.frame = _coverShadow.bounds;
    _cover.layer.cornerRadius = MAX(4, round(side * 0.08));
    _coverArt.frame = _cover.bounds;
    [CATransaction commit];

    _clock.frame = CGRectMake(8, 12, phoneW - 16, 28);
    _lyricPrev.frame = CGRectMake(10, 68, phoneW - 20, 14);
    _lyricNow.frame = CGRectMake(10, 84, phoneW - 20, 32);
    CGFloat badgeW = MIN(phoneW - 24, ceil([_badge sizeThatFits:CGSizeMake(phoneW - 24, 18)].width) + 14);
    _badge.frame = CGRectMake(round((phoneW - badgeW) / 2), phoneH - 54, badgeW, 18);
    _widget.frame = CGRectMake(12, phoneH - 30, phoneW - 24, 22);
    _caption.frame = CGRectMake(16, CGRectGetMaxY(_phone.frame) + 6, width - 32, 24);
}
@end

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
        SGModRow *preview = [SGModRow new];
        preview.customView = [[SGLockScreenStylePreviewView alloc] initWithFrame:CGRectZero];
        NSMutableArray<SGModSection *> *sections = [@[
            SGSection(SGL(@"settings.lockscreen.artwork.section", @"Styles"), @[preview, SGLockScreenStarViewsRow(), star]),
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
