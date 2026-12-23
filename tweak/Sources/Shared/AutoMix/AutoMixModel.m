#import "AutoMix.h"
#import "Core/SGPrefs.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Core/SGLog.h"
#include <math.h>

NSNotificationName const SGAutoMixStatusDidChangeNotification = @"spotihoe.automix.statusChanged";

BOOL SGAutoMixSupportedVersion(NSString *version) {
    return [version isEqualToString:@"9.1.90"] || [version isEqualToString:@"9.1.94"] || [version hasPrefix:@"9.2."];
}

BOOL SGAutoMixEnabled(void) {
    return SGFlag(SGKeyAutoMix, NO);
}

BOOL SGAutoMixUsesBeatMatching(void) {
    return SGAutoMixCurrentStyle() == SGAutoMixBeatMatched;
}

BOOL SGAutoMixSmartShuffleEnabled(void) {
    return SGFlag(SGKeyAutoMixSmartShuffle, YES);
}

BOOL SGAutoMixPreserveHandQueue(void) {
    return SGFlag(SGKeyAutoMixPreserveQueue, YES);
}

BOOL SGAutoMixEchoOutEnabled(void) {
    return SGFlag(SGKeyAutoMixEchoOut, YES);
}

BOOL SGAutoMixDualDeckEnabled(void) {
    return SGFlag(SGKeyAutoMixDualDeck, YES);
}

BOOL SGAutoMixCurveEffectsEnabled(void) {
    return SGFlag(SGKeyAutoMixCurveEffects, YES);
}

NSInteger SGAutoMixBlendSeconds(void) {
    return MAX(1, MIN(12, SGInt(SGKeyAutoMixLength, 5)));
}

static BOOL whereOn(NSString *key) {
    return SGFlag(key, YES);
}

BOOL SGAutoMixContextAllowed(NSString *uri) {
    if (![uri isKindOfClass:NSString.class]) return NO;
    if ([uri hasPrefix:@"context://"]) uri = [uri substringFromIndex:10];
    NSArray<NSString *> *parts = [uri componentsSeparatedByString:@":"];
    if (parts.count < 2 || ![parts[0] isEqualToString:@"spotify"]) return NO;
    NSString *kind = parts[1];
    if ([kind isEqualToString:@"playlist"]) return whereOn(SGKeyAutoMixPlaylists);
    if ([kind isEqualToString:@"album"]) return whereOn(SGKeyAutoMixAlbums);
    if ([kind isEqualToString:@"collection"]) return whereOn(SGKeyAutoMixLikedSongs);
    if ([kind isEqualToString:@"artist"] || [kind isEqualToString:@"station"] || [kind isEqualToString:@"radio"])
        return whereOn(SGKeyAutoMixRadio);
    if ([kind isEqualToString:@"user"]) {
        if ([parts containsObject:@"playlist"]) return whereOn(SGKeyAutoMixPlaylists);
        if ([parts.lastObject isEqualToString:@"tracks"] || [parts.lastObject isEqualToString:@"collection"] ||
            [parts containsObject:@"collection"])
            return whereOn(SGKeyAutoMixLikedSongs);
    }
    return NO;
}

BOOL SGAutoMixTrackAllowed(NSString *uri, NSString *provider) {
    return [uri isKindOfClass:NSString.class] && [uri hasPrefix:@"spotify:track:"];
}

static BOOL hasPositiveNumber(id value) {
    double number = 0;
    if ([value isKindOfClass:NSNumber.class]) number = [value doubleValue];
    else if ([value isKindOfClass:NSString.class]) {
        NSScanner *scanner = [NSScanner scannerWithString:value];
        if (![scanner scanDouble:&number] || !scanner.isAtEnd) return NO;
    } else return NO;
    return isfinite(number) && number > 0;
}

BOOL SGAutoMixHasTransition(NSDictionary *metadata) {
    if (![metadata isKindOfClass:NSDictionary.class]) return NO;
    id uri = metadata[@"automix.transition_uri"];
    if ([uri isKindOfClass:NSString.class] && [uri length]) return YES;
    for (NSString *key in @[@"audio.fade_out_duration", @"audio.fade_overlap"]) {
        if (hasPositiveNumber(metadata[key])) return YES;
    }
    if ([metadata[@"automix.mode"] isEqual:@"default"]
        && hasPositiveNumber(metadata[@"automix.fade_out_cuepoint.position"])
        && hasPositiveNumber(metadata[@"automix.fade_out_cuepoint.tempo"])) {
        return YES;
    }
    return NO;
}

NSDictionary *SGAutoMixContextMetadata(NSString *uri, NSDictionary *metadata) {
    if (!SGAutoMixEnabled() || !SGAutoMixUsesBeatMatching() || !SGAutoMixContextAllowed(uri)) return nil;
    if (metadata && ![metadata isKindOfClass:NSDictionary.class]) return nil;
    if (metadata[@"automix.mode"] != nil || metadata[@"automix.mode_on_tracks"] != nil) return nil;
    NSMutableDictionary *patched = metadata ? [metadata mutableCopy] : [NSMutableDictionary dictionary];
    patched[@"automix.mode"] = @"regular";
    patched[@"automix.ignore_setting"] = @"true";
    patched[@"automix.queue"] = SGFlag(SGKeyAutoMixQueue, YES) ? @"true" : @"false";
    patched[@"automix.autoplay"] = SGFlag(SGKeyAutoMixAutoplay, YES) ? @"true" : @"false";
    return patched;
}

static NSDictionary<NSString *, NSNumber *> *playbackFlags(void) {
    static NSDictionary<NSString *, NSNumber *> *flags;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        flags = @{
            @"core-automix.automix_enabled": @YES,
            @"core-player.enable_heuristic_transitions": @YES,
            @"core-player.enable_pro_transitions_everywhere": @YES,
            @"core-player.enable_auto_transitions_everywhere": @YES,
            @"core-playback-setup.crossfade_enabled": @YES,
            @"ios-feature-settings.automix_enabled": @YES,
            @"ios-feature-settings.crossfade_enabled": @YES,
            @"ios-feature-settings.use_playback_settings_crossfade": @NO,
            @"ios-feature-settings.use_playback_settings_gapless": @NO,
            @"playback-settings.use_playback_settings_crossfade": @NO,
            @"playback-settings.use_playback_settings_gapless": @NO,
        };
    });
    return flags;
}

id SGAutoMixForcedFlagValue(NSString *key) {
    if (!SGAutoMixEnabled()) return nil;
    return playbackFlags()[key];
}

// The product-state values Spotify's Smart blend (Mixing tools) checks besides the remote-config flags.
// Current iOS reads them from the account attributes through SPTCoreProductState; when AutoMix is on and
// Spoof Premium is on these getters answer Premium even if the attribute rewrite missed a key.
// From PwEevee's AutoMixModel (GPL-3.0).
NSDictionary<NSString *, NSString *> *SGAutoMixProductStateValues(void) {
    static NSDictionary<NSString *, NSString *> *values;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        values = @{
            @"mixing-tools": @"EDIT",
            @"supports_playlist_mixing": @"1",
            @"supports_crossfade": @"1",
            @"supports_gapless": @"1",
            @"enable-crossfade-product-state": @"1",
            @"enable-gapless-product-state": @"1",
        };
    });
    if (!SGAutoMixEnabled() || !SGHidden(SGKeyFakePremium)) return nil;
    return values;
}

NSString *SGAutoMixProductStateValue(NSString *key) {
    if (![key isKindOfClass:NSString.class]) return nil;
    return SGAutoMixProductStateValues()[key];
}

static BOOL isAssignedValue(NSData *payload) {
    NSArray<SGPBField *> *value = payload.length ? SGPBParse(payload) : nil;
    NSData *identifierPayload = SGPBFirst(value, 1).payload;
    NSArray<SGPBField *> *identifier = identifierPayload.length ? SGPBParse(identifierPayload) : nil;
    return SGPBText(SGPBFirst(identifier, 1)) != nil && SGPBText(SGPBFirst(identifier, 2)) != nil;
}

static BOOL hasAssignedValues(NSArray<SGPBField *> *fields) {
    for (SGPBField *field in fields) {
        if (field.number == 3 && field.wire == 2 && isAssignedValue(field.payload)) return YES;
    }
    return NO;
}

// ResolveConfiguration (assignedValues at field 3) can be bare, inside a ResolveResponse (field 1) or
// inside a UcsResponse (field 1, then field 1). A configuration whose assignedValues list is empty still
// has its assignment id (string, field 1) or fetch time (varint, field 2) and nothing else.
static BOOL looksLikeConfiguration(NSData *data, NSInteger depth) {
    NSArray<SGPBField *> *fields = SGPBParse(data);
    if (!fields.count) return NO;
    if (hasAssignedValues(fields)) return YES;
    if (depth < 3) {
        for (SGPBField *field in fields) {
            if (field.number == 1 && field.wire == 2 && looksLikeConfiguration(field.payload, depth + 1)) return YES;
        }
    }
    for (SGPBField *field in fields) {
        if (field.number == 1 && field.wire == 2 && SGPBText(field).length) continue;
        if (field.number == 2 && field.wire == 0) continue;
        return NO;
    }
    return YES;
}

static BOOL configItemKey(NSArray<SGPBField *> *item, NSString **outComponent, NSString **outProperty) {
    NSString *component = nil, *property = nil;
    for (SGPBField *field in item) {
        if (field.wire != 2) continue;
        if (field.number == 5) component = SGPBText(field);
        else if (field.number == 6) property = SGPBText(field);
    }
    if (!component.length || !property.length) return NO;
    if (outComponent) *outComponent = component;
    if (outProperty) *outProperty = property;
    return YES;
}

static BOOL looksLikeFlatConfiguration(NSArray<SGPBField *> *fields) {
    NSUInteger checked = 0;
    for (SGPBField *field in fields) {
        if (field.number != 1 || field.wire != 2) continue;
        if (++checked > 8) break;
        NSArray<SGPBField *> *item = SGPBParse(field.payload);
        if (configItemKey(item, NULL, NULL)) return YES;
    }
    return NO;
}

// Spotify's flat configuration: repeated field 1 items { oneof value (1 bool, 2 int, 3 enum),
// field 5 component, field 6 property, field 8/9 metadata }. The device's config file starts
// with these items, not the UCS wrapper.
static NSData *patchConfigurationLevel(NSData *configuration, NSDictionary<NSString *, NSNumber *> *required) {
    NSMutableArray<SGPBField *> *fields = [SGPBParse(configuration) mutableCopy];
    if (!fields) return configuration;
    NSDictionary<NSString *, NSString *> *stringFlags = @{ @"core-player.automix_mode_for_user_playlists": @"Regular" };
    NSMutableSet<NSString *> *found = [NSMutableSet set];
    NSMutableArray<SGPBField *> *out = [NSMutableArray arrayWithCapacity:fields.count + required.count + stringFlags.count];
    for (SGPBField *field in fields) {
        if (field.number != 1 || field.wire != 2) { [out addObject:field]; continue; }
        NSArray<SGPBField *> *item = SGPBParse(field.payload);
        NSString *component = nil, *property = nil;
        if (!configItemKey(item, &component, &property)) { [out addObject:field]; continue; }
        NSString *key = [NSString stringWithFormat:@"%@.%@", component, property];
        NSNumber *forced = required[key];
        NSString *forcedString = stringFlags[key];
        if (!forced && !forcedString) { [out addObject:field]; continue; }
        [found addObject:key];
        NSMutableArray<SGPBField *> *newItem = [NSMutableArray array];
        if (forced) {
            if (forced.boolValue) [newItem addObject:SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 1)]))];
            else [newItem addObject:SGPBBytes(1, [NSData data])];
        } else {
            [newItem addObject:SGPBBytes(3, SGPBSerialize(@[SGPBString(1, forcedString)]))];
        }
        for (SGPBField *entry in item) {
            if (entry.number >= 1 && entry.number <= 3) continue;
            [newItem addObject:entry];
        }
        SGPBField *replacement = [SGPBField new];
        replacement.number = 1;
        replacement.wire = 2;
        replacement.payload = SGPBSerialize(newItem);
        [out addObject:replacement];
    }
    NSMutableDictionary<NSString *, NSString *> *allAdded = [NSMutableDictionary dictionary];
    for (NSString *key in required) allAdded[key] = [NSString stringWithFormat:@"b:%d", required[key].boolValue];
    for (NSString *key in stringFlags) allAdded[key] = [@"s:" stringByAppendingString:stringFlags[key]];
    NSUInteger added = 0;
    for (NSString *key in [allAdded.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if ([found containsObject:key]) continue;
        NSRange separator = [key rangeOfString:@"."];
        if (separator.location == NSNotFound) continue;
        NSString *component = [key substringToIndex:separator.location];
        NSString *property = [key substringFromIndex:separator.location + 1];
        NSString *spec = allAdded[key];
        NSMutableArray<SGPBField *> *item = [NSMutableArray array];
        if ([spec hasPrefix:@"b:"]) {
            if ([[spec substringFromIndex:2] boolValue]) [item addObject:SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 1)]))];
            else [item addObject:SGPBBytes(1, [NSData data])];
        } else {
            [item addObject:SGPBBytes(3, SGPBSerialize(@[SGPBString(1, [spec substringFromIndex:2])]))];
        }
        [item addObject:SGPBString(5, component)];
        [item addObject:SGPBString(6, property)];
        [out addObject:SGPBBytes(1, SGPBSerialize(item))];
        added++;
    }
    static NSInteger patchLogs;
    if (patchLogs < 12) {
        patchLogs++;
        SGLog(@"automix config patch: fields=%lu required=%lu found=%lu added=%lu", (unsigned long)fields.count,
              (unsigned long)required.count + (unsigned long)stringFlags.count, (unsigned long)found.count, (unsigned long)added);
    }
    return SGPBSerialize(out);
}

static NSData *patchConfiguration(NSData *configuration, NSDictionary<NSString *, NSNumber *> *required, NSInteger depth) {
    NSArray<SGPBField *> *fields = SGPBParse(configuration);
    if (!fields) return configuration;
    if (looksLikeFlatConfiguration(fields)) return patchConfigurationLevel(configuration, required);
    if (!hasAssignedValues(fields) && depth < 3) {
        BOOL sawCandidate = NO;
        for (NSUInteger index = 0; index < fields.count; index++) {
            SGPBField *field = fields[index];
            if (field.number != 1 || field.wire != 2 || !looksLikeConfiguration(field.payload, 0)) continue;
            sawCandidate = YES;
            NSData *nested = patchConfiguration(field.payload, required, depth + 1);
            if (nested == field.payload || [nested isEqualToData:field.payload]) continue;
            NSMutableArray<SGPBField *> *out = fields.mutableCopy;
            SGPBField *replacement = [field copy];
            replacement.payload = nested;
            out[index] = replacement;
            return SGPBSerialize(out);
        }
        // A wrapper is never a configuration itself: when its nested configuration was found and already
        // has every forced flag, leave the wrapper alone instead of adding fields to it.
        if (sawCandidate) return configuration;
    }
    return patchConfigurationLevel(configuration, required);
}

NSData *SGAutoMixConfiguration(NSData *configuration) {
    if (!SGAutoMixEnabled() || ![configuration isKindOfClass:NSData.class] || !configuration.length) return configuration;
    NSData *patched = patchConfiguration(configuration, playbackFlags(), 0);
    static NSInteger cfgLogs;
    if (cfgLogs < 8) {
        cfgLogs++;
        SGLog(@"automix config: setConfigurationProto len %lu->%lu", (unsigned long)configuration.length, (unsigned long)patched.length);
    }
    return patched;
}
