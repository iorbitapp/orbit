# 知止 Orbit iOS 版说明

> 创建时间：2026-12-11
> 版本：与 Android 对齐至 v1.0.2（三段式版本号，见 `版本号规则.md`）

## 平台差异（关键）

iOS 版采用**计时模式**，与 Android 的核心玩法有本质差异，这是 Apple 平台限制决定的，不是实现取舍：

| 能力 | Android（UsageStats） | iOS 版 |
|---|---|---|
| 读取前台 App 切换事件（含具体包名） | ✅ 实时 | ❌ 沙箱禁止 |
| 检测「用户离开本 App」 | ✅ 前台服务常驻 | ✅ UIApplication 生命周期（不识别具体 App） |
| 读取单个 App 使用时长 | ✅ | ⚠️ 仅 Screen Time API 聚合值，且需 Apple 特权审批 |
| 本版实现 | 事件驱动扣光子 | **倒计时 + 离开 App 中断事件 + 手动确认完成** |
| 目标应用 | 真实应用列表 | 「专注意图」标签（不读取真实应用清单） |
| 结算依据 | 事件聚合 | 计时完成 / 提前结束 / 主动保护 / 离开 App 中断事件 |

Apple 官方明确（App Store 审核 + 沙箱规则）：普通 App 无法读取用户安装了哪些 App、也无法读取其他 App 的使用明细。唯一合规路径是 FamilyControls / DeviceActivity，但：
- 需要向 Apple 申请 `Family Controls` entitlement（每个 bundle ID 单独审批）；
- 需要用户系统级 Screen Time 授权；
- 只能拿到聚合统计，拿不到逐秒的前台切换事件。

因此本版不接入 Screen Time，改用**计时模式 + App 生命周期检测 + LV 宽限**：iOS 无法知道「打开了哪个 App」，但用户离开本 App 时必然进入后台。进入后台先记为「暂离候选」，10 秒宽限内回到 App（典型为只回主屏、没有其它操作）会撤销，**不算退出**；超过宽限仍在后台才上报 `events:batch` 中断事件，由服务端按规则结算扣除。锁屏/息屏始终不中断。**所有账户、光子账本、支付、规则确认、结算、申诉链路完全对齐后端，只有"事件来源"不同**。宽限时长可用 DEBUG 环境变量 `ORBIT_DEBUG_HOME_GRACE=<秒>` 覆盖，便于自动化验收。

## 工程结构

```
ios/
├── OrbitApp.xcodeproj/project.pbxproj   # Xcode 工程（17 个 Swift 文件）
├── OrbitApp.xcconfig                    # baseUrl / bundle id / 版本号配置
└── OrbitApp/
    ├── OrbitApp.swift                   # App 入口 + 导航 + Tab
    ├── Resources/
    │   ├── Info.plist                   # 显示名「Orbit」/ ATS / baseURL
    │   └── Assets.xcassets/AppIcon.appiconset  # 应用图标（1024 原图 + 全尺寸）
    ├── Core/
    │   ├── Models/OrbitModels.swift     # 全部 DTO（对齐 Android OrbitApi.kt）
    │   ├── Network/OrbitAPI.swift       # URLSession 封装，接口方法
    │   ├── Platform/FocusLifecycleMonitor.swift  # 离开 App 检测 + 中断事件上报
    │   └── Storage/                     # OrbitStore 持久化 + OrbitViewModel
    ├── Features/
    │   ├── Setup/SetupScreen.swift      # 开启专注（两步配置）
    │   ├── Focus/FocusScreen.swift      # 计时中 + 结算
    │   ├── Home/HomeScreen.swift        # 今日
    │   ├── Records/RecordsScreen.swift  # 记录
    │   ├── Photon/                      # 光子 + 充值
    │   └── Settings/                    # 我的 + 账户 + 订阅 + 隐私同意 + 结果
    └── UI/
        ├── Components/                  # GlassCard / 按钮 / 悬浮半透明底栏（官方 glassEffect）
        └── Theme/OrbitTheme.swift       # 与 Android 一致的配色
```

## 编译与运行

前置条件：
1. **同意 Xcode 许可 + 切换开发者目录**（本会话沙箱无法执行 sudo，需在本机终端手动跑一次）：
   ```bash
   sudo xcodebuild -license accept
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```
   若 `xcodebuild` 报 “active developer directory ... is a command line tools instance”，说明它仍指向 CommandLineTools，执行上面第二条即可。
2. Xcode 27.2（已安装），iOS 17+ SDK，并安装对应版本的 iOS 模拟器运行时（见下）。

编译到模拟器：

```bash
cd ios
xcodebuild -project OrbitApp.xcodeproj \
  -scheme OrbitApp \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ./DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  OTHER_SWIFT_FLAGS='-Xfrontend -disable-sandbox' \
  build
```

> 说明：`OTHER_SWIFT_FLAGS='-Xfrontend -disable-sandbox'` 是**自动化环境专用**参数。受限沙箱里 SwiftUI 的 `@State` 等宏插件（`swift-plugin-server`）会因 `sandbox_apply: Operation not permitted` 失败，加此参数可绕过；本机终端手动编译通常不需要。

模拟器运行时：切换 Xcode 版本后旧版 iOS 15/16 运行时会失效，需用 `xcodebuild -downloadPlatform iOS` 下载当前 Xcode 对应的 iOS 27.2 运行时（约 8GB），下载完成后 `xcrun simctl list devices available` 才会列出可用设备。

运行（选一个可用模拟器）：

```bash
xcrun simctl list devices available | grep iPhone
xcrun simctl boot <设备UDID>
xcrun simctl install booted DerivedData/Build/Products/Debug-iphonesimulator/OrbitApp.app
xcrun simctl launch booted com.iorbitapp.orbit
```

## 真机调试（安装到自己的 iPhone）

### 前置条件

| 项 | 要求 | 说明 |
| --- | --- | --- |
| iPhone 系统 | **iOS 17.0 或更高** | 工程 `IPHONEOS_DEPLOYMENT_TARGET = 17.0`，低于此版本装不上 |
| Mac | 已装 Xcode 27.2 | 需能覆盖手机的系统版本 |
| 账号 | Apple ID 即可，无需付费 | 见下方"免费 vs 付费" |
| 数据线 | USB 连接（首次必须） | 首次配对后可用 Wi-Fi 调试 |

**免费 Apple ID 足够跑通本项目**：本版采用计时模式，不依赖 `FamilyControls` / `DeviceActivity` 等需 Apple 特批的 entitlement，也不需要推送、健康数据、iCloud，只用网络请求。因此个人免费账号签名即可完整运行全部功能。

### 免费账号 vs 付费开发者账号

| | 免费 Apple ID | 付费开发者账号（¥688/年） |
| --- | --- | --- |
| 签名有效期 | **7 天**，过期 App 打不开，需重新用 Xcode 装一次 | 1 年 |
| 可注册设备数 | 每年 3 台 | 100 台 |
| TestFlight / 上架 | 不支持 | 支持 |
| 能力（entitlement） | 仅基础能力 | 全部（推送、HealthKit 等） |
| 适用 | 自用调试 | 内测分发、上架 |

### 步骤一：Xcode 登录 Apple ID

1. 打开 Xcode → 菜单 `Xcode > Settings…`（旧版为 Preferences）→ **Accounts** 标签。
2. 左下角 `+` → 选 **Apple ID** → 输入 Apple ID 与密码 → 完成双重认证。
3. 登录后左侧会显示你的账号，右侧 `Team` 列表里能看到个人团队（形如 `你的名字 (Personal Team)`）。

> 这一步必须你本人操作：需要 Apple ID 密码与手机上的 6 位验证码，无法脚本化。

### 步骤二：连接 iPhone 并开启开发者模式

1. USB 线连接 iPhone 与 Mac。手机上弹出「要信任此电脑吗？」→ 点**信任**并输入锁屏密码。
2. iPhone 上打开 **设置 > 隐私与安全性 > 开发者模式** → 打开开关 → **重启手机** → 重启后弹窗点「打开」并输入密码。
   - 该入口只在手机**连接过 Xcode / 安装过描述文件后**才会出现；如果找不到，先做步骤四的第一次运行，再回来开。
3. 确认 Mac 识别到设备：
   ```bash
   xcrun devicectl list devices
   ```
   真机会显示 `available` / `connected`，且 `Reality` 列为 `physical`（模拟器显示 `simulated`）。

### 步骤三：配置签名（关键一步）

当前 `ios/OrbitApp.xcconfig` 里 `DEVELOPMENT_TEAM =` 是**空值**，必须填上，否则报
`Signing for "OrbitApp" requires a development team`。

**方式 A：Xcode 图形界面（推荐）**

1. `File > Open` 打开 `ios/OrbitApp.xcodeproj`。
2. 左侧选项目 → TARGETS 选 `OrbitApp` → **Signing & Capabilities** 标签。
3. 勾选 **Automatically manage signing**。
4. **Team** 下拉选择你的 `Personal Team`（免费）或公司团队。
5. 若报 Bundle Identifier 被占用，把 `Bundle Identifier` 改成全局唯一值，例如 `com.你的名字.orbit`（免费账号下这个 ID 必须没被别的团队注册过）。
6. 配置会自动写入 `project.pbxproj`，无需手改。

**方式 B：改 xcconfig（适合命令行 / CI）**

1. 查 Team ID：Xcode → Settings → Accounts → 选中账号 → 右侧团队列表里的 10 位 ID；或登录 [developer.apple.com/account](https://developer.apple.com/account) → Membership 查看。
2. 编辑 `ios/OrbitApp.xcconfig`：
   ```
   DEVELOPMENT_TEAM = ABCDE12345
   ```
3. 免费账号还需保证 `PRODUCT_BUNDLE_IDENTIFIER` 唯一，必要时同步改这一行。

### 步骤四：运行到真机

**方式 A：Xcode 点运行**

1. 顶部工具栏的设备选择器里选你的 iPhone（不再是模拟器）。
2. 点 ▶️ Run（`⌘R`）。
3. 首次会显示 `Preparing device…` 并拷贝调试支持包，iPhone 17 系列约 2–5 分钟，请勿拔线。
4. 编译完成后 App 自动启动。

**方式 B：命令行**

```bash
cd ios
# 先确认设备已连接
xcrun devicectl list devices

xcodebuild -project OrbitApp.xcodeproj \
  -scheme OrbitApp \
  -configuration Debug \
  -destination 'platform=iOS,id=<设备UDID>' \
  -derivedDataPath ./DerivedData \
  -allowProvisioningUpdates \
  build

# 安装（derivedDataPath 下的 .app）
xcrun devicectl device install app \
  --device <设备UDID> \
  DerivedData/Build/Products/Debug-iphoneos/OrbitApp.app
```

- `-allowProvisioningUpdates` 让 xcodebuild 自动创建/更新描述文件，**缺了它命令行签名会失败**。
- 真机构建产物在 `Debug-iphoneos/`（模拟器是 `Debug-iphonesimulator/`），不能用模拟器产物装真机。
- UDID 用 `xcrun devicectl list devices` 输出的 `Identifier` 列。

### 步骤五：首次打开被拦截的处理

首次运行若 App 图标是灰的、点开提示「未受信任的开发者」：

1. iPhone 打开 **设置 > 通用 > VPN 与设备管理**。
2. 在「开发者 App」下点你的 Apple ID。
3. 点 **信任 "你的 Apple ID"** → 确认。
4. 回到桌面重新打开 App。

### 真机联调注意点

- **后端地址**：`Info.plist` 已写死 `http://1.15.102.120:8000/`，且为该 IP 加了 ATS 例外，手机连 4G 或任意 Wi-Fi 都能访问（不要求与 Mac 同网段）。
- **验证连通**：手机浏览器打开 `http://1.15.102.120:8000/api/v1/health`，应返回 `{"status":"ok"}`。若打不开，先查腾讯云安全组 8000 端口。
- **清空数据重测同意页**：删掉 App 重装即可（`token` 与 `consent` 存在 UserDefaults，卸载会清除）。
- **7 天过期**：免费账号签名到期后 App 闪退/打不开，重连 Mac 用 Xcode 再 Run 一次即可，数据不丢（服务端账户仍在，重装后用同一 `device_id` 会新建匿名账户，光子从 500 起）。
- **不要用模拟器产物**：`Debug-iphonesimulator` 的 `.app` 是 arm64-simulator 架构，装到真机会报 `The application does not have a valid signature` 或直接安装失败。

### 常见报错对照

| 报错 | 原因 | 处理 |
| --- | --- | --- |
| `Signing for "OrbitApp" requires a development team` | `DEVELOPMENT_TEAM` 为空 | 按步骤三填 Team |
| `No profiles for 'com.iorbitapp.orbit' were found` | 未开自动签名或 ID 被占 | 勾 Automatically manage signing；改唯一 Bundle ID |
| `The application does not have a valid signature` | 把模拟器产物装到了真机 | 改用 `Debug-iphoneos` 产物 |
| `Unable to install ... developer mode disabled` | 未开开发者模式 | 设置 > 隐私与安全性 > 开发者模式 |
| App 打开即闪退（签名 7 天后） | 免费证书过期 | 用 Xcode 重新 Run |
| 页面显示「离线」 | 手机访问不到后端 / ATS | 浏览器测 health 接口；确认 Info.plist 的 ATS 例外仍在 |

## 后端连接

默认指向联调服务器 `http://1.15.102.120:8000/`，配置在 `ios/OrbitApp.xcconfig` 的 `ORBIT_BASE_URL`。

修改后端地址只需改这一行，然后清理 DerivedData 重编译。正式上线时改为 `https://你的域名/`（需完成 ICP 备案，见 `域名与备案说明.md`）。

> 注意：iOS 默认 ATS 阻止明文 HTTP。`Info.plist` 已为联调 IP `1.15.102.120` 添加 `NSAppTransportSecurity` 例外（Debug 联调用）；正式版切 HTTPS 后可移除该例外。
>
> 两个已修复的坑（2026-12-12）：
> 1. `ORBIT_BASE_URL` 原先用 `$(ORBIT_BASE_URL)` 从 xcconfig 展开，但 URL 里的 `//` 被 xcconfig 当注释，构建后只剩 `http:`。现改为 Info.plist 直接写死联调地址，xcconfig 中的值加引号。修改后端地址时需同步改 Info.plist 与 xcconfig 两处。
> 2. 没有 ATS 例外时真机/模拟器请求 HTTP 会报 `App Transport Security policy requires the use of a secure connection`，页面显示“离线”。已加例外解决。

### 真机专项坑（2026-12-13）

- **签名设置必须写进 pbxproj**：只写 xcconfig 的 `DEVELOPMENT_TEAM` 在 GUI 构建时不生效，产物是 `code object is not signed at all`，装真机报 `No code signature found`。已在 target 的 Debug/Release buildSettings 显式写入 `CODE_SIGN_IDENTITY = "Apple Development"` + `DEVELOPMENT_TEAM = 484DUD7MWQ` + `CODE_SIGN_STYLE = Automatic`。`xcodebuild` 命令行读不到 GUI 新登录的账号（偏好同步延迟），但 profile 落盘后直接用本地 profile 签名即可，无需 `-allowProvisioningUpdates`。
- **深色模式白底白字（已按规范重做）**：早期用 `.preferredColorScheme(.light)` 全局锁浅色规避白底白字，但这不符合 iOS 外观跟随规范。现已移除全局锁定，改为在 `OrbitTheme` 定义基于 `UITraitCollection` 的动态语义色，页面/组件全部使用语义色；系统切换浅色/深色时自动重绘。详见下方「浅色/深色模式适配规范」。
- **真机截图**：`xcrun devicectl device capture screenshot --device <UDID> --destination <path>`；安装 `device install app`；启动 `device process launch --terminate-existing <bundleid>`。首次启动需在手机「设置 > 通用 > VPN 与设备管理」信任开发者证书。
- 以上均已真机验证（iPhone 17 Pro「青苹果」，iOS 27）：App 成功启动、同意页文字清晰、签名 profile 绑定设备 UDID。

### 浅色/深色模式适配规范（2026-12-13）

- **不锁外观**：`OrbitApp.swift` 不再使用 `.preferredColorScheme(.light)`，App 跟随系统设置；`Info.plist` 未指定 `UIUserInterfaceStyle`，即系统自动。
- **动态语义色**：`ios/OrbitApp/UI/Theme/OrbitTheme.swift` 中的 `ink / subInk / mist / primaryContainer / surfaceVariant / outline / cardFill / cardBorder / 背景渐变` 均通过 `Color(uiColor: UIColor { traits in ... })` 提供浅色与深色两套值。系统切换外观时 SwiftUI 自动重绘，无需手动监听或重启。底栏玻璃色也走同一套语义色，见下方章节。
- **品牌色与文字对比度**：`indigo` 作为按钮/进度条填充保持与 Android 一致；文字与图标改用高对比的 `accent / mintText / amberText / errorText`，避免深色模式小字发暗。品牌填充上的白字统一用 `OrbitTheme.onBrand`，Toast 彩色底上的前景用 `toastText`（深色模式状态色变亮后自动改深字）。
- **玻璃导航**：底栏改为支付宝风格半透明悬浮胶囊，iOS 26+ 用官方 `glassEffect / GlassEffectContainer / glassEffectID`，旧系统降级为 `.ultraThinMaterial`，详见下方「支付宝风格半透明悬浮底栏」。
- **系统控件**：`TextField / Toggle / Alert` 使用系统默认动态颜色，仅在 `Toggle.tint` 与 `SwitchToggleStyle(tint:)` 传入 `OrbitTheme.accent`。
- **验证**：`xcodebuild ... -sdk iphonesimulator` **BUILD SUCCEEDED**；iPhone 17 与 iPhone 18 Pro 模拟器分别执行 `xcrun simctl ui <udid> appearance light|dark` 并重启 App 截图，确认「今日页」「隐私同意页」在两种模式下背景/卡片/文字/底栏均清晰可读，无白底白字或黑底黑字。
- **新增页面约定**：不得写死 `Color.white/black` 作为背景或正文色；新增文字优先继承系统 `.primary`，或使用 `OrbitTheme.ink / subInk`，状态文字使用带 `Text` 后缀的语义色。

### 支付宝风格半透明悬浮底栏（2026-12-13）

- **视觉目标**：参考支付宝深色模式底栏——窄胶囊、半透明、贴底悬浮，图标/文字清晰。默认**没有常驻的圆或光晕**；按住图标时才出现**无色透明液态玻璃**「水滴 / 透镜」放大效果（不再带蓝色 tint）。浅色偏白、深色偏抬升面，低透明度让下方内容隐约可见。
- **官方 API**：iOS 26+ 用 `GlassEffectContainer` + `.glassEffect(.regular.tint(glassBarTint).interactive(true), in: Capsule())` 绘制胶囊；按住时的水滴用 `WaterDropLens` + `.glassEffect(.regular.interactive(true), in: Capsule(style: .continuous))`（**无 tint**，系统自带透明折射与高光；形状为 72×50 横向椭圆），放大图标用主题自适应色 `glassSelectedLabel` 保证深浅色下都清晰。iOS 25 及更早降级为 `.ultraThinMaterial` 胶囊 + 超薄材质横向椭圆 + 细白描边（透明玻璃，非蓝色实心圆）。不需要 `glassEffectID`（水滴是单一视图靠连续 offset 跟手，非跨视图形变）。
- **实现**：`TabView(selection:)` 只管页面与 selection；四个分区各自持有 `NavigationStack`。原生 tabBar 通过 `.toolbar(.hidden, for: .tabBar)` **加** `UITabBar.appearance().isHidden = true` 双重隐藏——后者必须，否则 iOS 27 会留下一个空的玻璃胶囊。自绘 `OrbitGlassTabBar` 覆盖在 ZStack 底部，`tabs.padding(.bottom, 84)` 避免内容被遮挡。
- **图标与选中**：填充版 SF Symbols `sunrise.fill / chart.bar.fill / bolt.fill / person.crop.circle.fill`；默认选中态只把图标与文字变成 `glassSelectedLabel` 蓝色，未选中走 `glassIcon / glassLabel` 语义色，**不叠加任何实心圆**（此前常驻实心蓝圆会盖住图标、挡住底栏，已删除）。
- **左右滑动**：`TabSwipeModifier` 挂在整屏 ZStack 而非单个 Tab 内容，因此内容区也能滑动。仅当前分区根页面响应，详情/form 页不误切；保留左边缘 28pt 给系统返回手势；阈值 60pt 且水平位移占优 1.8 倍。切换只改 selection，并加 `.sensoryFeedback(.selection)` 触觉确认。
- **按住底栏出现「水滴」放大（支付宝式）**：`OrbitGlassTabBar` 自身有 `DragGesture(minimumDistance: 0)`，手指一按下即触发。核心原则是**图标与文字始终固定在各自位置，绝不跟手移动**；按住时只有无色透明玻璃水滴 `WaterDropLens` 出现并跟着手指连续滑动。水滴是**横向椭圆**（72×50，`Capsule`，由早期正圆 48×48 放大拉宽而来）、**原地放大、不做上移**：图标区 42pt 中心在 y = 21，`lensOffsetY = 21 - 高度/2` 让两者中心完全重合，底边恰好停在文字上方不遮 label（早期 `.offset(y: -20)` 上凸版本已按用户反馈移除）；容器内 30pt 主题自适应色放大图标 + 顶部高光弧。滑动到两 Tab 之间时 `lensStretch` 让椭圆**横向拉伸、纵向略收**（果冻形变，中心不变、精确跟手）；放大图标用 `.contentTransition(.symbolEffect(.replace))` 平滑替换，不再瞬间跳变。出场/跟手/吸附分别为 `.spring(0.26,0.7)` / `.spring(0.10,1.0)`（抹平采样抖动又不粘手）/ `.spring(0.34,0.78)`，出场收回用非对称 spring transition；底栏容器高度 84pt 与胶囊一致。水滴位置由连续量 `highlightPos` 决定，采用**手指绝对坐标定位**而非累加位移：`pos = (value.location.x - originX) / tabWidth - 0.5`，`originX = barHorizontalPadding(16) + tabRowPadding(8)`，因此按住任意图标水滴直接落在手指所在 Tab，不会先跳回上次选中项（早期用 `dragStartPos = highlightPos` 累加位移的实现会导致"总跳到两侧"，已修复）。`visualIndex = highlightPos.rounded()` 决定放大哪个图标、哪个原图标隐藏、以及文字变蓝。松手时水滴收回，`highlightPos` 吸附到最近整数 Tab 并一次性切换 selection。底部 110pt 起点被整屏手势排除，避免同一次拖拽触发两次切换；拖拽中禁用按钮点击，普通点击直接切换仍正常。
  - DEBUG 截图钩子：`SIMCTL_CHILD_ORBIT_DEBUG_DROP=<pos>`（如 `1`、`2`、`1.5`）模拟按住态并指定水滴连续位置，用于验证默认/按住两态与跟手中间态。
- **验证**：Xcode 27.2 / iOS 27.2 模拟器与真机 **BUILD SUCCEEDED**；默认态截图确认无遮挡圆圈、四图标清晰、选中项变蓝；`ORBIT_DEBUG_DROP=0 / 2` 截图确认水滴在图标原地放大、不上凸、文字完整可见；`=1.5` 截图确认水滴能连续停在两图标之间跟手。DEBUG 构建另可用 `SIMCTL_CHILD_ORBIT_DEBUG_TAB=records|photon|home` 预选 tab。

### App 图标（2026-12-13）

- 采用用户提供的蓝色玻璃水滴 + 双星芒 1024×1024 原图。原 PNG 为 RGBA，actool 不允许 alpha 通道，已合成为不透明 RGB 后用 `sips` 生成 iOS 全套尺寸（20/29/40/60/76/83.5/1024，含 @1x/@2x/@3x），放在 `ios/OrbitApp/Resources/Assets.xcassets/AppIcon.appiconset/`。
- `Assets.xcassets` 已加入 `project.pbxproj` 的 Resources build phase；Debug/Release 的 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` 保持不变。构建产物内确认 `AppIcon60x60@2x.png`、`AppIcon76x76@2x~ipad.png`、`Assets.car` 及 Info.plist 的 `CFBundleIconName = AppIcon`；模拟器主屏截图确认图标已显示（iOS 18+ 会自动叠加圆角/玻璃样式）。
- **边界**：Reduce Transparency / Increase Contrast 由系统 `glassEffect` 自动处理。自动化环境无 UI 注入权限，手势逐帧动画未录屏，仅验证 selection 切换后的最终呈现；滑动阈值与根页面限制由代码约束保证。

### 离开 App 检测与中断结算（2026-12-13）

- **问题**：此前 iOS 专注只有手动「提前结束」算退出，专注期间打开其它 App 检测不到、也没有任何中断或扣除。
- **实现**：`ios/OrbitApp/Core/Platform/FocusLifecycleMonitor.swift`（`FocusLifecycleMonitor`，由 `OrbitViewModel` 持有并在 init 时 `configure()`）：
  - 监听 `UIApplication.didEnterBackgroundNotification` / `willEnterForegroundNotification`；每次进入后台记录一条「暂离候选」（起始时间、固定 `eventId`、**唯一 `appToken`**）到 `UserDefaults` 队列，宽限期内回前台撤销（回主屏不算退出），超时才上报。队列避免快速多次进出互相覆盖。
  - **锁屏排除**：`protectedDataWillBecomeUnavailableNotification` 与 `UIApplication.shared.isProtectedDataAvailable` 判定为锁屏/息屏时清除离开段，不做中断，保持「息屏/锁屏不影响计时」。
  - **误触过滤**：离开不足 `touch_threshold_sec`(3s) 不上报；后台任务被提前唤醒且仍在后台时保留该段，等稍后或回前台补报。
  - **上报**：`OrbitAPI.uploadEvents` → `POST /api/v1/sessions/{id}/events:batch`，事件 `category=short_video`、`app_token=external_app_<唯一后缀>`、`source=app_lifecycle`、`confidence=0.9`，时间与 `plannedEndAt + 60s` 对齐服务端 grace 窗口；`appToken` 每次唯一是关键——服务端 `dedup_key = session + app_token + category + 60s桶`，若写死 `external_app` 会把同一分钟内的多次切走合并成一次（实测第 2 次被判 duplicate 吞掉）。`eventId` 固定保证同一段离开在后台上报 / 回前台 / 重启补报时幂等。
  - **即时反馈 + 后台尽力上报**：进入后台瞬间灵动岛即切到 `away`（文案「离开检测中 / 正在检测离开 · 返回 Orbit 可撤销」），让用户立刻看到检测已启动。`beginBackgroundTask` + 最多 30 次间隔 1 秒的 flush；`homeGrace` 默认 **10 秒**（回主屏宽限，兼顾宽容与切其它 App 的及时判定），宽限期内回前台撤销候选、不算中断；超过宽限仍不回来才判定为中断。**判定为中断的瞬间立即本地计数 + Toast + 灵动岛 `interrupted` + 本地通知**，不依赖网络上报是否成功（网络慢也能及时提醒）；上报仅负责服务端记账。计数用持久化 `orbit_counted_interruption_events` 按 `eventId` 去重，服务端重传返回 `duplicates` 也不会重复计数/提醒（修复「次数不对」）。回前台时若已超时但候选仍在（例如后台上报失败），强制补报；专注页 `onAppear` 再兜底一次。
  - **结算联动**：`OrbitViewModel.settleActive` 先 `await focusMonitor.flush(force: true)` 再调用 settle，跳过宽限确保服务端结算时读得到事件；`protectActive` 与会话结束会清除残留段。App 启动时 `configure()` 也会补报被杀进程遗留的段。
  - **灵动岛适配**：新增 `OrbitFocusWidget` Widget 扩展（ActivityKit / Dynamic Island + 锁屏横幅）与共享模型 `FocusActivityAttributes`。`FocusLiveActivity` 在 `beginSession` 启动 Live Activity，按 `focusing / away / interrupted` 更新阶段、倒计时、预扣光子与中断次数，`endSession` 收起；点击灵动岛/横幅通过 `orbit://focus` 回到 App。模拟器可确认 `LiveActivity started`，灵动岛视觉需在真机查看。
  - **违规扣除开关**：开启专注页的「违规扣除」不再只是说明，状态写入 `orbit_punishment_enabled`；关闭时只提示中断、不上传事件。
- **UI**：`FocusScreen` 展示「已中断 N 次」状态胶囊与卡片计数、文案改为「切到其它 App 记为中断，仅回主屏不算退出，状态显示在灵动岛」；`SetupScreen` 同步规则说明，提前结束弹窗列出中断次数。
- **按分钟计费与积分不足**：服务端规则新增 `photons_per_minute = 10`（100 光子 / 10 分钟），`POST /sessions` 的 `hold_amount` 由服务端按 `ceil(duration_sec/60)*10` 统一计算，旧客户端传值被忽略；余额不足返回 `INSUFFICIENT_PHOTONS` 并带 `required/available/shortfall/action=RECHARGE`。`SetupScreen` 实时展示本次预扣、计费标准和差额，并提供「去充值」入口；iOS 网络层已修正把 403 一律当登录过期的问题，业务 403 会正确解析 `details`。
- **免费与会员积分**：新账户默认赠送 500 光子（原 1000）；会员订阅生效后每自然月自动发放 5000 光子（`MEMBER_MONTHLY_GRANT` 流水，按 user+月份幂等），充值光子仍正常累计。光子流水 API 的 `amount` 已按类型返回带符号值：充值/奖励/返还/会员赠送为 `+`，封存/违规扣除/提前退出为 `-`；三端 UI 与 `typeLabel` 已同步。
- **验证**（Xcode 27.2 / iOS 27.2 模拟器 + 公网后端 1.15.102.120）：
  - DEBUG 钩子 `SIMCTL_CHILD_ORBIT_DEBUG_LEAVE=<秒>` 模拟离开、`SIMCTL_CHILD_ORBIT_DEBUG_SESSION=<sessionId>` 指定服务端会话、`SIMCTL_CHILD_ORBIT_DEBUG_TOKEN=<token>` 指定验收 token、`SIMCTL_CHILD_ORBIT_DEBUG_HOME_GRACE=<秒>` 覆盖回主屏宽限、`SIMCTL_CHILD_ORBIT_DEBUG_ROUTE=setup` 直接打开开启专注页、`SIMCTL_CHILD_ORBIT_DEBUG_LIVE=1` 启动灵动岛（仅 DEBUG 生效）。
  - 模拟 8 秒离开：`flush uploaded accepted=1`，结算返回 `D=10` 且 `deductions` 含 `VIOLATION_DEDUCT`，首页「今日扣除」从 0 变 10。
  - 真实前后台切换（`simctl openurl` 打开 Safari → `simctl launch` 回 Orbit）：`ORBIT_DEBUG_HOME_GRACE=2` 下，1 秒内回到 App → 日志 `foreground within home grace, cancel pending`，结算 `D=0`（回主屏不算退出）；等待 7 秒再回 → 后台 `flush uploaded accepted=1`，结算 `D=10`（切到其它 App 记为中断）。
- **锁屏处理**：锁屏 / 息屏**不算中断**。`protectedDataWillBecomeUnavailableNotification` 到达时清除全部离开候选并标记锁屏，解锁（`protectedDataDidBecomeAvailable`）只复位标记、不补报；`upload()` 中检测到 `leaveLocked` 或数据保护不可用时同样丢弃该段。因此「锁屏 → 解锁 → 仍在后台」不会产生中断事件。
- **回主屏处理**：`homeGrace` 10 秒宽限内回到 App 一律撤销候选、不算中断；仅超过宽限仍在后台才判定为切到其它 App。
- **边界**：无法识别具体 App 名称/使用时长（需 Family Controls 特权）；锁屏与回主屏按上述规则排除后，检测基于「离开 Orbit 的生命周期 + 10 秒宽限」；后台任务约 30 秒，长期离开靠回前台 / 结算时补报。

### 呼吸放松（2026-12-18）

- 入口：今日页「呼吸放松」卡片 → `Route.relax` → `Features/Relax/RelaxScreen.swift`（`.navigationBarBackButtonHidden(true)` 避免与自定义返回箭头重复）。
- 节奏引导：`BreathPatternDto` 由 `/api/v1/relax/config` 下发（吸/屏/呼/屏各阶段秒数），引导圆随阶段 `.scaleEffect` + `.easeInOut` 动画，阶段文字与倒计时同步；`RelaxConfigDto.fallback` 内置兜底，后端未部署/弱网仍可离线用。
- 自然声：`Core/Platform/RelaxAudioEngine.swift` 读取 `Resources/Ambience/*.pcm`（Mixkit 免费许可真实田野录音，22.05kHz / 16-bit 单声道无缝循环），用 `AVAudioSourceNode` 循环播放，最多 3 路混音、逐路音量平滑过渡；内置资源、离线可用。App 退到后台/结束时 `audio.stop()`。
- 计时与上报：1~60 分钟横向 Slider（步长 1 分钟，`relax-v2` 的 `max_timer_sec=3600` / `timer_step_sec=60`），练习中显示总进度条与当前阶段细进度条；完成/结束时按 `idempotency_key` POST `/api/v1/relax/sessions`，并刷新 `/relax/stats` 统计卡片。
- 阶段反馈：吸气/屏息/呼气/呼后屏息各有独立柔和合成 PCM 提示音（392→523 / 262→247 / 494→330 / 294→277 Hz，单频滑音低音量）与 `UIImpactFeedbackGenerator` 触感；`AVAudioSession` 显式 `.playback + .mixWithOthers`，避免静音键吞掉自然声。
- 验证：真机 + 模拟器 BUILD SUCCEEDED，`ORBIT_DEBUG_ROUTE=relax` 可直接打开该页截图。

### 液态玻璃底栏 —— 按官方指导定稿（2026-12-18 ~ 12-20）

- **结论（现行方案，取代下方旧「水滴」描述）**：按 Apple《Applying Liquid Glass to custom views》/ WWDC25 session 323 / Apple DTS 官方答复重写。**选中项常驻一块官方交互式玻璃胶囊**——DTS 明确 "the selected capsule is the system-standard visual indicator for the active tab"；点击由 `.interactive(true)` 给出系统液态反应（缩放/摆动/闪烁 + 手指下的光），按住放大，tab 间移动由 `glassEffectID` + `matchedGeometry` 做官方玻璃形变。之前"默认无常驻圆、仅按住才出现水滴"是自绘模拟，不符合官方指导，已废弃。
- **iOS 27 事实**：SDK **没有新增玻璃 API**，`Glass` / `glassEffect` / `GlassEffectContainer` 自 26.0 未变；27 SDK 编译时材质自动精修（更多扩散、更暗边缘、更亮镜面高光），系统「Liquid Glass 外观」滑块自动作用于标准玻璃。27 新增的 chrome 类 API（`toolbarMinimizationBehavior`、`TabRole.prominent` 等）自绘悬浮底栏用不上。
- **结构（官方 GlassEffectContainer）**：最外层 `GlassEffectContainer(spacing: 10)` 里**并列**两块玻璃——常驻底栏胶囊 `.clear`（v1.2.3 起，比 `.regular` 更透、磨砂底更弱，接近纯透明玻璃；`glassEffectID("orbit.tabbar.capsule")`）与选中胶囊 `.regular.interactive(true)`（`glassEffectID("orbit.tabbar.lens")` + `glassEffectTransition(.matchedGeometry)`，Reduce Motion 用 `.identity`）。选中胶囊是**真正接收触摸的 Button**，不再 `allowsHitTesting(false)`；`glassEffect` 放在所有影响外观/布局的 modifier 之后（官方顺序要求，它会捕获 content 送容器渲染）。
- **不自绘光学**：折射色散、暗边缘、镜面高光、手指下的光全部由系统材质绘制，代码零自绘描边/渐变/高光弧（"glass can't sample glass"，玻璃叠玻璃被官方禁止）。tab 内容只是普通 Button，不额外叠玻璃（早期把透镜塞进胶囊 content 被捕获裁剪 → 下溢不对称，已修）。
- **未启用 `glassEffectUnion`**：它会把多个玻璃几何并成单一形状、抹掉单个 tab 被按下时的透镜，与官方选中胶囊形态冲突。
- **交互**：胶囊静止尺寸 = 底栏胶囊高（`lensBaseHeight=52`、宽约 tab 宽 1.10 倍）；按住以中心为锚点放大 `lensHeldScale=1.16`，与底栏胶囊同心 → 上下对称溢出（修复"只在上面出来一点"的不对称）；图标与文字一起原地放大、不上移。手指绝对定位 `pos = (location.x - barHorizontalPadding)/tabWidth - 0.5`，滑到哪跟到哪、不跳两侧；两 tab 间 `lensStretch` 横向拉伸；松手吸附最近 Tab 并切换 selection。点击图标直接切换。
- **DEBUG 钩子**：`SIMCTL_CHILD_ORBIT_DEBUG_DROP=<pos>`（如 `1`/`3`）注入按住态并指定位置，用于截图验证；DEBUG 另可用 `SIMCTL_CHILD_ORBIT_DEBUG_TAB=records|photon|home` 预选 tab。
- **验证**：iOS 27.2 模拟器与真机「青苹果」（iOS 27.4，**Liquid Glass 滑块 0%**）均 BUILD SUCCEEDED，真机已安装启动；真机截图确认静止态选中胶囊常驻、按住态胶囊放大跟手并在 tab 间液态移动、上下对称、无色透明（跟随系统滑块）、文字不遮挡。

## 已实现功能（对齐 Android）

- 隐私同意 → 匿名账户创建 → 自动连接远程后端
- 四个 Tab：今日 / 记录 / 光子 / 我的（支付宝风格半透明悬浮底栏 + 填充 SF Symbols）
- 开启专注：模式 / 时长（1~60 分钟横向 Slider 自定义，与呼吸页一致；预扣按分钟实时联动）/ 专注意图 / 规则确认
- 计时专注：倒计时 / 完成结算 / 提前结束 / 主动保护 / 离开 App 中断检测与违规扣除
- 光子账本、流水明细、充值下单与联调模拟支付
- 记录页：统计概览 / 近 7 日趋势 / 最佳时段
- 账户：手机号绑定 / 实名认证（测试供应商）
- 数据持久化（UserDefaults，对齐 Android Room/DataStore 的职责）
- 呼吸放松：5 种呼吸节奏引导 + 5 种真实自然声混音 + 练习记录上报统计（今日页卡片入口）

## 未覆盖（Android 有但 iOS 本版不做）

- 识别具体前台应用名称与单个 App 使用时长（平台限制，需 Family Controls 特权；本版用生命周期检测替代）
- Google Play 订阅验证（iOS 应走 StoreKit 2，待后续接入）
- App Link 支付回跳（需 Universal Links + 域名备案）
- 常驻后台监测服务（iOS 后台任务约 30 秒，长期离开由回前台 / 结算时补报）
