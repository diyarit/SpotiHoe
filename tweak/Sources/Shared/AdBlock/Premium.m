// Spoof Premium: the UCS response, which carries the account's product state and its remote
// config, rewritten as it arrives. The attributes and the flag rules are EeveeSpotify's. Offline,
// audio quality and the social session attributes are left alone: the server still decides those,
// and a spoofed one only shows UI the request behind it will fail.
//
// UcsResponse: 1 ResolveResponse { 1 ResolveConfiguration { 3 repeated AssignedValue } },
//   3 AccountAttributesResponse { 1 repeated entry { 1 key, 2 AccountAttribute { 2 bool, 4 string } } }
// AssignedValue: 1 { 1 scope, 2 name }, 3 BoolValue { 1 }, 4 IntValue { 1 }, 5 EnumValue { 1 }
// A customize body is CustomizeMessage { 1 UcsResponse }; bootstrap wraps that in 2 { 1 { 1 { it } } }.
#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Shared/Downloads/Downloads.h"
#import "AdBlock.h"
#import "Protobuf.h"
#include <string.h>

#pragma mark - account attributes

static NSString *oneYearFromNow(void) {
    static NSString *yearOn;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];
        iso.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        yearOn = [iso stringFromDate:[NSCalendar.currentCalendar dateByAddingUnit:NSCalendarUnitYear value:1 toDate:NSDate.date options:0]];
    });
    return yearOn;
}

// A string goes in as one, a number as a bool. The newer keys (product, ad frequencies, logout guards) follow
// EeveeSpotifyReincarnated's Premium attribute policy (GPL-3.0).
static NSDictionary<NSString *, id> *forcedAttributes(void) {
    static NSDictionary<NSString *, id> *attributes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *yearOn = oneYearFromNow();
        attributes = @{
            @"ads": @NO,
            @"ab-ad-player-targeting": @"0",
            @"allow-advertising-id-transmission": @NO,
            @"restrict-advertising-id-transmission": @YES,
            @"can_use_superbird": @YES,
            @"enable-crossfade-product-state": @"1",
            @"enable-gapless-product-state": @"1",
            @"catalogue": @"premium",
            @"product": @"premium",
            @"financial-product": @"pr:premium,tc:0",
            @"is-eligible-premium-unboxing": @YES,
            @"name": @"Spotify Premium",
            @"nft-disabled": @"1",
            @"on-demand": @YES,
            @"payments-initial-campaign": @"default",
            @"player-license": @"premium",
            @"player-license-v2": @"premium",
            @"product-expiry": yearOn,
            @"shuffle-eligible": @YES,
            @"streaming-rules": @"",
            @"subscription-enddate": yearOn,
            @"type": @"premium",
            @"unrestricted": @YES,
            @"high-bitrate": @YES,
            @"loudness-levels": @"1:-5.0,0.0,3.0:-2.0",
            @"pick-and-shuffle": @NO,
            @"mixing-tools": @"EDIT",
            @"supports_playlist_mixing": @YES,
            @"your-library-tags": @YES,
            @"libspotify": @YES,
            @"mobile": @YES,
            @"audio-ad-frequency": @"0",
            @"video-ad-frequency": @"0",
            @"ad-formats": @"",
            @"shuffle": @"0",
            @"shuffle-mode": @"0",
            @"forced_logout": @"",
            @"forced_logout_abroad_since": @"",
            @"force_logout": @"",
            @"logout_required": @"0",
            @"session_invalidated": @"0",
        };
    });
    return attributes;
}

// Direct product-state getter fallback from EeveeSpotifyReincarnated's EeveePremiumForce (GPL-3.0), used only
// when Spoof Premium is on. Aligned with forcedAttributes() so a cached Free response still sees Premium here.
NSDictionary<NSString *, NSString *> *SGPremiumProductStateValues(void) {
    if (!SGHidden(SGKeyFakePremium)) return nil;
    static NSDictionary<NSString *, NSString *> *values;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *yearOn = oneYearFromNow();
        values = @{
            @"type": @"premium",
            @"catalogue": @"premium",
            @"product": @"premium",
            @"name": @"Spotify Premium",
            @"player-license": @"premium",
            @"player-license-v2": @"premium",
            @"financial-product": @"pr:premium,tc:0",
            @"ads": @"0",
            @"ab-ad-player-targeting": @"0",
            @"allow-advertising-id-transmission": @"0",
            @"restrict-advertising-id-transmission": @"1",
            @"audio-ad-frequency": @"0",
            @"video-ad-frequency": @"0",
            @"ad-formats": @"",
            @"on-demand": @"1",
            @"unrestricted": @"1",
            @"shuffle-eligible": @"1",
            @"social-connect": @"1",
            @"tracks-in-collection-enabled": @"1",
            @"is-eligible-premium-unboxing": @"1",
            @"can_use_superbird": @"1",
            @"enable-crossfade-product-state": @"1",
            @"enable-gapless-product-state": @"1",
            @"loudness-levels": @"1:-5.0,0.0,3.0:-2.0",
            @"mixing-tools": @"EDIT",
            @"supports_playlist_mixing": @"1",
            @"your-library-tags": @"1",
            @"libspotify": @"1",
            @"mobile": @"1",
            @"manager": @"1",
            @"nft-disabled": @"1",
            @"streaming-rules": @"",
            @"previous-streaming-rules": @"",
            @"high-bitrate": @"1",
            @"shuffle": @"0",
            @"shuffle-mode": @"0",
            @"pick-and-shuffle": @"0",
            @"subscription-enddate": yearOn,
            @"product-expiry": yearOn,
            @"trial-ends-at": @"9999999999",
            @"current-period-end": @"9999999999",
            @"premium-promotion-eligible": @"0",
            @"payments-initial-campaign": @"default",
            @"forced_logout": @"",
            @"forced_logout_abroad_since": @"",
            @"force_logout": @"",
            @"logout_required": @"0",
            @"session_invalidated": @"0",
        };
    });
    return values;
}

NSString *SGPremiumProductStateValue(NSString *key) {
    if (![key isKindOfClass:NSString.class]) return nil;
    return SGPremiumProductStateValues()[key];
}

// Attributes that would have the client validate the state against the server, or offer a trial.
static NSString *const strippedAttributes[] = {
    @"payment-state", @"last-premium-activation-date", @"on-demand-trial", @"on-demand-trial-in-progress",
    @"smart-shuffle", @"at-signal", @"feature-set-id-masked", @"strider-key", @"is-eligible-for-trial",
    @"is-eligible-for-upsell", @"upsell-state", @"ad-session-persistence", @"ad-formats-preroll-video",
};

static BOOL stripped(NSString *key) {
    if ([key hasPrefix:@"is-premium-eligible"]) return YES;
    for (size_t i = 0; i < sizeof(strippedAttributes) / sizeof(strippedAttributes[0]); i++) {
        if ([key isEqualToString:strippedAttributes[i]]) return YES;
    }
    return NO;
}

static SGPBField *attributeEntry(NSString *key, id value) {
    SGPBField *attribute = [value isKindOfClass:NSString.class] ? SGPBString(4, value) : SGPBVarint(2, [value boolValue]);
    return SGPBBytes(1, SGPBSerialize(@[SGPBString(1, key), SGPBBytes(2, SGPBSerialize(@[attribute]))]));
}

// Records the raw server account attributes before the Spoof Premium rewrite for the diagnostics page.
static void captureRawAccountAttributes(NSArray<SGPBField *> *fields) {
    NSMutableDictionary<NSString *, NSString *> *raw = [NSMutableDictionary dictionary];
    for (SGPBField *field in fields) {
        if (field.number != 1 || field.wire != 2) continue;
        NSArray<SGPBField *> *entry = SGPBParse(field.payload);
        NSString *key = SGPBText(SGPBFirst(entry, 1));
        if (![key isKindOfClass:NSString.class]) continue;
        if (![key isEqualToString:@"type"] && ![key isEqualToString:@"product"]
            && ![key isEqualToString:@"catalogue"] && ![key isEqualToString:@"ads"]) continue;
        SGPBField *wrapped = SGPBFirst(entry, 2);
        NSArray<SGPBField *> *attribute = wrapped.wire == 2 ? SGPBParse(wrapped.payload) : nil;
        SGPBField *string = SGPBFirst(attribute, 4), *boolean = SGPBFirst(attribute, 2);
        if (string.wire == 2) raw[key] = SGPBText(string) ?: @"";
        else if (boolean.wire == 0) raw[key] = boolean.varint ? @"1" : @"0";
    }
    if (raw.count) SGAccountDiagCaptureRawAccount(raw[@"product"], raw[@"catalogue"], raw[@"type"], raw[@"ads"]);
}

static NSData *patchAttributes(NSData *response) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(response);
    if (!fields) return nil;
    captureRawAccountAttributes(fields);
    NSDictionary<NSString *, id> *forced = forcedAttributes();
    NSMutableArray<SGPBField *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (SGPBField *field in fields) {
        NSString *key = field.number == 1 && field.wire == 2 ? SGPBText(SGPBFirst(SGPBParse(field.payload), 1)) : nil;
        if (!key || (!forced[key] && !stripped(key))) {
            [out addObject:field];
            continue;
        }
        if (!forced[key]) continue;
        [seen addObject:key];
        [out addObject:attributeEntry(key, forced[key])];
    }
    for (NSString *key in forced) {
        if (![seen containsObject:key]) [out addObject:attributeEntry(key, forced[key])];
    }
    // EeveeSpotifyReincarnated's local playlist download: claim offline when the account reply has no offline
    // attribute of its own. An existing value (including the Pixie companion's own rewrite) is left untouched.
    if (SGEnabled(SGKeyLocalPlaylistDownload)) {
        BOOL hasOffline = NO;
        for (SGPBField *field in out) {
            NSArray<SGPBField *> *map = field.number == 1 && field.wire == 2 ? SGPBParse(field.payload) : nil;
            if ([SGPBText(SGPBFirst(map, 1)) isEqualToString:@"offline"]) { hasOffline = YES; break; }
        }
        if (!hasOffline) [out addObject:attributeEntry(@"offline", @YES)];
    }
    return SGPBSerialize(out);
}

#pragma mark - remote config

typedef NS_ENUM(NSInteger, SGRuleKind) { SGRuleRemove, SGRuleSet, SGRuleForce, SGRuleEnum };
// A NULL scope or name matches any. Set changes a value that is there, Force adds it when it is not.
typedef struct { const char *scope, *name; SGRuleKind kind; BOOL on; const char *text; } SGRule;

static const SGRule rules[] = {
    // The ios-feature-settings flags only draw the rows; the player core gates each on its own scope.
    {"ios-feature-settings", "crossfade_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-settings", "automix_enabled", SGRuleForce, YES, NULL},
    {"core-playback-setup", "crossfade_enabled", SGRuleForce, YES, NULL},
    {"core-automix", "automix_enabled", SGRuleForce, YES, NULL},
    // The player core's own ad machinery. A Free account's config leaves these out, so the core runs its defaults; a
    // Premium account's sets both off (compared on 2026-10-09: the other core-ads values are the same for both).
    {"core-ads", "enable_state_fetch_system", SGRuleForce, NO, NULL},
    {"core-ad-detection", "use_ad_placements_beta", SGRuleForce, NO, NULL},
    // The Settings page and the core each choose between the old audio.crossfade prefs and the account's Playback
    // Settings. Both are kept on the old prefs, which the Settings page and AutoMix write; with the core's flag on, the
    // core reads the account's settings and every write misses (issue #62).
    {"ios-feature-settings", "use_playback_settings_crossfade", SGRuleForce, NO, NULL},
    {"ios-feature-settings", "use_playback_settings_gapless", SGRuleForce, NO, NULL},
    {"playback-settings", "use_playback_settings_crossfade", SGRuleForce, NO, NULL},
    {"playback-settings", "use_playback_settings_gapless", SGRuleForce, NO, NULL},
    {NULL, "enable_common_capping", SGRuleRemove, NO, NULL},
    {NULL, "enable_pns_common_capping", SGRuleRemove, NO, NULL},
    {NULL, "enable_pick_and_shuffle_common_capping", SGRuleRemove, NO, NULL},
    {NULL, "enable_pick_and_shuffle_dynamic_cap", SGRuleRemove, NO, NULL},
    {NULL, "pick_and_shuffle_timecap", SGRuleRemove, NO, NULL},
    {"ios-feature-queue", NULL, SGRuleRemove, NO, NULL},
    {NULL, "enable_free_on_demand_experiment", SGRuleRemove, NO, NULL},
    {NULL, "enable_free_on_demand_context_menu_experiment", SGRuleRemove, NO, NULL},
    {NULL, "enable_mft_plus_queue", SGRuleRemove, NO, NULL},
    {NULL, "enable_mft_plus_extended_queue", SGRuleRemove, NO, NULL},
    {NULL, "enable_playback_timeout_service", SGRuleSet, NO, NULL},
    {NULL, "enable_playback_timeout_error_ui", SGRuleSet, NO, NULL},
    {NULL, "playback_timeout_action", SGRuleEnum, NO, "Nothing"},
    {NULL, "is_remove_from_queue_enabled_for_mft_plus", SGRuleRemove, NO, NULL},
    {NULL, "is_reordering_for_mft_plus_allowed", SGRuleRemove, NO, NULL},
    {NULL, "ads", SGRuleSet, NO, NULL},
    {NULL, "ad_metadata", SGRuleRemove, NO, NULL},
    {NULL, "ad_slots", SGRuleRemove, NO, NULL},
    {NULL, "enable_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_audio_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_display_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_video_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_premium_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_upsell", SGRuleSet, NO, NULL},
    {NULL, "show_upsell", SGRuleSet, NO, NULL},
    {NULL, "show_premium_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_campaigns", SGRuleSet, NO, NULL},
    {NULL, "enable_promotions", SGRuleSet, NO, NULL},
    {NULL, "enable_search_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_search_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_search_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_search_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_search_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_search_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_search_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_home_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_home_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_home_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_home_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_home_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_home_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_home_upsell", SGRuleSet, NO, NULL},
    {"ios-feature-shuffletoggleupsell", "is_enabled_pt2", SGRuleForce, NO, NULL},
    {"ios-feature-shuffletoggleupsell", "linear_upsell_new_style_experiment_enabled", SGRuleForce, NO, NULL},
    {"ios-feature-shuffletoggleupsell", "play_modes_upsell_new_style_experiment_enabled", SGRuleForce, NO, NULL},
    {"ios-jam-freeusershuffleupsellsheetpage-impl", "free_user_shuffle_upsell_sheet_enabled", SGRuleForce, NO, NULL},
    {"ios-jam-freeuserskipupsellpage-impl", "free_user_skip_upsell_sheet_enabled", SGRuleForce, NO, NULL},
    {"ios-jam-freehostedjamsupsell-impl", "free_hosted_jams_upsell_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-contextualupsellpremiumpromo-impl", "is_promo_cta_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-contextualupsellpremiumpromo-impl", "show_time_cap_upsell_with_premium_badge", SGRuleForce, NO, NULL},
    {"ios-reinventfree-controllerui-impl", "enable_video_time_cap_upsell", SGRuleForce, NO, NULL},
    {"ios-reinventfree-controllerui-impl", "enable_video_time_cap_upsell_on_search", SGRuleForce, NO, NULL},
    {"ios-reinventfree-timecappivot-impl", "music_video_upsell_enabled", SGRuleForce, NO, NULL},
    {"ios-settings-mediaqualitypageplugin-impl", "is_gbb_upsell_enabled", SGRuleForce, NO, NULL},
    {"ios-settings-mediaqualitypageplugin-impl", "should_show_pigeon_upsell", SGRuleForce, NO, NULL},
    {"ios-system-listeningparties", "preview_ended_upsell_enabled", SGRuleForce, NO, NULL},
    // Native lyrics block gate (EeveeSpotifyReincarnated 7.6.0): let the repository fetch lyrics when server
    // metadata says a track has none, so our lyrics sources can still supply them.
    {"ios-feature-lyrics", "enable_has_lyrics_check_bypass", SGRuleForce, YES, NULL},
    // Lyrics sharing (EeveeSpotifyReincarnated): keep Spotify's own native share available under Premium.
    {"ios-feature-lyrics", "enable_lyrics_share", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "lyrics_share_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "enable_lyrics_sharing", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "is_lyrics_share_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "lyrics_shareable", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "enable_share_link_preview_uploads", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "enable_sharing_v2", SGRuleForce, YES, NULL},
    {NULL, "enable_lyrics_share", SGRuleForce, YES, NULL},
    {NULL, "lyrics_share_enabled", SGRuleForce, YES, NULL},
    {NULL, "enable_lyrics_sharing", SGRuleForce, YES, NULL},
    {NULL, "is_lyrics_share_enabled", SGRuleForce, YES, NULL},
    {NULL, "lyrics_shareable", SGRuleForce, YES, NULL},
    {NULL, "enable_share_link_preview_uploads", SGRuleForce, YES, NULL},
    {NULL, "enable_sharing_v2", SGRuleForce, YES, NULL},
    {NULL, "enable_now_playing_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_now_playing_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_artist_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_playlist_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_album_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_album_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_album_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_album_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_album_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_album_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_album_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_library_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_library_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_library_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_library_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_library_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_library_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_library_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_audiobook_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_banner_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_banner_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_podcast_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_content", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_playlists", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_sessions", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_stories", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_videos", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artist", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artists", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_album", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_albums", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_track", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_tracks", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_show", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_shows", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_episode", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_episodes", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobook", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobooks", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcast", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcasts", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_results", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_now_playing", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_now_playing_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_now_playing_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artist_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artist_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_playlist_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_playlist_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_album_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_album_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_library_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_library_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobook_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobook_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcast_banner", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcast_banners", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_now_playing_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_now_playing_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artist_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_artist_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_playlist_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_playlist_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_album_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_album_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_library_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_library_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobook_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_audiobook_sponsored_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcast_sponsored_ad", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_podcast_sponsored_ads", SGRuleSet, NO, NULL},
    {"ios-ad-on-app-open", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-adonappopen", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-adonappopen", "enabled", SGRuleSet, NO, NULL},
    {"ios-feature-adonappopen", "background_refresh_frequency_seconds", SGRuleSet, NO, NULL},
    {NULL, "is_ad_on_app_open_enabled", SGRuleSet, NO, NULL},
    {NULL, "ad_on_app_open_enabled", SGRuleSet, NO, NULL},
    {NULL, "adonappopen_enabled", SGRuleSet, NO, NULL},
    {"marquee", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-marquee", NULL, SGRuleRemove, NO, NULL},
    {"leavebehindadsbase", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-leavebehindadsbase", NULL, SGRuleRemove, NO, NULL},
    {"ios-nowplaying-scroll-impl", "unified_leavebehind_npv_scroll_music_enabled", SGRuleForce, NO, NULL},
    {"ios-nowplaying-scroll-impl", "unified_leavebehind_npv_scroll_podcast_enabled", SGRuleForce, NO, NULL},
    {"ios-feature-embeddedplaylist", "use_unified_leavebehind_fetch", SGRuleForce, NO, NULL},
    {"ios-adsnowplaying-embeddednpv-impl", "foreground_enabled", SGRuleForce, NO, NULL},
    {"ios-adsnowplaying-embeddednpv-impl", "music_track_change_enabled", SGRuleForce, NO, NULL},
    {"ios-adsnowplaying-embeddednpv-impl", "enable_ads_on_podcast", SGRuleForce, NO, NULL},
    {"ios-feature-instreamads", NULL, SGRuleRemove, NO, NULL},
    {"ios-adsembedded-embeddedctaelements-impl", NULL, SGRuleRemove, NO, NULL},
    {"ios-adsnowplaying-embeddednpv-impl", NULL, SGRuleRemove, NO, NULL},
    {"ios-adsplatform-elementimpl", NULL, SGRuleRemove, NO, NULL},
    {"ios-system-adssponsoredcontext", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-adsbase", "enable_ads_connect_state_observer", SGRuleSet, NO, NULL},
    {"ios-feature-adsbase", "enable_minimal_preroll_management", SGRuleSet, NO, NULL},
    {"ios-feature-adsbase", "enable_swift_ads_base_movement_logger", SGRuleSet, NO, NULL},
    {"ios-feature-adsswift", NULL, SGRuleRemove, NO, NULL},
    {"ios-feature-adsnowplayingui", "embedded_npv_video_show_with_canvas", SGRuleForce, NO, NULL},
    {"ios-feature-adssponsoredcontext", "sponsored_context_mismatch_aderror_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-adssponsoredcontext", "sponsored_playlist_v2_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-adssponsoredcontextnpbattachment", "sponsored_npb_slot_fetch_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-adsidentitytracking", NULL, SGRuleRemove, NO, NULL},
    {NULL, "enable_popups", SGRuleSet, NO, NULL},
    {NULL, "enable_leave_behind_ads_card_element", SGRuleSet, NO, NULL},
    {NULL, "music_npv_leavebehinds_enabled", SGRuleSet, NO, NULL},
    {NULL, "enable_ads_on_podcast", SGRuleSet, NO, NULL},
    {NULL, "enable_display_element", SGRuleSet, NO, NULL},
    {NULL, "enable_video_element", SGRuleSet, NO, NULL},
    {NULL, "is_promo_cta_enabled", SGRuleSet, NO, NULL},
    {NULL, "show_time_cap_upsell_with_premium_badge", SGRuleSet, NO, NULL},
    {NULL, "enable_video_time_cap_upsell", SGRuleSet, NO, NULL},
    {NULL, "enable_video_time_cap_upsell_on_search", SGRuleSet, NO, NULL},
    {NULL, "music_video_upsell_enabled", SGRuleSet, NO, NULL},
    {NULL, "is_gbb_upsell_enabled", SGRuleSet, NO, NULL},
    {NULL, "should_show_pigeon_upsell", SGRuleSet, NO, NULL},
    {NULL, "disable_suggested_tracks_upsell", SGRuleSet, YES, NULL},
    {NULL, "is_enabled_pt2", SGRuleSet, NO, NULL},
    {NULL, "show_skip_button_during_skippable_ads", SGRuleSet, YES, NULL},
    {NULL, "sponsored_playlist_v2_header_dismissible", SGRuleSet, YES, NULL},
    {NULL, "use_mock_sponsorship_endpoint", SGRuleSet, NO, NULL},
    {NULL, "enable_popup", SGRuleSet, NO, NULL},
    {NULL, "show_popups", SGRuleSet, NO, NULL},
    {NULL, "show_popup", SGRuleSet, NO, NULL},
    {NULL, "enable_interstitials", SGRuleSet, NO, NULL},
    {NULL, "enable_interstitial", SGRuleSet, NO, NULL},
    {NULL, "enable_overlays", SGRuleSet, NO, NULL},
    {NULL, "enable_overlay", SGRuleSet, NO, NULL},
    {NULL, "enable_promotions_on_home", SGRuleSet, NO, NULL},
    {NULL, "enable_promotions_on_search", SGRuleSet, NO, NULL},
    {NULL, "enable_search_page_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_home_page_ads", SGRuleSet, NO, NULL},
    {NULL, "enable_billboard", SGRuleSet, NO, NULL},
    {NULL, "enable_billboards", SGRuleSet, NO, NULL},
    {NULL, "enable_audio_ads_player", SGRuleSet, NO, NULL},
    {NULL, "enable_display_ads_player", SGRuleSet, NO, NULL},
    {NULL, "enable_video_ads_player", SGRuleSet, NO, NULL},
    {NULL, "enable_audio_ads_player_v2", SGRuleSet, NO, NULL},
    {NULL, "enable_display_ads_player_v2", SGRuleSet, NO, NULL},
    {NULL, "enable_video_ads_player_v2", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_search_results_v2", SGRuleSet, NO, NULL},
    {NULL, "enable_sponsored_home_results_v2", SGRuleSet, NO, NULL},
    {"ios-feature-search", "prompted_playlist_merchandizing_enabled", SGRuleSet, NO, NULL},
    {NULL, "should_nova_scroll_use_scrollsita", SGRuleRemove, NO, NULL},
    {"ios-sociallistening-configuration-impl", "premium_gated_start_jam_buttons_enabled", SGRuleForce, YES, NULL},
    {"ios-endless-djmusic-impl", "is_premium_only", SGRuleForce, NO, NULL},
    {"core-player", "enable_standalone_seek_capping", SGRuleRemove, NO, NULL},
    // Free's "MFT+" rules on entity segments, multi-song content and the track page: off by default, on for Free.
    {"ios-entitysegments-impl", "mft_plus_entity_segments_disable_enabled", SGRuleForce, NO, NULL},
    {"ios-multisongcontent-configuration", "is_mft_rules_preserved_for_multi_song_content", SGRuleForce, NO, NULL},
    {"ios-freetier-freetiertrackpage-impl", "multi_song_track_reroute_enabled", SGRuleForce, NO, NULL},
    {"ios-jam-queueintegrationimpl", "enable_jam_capped_premium_queue_banner", SGRuleForce, NO, NULL},
    {"ios-jam-jam", "suppress_add_to_queue_snackbar_for_free_hosted_jams", SGRuleForce, NO, NULL},
    {"ios-sociallistening-configuration-impl", "free_user_enabled_to_host_in_person_jam", SGRuleForce, YES, NULL},
    // Premium's shuffle settings (smart shuffle can be turned off) and Reshuffle in the queue; Free gets none of them.
    {"core-player", "enable_shuffle_settings", SGRuleForce, YES, NULL},
    {"core-player", "enable_user_settings_can_disable_smart_shuffle", SGRuleForce, YES, NULL},
    {"core-player", "enable_reshuffle_signal", SGRuleForce, YES, NULL},
    {"ios-feature-queue", "is_reshuffle_enabled", SGRuleForce, YES, NULL},
    // Smart shuffle stays on in a Jam, as on Premium.
    {"ios-system-smartshuffle", "allow_smart_shuffle_in_jams", SGRuleForce, YES, NULL},
    {"core-player", "disable_smart_shuffle_when_in_jam", SGRuleForce, NO, NULL},
    // Music videos: the core plays them without its Premium check, and the player draws Switch to video.
    {"core-player", "enable_music_video_playback", SGRuleForce, YES, NULL},
    {"core-player", "enable_music_video_with_mft_improvements", SGRuleForce, YES, NULL},
    {"core-restrictions", "enable_music_video_premium_check", SGRuleForce, NO, NULL},
    {"ios-feature-nowplaying", "floating_music_videos_unit_enabled", SGRuleForce, YES, NULL},
    {"ios-musicvideos-relatedvideopage-impl", "npv_music_video_enabled", SGRuleForce, YES, NULL},
    // Missing upstream ad/upsell/queue rules & live 9.2.6 upsell/promo/trial flags.
    {"core-player", "enable_queue_expiration", SGRuleForce, NO, NULL},
    {"ios-feature-search", "social_proof_plays_in_search_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-search", "social_proof_playlist_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-search", "video_carousel_section_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-search", "watch_feed_section_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-nowplaying-modes", "video_first_skip_limit_upsell", SGRuleForce, NO, NULL},
    {"ios-feature-premium-destination-badge", "badge_enabled", SGRuleForce, NO, NULL},
    {"ios-account-common", "premium_plans_entry_point_row_enabled", SGRuleForce, NO, NULL},
    {"ios-account-common", "premium_referrals_settings_item_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-controllerui-impl", "route_search_upsell_to_track_selected", SGRuleForce, NO, NULL},
    {"ios-reinventfree-timecapupsellpage-impl", "track_selected_artwork_enabled", SGRuleForce, NO, NULL},
    {"ios-settings-rootpage-impl", "use_compact_upsell", SGRuleForce, NO, NULL},
    {"ios-feature-live", "campaign_promo_card_v2_enabled", SGRuleSet, NO, NULL},
    {"ios-home-evopage-impl", "sponsorship_label_enabled", SGRuleSet, NO, NULL},
    {"ios-recents-datasource-impl", "recents_sponsorship_label_enabled", SGRuleSet, NO, NULL},
    {"ios-feature-ondemandtrial", "enable_call_trials_facade", SGRuleSet, NO, NULL},
    {"ios-feature-contextualshuffle", "is_enabled_for_on_demand_trial", SGRuleSet, NO, NULL},
    // Live 9.2.6 ad/upsell/promo flags that survived the cohort scan (or were only cleared by Hide upsells).
    {"ios-feature-nowplaying-modes", "video_first_shuffle_upsell_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-contextualupsellpremiumpromo-impl", "is_promo_checkout_link_enabled", SGRuleForce, NO, NULL},
    {"ios-nowplaying-scroll-impl", "membership_upsell_banner_in_about_card_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-timecapupsellpage-impl", "migrate_skip_next_upsell", SGRuleForce, NO, NULL},
    {"ios-feature-freeondemand", "migrate_download_upsell", SGRuleForce, NO, NULL},
    {"ios-system-available-plans-page", "checkout_linkout_enabled", SGRuleForce, NO, NULL},
    {"ios-system-available-plans-page", "checkout_linkout_in_external_browser", SGRuleForce, NO, NULL},
    {"ios-premiumvalue", "enable_premium_value", SGRuleForce, NO, NULL},
    {"ios-premiumvalue", "enable_premium_value_search", SGRuleForce, NO, NULL},
    {"ios-home-evopage-impl", "enable_video_promo_recsplanation_header_in_main_feed", SGRuleForce, NO, NULL},
    {"ios-home-evopage-impl", "video_brand_ads_tagline_and_logo_enabled", SGRuleForce, NO, NULL},
    {"ios-feature-gatedcontent", "npv_paid_podcast_banner_enabled", SGRuleForce, NO, NULL},
    {"ios-feature-adsbase", "enable_ads_connect_state_observer", SGRuleForce, NO, NULL},
    {"ios-feature-adsbase", "enable_minimal_preroll_management", SGRuleForce, NO, NULL},
    {"ios-feature-nowplaying", "keep_fullscreen_during_video_ads", SGRuleForce, NO, NULL},
    {"ios-feature-adssponsoredcontext", "enable_sponsored_playlist_horizontal_video", SGRuleForce, NO, NULL},
    {"ios-jam-adsdisclaimersheetpage-impl", "ads_disclaimer_sheet_enabled", SGRuleForce, NO, NULL},
    {"ios-reinventfree-adunlockeligibility-impl", "ad_unlocked_on_demand_enabled", SGRuleForce, NO, NULL},
    {"ios-multisongcontent-configuration", "is_shuffle_upsell_enabled_for_multi_song_tracks", SGRuleForce, NO, NULL},
    {"ios-multisongcontent-configuration", "is_skip_limit_upsell_enabled_for_multi_song_tracks", SGRuleForce, NO, NULL},
    // Verified 9.2.6 client feature unlocks: SongDNA suite.
    {"ios-songdna-featureproperties", "is_song_dna_enabled", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "is_contributor_sheet_enabled", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "enable_sample_chain", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "enable_search", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "enable_auto_create_playlist", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "enable_go_to_blend_playlist", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "enable_go_to_covers_playlist", SGRuleForce, YES, NULL},
    {"ios-songdna-featureproperties", "sharing_enabled", SGRuleForce, YES, NULL},
    {"ios-lyrics-credits", "songdna_chip_enabled", SGRuleForce, YES, NULL},
    {"ios-lyrics-credits", "songdna_credits_enabled", SGRuleForce, YES, NULL},
    {"ios-listuxplatformconsumers-songdnacoversplaylistplugins-impl", "covers_playlist_plugins_enabled", SGRuleForce, YES, NULL},
    // Verified 9.2.6 client feature unlocks: Music Videos UI.
    {"ios-creator-impl", "is_video_tab_enabled", SGRuleForce, YES, NULL},
    {"ios-creativeworkcommons-retrievalrow-impl", "track_video_indicator_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics-npvelements", "enable_music_videos_lyrics", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying-modes", "audio_switch_button_animated_for_music_videos", SGRuleForce, YES, NULL},
    {"ios-discovery-previewelement-impl", "full_length_music_video_and_tentpole_enabled", SGRuleForce, YES, NULL},
    // Verified 9.2.6 client feature unlocks: AutoMix / Mixing & Zephyr UI.
    {"ios-feature-nowplaying-elements", "mixing_play_button", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying", "mixing_transition_view_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-canvas", "mixing_transition_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-queue", "is_mixing_metadata_enabled", SGRuleForce, YES, NULL},
    {"ios-playlistcuration-mats", "automix_track_order_context_menu_enabled", SGRuleForce, YES, NULL},
    {"ios-zephyr", "enabled", SGRuleForce, YES, NULL},
    {"ios-zephyr", "sync_lyrics_enabled", SGRuleForce, YES, NULL},
    {"ios-zephyr", "track_context_menu_enabled", SGRuleForce, YES, NULL},
    // Verified 9.2.6 client feature unlocks: AI DJ interactivity.
    {"ios-endless-aidjinteractivity-impl", "enable_mic_permission_dialog_pause", SGRuleForce, YES, NULL},
    {"ios-endless-aidjinteractivityutilities", "enable_bluetooth_voice_input", SGRuleForce, YES, NULL},
    {"ios-endless-aidjinteractivitycontainerpage-impl", "enable_ack_commentary", SGRuleForce, YES, NULL},
    {"ios-endless-djmusic-impl", "enable_url_interceptor_for_dj_music", SGRuleForce, YES, NULL},
    {"ios-endless-djmusic-impl", "npv_dj_button_martini_enabled", SGRuleForce, YES, NULL},
    // Verified 9.2.6 client feature unlocks: Queue, Recents, Smart Shuffle & Downloads UI.
    {"ios-recents-page-impl", "swipe_to_queue_enabled", SGRuleForce, YES, NULL},
    {"ios-smartshuffle-npvscrollrecscard-impl", "npv_scroll_card_enabled", SGRuleForce, YES, NULL},
    {"ios-system-smartshuffle", "preserve_state_in_jams", SGRuleForce, YES, NULL},
    {"ios-feature-yourlibaryx", "download_center_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "lyrics_offline_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-lyrics", "lyrics_entry_point_enabled", SGRuleForce, YES, NULL},
    // Rest of the verified 9.2.6 client features from the account-state review: playlist mixing / Instant Mix,
    // extra music-video UI, and shuffle quality flags.
    {"ios-playlistmixing-createmenuitemimpl", "create_new_mixed_playlist_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-search", "instant_mix_section_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-search", "optimized_instant_mix_section_enabled", SGRuleForce, YES, NULL},
    {"core-connect-feature", "supports_playlist_mixing", SGRuleForce, YES, NULL},
    {"core-automix", "use_backend_auto_transition", SGRuleForce, YES, NULL},
    {"core-automix", "auto_transition_allow_octave_bpm_correction", SGRuleForce, YES, NULL},
    {"core-automix", "auto_transition_use_beats_hash_for_validation", SGRuleForce, YES, NULL},
    {"core-automix", "auto_transition_use_corrected_segment_bounds", SGRuleForce, YES, NULL},
    {"core-automix", "auto_transition_use_curve_overrides", SGRuleForce, YES, NULL},
    {"ios-feature-search", "track_videos_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-search", "video_interceptor_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-search", "video_indicator_track_enabled", SGRuleForce, YES, NULL},
    {"ios-subscriptionmanagement-videosettingspage-impl", "enable_music_videos_toggle", SGRuleForce, YES, NULL},
    {"ios-feature-lockscreen", "show_video_indicator_mv", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying", "video_interceptor", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying-elements", "video_interceptor_switcher", SGRuleForce, YES, NULL},
    {"ios-feature-readalong", "video_interceptor_enabled", SGRuleForce, YES, NULL},
    {"ios-creator-impl", "is_unmapped_music_videos_section_enabled", SGRuleForce, YES, NULL},
    {"core-player", "enable_artist_separation_shuffle_scorer", SGRuleForce, YES, NULL},
    {"core-player", "enable_artist_separation_shuffle_scorer_for_all", SGRuleForce, YES, NULL},
    {"core-player", "enable_shuffle_played_tracks_order", SGRuleForce, YES, NULL},
    {"core-player", "enable_shuffle_uri_deduplication", SGRuleForce, YES, NULL},
    {"ios-system-smartshuffle", "third_party_playlist_support", SGRuleForce, YES, NULL},
    {"ios-freeshuffle-recommendations-impl", "smart_shuffle_lens_enabled", SGRuleForce, YES, NULL},
    // Music video playback: interceptor, free-tier deeplink and artist video surfaces.
    {"ios-musicvideos-interceptor-impl", "play_command_interceptor_enabled", SGRuleForce, YES, NULL},
    {"ios-musicvideos-musicvideoplaylistimpl", "enable_interceptor_on_video_rows", SGRuleForce, YES, NULL},
    {"ios-feature-freetierartist", "music_video_deeplink_on_free_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-freetierartist", "music_video_deeplink_wait_for_current_track_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-freetierartist", "unmapped_music_video_deeplink_enabled", SGRuleForce, YES, NULL},
    {"ios-creator-impl", "is_categorized_video_list_enabled", SGRuleForce, YES, NULL},
    {"ios-creator-impl", "is_categorized_video_shelves_enabled", SGRuleForce, YES, NULL},
    {"ios-creator-impl", "is_hero_video_enabled", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying", "video_optionality_switch_button", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying", "keep_video_expanded_when_intercepted", SGRuleForce, YES, NULL},
    {"ios-feature-nowplaying-modes", "video_optionality_switch_button", SGRuleForce, YES, NULL},
    {"ios-feature-search", "tentpole_music_videos_enabled", SGRuleForce, YES, NULL},
};
static const size_t ruleCount = sizeof(rules) / sizeof(rules[0]);

static BOOL ruleMatches(const SGRule *rule, const char *scope, const char *name) {
    if (rule->scope && strcmp(scope, rule->scope) != 0) return NO;
    return !rule->name || strcmp(name, rule->name) == 0;
}

// A false BoolValue is an empty message, as protobuf writes it.
static NSData *boolValue(BOOL on) {
    return on ? SGPBSerialize(@[SGPBVarint(1, 1)]) : [NSData data];
}

static void setValue(NSMutableArray<SGPBField *> *value, SGPBField *replacement) {
    [value filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGPBField *field, NSDictionary *bindings) {
        return field.number < 3 || field.number > 5;
    }]];
    [value addObject:replacement];
}

// The configuration as the server sent it, one "scope.name = value" a line, in Caches/SpotiHoe/live-config.txt: what a
// Free account in this country is told, to set beside a Premium one when ads still play. Names and values only;
// replaced by each fetch.
static void keepLiveConfiguration(NSArray<SGPBField *> *fields) {
    static BOOL loggedCrossfadeFlag;
    NSString *crossfadeFlag = nil;
    NSMutableString *text = [NSMutableString string];
    for (SGPBField *field in fields) {
        NSArray<SGPBField *> *value = field.number == 3 && field.wire == 2 ? SGPBParse(field.payload) : nil;
        NSArray<SGPBField *> *parts = SGPBFirst(value, 1) ? SGPBParse(SGPBFirst(value, 1).payload) : nil;
        if (!parts) continue;
        NSString *shown = @"?";
        if (SGPBFirst(value, 3)) shown = SGPBFirst(SGPBParse(SGPBFirst(value, 3).payload), 1).varint ? @"true" : @"false";
        else if (SGPBFirst(value, 4)) shown = @(SGPBFirst(SGPBParse(SGPBFirst(value, 4).payload), 1).varint).stringValue;
        else if (SGPBFirst(value, 5)) shown = SGPBText(SGPBFirst(SGPBParse(SGPBFirst(value, 5).payload), 1)) ?: @"";
        NSString *scope = SGPBText(SGPBFirst(parts, 1)) ?: @"", *name = SGPBText(SGPBFirst(parts, 2)) ?: @"";
        if (!loggedCrossfadeFlag && [scope isEqualToString:@"playback-settings"] && [name isEqualToString:@"use_playback_settings_crossfade"]) crossfadeFlag = shown;
        [text appendFormat:@"%@.%@ = %@\n", scope, name, shown];
    }
    // The core flag behind issue #62, as the server sent it, once a launch; live-config.txt shows a fetch without it.
    if (crossfadeFlag) {
        loggedCrossfadeFlag = YES;
        SGLog(@"premium: server sent playback-settings.use_playback_settings_crossfade = %@", crossfadeFlag);
    }
    NSURL *folder = SGDataRoot(NSCachesDirectory);
    if (!folder) return;
    static NSString *lastWritten;
    static dispatch_once_t lockOnce;
    static NSLock *writeLock;
    dispatch_once(&lockOnce, ^{ writeLock = [NSLock new]; });
    [writeLock lock];
    BOOL changed = !lastWritten || ![lastWritten isEqualToString:text];
    if (changed) lastWritten = [text copy];
    [writeLock unlock];
    if (!changed) return;
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [text writeToURL:[folder URLByAppendingPathComponent:@"live-config.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

// Dynamic server cohort flags: any boolean ad/upsell/sponsored scope or name that is not a dismiss/skip
// helper is turned off (EeveeSpotifyReincarnated's isCohortAdOrUpsellFlag).
static BOOL cohortAdOrUpsell(NSString *scope, NSString *name) {
    NSString *lower = name.lowercaseString;
    if ([lower hasPrefix:@"disable_"] || [lower containsString:@"dismissible"] || [lower containsString:@"skip_button"]) return NO;
    static NSSet<NSString *> *tokens;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tokens = [NSSet setWithArray:@[@"ad", @"ads", @"adsbase", @"adsswift", @"adonappopen", @"instreamads",
            @"leavebehind", @"leavebehinds", @"leavebehindadsbase", @"marquee", @"upsell", @"upsells",
            @"sponsored", @"adssponsoredcontext", @"realtimead"]];
    });
    NSString *joined = [[NSString stringWithFormat:@"%@.%@", scope, name] lowercaseString];
    NSArray<NSString *> *words = [joined componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet];
    for (NSString *word in words) if ([tokens containsObject:word]) return YES;
    return NO;
}

static NSData *patchConfiguration(NSData *configuration) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(configuration);
    if (!fields) return nil;
    keepLiveConfiguration(fields);
    NSMutableArray<SGPBField *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *present = [NSMutableSet set];
    for (SGPBField *field in fields) {
        NSMutableArray<SGPBField *> *value = field.number == 3 && field.wire == 2 ? SGPBParse(field.payload) : nil;
        SGPBField *identifier = SGPBFirst(value, 1);
        NSArray<SGPBField *> *parts = identifier ? SGPBParse(identifier.payload) : nil;
        if (!parts) {
            [out addObject:field];
            continue;
        }
        NSString *scope = SGPBText(SGPBFirst(parts, 1)) ?: @"", *name = SGPBText(SGPBFirst(parts, 2)) ?: @"";
        const char *scopeC = scope.UTF8String ?: "", *nameC = name.UTF8String ?: "";
        BOOL removed = NO;
        for (size_t i = 0; i < ruleCount && !removed; i++) {
            if (!ruleMatches(&rules[i], scopeC, nameC)) continue;
            switch (rules[i].kind) {
                case SGRuleRemove: removed = YES; break;
                case SGRuleSet:
                    // Set changes a boolean that is there; a value of another kind (a count of seconds, say)
                    // under the same name is left as the server sent it rather than turned into a false.
                    if (SGPBFirst(value, 3)) setValue(value, SGPBBytes(3, boolValue(rules[i].on)));
                    break;
                case SGRuleForce: setValue(value, SGPBBytes(3, boolValue(rules[i].on))); break;
                case SGRuleEnum: setValue(value, SGPBBytes(5, SGPBSerialize(@[SGPBString(1, @(rules[i].text))]))); break;
            }
        }
        if (removed) continue;
        SGPBField *boolField = SGPBFirst(value, 3);
        NSArray<SGPBField *> *boolParts = boolField.wire == 2 ? SGPBParse(boolField.payload) : nil;
        if (SGPBFirst(boolParts, 1).wire == 0 && SGPBFirst(boolParts, 1).varint && cohortAdOrUpsell(scope, name))
            setValue(value, SGPBBytes(3, boolValue(NO)));
        [present addObject:[NSString stringWithFormat:@"%@.%@", scope, name]];
        field.payload = SGPBSerialize(value);
        [out addObject:field];
    }
    for (size_t i = 0; i < ruleCount; i++) {
        if (rules[i].kind != SGRuleForce || !rules[i].scope || !rules[i].name) continue;
        if ([present containsObject:[NSString stringWithFormat:@"%s.%s", rules[i].scope, rules[i].name]]) continue;
        NSData *identifier = SGPBSerialize(@[SGPBString(1, @(rules[i].scope)), SGPBString(2, @(rules[i].name))]);
        [out addObject:SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, identifier), SGPBBytes(3, boolValue(rules[i].on))]))];
    }
    return SGPBSerialize(out);
}

#pragma mark - the response

static NSData *patchUcs(NSData *ucs) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(ucs);
    if (!fields) return nil;
    SGPBField *resolve = SGPBFirst(fields, 1);
    if (resolve.wire == 2) {
        NSData *edited = SGPBEdit(resolve.payload, @[@1], ^NSData *(NSData *configuration) {
            return patchConfiguration(configuration);
        });
        if (edited) resolve.payload = edited;
    }
    SGPBField *attributes = SGPBFirst(fields, 3);
    if (!attributes) [fields addObject:(attributes = SGPBBytes(3, nil))];
    if (attributes.wire == 2) attributes.payload = patchAttributes(attributes.payload) ?: attributes.payload;
    return SGPBSerialize(fields);
}

NSData *SGPatchCustomize(NSData *body) {
    return SGPBEdit(body, @[@1], ^NSData *(NSData *ucs) { return patchUcs(ucs); });
}

NSData *SGPatchBootstrap(NSData *body) {
    return SGPBEdit(body, @[@2, @1, @1, @1], ^NSData *(NSData *ucs) { return patchUcs(ucs); });
}

NSData *SGPatchAccountAttributes(NSData *body) {
    for (SGPBField *field in SGPBParse(body)) {
        if (field.number == 1 && field.wire == 2 && SGPBText(SGPBFirst(SGPBParse(field.payload), 1)).length)
            return patchAttributes(body);
    }
    return nil;
}

NSData *SGPatchRemoteConfiguration(NSData *body) {
    return SGPBEdit(body, @[@1], ^NSData *(NSData *configuration) {
        return SGPBFirst(SGPBParse(configuration), 3).wire == 2 ? patchConfiguration(configuration) : nil;
    });
}

NSData *SGForceRemoteBool(NSData *body, NSString *scope, NSString *name) {
    return SGPBEdit(body, @[@1], ^NSData *(NSData *configuration) {
        NSMutableArray<SGPBField *> *fields = SGPBParse(configuration);
        if (!fields) return nil;
        BOOL found = NO;
        for (SGPBField *field in fields) {
            NSMutableArray<SGPBField *> *value = field.number == 3 && field.wire == 2 ? SGPBParse(field.payload) : nil;
            NSArray<SGPBField *> *parts = SGPBFirst(value, 1) ? SGPBParse(SGPBFirst(value, 1).payload) : nil;
            if (![SGPBText(SGPBFirst(parts, 1)) isEqualToString:scope] || ![SGPBText(SGPBFirst(parts, 2)) isEqualToString:name]) continue;
            setValue(value, SGPBBytes(3, boolValue(YES)));
            field.payload = SGPBSerialize(value);
            found = YES;
        }
        if (!found) {
            NSData *identifier = SGPBSerialize(@[SGPBString(1, scope), SGPBString(2, name)]);
            [fields addObject:SGPBBytes(3, SGPBSerialize(@[SGPBBytes(1, identifier), SGPBBytes(3, boolValue(YES))]))];
        }
        return SGPBSerialize(fields);
    });
}

#pragma mark - Premium plan surfaces

// Spotify's "Your plan" endpoints are not part of the account attributes. Left alone they keep drawing the
// Free plan and upsells after the product state has become Premium. Field numbers follow EeveeSpotify's
// PAM proto models (GPL-3.0): PremiumPlanRow 3 plan_name, 4 color_code, 18 plan_identifier; YourPremiumBadge
// 1 name, 2 version, 3 color_code; SpotifyPlan 1 subscription, 2 notice, 3 actions, with SubscriptionInfo
// 2 plan_variant, 3 plan_name, 4 plan_category, 5 color_code, 20 features and Feature 1 icon, 2 description,
// 4 color; Notice 1 message, 7 status.
static NSData *replaceStringFields(NSData *body, NSDictionary<NSNumber *, NSString *> *replacements) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(body);
    if (!fields) return nil;
    for (NSNumber *number in replacements) {
        uint32_t wanted = number.unsignedIntValue;
        [fields filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(SGPBField *field, NSDictionary *bindings) {
            return field.number != wanted;
        }]];
        [fields addObject:SGPBString(wanted, replacements[number])];
    }
    return SGPBSerialize(fields);
}

static NSString *planSurfaceName(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    // Matches Shared/PlanLabel/PlanLabel.h (SGPlanLabelModeCustom == 1).
    if ([defaults integerForKey:@"spotihoe.planLabel.mode"] == 1) {
        NSString *custom = [defaults stringForKey:@"spotihoe.planLabel.text"];
        if ([custom isKindOfClass:NSString.class]) {
            custom = [custom stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (custom.length) return custom;
        }
    }
    return @"Taurus";
}

static NSString *planSurfaceColorHex(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults integerForKey:@"spotihoe.planLabel.mode"] == 1) {
        NSNumber *rgb = [defaults objectForKey:@"spotihoe.planLabel.color"];
        if ([rgb isKindOfClass:NSNumber.class] && rgb.integerValue >= 0 && rgb.integerValue <= 0xFFFFFF) {
            return [NSString stringWithFormat:@"#%06lX", (long)rgb.integerValue];
        }
    }
    return @"#1ED760";
}

NSData *SGPatchPremiumPlanRow(NSData *body) {
    NSString *name = planSurfaceName();
    return replaceStringFields(body, @{
        @3: name,
        @4: planSurfaceColorHex(),
        @18: name,
    });
}

NSData *SGPatchPremiumBadge(NSData *body) {
    (void)body;
    return SGPBSerialize(@[SGPBString(1, planSurfaceName()), SGPBVarint(2, 2), SGPBString(3, planSurfaceColorHex())]);
}

static NSData *planFeature(NSString *text) {
    return SGPBSerialize(@[SGPBVarint(1, 1), SGPBString(2, text), SGPBString(4, planSurfaceColorHex())]);
}

NSData *SGPatchPlanOverview(NSData *body) {
    (void)body;
    NSString *name = planSurfaceName();
    NSString *color = planSurfaceColorHex();
    NSData *subscription = SGPBSerialize(@[
        SGPBVarint(2, 2),
        SGPBString(3, name),
        SGPBString(4, name),
        SGPBString(5, color),
        SGPBBytes(20, planFeature(@"Ad-free music listening")),
        SGPBBytes(20, planFeature(@"Play songs in any order")),
        SGPBBytes(20, planFeature(@"Organize your listening queue")),
    ]);
    NSData *notice = SGPBSerialize(@[
        SGPBString(1, [NSString stringWithFormat:@"%@ applies patches to unlock certain Premium features. It's free.", name]),
        SGPBVarint(7, 2),
    ]);
    return SGPBSerialize(@[SGPBBytes(1, subscription), SGPBBytes(2, notice)]);
}
