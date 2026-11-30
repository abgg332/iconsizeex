#import "ISE.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <CoreFoundation/CoreFoundation.h>
#import <string.h>

static __weak id ISERegisteredManager;
static BOOL ISERegistered;
static const char *ISEUnqualified(const char *type) {
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}
static BOOL ISEMethodMatches(id object, SEL selector, char result, unsigned count) {
    if (!object) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != count + 2) return NO;
    char buffer[128] = {0};
    method_getReturnType(method, buffer, sizeof(buffer));
    if (*ISEUnqualified(buffer) != result) return NO;
    for (unsigned i = 2; i < count + 2; i++) {
        method_getArgumentType(method, i, buffer, sizeof(buffer));
        if (*ISEUnqualified(buffer) != '@') return NO;
    }
    return YES;
}
static id ISEObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!ISEMethodMatches(object, selector, '@', 0)) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL ISERegister(void) {
    if (!NSThread.isMainThread) return NO;
    Class managerClass = NSClassFromString(@"WCPluginsMgr");
    id manager = ISEObject(managerClass, @"sharedInstance");
    SEL registration = NSSelectorFromString(@"registerControllerWithTitle:version:controller:");
    if (!ISEMethodMatches(manager, registration, 'v', 3)) return NO;
    if (manager == ISERegisteredManager) return YES;
    id models = ISEObject(manager, @"plugins");
    NSString *controllerName = NSStringFromClass(ISESettingsController.class);
    if ([models isKindOfClass:NSArray.class]) {
        for (id model in [models copy]) {
            id controller = ISEObject(model, @"controller");
            if ([controller isKindOfClass:NSString.class] && [controller isEqualToString:controllerName]) {
                ISERegisteredManager = manager; ISERegistered = YES; return YES;
            }
        }
    }
    @try {
        ((void (*)(id, SEL, id, id, id))objc_msgSend)(manager, registration,
            @"图标大小扩展", @"0.0.1", controllerName);
        ISERegisteredManager = manager;
        ISERegistered = YES;
        return YES;
    } @catch (__unused NSException *exception) { return NO; }
}
BOOL ISEIsRegistered(void) { return ISERegistered && ISERegisteredManager != nil; }
static void ISEDarwinChanged(__unused CFNotificationCenterRef center, __unused void *observer,
    __unused CFStringRef name, __unused const void *object, __unused CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        ISEReloadPreferences();
        [NSNotificationCenter.defaultCenter postNotificationName:ISEPreferencesChangedNotification object:nil];
    });
}
void ISEStartRegistration(void) {
    NSCAssert(NSThread.isMainThread, @"Start registration on main queue");
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ISEReloadPreferences();
        for (NSNumber *delay in @[@0, @1, @3, @10]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                dispatch_get_main_queue(), ^{ ISERegister(); ISEStartRuntime(); });
        }
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                ISERegister(); ISEStartRuntime(); ISEReloadPreferences(); ISERefreshVisibleTargets();
            }];
        [NSNotificationCenter.defaultCenter addObserverForName:ISEPreferencesChangedNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                ISERefreshVisibleTargets();
            }];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
            ISEDarwinChanged, (__bridge CFStringRef)ISEPreferencesChangedNotification, NULL,
            CFNotificationSuspensionBehaviorCoalesce);
    });
}
__attribute__((constructor)) static void ISELoad(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.tencent.xin"]) return;
        dispatch_async(dispatch_get_main_queue(), ^{ ISEStartRegistration(); });
    }
}
