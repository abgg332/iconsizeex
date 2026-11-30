#import "ISE.h"
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

NSString *const ISEDomain = @"com.zuotian.iconsizeex";
NSString *const ISEPreferencesChangedNotification = @"com.zuotian.iconsizeex/ReloadPrefs";
static NSDictionary<NSString *, id> *ISEValues;

// Three independent switches. 100% = WeChat default, 50-150%.
static NSDictionary<NSString *, id> *ISEDefaults(void) {
    return @{ @"enabled": @NO,
              @"bottomPercent": @100,
              @"menuPercent": @100,
              @"globalPercent": @100 };
}
static NSNumber *ISESanitize(NSString *key, id value) {
    if (![value isKindOfClass:NSNumber.class]) return nil;
    double number = [value doubleValue];
    if (!isfinite(number)) return nil;
    if ([key isEqualToString:@"enabled"]) return @(number != 0);
    if (!ISEDefaults()[key]) return nil;
    return @((long)round(fmax(50.0, fmin(150.0, number))));
}
void ISEReloadPreferences(void) {
    NSMutableDictionary *values = [ISEDefaults() mutableCopy];
    CFPreferencesAppSynchronize((__bridge CFStringRef)ISEDomain);
    for (NSString *key in ISEDefaults()) {
        CFPropertyListRef result = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)ISEDomain);
        if (!result) continue;
        id object = CFBridgingRelease(result);
        NSNumber *sanitized = ISESanitize(key, object);
        if (sanitized) values[key] = sanitized;
    }
    @synchronized (ISESettingsController.class) { ISEValues = [values copy]; }
}
NSDictionary<NSString *, id> *ISEPreferenceValues(void) {
    @synchronized (ISESettingsController.class) {
        if (ISEValues) return ISEValues;
    }
    ISEReloadPreferences();
    @synchronized (ISESettingsController.class) { return ISEValues; }
}
ISEConfig ISECurrentConfig(void) {
    NSDictionary *values = ISEPreferenceValues();
    ISEConfig config = { [values[@"enabled"] boolValue],
        [values[@"bottomPercent"] doubleValue] / 100.0,
        [values[@"menuPercent"] doubleValue] / 100.0,
        [values[@"globalPercent"] doubleValue] / 100.0 };
    return config;
}
static void ISEAnnounce(void) {
    void (^update)(void) = ^{
        [NSNotificationCenter.defaultCenter postNotificationName:ISEPreferencesChangedNotification object:nil];
    };
    if (NSThread.isMainThread) update(); else dispatch_async(dispatch_get_main_queue(), update);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        (__bridge CFStringRef)ISEPreferencesChangedNotification, NULL, NULL, true);
}
BOOL ISESavePreference(NSString *key, id value) {
    NSNumber *sanitized = ISESanitize(key, value);
    if (!sanitized) return NO;
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)sanitized,
                            (__bridge CFStringRef)ISEDomain);
    BOOL saved = CFPreferencesAppSynchronize((__bridge CFStringRef)ISEDomain);
    if (!saved) { ISEReloadPreferences(); return NO; }
    ISEReloadPreferences();
    ISEAnnounce();
    return YES;
}
BOOL ISEResetPreferences(void) {
    for (NSString *key in ISEDefaults()) CFPreferencesSetAppValue((__bridge CFStringRef)key, NULL,
        (__bridge CFStringRef)ISEDomain);
    BOOL saved = CFPreferencesAppSynchronize((__bridge CFStringRef)ISEDomain);
    ISEReloadPreferences();
    ISEAnnounce();
    return saved;
}
