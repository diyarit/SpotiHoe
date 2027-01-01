// Host check for Core/SGPrefs.m's memo: a write applies to the next read, through the accessors or straight
// to NSUserDefaults, from this thread or another, and an unset key reads as its fallback.
#import <Foundation/Foundation.h>
#import <pthread.h>
#import "Core/SGPrefs.h"
#import "../harness-fail.h"

#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); exit(1); } } while (0)

static void runOnOtherThread(dispatch_block_t block) {
    pthread_t caller = pthread_self();
    __block BOOL offThread = NO;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        offThread = !pthread_equal(pthread_self(), caller);
        block();
        dispatch_semaphore_signal(done);
    });
    HARNESS_CHECK(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0);
    HARNESS_CHECK(offThread);
}

int main(void) {
    @autoreleasepool {
        for (NSString *key in @[@"spotihoe.driver.token", @"spotihoe.driver.token.rotated",
                                @"vitrine.private.driver.token.rotated",
                                @"spotihoe.musixmatch.token", @"spotihoe.motion.token",
                                @"spotihoe.redesign.lyrics.lineCorrections"])
            HARNESS_CHECK(SGPrivatePreferenceKey(key));
        HARNESS_CHECK(!SGPrivatePreferenceKey(@"spotihoe.redesign"));
        HARNESS_CHECK(!SGPrivatePreferenceKey(@"spotihoe.motion.sources"));

        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        NSString *flag = @"spotihoe.test.flag", *choice = @"spotihoe.test.int";
        for (NSString *key in @[flag, choice, SGKeyStock]) [store removeObjectForKey:key];

        CHECK(SGEnabled(flag) && !SGHidden(flag));
        CHECK(SGInt(choice, 7) == 7);
        SGSetEnabled(flag, NO);
        CHECK(!SGEnabled(flag));
        SGSetInt(choice, 3);
        CHECK(SGInt(choice, 7) == 3);

        [store setBool:YES forKey:flag];
        CHECK(SGHidden(flag));
        [store removeObjectForKey:flag];
        CHECK(SGEnabled(flag));
        [store setBool:YES forKey:SGKeyStock];
        CHECK(!SGEnabled(flag) && !SGFlag(flag, YES));
        [store removeObjectForKey:SGKeyStock];
        CHECK(SGEnabled(flag));

        // Warm unset key caches absence, never the caller's fallback or effective boolean.
        SGPrefsChanged();
        HARNESS_CHECK(!SGFlag(flag, NO));
        HARNESS_CHECK(SGFlag(flag, YES));
        SGPrefsChanged();
        HARNESS_CHECK(SGFlag(flag, YES));
        HARNESS_CHECK(!SGFlag(flag, NO));
        [store setBool:YES forKey:SGKeyStock];
        HARNESS_CHECK(!SGFlag(flag, NO));
        HARNESS_CHECK(!SGFlag(flag, YES));
        [store removeObjectForKey:SGKeyStock];
        HARNESS_CHECK(SGFlag(flag, YES));

        // Migration and cross-thread writes/removals are visible on the very first read after warm cache.
        NSString *fromKey = @"spotihoe.test.migrate.from", *toKey = @"spotihoe.test.migrate.to";
        [store removeObjectForKey:fromKey];
        [store removeObjectForKey:toKey];
        HARNESS_CHECK(SGFlag(toKey, YES));
        [store setBool:NO forKey:fromKey];
        SGMigrateKey(fromKey, toKey);
        HARNESS_CHECK(!SGFlag(toKey, YES));
        [store removeObjectForKey:fromKey];
        [store removeObjectForKey:toKey];

        // Recommended switches are on while unset, still respect an explicit off, and stay off after a stock reset.
        NSString *recommended = @"spotihoe.adblock.premium";
        [store removeObjectForKey:recommended];
        [store removeObjectForKey:SGKeyStock];
        SGPrefsChanged();
        HARNESS_CHECK(SGHidden(recommended));
        [store setBool:NO forKey:recommended];
        HARNESS_CHECK(!SGHidden(recommended));
        [store removeObjectForKey:recommended];
        [store setBool:YES forKey:SGKeyStock];
        SGPrefsChanged();
        HARNESS_CHECK(!SGHidden(recommended));
        [store removeObjectForKey:SGKeyStock];
        [store removeObjectForKey:recommended];
        SGPrefsChanged();
        HARNESS_CHECK(SGHidden(recommended));

        HARNESS_CHECK(SGFlag(flag, YES));
        runOnOtherThread(^{ [store setBool:NO forKey:flag]; });
        HARNESS_CHECK(!SGFlag(flag, YES));
        runOnOtherThread(^{ [store removeObjectForKey:flag]; });
        HARNESS_CHECK(SGFlag(flag, YES));
        runOnOtherThread(^{ [store setBool:YES forKey:SGKeyStock]; });
        HARNESS_CHECK(!SGFlag(flag, YES));
        runOnOtherThread(^{ [store removeObjectForKey:SGKeyStock]; });
        HARNESS_CHECK(SGFlag(flag, YES));

        runOnOtherThread(^{ [store setInteger:9 forKey:choice]; });
        CHECK(SGInt(choice, 7) == 9);
        [store removeObjectForKey:choice];
        CHECK(SGInt(choice, 7) == 7);

        // Imported property-list containers and other nonscalar values read as unset, even for
        // the stock marker. Catch an old reader's exception so a regression exits without a crash.
        @try {
            for (id invalid in @[@[], @{}, [NSData data], [NSDate dateWithTimeIntervalSince1970:0]]) {
                [store setObject:invalid forKey:flag];
                HARNESS_CHECK(SGFlag(flag, YES));
                HARNESS_CHECK(!SGFlag(flag, NO));
                [store setObject:invalid forKey:choice];
                HARNESS_CHECK(SGInt(choice, 7) == 7);
            }
            [store setObject:@{} forKey:SGKeyStock];
            HARNESS_CHECK(SGEnabled(flag));
            [store setBool:YES forKey:SGKeyStock];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"1" forKey:SGKeyStock];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"0" forKey:SGKeyStock];
            HARNESS_CHECK(SGEnabled(flag));
            [store setObject:@"YES" forKey:flag];
            HARNESS_CHECK(SGHidden(flag));
            [store setObject:@"0" forKey:flag];
            HARNESS_CHECK(!SGEnabled(flag));
            [store setObject:@"12" forKey:choice];
            HARNESS_CHECK(SGInt(choice, 7) == 12);
        } @catch (NSException *exception) {
            HARNESS_FAIL(@"Malformed preference raised %@", exception.reason);
        }
        [store removeObjectForKey:SGKeyStock];

        for (NSString *key in @[flag, choice]) [store removeObjectForKey:key];
        CHECK(!SGRestartPending());
        SGRestartSpotify();
        dispatch_sync(dispatch_get_global_queue(0, 0), ^{ CHECK(SGRestartPending()); });
        puts("prefs: ok");
    }
    return 0;
}
