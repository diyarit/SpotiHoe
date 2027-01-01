// Liked Songs row on artist pages while Spoof Premium is on, from EeveeSpotifyReincarnated's
// LikedSongsEnabler.x.swift (GPL-3.0). AdHubs.x removes ad components only when Hide ads or Hide upsells is on;
// this adds the Premium row whenever Spoof Premium is on.
#import "Core/SGCore.h"
#import "AdBlock.h"

static BOOL containsLikedRow(NSArray *items) {
    for (id item in items) {
        if ([item isKindOfClass:NSDictionary.class] && [item[@"id"] isEqual:@"artist-entity-view-liked-tracks-row"]) return YES;
    }
    return NO;
}

%hook HUBViewModelBuilderImplementation
- (void)addJSONDictionary:(NSDictionary *)dictionary {
    if (!SGHidden(SGKeyFakePremium) || ![dictionary isKindOfClass:NSDictionary.class]) {
        %orig;
        return;
    }
    NSMutableDictionary *mutable = [dictionary mutableCopy];
    if ([dictionary[@"id"] isEqual:@"artist-entity-view"]) {
        NSArray *components = dictionary[@"body"];
        if ([components isKindOfClass:NSArray.class]) {
            NSMutableArray *body = [components mutableCopy];
            NSDictionary *liked = @{
                @"id": @"artist-entity-view-liked-tracks-row",
                @"text": @{@"title": SGL(@"common.liked_songs", @"Liked Songs")},
            };
            NSUInteger index = NSNotFound;
            for (NSUInteger i = 0; i < body.count; i++) {
                if ([body[i] isKindOfClass:NSDictionary.class] && [body[i][@"id"] isEqual:@"artist-entity-view-artist-tab-container"]) {
                    index = i;
                    break;
                }
            }
            if (index != NSNotFound) {
                NSDictionary *container = body[index];
                NSMutableArray *children = [container[@"children"] isKindOfClass:NSArray.class] ? [container[@"children"] mutableCopy] : nil;
                if (children.count && [children[0] isKindOfClass:NSDictionary.class]) {
                    NSMutableDictionary *first = [children[0] mutableCopy];
                    NSMutableArray *inner = [first[@"children"] isKindOfClass:NSArray.class] ? [first[@"children"] mutableCopy] : [NSMutableArray array];
                    if (!containsLikedRow(inner)) {
                        [inner insertObject:liked atIndex:0];
                        first[@"children"] = inner;
                        children[0] = first;
                        NSMutableDictionary *changed = [container mutableCopy];
                        changed[@"children"] = children;
                        body[index] = changed;
                        mutable[@"body"] = body;
                    }
                }
            } else if (!containsLikedRow(body)) {
                for (NSUInteger i = 0; i < body.count; i++) {
                    if ([body[i] isKindOfClass:NSDictionary.class] && [body[i][@"id"] isEqual:@"artist-entity-view-top-tracks-combined"]) {
                        [body insertObject:liked atIndex:i];
                        mutable[@"body"] = body;
                        break;
                    }
                }
            }
        }
    }
    %orig(mutable);
}
%end

%ctor {
    if (!SGHidden(SGKeyFakePremium)) return;
    %init;
    SGRequireClasses(@[@"HUBViewModelBuilderImplementation"]);
}
