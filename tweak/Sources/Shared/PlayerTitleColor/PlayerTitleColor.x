#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Settings/SGMarquee.h"
#import "Settings/SGModPage.h"
#import "PlayerTitleColor.h"

static char kGradientKey, kMaskKey, kOriginalColorKey, kEffectModeKey, kTrackedKey;
static BOOL sg_applyingTitleColor;
static NSHashTable<UILabel *> *sg_trackedLabels;

static NSInteger titleMode(void) {
    NSInteger mode = SGInt(SGKeyPlayerTitleColorMode, 0);
    return mode >= 0 && mode <= 11 ? mode : 0;
}

static UIColor *titleSelectedColor(void) {
    return SGColorRGB(SGInt(SGKeyPlayerTitleColor, 0xFFFFFF));
}

static void setTitleColorRaw(UILabel *label, UIColor *color) {
    sg_applyingTitleColor = YES;
    label.textColor = color;
    sg_applyingTitleColor = NO;
}

static NSArray<UIColor *> *effectPalette(NSInteger mode) {
    switch (mode) {
        case 2: return @[[UIColor colorWithRed:.95 green:.12 blue:1 alpha:1], [UIColor colorWithRed:.20 green:.55 blue:1 alpha:1], [UIColor colorWithRed:.05 green:.95 blue:.85 alpha:1], [UIColor colorWithRed:.95 green:.12 blue:1 alpha:1]];
        case 3: return @[[UIColor colorWithRed:.02 green:.25 blue:.75 alpha:1], [UIColor colorWithRed:0 green:.78 blue:.95 alpha:1], [UIColor colorWithRed:.20 green:.95 blue:.72 alpha:1], [UIColor colorWithRed:.02 green:.25 blue:.75 alpha:1]];
        case 4: return @[[UIColor colorWithRed:.98 green:.22 blue:.16 alpha:1], [UIColor colorWithRed:1 green:.52 blue:.12 alpha:1], [UIColor colorWithRed:.88 green:.16 blue:.48 alpha:1], [UIColor colorWithRed:.98 green:.22 blue:.16 alpha:1]];
        case 5: return @[[UIColor colorWithRed:.08 green:.35 blue:.55 alpha:1], [UIColor colorWithRed:.25 green:.95 blue:.68 alpha:1], [UIColor colorWithRed:.48 green:.35 blue:.95 alpha:1], [UIColor colorWithRed:.08 green:.35 blue:.55 alpha:1]];
        case 6: return @[[UIColor colorWithRed:.55 green:.02 blue:.02 alpha:1], [UIColor colorWithRed:1 green:.18 blue:.02 alpha:1], [UIColor colorWithRed:1 green:.72 blue:.05 alpha:1], [UIColor colorWithRed:.55 green:.02 blue:.02 alpha:1]];
        case 7: return @[[UIColor colorWithRed:.18 green:.55 blue:.95 alpha:1], [UIColor colorWithRed:.65 green:.92 blue:1 alpha:1], [UIColor colorWithRed:.92 green:.98 blue:1 alpha:1], [UIColor colorWithRed:.18 green:.55 blue:.95 alpha:1]];
        case 8: return @[[UIColor colorWithRed:1 green:.28 blue:.62 alpha:1], [UIColor colorWithRed:.72 green:.30 blue:1 alpha:1], [UIColor colorWithRed:.25 green:.70 blue:1 alpha:1], [UIColor colorWithRed:1 green:.28 blue:.62 alpha:1]];
        case 9: return @[[UIColor colorWithRed:.52 green:.27 blue:.04 alpha:1], [UIColor colorWithRed:1 green:.72 blue:.18 alpha:1], [UIColor colorWithRed:1 green:.94 blue:.62 alpha:1], [UIColor colorWithRed:.52 green:.27 blue:.04 alpha:1]];
        case 10: return @[[UIColor colorWithRed:.02 green:.28 blue:.12 alpha:1], [UIColor colorWithRed:.12 green:.85 blue:.35 alpha:1], [UIColor colorWithRed:.72 green:1 blue:.35 alpha:1], [UIColor colorWithRed:.02 green:.28 blue:.12 alpha:1]];
        case 11: return @[[UIColor colorWithRed:0 green:.95 blue:1 alpha:1], [UIColor colorWithRed:.95 green:0 blue:.75 alpha:1], [UIColor colorWithRed:.68 green:.95 blue:.05 alpha:1], [UIColor colorWithRed:0 green:.95 blue:1 alpha:1]];
        case 1:
        default: return @[[UIColor colorWithRed:1 green:.12 blue:.35 alpha:1], [UIColor colorWithRed:1 green:.68 blue:.12 alpha:1], [UIColor colorWithRed:.25 green:.95 blue:.48 alpha:1], [UIColor colorWithRed:.18 green:.62 blue:1 alpha:1], [UIColor colorWithRed:.72 green:.28 blue:1 alpha:1], [UIColor colorWithRed:1 green:.12 blue:.35 alpha:1]];
    }
}

static NSArray *cgColors(NSArray<UIColor *> *palette) {
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:palette.count];
    for (UIColor *color in palette) [colors addObject:(id)color.CGColor];
    return colors;
}

static NSArray *shiftedColors(NSArray<UIColor *> *palette, NSUInteger offset) {
    NSMutableArray *shifted = [NSMutableArray arrayWithCapacity:palette.count];
    for (NSUInteger i = 0; i < palette.count; i++) {
        [shifted addObject:(id)palette[(i + offset) % palette.count].CGColor];
    }
    return shifted;
}

static void updateGradient(UILabel *label, NSInteger mode) {
    if (!label || label.bounds.size.width < 1 || label.bounds.size.height < 1) return;
    CAGradientLayer *gradient = objc_getAssociatedObject(label, &kGradientKey);
    CATextLayer *mask = objc_getAssociatedObject(label, &kMaskKey);
    NSNumber *oldMode = objc_getAssociatedObject(label, &kEffectModeKey);
    if (!gradient) {
        gradient = [CAGradientLayer layer];
        gradient.startPoint = CGPointMake(0, .5);
        gradient.endPoint = CGPointMake(1, .5);
        [label.layer addSublayer:gradient];
        objc_setAssociatedObject(label, &kGradientKey, gradient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!oldMode || oldMode.integerValue != mode) {
        [gradient removeAnimationForKey:@"spotihoe.title.spectrum"];
        NSArray<UIColor *> *palette = effectPalette(mode);
        gradient.colors = cgColors(palette);
        NSArray *base = cgColors(palette);
        NSArray *shiftOne = shiftedColors(palette, 1);
        NSArray *shiftTwo = shiftedColors(palette, 2 % palette.count);
        CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"colors"];
        animation.values = @[base, shiftOne, shiftTwo, base];
        animation.keyTimes = @[@0.0, @0.3333, @0.6667, @1.0];
        animation.timingFunctions = @[
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
            [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear]
        ];
        animation.duration = mode == 1 ? 7.0 : 5.5;
        animation.repeatCount = HUGE_VALF;
        animation.calculationMode = kCAAnimationLinear;
        animation.removedOnCompletion = NO;
        animation.fillMode = kCAFillModeBoth;
        [gradient addAnimation:animation forKey:@"spotihoe.title.spectrum"];
        objc_setAssociatedObject(label, &kEffectModeKey, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!mask) {
        mask = [CATextLayer layer];
        gradient.mask = mask;
        objc_setAssociatedObject(label, &kMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    gradient.frame = label.bounds;
    mask.frame = gradient.bounds;
    mask.contentsScale = UIScreen.mainScreen.scale;
    mask.string = label.text.length ? label.text : (label.attributedText.string ?: @"");
    mask.fontSize = label.font.pointSize;
    mask.foregroundColor = UIColor.whiteColor.CGColor;
    mask.alignmentMode = label.textAlignment == NSTextAlignmentCenter ? kCAAlignmentCenter
        : (label.textAlignment == NSTextAlignmentRight ? kCAAlignmentRight : kCAAlignmentLeft);
    mask.wrapped = label.numberOfLines != 1;
    mask.truncationMode = label.lineBreakMode == NSLineBreakByTruncatingHead ? kCATruncationStart
        : (label.lineBreakMode == NSLineBreakByTruncatingMiddle ? kCATruncationMiddle : kCATruncationEnd);
    CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)(label.font.fontName ?: @"HelveticaNeue"), label.font.pointSize, NULL);
    if (font) {
        mask.font = font;
        CFRelease(font);
    }
    [CATransaction commit];
}

static void removeGradient(UILabel *label) {
    if (!label) return;
    CAGradientLayer *gradient = objc_getAssociatedObject(label, &kGradientKey);
    if (gradient) {
        gradient.mask = nil;
        [gradient removeAnimationForKey:@"spotihoe.title.spectrum"];
        [gradient removeFromSuperlayer];
    }
    objc_setAssociatedObject(label, &kGradientKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, &kEffectModeKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void applyTitleStyle(UILabel *label) {
    if (!label || !NSThread.isMainThread || !sg_trackedLabels || ![sg_trackedLabels containsObject:label]) return;
    if (!objc_getAssociatedObject(label, &kOriginalColorKey)) {
        objc_setAssociatedObject(label, &kOriginalColorKey, label.textColor ?: UIColor.whiteColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSInteger mode = titleMode();
    if (mode > 0) {
        updateGradient(label, mode);
        setTitleColorRaw(label, UIColor.clearColor);
    } else {
        removeGradient(label);
        setTitleColorRaw(label, titleSelectedColor());
    }
}

void SGPlayerTitleColorTrackLabel(UILabel *label) {
    if (![label isKindOfClass:UILabel.class]) return;
    if (!sg_trackedLabels) sg_trackedLabels = [NSHashTable weakObjectsHashTable];
    if (![sg_trackedLabels containsObject:label]) {
        [sg_trackedLabels addObject:label];
        objc_setAssociatedObject(label, &kTrackedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (NSThread.isMainThread) applyTitleStyle(label);
    else dispatch_async(dispatch_get_main_queue(), ^{ applyTitleStyle(label); });
}

static void trackTitleInView(UIView *host) {
    if (!host) return;
    UIView *holder = SGFirstView(host, ^BOOL(UIView *view) {
        return [view.accessibilityIdentifier isEqualToString:@"now-playing-title-label"];
    });
    if (!holder) return;
    UILabel *label = [holder isKindOfClass:UILabel.class] ? (UILabel *)holder
        : (UILabel *)SGFirstView(holder, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class]; });
    if ([label isKindOfClass:UILabel.class]) SGPlayerTitleColorTrackLabel(label);
}

void SGPlayerTitleColorTrackTitleInView(UIView *host) {
    trackTitleInView(host);
}

static void refreshAllTitles(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ refreshAllTitles(); });
        return;
    }
    for (UILabel *label in sg_trackedLabels.allObjects) applyTitleStyle(label);
}

void SGPlayerTitleColorRefreshAll(void) {
    refreshAllTitles();
}

static BOOL insideNowPlayingBar(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if ([v.accessibilityIdentifier isEqualToString:@"now-playing-bar-page"]) return YES;
        if ([NSStringFromClass(v.class) containsString:@"SGRBarText"]) return YES;
    }
    return NO;
}

// The bar's title is the topmost of its sibling marquee labels (title above artists).
static UILabel *barTitleLabelFor(SGMarqueeLabel *marquee) {
    if (!marquee.superview || !insideNowPlayingBar(marquee)) return nil;
    SGMarqueeLabel *top = nil;
    for (UIView *v in marquee.superview.subviews) {
        if (![v isKindOfClass:SGMarqueeLabel.class]) continue;
        if (!top || v.frame.origin.y < top.frame.origin.y) top = (SGMarqueeLabel *)v;
    }
    if (top != marquee) return nil;
    UIView *inner = SGFirstView(marquee, ^BOOL(UIView *view) { return [view isKindOfClass:UILabel.class]; });
    return [inner isKindOfClass:UILabel.class] ? (UILabel *)inner : nil;
}

%hook UILabel

- (void)layoutSubviews {
    %orig;
    if (!sg_applyingTitleColor && objc_getAssociatedObject(self, &kTrackedKey)) applyTitleStyle(self);
}

- (void)setText:(NSString *)text {
    %orig;
    if (!sg_applyingTitleColor && objc_getAssociatedObject(self, &kTrackedKey)) applyTitleStyle(self);
}

- (void)setAttributedText:(NSAttributedString *)attributedText {
    %orig;
    if (!sg_applyingTitleColor && objc_getAssociatedObject(self, &kTrackedKey)) applyTitleStyle(self);
}

- (void)setFont:(UIFont *)font {
    %orig;
    if (!sg_applyingTitleColor && objc_getAssociatedObject(self, &kTrackedKey)) applyTitleStyle(self);
}

- (void)setTextColor:(UIColor *)color {
    if (sg_applyingTitleColor || !objc_getAssociatedObject(self, &kTrackedKey)) {
        %orig;
        return;
    }
    if (color) objc_setAssociatedObject(self, &kOriginalColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    applyTitleStyle(self);
}

%end

%hook SGMarqueeLabel

- (void)layoutSubviews {
    %orig;
    UILabel *label = barTitleLabelFor(self);
    if (label) SGPlayerTitleColorTrackLabel(label);
}

%end

%hook _TtC20NowPlaying_ModesImpl23InformationElementsUnit

- (void)viewDidLayoutSubviews {
    %orig;
    trackTitleInView(((UIViewController *)self).viewIfLoaded);
}

%end

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController

- (void)viewDidLayoutSubviews {
    %orig;
    trackTitleInView(((UIViewController *)self).viewIfLoaded);
}

%end

%ctor {
    %init;
    sg_trackedLabels = [NSHashTable weakObjectsHashTable];
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTitleColorDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) {
        refreshAllTitles();
    }];
    SGRequireClasses(@[@"_TtC20NowPlaying_ModesImpl23InformationElementsUnit"]);
}
