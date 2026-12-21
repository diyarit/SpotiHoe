// Audio effects on Spotify's sound: the mod's own engine (SGDSPEngine), run on every buffer Spotify's output
// unit finishes, before the speaker. Either look: it draws nothing on Spotify's screens. Mod Settings >
// Audio effects is its page.
//
// What it offers: output gain and limiter, a multiband compander, dynamic bass boost, a 15 band equalizer,
// the Graphic EQ (any curve, as AutoEq writes them), the convolver (impulse responses), ViPER DDC files,
// Liveprog (EEL2 scripts), reverb, stereo widening, crossfeed and analog modeling. Each effect has a switch
// and its own values, kept under its own keys.
//
// Unlike the mod's other switches these apply as they change, not at launch: every setter below stores the
// value and hands the effect it belongs to to the engine, which re-reads that effect's keys off the main
// thread. The engine is made the first time Spotify starts its output with the master switch on.
//
// Threading: everything here is main thread, except SGDSPStatus, SGDSPError and SGAudioSetOutputReader, which any
// thread may call.
#import <Foundation/Foundation.h>

#pragma mark - keys

// The master switch, off until asked for. Off, Spotify's sound is left exactly as it was.
#define SGKeyDSP                        @"spotihoe.dsp"

// Output control, applied while the master switch is on.
#define SGKeyDSPPostGain                @"spotihoe.dsp.postGain"            // dB
#define SGKeyDSPLimiterThreshold        @"spotihoe.dsp.limiterThreshold"    // dB
#define SGKeyDSPLimiterRelease          @"spotihoe.dsp.limiterRelease"      // ms

#define SGKeyDSPCompander               @"spotihoe.dsp.compander"
#define SGKeyDSPCompanderTime           @"spotihoe.dsp.compander.time"      // s, the release
// Seven amounts, "a;a;a;a;a;a;a", one per band at SGDSPCompanderFrequencies, each within SGDSPCompanderGainLimit:
// over 0 evens the band's loud and quiet moments out, under 0 pulls them apart.
#define SGKeyDSPCompanderGains          @"spotihoe.dsp.compander.gains"

#define SGKeyDSPBass                    @"spotihoe.dsp.bass"
#define SGKeyDSPBassGain                @"spotihoe.dsp.bass.gain"           // dB, the most it lifts

#define SGKeyDSPEqualizer               @"spotihoe.dsp.eq"
// Fifteen gains in dB, "g;g;...;g", at SGDSPEqualizerFrequencies, each within SGDSPEqualizerGainLimit.
#define SGKeyDSPEqualizerGains          @"spotihoe.dsp.eq.gains"

// The Graphic EQ, in AutoEq's GraphicEQ format: "GraphicEQ: 20 -1.2; 21 -1.1; ...".
#define SGKeyDSPGraphicEq               @"spotihoe.dsp.geq"
#define SGKeyDSPGraphicEqNodes          @"spotihoe.dsp.geq.nodes"
// The AutoEq headphone the nodes came from, as its folder in AutoEq's results (SGAutoEqHeadphone.path);
// empty once the text is edited by hand.
#define SGKeyDSPGraphicEqHeadphone      @"spotihoe.dsp.geq.headphone"

// File effects name a file in their library (SGDSPLibraryFiles), by its name alone: the app's container
// moves on every reinstall, the name does not.
#define SGKeyDSPConvolver               @"spotihoe.dsp.convolver"
#define SGKeyDSPConvolverFile           @"spotihoe.dsp.convolver.file"
#define SGKeyDSPConvolverMode           @"spotihoe.dsp.convolver.mode"      // SGDSPConvolverModeNames index

#define SGKeyDSPDDC                     @"spotihoe.dsp.ddc"
#define SGKeyDSPDDCFile                 @"spotihoe.dsp.ddc.file"

#define SGKeyDSPLiveprog                @"spotihoe.dsp.liveprog"
#define SGKeyDSPLiveprogFile            @"spotihoe.dsp.liveprog.file"

#define SGKeyDSPReverb                  @"spotihoe.dsp.reverb"
#define SGKeyDSPReverbPreset            @"spotihoe.dsp.reverb.preset"       // SGDSPReverbPresetNames index
#define SGKeyDSPReverbAmount            @"spotihoe.dsp.reverb.amount"       // %, 50 is the room's own mix

#define SGKeyDSPStereoWide              @"spotihoe.dsp.wide"
#define SGKeyDSPStereoWideLevel         @"spotihoe.dsp.wide.level"          // percent, 50 leaving the width as it is

#define SGKeyDSPCrossfeed               @"spotihoe.dsp.crossfeed"
#define SGKeyDSPCrossfeedMode           @"spotihoe.dsp.crossfeed.mode"      // SGDSPCrossfeedModeNames index

#define SGKeyDSPTube                    @"spotihoe.dsp.tube"
#define SGKeyDSPTubeDrive               @"spotihoe.dsp.tube.drive"          // dB

#pragma mark - values

// A number setting's bounds, the value it has until set, and the step a slider moves it by.
typedef struct {
    double min, max, fallback, step;
} SGDSPRange;

SGDSPRange SGDSPRangeFor(NSString *key);

// Switches, numbers (clamped to their range) and strings. Setting one applies it.
BOOL SGDSPSwitch(NSString *key);
void SGDSPSetSwitch(NSString *key, BOOL on);
double SGDSPNumber(NSString *key);
void SGDSPSetNumber(NSString *key, double value);
NSString *SGDSPString(NSString *key);
void SGDSPSetString(NSString *key, NSString *value);

// Counts every write to the Graphic EQ's curve or its headphone (a save, a paste, a preset load, a reset, a
// correction applied or an output's remembered one), so a download started before the latest write can tell
// that it would overwrite something newer.
NSUInteger SGDSPGraphicEqRevision(void);

// The equalizer's and the compander's gains as numbers (15 and 7 of them), from and to their keys.
NSArray<NSNumber *> *SGDSPGains(NSString *key);
void SGDSPSetGains(NSString *key, NSArray<NSNumber *> *gains);

// Every key above back to its value until set; the master switch stays as it is.
void SGDSPResetAll(void);

// Outside the preset and reset keys: a signed percent for each audio output UID.
#define SGKeyAudioOutputBalance @"spotihoe.audioOutputBalance"
// Posted synchronously on a balance or master change: percent for the playing UID, nil for master bypass.
#define SGOutputBalanceDidChange @"SGOutputBalanceDidChange"
void SGDSPSetOutputBalance(NSString *uid, double percent);

// Every key the setters keep, each with the value the settings would read for it were `values` stored: a key
// left out has its value until set, a number is within its range, a switch a flag, and gains (a list or text)
// the text SGDSPSetGains writes. Two sets of values that sound the same have the same result.
NSDictionary<NSString *, id> *SGDSPEffectiveValues(NSDictionary<NSString *, id> *values);

#pragma mark - the lists the choices pick from

extern const double SGDSPEqualizerFrequencies[15];     // Hz, 25 ... 16000
extern const double SGDSPEqualizerGainLimit;           // ±12 dB
extern const double SGDSPCompanderFrequencies[7];      // Hz, 95 ... 7500
extern const double SGDSPCompanderGainLimit;           // ±1.2

NSArray<NSString *> *SGDSPConvolverModeNames(void);
NSArray<NSString *> *SGDSPCrossfeedModeNames(void);
NSArray<NSString *> *SGDSPReverbPresetNames(void);
// The equalizer's presets, names and their 15 gains.
NSArray<NSString *> *SGDSPEqualizerPresetNames(void);
NSArray<NSNumber *> *SGDSPEqualizerPreset(NSInteger index);

#pragma mark - file libraries

typedef NS_ENUM(NSInteger, SGDSPFileKind) {
    SGDSPFileImpulseResponse,   // the convolver's: .wav .flac .irs (a WAV by another name)
    SGDSPFileDDC,               // ViPER DDC's .vdc
    SGDSPFileLiveprog,          // Liveprog's .eel
};

// Documents/SpotiHoe/Audio effects/<Convolver|DDC|Liveprog>, made on first use, empty until files are imported.
NSString *SGDSPFileKey(SGDSPFileKind kind); // the selected-file key; nil for an invalid kind
NSString *SGDSPLibraryDirectory(SGDSPFileKind kind);
NSArray<NSString *> *SGDSPLibraryFiles(SGDSPFileKind kind);   // names, sorted
NSArray<NSString *> *SGDSPFileExtensions(SGDSPFileKind kind); // lowercase, without the dot
// Worker thread only: copies a picked file, replacing one of the same name.
// Returns its name or nil and an error; the caller selects/applies it on main.
NSString *SGDSPImportFile(SGDSPFileKind kind, NSURL *url, NSError **error);
BOOL SGDSPDeleteFile(SGDSPFileKind kind, NSString *name);

#pragma mark - what the engine is doing

// One line for the page: off, waiting for Spotify to play, or running (sample rate, load).
NSString *SGDSPStatus(void);
// Why an effect's last change did not take, nil when it did: a script that did not compile (with the
// line), an impulse response that could not be read, a DDC file that was not one. Keyed by the effect's
// switch key (SGKeyDSPLiveprog, SGKeyDSPConvolver, SGKeyDSPDDC, SGKeyDSPGraphicEq).
NSString *SGDSPError(NSString *switchKey);

// The equalizer's magnitude response for the given gains, for drawing the curve: `count` points
// log-spaced from 20 Hz to 20 kHz into `frequencies` and `decibels`.
void SGDSPEqualizerResponse(NSArray<NSNumber *> *gains, NSInteger count, double *frequencies, double *decibels);
// The compander's amounts drawn as a smooth curve, the same way.
void SGDSPCompanderResponse(NSArray<NSNumber *> *gains, NSInteger count, double *frequencies, double *values);

#pragma mark - the output's sound, read

// Called on the render thread with what Spotify's music output plays (SGPlayerMusicOutput), after the effects
// (and Speed and pitch, and Sing): each buffer the notify sees, mixed to mono, as floats, in runs of up to 4096
// frames, at the output's rate; zeros for a buffer marked silent. It runs whether the master switch is on or off,
// but only once Spotify has started its output, and never when Shared/Player cannot reach Spotify's output. It must not allocate, lock, block or
// send an Objective-C message.
typedef void (*SGAudioOutputReader)(const float *samples, uint32_t count, double sampleRate);
// One reader at a time; NULL takes it off. Any thread. A reader taken off can still be in a call that began
// before, so what it touches has to outlive it.
void SGAudioSetOutputReader(SGAudioOutputReader reader);
