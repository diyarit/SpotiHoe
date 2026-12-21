// Premium UI fallbacks from EeveeSpotifyReincarnated (GPL-3.0). The account rewrite is the source of truth;
// these cover the AdsPlatform product state, whose adsEnabled() gate can otherwise keep ad surfaces alive even
// after the core product state reports Premium.
#import "Core/SGCore.h"
#import "AdBlock.h"
#import <objc/runtime.h>
#include <string.h>

static bool SGAdsDisabled(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return false;
}

__attribute__((constructor)) static void SGInstallPremiumUIHooks(void) {
    if (!SGHidden(SGKeyFakePremium)) return;
    Class classes[] = { NSClassFromString(@"SPTAdsProductState"),
                        NSClassFromString(@"_TtC18AdsPlatform_AdsAPI15AdsProductState") };
    SEL selector = NSSelectorFromString(@"adsEnabled");
    for (size_t i = 0; i < sizeof(classes) / sizeof(classes[0]); i++) {
        Class cls = classes[i];
        Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
        if (!method || method_getNumberOfArguments(method) != 2) continue;
        const char *types = method_getTypeEncoding(method);
        if (!types || (types[0] != 'B' && types[0] != 'c')) continue;
        method_setImplementation(method, (IMP)SGAdsDisabled);
    }
}
