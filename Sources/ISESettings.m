#import "ISE.h"
#import <math.h>

@interface ISEScaleCell : UITableViewCell
@property(nonatomic, strong) UILabel *titleLabel;
@property(nonatomic, strong) UILabel *valueLabel;
@property(nonatomic, strong) UISlider *slider;
@property(nonatomic, copy) NSString *preferenceKey;
@end
@implementation ISEScaleCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    self = [super initWithStyle:style reuseIdentifier:identifier];
    if (!self) return nil;
    _titleLabel = [UILabel new];
    _titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _titleLabel.adjustsFontForContentSizeCategory = YES;
    _titleLabel.numberOfLines = 0;
    _valueLabel = [UILabel new];
    _valueLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _valueLabel.adjustsFontForContentSizeCategory = YES;
    _valueLabel.textColor = UIColor.secondaryLabelColor;
    [_valueLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    _slider = [UISlider new];
    _slider.minimumValue = 50;
    _slider.maximumValue = 150;
    _slider.continuous = NO;
    _slider.accessibilityHint = @"调整后松开生效；轻点此行可以输入精确百分比";
    for (UIView *view in @[_titleLabel, _valueLabel, _slider]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:view];
    }
    UILayoutGuide *m = self.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_titleLabel.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],
        [_titleLabel.topAnchor constraintEqualToAnchor:m.topAnchor constant:4],
        [_titleLabel.trailingAnchor constraintLessThanOrEqualToAnchor:_valueLabel.leadingAnchor constant:-12],
        [_valueLabel.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
        [_valueLabel.centerYAnchor constraintEqualToAnchor:_titleLabel.centerYAnchor],
        [_slider.topAnchor constraintGreaterThanOrEqualToAnchor:_titleLabel.bottomAnchor constant:8],
        [_slider.topAnchor constraintGreaterThanOrEqualToAnchor:_valueLabel.bottomAnchor constant:8],
        [_slider.leadingAnchor constraintEqualToAnchor:m.leadingAnchor],
        [_slider.trailingAnchor constraintEqualToAnchor:m.trailingAnchor],
        [_slider.bottomAnchor constraintEqualToAnchor:m.bottomAnchor constant:-4]
    ]];
    return self;
}
@end

@interface ISESettingsController ()
@property(nonatomic) BOOL isePreferenceRefreshScheduled;
@end
@implementation ISESettingsController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"图标大小·扩展";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 80;
    [self.tableView registerClass:ISEScaleCell.class forCellReuseIdentifier:@"scale"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(preferencesChanged:)
        name:ISEPreferencesChangedNotification object:nil];
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    ISEReloadPreferences();
    [self.tableView reloadData];
}
- (NSArray<NSString *> *)keys { return @[@"bottomPercent", @"menuPercent", @"globalPercent"]; }
- (NSArray<NSString *> *)titles { return @[@"底栏 4 个图标", @"长按菜单图标", @"其他界面图标（全局）"]; }
- (void)preferencesChanged:(__unused NSNotification *)note {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self preferencesChanged:nil]; }); return;
    }
    if (self.isePreferenceRefreshScheduled) return;
    self.isePreferenceRefreshScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.isePreferenceRefreshScheduled = NO;
        NSDictionary *values = ISEPreferenceValues();
        NSArray<NSString *> *keys = [strongSelf keys];
        for (UITableViewCell *visible in strongSelf.tableView.visibleCells) {
            if ([visible isKindOfClass:ISEScaleCell.class]) {
                ISEScaleCell *cell = (ISEScaleCell *)visible;
                if (cell.slider.tracking || ![keys containsObject:cell.preferenceKey]) continue;
                NSNumber *value = values[cell.preferenceKey];
                if (cell.slider.value != value.floatValue) cell.slider.value = value.floatValue;
                cell.valueLabel.text = [NSString stringWithFormat:@"%@%%", value];
                cell.slider.accessibilityValue = cell.valueLabel.text;
                cell.slider.enabled = [values[@"enabled"] boolValue];
            } else if ([visible.accessoryView isKindOfClass:UISwitch.class]) {
                UISwitch *toggle = (UISwitch *)visible.accessoryView;
                if (!toggle.tracking) toggle.on = [values[@"enabled"] boolValue];
            }
        }
    });
}
- (void)scaleTrackingFinished:(__unused UISlider *)slider { [self preferencesChanged:nil]; }
- (NSInteger)numberOfSectionsInTableView:(__unused UITableView *)tableView { return 4; }
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 1 ? 3 : 1;
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"总开关", @"分别调整", @"恢复默认", @"适配状态"][section];
}
- (NSString *)tableView:(__unused UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"关闭时撤销本插件的缩放。三个比例默认均为 100%，不会改变微信外观。本插件与「自定义图标大小」互为补充，互不覆盖。";
    if (section == 1) return @"100% 为微信当前大小，三个界面各自独立，支持 50–150%。底栏指微信/通讯录/发现/我 四个标签；长按菜单指长按消息弹出的操作图标；其他界面指发现页、我页面等列表功能图标。松开滑块生效；轻点行可输入百分比。只缩放已识别且可见的图像，不改文字、消息图片或点击区域；过大可能与原布局重叠。";
    if (section == 2) return @"仅重置本插件的开关与三个比例，不影响微信或其他插件数据。";
    return @"适配信息基于真机 8.0.78 的视图结构证据。计数为进程累计事件，不等于唯一视图或渲染成功。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *values = ISEPreferenceValues();
    if (indexPath.section == 1) {
        ISEScaleCell *cell = [tableView dequeueReusableCellWithIdentifier:@"scale" forIndexPath:indexPath];
        NSString *key = [self keys][indexPath.row];
        cell.preferenceKey = key;
        cell.titleLabel.text = [self titles][indexPath.row];
        cell.valueLabel.text = [NSString stringWithFormat:@"%@%%", values[key]];
        cell.slider.value = [values[key] floatValue];
        cell.slider.accessibilityLabel = cell.titleLabel.text;
        cell.slider.accessibilityValue = cell.valueLabel.text;
        [cell.slider removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
        [cell.slider addTarget:self action:@selector(scaleChanged:) forControlEvents:UIControlEventValueChanged];
        UIControlEvents finished = UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel;
        [cell.slider removeTarget:self action:@selector(scaleTrackingFinished:) forControlEvents:finished];
        [cell.slider addTarget:self action:@selector(scaleTrackingFinished:) forControlEvents:finished];
        cell.slider.enabled = [values[@"enabled"] boolValue];
        return cell;
    }
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    cell.detailTextLabel.numberOfLines = 0;
    if (indexPath.section == 0) {
        cell.textLabel.text = @"启用图标大小扩展";
        UISwitch *toggle = [UISwitch new]; toggle.on = [values[@"enabled"] boolValue];
        toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:self action:@selector(enabledChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle; cell.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (indexPath.section == 2) {
        cell.textLabel.text = @"恢复全部默认设置";
        cell.textLabel.textColor = UIColor.systemRedColor;
    } else {
        NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"未知";
        cell.textLabel.text = [NSString stringWithFormat:@"微信 %@ · 查看适配信息", version];
        cell.detailTextLabel.text = ISEIsRegistered() ? @"已向微信收纳注册设置入口" : @"微信收纳注册状态待确认";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}
- (void)showSaveError {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"设置未保存"
        message:@"偏好写入未成功，已重新读取当前配置。请关闭此页后重试。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    [self preferencesChanged:nil];
}
- (void)enabledChanged:(UISwitch *)toggle {
    if (!ISESavePreference(@"enabled", @(toggle.on))) [self showSaveError];
}
- (void)scaleChanged:(UISlider *)slider {
    UIView *view = slider.superview;
    while (view && ![view isKindOfClass:ISEScaleCell.class]) view = view.superview;
    if (![view isKindOfClass:ISEScaleCell.class]) return;
    ISEScaleCell *cell = (ISEScaleCell *)view;
    NSIndexPath *path = [self.tableView indexPathForCell:cell];
    NSString *key = [cell.preferenceKey copy];
    NSArray<NSString *> *keys = [self keys];
    if (!path || cell.slider != slider || path.section != 1 || path.row < 0 ||
        (NSUInteger)path.row >= keys.count || ![key isEqualToString:keys[path.row]]) return;
    if (!ISESavePreference(key, @(round(slider.value)))) [self showSaveError];
    [self preferencesChanged:nil];
}
- (void)editPercentageAtRow:(NSInteger)row {
    if (![ISEPreferenceValues()[@"enabled"] boolValue]) return;
    NSString *key = [self keys][row];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[self titles][row]
        message:@"输入 50–150 的整数，100 表示原大小。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.text = [ISEPreferenceValues()[key] stringValue];
        field.accessibilityLabel = @"大小百分比";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSCharacterSet *invalid = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        if (!text.length || [text rangeOfCharacterFromSet:invalid].location != NSNotFound ||
            text.integerValue < 50 || text.integerValue > 150) {
            UIAlertController *error = [UIAlertController alertControllerWithTitle:@"数值超出范围"
                message:@"请输入 50–150 的整数。" preferredStyle:UIAlertControllerStyleAlert];
            [error addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:error animated:YES completion:nil];
            return;
        }
        if (!ISESavePreference(key, @(text.integerValue))) [weakSelf showSaveError];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)showRuntimeStatus {
    UIViewController *page = [UIViewController new]; page.title = @"适配信息";
    UITextView *text = [UITextView new];
    text.editable = NO; text.alwaysBounceVertical = YES;
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    text.adjustsFontForContentSizeCategory = YES;
    text.backgroundColor = UIColor.systemBackgroundColor;
    text.textContainerInset = UIEdgeInsetsMake(16, 16, 16, 16);
    NSDictionary *status = ISERuntimeStatus() ?: @{};
    NSData *data = [NSJSONSerialization dataWithJSONObject:status options:NSJSONWritingPrettyPrinted error:NULL];
    NSString *details = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"暂时没有可用状态";
    text.text = [NSString stringWithFormat:@"当前微信：%@\n图标大小扩展 0.0.1。仅对真机 8.0.78 证据中已识别的图标容器做严格匹配后加缩放动画；类或结构不符即跳过。日志不记录联系人、聊天、图片或视图地址。\n\n%@",
                 status[@"hostVersion"] ?: @"未知", details];
    page.view = text;
    [self.navigationController pushViewController:page animated:YES];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) { [self editPercentageAtRow:indexPath.row]; return; }
    if (indexPath.section == 3) { [self showRuntimeStatus]; return; }
    if (indexPath.section != 2) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认设置？"
        message:@"将关闭本插件，并把三个比例恢复为 100%。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        if (!ISEResetPreferences()) [weakSelf showSaveError];
        [weakSelf preferencesChanged:nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
@end
