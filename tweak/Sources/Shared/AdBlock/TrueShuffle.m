// TrueShuffle (ported from EeveeSpotifyReincarnated's GPL-3.0 TrueShuffle.x.swift): stops Smart Shuffle
// injecting recommended songs into the queue when the switch is on at launch.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "AdBlock.h"

static BOOL SGTrueShuffleNo(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return NO;
}

__attribute__((constructor)) static void SGInstallTrueShuffle(void) {
    if (!SGEnabled(SGKeyTrueShuffle)) return;
    int count = objc_getClassList(NULL, 0);
    if (count <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * (NSUInteger)count);
    if (!classes) return;
    count = objc_getClassList(classes, count);
    for (int i = 0; i < count; i++) {
        const char *name = class_getName(classes[i]);
        if (!name || !strstr(name, "SmartShuffleHandlerImplementation")) continue;
        NSArray<NSString *> *selectors = @[@"checkRecommendationsEnabled", @"recommendationIsBeingAddedWithTrackID:"];
        for (NSString *selectorName in selectors) {
            SEL selector = NSSelectorFromString(selectorName);
            Method method = class_getInstanceMethod(classes[i], selector);
            if (!method) continue;
            const char *types = method_getTypeEncoding(method);
            if (!types || (types[0] != 'B' && types[0] != 'c')) continue;
            method_setImplementation(method, (IMP)SGTrueShuffleNo);
        }
        break;
    }
    free(classes);
}
