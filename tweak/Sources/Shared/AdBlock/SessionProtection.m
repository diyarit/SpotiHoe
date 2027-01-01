// Session logout protection (ported from EeveeSpotifyReincarnated's GPL-3.0 SessionProtection.x.swift,
// hardened for Spotify 9.2.6 ABI). Blocks automated logout/destroy calls and Ably revocation frames while
// scoping user-initiated logouts with a thread-local flag and offering an explicit one-time sign-out hatch.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#import "Core/SGCore.h"
#import "Core/SGTopController.h"
#import "Settings/SGPageStyle.h"
#import "AdBlock.h"

// Scoped to the exact call stack of userInitiatedLogout so background forced logouts never slip through.
static _Thread_local BOOL sg_inUserLogout;
// Explicit one-time manual sign-out window armed from Mod Settings ("Allow sign out once"), main thread only.
static _Atomic double sg_manualLogoutUntil;

void SGAllowSignOutOnce(void) {
    atomic_store(&sg_manualLogoutUntil, CFAbsoluteTimeGetCurrent() + 15.0);
    SGLog(@"session: manual sign-out allowed for 15 seconds");
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *top = SGTopController();
        if (!top) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:SGL(@"settings.privacy.allow_sign_out.title", @"Allow sign out once")
            message:SGL(@"settings.privacy.allow_sign_out.message", @"Sign-out protection is paused for 15 seconds. Tap Log out in Spotify's settings now.")
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:SGL(@"common.ok", @"OK") style:UIAlertActionStyleCancel handler:nil]];
        SGPresentDark(alert);
        [top presentViewController:alert animated:YES completion:nil];
    });
}

static BOOL logoutAllowedNow(void) {
    if (sg_inUserLogout) return YES;
    if (NSThread.isMainThread) {
        double until = atomic_load(&sg_manualLogoutUntil);
        if (until > 0 && CFAbsoluteTimeGetCurrent() <= until) return YES;
    }
    return NO;
}

static Method ownMethod(Class cls, SEL selector) {
    if (!cls || !selector) return NULL;
    unsigned int count = 0;
    Method *list = class_copyMethodList(cls, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(list[i]) == selector) { found = list[i]; break; }
    }
    free(list);
    return found;
}

static char argTypeChar(Method method, unsigned index) {
    char type[16] = {0};
    method_getArgumentType(method, index, type, sizeof(type));
    return type[0];
}

static char returnTypeChar(Method method) {
    char type[16] = {0};
    method_getReturnType(method, type, sizeof(type));
    return type[0];
}

static BOOL isIntEncoding(char c) {
    return c == 'q' || c == 'Q' || c == 'i' || c == 'I' || c == 'l' || c == 'L';
}

static BOOL installUserLogoutHook(Class cls, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    Method method = ownMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 2 || returnTypeChar(method) != 'v') return NO;
    void (*original)(id, SEL) = (void *)method_getImplementation(method);
    method_setImplementation(method, imp_implementationWithBlock(^(id self) {
        if (NSThread.isMainThread) {
            SGLog(@"session: allowed user logout via %@", selectorName);
            BOOL previous = sg_inUserLogout;
            sg_inUserLogout = YES;
            @try { original(self, selector); }
            @finally { sg_inUserLogout = previous; }
        } else {
            SGAdBlockCountOne(@"Session guards");
            SGAccountDiagNoteSession(@"Blocked logouts");
            SGLog(@"session: blocked background %@", selectorName);
        }
    }));
    return YES;
}

static BOOL installSessionGuard(Class cls, NSString *selectorName, unsigned arguments) {
    SEL selector = NSSelectorFromString(selectorName);
    Method method = ownMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != arguments || returnTypeChar(method) != 'v') return NO;
    IMP original = method_getImplementation(method);
    if (arguments == 2) {
        method_setImplementation(method, imp_implementationWithBlock(^(id self) {
            if (logoutAllowedNow()) { ((void (*)(id, SEL))original)(self, selector); return; }
            SGAdBlockCountOne(@"Session guards");
            SGAccountDiagNoteSession(@"Blocked logouts");
            SGLog(@"session: blocked %@.%@", NSStringFromClass(cls), selectorName);
        }));
        return YES;
    }
    if (arguments == 3) {
        char t2 = argTypeChar(method, 2);
        if (isIntEncoding(t2)) {
            // Verified 9.2.6 ABI: logoutWithReason:, callSessionDidLogoutOnDelegateWithReason:, logWillLogoutEventWithLogoutReason: use NSInteger (q).
            method_setImplementation(method, imp_implementationWithBlock(^(id self, NSInteger reason) {
                if (logoutAllowedNow()) { ((void (*)(id, SEL, NSInteger))original)(self, selector, reason); return; }
                SGAdBlockCountOne(@"Session guards");
                SGAccountDiagNoteSession(@"Blocked logouts");
                SGLog(@"session: blocked %@.%@ (reason=%ld)", NSStringFromClass(cls), selectorName, (long)reason);
            }));
            return YES;
        }
        if (t2 == '@') {
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id reason) {
                if (logoutAllowedNow()) { ((void (*)(id, SEL, id))original)(self, selector, reason); return; }
                SGAdBlockCountOne(@"Session guards");
                SGAccountDiagNoteSession(@"Blocked logouts");
                SGLog(@"session: blocked %@.%@", NSStringFromClass(cls), selectorName);
            }));
            return YES;
        }
        return NO;
    }
    if (arguments == 4) {
        char t2 = argTypeChar(method, 2), t3 = argTypeChar(method, 3);
        if (t2 == '@' && isIntEncoding(t3)) {
            // Verified 9.2.6 ABI: sessionDidLogout:withReason: has [v32@0:8@16q24].
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id session, NSInteger reason) {
                if (logoutAllowedNow()) { ((void (*)(id, SEL, id, NSInteger))original)(self, selector, session, reason); return; }
                SGAdBlockCountOne(@"Session guards");
                SGAccountDiagNoteSession(@"Blocked logouts");
                SGLog(@"session: blocked %@.%@ (reason=%ld)", NSStringFromClass(cls), selectorName, (long)reason);
            }));
            return YES;
        }
        if (t2 == '@' && t3 == '@') {
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id first, id second) {
                if (logoutAllowedNow()) { ((void (*)(id, SEL, id, id))original)(self, selector, first, second); return; }
                SGAdBlockCountOne(@"Session guards");
                SGAccountDiagNoteSession(@"Blocked logouts");
                SGLog(@"session: blocked %@.%@", NSStringFromClass(cls), selectorName);
            }));
            return YES;
        }
    }
    return NO;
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
        SGAdBlockCountOne(@"Session guards");
        SGAccountDiagNoteSession(@"Blocked Ably actions");
        SGLog(@"session: blocked Ably action %ld", (long)action);
        return YES;
    }
    if (action == 15 && ([text containsString:@"product-state-update"] || [text containsString:@"product_state_update"] ||
                        [text containsString:@"productStateUpdate"])) {
        SGAdBlockCountOne(@"Session guards");
        SGAccountDiagNoteSession(@"Blocked Ably actions");
        SGLog(@"session: blocked Ably product-state update");
        return YES;
    }
    return NO;
}

static void SGHookAbly(Class transport, Class srSocket, NSMutableArray<NSString *> *installed, NSMutableArray<NSString *> *skipped) {
    if (transport) {
        SEL receive = NSSelectorFromString(@"webSocket:didReceiveMessage:");
        Method method = ownMethod(transport, receive);
        if (method && method_getNumberOfArguments(method) == 4 && returnTypeChar(method) == 'v' &&
            argTypeChar(method, 2) == '@' && argTypeChar(method, 3) == '@') {
            void (*original)(id, SEL, id, id) = (void *)method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id socket, id message) {
                if ([message isKindOfClass:NSString.class] && SGAblyActionBlocked(message)) return;
                original(self, receive, socket, message);
            }));
            [installed addObject:@"ARTWebSocketTransport.didReceiveMessage"];
        } else {
            [skipped addObject:@"ARTWebSocketTransport.didReceiveMessage"];
        }

        SEL failed = NSSelectorFromString(@"webSocket:didFailWithError:");
        method = ownMethod(transport, failed);
        if (method && method_getNumberOfArguments(method) == 4 && returnTypeChar(method) == 'v' &&
            argTypeChar(method, 2) == '@' && argTypeChar(method, 3) == '@') {
            method_setImplementation(method, imp_implementationWithBlock(^(id self, id socket, id error) {
                (void)self; (void)socket; (void)error;
                SGAdBlockCountOne(@"Session guards");
                SGAccountDiagNoteSession(@"Blocked Ably actions");
                SGLog(@"session: blocked Ably websocket error");
            }));
            [installed addObject:@"ARTWebSocketTransport.didFailWithError"];
        } else {
            [skipped addObject:@"ARTWebSocketTransport.didFailWithError"];
        }
    } else {
        [skipped addObject:@"ARTWebSocketTransport"];
    }

    if (srSocket) {
        SEL frame = NSSelectorFromString(@"_handleFrameWithData:opCode:");
        Method method = ownMethod(srSocket, frame);
        if (method && method_getNumberOfArguments(method) == 4 && returnTypeChar(method) == 'v' &&
            argTypeChar(method, 2) == '@' && isIntEncoding(argTypeChar(method, 3))) {
            void (*original)(id, SEL, id, NSInteger) = (void *)method_getImplementation(method);
            method_setImplementation(method, imp_implementationWithBlock(^(id self, NSData *data, NSInteger opCode) {
                if (opCode == 1 && [data isKindOfClass:NSData.class]) {
                    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                    if (text.length && SGAblyActionBlocked(text)) return;
                }
                original(self, frame, data, opCode);
            }));
            [installed addObject:@"ARTSRWebSocket._handleFrameWithData:opCode:"];
        } else {
            [skipped addObject:@"ARTSRWebSocket._handleFrameWithData:opCode:"];
        }
    } else {
        [skipped addObject:@"ARTSRWebSocket"];
    }
}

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

static BOOL SGHookTokenBridge(Class bridge) {
    if (!bridge) return NO;
    BOOL any = NO;
    NSDate *farFuture = [NSDate dateWithTimeIntervalSinceNow:365 * 24 * 60 * 60];
    SEL expires = NSSelectorFromString(@"expiresAt");
    Method method = ownMethod(bridge, expires);
    if (method && method_getNumberOfArguments(method) == 2 && returnTypeChar(method) == '@') {
        method_setImplementation(method, imp_implementationWithBlock(^id(id self) {
            (void)self;
            return farFuture;
        }));
        any = YES;
    }
    SEL setExpires = NSSelectorFromString(@"setExpiresAt:");
    method = ownMethod(bridge, setExpires);
    if (method && method_getNumberOfArguments(method) == 3 && returnTypeChar(method) == 'v' && argTypeChar(method, 2) == '@') {
        void (*original)(id, SEL, id) = (void *)method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^(id self, id date) {
            (void)date;
            original(self, setExpires, farFuture);
        }));
        any = YES;
    }
    Ivar ivar = class_getInstanceVariable(bridge, "_expiresAt");
    SEL initSelector = NSSelectorFromString(@"init");
    method = ownMethod(bridge, initSelector);
    if (ivar && method && method_getNumberOfArguments(method) == 2 && returnTypeChar(method) == '@') {
        id (*original)(id, SEL) = (void *)method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^id(id self) {
            id result = original(self, initSelector);
            if (result) {
                object_setIvar(result, ivar, farFuture);
                SGStartExpiryExtender(result, ivar);
            }
            return result;
        }));
        any = YES;
    }
    if (any) SGAccountDiagNoteSession(@"Token expiry extensions");
    return any;
}

__attribute__((constructor)) static void SGInstallSessionProtection(void) {
    if (!SGHidden(SGKeyFakePremium)) return;
    NSMutableArray<NSString *> *installed = [NSMutableArray array];
    NSMutableArray<NSString *> *skipped = [NSMutableArray array];

    Class auth = NSClassFromString(@"SPTAuthSessionImplementation");
    for (NSString *selector in @[@"logout", @"logoutWithReason:", @"callSessionDidLogoutOnDelegateWithReason:",
                                 @"logWillLogoutEventWithLogoutReason:", @"destroy"]) {
        NSString *tag = [@"SPTAuthSessionImplementation." stringByAppendingString:selector];
        if (installSessionGuard(auth, selector, [selector hasSuffix:@":"] ? 3 : 2)) [installed addObject:tag];
        else [skipped addObject:tag];
    }

    Class session = NSClassFromString(@"_TtC24Connectivity_SessionImpl18SessionServiceImpl");
    if (installSessionGuard(session, @"automatedLogoutThenLogin", 2)) [installed addObject:@"SessionServiceImpl.automatedLogoutThenLogin"];
    else [skipped addObject:@"SessionServiceImpl.automatedLogoutThenLogin"];
    if (installUserLogoutHook(session, @"userInitiatedLogout")) [installed addObject:@"SessionServiceImpl.userInitiatedLogout"];
    else [skipped addObject:@"SessionServiceImpl.userInitiatedLogout"];
    if (installSessionGuard(session, @"sessionDidLogout:withReason:", 4)) [installed addObject:@"SessionServiceImpl.sessionDidLogout:withReason:"];
    else [skipped addObject:@"SessionServiceImpl.sessionDidLogout:withReason:"];

    Class legacy = NSClassFromString(@"SPTAuthLegacyLoginControllerImplementation");
    if (legacy) {
        if (installSessionGuard(legacy, @"sessionDidLogout:withReason:", 4)) [installed addObject:@"LegacyLogin.sessionDidLogout:withReason:"];
        for (NSString *selector in @[@"destroySession", @"forgetStoredCredentials", @"invalidate"]) {
            if (installSessionGuard(legacy, selector, 2)) [installed addObject:[@"LegacyLogin." stringByAppendingString:selector]];
        }
    } else {
        [skipped addObject:@"SPTAuthLegacyLoginControllerImplementation"];
    }

    NSArray<NSString *> *bridges = @[
        @"_TtC22Authentication_AuthAPIP33_51216C0E0622094D354255A3124BC44D22OauthAccessTokenBridge",
        @"_TtC24Connectivity_SessionImplP33_831B98CC28223E431E21CD27ADD20AF222OauthAccessTokenBridge",
        @"SPTOauthAccessTokenImpl",
    ];
    for (NSString *name in bridges) {
        if (SGHookTokenBridge(NSClassFromString(name))) [installed addObject:name];
        else [skipped addObject:name];
    }

    SGHookAbly(NSClassFromString(@"ARTWebSocketTransport"), NSClassFromString(@"ARTSRWebSocket"), installed, skipped);
    SGLog(@"session: installed=[%@] skipped=[%@]",
          [installed componentsJoinedByString:@", "],
          [skipped componentsJoinedByString:@", "]);
    SGAccountDiagSetHooks(@"Session guards", installed, skipped);
}
