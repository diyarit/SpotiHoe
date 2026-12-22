// Apple Transition -> AutoMix queue metadata conversion (Shared/AutoMix/SGAppleAutoMixMetadata.m).
#import <Foundation/Foundation.h>
#import "Shared/AutoMix/SGAppleAutoMix.h"

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static NSDictionary *automation(NSString *styleID, NSArray *points) {
    return @{ @"parameter": @{ @"id": styleID, @"styleParameterID": styleID }, @"points": points };
}
static NSDictionary *point(double time, double value) {
    return @{ @"songTime": @(time), @"value": @(value), @"curve": @{ @"linear": @{} } };
}
static NSDictionary *curvedPoint(double time, double value, NSDictionary *curve) {
    return @{ @"songTime": @(time), @"value": @(value), @"curve": curve ?: @{ @"linear": @{} } };
}

static NSDictionary *fixturePlanWithRates(double outGainStart, double outGainEnd, double inGainStart, double inGainEnd,
                                          NSArray *outRatePts, NSArray *inRatePts,
                                          NSDictionary *outCurve, NSDictionary *inCurve) {
    NSDictionary *outSchedule = @{
        @"startPlaybackSongTime": @188.62,
        @"playbackTransitionTimeRange": @[@0, @7.2275],
        @"automations": @[
            automation(@"ts_rate", outRatePts ?: @[point(188.62, 1), point(192.23, 1)]),
            automation(@"out_gain", @[curvedPoint(outGainStart, 1, outCurve), point(outGainEnd, 0)]),
            automation(@"remixfx_filter_a_cutoff", @[point(outGainStart, 20000), point(outGainEnd, 800)]),
        ],
    };
    NSDictionary *inSchedule = @{
        @"startPlaybackSongTime": @4.55,
        @"playbackTransitionTimeRange": @[@0, @7.2275],
        @"automations": @[
            automation(@"ts_rate", inRatePts ?: @[point(4.55, 1), point(8.165, 1)]),
            automation(@"out_gain", @[curvedPoint(inGainStart, 0, inCurve), point(inGainEnd, 1)]),
        ],
    };
    return @{
        @"summary": @{ @"outgoingSongTimeRange": @[@188.62, @195.84], @"incomingSongTimeRange": @[@4.55, @11.78] },
        @"schedule": @{ @"continuous": @{ @"_0": @{
            @"outgoingSongSchedule": outSchedule, @"incomingSongSchedule": inSchedule,
        } } },
    };
}

static NSDictionary *fixturePlan(double outGainStart, double outGainEnd, double inGainStart, double inGainEnd) {
    return fixturePlanWithRates(outGainStart, outGainEnd, inGainStart, inGainEnd, nil, nil, nil, nil);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *metadata = SGAppleAutoMixMetadataForTransition(fixturePlan(191.3275, 192.23, 5.905625, 7.26125), 133, 150.5);
        NSDictionary *out = metadata[@"outgoing"], *in = metadata[@"incoming"];
        check(out && in, @"a valid Apple beatMatchedPop plan yields outgoing and incoming metadata");
        check([out[@"audio.fade_out_start_time"] isEqual:@"189976"] && [out[@"audio.fade_out_duration"] isEqual:@"2254"] &&
              [out[@"automix.fade_out_cuepoint.position"] isEqual:@"192230"],
              @"outgoing window starts at the incoming fade-in and ends when the outgoing gain reaches zero");
        check([in[@"audio.fade_in_start_time"] isEqual:@"5906"] && [in[@"audio.fade_in_duration"] isEqual:@"2254"] &&
              [in[@"audio.fade_overlap"] isEqual:@"2254"] && [in[@"automix.fade_in_cuepoint.position"] isEqual:@"5906"],
              @"incoming window carries the overlap, start, duration and cuepoint");
        check([out[@"automix.fade_out_cuepoint.tempo"] isEqual:@"133"] && [out[@"automix.fade_in_cuepoint.tempo"] isEqual:@"150.5"] &&
              [in[@"automix.fade_in_cuepoint.tempo"] isEqual:@"150.5"],
              @"cuepoint tempos are strings from the analysis BPMs");
        NSArray *outCurve = [NSJSONSerialization JSONObjectWithData:[out[@"audio.fade_out_curves"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSArray *inCurve = [NSJSONSerialization JSONObjectWithData:[in[@"audio.fade_in_curves"] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        check([outCurve isKindOfClass:NSArray.class] && outCurve.count == 2 &&
              [outCurve[0][@"fade_curve"][0][@"y"] doubleValue] == 1 && [outCurve[1][@"fade_curve"][1][@"y"] doubleValue] == 0 &&
              [inCurve isKindOfClass:NSArray.class] && inCurve.count == 2 &&
              [inCurve[0][@"fade_curve"][0][@"y"] doubleValue] == 0 && [inCurve[1][@"fade_curve"][1][@"y"] doubleValue] == 1,
              @"gain curves keep full level before the fade and zero after it");
        check([out[@"audio.only_allow_fade_on_advance"] isEqual:@"true"] && [in[@"audio.automix_mode"] isEqual:@"auto"] &&
              [out[@"automix.fade_out_cuepoint.origin"] isEqual:@"ml"],
              @"only-allow-fade-on-advance, automix mode and cuepoint origin are set");
        check(SGAppleAutoMixMetadataForTransition(fixturePlan(188.7, 188.8, 5.0, 5.1), 120, 120) == nil,
              @"a plan whose effective overlap is under 50 ms is rejected");
        NSString *analysis = @"{\"musicKit\":{\"_0\":{\"audioAnalysis\":{\"attributes\":{\"bpm\":{\"main\":127.5,\"beginning\":120}}}}}}";
        NSString *flexOnlyAnalysis = @"{\"musicKit\":{\"_0\":{\"audioAnalysis\":{\"attributes\":{\"fades\":[]}},\"flexAnalysis\":{\"attributes\":{\"visualTempo\":{\"value\":[35.294117]}}}}}}";
        check(SGAppleAutoMixBPMFromAnalysis(analysis) == 127.5 &&
              fabs(SGAppleAutoMixBPMFromAnalysis(flexOnlyAnalysis) - 141.2) < 0.05 &&
              SGAppleAutoMixBPMFromAnalysis(nil) == 0,
              @"analysis BPM takes main, falls back to flexAnalysis visualTempo*4, and tolerates missing input");
        NSString *speedJSON = SGAppleAutoMixSpeedAutomationJSON(@{@"audio.fade_in_start_time": @"4555", @"audio.fade_in_duration": @"5415"}, 1.0, 1.074107);
        NSArray *speedPoints = [NSJSONSerialization JSONObjectWithData:[speedJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        double ratio = 1.074107;
        check([speedPoints isKindOfClass:NSArray.class] && speedPoints.count == 4 &&
              [speedPoints[0][@"from_position"] integerValue] == 0 &&
              fabs([speedPoints[0][@"speed"] doubleValue] - ratio) < 1e-5 &&
              [speedPoints[1][@"from_position"] integerValue] == 4555 + 5415 + 500 &&
              fabs([speedPoints[2][@"speed"] doubleValue] - (ratio + 2.0 * (1.0 - ratio) / 3.0)) < 1e-5 &&
              [speedPoints[3][@"from_position"] integerValue] == 4555 + 5415 + 2500 &&
              [speedPoints[3][@"speed"] doubleValue] == 1.0 &&
              SGAppleAutoMixSpeedAutomationJSON(@{@"audio.fade_in_start_time": @"0", @"audio.fade_in_duration": @"2254"}, 1.0, 1.0) == nil,
              @"speed automation ramps speedB/speedA back to 1 after the incoming fade and is omitted when speeds match");

        // Constant non-1.0 ts_rate (rateA=1.0, rateB=1.10): wall-clock overlap == outDurationMs, speedPoints ramps back to 1.0.
        NSDictionary *stretchedTransition = fixturePlanWithRates(
            190.0, 194.0, 5.0, 9.4,
            @[point(188.62, 1.0), point(195.84, 1.0)],
            @[point(4.55, 1.10), point(11.78, 1.10)],
            nil, nil);
        SGAppleAutoMixPlanData *stretched = SGAppleAutoMixPlanFromTransition(stretchedTransition, 120.0, 109.1, 200000, 180000);
        check(stretched != nil && stretched.overlapMs == stretched.outDurationMs &&
              labs((long)(stretched.inDurationMs - llround(stretched.outDurationMs * 1.10))) <= 5,
              @"non-1.0 ts_rate keeps wall-clock overlap equal to outDurationMs while stretching incoming span");
        check(stretched != nil && fabs(stretched.speedRatio - 1.10) < 0.005 &&
              stretched.speedPoints.count == 6 &&
              stretched.speedPoints.firstObject.fromPositionMs == 0 &&
              fabs(stretched.speedPoints.firstObject.speed - 1.10) < 0.005 &&
              fabs(stretched.speedPoints.lastObject.speed - 1.0) < 1e-6 &&
              stretched.incomingMetadata[@"audio.speed_automation"].length > 0,
              @"constant speed ratio emits initial speed at 0 ms plus a 5-step smooth ramp back to 1.0x");

        // Ramping ts_rate on both tracks: verifies relative speedB/speedA tracking across overlap and no drift when rateA != 1.0.
        NSDictionary *rampingTransition = fixturePlanWithRates(
            189.0, 193.5, 4.8, 9.5,
            @[point(188.62, 1.00), point(195.84, 0.94)],
            @[point(4.55, 1.04), point(11.78, 1.12)],
            nil, nil);
        SGAppleAutoMixPlanData *ramping = SGAppleAutoMixPlanFromTransition(rampingTransition, 125.0, 118.0, 200000, 180000);
        BOOL monotonicSpeedPos = ramping && ramping.speedPoints.count > 6;
        for (NSUInteger i = 1; monotonicSpeedPos && i < ramping.speedPoints.count; i++) {
            if (ramping.speedPoints[i].fromPositionMs <= ramping.speedPoints[i - 1].fromPositionMs) monotonicSpeedPos = NO;
        }
        check(ramping != nil && ramping.overlapMs == ramping.outDurationMs && monotonicSpeedPos &&
              fabs(ramping.speedPoints.lastObject.speed - 1.0) < 1e-6,
              @"ramping ts_rate on both tracks produces strictly increasing speed points returning to 1.0x");

        // Non-linear curve subdivision (exponential out, sCurve in).
        NSDictionary *curvedTransition = fixturePlanWithRates(
            190.0, 194.0, 5.0, 9.0, nil, nil,
            @{ @"exponential": @{ @"exponent": @2.0 } },
            @{ @"sCurve": @{} });
        SGAppleAutoMixPlanData *curved = SGAppleAutoMixPlanFromTransition(curvedTransition, 128.0, 128.0, 200000, 180000);
        check(curved != nil && curved.outGainCurves.count >= 8 && curved.inGainCurves.count >= 8 &&
              fabs(curved.outGainCurves.firstObject.startValue - 1.0) < 1e-6 &&
              fabs(curved.outGainCurves.lastObject.endValue - 0.0) < 1e-6 &&
              fabs(curved.inGainCurves.firstObject.startValue - 0.0) < 1e-6 &&
              fabs(curved.inGainCurves.lastObject.endValue - 1.0) < 1e-6,
              @"non-linear exponential/sCurve gain curves are subdivided into smooth piecewise-linear segments");
        check(curved != nil && [curved.automationParameterIDs containsObject:@"ts_rate"] &&
              [curved.automationParameterIDs containsObject:@"out_gain"] &&
              [curved.automationParameterIDs containsObject:@"remixfx_filter_a_cutoff"],
              @"automationParameterIDs collects every parameter emitted by Apple TransitionPlanner");

        // Spotify master duration safety: clamps mild trailing silence difference, rejects wildly mismatched edits.
        SGAppleAutoMixPlanData *clamped = SGAppleAutoMixPlanFromTransition(
            fixturePlan(191.3275, 192.23, 5.905625, 7.26125), 133, 150.5, 191500, 180000);
        check(clamped != nil && clamped.outStartMs + clamped.outDurationMs <= 191355 && clamped.overlapMs == clamped.outDurationMs,
              @"mild Spotify master duration mismatch clamps outEnd safely before EOF");
        SGAppleAutoMixPlanData *rejectedShort = SGAppleAutoMixPlanFromTransition(
            fixturePlan(191.3275, 192.23, 5.905625, 7.26125), 133, 150.5, 180000, 180000);
        check(rejectedShort == nil,
              @"wildly mismatched Spotify duration (plan past EOF by > 5 s) is rejected cleanly");

        printf("AutoMix Apple plan checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
