// The presets: built-in ones over a reset, and the user's own as a copy of every dsp key. Everything goes back
// in through AudioEffects.h's setters, so it is clamped and applied the way the page's own changes are.
#import "Core/SGLocalize.h"
#import "AudioEffects.h"
#import "AudioEffectsApply.h"
#import "AudioEffectsPresets.h"
#import <CommonCrypto/CommonDigest.h>
#import <math.h>

static NSString *const kPrefix = @"spotihoe.dsp.";

static NSUserDefaults *store(void) {
    return NSUserDefaults.standardUserDefaults;
}

// A value back through its setter: a switch (the key naming its own effect), a number, the gains as a
// list, or text. Anything else is left out, a preset from a later build naming a key this one lacks too.
static void setValue(NSString *key, id value) {
    if (![key hasPrefix:kPrefix]) return;
    if ([value isKindOfClass:NSArray.class]) SGDSPSetGains(key, value);
    else if ([value isKindOfClass:NSString.class]) SGDSPSetString(key, value);
    else if (![value isKindOfClass:NSNumber.class]) return;
    else if ([SGDSPEffectOf(key) isEqualToString:key]) SGDSPSetSwitch(key, [value boolValue]);
    else SGDSPSetNumber(key, [value doubleValue]);
}

// A pick is meant to be heard: the master switch, off until asked for, comes on with it.
static void turnOn(void) {
    if (!SGDSPSwitch(SGKeyDSP)) SGDSPSetSwitch(SGKeyDSP, YES);
}

static NSDictionary<NSString *, id> *currentValues(void) {
    NSDictionary<NSString *, id> *all = store().dictionaryRepresentation;
    NSMutableDictionary<NSString *, id> *values = [NSMutableDictionary dictionary];
    for (NSString *key in all) {
        if ([key hasPrefix:kPrefix]) values[key] = all[key];
    }
    return values;
}

#pragma mark - built in

@implementation SGDSPFactoryPreset {
    NSDictionary *_values;
}
- (instancetype)initWithID:(NSString *)identifier title:(NSString *)title detail:(NSString *)detail group:(NSString *)group values:(NSDictionary *)values {
    if ((self = [super init])) {
        _identifier = identifier;
        _title = title;
        _detail = detail;
        _group = group;
        _values = values;
    }
    return self;
}
- (NSDictionary *)valuesKeepingGraphicEQFrom:(NSDictionary *)source {
    NSMutableDictionary *values = [_values mutableCopy];
    for (NSString *key in source) {
        if ([SGDSPEffectOf(key) isEqualToString:SGKeyDSPGraphicEq]) values[key] = source[key];
    }
    return values;
}
@end

static SGDSPFactoryPreset *factory(NSString *identifier, NSString *title, NSString *detail, NSString *group, NSDictionary *values) {
    return [[SGDSPFactoryPreset alloc] initWithID:identifier title:title detail:detail group:group values:values];
}

// The equalizer presets by their place in SGDSPEqualizerPresetNames, whose names are translated.
static NSArray<NSNumber *> *equalizer(NSString *name) {
    return SGDSPEqualizerPreset((NSInteger)[SGDSPEqualizerPresetNames() indexOfObject:name]);
}

// Ported from PwEevee (GPL-3.0), Shared/AudioEffects/AudioEffectsPresets.m: the 54 built-in presets in
// eight groups, keeping SpotiHoe's seven stable factory identifiers for per-output picks and backups.
// Each preset sets a few effects over a reset and leaves the Graphic EQ (the headphones' correction) as it is.
NSArray<SGDSPFactoryPreset *> *SGDSPFactoryPresets(void) {
    static NSArray *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        catalog = @[
            factory(@"bass_boost", SGL(@"settings.audioeffects.preset.bass_boost", @"Bass boost"), SGL(@"settings.audioeffects.preset.bass_boost.subtitle", @"Bass boost at 8 dB"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @8}),
            factory(@"sub_bass", SGL(@"settings.audioeffects.preset.sub_bass", @"Sub bass"), SGL(@"settings.audioeffects.preset.sub_bass.subtitle", @"25–60 Hz lifted, the rest left alone"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @12, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@8, @7, @5, @2, @0, @0, @0, @0, @0, @0, @0, @0, @0, @0, @0],
              SGKeyDSPLimiterThreshold: @-3, SGKeyDSPPostGain: @1}),
            factory(@"club_punch", SGL(@"settings.audioeffects.preset.club_punch", @"Club punch"), SGL(@"settings.audioeffects.preset.club_punch.subtitle", @"Kick and bass up, peaks held"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @10, SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.2, @0.3, @0.4, @0.5, @0.4, @0.3, @0.2],
              SGKeyDSPPostGain: @2, SGKeyDSPLimiterThreshold: @-3}),
            factory(@"hip_hop_lows", SGL(@"settings.audioeffects.preset.hip_hop_lows", @"Hip-hop lows"), SGL(@"settings.audioeffects.preset.hip_hop_lows.subtitle", @"Warm 40–100 Hz weight"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @9, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@6, @6, @5, @3, @1, @0, @0, @0, @0, @0, @0, @0, @-1, @-1, @-1]}),
            factory(@"tight_bass", SGL(@"settings.audioeffects.preset.tight_bass", @"Tight bass"), SGL(@"settings.audioeffects.preset.tight_bass.subtitle", @"Cuts the mud, keeps the thump"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @5, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@-4, @-3, @-2, @0, @2, @1, @0, @0, @0, @0, @0, @0, @0, @0, @0]}),
            factory(@"dub_weight", SGL(@"settings.audioeffects.preset.dub_weight", @"Dub weight"), SGL(@"settings.audioeffects.preset.dub_weight.subtitle", @"Heavy sub with room around it"), SGL(@"settings.audioeffects.presetgroup.bass", @"Bass"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @13, SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @3, SGKeyDSPReverbAmount: @25, SGKeyDSPLimiterThreshold: @-4}),
            factory(@"vocal_clarity", SGL(@"settings.audioeffects.preset.vocal_clarity", @"Vocal clarity"), SGL(@"settings.audioeffects.preset.vocal_clarity.subtitle", @"Equalizer on voices, a light compander"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Vocal"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0, @0.2, @0.3, @0.3, @0.3, @0.2, @0]}),
            factory(@"podcast_voice", SGL(@"settings.audioeffects.preset.podcast_voice", @"Podcast voice"), SGL(@"settings.audioeffects.preset.podcast_voice.subtitle", @"Speech levelled for phone speakers"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Podcast"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.3, @0.4, @0.5, @0.5, @0.4, @0.3, @0.2],
              SGKeyDSPPostGain: @2, SGKeyDSPLimiterThreshold: @-3}),
            factory(@"audiobook", SGL(@"settings.audioeffects.preset.audiobook", @"Audiobook"), SGL(@"settings.audioeffects.preset.audiobook.subtitle", @"Quiet narrators brought up"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.6, @0.7, @0.8, @0.8, @0.7, @0.6, @0.4],
              SGKeyDSPCompanderTime: @0.3, SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Podcast"),
              SGKeyDSPPostGain: @3, SGKeyDSPLimiterThreshold: @-4}),
            factory(@"karaoke_lift", SGL(@"settings.audioeffects.preset.karaoke_lift", @"Karaoke lift"), SGL(@"settings.audioeffects.preset.karaoke_lift.subtitle", @"The lead up, the stage narrower"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Vocal"),
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @40, SGKeyDSPPostGain: @1}),
            factory(@"choir_air", SGL(@"settings.audioeffects.preset.choir_air", @"Choir air"), SGL(@"settings.audioeffects.preset.choir_air.subtitle", @"Voices with a chamber behind them"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Acoustic"), SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @4, SGKeyDSPReverbAmount: @30}),
            factory(@"whisper_detail", SGL(@"settings.audioeffects.preset.whisper_detail", @"Whisper detail"), SGL(@"settings.audioeffects.preset.whisper_detail.subtitle", @"Finds the quiet consonants"), SGL(@"settings.audioeffects.presetgroup.vocals", @"Vocals"),
                    @{SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@0, @0, @0, @0, @0, @1, @2, @3, @3, @2, @2, @1, @0, @0, @0],
              SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0, @0.1, @0.2, @0.2, @0.2, @0.1, @0],
              SGKeyDSPPostGain: @2}),
            factory(@"warm_analog", SGL(@"settings.audioeffects.preset.warm_analog", @"Warm analog"), SGL(@"settings.audioeffects.preset.warm_analog.subtitle", @"Tube warmth, a warm equalizer"), SGL(@"settings.audioeffects.presetgroup.warmth", @"Warmth"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @6, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm")}),
            factory(@"tube_glow", SGL(@"settings.audioeffects.preset.tube_glow", @"Tube glow"), SGL(@"settings.audioeffects.preset.tube_glow.subtitle", @"Saturated, rounded top"), SGL(@"settings.audioeffects.presetgroup.warmth", @"Warmth"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @9, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm")}),
            factory(@"tape_warmth", SGL(@"settings.audioeffects.preset.tape_warmth", @"Tape warmth"), SGL(@"settings.audioeffects.preset.tape_warmth.subtitle", @"Soft highs, gentle saturation"), SGL(@"settings.audioeffects.presetgroup.warmth", @"Warmth"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @5, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@1, @1, @1, @0, @0, @0, @0, @0, @0, @0, @-1, @-1, @-2, @-2, @-3]}),
            factory(@"vinyl_warmth", SGL(@"settings.audioeffects.preset.vinyl_warmth", @"Vinyl warmth"), SGL(@"settings.audioeffects.preset.vinyl_warmth.subtitle", @"Rounded and a little narrow"), SGL(@"settings.audioeffects.presetgroup.warmth", @"Warmth"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @7, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm"), SGKeyDSPStereoWide: @YES,
              SGKeyDSPStereoWideLevel: @55}),
            factory(@"late_night_radio", SGL(@"settings.audioeffects.preset.late_night_radio", @"Late-night radio"), SGL(@"settings.audioeffects.preset.late_night_radio.subtitle", @"Small speaker warmth"), SGL(@"settings.audioeffects.presetgroup.warmth", @"Warmth"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @4, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.2, @0.3, @0.4, @0.4, @0.3, @0.2, @0.1]}),
            factory(@"concert_hall", SGL(@"settings.audioeffects.preset.concert_hall", @"Concert hall"), SGL(@"settings.audioeffects.preset.concert_hall.subtitle", @"A large hall's reverb, a wider stage"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @7, SGKeyDSPReverbAmount: @40,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @65}),
            factory(@"cathedral", SGL(@"settings.audioeffects.preset.cathedral", @"Cathedral"), SGL(@"settings.audioeffects.preset.cathedral.subtitle", @"A long, deep tail"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @8, SGKeyDSPReverbAmount: @55}),
            factory(@"small_club", SGL(@"settings.audioeffects.preset.small_club", @"Small club"), SGL(@"settings.audioeffects.preset.small_club.subtitle", @"A tight room with weight"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @2, SGKeyDSPReverbAmount: @30,
              SGKeyDSPBass: @YES, SGKeyDSPBassGain: @4}),
            factory(@"stadium", SGL(@"settings.audioeffects.preset.stadium", @"Stadium"), SGL(@"settings.audioeffects.preset.stadium.subtitle", @"Big and wide, drawn back"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @7, SGKeyDSPReverbAmount: @45,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @80}),
            factory(@"ambient_wash", SGL(@"settings.audioeffects.preset.ambient_wash", @"Ambient wash"), SGL(@"settings.audioeffects.preset.ambient_wash.subtitle", @"Everything drifting"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @8, SGKeyDSPReverbAmount: @70,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @70}),
            factory(@"live_room", SGL(@"settings.audioeffects.preset.live_room", @"Live room"), SGL(@"settings.audioeffects.preset.live_room.subtitle", @"A band in a room"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @4, SGKeyDSPReverbAmount: @20,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @60}),
            factory(@"cinema", SGL(@"settings.audioeffects.preset.cinema", @"Cinema"), SGL(@"settings.audioeffects.preset.cinema.subtitle", @"Wide, deep and loud"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @7, SGKeyDSPReverbAmount: @35,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @85, SGKeyDSPBass: @YES,
              SGKeyDSPBassGain: @6, SGKeyDSPLimiterThreshold: @-2}),
            factory(@"dry_and_close", SGL(@"settings.audioeffects.preset.dry_and_close", @"Dry and close"), SGL(@"settings.audioeffects.preset.dry_and_close.subtitle", @"No tail, right in front"), SGL(@"settings.audioeffects.presetgroup.space", @"Space"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.1, @0.2, @0.3, @0.3, @0.2, @0.1, @0],
              SGKeyDSPPostGain: @1}),
            factory(@"late_night", SGL(@"settings.audioeffects.preset.late_night", @"Late night"), SGL(@"settings.audioeffects.preset.late_night.subtitle", @"Quiet and loud evened out, less bass"), SGL(@"settings.audioeffects.presetgroup.loudness", @"Loudness"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.6, @0.7, @0.8, @0.8, @0.8, @0.7, @0.6],
              SGKeyDSPCompanderTime: @0.3, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@-6, @-5, @-4, @-2, @-1, @0, @0, @0, @0, @0, @0, @0, @-1, @-2, @-2],
              SGKeyDSPPostGain: @3, SGKeyDSPLimiterThreshold: @-3}),
            factory(@"loud_and_clear", SGL(@"settings.audioeffects.preset.loud_and_clear", @"Loud and clear"), SGL(@"settings.audioeffects.preset.loud_and_clear.subtitle", @"Louder, held just under clipping"), SGL(@"settings.audioeffects.presetgroup.loudness", @"Loudness"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.4, @0.5, @0.6, @0.6, @0.5, @0.4, @0.3],
              SGKeyDSPPostGain: @4, SGKeyDSPLimiterThreshold: @-1}),
            factory(@"quiet_room", SGL(@"settings.audioeffects.preset.quiet_room", @"Quiet room"), SGL(@"settings.audioeffects.preset.quiet_room.subtitle", @"Everything up, nothing jumping out"), SGL(@"settings.audioeffects.presetgroup.loudness", @"Loudness"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.7, @0.8, @0.9, @0.9, @0.8, @0.7, @0.5],
              SGKeyDSPCompanderTime: @0.35, SGKeyDSPPostGain: @5, SGKeyDSPLimiterThreshold: @-6}),
            factory(@"dynamic_preserve", SGL(@"settings.audioeffects.preset.dynamic_preserve", @"Dynamic preserve"), SGL(@"settings.audioeffects.preset.dynamic_preserve.subtitle", @"Only the peaks tamed"), SGL(@"settings.audioeffects.presetgroup.loudness", @"Loudness"),
                    @{SGKeyDSPLimiterThreshold: @-1}),
            factory(@"max_loudness", SGL(@"settings.audioeffects.preset.max_loudness", @"Max loudness"), SGL(@"settings.audioeffects.preset.max_loudness.subtitle", @"As loud as it goes without clipping"), SGL(@"settings.audioeffects.presetgroup.loudness", @"Loudness"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.6, @0.7, @0.8, @0.8, @0.7, @0.6, @0.4],
              SGKeyDSPPostGain: @8, SGKeyDSPLimiterThreshold: @-1, SGKeyDSPLimiterRelease: @50}),
            factory(@"headphone_comfort", SGL(@"settings.audioeffects.preset.headphone_comfort", @"Headphone comfort"), SGL(@"settings.audioeffects.preset.headphone_comfort.subtitle", @"Crossfeed, a softer top"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPCrossfeed: @YES, SGKeyDSPCrossfeedMode: @2, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@0, @0, @0, @0, @0, @0, @0, @0, @0, @0, @-1, @-2, @-2, @-3, @-3]}),
            factory(@"crossfeed_light", SGL(@"settings.audioeffects.preset.crossfeed_light", @"Crossfeed light"), SGL(@"settings.audioeffects.preset.crossfeed_light.subtitle", @"A little of each ear in the other"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPCrossfeed: @YES, SGKeyDSPCrossfeedMode: @2}),
            factory(@"crossfeed_strong", SGL(@"settings.audioeffects.preset.crossfeed_strong", @"Crossfeed strong"), SGL(@"settings.audioeffects.preset.crossfeed_strong.subtitle", @"Speaker-like on headphones"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPCrossfeed: @YES, SGKeyDSPCrossfeedMode: @0, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm")}),
            factory(@"wide_stereo", SGL(@"settings.audioeffects.preset.wide_stereo", @"Wide stereo"), SGL(@"settings.audioeffects.preset.wide_stereo.subtitle", @"Stereo widening"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @75}),
            factory(@"narrow_focus", SGL(@"settings.audioeffects.preset.narrow_focus", @"Narrow focus"), SGL(@"settings.audioeffects.preset.narrow_focus.subtitle", @"The centre brought forward"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @20, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Vocal")}),
            factory(@"iem_smoothing", SGL(@"settings.audioeffects.preset.iem_smoothing", @"IEM smoothing"), SGL(@"settings.audioeffects.preset.iem_smoothing.subtitle", @"Tames bright in-ears"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPCrossfeed: @YES, SGKeyDSPCrossfeedMode: @1, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@0, @0, @0, @0, @0, @0, @0, @0, @-1, @-1, @-2, @-2, @-3, @-3, @-3]}),
            factory(@"open_back_air", SGL(@"settings.audioeffects.preset.open_back_air", @"Open-back air"), SGL(@"settings.audioeffects.preset.open_back_air.subtitle", @"Room around open headphones"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @70, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Bright"), SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @0, SGKeyDSPReverbAmount: @12}),
            factory(@"bedside_quiet", SGL(@"settings.audioeffects.preset.bedside_quiet", @"Bedside quiet"), SGL(@"settings.audioeffects.preset.bedside_quiet.subtitle", @"Soft and even at low volume"), SGL(@"settings.audioeffects.presetgroup.headphones", @"Headphones"),
                    @{SGKeyDSPCrossfeed: @YES, SGKeyDSPCrossfeedMode: @2, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.5, @0.6, @0.7, @0.7, @0.6, @0.5, @0.3], SGKeyDSPPostGain: @-3}),
            factory(@"lo_fi_tape", SGL(@"settings.audioeffects.preset.lo_fi_tape", @"Lo-fi tape"), SGL(@"settings.audioeffects.preset.lo_fi_tape.subtitle", @"Dull, saturated and narrow"), SGL(@"settings.audioeffects.presetgroup.lo_fi", @"Lo-fi"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @12, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@2, @2, @1, @0, @0, @0, @0, @0, @0, @-1, @-2, @-4, @-6, @-8, @-9],
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @45}),
            factory(@"old_radio", SGL(@"settings.audioeffects.preset.old_radio", @"Old radio"), SGL(@"settings.audioeffects.preset.old_radio.subtitle", @"Band-limited and boxed in"), SGL(@"settings.audioeffects.presetgroup.lo_fi", @"Lo-fi"),
                    @{SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@-12, @-12, @-8, @-2, @3, @4, @3, @1, @0, @-2, @-6, @-10, @-12, @-12, @-12],
              SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @10, SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.3, @0.4, @0.5, @0.5, @0.4, @0.3, @0.2]}),
            factory(@"telephone", SGL(@"settings.audioeffects.preset.telephone", @"Telephone"), SGL(@"settings.audioeffects.preset.telephone.subtitle", @"300 Hz to 3.4 kHz, the way a call sounds"), SGL(@"settings.audioeffects.presetgroup.lo_fi", @"Lo-fi"),
                    @{SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@-12, @-12, @-12, @-6, @2, @4, @4, @2, @1, @0, @-2, @-6, @-12, @-12, @-12],
              SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.4, @0.5, @0.6, @0.6, @0.5, @0.4, @0.2]}),
            factory(@"cassette", SGL(@"settings.audioeffects.preset.cassette", @"Cassette"), SGL(@"settings.audioeffects.preset.cassette.subtitle", @"Warm and a little narrow"), SGL(@"settings.audioeffects.presetgroup.lo_fi", @"Lo-fi"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @8, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Warm"), SGKeyDSPStereoWide: @YES,
              SGKeyDSPStereoWideLevel: @40}),
            factory(@"8_bit", SGL(@"settings.audioeffects.preset.8_bit", @"8-bit"), SGL(@"settings.audioeffects.preset.8_bit.subtitle", @"Bright and crunchy"), SGL(@"settings.audioeffects.presetgroup.lo_fi", @"Lo-fi"),
                    @{SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @14, SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: equalizer(@"Bright"), SGKeyDSPStereoWide: @YES,
              SGKeyDSPStereoWideLevel: @35}),
            factory(@"night_drive", SGL(@"settings.audioeffects.preset.night_drive", @"Night drive"), SGL(@"settings.audioeffects.preset.night_drive.subtitle", @"Bass, space and a wide road"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPBass: @YES, SGKeyDSPBassGain: @7, SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @3,
              SGKeyDSPReverbAmount: @15, SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @70}),
            factory(@"spacey", SGL(@"settings.audioeffects.preset.spacey", @"Spacey"), SGL(@"settings.audioeffects.preset.spacey.subtitle", @"Almost all tail"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @8, SGKeyDSPReverbAmount: @80,
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @90, SGKeyDSPTube: @YES,
              SGKeyDSPTubeDrive: @3}),
            factory(@"underwater", SGL(@"settings.audioeffects.preset.underwater", @"Underwater"), SGL(@"settings.audioeffects.preset.underwater.subtitle", @"Muffled and drifting"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES,
              SGKeyDSPEqualizerGains: @[@-12, @-10, @-8, @-6, @-4, @-2, @-1, @0, @-1, @-3, @-6, @-9, @-12, @-12, @-12],
              SGKeyDSPReverb: @YES, SGKeyDSPReverbPreset: @8, SGKeyDSPReverbAmount: @50}),
            factory(@"stadium_anthem", SGL(@"settings.audioeffects.preset.stadium_anthem", @"Stadium anthem"), SGL(@"settings.audioeffects.preset.stadium_anthem.subtitle", @"Big, loud and wide"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @90, SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.3, @0.4, @0.5, @0.5, @0.4, @0.3, @0.2], SGKeyDSPPostGain: @3,
              SGKeyDSPLimiterThreshold: @-2}),
            factory(@"acoustic_room", SGL(@"settings.audioeffects.preset.acoustic_room", @"Acoustic room"), SGL(@"settings.audioeffects.preset.acoustic_room.subtitle", @"Wood and air"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Acoustic"), SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @6, SGKeyDSPReverbAmount: @25}),
            factory(@"jazz_club", SGL(@"settings.audioeffects.preset.jazz_club", @"Jazz club"), SGL(@"settings.audioeffects.preset.jazz_club.subtitle", @"Warm, close, a little room"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Warm"), SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @2, SGKeyDSPReverbAmount: @20, SGKeyDSPTube: @YES, SGKeyDSPTubeDrive: @3}),
            factory(@"classical_hall", SGL(@"settings.audioeffects.preset.classical_hall", @"Classical hall"), SGL(@"settings.audioeffects.preset.classical_hall.subtitle", @"An orchestra in a hall"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Classical"), SGKeyDSPReverb: @YES,
              SGKeyDSPReverbPreset: @7, SGKeyDSPReverbAmount: @30, SGKeyDSPStereoWide: @YES,
              SGKeyDSPStereoWideLevel: @65}),
            factory(@"rock_stage", SGL(@"settings.audioeffects.preset.rock_stage", @"Rock stage"), SGL(@"settings.audioeffects.preset.rock_stage.subtitle", @"Guitars up, drums level"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Rock"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.2, @0.3, @0.4, @0.4, @0.3, @0.2, @0.1],
              SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @70}),
            factory(@"electronic_club", SGL(@"settings.audioeffects.preset.electronic_club", @"Electronic club"), SGL(@"settings.audioeffects.preset.electronic_club.subtitle", @"Sub, punch and wide synths"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Electronic"), SGKeyDSPBass: @YES,
              SGKeyDSPBassGain: @8, SGKeyDSPStereoWide: @YES, SGKeyDSPStereoWideLevel: @80,
              SGKeyDSPLimiterThreshold: @-2}),
            factory(@"podcast_booth", SGL(@"settings.audioeffects.preset.podcast_booth", @"Podcast booth"), SGL(@"settings.audioeffects.preset.podcast_booth.subtitle", @"Tight and dry"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Podcast"), SGKeyDSPCompander: @YES,
              SGKeyDSPCompanderGains: @[@0.4, @0.5, @0.6, @0.6, @0.5, @0.4, @0.3], SGKeyDSPLimiterThreshold: @-4}),
            factory(@"sleep", SGL(@"settings.audioeffects.preset.sleep", @"Sleep"), SGL(@"settings.audioeffects.preset.sleep.subtitle", @"Very quiet and soft"), SGL(@"settings.audioeffects.presetgroup.fun", @"Fun"),
                    @{SGKeyDSPCompander: @YES, SGKeyDSPCompanderGains: @[@0.5, @0.6, @0.7, @0.7, @0.6, @0.5, @0.3],
              SGKeyDSPPostGain: @-6, SGKeyDSPEqualizer: @YES, SGKeyDSPEqualizerGains: equalizer(@"Warm"),
              SGKeyDSPLimiterThreshold: @-10}),
        ];
    });
    return catalog;
}

NSArray<NSString *> *SGDSPFactoryPresetGroups(void) {
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    for (SGDSPFactoryPreset *preset in SGDSPFactoryPresets())
        if (preset.group.length && ![groups containsObject:preset.group]) [groups addObject:preset.group];
    return groups;
}

NSInteger SGDSPRandomFactoryPresetIndex(void) {
    NSUInteger count = SGDSPFactoryPresets().count;
    return count ? (NSInteger)arc4random_uniform((uint32_t)count) : -1;
}

SGDSPFactoryPreset *SGDSPFactoryPresetWithID(NSString *identifier) {
    for (SGDSPFactoryPreset *preset in SGDSPFactoryPresets()) {
        if ([preset.identifier isEqual:identifier]) return preset;
    }
    return nil;
}

void SGDSPLoadBuiltInPreset(NSInteger index) {
    NSArray<SGDSPFactoryPreset *> *catalog = SGDSPFactoryPresets();
    if (index < 0 || (NSUInteger)index >= catalog.count) return;
    SGDSPApplyValues([catalog[(NSUInteger)index] valuesKeepingGraphicEQFrom:currentValues()]);
    turnOn();
}

#pragma mark - the user's

static NSDictionary<NSString *, NSDictionary *> *userPresets(void) {
    id presets = [store() objectForKey:SGKeyDSPUserPresets];
    return [presets isKindOfClass:NSDictionary.class] ? presets : @{};
}

NSArray<NSString *> *SGDSPUserPresetNames(void) {
    return [userPresets().allKeys sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

void SGDSPSaveUserPreset(NSString *name) {
    if (!name.length) return;
    SGDSPSaveUserPresetValues(name, currentValues());
}

NSDictionary<NSString *, id> *SGDSPUserPresetValues(NSString *name) {
    NSDictionary *values = name ? userPresets()[name] : nil;
    return [values isKindOfClass:NSDictionary.class] ? values : nil;
}

NSDictionary<NSString *, id> *SGDSPCurrentValues(void) {
    return currentValues();
}

// The settings are written in one main-thread burst, which SGDSPApply hands the engine as one reconfiguration.
void SGDSPApplyValues(NSDictionary<NSString *, id> *values) {
    SGDSPResetAll();
    for (NSString *key in values) setValue(key, values[key]);
}

NSString *SGDSPValuesDigest(NSDictionary<NSString *, id> *values) {
    NSMutableString *text = [NSMutableString string];
    NSDictionary<NSString *, id> *effective = SGDSPEffectiveValues(values);
    for (NSString *key in [effective.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        id value = effective[key];
        if ([value isKindOfClass:NSString.class]) [text appendFormat:@"%@=s%@\n", key, value];
        else if ([SGDSPEffectOf(key) isEqualToString:key]) [text appendFormat:@"%@=b%d\n", key, [value boolValue]];
        else [text appendFormat:@"%@=n%.9g\n", key, [value doubleValue]];
    }
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    NSData *bytes = [text dataUsingEncoding:NSUTF8StringEncoding];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:2 * CC_SHA256_DIGEST_LENGTH];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", hash[i]];
    return hex;
}

BOOL SGDSPLoadUserPreset(NSString *name) {
    NSDictionary *values = SGDSPUserPresetValues(name);
    if (!values) return NO;
    SGDSPApplyValues(values);
    turnOn();
    return YES;
}

void SGDSPDeleteUserPreset(NSString *name) {
    SGAutoEqDetachUserPreset(name);
    NSMutableDictionary *presets = [userPresets() mutableCopy];
    [presets removeObjectForKey:name];
    [store() setObject:presets forKey:SGKeyDSPUserPresets];
}

#pragma mark - preset files

enum { kPresetSwitch, kPresetNumber, kPresetString };
enum { kBackupPresetImportCountLimit = 1024, kBackupPresetNameLimitBytes = 1024 };

// The keys and types this build can exchange, without the master switch.
static NSDictionary<NSString *, NSNumber *> *presetTypes(void) {
    static NSDictionary<NSString *, NSNumber *> *types;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary<NSString *, NSNumber *> *all = [@{
            SGKeyDSPPostGain: @(kPresetNumber), SGKeyDSPLimiterThreshold: @(kPresetNumber),
            SGKeyDSPLimiterRelease: @(kPresetNumber), SGKeyDSPCompanderTime: @(kPresetNumber),
            SGKeyDSPBassGain: @(kPresetNumber), SGKeyDSPConvolverMode: @(kPresetNumber),
            SGKeyDSPReverbPreset: @(kPresetNumber), SGKeyDSPReverbAmount: @(kPresetNumber),
            SGKeyDSPStereoWideLevel: @(kPresetNumber), SGKeyDSPCrossfeedMode: @(kPresetNumber),
            SGKeyDSPTubeDrive: @(kPresetNumber),
            SGKeyDSPCompanderGains: @(kPresetString), SGKeyDSPEqualizerGains: @(kPresetString),
            SGKeyDSPGraphicEqNodes: @(kPresetString), SGKeyDSPGraphicEqHeadphone: @(kPresetString),
            SGKeyDSPConvolverFile: @(kPresetString), SGKeyDSPDDCFile: @(kPresetString),
            SGKeyDSPLiveprogFile: @(kPresetString),
        } mutableCopy];
        for (NSString *effect in SGDSPEffectSwitches()) all[effect] = @(kPresetSwitch);
        types = [all copy];
    });
    return types;
}

// Keep whole composed characters when shortening a name.
static NSString *presetShortName(NSString *name, NSUInteger limit) {
    NSUInteger end = 0;
    for (NSUInteger count = 0; count < limit && end < name.length; count++) {
        end = NSMaxRange([name rangeOfComposedCharacterSequencesForRange:NSMakeRange(end, 1)]);
    }
    return [name substringToIndex:end];
}

// Imported strings have size and file-name limits as well as their declared type.
static NSDictionary<NSString *, id> *presetFileValues(NSDictionary *values, BOOL importing) {
    NSMutableDictionary<NSString *, id> *kept = [NSMutableDictionary dictionary];
    NSDictionary<NSString *, NSNumber *> *types = presetTypes();
    for (NSString *key in types) {
        id value = values[key];
        NSInteger type = types[key].integerValue;
        if (type == kPresetString) {
            if (![value isKindOfClass:NSString.class]) continue;
            NSString *text = value;
            if (importing) {
                if ([text lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 64 * 1024) continue;
                BOOL file = [key isEqualToString:SGKeyDSPConvolverFile] || [key isEqualToString:SGKeyDSPDDCFile]
                            || [key isEqualToString:SGKeyDSPLiveprogFile];
                if (file && text.length && (![text isEqualToString:text.lastPathComponent]
                    || [text containsString:@"/"] || [text containsString:@"\\"] || [text hasPrefix:@"."])) continue;
            }
            kept[key] = text;
        } else {
            if (![value isKindOfClass:NSNumber.class]) continue;
            if (type == kPresetSwitch) kept[key] = @([value boolValue]);
            else {
                double number = [value doubleValue];
                if (!isnan(number) && !isinf(number)) kept[key] = value;
            }
        }
    }
    return [kept copy];
}

NSDictionary<NSString *, NSDictionary *> *SGDSPBackupPresets(id presets, BOOL importing) {
    if (![presets isKindOfClass:NSDictionary.class] || (importing && [presets count] > kBackupPresetImportCountLimit)) return @{};
    NSMutableDictionary *kept = [NSMutableDictionary dictionary];
    for (NSString *name in presets) {
        if (![name isKindOfClass:NSString.class] || ![presets[name] isKindOfClass:NSDictionary.class]) continue;
        NSUInteger bytes = [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (!bytes || bytes > kBackupPresetNameLimitBytes) continue;
        NSDictionary *values = presetFileValues(presets[name], YES);
        if (values.count) kept[name] = values;
    }
    return kept;
}

// Share the saved values with a name safe for Files.
NSData *SGDSPPresetFileData(NSString *name, NSString **fileName) {
    if (fileName) *fileName = nil;
    NSDictionary *values = name ? userPresets()[name] : nil;
    if (![values isKindOfClass:NSDictionary.class]) return nil;
    NSDictionary *file = @{@"format": @"spotihoe.audio-preset", @"version": @1,
                           @"name": name, @"values": presetFileValues(values, NO)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:file
                         options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    if (!data) return nil;
    NSMutableCharacterSet *unsafe = [NSCharacterSet.controlCharacterSet mutableCopy];
    [unsafe addCharactersInString:@"/\\:"];
    NSString *safe = [[name componentsSeparatedByCharactersInSet:unsafe] componentsJoinedByString:@"-"];
    safe = [safe stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    safe = presetShortName(safe, 60);
    if (fileName) *fileName = [(safe.length ? safe : @"Preset") stringByAppendingString:@".spotihoe-preset.json"];
    return data;
}

// Check a file without touching preferences or applying any effect.
NSDictionary<NSString *, id> *SGDSPReadPresetFile(NSData *data, NSString *fallbackName, NSString **name, NSString **error) {
    if (name) *name = nil;
    if (error) *error = nil;
    if (data.length > 256 * 1024) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.toolarge", @"This preset file is too large.");
        return nil;
    }
    id file = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    // Files already shared under the old name are the same v1 format.
    if (![file isKindOfClass:NSDictionary.class] ||
        (![file[@"format"] isEqual:@"spotihoe.audio-preset"] && ![file[@"format"] isEqual:@"vitrine.audio-preset"])) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.format", @"This file is not a SpotiHoe audio preset.");
        return nil;
    }
    id version = file[@"version"];
    if (![version isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)version) == CFBooleanGetTypeID()
        || !isfinite([version doubleValue]) || floor([version doubleValue]) != [version doubleValue]
        || [version doubleValue] < 1) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.version", @"This preset file has an invalid version.");
        return nil;
    }
    if ([version doubleValue] > 1) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.newer", @"This preset was made by a newer SpotiHoe. Update SpotiHoe to import it.");
        return nil;
    }
    if (![file[@"values"] isKindOfClass:NSDictionary.class]) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.values", @"This preset file has invalid settings.");
        return nil;
    }
    NSDictionary<NSString *, id> *values = presetFileValues(file[@"values"], YES);
    if (!values.count) {
        if (error) *error = SGL(@"settings.audioeffects.presetfile.error.empty", @"This preset has no settings this version of SpotiHoe can use.");
        return nil;
    }
    NSString *title = [file[@"name"] isKindOfClass:NSString.class] ? file[@"name"] : @"";
    title = [title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) title = [fallbackName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) title = @"Preset";
    if (name) *name = presetShortName(title, 80);
    return values;
}

// Save imported values under the chosen name.
void SGDSPSaveUserPresetValues(NSString *name, NSDictionary<NSString *, id> *values) {
    if (!name.length) return;
    NSMutableDictionary *presets = [userPresets() mutableCopy];
    presets[name] = values;
    [store() setObject:presets forKey:SGKeyDSPUserPresets];
}

// A stored entry reserves its name, even when its values cannot be loaded.
BOOL SGDSPUserPresetExists(NSString *name) {
    return name && userPresets()[name] != nil;
}

// Keep the requested name when free, or take its first unused numbered variant.
NSString *SGDSPUniquePresetName(NSString *name) {
    NSDictionary *presets = userPresets();
    if (!presets[name]) return name;
    for (NSUInteger suffix = 2; ; suffix++) {
        NSString *candidate = [NSString stringWithFormat:@"%@ %lu", name, (unsigned long)suffix];
        if (!presets[candidate]) return candidate;
    }
}

// List missing library files in effect order, with each name only once.
NSArray<NSString *> *SGDSPPresetMissingFiles(NSDictionary<NSString *, id> *values) {
    const SGDSPFileKind kinds[] = {SGDSPFileImpulseResponse, SGDSPFileDDC, SGDSPFileLiveprog};
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSUInteger i = 0; i < sizeof kinds / sizeof *kinds; i++) {
        id value = values[SGDSPFileKey(kinds[i])];
        if (![value isKindOfClass:NSString.class] || ![value length]) continue;
        if (![SGDSPLibraryFiles(kinds[i]) containsObject:value] && ![missing containsObject:value]) [missing addObject:value];
    }
    return [missing copy];
}

#pragma mark - GraphicEQ text

// One line: AutoEq's files end in a newline, and a copy out of a web page often has more.
NSString *SGDSPGraphicEqLine(NSString *text) {
    NSArray<NSString *> *words = [text ?: @"" componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    words = [words filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
    NSString *line = [words componentsJoinedByString:@" "];
    return [line.lowercaseString hasPrefix:@"graphiceq:"] ? line : nil;
}
