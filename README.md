# IconSizeEx（图标大小·扩展）

微信图标缩放增强插件，为「自定义图标大小」主插件补上三处此前未覆盖的界面。
每个界面一个独立开关，比例各自可调，默认 100% 即完全不改变微信外观。

| 开关 | 作用对象 | 真机证据（微信 8.0.78） |
| --- | --- | --- |
| 底栏 4 个图标 | `MMTabBarItemView` ×4（微信/通讯录/发现/我） | 子视图 `MMWebImageView` 27×27 |
| 长按菜单图标 | `MMMenuItemView`（长按消息弹出的操作项） | 子视图 `UIImageView` 19×19 |
| 其他界面图标（全局） | `MMTableViewCell`（发现页、我页面等列表行） | `contentView` 内前导方形 `UIImageView` 22×22 |

## 安装

1. 设备需已越狱（RootHide 或常规 Dopamine 环境均可，包本身为 roothide scheme 构建）。
2. 安装 `com.zuotian.iconsizeex_0.0.1_iphoneos-arm64e.deb`。
3. 重启微信；设置入口在微信「我 → 设置 → 插件/收纳」中，标题为「图标大小扩展」。
4. 打开总开关后，三个滑块才会生效。

可与主插件「自定义图标大小」同时安装：本插件只处理上述三类容器，主插件处理好友/公众号/输入栏/＋面板，
两者互不覆盖。

## 设计原则

- **只改表现层**：使用 `CABasicAnimation`（`additive=YES`、`duration=0`、`fillMode=both`）在
  `layer` 上叠加缩放，模型几何、`frame`、`bounds`、点击区域、图片内容一律不动。
- **fail-closed 选叶**：图标载体必须是容器内**唯一**一个可见、有图、尺寸与方形度都在预期窗口内的
  `UIImageView`；候选数量为 0 或大于 1 即放弃，不做猜测。
- **ABI 校验**：hook 前校验类存在、是 `UIView` 子类、目标方法参数/返回类型签名匹配，任一不符即跳过该类。
- **无版本门槛**：识别完全依赖运行时结构与几何约束，不读版本号做分支，因此同一份二进制可跨 8.0.x 使用；
  结构变更时表现为「不生效」而不是崩溃。
- **复用清理**：`prepareForReuse` 前后各清一次自身动画 key，避免 cell 复用时缩放串到别的行。
- **隐私边界**：不打印日志、不采集类名样本、不枚举窗口、不读写文件、不联网；适配信息页只输出固定字段的
  进程内计数（累计事件数，非唯一视图数，也不代表渲染成功）。

## 构建

推送到 `main` 触发 GitHub Actions（`macos-15` + Xcode 16.4 + RootHide Theos 固定 commit + iPhoneOS16.5 SDK）：

1. `scripts/preflight.py --source` 审计源码树（文件白名单、SHA256、Makefile 断言、注入过滤、隐私 API）。
2. `scripts/test_model.py` 离线模型测试（默认值、范围、三目标、动画不变量）。
3. `gmake package THEOS_PACKAGE_SCHEME=roothide`。
4. `scripts/preflight.py --deb` 审计真实产物（ar 结构、control 字段、tar 成员与属主、`arm64`+`arm64e` 双切片、
   注入过滤只含 `com.tencent.xin`）。

本地复现：

```sh
python3 scripts/preflight.py --source .
python3 scripts/test_model.py
```

## 已知限制

- 比例上限 150%，过大时可能与微信原有布局重叠，属视觉叠加而非重新排版。
- 长按菜单里使用序列帧动画的项（`PAGView`）没有静态图片，会被跳过并计入 `leaf-type-or-image-or-bounds-rejected`。
- 若微信后续版本改动上述类名或图标层级，插件自动退回「不生效」，需重新采集结构后再适配。
