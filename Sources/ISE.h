#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Effective scales are stored as multipliers (percent / 100).
typedef struct {
    BOOL enabled;
    CGFloat bottomScale;
    CGFloat menuScale;
    CGFloat globalScale;
} ISEConfig;

FOUNDATION_EXPORT NSString *const ISEDomain;
FOUNDATION_EXPORT NSString *const ISEPreferencesChangedNotification;
FOUNDATION_EXPORT ISEConfig ISECurrentConfig(void);
FOUNDATION_EXPORT NSDictionary<NSString *, id> *ISEPreferenceValues(void);
FOUNDATION_EXPORT BOOL ISESavePreference(NSString *key, id value);
FOUNDATION_EXPORT BOOL ISEResetPreferences(void);
FOUNDATION_EXPORT void ISEReloadPreferences(void);
FOUNDATION_EXPORT void ISEStartRuntime(void);
FOUNDATION_EXPORT void ISERefreshVisibleTargets(void);
FOUNDATION_EXPORT NSDictionary<NSString *, id> *ISERuntimeStatus(void);
FOUNDATION_EXPORT void ISEStartRegistration(void);
FOUNDATION_EXPORT BOOL ISEIsRegistered(void);

@interface ISESettingsController : UITableViewController
@end

NS_ASSUME_NONNULL_END
