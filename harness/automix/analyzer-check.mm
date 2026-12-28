// Real local analyzer (Shared/AutoMix/SGAutoMixLocalAnalyzer.mm) on synthetic 120 BPM click/kick material:
// BPM/beatgrid/cue sanity through SGAutoMixAnalyzePCMWindows and through ExtAudioFile WAV decoding.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <math.h>
#include <vector>
#import "Shared/AutoMix/SGAutoMixLocalAnalyzer.h"

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

static void synthesizeKicks(std::vector<float> &out, double sr, double duration, double bpm, double firstBeat) {
    const size_t frames = (size_t)llround(sr * duration);
    out.assign(frames, 0.0f);
    const double period = 60.0 / bpm;
    uint32_t state = 0x2468ace1;
    for (double start = firstBeat; start < duration - 0.05; start += period) {
        const size_t base = (size_t)llround(start * sr);
        const size_t len = (size_t)llround(0.09 * sr);
        for (size_t i = 0; i < len && base + i < frames; i++) {
            const double t = (double)i / sr;
            state ^= state << 13; state ^= state >> 17; state ^= state << 5;
            const float noise = ((float)(state & 0xffff) / 32768.0f - 1.0f);
            const double env = exp(-t / 0.025);
            const double kick = sin(2.0 * M_PI * 68.0 * t * (1.0 - 1.2 * t));
            out[base + i] += (float)(0.42 * env * (0.55 * noise + 0.45 * kick));
        }
    }
}

static BOOL nearBeat(double seconds, double firstBeat, double period) {
    double k = (seconds - firstBeat) / period;
    return fabs(k - round(k)) * period <= 0.06;
}

static BOOL writeWAV(NSString *path, const std::vector<float> &samples, double sr, uint16_t channels) {
    const uint32_t dataBytes = (uint32_t)samples.size() * 2;
    NSMutableData *data = [NSMutableData data];
    [data appendBytes:"RIFF" length:4];
    uint32_t chunk = 36 + dataBytes; [data appendBytes:&chunk length:4];
    [data appendBytes:"WAVEfmt " length:8];
    uint32_t fmtSize = 16; [data appendBytes:&fmtSize length:4];
    uint16_t audioFormat = 1, align = channels * 2, bits = 16;
    uint32_t rate = (uint32_t)sr, byteRate = rate * align;
    [data appendBytes:&audioFormat length:2]; [data appendBytes:&channels length:2];
    [data appendBytes:&rate length:4]; [data appendBytes:&byteRate length:4];
    [data appendBytes:&align length:2]; [data appendBytes:&bits length:2];
    [data appendBytes:"data" length:4]; [data appendBytes:&dataBytes length:4];
    for (float sample : samples) {
        int16_t value = (int16_t)lrint(fmax(-1.0, fmin(1.0, sample)) * 32767.0);
        [data appendBytes:&value length:2];
    }
    return [data writeToFile:path atomically:YES];
}

int main(void) {
    @autoreleasepool {
        const double sr = SG_AUTOMIX_LOCAL_SAMPLE_RATE;
        std::vector<float> pcm;
        synthesizeKicks(pcm, sr, 30.0, 120.0, 0.25);
        SGAutoMixPCMWindow window = {pcm.data(), pcm.size(), 0.0};
        SGAutoMixLocalAnalysis analysis{};
        analysis.integratedLUFS = NAN;
        BOOL ok = SGAutoMixAnalyzePCMWindows(&window, 1, 30.0, sr, 0.0, &analysis);
        check(ok && analysis.valid && analysis.bpm > 117.0 && analysis.bpm < 123.0 &&
              fabs(analysis.beatPeriodSeconds - 60.0 / analysis.bpm) < 1e-6 &&
              analysis.introBeatCount > 2 && analysis.outroBeatCount > 2 &&
              std::isfinite(analysis.integratedLUFS) && analysis.truePeakDBFS > -20.0,
              [NSString stringWithFormat:@"120 BPM synthetic kicks analyze to %.2f BPM (beats in=%zu out=%zu LUFS=%.1f peak=%.1f)",
               analysis.bpm, analysis.introBeatCount, analysis.outroBeatCount, analysis.integratedLUFS, analysis.truePeakDBFS]);
        check(analysis.recommendedMixInSeconds >= 0 && analysis.recommendedMixInSeconds <= 30.0 &&
              nearBeat(analysis.recommendedMixInSeconds, 0.25, 0.5) &&
              analysis.recommendedMixOutSeconds >= 0 && analysis.recommendedMixOutSeconds <= 30.0 &&
              nearBeat(analysis.recommendedMixOutSeconds, 0.25, 0.5),
              [NSString stringWithFormat:@"cue points stay inside the track and on the beat grid (in=%.2f out=%.2f first=%.2f)",
               analysis.recommendedMixInSeconds, analysis.recommendedMixOutSeconds, analysis.firstBeatSeconds]);

        double folded = SGAutoMixFoldBPMToReference(60.0, 120.0, NULL, NULL);
        double other = SGAutoMixFoldBPMToReference(90.0, 0.0, NULL, NULL);
        check(fabs(folded - 120.0) < 1.0 && fabs(other - 90.0) < 1e-6,
              @"tempo folding doubles 60 BPM toward a 120 BPM reference and leaves unreferenced tempos alone");

        NSString *wav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"automix-analyzer-check.wav"];
        std::vector<float> filePcm;
        synthesizeKicks(filePcm, sr, 14.0, 120.0, 0.25);
        check(writeWAV(wav, filePcm, sr, 1), @"write 120 BPM WAV fixture");
        SGAutoMixLocalAnalysis fileAnalysis{};
        fileAnalysis.integratedLUFS = NAN;
        BOOL fileOK = [SGAutoMixLocalAnalyzer analyzeFileURL:[NSURL fileURLWithPath:wav] referenceBPM:0.0 result:&fileAnalysis];
        check(fileOK && fileAnalysis.valid && fabs(fileAnalysis.durationSeconds - 14.0) < 0.05 &&
              fileAnalysis.bpm > 117.0 && fileAnalysis.bpm < 123.0 && fileAnalysis.analysisDurationMs >= 0.0,
              [NSString stringWithFormat:@"analyzeFileURL decodes the WAV and finds %.2f BPM over %.2f s in %.1f ms",
               fileAnalysis.bpm, fileAnalysis.durationSeconds, fileAnalysis.analysisDurationMs]);
        [[NSFileManager defaultManager] removeItemAtPath:wav error:nil];

        NSString *stereoWav = [NSTemporaryDirectory() stringByAppendingPathComponent:@"automix-analyzer-stereo.wav"];
        std::vector<float> stereoKicks;
        synthesizeKicks(stereoKicks, 44100.0, 14.0, 120.0, 0.25);
        std::vector<float> interleaved(stereoKicks.size() * 2);
        for (size_t i = 0; i < stereoKicks.size(); i++) {
            interleaved[i * 2] = stereoKicks[i];
            interleaved[i * 2 + 1] = stereoKicks[i] * 0.85f;
        }
        check(writeWAV(stereoWav, interleaved, 44100.0, 2), @"write 44.1 kHz stereo WAV fixture");
        SGAutoMixLocalAnalysis stereoAnalysis{};
        stereoAnalysis.integratedLUFS = NAN;
        BOOL stereoOK = [SGAutoMixLocalAnalyzer analyzeFileURL:[NSURL fileURLWithPath:stereoWav] referenceBPM:0.0 result:&stereoAnalysis];
        check(stereoOK && stereoAnalysis.valid && fabs(stereoAnalysis.durationSeconds - 14.0) < 0.05 &&
              fabs(stereoAnalysis.bpm - 120.0) < 3.0,
              [NSString stringWithFormat:@"44.1 kHz stereo WAV resamples and downmixes to %.2f BPM over %.2f s",
               stereoAnalysis.bpm, stereoAnalysis.durationSeconds]);
        [[NSFileManager defaultManager] removeItemAtPath:stereoWav error:nil];

        SGAutoMixLocalAnalysis bad{};
        BOOL badOK = [SGAutoMixLocalAnalyzer analyzeFileURL:[NSURL fileURLWithPath:@"/tmp/automix-no-such-file.wav"] referenceBPM:0.0 result:&bad];
        check(!badOK && !bad.valid, @"missing media fails analysis cleanly");

        printf("AutoMix analyzer checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
