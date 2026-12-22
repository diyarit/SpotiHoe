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
};

static SGPointCurveKind SGParseCurveKind(id rawCurve, double *outPower) {
    if (outPower) *outPower = 2.0;
    if (![rawCurve isKindOfClass:NSDictionary.class]) return SGPointCurveLinear;
    NSDictionary *c = rawCurve;
    if (c[@"linear"]) return SGPointCurveLinear;
    if (c[@"hold"] || c[@"step"]) return SGPointCurveHold;
    if (c[@"sCurve"] || c[@"s_curve"] || c[@"smoothstep"]) return SGPointCurveSCurve;
    if (c[@"equalPower"] || c[@"equal_power"] || c[@"sine"] || c[@"cosine"]) return SGPointCurveEqualPower;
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
        double ratio = SGClamp(rB / rA, 0.75, 1.33);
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
    double ratio = speedB / speedA;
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

double SGAppleAutoMixBPMFromAnalysis(NSString *analysisJSON) {
    if (![analysisJSON isKindOfClass:NSString.class] || !analysisJSON.length) return 0;
    NSData *data = [analysisJSON dataUsingEncoding:NSUTF8StringEncoding];
    id root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class]) return 0;
    NSDictionary *payload = root[@"musicKit"][@"_0"];
    NSDictionary *attributes = payload[@"audioAnalysis"][@"attributes"];
    id bpm = attributes[@"bpm"];
    if ([bpm isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[@"main", @"beginning", @"ending"]) {
            double value = SGDouble(bpm[key], 0);
            if (isfinite(value) && value > 0) return value;
        }
    }
    // Newer Apple Music catalog entries sometimes omit audioAnalysis.bpm while still providing
    // flexAnalysis.visualTempo (bars per minute, i.e. BPM / 4).
    NSDictionary *flexAttrs = payload[@"flexAnalysis"][@"attributes"];
    NSDictionary *visualTempo = [flexAttrs isKindOfClass:NSDictionary.class] ? flexAttrs[@"visualTempo"] : nil;
    NSArray *values = [visualTempo isKindOfClass:NSDictionary.class] ? visualTempo[@"value"] : nil;
    if ([values isKindOfClass:NSArray.class] && values.count) {
        double barRate = SGDouble(values.firstObject, 0);
        if (isfinite(barRate) && barRate >= 15.0 && barRate <= 60.0) {
            return round(barRate * 40.0) / 10.0;
        }
    }
    return 0;
}
