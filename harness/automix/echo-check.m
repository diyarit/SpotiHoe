// AutoMix Echo-Out DSP state machine (Shared/AutoMix/AutoMixEchoOutDSP.m) driven through its real PostRender
// callback with synthetic split-float buffers. Checks armed passthrough, capture, tail under Track B, pending arm
// across a tail, cancel, and disarm.
#import <UIKit/UIKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import "../../tweak/Sources/Shared/AutoMix/AutoMixEchoOutDSP.m"

bool SGAudioPipelineRegister(SGAudioStage stage, const SGAudioProcessor *processor) { return stage == SGAudioStageAutoMix && processor; }

static int checked, failed;
static void check(BOOL ok, NSString *what) {
    checked++;
    if (!ok) failed++;
    printf("%s %s\n", ok ? "PASS" : "FAIL", what.UTF8String);
    fflush(stdout);
}

#define kFrames 512
static float g_l[kFrames], g_r[kFrames];

static void installFormat(void) {
    double sr = 48000;
    uint64_t rateBits = 0;
    memcpy(&rateBits, &sr, sizeof rateBits);
    atomic_store(&sg_hwFormat.rateBits, rateBits);
    atomic_store(&sg_hwFormat.flags, kAudioFormatFlagIsFloat | kAudioFormatFlagIsNonInterleaved);
    atomic_store(&sg_hwFormat.channels, 2);
    atomic_store(&sg_hwFormat.bytes, 4);
}

static UInt32 renderBlock(float dry, AudioUnitRenderActionFlags *flagsOut) {
    for (UInt32 i = 0; i < kFrames; i++) {
        g_l[i] = dry + 0.02f * sinf((float)i * 0.11f);
        g_r[i] = dry - 0.02f * cosf((float)i * 0.07f);
    }
    AudioBufferList *abl = calloc(1, sizeof(AudioBufferList) + sizeof(AudioBuffer));
    abl->mNumberBuffers = 2;
    abl->mBuffers[0] = (AudioBuffer){1, (UInt32)(kFrames * sizeof(float)), g_l};
    abl->mBuffers[1] = (AudioBuffer){1, (UInt32)(kFrames * sizeof(float)), g_r};
    AudioUnitRenderActionFlags flags = kAudioUnitRenderAction_PostRender;
    rendered(NULL, &flags, NULL, 0, kFrames, abl);
    free(abl);
    if (flagsOut) *flagsOut = flags;
    return kFrames;
}

static BOOL sameAsDry(float dry) {
    for (UInt32 i = 0; i < kFrames; i++) {
        float l = dry + 0.02f * sinf((float)i * 0.11f);
        float r = dry - 0.02f * cosf((float)i * 0.07f);
        if (fabsf(g_l[i] - l) > 1e-6f || fabsf(g_r[i] - r) > 1e-6f) return NO;
    }
    return YES;
}

static BOOL anyFiniteAndChanged(float dry) {
    BOOL changed = NO;
    for (UInt32 i = 0; i < kFrames; i++) {
        if (!isfinite(g_l[i]) || !isfinite(g_r[i])) return NO;
        if (fabsf(g_r[i] - (dry - 0.02f * cosf((float)i * 0.07f))) > 1e-5f) changed = YES;
    }
    return changed;
}

int main(void) {
    @autoreleasepool {
        installFormat();
        SGAutoMixEchoOutDSPRegister();
        SGAutoMixEchoOutDSPDisarm();

        // Armed: passthrough until the capture window opens.
        SGAutoMixEchoOutDSPArm(2.0, 0.50);
        check(atomic_load(&sg_mode) == SGEchoModeArmed, @"2 s to end with a 2-beat capture lead arms");
        renderBlock(0.25f, NULL);
        check(sameAsDry(0.25f), @"armed blocks leave Spotify's samples bit-exact");
        while (atomic_load(&sg_mode) == SGEchoModeArmed) renderBlock(0.25f, NULL);
        check(atomic_load(&sg_mode) == SGEchoModeCapturing, @"countdown opens capture at the lead");
        for (int i = 0; i < 10; i++) renderBlock(0.25f, NULL);
        check(sameAsDry(0.25f) && atomic_load(&sg_mode) == SGEchoModeCapturing,
              @"capturing keeps Track B dry while collecting the tap");

        // Track switch starts the tail; a new pair armed during the tail must not erase it.
        SGAutoMixEchoOutDSPOnTrackSwitch();
        check(atomic_load(&sg_mode) == SGEchoModeEchoTail, @"capture to track switch starts the echo tail");
        BOOL tailAudible = NO;
        for (int i = 0; i < 60 && !tailAudible; i++) {
            renderBlock(0.10f, NULL);
            tailAudible = anyFiniteAndChanged(0.10f);
        }
        check(tailAudible && atomic_load(&sg_mode) == SGEchoModeEchoTail,
              @"the tail sums under dry Track B");

        uint32_t genBefore = atomic_load(&sg_generation);
        SGAutoMixEchoOutDSPArm(5.0, 0.50);
        check(atomic_load(&sg_mode) == SGEchoModeEchoTail && atomic_load(&sg_pendingArm) == 1 &&
              atomic_load(&sg_generation) == genBefore,
              @"arming while the tail runs queues a pending capture without resetting the echo buffer");
        BOOL stillAudible = NO;
        for (int i = 0; i < 12 && !stillAudible; i++) {
            renderBlock(0.10f, NULL);
            stillAudible = anyFiniteAndChanged(0.10f);
        }
        check(stillAudible && atomic_load(&sg_mode) == SGEchoModeEchoTail,
              @"the queued arm leaves the tail audible");

        // Let the 2.4 s tail expire: the pending arm becomes Armed for the new pair with a fresh buffer.
        NSUInteger blocks = 0;
        while (atomic_load(&sg_mode) == SGEchoModeEchoTail && blocks++ < 500) renderBlock(0.10f, NULL);
        check(atomic_load(&sg_mode) == SGEchoModeArmed && atomic_load(&sg_pendingArm) == 0 &&
              atomic_load(&sg_generation) == genBefore + 1 &&
              sameAsDry(0.10f),
              @"after the tail expires the pending arm starts armed for the next pair");
        blocks = 0;
        while (atomic_load(&sg_mode) == SGEchoModeArmed && blocks++ < 500) renderBlock(0.10f, NULL);
        check(atomic_load(&sg_mode) == SGEchoModeCapturing, @"the pending pair then counts down and captures");
        SGAutoMixEchoOutDSPOnTrackSwitch();
        BOOL secondAudible = NO;
        for (int i = 0; i < 60 && !secondAudible; i++) {
            renderBlock(0.05f, NULL);
            secondAudible = anyFiniteAndChanged(0.05f);
        }
        check(atomic_load(&sg_mode) == SGEchoModeEchoTail && secondAudible,
              @"a second tail plays after the pending pair switches");

        // Cancelling a pending arm lets this tail finish and then goes idle.
        SGAutoMixEchoOutDSPArm(5.0, 0.50);
        check(atomic_load(&sg_pendingArm) == 1, @"a second pending arm is queued during the tail");
        SGAutoMixEchoOutDSPCancelPending();
        check(atomic_load(&sg_pendingArm) == 0 && atomic_load(&sg_mode) == SGEchoModeEchoTail,
              @"cancelling the pending arm keeps the current tail");
        blocks = 0;
        while (atomic_load(&sg_mode) == SGEchoModeEchoTail && blocks++ < 500) renderBlock(0.05f, NULL);
        check(atomic_load(&sg_mode) == SGEchoModeIdle, @"after a cancelled arm the tail ends idle");

        // Disarm stops an active tail immediately.
        SGAutoMixEchoOutDSPArm(1.5, 0.50);
        while (atomic_load(&sg_mode) == SGEchoModeArmed) renderBlock(0.1f, NULL);
        SGAutoMixEchoOutDSPOnTrackSwitch();
        SGAutoMixEchoOutDSPDisarm();
        check(atomic_load(&sg_mode) == SGEchoModeIdle && !SGAutoMixEchoOutDSPIsTailing(),
              @"disarm clears the tail and pending state");

        printf("AutoMix echo-out checks: %d of %d right -- %s\n", checked - failed, checked, failed ? "FAIL" : "PASS");
        fflush(stdout);
        return failed ? 1 : 0;
    }
}
