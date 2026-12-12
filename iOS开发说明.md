# 知止 Orbit iOS 版说明

> 创建时间：2026-12-11
> 版本：与 Android 对齐至 v1.0.2（三段式版本号，见 `版本号规则.md`）

## 平台差异（关键）

iOS 版采用**计时模式**，与 Android 的核心玩法有本质差异，这是 Apple 平台限制决定的，不是实现取舍：

| 能力 | Android（UsageStats） | iOS 版 |
|---|---|---|
| 读取前台 App 切换事件 | ✅ 实时 | ❌ 沙箱禁止 |
| 读取单个 App 使用时长 | ✅ | ⚠️ 仅 Screen Time API 聚合值，且需 Apple 特权审批 |
| 本版实现 | 事件驱动扣光子 | **倒计时 + 手动确认完成** |
| 目标应用 | 真实应用列表 | 「专注意图」标签（不读取真实应用清单） |
| 结算依据 | 事件聚合 | 计时完成 / 提前结束 / 主动保护 |

Apple 官方明确（App Store 审核 + 沙箱规则）：普通 App 无法读取用户安装了哪些 App、也无法读取其他 App 的使用明细。唯一合规路径是 FamilyControls / DeviceActivity，但：
- 需要向 Apple 申请 `Family Controls` entitlement（每个 bundle ID 单独审批）；
- 需要用户系统级 Screen Time 授权；
- 只能拿到聚合统计，拿不到逐秒的前台切换事件。

因此本版不接入 Screen Time，改用计时模式——**所有账户、光子账本、支付、规则确认、结算、申诉链路完全对齐后端，只有"事件来源"不同**。

## 工程结构

```
ios/
├── OrbitApp.xcodeproj/project.pbxproj   # Xcode 工程（17 个 Swift 文件）
├── OrbitApp.xcconfig                    # baseUrl / bundle id / 版本号配置
└── OrbitApp/
    ├── OrbitApp.swift                   # App 入口 + 导航 + Tab
    ├── Core/
    │   ├── Models/OrbitModels.swift     # 全部 DTO（对齐 Android OrbitApi.kt）
    │   ├── Network/OrbitAPI.swift       # URLSession 封装，32 个接口方法
    │   └── Storage/                     # OrbitStore 持久化 + OrbitViewModel
    ├── Features/
    │   ├── Setup/SetupScreen.swift      # 开启专注（两步配置）
    │   ├── Focus/FocusScreen.swift      # 计时中 + 结算
    │   ├── Home/HomeScreen.swift        # 今日
    │   ├── Records/RecordsScreen.swift  # 记录
    │   ├── Photon/                      # 光子 + 充值
    │   └── Settings/                    # 我的 + 账户 + 订阅 + 隐私同意 + 结果
    └── UI/
        ├── Components/                  # GlassCard / 按钮 / 液态玻璃底栏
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

## 后端连接

默认指向联调服务器 `http://1.15.102.120:8000/`，配置在 `ios/OrbitApp.xcconfig` 的 `ORBIT_BASE_URL`。

修改后端地址只需改这一行，然后清理 DerivedData 重编译。正式上线时改为 `https://你的域名/`（需完成 ICP 备案，见 `域名与备案说明.md`）。

> 注意：iOS 默认 ATS 阻止明文 HTTP。`Info.plist` 已为联调 IP `1.15.102.120` 添加 `NSAppTransportSecurity` 例外（Debug 联调用）；正式版切 HTTPS 后可移除该例外。
>
> 两个已修复的坑（2026-12-12）：
> 1. `ORBIT_BASE_URL` 原先用 `$(ORBIT_BASE_URL)` 从 xcconfig 展开，但 URL 里的 `//` 被 xcconfig 当注释，构建后只剩 `http:`。现改为 Info.plist 直接写死联调地址，xcconfig 中的值加引号。修改后端地址时需同步改 Info.plist 与 xcconfig 两处。
> 2. 没有 ATS 例外时真机/模拟器请求 HTTP 会报 `App Transport Security policy requires the use of a secure connection`，页面显示“离线”。已加例外解决。

## 已实现功能（对齐 Android）

- 隐私同意 → 匿名账户创建 → 自动连接远程后端
- 四个 Tab：今日 / 记录 / 光子 / 我的（自绘液态玻璃底栏，与 Android 同款图标）
- 开启专注：模式 / 时长 / 专注意图 / 规则确认
- 计时专注：倒计时 / 完成结算 / 提前结束 / 主动保护
- 光子账本、流水明细、充值下单与联调模拟支付
- 记录页：统计概览 / 近 7 日趋势 / 最佳时段
- 账户：手机号绑定 / 实名认证（测试供应商）
- 数据持久化（UserDefaults，对齐 Android Room/DataStore 的职责）

## 未覆盖（Android 有但 iOS 本版不做）

- 前台应用事件采集与扣除（平台限制，见上表）
- Google Play 订阅验证（iOS 应走 StoreKit 2，待后续接入）
- App Link 支付回跳（需 Universal Links + 域名备案）
- 后台 WorkManager 补报（iOS 用 BGTaskScheduler，计时模式不需要）
