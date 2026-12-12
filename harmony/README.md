# 知止 Orbit 鸿蒙版（harmony/）

HarmonyOS NEXT / ArkTS / Stage 模型实现，业务功能与 Android、iOS 拉齐。规格以 [`../鸿蒙开发说明.md`](../鸿蒙开发说明.md) 为准，接口契约以 [`../contracts/openapi.yaml`](../contracts/openapi.yaml) 为唯一真相源。

> 当前状态：**代码工程 + 编译验证全部完成（里程碑 1–8 的构建部分）**。`hvigorw assembleHap` 在本机 Command Line Tools 6.0.1.251（SDK API 21）上 **BUILD SUCCESSFUL**，产出 `entry-default-unsigned.hap`（1.0 MB）；`codelinter` 0 错误 / 15 条性能建议；`hdc list targets` 可用（当前无真机或本地模拟器，故 11 类真机验收仍待设备）。

## 工程规模

- 38 个文件，其中 24 个 `.ets`/`.ts`，约 4.2k 行代码（与 iOS 版 17 个 Swift 文件 / 4.1k 行相当）。
- 12 个页面、4 个核心层模块、3 个 UI 模块、完整 Stage 工程配置与资源。

## 目录

```
AppScope/                       应用级配置（bundleName / versionName / 图标 / 应用名）
build-profile.json5             根构建配置（products / modules / SDK 版本）
hvigorfile.ts / oh-package.json5
hvigor/hvigor-config.json5      CLI 构建必需（modelVersion 与 oh-package.json5 一致）
entry/
├── build-profile.json5 / hvigorfile.ts / oh-package.json5
└── src/main/
    ├── module.json5            abilities / INTERNET 权限 / App Linking skills
    ├── ets/
    │   ├── entryability/EntryAbility.ets   入口 + onNewWant 支付回跳
    │   ├── pages/Index.ets                 根容器：Navigation + 四 Tab + 宽屏分栏
    │   ├── core/
    │   │   ├── models/OrbitModels.ets      DTO + snake/camel 转换 + 结算 D/X/R/B 映射
    │   │   ├── network/OrbitApi.ets        @kit.NetworkKit 封装（32 个接口 + 幂等键）
    │   │   ├── storage/OrbitStore.ets      preferences 持久化
    │   │   ├── storage/OrbitViewModel.ets  全局状态与业务动作
    │   │   └── util/Time.ets               绝对时间解析 / 倒计时格式化
    │   ├── ui/theme/OrbitTheme.ets         与 Android Theme.kt 同色值
    │   ├── ui/components/                  玻璃卡片 / 按钮 / 头部 / 液态玻璃底栏
    │   └── features/                       12 个页面
    └── resources/base/                     main_pages / 明文白名单 / 字符串 / 图标
```

## 关键实现

| 项 | 实现 |
|---|---|
| 计时模式 | `OrbitSession` 以服务端 `start_at / planned_end_at` 绝对毫秒时间为准，`FocusScreen` 每秒重算；杀进程后 `OrbitStore` 恢复 + `recoverSession()` 服务端校正 |
| 幂等 | 创建会话 `Idempotency-Key` 随机 UUID；结算按 `sessionId:settle:done\|exit` 稳定生成，重试不重复结算 |
| 请求/响应 | `OrbitApi.request` 统一注入 `Authorization: Bearer`，请求体 `snakify`、响应 `camelize`，错误码（`REAL_NAME_REQUIRED` / `MINOR_PROTECTED` / `PAYMENT_NOT_CONFIGURED` 等）原样透传；所有请求体使用显式声明的 `interface`，符合 `arkts-no-untyped-obj-literals` |
| 支付 | Web 收银台 `onOverrideUrlLoading` 拦截 `alipays://`/`weixin://` 并 `startAbility` 唤起；App Linking 回跳落到 `PaymentReturn`；仅服务端状态入账，页面可见时 2s 轮询、最长 5 分钟 |
| 弹窗 | 全部用**不透明白底 + 圆角 24vp + padding + `constraintSize({maxHeight: 560})` + `Scroll`**，规避 Android 曾出现的背景文字透出与输入法遮挡 |
| 液态玻璃底栏 | `backgroundBlurStyle(BlurStyle.Thick)` + 半透明渐变透镜；四个图标用 `Path` 自绘（日出轨道 / 刻度 / 闪电 / 头像+肩弧），与 Android、iOS 同一套坐标 |
| 宽屏 | `Index.onAreaChange` 宽度 > 600vp 时切换为侧边导航 + 内容分栏，窄屏用底部液态玻璃栏 |
| 订阅 | 第一期只查询 `GET /subscriptions/current` 与展示 Pro 权益，购买入口标注"鸿蒙版即将开放"，不复用 Google Play verify |

## 本机工具链（已安装并验证）

| 工具 | 版本 | 位置 |
|---|---|---|
| Command Line Tools（mac-arm64） | 6.0.1.251 | `~/DevTools/command-line-tools` |
| HarmonyOS SDK | 6.0.1.112 / API 21 Release | `~/DevTools/command-line-tools/sdk/default` |
| hvigor / hvigorw | 6.21.1 | `bin/hvigorw` |
| ohpm | 6.0.1 | `bin/ohpm` |
| codelinter | 6.0.240 | `bin/codelinter` |
| hdc | 3.2.0b | `sdk/default/openharmony/toolchains/hdc` |
| Node（工具链内置） | v18.20.1 | `tool/node` |
| JDK（打包签名工具需要） | Temurin 17.0.21.1+2 arm64 | `~/DevTools/jdk/jdk-17.0.21.1+2/Contents/Home` |

环境变量已写入 `~/.zshrc`：`HARMONY_CLT_HOME`、`DEVECO_NODE_HOME`、`DEVECO_SDK_HOME`、`HDC_HOME`、`JAVA_HOME` 与 `PATH`。

## 构建与验证（已跑通）

```bash
cd harmony
ohpm install --all
hvigorw assembleHap --mode module -p module=entry -p product=default \
  -p buildMode=debug --no-daemon
# 产物：entry/build/default/outputs/default/entry-default-unsigned.hap

codelinter                 # 代码检查
hdc list targets           # 设备列表（当前 [Empty]）
hdc install <unsigned.hap> # 需签名后才可安装到真机
hdc shell aa start -a EntryAbility -b com.iorbitapp.orbit
```

验证结果（2026-12-12）：

- 清空 `entry/build` 与 `.hvigor` 缓存后从零构建：`BUILD SUCCESSFUL in 27 s 980 ms`，`CompileArkTS` 12.8s，**0 ERROR**。
- 产物 `entry-default-unsigned.hap`（1.0 MB）内含 `ets/modules.abc`、`module.json`、`pack.info`、资源索引；`pack.info` 显示 `compatible/target API 21`、`bundleName com.iorbitapp.orbit`、`versionName 1.0.2`。
- `codelinter`：**Errors 0 / Warns 15**，均为「优先使用 @Builder 替代自定义组件」「避免频繁创建 Date」等性能建议，非阻塞。
- 剩余 11 条 ArkTS WARN 均为偏好设置 API 的 "Function may throw exceptions" 提示，以及 `animateTo` / `getContext` 已废弃提示（功能不受影响）。

联调前确认后端：`curl --noproxy '*' http://1.15.102.120:8000/api/v1/health`。后端地址集中在 `entry/src/main/ets/core/network/OrbitApi.ets` 的 `BASE_URL`；上线改为备案域名 HTTPS（见 `../域名与备案说明.md`）。

## 遗留事项（需真机 / 开发者账号）

1. **签名与安装**：构建产出 unsigned HAP，`SignHap` 阶段提示 `No signingConfig found for product default`。要装到真机需在 AGC 生成调试证书/Profile，并在 `build-profile.json5` 的 `signingConfigs` 配置四件套，或使用 DevEco Studio 自动签名。
2. **11 类真机验收**：按 `../鸿蒙开发说明.md` 第 9 节执行（启动、专注闭环、杀进程恢复、保护、记录、账户、支付、弹窗、宽屏、错误态）。当前无鸿蒙真机/本地模拟器。
3. **App Linking**：`module.json5` 的 skills 已配 `https://iorbitapp.com/payment/return` 与 `orbit://payment/return`；域名未备案前需在 AGC 完成归属验证后才能生效。
4. **支付 SDK**：当前走 Web 收银台 + scheme 拦截，未引入 OHPM 依赖；接入微信/支付宝鸿蒙 SDK 时需登记 Bundle Name + AppIdentifier 与同一套签名证书。
5. **图标**：`app_icon.png` / `icon.png` 为纯色占位，发布前替换为正式应用图标。

## 验收清单

按 `../鸿蒙开发说明.md` 第 9 节 11 类验收项执行。当前已覆盖：相对导入解析、JSON/JSON5 语法、接口路径与 OpenAPI 对照、`build()` 内无局部变量声明、无对象展开运算符、**ArkTS 编译**、**HAP 打包**、**codelinter 代码检查**、**hdc 工具可用性**；设备侧交互仍待真机。
