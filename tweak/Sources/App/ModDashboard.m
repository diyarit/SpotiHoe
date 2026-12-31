#import "ModDashboard.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGSourcesPage.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/GameMode/GameMode.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/Privacy/Privacy.h"
#import "Shared/Haptics/Haptics.h"
#import "App/Onboarding/Onboarding.h"
#import <QuartzCore/QuartzCore.h>

#define SGKeyDashboardQuickSwitches @"spotihoe.dashboard.quickSwitches"

static UIFont *dashFont(CGFloat size, UIFontWeight weight, UIFontTextStyle style) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    return [[UIFontMetrics metricsForTextStyle:style] scaledFontForFont:base];
}

static CGFloat dashTextHeight(NSString *text, UIFont *font, CGFloat width) {
    if (!text.length) return 0;
    return ceil([text boundingRectWithSize:CGSizeMake(MAX(1, width), CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: font} context:nil].size.height);
}

static UIImage *dashTile(NSString *symbol, UIColor *tint, CGFloat side) {
    UIColor *fill = [tint resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleDark]] ?: UIColor.systemGrayColor;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.52 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [[UIImage systemImageNamed:symbol ?: @"square.grid.2x2.fill" withConfiguration:config]
        imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIImage *tile = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [fill setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:side * 0.26] fill];
        CGSize glyphSize = glyph.size;
        CGFloat fit = glyphSize.width && glyphSize.height ? MIN(1, MIN(side * 0.68 / glyphSize.width, side * 0.68 / glyphSize.height)) : 1;
        glyphSize = CGSizeMake(glyphSize.width * fit, glyphSize.height * fit);
        [glyph drawInRect:CGRectMake((side - glyphSize.width) / 2, (side - glyphSize.height) / 2, glyphSize.width, glyphSize.height)];
    }];
    return [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

static void dashHaptic(void) {
    if (SGEnabled(SGKeyControlHaptics)) [[[UISelectionFeedbackGenerator alloc] init] selectionChanged];
}

static UILabel *dashLabel(NSString *text, UIColor *color, NSInteger lines) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.textColor = color;
    label.numberOfLines = lines;
    return label;
}

static UIView *dashCardView(void) {
    UIView *card = [UIView new];
    card.backgroundColor = SGCardBackground();
    card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.09].CGColor;
    card.layer.borderWidth = 1;
    card.layer.cornerRadius = 24;
    card.layer.cornerCurve = kCACornerCurveContinuous;
    card.clipsToBounds = YES;
    return card;
}

// All toggles available as hero-card quick chips; users can pick and reorder them.
static NSArray<NSDictionary *> *dashAllQuickSwitches(void) {
    return @[
        @{@"id": @"ads", @"title": SGL(@"dashboard.quick.ads", @"Hide ads"), @"key": SGKeyHideAds, @"on": @NO},
        @{@"id": @"upsells", @"title": SGL(@"dashboard.quick.upsells", @"Hide upsells"), @"key": SGKeyHideUpsells, @"on": @NO},
        @{@"id": @"telemetry", @"title": SGL(@"dashboard.quick.telemetry", @"Block telemetry"), @"key": SGKeyBlockTelemetry, @"on": @YES},
        @{@"id": @"premium", @"title": SGL(@"dashboard.quick.premium", @"Spoof Premium"), @"key": SGKeyFakePremium, @"on": @NO},
        @{@"id": @"haptics", @"title": SGL(@"dashboard.quick.haptics", @"Control haptics"), @"key": SGKeyControlHaptics, @"on": @YES},
        @{@"id": @"automix", @"title": SGL(@"dashboard.quick.automix", @"AutoMix"), @"key": SGKeyAutoMix, @"on": @NO},
        @{@"id": @"gamemode", @"title": SGL(@"dashboard.quick.gamemode", @"Game mode"), @"key": SGKeyGameMode, @"on": @NO},
        @{@"id": @"liveactivity", @"title": SGL(@"dashboard.quick.liveactivity", @"Live Activity"), @"key": SGKeyLiveActivity, @"on": @NO},
    ];
}

static NSArray<NSString *> *dashQuickSwitchOrder(void) {
    NSArray<NSDictionary *> *all = dashAllQuickSwitches();
    NSMutableSet<NSString *> *valid = [NSMutableSet set];
    for (NSDictionary *item in all) [valid addObject:item[@"id"]];
    id saved = [NSUserDefaults.standardUserDefaults objectForKey:SGKeyDashboardQuickSwitches];
    if ([saved isKindOfClass:NSArray.class]) {
        NSMutableArray<NSString *> *order = [NSMutableArray array];
        for (id key in (NSArray *)saved) {
            if ([key isKindOfClass:NSString.class] && [valid containsObject:key] && ![order containsObject:key])
                [order addObject:key];
        }
        if (order.count) return order;
    }
    return @[@"ads", @"upsells", @"telemetry", @"premium"];
}

static NSArray<NSDictionary *> *dashQuickSwitches(void) {
    NSArray<NSDictionary *> *all = dashAllQuickSwitches();
    NSMutableDictionary<NSString *, NSDictionary *> *byID = [NSMutableDictionary dictionary];
    for (NSDictionary *item in all) byID[item[@"id"]] = item;
    NSMutableArray<NSDictionary *> *picked = [NSMutableArray array];
    for (NSString *identifier in dashQuickSwitchOrder()) {
        NSDictionary *item = byID[identifier];
        if (item) [picked addObject:item];
    }
    return picked;
}

// Position flow chips left to right, wrapping inside maxWidth; returns the height they take.
static CGFloat dashFlow(NSArray<UIView *> *views, CGFloat x0, CGFloat maxWidth, CGFloat y, CGFloat height,
                        CGFloat gapX, CGFloat gapY, CGFloat (^widthOf)(UIView *), BOOL apply) {
    if (!views.count) return 0;
    CGFloat x = x0, cursor = y;
    for (UIView *view in views) {
        CGFloat w = MIN(MAX(1, widthOf(view)), maxWidth);
        if (x > x0 && x + w > x0 + maxWidth) {
            x = x0;
            cursor += height + gapY;
        }
        if (apply) view.frame = CGRectMake(x, cursor, w, height);
        x += w + gapX;
    }
    return cursor + height - y;
}

#pragma mark - hero card

@interface SGModDashboardHeroView : UIView
- (instancetype)initWithOpenPage:(void (^)(UIViewController *))openPage;
@end

@implementation SGModDashboardHeroView {
    NSArray<NSDictionary *> *_quick;
    void (^_openPage)(UIViewController *);
    UIView *_card;
    CAGradientLayer *_wash;
    UIImageView *_brandTile;
    UILabel *_brandName;
    UIButton *_customize;
    NSArray<UILabel *> *_statValues, *_statLabels;
    NSArray<UIButton *> *_quickButtons;
    id _defaultsObserver;
}

- (instancetype)initWithOpenPage:(void (^)(UIViewController *))openPage {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _openPage = [openPage copy];
    self.backgroundColor = SGPageBackground();
    _card = dashCardView();
    _wash = [CAGradientLayer layer];
    _wash.colors = @[(id)[SGGreen() colorWithAlphaComponent:0.22].CGColor,
                     (id)[SGGreen() colorWithAlphaComponent:0.06].CGColor,
                     (id)UIColor.clearColor.CGColor];
    _wash.locations = @[@0, @0.5, @1];
    _wash.startPoint = CGPointMake(0, 0);
    _wash.endPoint = CGPointMake(1, 1);
    [_card.layer insertSublayer:_wash atIndex:0];
    [self addSubview:_card];

    _brandTile = [[UIImageView alloc] initWithImage:dashTile(@"headphones", SGGreen(), 68)];
    _brandTile.contentMode = UIViewContentModeScaleAspectFit;
    _brandTile.isAccessibilityElement = NO;
    _brandName = dashLabel(SGL(@"dashboard.brand.name", @"Taurus"), UIColor.whiteColor, 1);
    _brandName.accessibilityTraits = UIAccessibilityTraitHeader;
    [_card addSubview:_brandTile];
    [_card addSubview:_brandName];

    _customize = [UIButton buttonWithType:UIButtonTypeSystem];
    UIButtonConfiguration *editLook = [UIButtonConfiguration filledButtonConfiguration];
    editLook.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    editLook.image = [UIImage systemImageNamed:@"slider.horizontal.3"
                             withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightSemibold]];
    editLook.baseBackgroundColor = [UIColor colorWithWhite:1 alpha:0.09];
    editLook.baseForegroundColor = [UIColor colorWithWhite:1 alpha:0.78];
    editLook.contentInsets = NSDirectionalEdgeInsetsMake(7, 9, 7, 9);
    _customize.configuration = editLook;
    _customize.accessibilityLabel = SGL(@"dashboard.quick.customize.title", @"Quick toggles");
    [_customize addTarget:self action:@selector(customizeTapped) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:_customize];

    NSMutableArray<UILabel *> *statValues = [NSMutableArray array], *statLabels = [NSMutableArray array];
    NSArray<NSString *> *statTitles = @[SGL(@"dashboard.stat.version", @"Version"),
                                        SGL(@"dashboard.stat.spotify", @"Spotify"),
                                        SGL(@"dashboard.stat.ios", @"iOS")];
    for (NSUInteger i = 0; i < statTitles.count; i++) {
        UILabel *value = dashLabel(@"0", UIColor.whiteColor, 1);
        value.font = dashFont(19, UIFontWeightHeavy, UIFontTextStyleTitle3);
        value.adjustsFontSizeToFitWidth = YES;
        value.minimumScaleFactor = 0.6;
        value.accessibilityTraits = UIAccessibilityTraitStaticText;
        UILabel *caption = dashLabel(statTitles[i], [UIColor colorWithWhite:1 alpha:0.45], 1);
        caption.font = dashFont(10.5, UIFontWeightSemibold, UIFontTextStyleCaption2);
        caption.isAccessibilityElement = NO;
        [statValues addObject:value];
        [statLabels addObject:caption];
        [_card addSubview:value];
        [_card addSubview:caption];
    }
    _statValues = statValues;
    _statLabels = statLabels;

    [self rebuildQuickChips];
    __weak typeof(self) weakSelf = self;
    _defaultsObserver = [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil
                                                                         queue:nil
                                                                    usingBlock:^(NSNotification *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) return;
            BOOL changed = [strongSelf rebuildQuickChips];
            [strongSelf setNeedsLayout];
            if (changed && strongSelf.window) {
                for (UIView *v = strongSelf.superview; v; v = v.superview) {
                    if ([v isKindOfClass:UITableView.class]) {
                        UITableView *table = (UITableView *)v;
                        [table beginUpdates];
                        [table endUpdates];
                        break;
                    }
                }
            }
        });
    }];
    return self;
}

- (void)dealloc {
    if (_defaultsObserver) [NSNotificationCenter.defaultCenter removeObserver:_defaultsObserver];
}

- (BOOL)rebuildQuickChips {
    NSArray<NSDictionary *> *next = dashQuickSwitches();
    if (_quickButtons.count == next.count) {
        BOOL same = YES;
        for (NSUInteger i = 0; i < next.count; i++) {
            if (![_quick[i][@"id"] isEqualToString:next[i][@"id"]]) { same = NO; break; }
        }
        if (same) {
            [self refreshQuickChips];
            return NO;
        }
    }
    for (UIButton *old in _quickButtons) [old removeFromSuperview];
    _quick = next;
    NSMutableArray<UIButton *> *quickButtons = [NSMutableArray array];
    for (NSUInteger i = 0; i < _quick.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = (NSInteger)i;
        UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
        look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        look.contentInsets = NSDirectionalEdgeInsetsMake(8, 14, 8, 14);
        look.attributedTitle = [[NSAttributedString alloc] initWithString:_quick[i][@"title"]
            attributes:@{NSFontAttributeName: dashFont(13, UIFontWeightBold, UIFontTextStyleSubheadline)}];
        button.configuration = look;
        [button addTarget:self action:@selector(quickTapped:) forControlEvents:UIControlEventTouchUpInside];
        [quickButtons addObject:button];
        [_card addSubview:button];
    }
    _quickButtons = quickButtons;
    [self refreshQuickChips];
    return YES;
}

- (void)customizeTapped {
    if (!_openPage) return;
    dashHaptic();
    NSMutableArray<SGSource *> *sources = [NSMutableArray array];
    for (NSDictionary *item in dashAllQuickSwitches()) {
        [sources addObject:[SGSource sourceWithKey:item[@"id"] name:item[@"title"] detail:nil]];
    }
    UIViewController *picker = SGSourcesPageMakeWithMinimumOnCount(
        SGL(@"dashboard.quick.customize.title", @"Quick toggles"),
        SGL(@"dashboard.quick.customize.note", @"Choose and reorder the quick toggle chips shown on the dashboard."),
        sources,
        ^NSArray<NSString *> *{ return dashQuickSwitchOrder(); },
        ^(NSArray<NSString *> *keys) {
            [NSUserDefaults.standardUserDefaults setObject:keys forKey:SGKeyDashboardQuickSwitches];
        }, 1);
    _openPage(picker);
}

- (void)refreshStats {
    NSArray<NSString *> *values = @[@(SG_VERSION), SGSpotifyVersion() ?: @"?", UIDevice.currentDevice.systemVersion ?: @"?"];
    for (NSUInteger i = 0; i < _statValues.count; i++) {
        UILabel *value = _statValues[i];
        value.text = values[i];
        value.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", _statLabels[i].text, values[i]];
    }
}

- (void)refreshQuickChips {
    for (NSUInteger i = 0; i < _quickButtons.count; i++) {
        NSDictionary *item = _quick[i];
        NSString *key = item[@"key"];
        BOOL on = SGFlag(key, [item[@"on"] boolValue]);
        if ([key isEqualToString:SGKeyLiveActivity] && !SGLiveActivityAllowedByInstall()) on = NO;
        UIButton *button = _quickButtons[i];
        UIColor *bg = on ? SGGreen() : [UIColor colorWithWhite:1 alpha:0.08];
        UIColor *fg = on ? SGOnAccent() : [UIColor colorWithWhite:1 alpha:0.78];
        UIButtonConfiguration *look = button.configuration;
        if (![look.baseBackgroundColor isEqual:bg] || ![look.baseForegroundColor isEqual:fg]) {
            look.baseBackgroundColor = bg;
            look.baseForegroundColor = fg;
            look.attributedTitle = [[NSAttributedString alloc] initWithString:item[@"title"]
                attributes:@{NSFontAttributeName: dashFont(13, UIFontWeightBold, UIFontTextStyleSubheadline)}];
            button.configuration = look;
        }
        button.accessibilityLabel = item[@"title"];
        button.accessibilityValue = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        button.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    }
}

- (CGFloat)cardHeightForWidth:(CGFloat)width {
    CGFloat inner = MAX(1, width - 36);
    CGFloat quick = dashFlow(_quickButtons, 18, inner, 0, 36, 8, 8, ^CGFloat(UIView *view) {
        return ceil([view sizeThatFits:CGSizeMake(CGFLOAT_MAX, 36)].width);
    }, NO);
    return 18 + 68 + 18 + 44 + 14 + quick + 16;
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat width = size.width > 0 ? size.width : 350;
    [self rebuildQuickChips];
    return CGSizeMake(width, 8 + [self cardHeightForWidth:width] + 10);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 1) return;
    [self refreshStats];
    [self refreshQuickChips];
    CGFloat inner = MAX(1, width - 36);
    CGFloat cardHeight = [self cardHeightForWidth:width];
    _card.frame = CGRectMake(0, 8, width, cardHeight);
    _wash.frame = _card.bounds;

    _brandTile.frame = CGRectMake(18, 18, 68, 68);
    _customize.frame = CGRectMake(width - 18 - 34, 18, 34, 34);
    _brandName.font = dashFont(34, UIFontWeightHeavy, UIFontTextStyleTitle1);
    _brandName.frame = CGRectMake(102, 34, MAX(1, width - 102 - 18 - 40), 36);

    CGFloat cursor = 104;
    CGFloat statWidth = inner / 3;
    for (NSUInteger i = 0; i < _statValues.count; i++) {
        CGFloat x = 18 + (CGFloat)i * statWidth;
        UILabel *value = _statValues[i], *caption = _statLabels[i];
        value.font = dashFont(19, UIFontWeightHeavy, UIFontTextStyleTitle3);
        caption.font = dashFont(10.5, UIFontWeightSemibold, UIFontTextStyleCaption2);
        value.frame = CGRectMake(x, cursor, statWidth - 6, 24);
        caption.frame = CGRectMake(x, cursor + 24, statWidth - 6, 15);
    }
    cursor += 44 + 14;
    dashFlow(_quickButtons, 18, inner, cursor, 36, 8, 8, ^CGFloat(UIView *view) {
        return ceil([view sizeThatFits:CGSizeMake(CGFLOAT_MAX, 36)].width);
    }, YES);
}

- (void)quickTapped:(UIButton *)button {
    NSInteger index = button.tag;
    if (index < 0 || (NSUInteger)index >= _quick.count) return;
    dashHaptic();
    NSDictionary *item = _quick[(NSUInteger)index];
    NSString *key = item[@"key"];
    BOOL on = SGFlag(key, [item[@"on"] boolValue]);
    if ([key isEqualToString:SGKeyLiveActivity] && !on && !SGLiveActivityAllowedByInstall()) {
        SGPresentInformation(SGTopController(), SGL(@"settings.liveactivity.missing.alert.title", @"Live Activity is missing"),
                             SGL(@"settings.liveactivity.missing.extension.message", @"The lock screen Live Activity is unavailable in this install. App extensions may have been removed during signing or left out of the IPA; LiveContainer also cannot register them. To use Live Activity, keep app extensions when signing and install an IPA that includes them directly, outside LiveContainer. The rest of Taurus still works."));
        return;
    }
    BOOL next = !on;
    SGSetEnabled(key, next);
    SGPrivacySettingChanged(key, next);
    if ([key isEqualToString:SGKeyAutoMix]) SGAutoMixApply(next);
    else if ([key isEqualToString:SGKeyGameMode]) SGGameModeSettingsChanged();
    else if ([key isEqualToString:SGKeyLiveActivity]) SGSetLiveActivityEnabled(next);
    [self refreshQuickChips];
    [self refreshStats];
}
@end

#pragma mark - quick access heading and cards

@interface SGModDashboardHeadingView : UIView
@end

@implementation SGModDashboardHeadingView {
    UILabel *_label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGPageBackground();
    _label = dashLabel([SGL(@"dashboard.quick_access", @"Quick access") uppercaseString], [UIColor colorWithWhite:1 alpha:0.5], 1);
    _label.accessibilityTraits = UIAccessibilityTraitHeader;
    [self addSubview:_label];
    return self;
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, 34);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _label.font = dashFont(11, UIFontWeightSemibold, UIFontTextStyleCaption1);
    _label.frame = CGRectMake(4, 8, MAX(1, self.bounds.size.width - 8), 18);
}
@end

@interface SGModDashboardCardsView : UIView
- (instancetype)initWithCards:(NSArray<SGModRow *> *)cards openPage:(void (^)(UIViewController *))openPage;
@end

@implementation SGModDashboardCardsView {
    NSArray<SGModRow *> *_cards;
    void (^_openPage)(UIViewController *);
    NSArray<UIView *> *_cardViews;
    NSArray<UIImageView *> *_cardTiles;
    NSArray<UILabel *> *_cardTitles, *_cardSubs, *_cardPills;
    NSArray<UIButton *> *_cardButtons;
}

- (instancetype)initWithCards:(NSArray<SGModRow *> *)cards openPage:(void (^)(UIViewController *))openPage {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _cards = [cards copy];
    _openPage = [openPage copy];
    self.backgroundColor = SGPageBackground();
    NSMutableArray<UIView *> *cardViews = [NSMutableArray array];
    NSMutableArray<UIImageView *> *tiles = [NSMutableArray array];
    NSMutableArray<UILabel *> *titles = [NSMutableArray array], *subs = [NSMutableArray array], *pills = [NSMutableArray array];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    UIColor *secondary = [UIColor colorWithWhite:1 alpha:0.58];
    for (NSUInteger i = 0; i < _cards.count; i++) {
        SGModRow *row = _cards[i];
        UIView *card = dashCardView();
        UIImageView *tile = [[UIImageView alloc] initWithImage:dashTile(row.symbol ?: @"square.grid.2x2.fill",
                                                                        row.tint ?: UIColor.systemGrayColor, 34)];
        tile.contentMode = UIViewContentModeScaleAspectFit;
        tile.isAccessibilityElement = NO;
        UILabel *title = dashLabel(row.title ?: @"", UIColor.whiteColor, 2);
        title.isAccessibilityElement = NO;
        UILabel *sub = dashLabel(row.subtitle ?: @"", secondary, 2);
        sub.isAccessibilityElement = NO;
        UILabel *pill = dashLabel(@"", SGGreen(), 1);
        pill.textAlignment = NSTextAlignmentCenter;
        pill.backgroundColor = [SGGreen() colorWithAlphaComponent:0.14];
        pill.clipsToBounds = YES;
        pill.hidden = YES;
        pill.isAccessibilityElement = NO;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)i;
        button.backgroundColor = UIColor.clearColor;
        [button addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [button addTarget:self action:@selector(cardDown:) forControlEvents:UIControlEventTouchDown];
        [button addTarget:self action:@selector(cardUp:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        for (UIView *part in @[tile, title, sub, pill, button]) [card addSubview:part];
        [cardViews addObject:card];
        [tiles addObject:tile];
        [titles addObject:title];
        [subs addObject:sub];
        [pills addObject:pill];
        [buttons addObject:button];
        [self addSubview:card];
    }
    _cardViews = cardViews;
    _cardTiles = tiles;
    _cardTitles = titles;
    _cardSubs = subs;
    _cardPills = pills;
    _cardButtons = buttons;
    return self;
}

- (void)refreshCards {
    for (NSUInteger i = 0; i < _cards.count; i++) {
        SGModRow *row = _cards[i];
        NSString *value = row.value ? row.value() : nil;
        _cardPills[i].text = value ?: @"";
        _cardPills[i].hidden = value.length == 0;
        UIButton *button = _cardButtons[i];
        button.accessibilityLabel = row.title ?: @"";
        button.accessibilityHint = row.subtitle.length ? row.subtitle : nil;
        button.accessibilityValue = value.length ? value : nil;
        button.accessibilityTraits = UIAccessibilityTraitButton;
    }
}

- (CGFloat)cardsHeightForWidth:(CGFloat)width apply:(BOOL)apply y:(CGFloat)y {
    UIFont *titleFont = dashFont(16, UIFontWeightBold, UIFontTextStyleHeadline);
    UIFont *subFont = dashFont(11.5, UIFontWeightRegular, UIFontTextStyleFootnote);
    UIFont *pillFont = [UIFont systemFontOfSize:10.5 weight:UIFontWeightHeavy];
    BOOL oneColumn = width < 340 || SGAccessibilityTextSize();
    NSUInteger columns = oneColumn ? 1 : 2;
    CGFloat gap = 12;
    CGFloat cardWidth = columns == 1 ? width : (width - gap) / 2;
    CGFloat start = y;
    for (NSUInteger i = 0; i < _cards.count; i += columns) {
        NSUInteger end = MIN(i + columns, _cards.count);
        CGFloat rowHeight = 96;
        for (NSUInteger j = i; j < end; j++) {
            CGFloat titleHeight = dashTextHeight(_cardTitles[j].text, titleFont, cardWidth - 24);
            CGFloat subHeight = dashTextHeight(_cardSubs[j].text, subFont, cardWidth - 24);
            rowHeight = MAX(rowHeight, 12 + 34 + 8 + titleHeight + (subHeight > 0 ? 2 + subHeight : 0) + 12);
        }
        if (apply) {
            for (NSUInteger j = i; j < end; j++) {
                CGFloat x = (CGFloat)(j - i) * (cardWidth + gap);
                UIView *card = _cardViews[j];
                card.frame = CGRectMake(x, y, cardWidth, rowHeight);
                _cardTiles[j].frame = CGRectMake(12, 12, 34, 34);
                UILabel *pill = _cardPills[j];
                if (!pill.hidden) {
                    pill.font = pillFont;
                    CGFloat pillWidth = MIN(cardWidth - 70, ceil([pill sizeThatFits:CGSizeMake(cardWidth - 70, 22)].width) + 16);
                    pill.frame = CGRectMake(cardWidth - 12 - pillWidth, 12, pillWidth, 22);
                    pill.layer.cornerRadius = 11;
                }
                UILabel *title = _cardTitles[j], *sub = _cardSubs[j];
                title.font = titleFont;
                sub.font = subFont;
                CGFloat titleHeight = dashTextHeight(title.text, titleFont, cardWidth - 24);
                title.frame = CGRectMake(12, 12 + 34 + 8, cardWidth - 24, titleHeight);
                CGFloat subHeight = dashTextHeight(sub.text, subFont, cardWidth - 24);
                sub.frame = CGRectMake(12, 12 + 34 + 8 + titleHeight + 2, cardWidth - 24, subHeight);
                _cardButtons[j].frame = card.bounds;
            }
        }
        y += rowHeight + gap;
    }
    return y - gap - start;
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat width = size.width > 0 ? size.width : 350;
    [self refreshCards];
    return CGSizeMake(width, 6 + [self cardsHeightForWidth:width apply:NO y:0] + 2);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 1) return;
    [self refreshCards];
    [self cardsHeightForWidth:width apply:YES y:6];
}

- (void)cardTapped:(UIButton *)button {
    NSInteger index = button.tag;
    if (index < 0 || (NSUInteger)index >= _cards.count) return;
    dashHaptic();
    SGModRow *row = _cards[(NSUInteger)index];
    UIViewController *target = row.page ? row.page() : nil;
    if (!target) return;
    if (_openPage) _openPage(target);
    else SGShowPage(SGTopController(), target);
}

- (void)cardDown:(UIButton *)button {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:0.14 animations:^{ button.superview.transform = CGAffineTransformMakeScale(0.97, 0.97); }];
}

- (void)cardUp:(UIButton *)button {
    [UIView animateWithDuration:0.24 delay:0 usingSpringWithDamping:0.65 initialSpringVelocity:0.4
                        options:UIViewAnimationOptionAllowUserInteraction
                     animations:^{ button.superview.transform = CGAffineTransformIdentity; } completion:nil];
}
@end

NSArray<SGModRow *> *SGModDashboardRows(NSArray<SGModRow *> *cards, SGModRow *lookRow, NSArray<SGModRow *> *(^allPages)(void), void (^openPage)(UIViewController *)) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    SGModRow *hero = [SGModRow new];
    hero.customView = [[SGModDashboardHeroView alloc] initWithOpenPage:openPage];
    [rows addObject:hero];
    SGModRow *heading = [SGModRow new];
    heading.customView = [[SGModDashboardHeadingView alloc] initWithFrame:CGRectZero];
    [rows addObject:heading];
    for (NSUInteger i = 0; i < cards.count; i += 2) {
        NSArray<SGModRow *> *pair = [cards subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)2, cards.count - i))];
        SGModRow *row = [SGModRow new];
        row.customView = [[SGModDashboardCardsView alloc] initWithCards:pair openPage:openPage];
        [rows addObject:row];
    }
    return rows;
}
