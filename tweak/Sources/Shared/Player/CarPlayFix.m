// CarPlay callbacks that raise on resigned builds (ported from EeveeSpotifyReincarnated's GPL-3.0
// CarPlayCrashFix.x.swift). The classes load only with CarPlay.framework, so retries until they exist.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"

static void SGSwallow(id self, SEL _cmd, id argument) {
    (void)self;
    (void)_cmd;
    (void)argument;
}

static void SGInstallCarPlayFix(NSInteger attempt) {
    Class controller = NSClassFromString(@"CPInterfaceController");
    Class list = NSClassFromString(@"CPListTemplate");
    if (!controller || !list) {
        if (attempt < 30) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                SGInstallCarPlayFix(attempt + 1);
            });
        }
        return;
    }
    BOOL installed = NO;
    SEL unavailable = NSSelectorFromString(@"clientAssistantCellUnavailableWithError:");
    Method method = controller ? class_getInstanceMethod(controller, unavailable) : NULL;
    if (method && method_getNumberOfArguments(method) == 3) {
        method_setImplementation(method, (IMP)SGSwallow);
        installed = YES;
    }
    SEL assistant = NSSelectorFromString(@"setAssistantCellConfiguration:");
    method = list ? class_getInstanceMethod(list, assistant) : NULL;
    if (method && method_getNumberOfArguments(method) == 3) {
        method_setImplementation(method, (IMP)SGSwallow);
        installed = YES;
    }
    if (installed) SGLog(@"carplay: crash-prevention hooks active");
}

__attribute__((constructor)) static void SGInstallCarPlayFixAtLaunch(void) {
    dispatch_async(dispatch_get_main_queue(), ^{ SGInstallCarPlayFix(0); });
}
