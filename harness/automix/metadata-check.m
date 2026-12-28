// AutoMix external feature matching (Shared/AutoMix/AutoMixMetadataProvider.m): Deezer row validation,
// tempo range checks, POSIX numeric parsing and ReccoBeats/disk-cache hydration guards.
#import <UIKit/UIKit.h>
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/AutoMix/AutoMixMetadataProvider.h"

NSString *SGURIString(id value) {
    return [value isKindOfClass:NSString.class] ? value :
        [value isKindOfClass:NSURL.class] ? [value absoluteString] : nil;
}
BOOL SGAutoMixHasTransition(NSDictionary *metadata) { return NO; }

#import "../../tweak/Sources/Shared/AutoMix/AutoMixMetadataProvider.m"

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static SGAutoMixTrackFeatures *features(NSString *title, NSString *artist) {
    SGAutoMixTrackFeatures *f = [SGAutoMixTrackFeatures new];
    f.uri = @"spotify:track:fixture";
    f.title = title;
    f.artistName = artist;
    return f;
}

@interface SGMetaTrack : NSObject
@property (nonatomic, strong) NSString *URI;
@property (nonatomic, copy) NSDictionary *metadata;
@property (nonatomic, copy) NSString *trackTitle;
@end
@implementation SGMetaTrack
@end

static SGMetaTrack *tempoTrack(NSString *uri, NSString *tempo) {
    SGMetaTrack *t = [SGMetaTrack new];
    t.URI = uri;
    t.trackTitle = uri;
    t.metadata = @{@"audio.tempo": tempo, @"audio.key": @"0", @"audio.mode": @"1"};
    return t;
}

int main(void) {
    @autoreleasepool {
        check(parseTempo(@128) == 128 && parseTempo(@"120.5") == 120.5 &&
              isnan(parseTempo(@0)) && isnan(parseTempo(@500)) && isnan(parseTempo(@"120,5")) &&
              isnan(parseTempo(nil)),
              @"external BPM parsing accepts 30-300 in POSIX form and rejects zero, absurd and comma decimals");

        SGAutoMixTrackFeatures *weeknd = features(@"Blinding Lights", @"The Weeknd");
        NSDictionary *good = @{@"id": @123, @"title": @"Blinding Lights", @"artist": @{@"name": @"The Weeknd"}};
        NSDictionary *remaster = @{@"title": @"Blinding Lights (Remastered 2019)", @"artist": @{@"name": @"The Weeknd"}};
        NSDictionary *live = @{@"title": @"Blinding Lights (Live)", @"artist": @{@"name": @"The Weeknd"}};
        NSDictionary *otherTitle = @{@"title": @"Save Your Tears", @"artist": @{@"name": @"The Weeknd"}};
        NSDictionary *otherArtist = @{@"title": @"Blinding Lights", @"artist": @{@"name": @"Drake"}};
        NSDictionary *missingArtist = @{@"title": @"Blinding Lights"};
        check(deezerResultMatches(good, weeknd) && deezerResultMatches(remaster, weeknd) &&
              !deezerResultMatches(live, weeknd) && !deezerResultMatches(otherTitle, weeknd) &&
              !deezerResultMatches(otherArtist, weeknd) && !deezerResultMatches(missingArtist, weeknd),
              @"Deezer rows must match the title (allowing remaster tags, not live edits) and the artist");

        SGAutoMixTrackFeatures *collab = features(@"Get Lucky (feat. Pharrell Williams)", @"Daft Punk, Pharrell Williams");
        NSDictionary *primary = @{@"title": @"Get Lucky", @"artist": @{@"name": @"Daft Punk"}};
        check([foldForMatch(@"Beyoncé") isEqualToString:@"beyonce"] &&
              deezerResultMatches(primary, collab),
              @"folding ignores diacritics and a primary Deezer artist matches Spotify's collaborator list");

        SGAutoMixTrackFeatures *recco = features(@"Song", @"Artist");
        recco.fadeOutTempoBPM = recco.fadeInTempoBPM = NAN;
        applyReccoEntry(recco, @{@"tempo": @0});
        check(isnan(recco.fadeOutTempoBPM), @"ReccoBeats zero tempo is ignored");
        applyReccoEntry(recco, @{@"tempo": @128, @"key": @5, @"mode": @1});
        check(recco.fadeOutTempoBPM == 128 && recco.fadeInTempoBPM == 128 &&
              [recco.source isEqualToString:@"reccobeats"] && [recco.camelotCode isEqual:@"7B"],
              @"ReccoBeats valid tempo and key are accepted and mapped");

        SGAutoMixTrackFeatures *disk = features(@"Song", @"Artist");
        disk.fadeOutTempoBPM = disk.fadeInTempoBPM = NAN;
        hydrateFromDiskEntry(disk, @{@"bpm": @0});
        check(isnan(disk.fadeOutTempoBPM), @"disk cache rejects a zero BPM");
        hydrateFromDiskEntry(disk, @{@"bpm": @121.5});
        check(disk.fadeOutTempoBPM == 121.5 && disk.fadeInTempoBPM == 121.5,
              @"disk cache hydrates a valid BPM");

        SGMetaTrack *tempoA = tempoTrack(@"spotify:track:tempoA", @"120");
        SGMetaTrack *tempoB = tempoTrack(@"spotify:track:tempoB", @"120");
        NSString *reason = nil;
        BOOL clash = NO;
        check(SGAutoMixAdaptiveBlendSeconds(tempoA, tempoB, 12, &reason, &clash) == 6 && !clash &&
              [reason hasPrefix:@"bar-aligned"],
              @"a harmonic 120 BPM pair blends over three bars at a 12 s cap");
        check(SGAutoMixAdaptiveBlendSeconds(tempoA, tempoB, 2, &reason, &clash) == 2 &&
              SGAutoMixAdaptiveBlendSeconds(tempoA, tempoB, 1, &reason, &clash) == 1,
              @"the adaptive blend never exceeds the configured blend length");
        SGMetaTrack *fast = tempoTrack(@"spotify:track:fast", @"170");
        check(SGAutoMixAdaptiveBlendSeconds(tempoA, fast, 12, &reason, &clash) == 1 && clash,
              @"a tempo clash returns the 1 s echo-out blend");

        SGAutoMixTrackFeatures *untitled = features(nil, @"Artist");
        __block BOOL called = NO, hit = YES;
        SGAutoMixAsyncFetchDeezerOne(untitled, ^(BOOL ok) { called = YES; hit = ok; });
        check(called && !hit, @"a track without a title never starts a Deezer lookup");

        // Disk cache path must live under SpotiHoe/AutoMix (zero legacy spoti.pw path).
        check([diskCacheURL().path containsString:@"SpotiHoe/AutoMix/features-cache.json"] &&
              ![diskCacheURL().path containsString:@"spoti.pw"],
              @"disk cache path lives under SpotiHoe/AutoMix");

        // Registered Apple sync feature provider supplies separate fadeOut/fadeIn BPM + Camelot key + energy.
        SGAutoMixRegisterAppleFeatureProviders(^NSDictionary<NSString *, NSNumber *> *(NSString *uri) {
            if ([uri isEqualToString:@"spotify:track:appleSync1"]) {
                return @{ @"fadeOutBPM": @124, @"fadeInBPM": @122, @"key": @6, @"mode": @0, @"energy": @0.82 };
            }
            return nil;
        }, nil);
        SGMetaTrack *appleTrack = [SGMetaTrack new];
        appleTrack.URI = @"spotify:track:appleSync1";
        appleTrack.trackTitle = @"Apple Sync Song";
        appleTrack.metadata = @{ @"title": @"Apple Sync Song" };
        SGAutoMixTrackFeatures *af = SGAutoMixFeaturesForTrack(appleTrack);
        check(af && fabs(af.fadeOutTempoBPM - 124.0) < 1e-6 && fabs(af.fadeInTempoBPM - 122.0) < 1e-6 &&
              [af.camelotCode isEqualToString:@"11A"] && [af.source isEqualToString:@"apple"] &&
              fabs(af.energy - 0.82) < 1e-6,
              @"registered Apple feature provider hydrates separate fade BPMs, Camelot key and energy");
        SGAutoMixRegisterAppleFeatureProviders(nil, nil);

        printf("AutoMix metadata checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
