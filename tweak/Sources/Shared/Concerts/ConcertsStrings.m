// English strings and locale formatting for the concerts card. SpotiHoe keeps a single English table and
// formats dates in the app/site language's own convention.
#import "Core/SGCore.h"
#import "Concerts.h"

NSLocale *SGConcertLocale(void) {
    return [NSLocale localeWithLocaleIdentifier:NSLocale.preferredLanguages.firstObject ?: @"en"];
}

NSString *SGConcertString(SGConcertText text) {
    switch (text) {
        case SGConcertTextUpcoming: return SGL(@"concerts.upcoming", @"Upcoming Concerts");
        case SGConcertTextConcerts: return SGL(@"concerts.concerts", @"Concerts");
        case SGConcertTextTickets: return SGL(@"concerts.tickets", @"Tickets");
    }
    return @"";
}

NSString *SGConcertCountLine(NSUInteger count) {
    NSNumberFormatter *numbers = [NSNumberFormatter new];
    numbers.locale = SGConcertLocale();
    NSString *number = [numbers stringFromNumber:@(count)] ?: @(count).stringValue;
    return [NSString stringWithFormat:@"%@ · %@", SGConcertString(SGConcertTextConcerts), number];
}

NSString *SGConcertFormat(SGConcert *concert, NSString *template) {
    if (!concert.date) return @"";
    static NSMutableDictionary<NSString *, NSDateFormatter *> *formatters;
    NSLocale *locale = SGConcertLocale();
    NSTimeZone *zone = concert.zone ?: NSTimeZone.localTimeZone;
    NSString *key = [NSString stringWithFormat:@"%@|%@|%@", template, locale.localeIdentifier, zone.name];
    if (!formatters) formatters = [NSMutableDictionary dictionary];
    NSDateFormatter *formatter = formatters[key];
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.locale = locale;
        formatter.timeZone = zone;
        formatter.dateFormat = [NSDateFormatter dateFormatFromTemplate:template options:0 locale:locale];
        formatters[key] = formatter;
    }
    return [formatter stringFromDate:concert.date];
}
