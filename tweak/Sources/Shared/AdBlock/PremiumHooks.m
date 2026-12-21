// Client-side Premium getters (after flytify's GPL-3.0 PremiumHooks.x) and the Siri "play as radio"
// fix (after EeveeSpotifyReincarnated's GPL-3.0 SiriNoPlayAsRadio.x). Installed only while Spoof Premium
// is on at launch; every hook checks the class and selector first so a renamed release stays stock.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "AdBlock.h"

static BOOL SGYesForBool(id self, SEL _cmd) {
    (void)self;
    (void)_cmd;
    return YES;
}

static void hookBoolGetter(Class cls, NSString *selectorName) {
    if (!cls) return;
    SEL selector = NSSelectorFromString(selectorName);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 2) return;
    const char *types = method_getTypeEncoding(method);
    if (!types || (types[0] != 'B' && types[0] != 'c')) return;
    method_setImplementation(method, (IMP)SGYesForBool);
}

static id (*sg_mediaItemIdentifier)(id, SEL);

static id SGNoPlayAsRadioIdentifier(id self, SEL _cmd) {
    NSString *identifier = sg_mediaItemIdentifier(self, _cmd);
    if (![identifier isKindOfClass:NSString.class] || ![identifier containsString:@"play-command"]) return identifier;
    NSArray<NSString *> *parts = [identifier componentsSeparatedByString:@":"];
    if (parts.count < 3) return identifier;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:parts[2] options:0];
    if (!data) return identifier;
    id object = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil];
    if (![object isKindOfClass:NSMutableDictionary.class]) return identifier;
    NSMutableDictionary *json = object;
    NSDictionary *details = json[@"feedback_details"];
    if (![details isKindOfClass:NSDictionary.class] || ![details[@"restriction"] isEqual:@"play-as-radio"]) return identifier;
    id contextValue = json[@"context"];
    if (![contextValue isKindOfClass:NSMutableDictionary.class]) return identifier;
    NSMutableDictionary *context = contextValue;
    NSString *url = context[@"url"];
    if (![url isKindOfClass:NSString.class] || ![url containsString:@":station"]) return identifier;
    context[@"url"] = [url stringByReplacingOccurrencesOfString:@":station" withString:@""];
    json[@"context"] = context;
    NSData *updated = [NSJSONSerialization dataWithJSONObject:json options:0 error:nil];
    if (!updated) return identifier;
    return [NSString stringWithFormat:@"spotify:play-command:%@", [updated base64EncodedStringWithOptions:0]];
}

__attribute__((constructor)) static void SGInstallPremiumHooks(void) {
    if (!SGHidden(SGKeyFakePremium)) return;
    NSArray<NSString *> *classes = @[
        @"SPTCoreProductState",
        @"SPTPremiumService",
        @"SPTAppRemoteUserCapabilities",
        @"SPTPlayerService",
        @"_TtC17Player_CommonImpl30SPTPlayerServiceImplementation",
    ];
    for (NSString *name in classes) {
        Class cls = NSClassFromString(name);
        for (NSString *selector in @[@"isPremium", @"isPremiumUser", @"canPlayOnDemand"]) hookBoolGetter(cls, selector);
    }
    Class mediaItem = NSClassFromString(@"INMediaItem");
    SEL identifier = NSSelectorFromString(@"identifier");
    Method method = mediaItem ? class_getInstanceMethod(mediaItem, identifier) : NULL;
    if (method && method_getNumberOfArguments(method) == 2) {
        const char *types = method_getTypeEncoding(method);
        if (types && types[0] == '@') {
            sg_mediaItemIdentifier = (void *)method_getImplementation(method);
            IMP replacement = imp_implementationWithBlock(^id(id self) {
                return SGNoPlayAsRadioIdentifier(self, identifier);
            });
            method_setImplementation(method, replacement);
        }
    }
}
