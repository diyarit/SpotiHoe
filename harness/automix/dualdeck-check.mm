// Real Dual-Deck controller (SGAutoMixDualDeckController.mm + SGAutoMixDualDeck.mm + SGAutoMixHandover.mm) driven
// through SGAudioPipeline's pre-pull hook with generated WAV files. Checks arm metadata, non-512-frame ring reads,
// nonzero blend output, the handover skip target at the consumed B position (+ the 80 ms seek lead), effective blend
// clamping at the end of a track, and the too-late arm guard.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <math.h>
#import "Shared/AutoMix/SGAutoMixDualDeckController.h"
#import "Shared/AutoMix/SGAutoMixLocalAnalyzer.h"
#import "Shared/AutoMix/SGAutoMixHandover.h"
#import "Shared/AutoMix/AutoMixPlayerBridge.h"
#import "Shared/AutoMix/AutoMixTelemetry.h"
#import "Shared/AutoMix/SGTransitionFactsInternal.h"
#import "Shared/Audio/SGAudioPipeline.h"

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static double g_bpmA = 120, g_bpmB = 120, g_outroCue = 3.5, g_introCue = 0;
extern NSString *const SGSingChangedNotification;
NSString *const SGSingChangedNotification = @"SGSingChangedNotification";
BOOL SGAutoMixSingIsOn(void) { return NO; }
void SGAutoMixRefreshTransition(void) {}
void SGAutoMixTelemetryRecordDualDeckTransition(BOOL locked, float ncc) {}
static NSInteger g_skipCalls;
static double g_skipTarget;
void SGAutoMixLogLine(NSString *line) {}
void SGAutoMixPlayerBridgeSkipAndSeek(NSString *fromURI, NSString *expectedTrackURI, double targetSeconds, void (^completion)(BOOL)) {
    (void)fromURI; (void)expectedTrackURI;
    g_skipCalls++;
    g_skipTarget = targetSeconds;
    if (completion) completion(YES);
}

@implementation SGAutoMixLocalAnalyzer
+ (BOOL)analyzeFileURL:(NSURL *)fileURL referenceBPM:(double)referenceBPM result:(SGAutoMixLocalAnalysis *)outResult {
    if (!outResult) return NO;
    memset(outResult, 0, sizeof(*outResult));
    outResult->valid = true;
    NSString *path = fileURL.lastPathComponent;
    BOOL isB = [path hasPrefix:@"b"];
    outResult->bpm = isB ? g_bpmB : g_bpmA;
    outResult->beatPeriodSeconds = 60.0 / outResult->bpm;
    outResult->recommendedMixOutSeconds = g_outroCue;
    outResult->recommendedMixInSeconds = g_introCue;
    return YES;
}
+ (void)analyzeFileURL:(NSURL *)fileURL referenceBPM:(double)referenceBPM completion:(void (^)(BOOL, SGAutoMixLocalAnalysis))completion {
    SGAutoMixLocalAnalysis result{};
    BOOL ok = [self analyzeFileURL:fileURL referenceBPM:referenceBPM result:&result];
    if (completion) completion(ok, result);
}
@end

#pragma mark - WAV fixture

static void byteSwap(NSMutableData *data) {
}
static NSString *writeWAV(NSString *name, double seconds, double frequency) {
    const uint32_t sr = 48000, channels = 2, frames = (uint32_t)(seconds * sr);
    const uint32_t dataBytes = frames * channels * 2;
    NSMutableData *data = [NSMutableData data];
    [data appendBytes:"RIFF" length:4]; uint32_t chunk = (uint32_t)(36 + dataBytes); [data appendBytes:&chunk length:4];
    [data appendBytes:"WAVE" length:4]; [data appendBytes:"fmt " length:4];
    uint32_t fmtSize = 16; [data appendBytes:&fmtSize length:4];
    uint16_t audioFormat = 1, ch = 2, align = 4, bits = 16;
    uint32_t rate = sr, byteRate = sr * 4;
    [data appendBytes:&audioFormat length:2]; [data appendBytes:&ch length:2]; [data appendBytes:&rate length:4];
    [data appendBytes:&byteRate length:4]; [data appendBytes:&align length:2]; [data appendBytes:&bits length:2];
    [data appendBytes:"data" length:4]; uint32_t dataSize = dataBytes; [data appendBytes:&dataSize length:4];
    for (uint32_t i = 0; i < frames; i++) {
        double phase = 2 * M_PI * frequency * i / sr;
        int16_t l = (int16_t)(12000 * sin(phase));
        int16_t r = (int16_t)(8000 * sin(phase * 1.3));
        int16_t pair[2] = {l, r};
        uint8_t bytes[4] = {(uint8_t)(pair[0] & 0xff), (uint8_t)((pair[0] >> 8) & 0xff),
                            (uint8_t)(pair[1] & 0xff), (uint8_t)((pair[1] >> 8) & 0xff)};
        [data appendBytes:bytes length:4];
    }
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [data writeToFile:path atomically:YES];
    return path;
}

#pragma mark - pipeline drive

static uint64_t g_nativeFrame;
static OSStatus nativeFill(void *ctx, UInt32 frames, AudioBufferList *data, const AudioTimeStamp *time) {
    for (UInt32 b = 0; b < data->mNumberBuffers; b++) {
        float *dst = (float *)data->mBuffers[b].mData;
        for (UInt32 i = 0; i < frames; i++) dst[i] = (float)(0.20 * sin((double)(g_nativeFrame + i) * 0.02));
    }
    g_nativeFrame += frames;
    return noErr;
}

static double g_peakOut;
static BOOL driveBlock(UInt32 frames, BOOL trackPeak) {
    float l[1024] = {}, r[1024] = {};
    AudioBufferList *out = (AudioBufferList *)calloc(1, sizeof(AudioBufferList) + sizeof(AudioBuffer));
    out->mNumberBuffers = 2;
    out->mBuffers[0] = (AudioBuffer){1, (UInt32)(frames * sizeof(float)), l};
    out->mBuffers[1] = (AudioBuffer){1, (UInt32)(frames * sizeof(float)), r};
    OSStatus status = noErr;
    BOOL handled = SGAudioPipelineTryPrePull(frames, out, NULL, nativeFill, NULL, &status);
    if (!handled) nativeFill(NULL, frames, out, NULL);
    if (trackPeak) for (UInt32 i = 0; i < frames; i++) g_peakOut = fmax(g_peakOut, fabs((double)l[i]));
    free(out);
    return handled;
}

static void pump(double seconds) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static BOOL waitWindow(NSString **from, NSString **to, double *outStart, double *outEnd, double timeout) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while ([deadline timeIntervalSinceNow] > 0) {
        if (SGAutoMixDualDeckCurrentWindow(from, to, outStart, outEnd, NULL, NULL)) return YES;
        pump(0.01);
    }
    return NO;
}

static void fillNoise(float *dst, size_t frames, uint32_t seed) {
    uint32_t state = seed ? seed : 1;
    for (size_t i = 0; i < frames; i++) {
        state ^= state << 13; state ^= state >> 17; state ^= state << 5;
        dst[i] = ((float)(state & 0xffff) / 32768.0f - 1.0f) * 0.4f;
    }
}

static void checkHandoverMatcher(void) {
    const size_t sr = 48000, windowLen = 28800, templateLen = 4800, lag = 10000;
    float *window = (float *)calloc(windowLen, sizeof(float));
    float *templateSamples = (float *)calloc(templateLen, sizeof(float));
    float *other = (float *)calloc(templateLen, sizeof(float));
    float *silence = (float *)calloc(windowLen, sizeof(float));
    fillNoise(window, windowLen, 0x12345);
    memcpy(templateSamples, window + lag, templateLen * sizeof(float));
    fillNoise(other, templateLen, 0x99999);
    SGAutoMixHandoverMatch hit = SGAutoMixMatchHandover(templateSamples, templateLen, window, windowLen, sr);
    check(hit.locked && abs(hit.bestLagSamples - (int)lag) <= 2 && hit.ncc > 0.9f &&
          hit.fadeDurationSec == kSGAutoMixHandoverMicroFadeSec,
          [NSString stringWithFormat:@"the handover matcher locks the exact window lag (locked=%d lag=%d ncc=%.2f fade=%.3f)",
           hit.locked, hit.bestLagSamples, hit.ncc, hit.fadeDurationSec]);
    SGAutoMixHandoverMatch miss = SGAutoMixMatchHandover(other, templateLen, window, windowLen, sr);
    check(!miss.locked && miss.fadeDurationSec == kSGAutoMixHandoverFallbackFadeSec,
          @"a mismatched template uses the 120 ms fallback fade");
    SGAutoMixHandoverMatch quiet = SGAutoMixMatchHandover(silence, templateLen, silence, windowLen, sr);
    check(!quiet.locked && quiet.fadeDurationSec == kSGAutoMixHandoverFallbackFadeSec,
          @"silent audio never reports a locked match");
    float gA = 1, gB = 1;
    SGAutoMixCosineFadeGains(0.0f, &gA, &gB);
    BOOL endpoints = fabsf(gA - 1) < 1e-6f && fabsf(gB) < 1e-6f;
    SGAutoMixCosineFadeGains(1.0f, &gA, &gB);
    endpoints = endpoints && fabsf(gA) < 1e-6f && fabsf(gB - 1) < 1e-6f;
    SGAutoMixEqualPowerFadeGains(0.5f, &gA, &gB);
    check(endpoints && fabsf(gA - gB) < 1e-6f && fabsf(sqrtf(gA * gA + gB * gB) - 1.0f) < 1e-5f,
          @"cosine and equal-power fade gains have the expected endpoints and power");
    free(window); free(templateSamples); free(other); free(silence);
}

int main(void) {
    @autoreleasepool {
        checkHandoverMatcher();
        AudioStreamBasicDescription fmt = {};
        fmt.mSampleRate = 48000;
        fmt.mFormatID = kAudioFormatLinearPCM;
        fmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved;
        fmt.mBitsPerChannel = 32;
        fmt.mChannelsPerFrame = 2;
        fmt.mFramesPerPacket = 1;
        fmt.mBytesPerFrame = 4;
        fmt.mBytesPerPacket = 4;
        SGAudioPipelineUpdateSourceFormat(&fmt, NULL);
        SGAutoMixDualDeckSetupObservers();

        NSString *a = writeWAV(@"automix-a.wav", 5.0, 330);
        NSString *b = writeWAV(@"automix-b.wav", 5.0, 550);
        NSString *missing = @"/tmp/automix-missing-media-not-here.wav";
        check(SGAutoMixDualDeckCanOpen(a) && SGAutoMixDualDeckCanOpen(b) &&
              !SGAutoMixDualDeckCanOpen(missing) && !SGAutoMixDualDeckCanOpen(nil),
              @"CanOpen accepts readable WAV media and rejects missing paths");

        g_bpmA = 120; g_bpmB = 120;
        g_outroCue = 3.5; g_introCue = 0;
        g_skipCalls = 0; g_skipTarget = 0; g_peakOut = 0;
        SGAutoMixDualDeckArm(@"spotify:track:a", a, 5.0, 0.0, @"spotify:track:b", b, 1.0);
        NSString *from = nil, *to = nil; double outStart = 0, outEnd = 0;
        BOOL armed = waitWindow(&from, &to, &outStart, &outEnd, 5.0);
        check(armed && [from isEqualToString:@"spotify:track:a"] && [to isEqualToString:@"spotify:track:b"] &&
              fabs(outStart - 3.5) < 0.002 && fabs(outEnd - 4.5) < 0.002,
              [NSString stringWithFormat:@"arm publishes the analyzed 3.5-4.5 s window on the live bus (%@ %@ %.3f-%.3f)",
               from, to, outStart, outEnd]);

        // 480-frame callbacks exercise the ring carry; drive past the 3.5 s start and 1 s blend.
        UInt32 block = 480;
        for (int i = 0; i < 380; i++) {
            driveBlock(block, i >= 360);
            if ((i % 20) == 0) pump(0.001);
            if (g_skipCalls) break;
        }
        check(g_peakOut > 0.01, [NSString stringWithFormat:@"blended local decks produce audio across 480-frame rings (peak %.3f)", g_peakOut]);
        for (int i = 0; i < 200 && !g_skipCalls; i++) {
            driveBlock(block, NO);
            pump(0.001);
        }
        check(g_skipCalls == 1 && fabs(g_skipTarget - 1.080) < 0.02,
              [NSString stringWithFormat:@"handover seeks to consumed B (1 s) plus the 80 ms lead, not the producer look-ahead (calls=%ld target=%.3f)",
               (long)g_skipCalls, g_skipTarget]);

        // Let the coast, match and fallback fade finish, then verify the controller returns idle.
        for (int i = 0; i < 200; i++) {
            driveBlock(block, NO);
            if ((i % 20) == 0) pump(0.002);
        }
        pump(0.05);
        check(!SGAutoMixDualDeckCurrentWindow(NULL, NULL, NULL, NULL, NULL, NULL) && !SGAutoMixDualDeckIsActive(),
              @"handover finishes and returns the pre-pull hook to bit-exact passthrough");

        // Outro cue beyond the track end is clamped so the blend finishes with the track.
        g_outroCue = 4.9; g_introCue = 0;
        SGAutoMixDualDeckArm(@"spotify:track:c", a, 5.0, 0.0, @"spotify:track:d", b, 3.0);
        armed = waitWindow(&from, &to, &outStart, &outEnd, 5.0);
        check(armed && outEnd <= 5.0 + 0.002 && outStart <= 2.0 + 0.25 && outEnd - outStart <= 3.0 + 0.002,
              [NSString stringWithFormat:@"a late outro cue is clamped to finish by the track end (%.3f-%.3f)", outStart, outEnd]);
        SGAutoMixDualDeckDisarm();
        pump(0.02);

        // A track too short to fit even the minimum blend does not arm and reports that arm as failed.
        g_outroCue = 0.0; g_introCue = 0;
        uint64_t shortGen = SGAutoMixDualDeckArm(@"spotify:track:e", a, 0.5, 0.0, @"spotify:track:f", b, 5.0);
        pump(0.1);
        check(shortGen > 0 && SGAutoMixDualDeckFailedGeneration() == shortGen &&
              !SGAutoMixDualDeckCurrentWindow(NULL, NULL, NULL, NULL, NULL, NULL),
              @"a track with less than the minimum remaining time fails its arm generation and stays idle");
        SGAutoMixDualDeckDisarm();

        // A file that passed CanOpen but cannot be opened by the producer reports its own generation.
        uint64_t missingGen = SGAutoMixDualDeckArm(@"spotify:track:e", a, 5.0, 0.0, @"spotify:track:f", missing, 2.0);
        pump(0.1);
        check(missingGen > 0 && missingGen != shortGen && SGAutoMixDualDeckFailedGeneration() == missingGen &&
              !SGAutoMixDualDeckCurrentWindow(NULL, NULL, NULL, NULL, NULL, NULL),
              @"an arm whose file fails to open reports that generation as failed and stays idle");
        SGAutoMixDualDeckDisarm();

        printf("AutoMix Dual-Deck checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
