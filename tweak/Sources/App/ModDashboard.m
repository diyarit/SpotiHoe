#import "ModDashboard.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/Privacy/Privacy.h"
#import "Shared/Haptics/Haptics.h"
#import "App/Onboarding/Onboarding.h"
#import <QuartzCore/QuartzCore.h>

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

// The quick switches in the hero card: real settings, stored the moment they are tapped.
static NSArray<NSDictionary *> *dashQuickSwitches(void) {
    return @[
        @{@"title": SGL(@"dashboard.quick.ads", @"Hide ads"), @"key": SGKeyHideAds, @"on": @NO},
        @{@"title": SGL(@"dashboard.quick.upsells", @"Hide upsells"), @"key": SGKeyHideUpsells, @"on": @NO},
        @{@"title": SGL(@"dashboard.quick.telemetry", @"Block telemetry"), @"key": SGKeyBlockTelemetry, @"on": @YES},
        @{@"title": SGL(@"dashboard.quick.haptics", @"Control haptics"), @"key": SGKeyControlHaptics, @"on": @YES},
    ];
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

#pragma mark - brand row

@interface SGModDashboardBrandView : UIView
@end

@implementation SGModDashboardBrandView {
    UIImageView *_tile;
    UILabel *_name, *_sub;
    UIButton *_whatsNew;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGPageBackground();
    _tile = [[UIImageView alloc] initWithImage:dashTile(@"sparkles", SGGreen(), 44)];
    _tile.contentMode = UIViewContentModeScaleAspectFit;
    _tile.isAccessibilityElement = NO;
    _name = dashLabel(SGL(@"dashboard.brand.name", @"SpotiHoe"), UIColor.whiteColor, 1);
    _name.lineBreakMode = NSLineBreakByTruncatingTail;
    _name.accessibilityTraits = UIAccessibilityTraitHeader;
    _sub = dashLabel([NSString stringWithFormat:SGL(@"dashboard.brand.subtitle", @"Mod settings · %@"), @(SG_VERSION)],
                     [UIColor colorWithWhite:1 alpha:0.58], 1);
    _sub.lineBreakMode = NSLineBreakByTruncatingTail;
    _whatsNew = [UIButton buttonWithType:UIButtonTypeSystem];
    _whatsNew.hidden = SGWhatsNewChanges().count == 0;
    [_whatsNew addTarget:self action:@selector(whatsNewTapped) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *view in @[_tile, _name, _sub, _whatsNew]) [self addSubview:view];
    return self;
}

- (CGSize)sizeThatFits:(CGSize)size {
    return CGSizeMake(size.width, 60);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 1) return;
    _tile.frame = CGRectMake(0, 6, 44, 44);
    _name.font = dashFont(24, UIFontWeightHeavy, UIFontTextStyleTitle2);
    _sub.font = dashFont(12.5, UIFontWeightRegular, UIFontTextStyleFootnote);
    CGFloat pillWidth = 0;
    if (!_whatsNew.hidden) {
        UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
        look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        look.contentInsets = NSDirectionalEdgeInsetsMake(7, 12, 7, 12);
        look.baseForegroundColor = SGGreen();
        look.baseBackgroundColor = [SGGreen() colorWithAlphaComponent:0.16];
        look.attributedTitle = [[NSAttributedString alloc] initWithString:[SGL(@"settings.mod.whats_new.title", @"What's New") uppercaseString]
            attributes:@{NSFontAttributeName: dashFont(10.5, UIFontWeightHeavy, UIFontTextStyleCaption1), NSKernAttributeName: @0.4}];
        _whatsNew.configuration = look;
        _whatsNew.accessibilityLabel = SGL(@"settings.mod.whats_new.title", @"What's New");
        CGSize pillSize = [_whatsNew sizeThatFits:CGSizeMake(width * 0.6, 40)];
        pillWidth = ceil(pillSize.width);
        _whatsNew.frame = CGRectMake(width - pillWidth, 14, pillWidth, ceil(pillSize.height));
    }
    CGFloat textWidth = MAX(1, width - 54 - (pillWidth > 0 ? pillWidth + 10 : 0));
    _name.frame = CGRectMake(54, 5, textWidth, 30);
    _sub.frame = CGRectMake(54, 34, textWidth, 18);
}

- (void)whatsNewTapped {
    dashHaptic();
    SGShowWhatsNew();
}
@end

#pragma mark - hero card

@interface SGModDashboardHeroView : UIView
- (instancetype)initWithLookRow:(SGModRow *)lookRow allPages:(NSArray<SGModRow *> *(^)(void))allPages;
@end

@implementation SGModDashboardHeroView {
    SGModRow *_lookRow;
    NSArray<SGModRow *> *(^_allPages)(void);
    NSArray<NSDictionary *> *_quick;
    UIView *_card;
    CAGradientLayer *_wash;
    UILabel *_headline, *_subtitle;
    UIButton *_lookChip;
    NSArray<UIView *> *_statusChips;
    NSArray<UILabel *> *_statValues, *_statLabels;
    NSArray<UIButton *> *_quickButtons;
}

- (instancetype)initWithLookRow:(SGModRow *)lookRow allPages:(NSArray<SGModRow *> *(^)(void))allPages {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _lookRow = lookRow;
    _allPages = [allPages copy];
    _quick = dashQuickSwitches();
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

    UIColor *secondary = [UIColor colorWithWhite:1 alpha:0.58];
    _headline = dashLabel(SGL(@"dashboard.hero.title", @"Make Spotify yours."), UIColor.whiteColor, 0);
    _subtitle = dashLabel(SGL(@"dashboard.hero.subtitle", @"Every tweak in one place. Toggle a favourite below or jump straight to a page."),
                          secondary, 0);
    [_card addSubview:_headline];
    [_card addSubview:_subtitle];

    NSMutableArray<UIView *> *status = [NSMutableArray array];
    _lookChip = [UIButton buttonWithType:UIButtonTypeSystem];
    _lookChip.titleLabel.font = dashFont(11, UIFontWeightSemibold, UIFontTextStyleCaption1);
    _lookChip.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _lookChip.clipsToBounds = YES;
    _lookChip.layer.cornerRadius = 12;
    _lookChip.accessibilityHint = SGL(@"dashboard.look.hint", @"Double tap to switch between the Redesigned and Native looks.");
    [_lookChip addTarget:self action:@selector(lookTapped) forControlEvents:UIControlEventTouchUpInside];
    [status addObject:_lookChip];
    [_card addSubview:_lookChip];
    for (int i = 0; i < 2; i++) {
        UILabel *chip = dashLabel(@"", [UIColor colorWithWhite:1 alpha:0.75], 1);
        chip.textAlignment = NSTextAlignmentCenter;
        chip.lineBreakMode = NSLineBreakByTruncatingTail;
        chip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
        chip.clipsToBounds = YES;
        chip.layer.cornerRadius = 12;
        chip.font = dashFont(11, UIFontWeightSemibold, UIFontTextStyleCaption1);
        [status addObject:chip];
        [_card addSubview:chip];
    }
    _statusChips = status;

    NSMutableArray<UILabel *> *statValues = [NSMutableArray array], *statLabels = [NSMutableArray array];
    NSArray<NSString *> *statTitles = @[SGL(@"dashboard.stat.pages", @"Pages"),
                                        SGL(@"dashboard.stat.switches", @"Switches on"),
                                        SGL(@"dashboard.stat.version", @"Version")];
    for (NSUInteger i = 0; i < statTitles.count; i++) {
        UILabel *value = dashLabel(@"0", i == 1 ? SGAccentMark() : UIColor.whiteColor, 1);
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
    return self;
}

- (void)refreshStatus {
    BOOL redesigned = SGRedesignedUIStored();
    NSString *lookText = redesigned ? SGL(@"dashboard.look.redesigned", @"Redesigned") : SGL(@"dashboard.look.native", @"Native");
    [_lookChip setTitle:lookText forState:UIControlStateNormal];
    [_lookChip setTitleColor:redesigned ? SGGreen() : [UIColor colorWithWhite:1 alpha:0.75] forState:UIControlStateNormal];
    _lookChip.backgroundColor = redesigned ? [SGGreen() colorWithAlphaComponent:0.16] : [UIColor colorWithWhite:1 alpha:0.07];
    _lookChip.accessibilityLabel = [NSString stringWithFormat:SGL(@"dashboard.look.a11y", @"Look: %@"), lookText];
    ((UILabel *)_statusChips[1]).text = [NSString stringWithFormat:SGL(@"dashboard.chip.spotify", @"Spotify %@"), SGSpotifyVersion() ?: @"?"];
    ((UILabel *)_statusChips[2]).text = [NSString stringWithFormat:SGL(@"dashboard.chip.ios", @"iOS %@"), UIDevice.currentDevice.systemVersion];
}

- (void)lookTapped {
    if (!_lookRow) return;
    dashHaptic();
    BOOL on = SGFlag(_lookRow.key, _lookRow.defaultOn) != _lookRow.inverted;
    BOOL next = !on;
    if (_lookRow.storeSwitch) _lookRow.storeSwitch(next);
    else SGSetEnabled(_lookRow.key, next != _lookRow.inverted);
    if (_lookRow.changed) _lookRow.changed(next);
    [self refreshStatus];
}

- (void)refreshStats {
    NSUInteger pages = 0;
    for (SGModRow *row in _allPages ? _allPages() : @[]) if (!row.visible || row.visible()) pages++;
    NSUInteger on = 0;
    for (NSDictionary *item in _quick) if (SGFlag(item[@"key"], [item[@"on"] boolValue])) on++;
    NSArray<NSString *> *values = @[@(pages).stringValue, @(on).stringValue, @(SG_VERSION)];
    for (NSUInteger i = 0; i < _statValues.count; i++) {
        UILabel *value = _statValues[i];
        value.text = values[i];
        value.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", _statLabels[i].text, values[i]];
    }
}

- (void)refreshQuickChips {
    for (NSUInteger i = 0; i < _quickButtons.count; i++) {
        NSDictionary *item = _quick[i];
        BOOL on = SGFlag(item[@"key"], [item[@"on"] boolValue]);
        UIButton *button = _quickButtons[i];
        UIButtonConfiguration *look = button.configuration;
        look.baseBackgroundColor = on ? SGGreen() : [UIColor colorWithWhite:1 alpha:0.08];
        look.baseForegroundColor = on ? SGOnAccent() : [UIColor colorWithWhite:1 alpha:0.78];
        look.attributedTitle = [[NSAttributedString alloc] initWithString:item[@"title"]
            attributes:@{NSFontAttributeName: dashFont(13, UIFontWeightBold, UIFontTextStyleSubheadline)}];
        button.configuration = look;
        button.accessibilityLabel = item[@"title"];
        button.accessibilityValue = on ? SGL(@"common.on", @"On") : SGL(@"common.off", @"Off");
        button.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    }
}

- (CGFloat)cardHeightForWidth:(CGFloat)width {
    CGFloat inner = MAX(1, width - 36);
    UIFont *headFont = dashFont(25, UIFontWeightHeavy, UIFontTextStyleTitle1);
    UIFont *subFont = dashFont(13, UIFontWeightRegular, UIFontTextStyleSubheadline);
    CGFloat head = dashTextHeight(_headline.text, headFont, inner);
    CGFloat sub = dashTextHeight(_subtitle.text, subFont, inner);
    CGFloat status = dashFlow(_statusChips, 18, inner, 0, 24, 6, 6, ^CGFloat(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) return ceil([((UIButton *)view).titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 24)].width) + 20;
        return ceil([view sizeThatFits:CGSizeMake(CGFLOAT_MAX, 24)].width) + 20;
    }, NO);
    CGFloat quick = dashFlow(_quickButtons, 18, inner, 0, 36, 8, 8, ^CGFloat(UIView *view) {
        return ceil([view sizeThatFits:CGSizeMake(CGFLOAT_MAX, 36)].width);
    }, NO);
    return 18 + head + 6 + sub + 12 + status + 14 + 44 + 14 + quick + 16;
}

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat width = size.width > 0 ? size.width : 350;
    [self refreshStatus];
    [self refreshQuickChips];
    return CGSizeMake(width, 8 + [self cardHeightForWidth:width] + 10);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    if (width <= 1) return;
    [self refreshStatus];
    [self refreshStats];
    [self refreshQuickChips];
    CGFloat inner = MAX(1, width - 36);
    UIFont *headFont = dashFont(25, UIFontWeightHeavy, UIFontTextStyleTitle1);
    UIFont *subFont = dashFont(13, UIFontWeightRegular, UIFontTextStyleSubheadline);
    CGFloat cardHeight = [self cardHeightForWidth:width];
    _card.frame = CGRectMake(0, 8, width, cardHeight);
    _wash.frame = _card.bounds;

    NSString *titleText = SGL(@"dashboard.hero.title", @"Make Spotify yours.");
    _headline.font = headFont;
    NSMutableAttributedString *head = [[NSMutableAttributedString alloc] initWithString:titleText
        attributes:@{NSFontAttributeName: headFont, NSForegroundColorAttributeName: UIColor.whiteColor}];
    NSRange accent = [titleText rangeOfString:@"yours" options:NSCaseInsensitiveSearch];
    if (accent.location != NSNotFound) [head addAttribute:NSForegroundColorAttributeName value:SGGreen() range:accent];
    _headline.attributedText = head;
    _subtitle.font = subFont;

    CGFloat cursor = 18;
    CGFloat headHeight = dashTextHeight(titleText, headFont, inner);
    _headline.frame = CGRectMake(18, cursor, inner, headHeight);
    cursor += headHeight + 6;
    CGFloat subHeight = dashTextHeight(_subtitle.text, subFont, inner);
    _subtitle.frame = CGRectMake(18, cursor, inner, subHeight);
    cursor += subHeight + 12;
    _lookChip.titleLabel.font = dashFont(11, UIFontWeightSemibold, UIFontTextStyleCaption1);
    for (UIView *chip in _statusChips) if ([chip isKindOfClass:UILabel.class]) ((UILabel *)chip).font = dashFont(11, UIFontWeightSemibold, UIFontTextStyleCaption1);
    CGFloat statusHeight = dashFlow(_statusChips, 18, inner, cursor, 24, 6, 6, ^CGFloat(UIView *view) {
        if ([view isKindOfClass:UIButton.class]) return ceil([((UIButton *)view).titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 24)].width) + 20;
        return ceil([view sizeThatFits:CGSizeMake(CGFLOAT_MAX, 24)].width) + 20;
    }, YES);
    cursor += statusHeight + 14;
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
    BOOL on = SGFlag(item[@"key"], [item[@"on"] boolValue]);
    SGSetEnabled(item[@"key"], !on);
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
    SGModRow *brand = [SGModRow new];
    brand.customView = [[SGModDashboardBrandView alloc] initWithFrame:CGRectZero];
    [rows addObject:brand];
    SGModRow *hero = [SGModRow new];
    hero.customView = [[SGModDashboardHeroView alloc] initWithLookRow:lookRow allPages:allPages];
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
