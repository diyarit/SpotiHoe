#import "Core/SGLocalize.h"
#import "../harness-fail.h"

// SpotiHoe ships one string table (en.lproj), so every app language and every stored choice resolves to English.
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        HARNESS_CHECK(argc == 4);
        NSString *choice = @(argv[1]);
        NSMutableDictionary *defaults = [@{@"AppleLanguages": @[@(argv[3])]} mutableCopy];
        if (![choice isEqualToString:@"absent"]) defaults[SGKeyLanguage] = @([choice integerValue]);
        [NSUserDefaults.standardUserDefaults setVolatileDomain:defaults forName:NSArgumentDomain];
        HARNESS_CHECK([SGLanguage() isEqualToString:@"en"]);
        HARNESS_CHECK([SGL(@"common.cancel", @"Cancel") isEqualToString:@"Cancel"]);
        // A preference change waits for the next process, rather than mixing languages mid-launch.
        defaults[SGKeyLanguage] = @1;
        [NSUserDefaults.standardUserDefaults setVolatileDomain:defaults forName:NSArgumentDomain];
        HARNESS_CHECK([SGL(@"common.cancel", @"Cancel") isEqualToString:@"Cancel"]);
        HARNESS_CHECK([SGL(@"harness.missing", @"English fallback") isEqualToString:@"English fallback"]);
        // Format validation: a table entry is used only when its specifiers match the English source string.
        HARNESS_CHECK([SGL(@"player.speed_pitch.reverb_value", @"%02ld%%") isEqualToString:@"%02ld%%"]);
        HARNESS_CHECK([SGL(@"settings.mod.storage.logos.usage", @"Artists: %lu · %@") isEqualToString:@"Artists: %lu · %@"]);
        HARNESS_CHECK([SGL(@"settings.mod.storage.logos.usage", @"Artists: %d") isEqualToString:@"Artists: %d"]);
        NSLog(@"[harness] language %@ system %s -> en PASS", choice, argv[3]);
    }
    return 0;
}
