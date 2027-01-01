// Client-side Premium hooks (ABI-verified for Spotify 9.2.6) and the independent Siri "play as radio" fix
// (after EeveeSpotifyReincarnated's GPL-3.0 SiriNoPlayAsRadio.x and TrackRowsEnabler). Every target checks
// class ownership and method type encodings first, and logs installed vs. skipped hooks.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>
#import "Core/SGCore.h"
#import "AdBlock.h"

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

static BOOL argTypeMatches(Method method, unsigned index, const char *allowed) {
    char type[16] = {0};
    method_getArgumentType(method, index, type, sizeof(type));
    return type[0] != '\0' && strchr(allowed, type[0]) != NULL;
}

static BOOL returnTypeMatches(Method method, const char *allowed) {
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    return type[0] != '\0' && strchr(allowed, type[0]) != NULL;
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

static void installSiriFix(NSMutableArray<NSString *> *installed, NSMutableArray<NSString *> *skipped) {
    Class mediaItem = NSClassFromString(@"INMediaItem");
    SEL identifier = NSSelectorFromString(@"identifier");
    Method method = ownMethod(mediaItem, identifier);
    if (method && method_getNumberOfArguments(method) == 2 && returnTypeMatches(method, "@")) {
        sg_mediaItemIdentifier = (void *)method_getImplementation(method);
        IMP replacement = imp_implementationWithBlock(^id(id self) {
            return SGNoPlayAsRadioIdentifier(self, identifier);
        });
        method_setImplementation(method, replacement);
        [installed addObject:@"INMediaItem.identifier"];
    } else {
        [skipped addObject:@"INMediaItem.identifier"];
    }
}

__attribute__((constructor)) static void SGInstallPremiumHooks(void) {
    NSMutableArray<NSString *> *installed = [NSMutableArray array];
    NSMutableArray<NSString *> *skipped = [NSMutableArray array];
    // Useful on any free account regardless of Spoof Premium.
    installSiriFix(installed, skipped);
    if (!SGHidden(SGKeyFakePremium)) {
        SGLog(@"premium hooks: Siri=%@ (Spoof Premium off)", installed.count ? @"on" : @"skipped");
        SGAccountDiagSetHooks(@"Premium hooks", installed, skipped);
        return;
    }

    // 1. App Remote / CarPlay user capabilities: canPlayOnDemand -> YES.
    Class payloadCtor = NSClassFromString(@"SPTAppProtocolPayloadConstructor");
    SEL capSel = NSSelectorFromString(@"currentRepresentationOfUserCapabilitiesCanPlayOnDemand:");
    Method capMethod = ownMethod(object_getClass(payloadCtor), capSel);
    if (capMethod && method_getNumberOfArguments(capMethod) == 3 &&
        returnTypeMatches(capMethod, "@") && argTypeMatches(capMethod, 2, "Bc")) {
        id (*orig)(id, SEL, BOOL) = (void *)method_getImplementation(capMethod);
        method_setImplementation(capMethod, imp_implementationWithBlock(^id(id self, BOOL canPlay) {
            (void)canPlay;
            return orig(self, capSel, YES);
        }));
        [installed addObject:@"SPTAppProtocolPayloadConstructor+canPlayOnDemand"];
    } else {
        [skipped addObject:@"SPTAppProtocolPayloadConstructor+canPlayOnDemand"];
    }

    // 2. On-demand set defense-in-depth: prevents stale cached free state from gating tracks.
    Class onDemand = NSClassFromString(@"SPTOnDemandSetImplementation");
    SEL containsSel = NSSelectorFromString(@"containsURL:");
    Method containsMethod = ownMethod(onDemand, containsSel);
    if (containsMethod && method_getNumberOfArguments(containsMethod) == 3 &&
        returnTypeMatches(containsMethod, "Bc") && argTypeMatches(containsMethod, 2, "@")) {
        method_setImplementation(containsMethod, imp_implementationWithBlock(^BOOL(id self, id url) {
            (void)self;
            return url != nil;
        }));
        [installed addObject:@"SPTOnDemandSetImplementation.containsURL:"];
    } else {
        [skipped addObject:@"SPTOnDemandSetImplementation.containsURL:"];
    }

    // 3. Artist page full track rows (9.2.6 URI_SpotifyURI category on NSURL).
    SEL artistURLSel = NSSelectorFromString(@"spt_freeTierArtistContentURLForArtistIdentifier:withOnDemandURLs:podcastEnabled:videoEnabled:onDemandTrialEnabled:trackRowsEnabled:shuffleEnabled:locale:timeZone:");
    Method artistURLMethod = ownMethod(object_getClass(NSURL.class), artistURLSel);
    if (artistURLMethod && method_getNumberOfArguments(artistURLMethod) == 11 &&
        returnTypeMatches(artistURLMethod, "@") &&
        argTypeMatches(artistURLMethod, 2, "@") && argTypeMatches(artistURLMethod, 3, "@") &&
        argTypeMatches(artistURLMethod, 4, "Bc") && argTypeMatches(artistURLMethod, 5, "Bc") &&
        argTypeMatches(artistURLMethod, 6, "Bc") && argTypeMatches(artistURLMethod, 7, "Bc") &&
        argTypeMatches(artistURLMethod, 8, "Bc") && argTypeMatches(artistURLMethod, 9, "@") &&
        argTypeMatches(artistURLMethod, 10, "@")) {
        id (*orig)(id, SEL, id, id, BOOL, BOOL, BOOL, BOOL, BOOL, id, id) = (void *)method_getImplementation(artistURLMethod);
        method_setImplementation(artistURLMethod, imp_implementationWithBlock(^id(id self, id artistID, id onDemandURLs, BOOL podcast, BOOL video, BOOL trial, BOOL trackRows, BOOL shuffle, id locale, id tz) {
            (void)video; (void)trackRows; (void)shuffle;
            return orig(self, artistURLSel, artistID, onDemandURLs, podcast, YES, trial, YES, NO, locale, tz);
        }));
        [installed addObject:@"NSURL+spt_freeTierArtistContentURL(trackRows=YES,video=YES)"];
    } else {
        [skipped addObject:@"NSURL+spt_freeTierArtistContentURL"];
    }

    // 4. SPTCoreProductState complete getter/converter coverage (9.2.6 verified ABI).
    Class productState = NSClassFromString(@"SPTCoreProductState");
    if (productState) {
        SEL subSel = NSSelectorFromString(@"objectForKeyedSubscript:");
        Method subMethod = ownMethod(productState, subSel);
        if (subMethod && method_getNumberOfArguments(subMethod) == 3 &&
            returnTypeMatches(subMethod, "@") && argTypeMatches(subMethod, 2, "@")) {
            id (*orig)(id, SEL, id) = (void *)method_getImplementation(subMethod);
            method_setImplementation(subMethod, imp_implementationWithBlock(^id(id self, id key) {
                NSString *forced = SGPremiumProductStateValue(key);
                return forced ?: orig(self, subSel, key);
            }));
            [installed addObject:@"SPTCoreProductState.objectForKeyedSubscript:"];
        } else {
            [skipped addObject:@"SPTCoreProductState.objectForKeyedSubscript:"];
        }

        SEL prevRulesSel = NSSelectorFromString(@"previousStreamingRules");
        Method prevRulesMethod = ownMethod(productState, prevRulesSel);
        if (prevRulesMethod && method_getNumberOfArguments(prevRulesMethod) == 2 &&
            returnTypeMatches(prevRulesMethod, "@")) {
            method_setImplementation(prevRulesMethod, imp_implementationWithBlock(^id(id self) {
                (void)self;
                return @"";
            }));
            [installed addObject:@"SPTCoreProductState.previousStreamingRules"];
        } else {
            [skipped addObject:@"SPTCoreProductState.previousStreamingRules"];
        }

        // Dictionary rewriting stays a no-op, matching upstream's safer model: over-seeding streaming-rules
        // greyed out tracks. The source account-attributes response is rewritten in Premium.m, and the direct
        // getters (objectForKeyedSubscript:/previousStreamingRules) above supply the keys the attribute map cannot.
        SEL initDictSel = NSSelectorFromString(@"initWithValuesDict:scheduler:");
        Method initDictMethod = ownMethod(productState, initDictSel);
        if (initDictMethod && method_getNumberOfArguments(initDictMethod) == 4 &&
            returnTypeMatches(initDictMethod, "@") && argTypeMatches(initDictMethod, 2, "@") && argTypeMatches(initDictMethod, 3, "^")) {
            id (*orig)(id, SEL, id, void *) = (void *)method_getImplementation(initDictMethod);
            method_setImplementation(initDictMethod, imp_implementationWithBlock(^id(id self, id values, void *scheduler) {
                return orig(self, initDictSel, values, scheduler);
            }));
            [installed addObject:@"SPTCoreProductState.initWithValuesDict:scheduler:"];
        } else {
            [skipped addObject:@"SPTCoreProductState.initWithValuesDict:scheduler:"];
        }

        for (NSString *selName in @[@"valuesDictFromMap:", @"valuesDictFromChangedKeys:"]) {
            SEL dictSel = NSSelectorFromString(selName);
            Method dictMethod = ownMethod(productState, dictSel);
            if (dictMethod && method_getNumberOfArguments(dictMethod) == 3 &&
                returnTypeMatches(dictMethod, "@") && argTypeMatches(dictMethod, 2, "r^")) {
                id (*orig)(id, SEL, const void *) = (void *)method_getImplementation(dictMethod);
                method_setImplementation(dictMethod, imp_implementationWithBlock(^id(id self, const void *ptr) {
                    return orig(self, dictSel, ptr);
                }));
                [installed addObject:[@"SPTCoreProductState." stringByAppendingString:selName]];
            } else {
                [skipped addObject:[@"SPTCoreProductState." stringByAppendingString:selName]];
            }
        }
    } else {
        [skipped addObject:@"SPTCoreProductState"];
    }

    SGLog(@"premium hooks: installed=[%@] skipped=[%@]",
          [installed componentsJoinedByString:@", "],
          [skipped componentsJoinedByString:@", "]);
    SGAccountDiagSetHooks(@"Premium hooks", installed, skipped);
}
