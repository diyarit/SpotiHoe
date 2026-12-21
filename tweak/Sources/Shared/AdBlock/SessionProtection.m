// Session logout protection (ported from EeveeSpotifyReincarnated's GPL-3.0 SessionProtection.x.swift).
// Spoof Premium's attributes can make Spotify try to log the session out when a server check disagrees;
// these runtime-gated hooks block automated logout/destroy paths and Ably revocation frames while letting
// a user-initiated logout through briefly. Installed only while Spoof Premium is on at launch.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "AdBlock.h"

static BOOL sg_allowLogout;

static void SGAllowLogoutForUser(void) {
    sg_allowLogout = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sg_allowLogout = NO;
    });
}

static Method SGMethod(Class cls, NSString *selectorName, unsigned arguments) {
    if (!cls) return NULL;
    Method method = class_getInstanceMethod(cls, NSSelectorFromString(selectorName));
    if (!method || method_getNumberOfArguments(method) != arguments) return NULL;
    char type[2] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v' && type[0] != 'B' && type[0] != '@' && type[0] != 'c') return NULL;
    return method;
}

static void SGInstallUserLogoutHook(Class cls, NSString *selectorName) {
    Method method = SGMethod(cls, selectorName, 2);
    if (!method) return;
    char type[2] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != 'v') return;
    IMP original = method_getImplementation(method);
    SEL selector = NSSelectorFromString(selectorName);
    method_setImplementation(method, imp_implementationWithBlock(^(id self) {
        if (NSThread.isMainThread) {
            SGLog(@"session: allowed user logout");
            SGAllowLogoutForUser();
            ((void (*)(id, SEL))original)(self, selector);
        } else {
            SGLog(@"session: blocked background user logout");
        }
    }));
}

static void SGInstallSessionMethodHooks(Class cls, NSString *selectorName, unsigned arguments) {
    Method method = SGMethod(cls, selectorName, arguments);
    if (!method) return;
    char returnType[2] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (returnType[0] != 'v') return;
    if (arguments != 2 && arguments != 3 && arguments != 4) return;
    if (arguments >= 3) {
        char argType[2] = {0};
        method_getArgumentType(method, 2, argType, sizeof(argType));
        if (argType[0] != '@' && argType[0] != '^') return;
    }
    IMP original = method_getImplementation(method);
    SEL selector = NSSelectorFromString(selectorName);
    if (arguments == 2) {
        method_setImplementation(method, imp_implementationWithBlock(^(id self) {
            if (sg_allowLogout) { ((void (*)(id, SEL))original)(self, selector); return; }
            SGLog(@"session: blocked %@", selectorName);
        }));
    } else if (arguments == 3) {
        method_setImplementation(method, imp_implementationWithBlock(^(id self, id reason) {
            if (sg_allowLogout) { ((void (*)(id, SEL, id))original)(self, selector, reason); return; }
            SGLog(@"session: blocked %@", selectorName);
        }));
    } else {
        method_setImplementation(method, imp_implementationWithBlock(^(id self, id first, id second) {
            if (sg_allowLogout) { ((void (*)(id, SEL, id, id))original)(self, selector, first, second); return; }
            SGLog(@"session: blocked %@", selectorName);
        }));
    }
}

static BOOL SGAblyActionBlocked(NSString *text) {
    static NSRegularExpression *expression;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        expression = [NSRegularExpression regularExpressionWithPattern:@"\"action\"\\s*:\\s*([0-9]+)" options:0 error:nil];
    });
    NSTextCheckingResult *match = [expression firstMatchInString:text options:0 range:NSMakeRange(0, text.length)];
    if (!match) return NO;
    NSInteger action = [[text substringWithRange:[match rangeAtIndex:1]] integerValue];
    if (action == 5 || action == 6 || action == 7 || action == 8 || action == 9 || action == 12 || action == 13 || action == 17) {
        SGLog(@"session: blocked Ably action %ld", (long)action);
        return YES;
    }
    if (action == 15 && ([text containsString:@"product-state-update"] || [text containsString:@"product_state_update"] ||
                        [text containsString:@"productStateUpdate"])) {
        SGLog(@"session: blocked Ably product-state update");
        return YES;
    }
    return NO;
}

static void SGHookAbly(Class transport, Class srSocket) {
    if (transport) {
        SEL receive = NSSelectorFromString(@"webSocket:didReceiveMessage:");
        Method method = class_getInstanceMethod(transport, receive);
        if (method && method_getNumberOfArguments(method) == 4) {
            IMP original = method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id socket, id message) {
                if ([message isKindOfClass:NSString.class] && SGAblyActionBlocked(message)) return;
                ((void (*)(id, SEL, id, id))original)(self, receive, socket, message);
            }));
        }
        SEL failed = NSSelectorFromString(@"webSocket:didFailWithError:");
        method = class_getInstanceMethod(transport, failed);
        if (method && method_getNumberOfArguments(method) == 4) {
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id socket, id error) {
                (void)self; (void)socket; (void)error;
                SGLog(@"session: blocked Ably websocket error");
            }));
        }
    }
    if (srSocket) {
        SEL frame = NSSelectorFromString(@"_handleFrameWithData:opCode:");
        Method method = class_getInstanceMethod(srSocket, frame);
        if (method && method_getNumberOfArguments(method) == 4) {
            IMP original = method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^(id self, NSData *data, NSInteger opCode) {
                if (opCode == 1 && [data isKindOfClass:NSData.class]) {
                    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    if (text.length && SGAblyActionBlocked(text)) return;
                }
                ((void (*)(id, SEL, NSData *, NSInteger))original)(self, frame, data, opCode);
            }));
        }
    }
}

// EeveeSpotifyReincarnated's periodic OAuth expiry extender: C++ code writes the backing ivar directly,
// so keep pushing it forward while the bridge lives.
static void SGStartExpiryExtender(id bridge, Ivar ivar) {
    if (!bridge || !ivar) return;
    static NSMutableSet<NSString *> *started;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ started = [NSMutableSet set]; });
    NSString *key = [NSString stringWithFormat:@"%@|%s", NSStringFromClass(object_getClass(bridge)), ivar_getName(ivar)];
    @synchronized (started) {
        if ([started containsObject:key]) return;
        [started addObject:key];
    }
    static NSMutableArray<dispatch_source_t> *timers;
    if (!timers) timers = [NSMutableArray array];
    __weak id weakBridge = bridge;
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                     dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), 30 * NSEC_PER_SEC, 5 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{
        id strong = weakBridge;
        if (!strong) { dispatch_source_cancel(timer); return; }
        @autoreleasepool {
            object_setIvar(strong, ivar, [NSDate dateWithTimeIntervalSinceNow:365 * 24 * 60 * 60]);
        }
    });
    [timers addObject:timer];
    dispatch_resume(timer);
}

static void SGHookTokenBridge(Class bridge) {
    if (!bridge) return;
    NSDate *farFuture = [NSDate dateWithTimeIntervalSinceNow:365 * 24 * 60 * 60];
    SEL expires = NSSelectorFromString(@"expiresAt");
    Method method = class_getInstanceMethod(bridge, expires);
    if (method && method_getNumberOfArguments(method) == 2) {
        char type[2] = {0}; method_getReturnType(method, type, sizeof(type));
        if (type[0] == '@') method_setImplementation(method, imp_implementationWithBlock(^(id self) {
            (void)self;
            return farFuture;
        }));
    }
    SEL setExpires = NSSelectorFromString(@"setExpiresAt:");
    method = class_getInstanceMethod(bridge, setExpires);
    if (method && method_getNumberOfArguments(method) == 3) {
        IMP original = method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(id self, id date) {
            (void)date;
            ((void (*)(id, SEL, id))original)(self, setExpires, farFuture);
        }));
    }
    Ivar ivar = class_getInstanceVariable(bridge, "_expiresAt");
    SEL initSelector = NSSelectorFromString(@"init");
    method = class_getInstanceMethod(bridge, initSelector);
    if (ivar && method && method_getNumberOfArguments(method) == 2) {
        char type[2] = {0}; method_getReturnType(method, type, sizeof(type));
        if (type[0] == '@') {
            IMP original = method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^id(id self) {
                id result = ((id (*)(id, SEL))original)(self, initSelector);
                if (result) {
                    object_setIvar(result, ivar, farFuture);
                    SGStartExpiryExtender(result, ivar);
                }
                return result;
            }));
        }
    }
}

__attribute__((constructor)) static void SGInstallSessionProtection(void) {
    if (!SGHidden(SGKeyFakePremium)) return;
    Class auth = NSClassFromString(@"SPTAuthSessionImplementation");
    for (NSString *selector in @[@"logout", @"logoutWithReason:", @"callSessionDidLogoutOnDelegateWithReason:",
                                 @"logWillLogoutEventWithLogoutReason:", @"destroy"]) {
        SGInstallSessionMethodHooks(auth, selector, [selector hasSuffix:@":"] ? 3 : 2);
    }
    Class session = NSClassFromString(@"_TtC24Connectivity_SessionImpl18SessionServiceImpl");
    SGInstallSessionMethodHooks(session, @"automatedLogoutThenLogin", 2);
    SGInstallUserLogoutHook(session, @"userInitiatedLogout");
    SGInstallSessionMethodHooks(session, @"sessionDidLogout:withReason:", 4);
    Class legacy = NSClassFromString(@"SPTAuthLegacyLoginControllerImplementation");
    SGInstallSessionMethodHooks(legacy, @"sessionDidLogout:withReason:", 4);
    for (NSString *selector in @[@"destroySession", @"forgetStoredCredentials", @"invalidate"])
        SGInstallSessionMethodHooks(legacy, selector, 2);
    SGHookTokenBridge(NSClassFromString(@"_TtC22Authentication_AuthAPIP33_51216C0E0622094D354255A3124BC44D22OauthAccessTokenBridge"));
    SGHookTokenBridge(NSClassFromString(@"_TtC24Connectivity_SessionImplP33_831B98CC28223E431E21CD27ADD20AF222OauthAccessTokenBridge"));
    SGHookAbly(NSClassFromString(@"ARTWebSocketTransport"), NSClassFromString(@"ARTSRWebSocket"));
    SGLog(@"session: protection hooks installed");
}
