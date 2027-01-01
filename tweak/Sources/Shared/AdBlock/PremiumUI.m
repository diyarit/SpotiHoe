// Legacy AdsProductState fallback (from EeveeSpotifyReincarnated, GPL-3.0). On Spotify 9.2.6,
// SPTAdsProductState is gone and AdsPlatform_AdsAPI.AdsProductState is pure Swift without an ObjC
// adsEnabled selector; keep the guarded fallback for older builds and log clearly when skipped.
#import "Core/SGCore.h"
#import "AdBlock.h"
#import <objc/runtime.h>
#include <stdlib.h>

static Method ownMethod(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == selector) { found = list[i]; break; }
    }
    free(list);
    return found;
}

static bool SGAdsDisabled(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return false;
}

__attribute__((constructor)) static void SGInstallPremiumUIHooks(void) {
    if (!SGHidden(SGKeyFakePremium)) return;
    NSArray<NSString *> *names = @[@"SPTAdsProductState", @"_TtC18AdsPlatform_AdsAPI15AdsProductState"];
    SEL selector = NSSelectorFromString(@"adsEnabled");
    NSMutableArray<NSString *> *installed = [NSMutableArray array];
    for (NSString *name in names) {
        Class cls = NSClassFromString(name);
        Method method = ownMethod(cls, selector);
        if (!method || method_getNumberOfArguments(method) != 2) continue;
        char type[8] = {0};
        method_getReturnType(method, type, sizeof(type));
        if (type[0] != 'B' && type[0] != 'c') continue;
        method_setImplementation(method, (IMP)SGAdsDisabled);
        [installed addObject:name];
    }
    if (installed.count) {
        SGLog(@"premium ui: hooked adsEnabled on [%@]", [installed componentsJoinedByString:@", "]);
        SGAccountDiagSetHooks(@"Premium UI", installed, @[]);
    } else {
        SGLog(@"premium ui: adsEnabled ObjC selector absent on this Spotify build (handled via attributes/config)");
        SGAccountDiagSetHooks(@"Premium UI", @[], @[@"adsEnabled (ObjC selector absent)"]);
    }
}
