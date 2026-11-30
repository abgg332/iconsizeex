// IconSizeEx: guarded visual scaling for three additional WeChat icon surfaces.
// Derived from on-device view-structure evidence captured on WeChat 8.0.78.
// Fixed-size, process-lifetime aggregates only; no text, pixels, contacts,
// identifiers, class-name samples, window enumeration or per-view exports.
#import "ISE.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>
#import <substrate.h>
#import <math.h>
#import <string.h>
#import <stdint.h>

typedef NS_ENUM(NSUInteger, ISETarget) {
    ISEBottomTarget, ISEMenuTarget, ISEGlobalTarget, ISETargetCount
};
typedef NS_ENUM(NSUInteger, ISEReason) {
    ISENeverEntered, ISEDisabled, ISENoWindow, ISEOffMain, ISEReentrant,
    ISEContainerRejected, ISELeafInvalid, ISELeafDetached, ISEAmbiguousLeaf,
    ISEUnitScale, ISEAnimationAddedPresent, ISEAnimationAddedMissing, ISEReuseCleared,
    ISEReasonCount
};
static const char *ISETargetNames[ISETargetCount] = {
    "MMTabBarItemView", "MMMenuItemView", "MMTableViewCell"
};
static const char *ISEEvidenceNames[ISETargetCount] = {
    "bottom-tab-MMWebImageView-27", "longpress-menu-UIImageView-19", "list-cell-UIImageView-22"
};
static const char *ISEReasonNames[ISEReasonCount] = {
    "never-entered", "switch-off", "owner-no-window", "off-main-thread", "reentrant-skipped",
    "container-rejected", "leaf-type-or-image-or-bounds-rejected", "leaf-detached",
    "multiple-or-zero-candidate-leaves-skipped", "effective-scale-100-percent",
    "animation-added-and-key-present", "animation-added-but-key-missing", "reuse-cleared"
};
typedef struct {
    uint64_t entered, enabledEntered, layout, window, refresh, reuse;
    uint64_t leafFound, effectSubmissions, addedPresent, addedMissing, clearRemoved;
    uint64_t reasons[ISEReasonCount];
    ISEReason lastReason;
} ISEDiagnostic;
static ISEDiagnostic ISEDiagnostics[ISETargetCount];
static void ISEIncrement(uint64_t *value) { if (*value != UINT64_MAX) ++*value; }
static void ISECount(ISETarget target, uint64_t *value) {
    if (target >= ISETargetCount) return;
    @synchronized (ISESettingsController.class) { ISEIncrement(value); }
}
static void ISERecord(ISETarget target, ISEReason reason) {
    if (target >= ISETargetCount || reason >= ISEReasonCount) return;
    @synchronized (ISESettingsController.class) {
        ISEIncrement(&ISEDiagnostics[target].reasons[reason]);
        ISEDiagnostics[target].lastReason = reason;
    }
}

static NSString *const ISEAnimationKey = @"com.zuotian.iconsizeex.visual-scale";
static NSHashTable<UIView *> *ISEOwners;
static NSMutableDictionary *ISEHooks;
static char ISELeavesKey;
static BOOL ISEBusy;
static NSString *ISEString(const char *text) {
    return text ? [NSString stringWithUTF8String:text] : @"";
}
static const char *ISEUnqual(const char *type) {
    while (type && strchr("rnNoORV", *type)) ++type;
    return type ? type : "";
}
static BOOL ISEABI(Method m, char ret, unsigned argc) {
    if (!m || method_getNumberOfArguments(m) != argc) return NO;
    char t[128] = {0}; method_getReturnType(m, t, sizeof(t));
    if (*ISEUnqual(t) != ret) return NO;
    method_getArgumentType(m, 0, t, sizeof(t));
    if (*ISEUnqual(t) != '@') return NO;
    method_getArgumentType(m, 1, t, sizeof(t));
    if (strcmp(ISEUnqual(t), ":") != 0) return NO;
    for (unsigned i = 2; i < argc; ++i) {
        method_getArgumentType(m, i, t, sizeof(t));
        if (*ISEUnqual(t) != '@') return NO;
    }
    return YES;
}
static BOOL ISEIs(id o, const char *name) {
    Class c = objc_getClass(name); return c && [o isKindOfClass:c];
}
static ISETarget ISETargetForOwner(id owner) {
    for (NSUInteger i = 0; i < ISETargetCount; ++i)
        if (ISEIs(owner, ISETargetNames[i])) return (ISETarget)i;
    return ISETargetCount;
}
static CGFloat ISEBound(CGFloat s) {
    if (!isfinite(s)) return 1.0;
    return (CGFloat)fmax(0.5, fmin(1.5, s));
}

static void ISEClear(UIView *owner) {
    ISETarget target = ISETargetForOwner(owner);
    NSHashTable<UIView *> *leaves = objc_getAssociatedObject(owner, &ISELeavesKey);
    for (UIView *leaf in leaves.allObjects) {
        if (target < ISETargetCount && [leaf.layer animationForKey:ISEAnimationKey])
            ISECount(target, &ISEDiagnostics[target].clearRemoved);
        [leaf.layer removeAnimationForKey:ISEAnimationKey];
    }
    objc_setAssociatedObject(owner, &ISELeavesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// Visibility must be proven along the chain from the leaf up to the owner.
static BOOL ISEVisibleInOwner(UIView *view, UIView *owner) {
    if (!view || !owner || !owner.window || view.window != owner.window ||
        ![view isDescendantOfView:owner]) return NO;
    UIView *node = view;
    for (NSUInteger i = 0; i < 12 && node; ++i, node = node.superview) {
        if (node.hidden || !isfinite(node.alpha) || node.alpha <= 0.01 ||
            node.layer.hidden || !isfinite(node.layer.opacity) || node.layer.opacity <= 0.01) return NO;
        if (node == owner) return YES;
    }
    return NO;
}

// Select exactly one bounded, visible, square image leaf among a container's direct children.
// Ambiguity, missing image, wrong class or out-of-range geometry all fail closed (nil).
static UIView *ISEUniqueLeaf(UIView *container, UIView *owner, const char *requiredClass,
                             const char *excludedClass, CGFloat minSide, CGFloat maxSide,
                             CGFloat squareTol, ISETarget target) {
    if (!container) { ISERecord(target, ISEContainerRejected); return nil; }
    NSArray<UIView *> *children = container.subviews;
    if (children.count == 0 || children.count > 10) { ISERecord(target, ISEContainerRejected); return nil; }
    UIView *selected = nil;
    NSUInteger count = 0;
    for (UIView *view in children) {
        if (![view isKindOfClass:UIImageView.class]) continue;
        if (requiredClass && !ISEIs(view, requiredClass)) continue;
        if (excludedClass && ISEIs(view, excludedClass)) continue;
        UIImageView *imageView = (UIImageView *)view;
        if (!imageView.image) continue;
        CGSize size = view.bounds.size;
        if (!isfinite(size.width) || !isfinite(size.height) ||
            size.width < minSide || size.width > maxSide ||
            size.height < minSide || size.height > maxSide ||
            fabs(size.width - size.height) > squareTol) continue;
        if (!ISEVisibleInOwner(view, owner)) continue;
        selected = view;
        if (++count > 1) { ISERecord(target, ISEAmbiguousLeaf); return nil; }
    }
    if (count == 1) return selected;
    if (count == 0) ISERecord(target, ISELeafInvalid);
    return nil;
}

static UIView *ISEFindBottom(UIView *owner) {
    // MMTabBarItemView -> MMWebImageView (27pt icon); MMBadgeView is excluded by class.
    return ISEUniqueLeaf(owner, owner, "MMWebImageView", "MMBadgeView", 20.0, 40.0, 6.0, ISEBottomTarget);
}
static UIView *ISEFindMenu(UIView *owner) {
    // MMMenuItemView (UIButton) -> plain UIImageView (19pt icon). Animated (PAGView) items have no image.
    return ISEUniqueLeaf(owner, owner, NULL, "MMBadgeView", 12.0, 30.0, 5.0, ISEMenuTarget);
}
static UIView *ISEFindGlobal(UIView *owner) {
    // MMTableViewCell -> contentView -> leading square UIImageView (22pt); trailing 12x24 chevron
    // and 8pt MMBadgeView are excluded by geometry/class.
    UIView *content = nil;
    if ([owner isKindOfClass:UITableViewCell.class]) content = ((UITableViewCell *)owner).contentView;
    if (!content) {
        for (UIView *child in owner.subviews) {
            if (ISEIs(child, "UITableViewCellContentView")) { content = child; break; }
        }
    }
    return ISEUniqueLeaf(content, owner, NULL, "MMBadgeView", 18.0, 30.0, 6.0, ISEGlobalTarget);
}

static void ISEVisual(UIView *owner, UIView *leaf, CGFloat scale, ISETarget target) {
    if (!leaf) { ISERecord(target, ISELeafInvalid); return; }
    if (![leaf isKindOfClass:UIImageView.class]) { ISERecord(target, ISELeafInvalid); return; }
    if (!((UIImageView *)leaf).image) { ISERecord(target, ISELeafInvalid); return; }
    if (![leaf isDescendantOfView:owner] || !leaf.window) { ISERecord(target, ISELeafDetached); return; }
    CGSize size = leaf.bounds.size;
    if (!isfinite(size.width) || !isfinite(size.height) || size.width <= 0 || size.height <= 0) {
        ISERecord(target, ISELeafInvalid); return;
    }
    if (fabs(scale - 1) < 0.000001) { ISERecord(target, ISEUnitScale); return; }
    NSHashTable *leaves = objc_getAssociatedObject(owner, &ISELeavesKey);
    if (!leaves) {
        leaves = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(owner, &ISELeavesKey, leaves, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [leaves addObject:leaf];
    // Presentation-only additive transform. Model geometry, hit regions and other
    // animation keys are never modified.
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform"];
    NSValue *value = [NSValue valueWithCATransform3D:CATransform3DMakeScale(scale, scale, 1)];
    animation.fromValue = value; animation.toValue = value;
    animation.additive = YES; animation.cumulative = NO;
    animation.duration = 0; animation.fillMode = kCAFillModeBoth; animation.removedOnCompletion = NO;
    [leaf.layer addAnimation:animation forKey:ISEAnimationKey];
    ISECount(target, &ISEDiagnostics[target].effectSubmissions);
    BOOL attached = [leaf.layer animationForKey:ISEAnimationKey] != nil;
    ISECount(target, attached ? &ISEDiagnostics[target].addedPresent : &ISEDiagnostics[target].addedMissing);
    ISERecord(target, attached ? ISEAnimationAddedPresent : ISEAnimationAddedMissing);
}

static void ISEApply(UIView *owner, NSUInteger source) {
    ISETarget target = ISETargetForOwner(owner);
    if (target >= ISETargetCount) return;
    ISEDiagnostic *diagnostic = &ISEDiagnostics[target];
    ISECount(target, &diagnostic->entered);
    ISECount(target, source == 0 ? &diagnostic->layout : (source == 1 ? &diagnostic->window : &diagnostic->refresh));
    if (![NSThread isMainThread]) { ISERecord(target, ISEOffMain); return; }
    ISEConfig config = ISECurrentConfig();
    if (config.enabled) ISECount(target, &diagnostic->enabledEntered);
    if (ISEBusy) { ISERecord(target, ISEReentrant); return; }
    ISEBusy = YES;
    @try {
        [ISEOwners addObject:owner];
        ISEClear(owner);
        if (!config.enabled) { ISERecord(target, ISEDisabled); return; }
        if (!owner.window) { ISERecord(target, ISENoWindow); return; }
        UIView *leaf = nil;
        CGFloat scale = 1.0;
        if (target == ISEBottomTarget) {
            leaf = ISEFindBottom(owner); scale = ISEBound(config.bottomScale);
        } else if (target == ISEMenuTarget) {
            leaf = ISEFindMenu(owner); scale = ISEBound(config.menuScale);
        } else if (target == ISEGlobalTarget) {
            leaf = ISEFindGlobal(owner); scale = ISEBound(config.globalScale);
        }
        if (leaf) {
            ISECount(target, &diagnostic->leafFound);
            ISEVisual(owner, leaf, scale, target);
        }
    } @finally { ISEBusy = NO; }
}

// Each target has its own original IMP slot; no broad UIView/UIImageView hook.
#define ISE_SLOT(NAME) \
static IMP NAME##LayoutOld, NAME##MoveOld, NAME##ReuseOld; \
static void NAME##Layout(id s, SEL c) { ((void (*)(id, SEL))NAME##LayoutOld)(s,c); ISEApply(s, 0); } \
static void NAME##Move(id s, SEL c) { ((void (*)(id, SEL))NAME##MoveOld)(s,c); ISEApply(s, 1); } \
static void NAME##Reuse(id s, SEL c) { ISEClear(s); ((void (*)(id, SEL))NAME##ReuseOld)(s,c); ISEClear(s); ISETarget t = ISETargetForOwner(s); if (t < ISETargetCount) { ISECount(t, &ISEDiagnostics[t].reuse); ISERecord(t, ISEReuseCleared); } }
ISE_SLOT(ISEBottom)
ISE_SLOT(ISEMenu)
ISE_SLOT(ISEGlobal)
static BOOL ISEHook(Class cls, const char *name, IMP replacement, IMP *old) {
    if (*old) return YES;
    SEL selector = sel_registerName(name);
    Method method = class_getInstanceMethod(cls, selector);
    if (!ISEABI(method, 'v', 2)) return NO;
    class_addMethod(cls, selector, method_getImplementation(method), method_getTypeEncoding(method));
    MSHookMessageEx(cls, selector, replacement, old);
    return *old != NULL;
}
#define ISE_INSTALL(CLASS, NAME) do { \
Class cls = objc_getClass(CLASS); \
if (cls && [cls isSubclassOfClass:UIView.class]) { \
 BOOL l = ISEHook(cls, "layoutSubviews", (IMP)NAME##Layout, &NAME##LayoutOld); \
 BOOL w = ISEHook(cls, "didMoveToWindow", (IMP)NAME##Move, &NAME##MoveOld); \
 BOOL r = ISEHook(cls, "prepareForReuse", (IMP)NAME##Reuse, &NAME##ReuseOld); \
 ISEHooks[@CLASS] = @{ @"classPresent":@YES, @"layout":@(l), @"window":@(w), @"reuse":@(r) }; \
} else { ISEHooks[@CLASS] = @{ @"classPresent":@NO, @"layout":@NO, @"window":@NO, @"reuse":@NO }; } } while(0);
void ISEStartRuntime(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ ISEStartRuntime(); }); return; }
    if (!ISEOwners) ISEOwners = [NSHashTable weakObjectsHashTable];
    if (!ISEHooks) ISEHooks = [NSMutableDictionary dictionary];
    ISE_INSTALL("MMTabBarItemView", ISEBottom);
    ISE_INSTALL("MMMenuItemView", ISEMenu);
    ISE_INSTALL("MMTableViewCell", ISEGlobal);
}
void ISERefreshVisibleTargets(void) {
    if (![NSThread isMainThread]) { dispatch_async(dispatch_get_main_queue(), ^{ ISERefreshVisibleTargets(); }); return; }
    for (UIView *owner in ISEOwners.allObjects) ISEApply(owner, 2);
}

// Snapshot only known owners and their weak tracked leaves; never enumerate windows.
static NSDictionary *ISEDiagnosticStatus(void) {
    NSUInteger owners[ISETargetCount] = {0}, leaves[ISETargetCount] = {0}, present[ISETargetCount] = {0};
    for (UIView *owner in ISEOwners.allObjects) {
        ISETarget target = ISETargetForOwner(owner);
        if (target >= ISETargetCount) continue;
        ++owners[target];
        NSHashTable<UIView *> *tracked = objc_getAssociatedObject(owner, &ISELeavesKey);
        for (UIView *leaf in tracked.allObjects) {
            ++leaves[target];
            if ([leaf.layer animationForKey:ISEAnimationKey]) ++present[target];
        }
    }
    NSMutableDictionary *targets = [NSMutableDictionary dictionaryWithCapacity:ISETargetCount];
    @synchronized (ISESettingsController.class) {
        for (NSUInteger i = 0; i < ISETargetCount; ++i) {
            ISEDiagnostic d = ISEDiagnostics[i];
            NSMutableDictionary *reasons = [NSMutableDictionary dictionaryWithCapacity:ISEReasonCount];
            for (NSUInteger r = 0; r < ISEReasonCount; ++r)
                reasons[ISEString(ISEReasonNames[r])] = @(d.reasons[r]);
            targets[ISEString(ISETargetNames[i])] = @{
                @"entered":@(d.entered), @"enabledEntered":@(d.enabledEntered),
                @"layoutEntered":@(d.layout), @"windowEntered":@(d.window), @"refreshEntered":@(d.refresh),
                @"leafFound":@(d.leafFound), @"effectSubmissions":@(d.effectSubmissions),
                @"animationPresentImmediatelyAfterAdd":@(d.addedPresent),
                @"animationMissingImmediatelyAfterAdd":@(d.addedMissing),
                @"ownAnimationRemovals":@(d.clearRemoved),
                @"knownOwnersNow":@(owners[i]), @"trackedLeavesNow":@(leaves[i]),
                @"ownAnimationStillPresentNow":@(present[i]),
                @"lastReason":ISEString(ISEReasonNames[d.lastReason]), @"reasonCounts":reasons
            };
        }
    }
    return targets;
}
NSDictionary<NSString *, id> *ISERuntimeStatus(void) {
    if (![NSThread isMainThread]) {
        __block NSDictionary *status; dispatch_sync(dispatch_get_main_queue(), ^{ status = ISERuntimeStatus(); }); return status;
    }
    ISEConfig config = ISECurrentConfig();
    return @{@"hostVersion": [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"unknown",
             @"pluginVersion":@"0.0.1",
             @"effectivePreferences":@{@"enabled":@(config.enabled),
                 @"bottomPercent":@((long)round(100 * ISEBound(config.bottomScale))),
                 @"menuPercent":@((long)round(100 * ISEBound(config.menuScale))),
                 @"globalPercent":@((long)round(100 * ISEBound(config.globalScale)))},
             @"targets":ISEDiagnosticStatus(),
             @"evidenceVersion":@"8.0.78",
             @"evidenceTargets":@{ISEString(ISETargetNames[0]):ISEString(ISEEvidenceNames[0]),
                                  ISEString(ISETargetNames[1]):ISEString(ISEEvidenceNames[1]),
                                  ISEString(ISETargetNames[2]):ISEString(ISEEvidenceNames[2])},
             @"counterScope":@"process-lifetime-saturating-events-not-unique-views",
             @"effectProof":@"submission-and-key-presence-only-not-rendered-pixels-or-visual-success",
             @"visualTechnique":@"additive-presentation-transform-device-validation-pending",
             @"hooks":[ISEHooks copy] ?: @{}};
}
