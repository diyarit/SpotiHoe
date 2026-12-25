#import "SGAppleAutoMix.h"
#include <math.h>
#include <string.h>

@implementation SGAppleAutoMixCurveSegment
- (instancetype)initWithStartPoint:(double)startPoint endPoint:(double)endPoint
                        startValue:(double)startValue endValue:(double)endValue {
    if ((self = [super init])) {
        _startPoint = startPoint;
        _endPoint = endPoint;
        _startValue = startValue;
        _endValue = endValue;
    }
    return self;
}
@end

@implementation SGAppleAutoMixSpeedPoint
- (instancetype)initWithFromPositionMs:(int64_t)fromPositionMs speed:(double)speed {
    if ((self = [super init])) {
        _fromPositionMs = fromPositionMs;
        _speed = speed;
    }
    return self;
}
@end

@interface SGAppleAutoMixPlanData ()
@property (nonatomic, readwrite) int64_t outStartMs;
@property (nonatomic, readwrite) int64_t outDurationMs;
@property (nonatomic, readwrite) int64_t inStartMs;
@property (nonatomic, readwrite) int64_t inDurationMs;
@property (nonatomic, readwrite) int64_t overlapMs;
@property (nonatomic, readwrite) double fromBPM;
@property (nonatomic, readwrite) double toBPM;
@property (nonatomic, readwrite) double speedRatio;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outGainCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inGainCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqLowCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqMidCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEqHighCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outFilterCutoffCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outFilterResonanceCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoSendCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoDryWetCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoDelayTimeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outEchoFeedbackCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbSendCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDryWetCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbRoomSizeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDecayTimeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbDampingCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *outReverbBrightnessCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqLowCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqMidCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEqHighCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inFilterCutoffCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inFilterResonanceCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoSendCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoDryWetCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoDelayTimeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inEchoFeedbackCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbSendCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDryWetCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbRoomSizeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDecayTimeCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbDampingCurves;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixCurveSegment *> *inReverbBrightnessCurves;
@property (nonatomic, readwrite) NSUInteger effectCurveSlotCount;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *activeEffectLabels;
@property (nonatomic, readwrite, copy) NSArray<SGAppleAutoMixSpeedPoint *> *speedPoints;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *outgoingMetadata;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSString *> *incomingMetadata;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *automationParameterIDs;
@end

@implementation SGAppleAutoMixPlanData
@end

static NSNumber *SGNumber(id value) {
    if ([value isKindOfClass:NSNumber.class]) return value;
    if (![value isKindOfClass:NSString.class]) return nil;
    double result = 0;
    NSScanner *scanner = [NSScanner scannerWithString:value];
    scanner.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return [scanner scanDouble:&result] && scanner.isAtEnd ? @(result) : nil;
}

static double SGDouble(id value, double fallback) {
    NSNumber *number = SGNumber(value);
    return number ? number.doubleValue : fallback;
}

static double SGClamp(double v, double lo, double hi) {
    return v < lo ? lo : (v > hi ? hi : v);
}

static NSDictionary *SGAutomation(NSDictionary *schedule, NSString *styleID) {
    id automations = schedule[@"automations"];
    if (![automations isKindOfClass:NSArray.class]) return nil;
    for (id automation in automations) {
        if (![automation isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *parameter = automation[@"parameter"];
        if (![parameter isKindOfClass:NSDictionary.class]) continue;
        id parameterID = parameter[@"styleParameterID"] ?: parameter[@"id"];
        if ([parameterID isKindOfClass:NSString.class] && [parameterID isEqualToString:styleID]) return automation;
    }
    return nil;
}

static NSArray<NSString *> *SGCollectParameterIDs(NSDictionary *outSchedule, NSDictionary *inSchedule) {
    NSMutableOrderedSet<NSString *> *ids = [NSMutableOrderedSet orderedSet];
    for (NSDictionary *sched in @[outSchedule ?: @{}, inSchedule ?: @{}]) {
        id automations = sched[@"automations"];
        if (![automations isKindOfClass:NSArray.class]) continue;
        for (id automation in automations) {
            if (![automation isKindOfClass:NSDictionary.class]) continue;
            NSDictionary *parameter = automation[@"parameter"];
            if (![parameter isKindOfClass:NSDictionary.class]) continue;
            id pid = parameter[@"styleParameterID"] ?: parameter[@"id"];
            if ([pid isKindOfClass:NSString.class] && [pid length]) [ids addObject:pid];
        }
    }
    return ids.array;
}

typedef NS_ENUM(NSInteger, SGPointCurveKind) {
    SGPointCurveLinear = 0,
    SGPointCurveExponential,
    SGPointCurveLogarithmic,
    SGPointCurveSCurve,
    SGPointCurveEqualPower,
    SGPointCurveHold,
    SGPointCurveSquareRoot,
};

static SGPointCurveKind SGParseCurveKind(id rawCurve, double *outPower) {
    if (outPower) *outPower = 2.0;
    if (![rawCurve isKindOfClass:NSDictionary.class]) return SGPointCurveLinear;
    NSDictionary *c = rawCurve;
    if (c[@"linear"]) return SGPointCurveLinear;
    if (c[@"hold"] || c[@"step"]) return SGPointCurveHold;
    if (c[@"sCurve"] || c[@"s_curve"] || c[@"smoothstep"]) return SGPointCurveSCurve;
    if (c[@"equalPower"] || c[@"equal_power"] || c[@"sine"] || c[@"cosine"]) return SGPointCurveEqualPower;
    if (c[@"squareRoot"] || c[@"square_root"]) return SGPointCurveSquareRoot;
    if (c[@"cubic"]) {
        if (outPower) *outPower = 3.0;
        return SGPointCurveExponential;
    }
    if (c[@"fourthPower"] || c[@"fourth_power"]) {
        if (outPower) *outPower = 4.0;
        return SGPointCurveExponential;
    }
    id exp = c[@"exponential"] ?: c[@"power"] ?: c[@"easeIn"];
    if (exp) {
        if ([exp isKindOfClass:NSDictionary.class]) {
            double p = SGDouble(exp[@"exponent"] ?: exp[@"factor"] ?: exp[@"curvature"] ?: exp[@"_0"], 2.0);
            if (isfinite(p) && p > 0.05 && p < 20.0 && outPower) *outPower = p;
        }
        return SGPointCurveExponential;
    }
    id log = c[@"logarithmic"] ?: c[@"easeOut"];
    if (log) {
        if ([log isKindOfClass:NSDictionary.class]) {
            double p = SGDouble(log[@"exponent"] ?: log[@"factor"] ?: log[@"curvature"] ?: log[@"_0"], 2.0);
            if (isfinite(p) && p > 0.05 && p < 20.0 && outPower) *outPower = p;
        }
        return SGPointCurveLogarithmic;
    }
    return SGPointCurveLinear;
}

static double SGApplyCurveShape(double u, SGPointCurveKind kind, double power) {
    u = SGClamp(u, 0.0, 1.0);
    switch (kind) {
        case SGPointCurveHold:
            return u < 1.0 ? 0.0 : 1.0;
        case SGPointCurveSquareRoot:
            return sqrt(u);
        case SGPointCurveExponential:
            return pow(u, power);
        case SGPointCurveLogarithmic:
            return 1.0 - pow(1.0 - u, power);
        case SGPointCurveSCurve:
            return u * u * (3.0 - 2.0 * u);
        case SGPointCurveEqualPower:
            return 0.5 - 0.5 * cos(M_PI * u);
        case SGPointCurveLinear:
        default:
            return u;
    }
}

static NSArray<NSDictionary *> *SGPoints(NSDictionary *schedule, NSString *styleID) {
    NSDictionary *automation = SGAutomation(schedule, styleID);
    id rawPoints = automation[@"points"];
    if (![rawPoints isKindOfClass:NSArray.class]) return @[];
    NSArray *points = rawPoints;
    if (!points.count) return @[];
    NSMutableArray<NSDictionary *> *out = [NSMutableArray arrayWithCapacity:points.count];
    for (id point in points) {
        if (![point isKindOfClass:NSDictionary.class]) continue;
        double time = SGDouble(point[@"songTime"], NAN);
        double value = SGDouble(point[@"value"], NAN);
        if (!isfinite(time) || !isfinite(value)) continue;
        double power = 2.0;
        SGPointCurveKind kind = SGParseCurveKind(point[@"curve"], &power);
        [out addObject:@{ @"time": @(time), @"value": @(value), @"kind": @(kind), @"power": @(power) }];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"time"] compare:b[@"time"]];
    }];
    return out;
}

// Holds the first/last value outside the automation's points; respects curve shaping inside.
static double SGEvaluatePoints(NSArray<NSDictionary *> *points, double time, double fallback) {
    if (!points.count) return fallback;
    if (time <= [points.firstObject[@"time"] doubleValue]) return [points.firstObject[@"value"] doubleValue];
    NSDictionary *last = points.lastObject;
    if (time >= [last[@"time"] doubleValue]) return [last[@"value"] doubleValue];
    for (NSUInteger i = 0; i + 1 < points.count; i++) {
        double t0 = [points[i][@"time"] doubleValue], t1 = [points[i + 1][@"time"] doubleValue];
        if (time <= t1) {
            double v0 = [points[i][@"value"] doubleValue], v1 = [points[i + 1][@"value"] doubleValue];
            if (t1 <= t0) return v1;
            double u = (time - t0) / (t1 - t0);
            SGPointCurveKind kind = (SGPointCurveKind)[points[i][@"kind"] integerValue];
            double power = [points[i][@"power"] doubleValue];
            double shaped = SGApplyCurveShape(u, kind, power > 0 ? power : 2.0);
            return v0 + (v1 - v0) * shaped;
        }
    }
    return [last[@"value"] doubleValue];
}

typedef struct {
    double x[257];     // song time (s)
    double y[257];     // transition timeline time (s)
    double rateStart;
    double rateEnd;
} SGTimeMap;

static BOOL SGBuildTimeMap(SGTimeMap *map, NSDictionary *schedule, NSArray *songTimeRange) {
    if (!map || !schedule) return NO;
    id rawPB = schedule[@"playbackTransitionTimeRange"];
    if (![rawPB isKindOfClass:NSArray.class]) return NO;
    NSArray *pb = rawPB;
    if (pb.count < 2) return NO;
    NSArray<NSDictionary *> *rate = SGPoints(schedule, @"ts_rate");
    double start = SGDouble(schedule[@"startPlaybackSongTime"], NAN);
    if (!isfinite(start) && [songTimeRange isKindOfClass:NSArray.class] && songTimeRange.count) {
        start = SGDouble(songTimeRange.firstObject, NAN);
    }
    if (!isfinite(start)) return NO;
    double end = SGDouble(songTimeRange.lastObject, NAN);
    if (!isfinite(end)) end = start;
    if (end < start + 0.001) end = start + 0.001;
    map->x[0] = start;
    map->y[0] = SGDouble(pb.firstObject, 0);
    for (int i = 1; i <= 256; i++) {
        map->x[i] = start + (end - start) * (double)i / 256.0;
        double mid = (map->x[i] + map->x[i - 1]) * 0.5;
        double speed = SGEvaluatePoints(rate, mid, 1.0);
        if (!isfinite(speed) || speed < 0.001) speed = 0.001;
        map->y[i] = map->y[i - 1] + (map->x[i] - map->x[i - 1]) / speed;
    }
    map->rateStart = SGEvaluatePoints(rate, start, 1.0);
    map->rateEnd = SGEvaluatePoints(rate, end, 1.0);
    return YES;
}

static double SGSample(double *xs, double *ys, double value) {
    if (value <= xs[0]) return ys[0];
    if (value >= xs[256]) return ys[256];
    NSUInteger low = 0, high = 256;
    while (high - low > 1) {
        NSUInteger mid = (low + high) / 2;
        if (xs[mid] <= value) low = mid; else high = mid;
    }
    double span = xs[high] - xs[low];
    return span > 0 ? ys[low] + (ys[high] - ys[low]) * (value - xs[low]) / span : ys[low];
}

static double SGMap(double value, double *xs, double *ys, double lowRate, double highRate) {
    if (value <= xs[0]) return ys[0] + lowRate * (value - xs[0]);
    if (value >= xs[256]) return ys[256] + highRate * (value - xs[256]);
    return SGSample(xs, ys, value);
}

static double SGValidRate(double rate) {
    return isfinite(rate) && rate > 0.001 ? rate : 0.001;
}

// Builds normalized [0..1] piecewise-linear curve segments, subdividing any non-linear spans.
static NSArray<SGAppleAutoMixCurveSegment *> *SGCurveSegments(NSArray<NSDictionary *> *points,
                                                              double windowStart, double windowLength,
                                                              double initial, double final) {
    if (!points.count || !(windowLength > 0)) {
        return @[[[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:0.0 endPoint:1.0
                                                             startValue:initial endValue:final]];
    }
    NSMutableArray<NSNumber *> *fractions = [NSMutableArray arrayWithObjects:@0.0, @1.0, nil];
    for (NSUInteger i = 0; i < points.count; i++) {
        double t0 = [points[i][@"time"] doubleValue];
        double x0 = (t0 - windowStart) / windowLength;
        if (x0 > 0.0 && x0 < 1.0) [fractions addObject:@(x0)];
        // Subdivide non-linear segments so Spotify's linear segments track Apple's curve shape accurately.
        SGPointCurveKind kind = (SGPointCurveKind)[points[i][@"kind"] integerValue];
        if (kind != SGPointCurveLinear && i + 1 < points.count) {
            double t1 = [points[i + 1][@"time"] doubleValue];
            double x1 = (t1 - windowStart) / windowLength;
            double lo = MAX(0.0, x0), hi = MIN(1.0, x1);
            if (hi - lo > 0.02) {
                const int steps = 8;
                for (int s = 1; s < steps; s++) {
                    double xs = lo + (hi - lo) * (double)s / (double)steps;
                    if (xs > 0.0 && xs < 1.0) [fractions addObject:@(xs)];
                }
            }
        }
    }
    [fractions sortUsingSelector:@selector(compare:)];
    NSMutableArray<NSNumber *> *unique = [NSMutableArray arrayWithCapacity:fractions.count];
    for (NSNumber *number in fractions) {
        if (!unique.count || fabs(number.doubleValue - unique.lastObject.doubleValue) > 1e-6) {
            [unique addObject:number];
        }
    }
    NSMutableArray<SGAppleAutoMixCurveSegment *> *segments = [NSMutableArray array];
    for (NSUInteger i = 0; i + 1 < unique.count; i++) {
        double x0 = unique[i].doubleValue, x1 = unique[i + 1].doubleValue;
        if (x1 - x0 <= 1e-9) continue;
        double y0 = SGClamp(SGEvaluatePoints(points, windowStart + x0 * windowLength, initial), 0.0, 1.0);
        double y1 = SGClamp(SGEvaluatePoints(points, windowStart + x1 * windowLength, final), 0.0, 1.0);
        if (segments.count) {
            SGAppleAutoMixCurveSegment *prev = segments.lastObject;
            double slope0 = (y1 - y0) / (x1 - x0);
            double prevSpan = prev.endPoint - prev.startPoint;
            double prevSlope = prevSpan > 0 ? (prev.endValue - prev.startValue) / prevSpan : 0;
            if (fabs(slope0 - prevSlope) < 1e-7 && fabs(y0 - prev.endValue) < 1e-7) {
                segments[segments.count - 1] = [[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:prev.startPoint
                                                                                             endPoint:x1
                                                                                           startValue:prev.startValue
                                                                                             endValue:y1];
                continue;
            }
        }
        [segments addObject:[[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:x0 endPoint:x1
                                                                        startValue:y0 endValue:y1]];
    }
    if (!segments.count) {
        [segments addObject:[[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:0.0 endPoint:1.0
                                                                        startValue:initial endValue:final]];
    }
    return segments;
}

static NSString *SGCurveSegmentsJSON(NSArray<SGAppleAutoMixCurveSegment *> *segments) {
    if (!segments.count) return nil;
    NSMutableArray<NSDictionary *> *arr = [NSMutableArray arrayWithCapacity:segments.count];
    for (SGAppleAutoMixCurveSegment *seg in segments) {
        [arr addObject:@{
            @"start_point": @(seg.startPoint),
            @"end_point": @(seg.endPoint),
            @"fade_curve": @[@{ @"x": @0, @"y": @(seg.startValue) }, @{ @"x": @1, @"y": @(seg.endValue) }],
        }];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

static NSString *SGSpeedPointsJSON(NSArray<SGAppleAutoMixSpeedPoint *> *points) {
    if (!points.count) return nil;
    NSMutableArray<NSDictionary *> *arr = [NSMutableArray arrayWithCapacity:points.count];
    for (SGAppleAutoMixSpeedPoint *pt in points) {
        [arr addObject:@{ @"from_position": @(pt.fromPositionMs), @"speed": @(pt.speed) }];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

// Builds Track B's speed automation from Apple's outgoing & incoming ts_rate curves.
// Because Spotify plays Track A at 1.0x and applies speed automation to Track B, Track B runs
// at relSpeed(t) = rateB(songTimeB(t)) / rateA(songTimeA(t)) across the overlap, keeping beats
// sample-locked even when Apple ramps tempos, then smoothly returns to 1.0x after the blend.
static NSArray<SGAppleAutoMixSpeedPoint *> *SGBuildSpeedPoints(NSArray<NSDictionary *> *outRate,
                                                               NSArray<NSDictionary *> *inRate,
                                                               SGTimeMap *outMap, SGTimeMap *inMap,
                                                               double tStart, double tEnd,
                                                               double inStart, double inSpan,
                                                               double *outEffectiveRatio) {
    enum { kSamples = 10 };
    double speeds[kSamples + 1];
    int64_t positions[kSamples + 1];
    double minSpeed = 1e9, maxSpeed = -1e9, sumSpeed = 0;

    for (int i = 0; i <= kSamples; i++) {
        double frac = (double)i / (double)kSamples;
        double t = tStart + (tEnd - tStart) * frac;
        double sA = SGMap(t, outMap->y, outMap->x, SGValidRate(outMap->rateStart), SGValidRate(outMap->rateEnd));
        double sB = SGMap(t, inMap->y, inMap->x, SGValidRate(inMap->rateStart), SGValidRate(inMap->rateEnd));
        double rA = SGValidRate(SGEvaluatePoints(outRate, sA, 1.0));
        double rB = SGValidRate(SGEvaluatePoints(inRate, sB, 1.0));
        // A relaxed song should stay close to its own tempo. Dual-Deck already stops at 8%;
        // the Apple path used to stretch as far as 33%, which races a slow track.
        double ratio = SGClamp(rB / rA, 0.94, 1.06);
        speeds[i] = ratio;
        positions[i] = (i == 0) ? 0 : (int64_t)llround(sB * 1000.0);
        if (ratio < minSpeed) minSpeed = ratio;
        if (ratio > maxSpeed) maxSpeed = ratio;
        sumSpeed += ratio;
    }

    double avgRatio = sumSpeed / (double)(kSamples + 1);
    if (outEffectiveRatio) *outEffectiveRatio = avgRatio;
    if (fabs(minSpeed - 1.0) <= 0.0005 && fabs(maxSpeed - 1.0) <= 0.0005) {
        return @[];
    }

    NSMutableArray<SGAppleAutoMixSpeedPoint *> *pts = [NSMutableArray array];
    BOOL variesAcrossOverlap = (maxSpeed - minSpeed) > 0.002;
    if (variesAcrossOverlap) {
        for (int i = 0; i <= kSamples; i++) {
            int64_t pos = positions[i];
            if (pts.count && pos <= pts.lastObject.fromPositionMs) continue;
            if (pts.count && fabs(speeds[i] - pts.lastObject.speed) < 0.0005 && i < kSamples) continue;
            [pts addObject:[[SGAppleAutoMixSpeedPoint alloc] initWithFromPositionMs:pos speed:speeds[i]]];
        }
    } else {
        [pts addObject:[[SGAppleAutoMixSpeedPoint alloc] initWithFromPositionMs:0 speed:avgRatio]];
    }

    double endSpeed = pts.lastObject ? pts.lastObject.speed : avgRatio;
    int64_t endBase = (int64_t)llround((inStart + inSpan) * 1000.0);
    if (fabs(endSpeed - 1.0) > 0.0005) {
        // Smooth 5-step return to native 1.0x tempo after the blend completes (no audible pitch jump).
        const int64_t offsets[5] = { 400, 900, 1450, 2000, 2600 };
        for (int s = 0; s < 5; s++) {
            double frac = (double)(s + 1) / 5.0;
            double speed = (s == 4) ? 1.0 : (endSpeed + (1.0 - endSpeed) * frac);
            int64_t pos = endBase + offsets[s];
            if (pts.count && pos <= pts.lastObject.fromPositionMs) pos = pts.lastObject.fromPositionMs + 100;
            [pts addObject:[[SGAppleAutoMixSpeedPoint alloc] initWithFromPositionMs:pos speed:speed]];
        }
    }
    return pts;
}

// Samples an arbitrary song-time -> [0, 1] function into compact piecewise-linear Spotify curve segments.
static NSArray<SGAppleAutoMixCurveSegment *> *SGSampleMappedCurve(double windowStart, double windowLength,
                                                                  NSArray<NSArray<NSDictionary *> *> *sources,
                                                                  double (^eval)(double songTime)) {
    if (!(windowLength > 0) || !eval) return nil;
    NSMutableArray<NSNumber *> *fracs = [NSMutableArray arrayWithObjects:@0.0, @1.0, nil];
    const int grid = 16;
    for (int i = 1; i < grid; i++) {
        [fracs addObject:@((double)i / (double)grid)];
    }
    for (NSArray<NSDictionary *> *pts in sources) {
        for (NSDictionary *pt in pts) {
            double x = ([pt[@"time"] doubleValue] - windowStart) / windowLength;
            if (x > 0.0 && x < 1.0) [fracs addObject:@(x)];
        }
    }
    [fracs sortUsingSelector:@selector(compare:)];
    NSMutableArray<NSNumber *> *unique = [NSMutableArray arrayWithCapacity:fracs.count];
    for (NSNumber *n in fracs) {
        if (!unique.count || fabs(n.doubleValue - unique.lastObject.doubleValue) > 1e-4) {
            [unique addObject:n];
        }
    }
    NSMutableArray<SGAppleAutoMixCurveSegment *> *segments = [NSMutableArray array];
    for (NSUInteger i = 0; i + 1 < unique.count; i++) {
        double x0 = unique[i].doubleValue, x1 = unique[i + 1].doubleValue;
        if (x1 - x0 <= 1e-6) continue;
        double y0 = SGClamp(eval(windowStart + x0 * windowLength), 0.0, 1.0);
        double y1 = SGClamp(eval(windowStart + x1 * windowLength), 0.0, 1.0);
        if (segments.count) {
            SGAppleAutoMixCurveSegment *prev = segments.lastObject;
            double span = x1 - x0;
            double prevSpan = prev.endPoint - prev.startPoint;
            double slope = (y1 - y0) / span;
            double prevSlope = prevSpan > 0 ? (prev.endValue - prev.startValue) / prevSpan : 0;
            if (fabs(y0 - prev.endValue) < 1e-4 && fabs(slope - prevSlope) < 1e-3) {
                segments[segments.count - 1] = [[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:prev.startPoint
                                                                                             endPoint:x1
                                                                                           startValue:prev.startValue
                                                                                             endValue:y1];
                continue;
            }
        }
        [segments addObject:[[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:x0 endPoint:x1
                                                                        startValue:y0 endValue:y1]];
    }
    return segments.count ? segments : nil;
}

static NSArray<SGAppleAutoMixCurveSegment *> *SGConstantCurve(double value) {
    double v = SGClamp(value, 0.0, 1.0);
    return @[[[SGAppleAutoMixCurveSegment alloc] initWithStartPoint:0.0 endPoint:1.0 startValue:v endValue:v]];
}

// Spotify 9.2.6 bipolar filter cutoff mapping (verified at 0x10759c310 & 0x1069f383c):
//   [0.0, 0.5) = Low-Pass Filter (20 Hz -> 20 kHz log-scaled), 0.5 = neutral/bypass,
//   (0.5, 1.0] = High-Pass Filter (20 Hz -> 20 kHz log-scaled).
static double SGLogHzNorm(double hz) {
    double clamped = SGClamp(hz, 20.0, 20000.0);
    return SGClamp(log(clamped / 20.0) / log(1000.0), 0.0, 1.0);
}

static double SGLPFToSpotifyCutoff(double hz) {
    return 0.5 * SGLogHzNorm(hz);
}

static double SGHPFToSpotifyCutoff(double hz) {
    return 0.5 + 0.5 * SGLogHzNorm(hz);
}

// Secondary simultaneous HPF -> 3-band EQ low attenuation (40 Hz = 1.0 neutral, >= 450 Hz = 0.12 cut).
static double SGHPFToSpotifyEqLow(double hz) {
    if (hz <= 40.0) return 1.0;
    double t = SGClamp(log(hz / 40.0) / log(450.0 / 40.0), 0.0, 1.0);
    return 1.0 - 0.88 * t;
}

// Secondary simultaneous LPF -> 3-band EQ high attenuation (>= 12 kHz = 1.0 neutral, <= 800 Hz = 0.18 cut).
static double SGLPFToSpotifyEqHigh(double hz) {
    if (hz >= 12000.0) return 1.0;
    double t = SGClamp(log(12000.0 / MAX(20.0, hz)) / log(12000.0 / 800.0), 0.0, 1.0);
    return 1.0 - 0.82 * t;
}

typedef struct {
    NSArray<SGAppleAutoMixCurveSegment *> *__strong eqLow;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong eqMid;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong eqHigh;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong filterCutoff;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong filterResonance;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong echoSend;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong echoDryWet;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong echoDelayTime;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong echoFeedback;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbSend;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbDryWet;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbRoomSize;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbDecayTime;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbDamping;
    NSArray<SGAppleAutoMixCurveSegment *> *__strong reverbBrightness;
} SGSideEffectCurves;

static void SGExtractSideEffects(NSDictionary *schedule, double windowStart, double windowSpan,
                                 NSString *prefix, SGSideEffectCurves *outFX,
                                 NSMutableArray<NSString *> *labels,
                                 NSMutableDictionary<NSString *, NSString *> *meta,
                                 NSString *metaSide) {
    if (!schedule || !outFX || !(windowSpan > 0.05)) return;

    // 1. Filters (Apple RemixFX filter A/B + standalone lp_cutoff_freq / hp_cutoff_freq).
    NSArray<NSDictionary *> *faType = SGPoints(schedule, @"remixfx_filter_a_type");
    NSArray<NSDictionary *> *faCut  = SGPoints(schedule, @"remixfx_filter_a_cutoff");
    NSArray<NSDictionary *> *faRes  = SGPoints(schedule, @"remixfx_filter_a_resonance");
    NSArray<NSDictionary *> *fbType = SGPoints(schedule, @"remixfx_filter_b_type");
    NSArray<NSDictionary *> *fbCut  = SGPoints(schedule, @"remixfx_filter_b_cutoff");
    NSArray<NSDictionary *> *fbRes  = SGPoints(schedule, @"remixfx_filter_b_resonance");
    NSArray<NSDictionary *> *lpCut  = SGPoints(schedule, @"lp_cutoff_freq");
    NSArray<NSDictionary *> *lpRes  = SGPoints(schedule, @"lp_reso");
    NSArray<NSDictionary *> *hpCut  = SGPoints(schedule, @"hp_cutoff_freq");
    NSArray<NSDictionary *> *hpRes  = SGPoints(schedule, @"hp_reso");

    double midTime = windowStart + windowSpan * 0.5;
    int typeA = faType.count ? (int)llround(SGEvaluatePoints(faType, midTime, 0.0)) : 0; // 0=LPF, 1=HPF
    int typeB = fbType.count ? (int)llround(SGEvaluatePoints(fbType, midTime, 1.0)) : 1;

    NSArray<NSDictionary *> *lpfCutPts = nil, *lpfResPts = nil;
    NSArray<NSDictionary *> *hpfCutPts = nil, *hpfResPts = nil;
    if (faCut.count) {
        if (typeA == 1) { hpfCutPts = faCut; hpfResPts = faRes; }
        else            { lpfCutPts = faCut; lpfResPts = faRes; }
    }
    if (fbCut.count) {
        if (typeB == 1 && !hpfCutPts) { hpfCutPts = fbCut; hpfResPts = fbRes; }
        else if (typeB == 0 && !lpfCutPts) { lpfCutPts = fbCut; lpfResPts = fbRes; }
    }
    if (!lpfCutPts && lpCut.count) { lpfCutPts = lpCut; lpfResPts = lpRes; }
    if (!hpfCutPts && hpCut.count) { hpfCutPts = hpCut; hpfResPts = hpRes; }

    double minLPF = 20000.0, maxHPF = 20.0;
    for (int i = 0; i <= 16; i++) {
        double t = windowStart + windowSpan * ((double)i / 16.0);
        if (lpfCutPts.count) {
            double hz = SGClamp(SGEvaluatePoints(lpfCutPts, t, 20000.0), 20.0, 20000.0);
            if (hz < minLPF) minLPF = hz;
        }
        if (hpfCutPts.count) {
            double hz = SGClamp(SGEvaluatePoints(hpfCutPts, t, 20.0), 20.0, 20000.0);
            if (hz > maxHPF) maxHPF = hz;
        }
    }
    BOOL lpfActive = lpfCutPts.count > 0 && minLPF < 15000.0;
    BOOL hpfActive = hpfCutPts.count > 0 && maxHPF > 45.0;

    if (lpfActive || hpfActive) {
        double lpfDepth = lpfActive ? log2(20000.0 / MAX(20.0, minLPF)) : 0.0;
        double hpfDepth = hpfActive ? log2(MAX(20.0, maxHPF) / 20.0) : 0.0;
        BOOL primaryIsLPF = lpfActive && (!hpfActive || lpfDepth >= hpfDepth);
        NSArray<NSDictionary *> *primaryCut = primaryIsLPF ? lpfCutPts : hpfCutPts;
        NSArray<NSDictionary *> *primaryRes = primaryIsLPF ? lpfResPts : hpfResPts;

        outFX->filterCutoff = SGSampleMappedCurve(windowStart, windowSpan, @[primaryCut], ^double(double t) {
            double hz = SGEvaluatePoints(primaryCut, t, primaryIsLPF ? 20000.0 : 20.0);
            return primaryIsLPF ? SGLPFToSpotifyCutoff(hz) : SGHPFToSpotifyCutoff(hz);
        });
        if (outFX->filterCutoff.count) {
            [labels addObject:[prefix stringByAppendingString:primaryIsLPF ? @"LPF" : @"HPF"]];
            if (primaryRes.count) {
                double maxRes = 0.0;
                for (int i = 0; i <= 16; i++) {
                    double r = SGEvaluatePoints(primaryRes, windowStart + windowSpan * ((double)i / 16.0), 0.0);
                    if (r > maxRes) maxRes = r;
                }
                if (maxRes > 0.02) {
                    outFX->filterResonance = SGSampleMappedCurve(windowStart, windowSpan, @[primaryRes], ^double(double t) {
                        return SGClamp(SGEvaluatePoints(primaryRes, t, 0.0) * 0.35, 0.0, 0.35);
                    });
                }
            }
        }
        // When both LPF and HPF are active simultaneously, preserve the secondary spectral cut on 3-band EQ.
        if (lpfActive && hpfActive) {
            if (primaryIsLPF) {
                outFX->eqLow = SGSampleMappedCurve(windowStart, windowSpan, @[hpfCutPts], ^double(double t) {
                    return SGHPFToSpotifyEqLow(SGEvaluatePoints(hpfCutPts, t, 20.0));
                });
                if (outFX->eqLow.count) [labels addObject:[prefix stringByAppendingString:@"EqLow"]];
            } else {
                outFX->eqHigh = SGSampleMappedCurve(windowStart, windowSpan, @[lpfCutPts], ^double(double t) {
                    return SGLPFToSpotifyEqHigh(SGEvaluatePoints(lpfCutPts, t, 20000.0));
                });
                if (outFX->eqHigh.count) [labels addObject:[prefix stringByAppendingString:@"EqHigh"]];
            }
        }
    }

    // 2. Direct Apple 3-band EQ automations (override/supplement if explicitly present).
    NSArray<NSDictionary *> *eqLowPts  = SGPoints(schedule, @"eq_low_gain");
    NSArray<NSDictionary *> *eqMidPts  = SGPoints(schedule, @"eq_mid_gain");
    NSArray<NSDictionary *> *eqHighPts = SGPoints(schedule, @"eq_high_gain");
    if (eqLowPts.count) {
        outFX->eqLow = SGCurveSegments(eqLowPts, windowStart, windowSpan, 1.0, 1.0);
        if (outFX->eqLow.count && ![labels containsObject:[prefix stringByAppendingString:@"EqLow"]]) {
            [labels addObject:[prefix stringByAppendingString:@"EqLow"]];
        }
    }
    if (eqMidPts.count) {
        outFX->eqMid = SGCurveSegments(eqMidPts, windowStart, windowSpan, 1.0, 1.0);
        if (outFX->eqMid.count) [labels addObject:[prefix stringByAppendingString:@"EqMid"]];
    }
    if (eqHighPts.count) {
        outFX->eqHigh = SGCurveSegments(eqHighPts, windowStart, windowSpan, 1.0, 1.0);
        if (outFX->eqHigh.count && ![labels containsObject:[prefix stringByAppendingString:@"EqHigh"]]) {
            [labels addObject:[prefix stringByAppendingString:@"EqHigh"]];
        }
    }

    // 3. Reverb (remixfx_reverb_{on,send,dry,wet,time,damping,brightness} or fx_reverb_dry_wet).
    NSArray<NSDictionary *> *revOn   = SGPoints(schedule, @"remixfx_reverb_on");
    NSArray<NSDictionary *> *revSend = SGPoints(schedule, @"remixfx_reverb_send");
    NSArray<NSDictionary *> *revDry  = SGPoints(schedule, @"remixfx_reverb_dry");
    NSArray<NSDictionary *> *revWet  = SGPoints(schedule, @"remixfx_reverb_wet");
    NSArray<NSDictionary *> *revTime = SGPoints(schedule, @"remixfx_reverb_time");
    NSArray<NSDictionary *> *revDamp = SGPoints(schedule, @"remixfx_reverb_damping");
    NSArray<NSDictionary *> *revBrit = SGPoints(schedule, @"remixfx_reverb_brightness");
    NSArray<NSDictionary *> *fxRevDW = SGPoints(schedule, @"fx_reverb_dry_wet");

    if (revSend.count || revWet.count || fxRevDW.count) {
        double (^evalRevSend)(double) = ^double(double t) {
            BOOL on = revOn.count ? (SGEvaluatePoints(revOn, t, 0.0) >= 0.5) : YES;
            if (!on) return 0.0;
            double s = revSend.count ? SGEvaluatePoints(revSend, t, 0.0)
                : (fxRevDW.count ? SGEvaluatePoints(fxRevDW, t, 0.0) : 1.0);
            return SGClamp(s, 0.0, 0.85);
        };
        double (^evalRevDW)(double) = ^double(double t) {
            if (revWet.count) {
                double wet = MAX(0.0, SGEvaluatePoints(revWet, t, 0.0));
                double dry = revDry.count ? MAX(0.0, SGEvaluatePoints(revDry, t, 1.0)) : 1.0;
                double sum = dry + wet;
                double dw = sum > 1e-4 ? (wet / sum) : 0.0;
                return SGClamp(dw, 0.0, 0.65);
            }
            if (fxRevDW.count) return SGClamp(SGEvaluatePoints(fxRevDW, t, 0.0), 0.0, 0.65);
            return 0.45;
        };
        double maxSend = 0.0, maxDW = 0.0;
        for (int i = 0; i <= 16; i++) {
            double t = windowStart + windowSpan * ((double)i / 16.0);
            double s = evalRevSend(t), dw = evalRevDW(t);
            if (s > maxSend) maxSend = s;
            if (dw > maxDW) maxDW = dw;
        }
        if (maxSend > 0.02 && maxDW > 0.02) {
            NSMutableArray *revSources = [NSMutableArray array];
            if (revOn.count) [revSources addObject:revOn];
            if (revSend.count) [revSources addObject:revSend];
            if (revDry.count) [revSources addObject:revDry];
            if (revWet.count) [revSources addObject:revWet];
            if (fxRevDW.count) [revSources addObject:fxRevDW];
            outFX->reverbSend = SGSampleMappedCurve(windowStart, windowSpan, revSources, evalRevSend);
            outFX->reverbDryWet = SGSampleMappedCurve(windowStart, windowSpan, revSources, evalRevDW);
            outFX->reverbRoomSize = SGConstantCurve(0.55);
            if (revTime.count) {
                outFX->reverbDecayTime = SGSampleMappedCurve(windowStart, windowSpan, @[revTime], ^double(double t) {
                    double sec = SGEvaluatePoints(revTime, t, 3.0);
                    return SGClamp((sec - 0.3) / 7.7, 0.15, 0.80);
                });
            } else {
                outFX->reverbDecayTime = SGConstantCurve(0.45);
            }
            outFX->reverbDamping = revDamp.count
                ? SGSampleMappedCurve(windowStart, windowSpan, @[revDamp], ^double(double t) {
                    return SGClamp(SGEvaluatePoints(revDamp, t, 0.5), 0.1, 0.9);
                }) : SGConstantCurve(0.50);
            outFX->reverbBrightness = revBrit.count
                ? SGSampleMappedCurve(windowStart, windowSpan, @[revBrit], ^double(double t) {
                    return SGClamp(SGEvaluatePoints(revBrit, t, 0.55), 0.1, 0.9);
                }) : SGConstantCurve(0.55);
            [labels addObject:[prefix stringByAppendingString:@"Reverb"]];
        }
    }

    // 4. Echo / Delay (remixfx_delay_{on,level,rate,feedback} or fx_delay_{dry_wet,delay_time,feedback}).
    NSArray<NSDictionary *> *delOn   = SGPoints(schedule, @"remixfx_delay_on");
    NSArray<NSDictionary *> *delLvl  = SGPoints(schedule, @"remixfx_delay_level");
    NSArray<NSDictionary *> *delRate = SGPoints(schedule, @"remixfx_delay_rate");
    NSArray<NSDictionary *> *delFb   = SGPoints(schedule, @"remixfx_delay_feedback");
    NSArray<NSDictionary *> *fxDelDW = SGPoints(schedule, @"fx_delay_dry_wet");
    NSArray<NSDictionary *> *fxDelTm = SGPoints(schedule, @"fx_delay_delay_time");
    NSArray<NSDictionary *> *fxDelFb = SGPoints(schedule, @"fx_delay_feedback");

    if (delLvl.count || fxDelDW.count) {
        double (^evalEchoSend)(double) = ^double(double t) {
            BOOL on = delOn.count ? (SGEvaluatePoints(delOn, t, 0.0) >= 0.5) : YES;
            if (!on) return 0.0;
            double v = delLvl.count ? SGEvaluatePoints(delLvl, t, 0.0) : SGEvaluatePoints(fxDelDW, t, 0.0);
            return SGClamp(v, 0.0, 0.75);
        };
        double (^evalEchoDW)(double) = ^double(double t) {
            BOOL on = delOn.count ? (SGEvaluatePoints(delOn, t, 0.0) >= 0.5) : YES;
            if (!on) return 0.0;
            double v = fxDelDW.count ? SGEvaluatePoints(fxDelDW, t, 0.0) : (SGEvaluatePoints(delLvl, t, 0.0) * 0.65);
            return SGClamp(v, 0.0, 0.55);
        };
        double maxEcho = 0.0;
        for (int i = 0; i <= 16; i++) {
            double t = windowStart + windowSpan * ((double)i / 16.0);
            double s = evalEchoSend(t);
            if (s > maxEcho) maxEcho = s;
        }
        if (maxEcho > 0.02) {
            NSMutableArray *delSources = [NSMutableArray array];
            if (delOn.count) [delSources addObject:delOn];
            if (delLvl.count) [delSources addObject:delLvl];
            if (fxDelDW.count) [delSources addObject:fxDelDW];
            outFX->echoSend = SGSampleMappedCurve(windowStart, windowSpan, delSources, evalEchoSend);
            outFX->echoDryWet = SGSampleMappedCurve(windowStart, windowSpan, delSources, evalEchoDW);
            NSArray<NSDictionary *> *timeSrc = fxDelTm.count ? fxDelTm : delRate;
            outFX->echoDelayTime = timeSrc.count
                ? SGSampleMappedCurve(windowStart, windowSpan, @[timeSrc], ^double(double t) {
                    return SGClamp(SGEvaluatePoints(timeSrc, t, 0.45), 0.15, 0.85);
                }) : SGConstantCurve(0.45);
            NSArray<NSDictionary *> *fbSrc = fxDelFb.count ? fxDelFb : delFb;
            outFX->echoFeedback = fbSrc.count
                ? SGSampleMappedCurve(windowStart, windowSpan, @[fbSrc], ^double(double t) {
                    return SGClamp(SGEvaluatePoints(fbSrc, t, 0.35), 0.0, 0.65);
                }) : SGConstantCurve(0.35);
            [labels addObject:[prefix stringByAppendingString:@"Echo"]];
        }
    }

    // Also attach JSON curve strings into metadata dictionary for diagnostics/consumers.
    void (^attachJSON)(NSArray<SGAppleAutoMixCurveSegment *> *, NSString *) = ^(NSArray<SGAppleAutoMixCurveSegment *> *segs, NSString *suffix) {
        if (!segs.count) return;
        NSString *json = SGCurveSegmentsJSON(segs);
        if (json.length) meta[[NSString stringWithFormat:@"audio.fade_%@_%@_curves", metaSide, suffix]] = json;
    };
    attachJSON(outFX->eqLow, @"eq_low_gain");
    attachJSON(outFX->eqMid, @"eq_mid_gain");
    attachJSON(outFX->eqHigh, @"eq_high_gain");
    attachJSON(outFX->filterCutoff, @"filter_cutoff");
    attachJSON(outFX->filterResonance, @"filter_resonance");
    attachJSON(outFX->echoSend, @"echo_send_level");
    attachJSON(outFX->echoDryWet, @"echo_dry_wet");
    attachJSON(outFX->echoDelayTime, @"echo_delay_time");
    attachJSON(outFX->echoFeedback, @"echo_feedback");
    attachJSON(outFX->reverbSend, @"reverb_send_level");
    attachJSON(outFX->reverbDryWet, @"reverb_dry_wet");
    attachJSON(outFX->reverbRoomSize, @"reverb_room_size");
    attachJSON(outFX->reverbDecayTime, @"reverb_decay_time");
    attachJSON(outFX->reverbDamping, @"reverb_damping");
    attachJSON(outFX->reverbBrightness, @"reverb_brightness");
}

static NSUInteger SGCountSideFXSlots(const SGSideEffectCurves *fx) {
    NSUInteger n = 0;
    if (fx->eqLow.count) n++;
    if (fx->eqMid.count) n++;
    if (fx->eqHigh.count) n++;
    if (fx->filterCutoff.count) n++;
    if (fx->filterResonance.count) n++;
    if (fx->echoSend.count) n++;
    if (fx->echoDryWet.count) n++;
    if (fx->echoDelayTime.count) n++;
    if (fx->echoFeedback.count) n++;
    if (fx->reverbSend.count) n++;
    if (fx->reverbDryWet.count) n++;
    if (fx->reverbRoomSize.count) n++;
    if (fx->reverbDecayTime.count) n++;
    if (fx->reverbDamping.count) n++;
    if (fx->reverbBrightness.count) n++;
    return n;
}

static NSString *SGMilliseconds(int64_t ms) {
    return [NSString stringWithFormat:@"%lld", (long long)ms];
}

static NSString *SGBPMString(double bpm) {
    if (!isfinite(bpm) || bpm <= 0) return nil;
    return [NSString stringWithFormat:@"%g", bpm];
}

SGAppleAutoMixPlanData *SGAppleAutoMixPlanFromTransition(NSDictionary *transition, double fromBPM, double toBPM,
                                                         double fromDurationMs, double toDurationMs) {
    if (![transition isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *schedule = transition[@"schedule"];
    NSDictionary *continuous = [schedule isKindOfClass:NSDictionary.class] ? schedule[@"continuous"] : nil;
    NSDictionary *body = [continuous isKindOfClass:NSDictionary.class] ? continuous[@"_0"] : nil;
    if (![body isKindOfClass:NSDictionary.class]) {
        body = [continuous isKindOfClass:NSDictionary.class] && continuous[@"outgoingSongSchedule"] ? continuous : nil;
    }
    NSDictionary *outSchedule = body[@"outgoingSongSchedule"];
    NSDictionary *inSchedule = body[@"incomingSongSchedule"];
    NSDictionary *summary = transition[@"summary"];
    if (![outSchedule isKindOfClass:NSDictionary.class] || ![inSchedule isKindOfClass:NSDictionary.class]
        || ![summary isKindOfClass:NSDictionary.class]) return nil;

    SGTimeMap outMap, inMap;
    if (!SGBuildTimeMap(&outMap, outSchedule, summary[@"outgoingSongTimeRange"])
        || !SGBuildTimeMap(&inMap, inSchedule, summary[@"incomingSongTimeRange"])) return nil;

    NSArray *outPB = outSchedule[@"playbackTransitionTimeRange"];
    NSArray *inPB = inSchedule[@"playbackTransitionTimeRange"];
    double tStart = MAX(SGDouble(outPB.firstObject, 0), SGDouble(inPB.firstObject, 0));
    double tEnd = MIN(SGDouble(outPB.lastObject, 0), SGDouble(inPB.lastObject, 0));

    NSArray<NSDictionary *> *outGain = SGPoints(outSchedule, @"out_gain");
    NSArray<NSDictionary *> *inGain = SGPoints(inSchedule, @"out_gain");
    if (inGain.count && [inGain.firstObject[@"value"] doubleValue] <= 0) {
        double songTime = [inGain.firstObject[@"time"] doubleValue];
        double mapped = SGMap(songTime, inMap.x, inMap.y, 1.0 / SGValidRate(inMap.rateStart), 1.0 / SGValidRate(inMap.rateEnd));
        tStart = MAX(tStart, mapped);
    }
    if (outGain.count && [outGain.lastObject[@"value"] doubleValue] <= 0) {
        double songTime = [outGain.lastObject[@"time"] doubleValue];
        double mapped = SGMap(songTime, outMap.x, outMap.y, 1.0 / SGValidRate(outMap.rateStart), 1.0 / SGValidRate(outMap.rateEnd));
        tEnd = MIN(tEnd, mapped);
    }
    if (tEnd - tStart < 0.05) return nil;

    double outStart = SGMap(tStart, outMap.y, outMap.x, SGValidRate(outMap.rateStart), SGValidRate(outMap.rateEnd));
    double outEnd = SGMap(tEnd, outMap.y, outMap.x, SGValidRate(outMap.rateStart), SGValidRate(outMap.rateEnd));
    double inStart = SGMap(tStart, inMap.y, inMap.x, SGValidRate(inMap.rateStart), SGValidRate(inMap.rateEnd));
    double inEnd = SGMap(tEnd, inMap.y, inMap.x, SGValidRate(inMap.rateStart), SGValidRate(inMap.rateEnd));
    if (outStart < 0) outStart = 0;
    if (inStart < 0) inStart = 0;

    // Validate/clamp against Spotify's actual track durations in case Apple Music's master has slightly
    // different trailing silence (prevents running past EOF mid-blend or mixing a mismatched edit).
    if (isfinite(fromDurationMs) && fromDurationMs > 5000.0) {
        double maxOutEnd = (fromDurationMs - 150.0) / 1000.0;
        if (outStart >= maxOutEnd - 0.5) return nil;
        if (outEnd > maxOutEnd) {
            double excess = outEnd - maxOutEnd;
            if (excess > 5.0) return nil;
            double ratio = (outEnd - outStart > 0.05) ? ((inEnd - inStart) / (outEnd - outStart)) : 1.0;
            outEnd = maxOutEnd;
            inEnd = MAX(inStart + 0.05, inEnd - excess * ratio);
            tEnd = SGMap(outEnd, outMap.x, outMap.y, 1.0 / SGValidRate(outMap.rateStart), 1.0 / SGValidRate(outMap.rateEnd));
        }
    }
    if (isfinite(toDurationMs) && toDurationMs > 5000.0) {
        double maxInEnd = (toDurationMs - 1000.0) / 1000.0;
        if (inStart >= maxInEnd) return nil;
        if (inEnd > maxInEnd) inEnd = maxInEnd;
    }

    double outSpan = outEnd - outStart;
    double inSpan = inEnd - inStart;
    if (!(outSpan > 0.05) || !(inSpan > 0.05)) return nil;

    // Track A plays at 1.0x in Spotify's core while Track B is time-stretched by rateB/rateA,
    // so wall-clock overlap equals outSpan (in ms) and Track B covers inSpan (in song-B ms).
    int64_t outStartMs = (int64_t)llround(outStart * 1000.0);
    int64_t outDurationMs = (int64_t)llround(outSpan * 1000.0);
    int64_t overlapMs = outDurationMs;
    int64_t inStartMs = (int64_t)llround(inStart * 1000.0);
    int64_t inDurationMs = (int64_t)llround(inSpan * 1000.0);
    if (outDurationMs < 50 || inDurationMs < 50) return nil;

    NSArray<SGAppleAutoMixCurveSegment *> *outCurves = SGCurveSegments(outGain, outStart, outSpan, 1.0, 0.0);
    NSArray<SGAppleAutoMixCurveSegment *> *inCurves = SGCurveSegments(inGain, inStart, inSpan, 0.0, 1.0);
    NSString *outCurveJSON = SGCurveSegmentsJSON(outCurves);
    NSString *inCurveJSON = SGCurveSegmentsJSON(inCurves);
    if (!outCurveJSON || !inCurveJSON) return nil;

    NSArray<NSDictionary *> *outRate = SGPoints(outSchedule, @"ts_rate");
    NSArray<NSDictionary *> *inRate = SGPoints(inSchedule, @"ts_rate");
    double effectiveRatio = 1.0;
    NSArray<SGAppleAutoMixSpeedPoint *> *speedPoints = SGBuildSpeedPoints(
        outRate, inRate, &outMap, &inMap, tStart, tEnd, inStart, inSpan, &effectiveRatio);

    NSString *outStartStr = SGMilliseconds(outStartMs);
    NSString *overlapStr = SGMilliseconds(overlapMs);
    NSString *outCueStr = SGMilliseconds(outStartMs + overlapMs);
    NSString *inStartStr = SGMilliseconds(inStartMs);
    NSString *inDurStr = SGMilliseconds(inDurationMs);

    NSMutableDictionary<NSString *, NSString *> *outgoing = [@{
        @"audio.fade_out_start_time": outStartStr,
        @"audio.fade_out_duration": overlapStr,
        @"audio.fade_out_curves": outCurveJSON,
        @"audio.only_allow_fade_on_advance": @"true",
        @"automix.fade_out_cuepoint.position": outCueStr,
        @"automix.fade_out_cuepoint.origin": @"ml",
        @"automix.fade_in_cuepoint.position": inStartStr,
        @"automix.fade_in_cuepoint.origin": @"ml",
    } mutableCopy];
    NSMutableDictionary<NSString *, NSString *> *incoming = [@{
        @"audio.automix_mode": @"auto",
        @"audio.fade_overlap": overlapStr,
        @"audio.fade_in_start_time": inStartStr,
        @"audio.fade_in_duration": inDurStr,
        @"audio.fade_in_curves": inCurveJSON,
        @"audio.only_allow_fade_on_advance": @"true",
        @"automix.fade_in_cuepoint.position": inStartStr,
        @"automix.fade_in_cuepoint.origin": @"ml",
    } mutableCopy];
    NSString *speedJSON = SGSpeedPointsJSON(speedPoints);
    if (speedJSON.length) incoming[@"audio.speed_automation"] = speedJSON;

    NSString *fromTempo = SGBPMString(fromBPM), *toTempo = SGBPMString(toBPM);
    if (fromTempo) outgoing[@"automix.fade_out_cuepoint.tempo"] = fromTempo;
    if (toTempo) {
        outgoing[@"automix.fade_in_cuepoint.tempo"] = toTempo;
        incoming[@"automix.fade_in_cuepoint.tempo"] = toTempo;
    }

    SGSideEffectCurves outFX = {0}, inFX = {0};
    NSMutableArray<NSString *> *effectLabels = [NSMutableArray array];
    SGExtractSideEffects(outSchedule, outStart, outSpan, @"out", &outFX, effectLabels, outgoing, @"out");
    SGExtractSideEffects(inSchedule, inStart, inSpan, @"in", &inFX, effectLabels, incoming, @"in");

    SGAppleAutoMixPlanData *plan = [SGAppleAutoMixPlanData new];
    plan.outStartMs = outStartMs;
    plan.outDurationMs = outDurationMs;
    plan.inStartMs = inStartMs;
    plan.inDurationMs = inDurationMs;
    plan.overlapMs = overlapMs;
    plan.fromBPM = fromBPM;
    plan.toBPM = toBPM;
    plan.speedRatio = effectiveRatio;
    plan.outGainCurves = outCurves;
    plan.inGainCurves = inCurves;
    plan.outEqLowCurves = outFX.eqLow;
    plan.outEqMidCurves = outFX.eqMid;
    plan.outEqHighCurves = outFX.eqHigh;
    plan.outFilterCutoffCurves = outFX.filterCutoff;
    plan.outFilterResonanceCurves = outFX.filterResonance;
    plan.outEchoSendCurves = outFX.echoSend;
    plan.outEchoDryWetCurves = outFX.echoDryWet;
    plan.outEchoDelayTimeCurves = outFX.echoDelayTime;
    plan.outEchoFeedbackCurves = outFX.echoFeedback;
    plan.outReverbSendCurves = outFX.reverbSend;
    plan.outReverbDryWetCurves = outFX.reverbDryWet;
    plan.outReverbRoomSizeCurves = outFX.reverbRoomSize;
    plan.outReverbDecayTimeCurves = outFX.reverbDecayTime;
    plan.outReverbDampingCurves = outFX.reverbDamping;
    plan.outReverbBrightnessCurves = outFX.reverbBrightness;
    plan.inEqLowCurves = inFX.eqLow;
    plan.inEqMidCurves = inFX.eqMid;
    plan.inEqHighCurves = inFX.eqHigh;
    plan.inFilterCutoffCurves = inFX.filterCutoff;
    plan.inFilterResonanceCurves = inFX.filterResonance;
    plan.inEchoSendCurves = inFX.echoSend;
    plan.inEchoDryWetCurves = inFX.echoDryWet;
    plan.inEchoDelayTimeCurves = inFX.echoDelayTime;
    plan.inEchoFeedbackCurves = inFX.echoFeedback;
    plan.inReverbSendCurves = inFX.reverbSend;
    plan.inReverbDryWetCurves = inFX.reverbDryWet;
    plan.inReverbRoomSizeCurves = inFX.reverbRoomSize;
    plan.inReverbDecayTimeCurves = inFX.reverbDecayTime;
    plan.inReverbDampingCurves = inFX.reverbDamping;
    plan.inReverbBrightnessCurves = inFX.reverbBrightness;
    plan.effectCurveSlotCount = SGCountSideFXSlots(&outFX) + SGCountSideFXSlots(&inFX);
    plan.activeEffectLabels = effectLabels;
    plan.speedPoints = speedPoints;
    plan.outgoingMetadata = outgoing;
    plan.incomingMetadata = incoming;
    plan.automationParameterIDs = SGCollectParameterIDs(outSchedule, inSchedule);
    return plan;
}

NSDictionary *SGAppleAutoMixMetadataForTransition(NSDictionary *transition, double fromBPM, double toBPM) {
    SGAppleAutoMixPlanData *plan = SGAppleAutoMixPlanFromTransition(transition, fromBPM, toBPM, 0, 0);
    if (!plan) return nil;
    return @{ @"outgoing": plan.outgoingMetadata, @"incoming": plan.incomingMetadata };
}

NSString *SGAppleAutoMixSpeedAutomationJSON(NSDictionary *incoming, double speedA, double speedB) {
    if (![incoming isKindOfClass:NSDictionary.class]) return nil;
    if (!(speedA > 0.01 && speedA < 4.0)) speedA = 1.0;
    if (!(speedB > 0.01 && speedB < 4.0)) speedB = 1.0;
    double ratio = SGClamp(speedB / speedA, 0.94, 1.06);
    if (!isfinite(ratio) || ratio <= 0 || fabs(ratio - 1.0) <= 0.0001) return nil;
    double start = SGDouble(incoming[@"audio.fade_in_start_time"], NAN);
    double duration = SGDouble(incoming[@"audio.fade_in_duration"], NAN);
    if (!isfinite(start) || !isfinite(duration) || start < 0 || duration < 0) return nil;
    long long base = (long long)llround(start + duration);
    NSArray *points = @[
        @{ @"from_position": @0, @"speed": @(ratio) },
        @{ @"from_position": @(base + 500), @"speed": @(ratio + (1.0 - ratio) / 3.0) },
        @{ @"from_position": @(base + 1500), @"speed": @(ratio + 2.0 * (1.0 - ratio) / 3.0) },
        @{ @"from_position": @(base + 2500), @"speed": @1.0 },
    ];
    NSData *data = [NSJSONSerialization dataWithJSONObject:points options:0 error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
}

static NSInteger SGPitchClassFromTonic(id rawTonic) {
    if (![rawTonic isKindOfClass:NSString.class]) return -1;
    NSString *s = [[(NSString *)rawTonic stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
    s = [s stringByReplacingOccurrencesOfString:@"♯" withString:@"#"];
    s = [s stringByReplacingOccurrencesOfString:@"♭" withString:@"B"];
    if (!s.length) return -1;
    static NSDictionary<NSString *, NSNumber *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"C": @0, @"B#": @0,
            @"C#": @1, @"DB": @1,
            @"D": @2,
            @"D#": @3, @"EB": @3,
            @"E": @4, @"FB": @4,
            @"F": @5, @"E#": @5,
            @"F#": @6, @"GB": @6,
            @"G": @7,
            @"G#": @8, @"AB": @8,
            @"A": @9,
            @"A#": @10, @"BB": @10,
            @"B": @11, @"CB": @11,
        };
    });
    NSNumber *n = map[s];
    return n ? n.integerValue : -1;
}

static NSInteger SGModeFromString(id rawMode) {
    if (![rawMode isKindOfClass:NSString.class]) return -1;
    NSString *s = [(NSString *)rawMode lowercaseString];
    if ([s isEqualToString:@"major"] || [s isEqualToString:@"maj"]) return 1;
    if ([s isEqualToString:@"minor"] || [s isEqualToString:@"min"]) return 0;
    return -1;
}

static double SGAttributeMainScalar(id value) {
    if ([value isKindOfClass:NSDictionary.class]) {
        NSDictionary *d = value;
        for (NSString *k in @[@"main", @"ending", @"beginning"]) {
            double v = SGDouble(d[k], NAN);
            if (isfinite(v)) return v;
        }
        return NAN;
    }
    return SGDouble(value, NAN);
}

NSDictionary<NSString *, NSNumber *> *SGAppleAutoMixFeaturesFromAnalysis(NSString *analysisJSON) {
    if (![analysisJSON isKindOfClass:NSString.class] || !analysisJSON.length) return nil;
    NSData *data = [analysisJSON dataUsingEncoding:NSUTF8StringEncoding];
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *payload = root[@"musicKit"][@"_0"];
    if (![payload isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *attributes = [payload[@"audioAnalysis"] isKindOfClass:NSDictionary.class]
        ? payload[@"audioAnalysis"][@"attributes"] : nil;
    double bpmMain = 0, bpmOut = 0, bpmIn = 0;
    if ([attributes isKindOfClass:NSDictionary.class] && [attributes[@"bpm"] isKindOfClass:NSDictionary.class]) {
        NSDictionary *bpm = attributes[@"bpm"];
        bpmMain = SGDouble(bpm[@"main"], 0);
        bpmOut = SGDouble(bpm[@"ending"], 0);
        bpmIn = SGDouble(bpm[@"beginning"], 0);
    }
    if (!(bpmMain >= 30.0 && bpmMain <= 300.0)) bpmMain = 0;
    if (!(bpmOut >= 30.0 && bpmOut <= 300.0)) bpmOut = bpmMain > 0 ? bpmMain : bpmIn;
    if (!(bpmIn >= 30.0 && bpmIn <= 300.0)) bpmIn = bpmMain > 0 ? bpmMain : bpmOut;
    if (!(bpmOut > 0)) {
        NSDictionary *flexAttrs = [payload[@"flexAnalysis"] isKindOfClass:NSDictionary.class]
            ? payload[@"flexAnalysis"][@"attributes"] : nil;
        NSDictionary *visualTempo = [flexAttrs isKindOfClass:NSDictionary.class] ? flexAttrs[@"visualTempo"] : nil;
        NSArray *values = [visualTempo isKindOfClass:NSDictionary.class] ? visualTempo[@"value"] : nil;
        if ([values isKindOfClass:NSArray.class] && values.count) {
            double barRate = SGDouble(values.firstObject, 0);
            if (isfinite(barRate) && barRate >= 15.0 && barRate <= 60.0) {
                bpmMain = bpmOut = bpmIn = round(barRate * 40.0) / 10.0;
            }
        }
    }
    if (!(bpmOut >= 30.0 && bpmOut <= 300.0)) return nil;
    if (!(bpmIn >= 30.0 && bpmIn <= 300.0)) bpmIn = bpmOut;

    NSMutableDictionary<NSString *, NSNumber *> *out = [NSMutableDictionary dictionary];
    out[@"bpm"] = @(bpmMain > 0 ? bpmMain : bpmOut);
    out[@"fadeOutBPM"] = @(bpmOut);
    out[@"fadeInBPM"] = @(bpmIn);

    if ([attributes isKindOfClass:NSDictionary.class]) {
        NSDictionary *keyObj = [attributes[@"key"] isKindOfClass:NSDictionary.class] ? attributes[@"key"] : nil;
        if (keyObj) {
            for (NSString *slot in @[@"main", @"ending", @"beginning"]) {
                NSDictionary *k = [keyObj[slot] isKindOfClass:NSDictionary.class] ? keyObj[slot] : nil;
                if (!k) continue;
                NSInteger pc = SGPitchClassFromTonic(k[@"tonic"]);
                NSInteger mode = SGModeFromString(k[@"mode"]);
                if (pc >= 0 && (mode == 0 || mode == 1)) {
                    out[@"key"] = @(pc);
                    out[@"mode"] = @(mode);
                    break;
                }
            }
        }
        double energy = SGAttributeMainScalar(attributes[@"energy"]);
        if (isfinite(energy) && energy >= 0.0 && energy <= 1.0) out[@"energy"] = @(energy);
        double dance = SGAttributeMainScalar(attributes[@"danceability"]);
        if (isfinite(dance) && dance >= 0.0 && dance <= 1.0) out[@"danceability"] = @(dance);
    }
    return out;
}

double SGAppleAutoMixBPMFromAnalysis(NSString *analysisJSON) {
    NSDictionary<NSString *, NSNumber *> *feat = SGAppleAutoMixFeaturesFromAnalysis(analysisJSON);
    return feat ? [feat[@"bpm"] doubleValue] : 0;
}
