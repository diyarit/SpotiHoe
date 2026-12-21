#import "Core/SGCore.h"
#import "Core/SGDataRoot.h"
#import "Settings/SGPageStyle.h"
#import "About.h"
#import "App/Onboarding/Onboarding.h"
#import "App/Pages.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/AutoMix/AutoMix.h"
#import "Shared/Flags/Flags.h"
#import "Shared/Navigation/Links.h"
#import "Shared/Lossless/LosslessQuality.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/WireGuard/SGWGCredentials.h"
#if SG_WIREGUARD
#import "Shared/WireGuard/SGWGCore.h"
#endif

// Every key of the mod's is under one prefix, so a reset is a sweep of the defaults with the stock
// marker of SGPrefs.h left behind; the hooks read them at launch, so it ends in a restart.
static void resetAll(void) {
    // Spotify's own settings that AutoMix and Lossless changed go back first, while the keys that hold them are there.
    SGAutoMixApply(NO);
    SGLosslessLowerQuality(NO);
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSUInteger removed = 0;
    for (NSString *key in [store persistentDomainForName:NSBundle.mainBundle.bundleIdentifier].allKeys) {
        if (![key hasPrefix:@"spotihoe."]) continue;
        [store removeObjectForKey:key];
        removed++;
    }
    [store setBool:YES forKey:SGKeyStock];
    SGLog(@"reset: removed %lu keys", (unsigned long)removed);
    SGRestartSpotify();
}

static void confirmReset(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.reset.alert.title", @"Reset all settings?")
                                                                  message:SGL(@"settings.mod.reset.alert.message", @"Every switch and lyrics source turns off, flag overrides and the tab bar layout are cleared, and Spotify restarts as it came, with the mod doing nothing until asked. Spotify settings changed by AutoMix and Lossless are restored.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.reset.action.reset_and_restart", @"Reset and restart") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) { resetAll(); }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

// Reset all leaves the Keychain alone, so a key outlives a reset; this takes every item SpotiHoe keeps there,
// by each service's own name, and keeps the settings.
static void confirmClearKeychain(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.keychain.alert.title", @"Clear Keychain?")
                                                                  message:SGL(@"settings.mod.keychain.alert.message", @"Removes lyrics and translation keys, the Deezer ARL, and the WireGuard profile and proxy credentials. WireGuard and proxy settings are cleared. Spotify restarts if either connection is active.")
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.keychain.action.clear", @"Clear Keychain") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        // Every service is asked even after one refuses, so a locked Keychain leaves as little as possible behind.
        BOOL cleared = YES;
        cleared &= SGGeminiForgetKey();
        cleared &= SGClaudeForgetKey();
        cleared &= SGOpenAIForgetKeys();
        cleared &= SGDeepLForgetKey();
        cleared &= SGSpicyLyricsForgetKey();
        cleared &= SGDeezerForgetKey();
        BOOL networkCleared = SGWGForgetAllCredentials();
        cleared &= networkCleared;
        BOOL restart = NO;
#if SG_WIREGUARD
        restart = networkCleared && SGWGActiveThisLaunch();
#endif
        // The translators' rows, their pages and the lyrics menu follow this notification, as their own
        // Remove does. The lyrics sources read their key at each ask; their rows and the lyrics view hear
        // the sources' own change, so the track playing is announced reloaded and builds its lines again.
        SGLyricsTranslationServiceSettingsChanged();
        NSString *playing = SGKaraokePlayingTrack();
        if (playing.length) [NSNotificationCenter.defaultCenter postNotificationName:SGLyricsDidReloadNotification object:playing];
        if (cleared) {
            SGLog(@"reset: keychain cleared");
            if (restart) SGRestartSpotify();
            return;
        }
        SGLog(@"reset: keychain not cleared, the Keychain refused a delete");
        UIAlertController *failed = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.keychain.failed.title", @"Keychain not cleared")
                                                                        message:SGL(@"settings.mod.keychain.failed.message", @"The Keychain could not remove every key, so some are still stored on this iPhone. Please try again.")
                                                                 preferredStyle:UIAlertControllerStyleAlert];
        [failed addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
            if (restart) SGRestartSpotify();
        }]];
        SGPresentDark(failed);
        [SGTopController() presentViewController:failed animated:YES completion:nil];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
    SGPresentDark(alert);
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void showStorageAction(SGModPage *page, NSString *title) {
    [page revealRowTitled:title];
    SGShowPage(SGTopController(), page);
}

static NSString *artistLogoUsage(void) {
    NSUInteger count;
    uint64_t bytes;
    return SGArtistLogosUsage(&count, &bytes, NULL) ?
        [NSString stringWithFormat:SGL(@"settings.mod.storage.logos.usage", @"Artists: %lu · %@"), (unsigned long)count,
            [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]] :
        SGL(@"settings.artist.logo.unavailable", @"Custom logo storage is unavailable.");
}
static NSString *clearArtistLogos(void) {
    switch (SGArtistLogosRemoveAll(NULL)) {
        case SGArtistLogoClearNotCommitted: return SGL(@"settings.mod.storage.logos.failed", @"Custom logos could not be removed. Your choices are unchanged.");
        case SGArtistLogoClearCleanupIncomplete: return SGL(@"settings.mod.storage.logos.incomplete", @"Your logo choices were removed, but some files remain. Use Remove all again to finish cleanup.");
        case SGArtistLogoClearComplete: return SGL(@"settings.mod.storage.logos.complete", @"All custom artist logos were removed.");
    }
}
static SGModRow *artistLogoStorage(void) {
    NSString *title = SGL(@"settings.mod.storage.logos", @"Custom artist logos");
    __block NSString *size;
    __block NSUInteger measurement = 0;
    void (^measure)(void) = ^{
        NSUInteger generation = ++measurement;
        size = SGL(@"settings.artwork_clear.calculating", @"Calculating…");
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSString *value = artistLogoUsage();
            dispatch_async(dispatch_get_main_queue(), ^{ if (measurement == generation) size = value; });
        });
    };
    return SGStatActionRow(title, nil, ^NSString *{ if (!size) measure(); return size; }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.mod.storage.logos.confirm", @"Remove all custom artist logos? Artists will use their automatic logo or name again.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.covers.remove", @"Remove all")
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    NSString *message = clearArtistLogos();
                    dispatch_async(dispatch_get_main_queue(), ^{
                        measure();
                        SGPresentInformation(SGTopController(), title, message);
                    });
                });
            }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
}

// Regenerable downloads under the app's cache root: motion clips, lock screen lyric clips, AutoEq corrections,
// the cached remote config and album counts. Settings, saved content and downloads elsewhere stay untouched.
static NSArray<NSString *> *cacheItems(void) {
    return @[@"Motion", @"Lyrics", @"AutoEq", @"live-config.txt", @"AlbumCounts.plist"];
}

static unsigned long long cacheBytes(void) {
    NSURL *root = SGDataRoot(NSCachesDirectory);
    if (!root) return 0;
    NSFileManager *files = NSFileManager.defaultManager;
    unsigned long long total = 0;
    for (NSString *name in cacheItems()) {
        NSURL *url = [root URLByAppendingPathComponent:name];
        BOOL directory = NO;
        if (![files fileExistsAtPath:url.path isDirectory:&directory]) continue;
        if (!directory) {
            total += [[files attributesOfItemAtPath:url.path error:NULL][NSFileSize] unsignedLongLongValue];
            continue;
        }
        NSDirectoryEnumerator *walk = [files enumeratorAtURL:url includingPropertiesForKeys:@[NSURLFileSizeKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
        for (NSURL *item in walk) {
            NSNumber *size = nil;
            if ([item getResourceValue:&size forKey:NSURLFileSizeKey error:NULL] && size) total += size.unsignedLongLongValue;
        }
    }
    return total;
}

static NSString *cacheSizeText(void) {
    unsigned long long bytes = cacheBytes();
    if (!bytes) return SGL(@"settings.mod.storage.cache.empty", @"Empty");
    return [NSByteCountFormatter stringFromByteCount:(long long)bytes countStyle:NSByteCountFormatterCountStyleFile];
}

static void clearCacheItems(void) {
    NSURL *root = SGDataRoot(NSCachesDirectory);
    if (!root) return;
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *name in cacheItems()) {
        NSURL *url = [root URLByAppendingPathComponent:name];
        if ([files fileExistsAtPath:url.path]) [files removeItemAtURL:url error:NULL];
    }
}

SGModPage *SGStoragePage(void) {
    NSString *title = SGL(@"settings.mod.storage.covers", @"Custom album covers");
    __block NSString *size;
    __block NSUInteger measurement = 0;
    void (^measure)(void) = ^{
        size = SGL(@"settings.artwork_clear.calculating", @"Calculating…");
        NSUInteger generation = ++measurement;
        SGAlbumCoverUsage(^(NSUInteger count, uint64_t bytes, NSError *error) {
            if (generation != measurement) return;
            size = error.localizedDescription ?: [NSString stringWithFormat:SGL(@"settings.mod.storage.covers.usage", @"Albums: %lu · %@"), (unsigned long)count,
                [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]];
        });
    };
    SGModRow *covers = SGStatActionRow(title, nil, ^NSString *{
        if (!size) measure();
        return size;
    }, ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
            message:SGL(@"settings.mod.storage.covers.confirm", @"Remove every album cover choice, including selected editions? Albums will use automatic artwork again.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.covers.remove", @"Remove all") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            NSError *error;
            if (!SGAlbumCoverRemoveAll(&error)) SGPresentInformation(SGTopController(), title, error.localizedDescription);
            measure();
        }]];
        SGPresentDark(alert);
        [SGTopController() presentViewController:alert animated:YES completion:nil];
    });
    SGModRow *cacheLimit = SGSwitchRow(SGL(@"settings.mod.storage.limit", @"Show cache size limit"), SGRestartNote, SGKeyShowCacheLimit);
    SGModRow *storage = SGActionRow(SGL(@"settings.mod.storage.open", @"Open Spotify storage settings"), nil, ^{
        SGOpenSpotifyURI([NSURL URLWithString:@"spotify:config:storage"]);
    });
    storage.searchIdentifier = @"action.spotifyStorage";
    SGModRow *lyrics = SGDeleteSavedLyricsRow(^{
        showStorageAction((SGModPage *)SGLyricsSettingsPage(), SGL(@"settings.lyrics.offline.delete", @"Delete saved lyrics"));
    });
    NSString *erase = SGL(@"settings.stats.action.erase", @"Erase listening history");
    SGModRow *history = SGActionRow(erase, nil, ^{
        showStorageAction((SGModPage *)SGListeningStatsPage(), erase);
    });
    __block NSString *cacheSize = nil;
    SGModRow *cache = SGStatActionRow(SGL(@"settings.mod.storage.cache.title", @"Cache"),
        SGL(@"settings.mod.storage.cache.subtitle", @"Downloaded artwork, lyric clips, AutoEq and config data"), ^NSString *{
            if (!cacheSize) cacheSize = cacheSizeText();
            return cacheSize;
        }, ^{
            NSString *shown = cacheSize ?: cacheSizeText();
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.storage.cache.confirm.title", @"Clear cache?")
                message:[NSString stringWithFormat:SGL(@"settings.mod.storage.cache.confirm.message", @"Removes %@ of downloaded artwork, lyric clips, AutoEq data and cached config. Settings, saved lyrics, covers, logos, translations and downloads are kept."), shown]
                preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.cancel", @"Cancel") style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:SGL(@"settings.mod.storage.cache.action.clear", @"Clear cache") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                clearCacheItems();
                cacheSize = cacheSizeText();
                SGPresentInformation(SGTopController(), SGL(@"settings.mod.storage.cache.cleared.title", @"Cache cleared"),
                    [NSString stringWithFormat:SGL(@"settings.mod.storage.cache.cleared.message", @"Removed %@."), shown]);
            }]];
            SGPresentDark(alert);
            [SGTopController() presentViewController:alert animated:YES completion:nil];
        });
    cache.symbol = @"externaldrive";
    return [[SGModPage alloc] initWithTitle:SGL(@"settings.mod.storage.title", @"Storage") intro:nil sections:@[
        SGNotedSection(@"Spotify", @[cacheLimit, storage],
            SGL(@"settings.mod.storage.footer", @"Spotify trims its cache to the size you choose and keeps your downloads. With a small cache, Pixie may need to download a streamed track before exporting it.")),
        SGSection(@"SpotiHoe", @[cache, SGSearchIdentified(SGArtworkCacheRow(), @"action.artwork.clear"), covers, artistLogoStorage(), lyrics,
            SGSavedTranslationsRow(), SGSearchIdentified(history, @"action.stats.history")]),
    ] footer:nil];
}

// Spotify's Wrapped story, through the app's own link dispatcher first and the system second; an account
// with no Wrapped live yet gets told how to reach the same route by hand (PwEevee's Wrapped route, GPL-3.0).
static void openWrapped(void) {
    NSURL *primary = [NSURL URLWithString:@"spotify:datastories:wrapped"];
    NSURL *native = [NSURL URLWithString:@"spotify:datastories:wrapped:native"];
    if (SGOpenSpotifyURI(primary) || SGOpenSpotifyURI(native)) return;
    UIAlertController *(^fallback)(void) = ^UIAlertController *{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.mod.wrapped.unavailable.title", @"Couldn't open Wrapped")
            message:SGL(@"settings.mod.wrapped.unavailable.message", @"Open Spotify's search and enter spotify:datastories:wrapped. If Wrapped is live for your account, the story opens directly.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
        return alert;
    };
    [UIApplication.sharedApplication openURL:primary options:@{} completionHandler:^(BOOL opened) {
        if (opened) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:native options:@{} completionHandler:^(BOOL nativeOpened) {
                if (nativeOpened) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIAlertController *alert = fallback();
                    SGPresentDark(alert);
                    [SGTopController() presentViewController:alert animated:YES completion:nil];
                });
            }];
        });
    }];
}

UIViewController *SGAboutPage(void) {
    __block __weak SGModPage *owner = nil;
    SGModRow *reset = SGWithSymbol(SGActionRow(SGL(@"settings.mod.reset.title", @"Reset all settings"), nil, ^{ confirmReset(); }), @"trash");
    reset.color = SGRed();
    // Reset all removes the settings; the keys live in the Keychain, which it leaves alone, so this takes them.
    SGModRow *clearKeys = SGWithSymbol(SGActionRow(SGL(@"settings.mod.keychain.title", @"Clear Keychain"), nil, ^{ confirmClearKeychain(); }), @"key");
    clearKeys.color = SGRed();
    NSString *spotify = SGSpotifyVersion();
    if ([SGSpotifyLikelyWorksVersions containsObject:spotify]) spotify = [spotify stringByAppendingString:SGL(@"settings.mod.spotify_version.likely_works", @", likely works")];
    else if (![SGSpotifySupportedVersions containsObject:spotify]) spotify = [NSString stringWithFormat:SGL(@"settings.mod.spotify_version.made_for", @"%@, made for %@"), spotify, SGSpotifyMadeFor];
    // The row reads out where the build stands and opens the changelog of everything newer than it.
    SGModRow *updates = SGPageRow(SGL(@"settings.mod.updates.title", @"Updates"), ^UIViewController *{ return SGUpdatePage(); });
    updates.value = ^NSString *{ return SGUpdateStatus(); };
    updates.searchIdentifier = @"page.mod.updates";
    NSMutableArray<SGModRow *> *links = [NSMutableArray array];
    if (SGRepoURL) [links addObject:SGWithSymbol(SGLinkRow(@"GitHub", nil, SGRepoURL), @"chevron.left.forwardslash.chevron.right")];
    [links addObjectsFromArray:@[
        SGWithSymbol(SGActionRow(SGL(@"settings.mod.wrapped.title", @"Spotify Wrapped"), SGL(@"settings.mod.wrapped.subtitle", @"Open your Wrapped story in Spotify"), ^{ openWrapped(); }), @"sparkles"),
        SGWithSymbol(SGPageRow(SGL(@"settings.mod.licenses.title", @"Licenses"), ^UIViewController *{ return SGLicensesPage(); }), @"doc.text"),
        SGWithSymbol(SGActionRow(SGL(@"settings.mod.tour.title", @"Welcome tour"), nil, ^{ SGShowOnboarding(); }), @"map"),
    ]];
    if (SGWhatsNewChanges().count) [links insertObject:SGWithSymbol(SGActionRow(SGL(@"settings.mod.whats_new.title", @"What's New"), nil, ^{ SGShowWhatsNew(); }), @"sparkles") atIndex:links.count - 1];
    NSMutableArray<SGModRow *> *build = [NSMutableArray arrayWithObjects:updates,
        SGStatRow(SGL(@"settings.mod.version.title", @"Version"), ^NSString *{ return @(SG_VERSION); }),
        SGStatRow(@"Spotify", ^NSString *{ return spotify; }), nil];
    SGModRow *signedUntil = SGSigningExpiryRow();
    if (signedUntil) [build addObject:signedUntil];
    SGModPage *page = [[SGModPage alloc] initWithTitle:SGL(@"settings.mod.title", @"Mod") intro:nil sections:@[
        SGSection(nil, build),
        SGSection(nil, links),
        SGSection(nil, @[SGSearchIdentified(SGPageRow(SGL(@"settings.mod.storage.title", @"Storage"), ^UIViewController *{ return SGStoragePage(); }), @"page.mod.storage")]),
        SGSection(nil, @[
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.export_settings.title", @"Export settings"), nil, ^{ SGExportSettings(); }), @"square.and.arrow.up"),
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.import_settings.title", @"Import settings"), nil, ^{ SGImportSettings(owner); }), @"square.and.arrow.down"),
        ]),
        SGSection(SGL(@"settings.mod.support", @"Support & diagnostics"), @[
            SGWithSymbol(SGActionRow(SGL(@"settings.mod.share_diagnostics.title", @"Share diagnostics"), SGL(@"settings.mod.share_diagnostics.subtitle", @"For a bug report: versions, ad counts, this launch's log and Spotify's config. Song names can show."),
                                   ^{ SGShareDiagnostics(owner); }), @"stethoscope"),
            SGWithNew(SGWithSymbol(SGPageRow(SGL(@"settings.mod.report.title", @"Report a problem"), ^UIViewController *{ return SGReportListPage(); }), @"exclamationmark.bubble"), @"reportProblem"),
            SGWithSymbol(SGPageRow(SGL(@"settings.mod.device_logs.title", @"Device logs"), ^UIViewController *{ return SGDeviceLogsPage(); }), @"list.bullet.rectangle"),
        ]),
        SGSection(nil, @[clearKeys, reset]),
    ] footer:nil];
    owner = page;
    return page;
}
