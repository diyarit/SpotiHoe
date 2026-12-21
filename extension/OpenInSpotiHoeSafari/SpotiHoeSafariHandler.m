#import <Foundation/Foundation.h>

@interface SpotiHoeSafariHandler : NSObject <NSExtensionRequestHandling>
@end

@implementation SpotiHoeSafariHandler
- (void)beginRequestWithExtensionContext:(NSExtensionContext *)context {
    [context completeRequestReturningItems:@[] completionHandler:nil];
}
@end
