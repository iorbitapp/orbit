# 知止 Orbit 鸿蒙版（harmony/）

HarmonyOS NEXT / ArkTS / Stage 模型实现，业务功能与 Android、iOS 拉齐。规格以 [`../鸿蒙开发说明.md`](../鸿蒙开发说明.md) 为准，接口契约以 [`../contracts/openapi.yaml`](../contracts/openapi.yaml) 为唯一真相源。

> 当前状态：**代码工程已完成（里程碑 1–7）**，静态校验通过；**尚未编译/真机验证**——本开发机未安装 DevEco Studio、`hvigorw`、`hdc`、`ohpm`，里程碑 8 的 `assembleHap` 与验收需在 DevEco 环境执行。

## 工程规模

- 37 个文件，其中 24 个 `.ets`/`.ts`，约 4.1k 行代码（与 iOS 版 17 个 Swift 文件 / 4.1k 行相当）。
- 12 个页面、4 个核心层模块、3 个 UI 模块、完整 Stage 工程配置与资源。

## 目录

```
AppScope/                       应用级配置（bundleName / versionName / 图标 / 应用名）
build-profile.json5             根构建配置（products / modules）
hvigorfile.ts / oh-package.json5
entry/
├── build-profile.json5 / hvigorfile.ts / oh-package.json5
└── src/main/
    ├── module.json5            abilities / INTERNET 权限 / App Linking skills
    ├── ets/
    │   ├── entryability/EntryAbility.ets   入口 + onNewWant 支付回跳
    │   ├── pages/Index.ets                 根容器：Navigation + 四 Tab + 宽屏分栏
    │   ├── core/
    │   │   ├── models/OrbitModels.ets      DTO + snake/camel 转换 + 结算 D/X/R/B 映射
    │   │   ├── network/OrbitApi.ets        @ohos.net.http 封装（32 个接口 + 幂等键）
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
| 请求/响应 | `OrbitApi.request` 统一注入 `Authorization: Bearer`，请求体 `snakify`、响应 `camelize`，错误码（`REAL_NAME_REQUIRED` / `MINOR_PROTECTED` / `PAYMENT_NOT_CONFIGURED` 等）原样透传 |
| 支付 | Web 收银台 `onOverrideUrlLoading` 拦截 `alipays://`/`weixin://` 并 `startAbility` 唤起；App Linking 回跳落到 `PaymentReturn`；仅服务端状态入账，页面可见时 2s 轮询、最长 5 分钟 |
| 弹窗 | 全部用**不透明白底 + 圆角 24vp + padding + `constraintSize({maxHeight: 560})` + `Scroll`**，规避 Android 曾出现的背景文字透出与输入法遮挡 |
| 液态玻璃底栏 | `backgroundBlurStyle(BlurStyle.Thick)` + 半透明渐变透镜；四个图标用 `Path` 自绘（日出轨道 / 刻度 / 闪电 / 头像+肩弧），与 Android、iOS 同一套坐标 |
| 宽屏 | `Index.onAreaChange` 宽度 > 600vp 时切换为侧边导航 + 内容分栏，窄屏用底部液态玻璃栏 |
| 订阅 | 第一期只查询 `GET /subscriptions/current` 与展示 Pro 权益，购买入口标注"鸿蒙版即将开放"，不复用 Google Play verify |

## 构建与运行

```bash
# 1. 打开 DevEco Studio 26.0.0 → File > Open 选择 harmony/
# 2. File > Project Structure > Signing Configs 登录华为账号自动签名
# 3. 选择 entry 模块与设备，点击 Run

# 或命令行（DevEco 自带 SDK toolchains）
cd harmony
./hvigorw --mode project -p product=default assembleHap
hdc list targets
hdc install entry/build/default/outputs/default/entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.iorbitapp.orbit
```

联调前确认后端：`curl --noproxy '*' http://1.15.102.120:8000/api/v1/health`。

后端地址集中在 `entry/src/main/ets/core/network/OrbitApi.ets` 的 `BASE_URL`；上线改为备案域名 HTTPS（见 `../域名与备案说明.md`）。

## 在 DevEco 中需要核对的点（本机无法编译验证）

1. **ArkTS 严格模式**：`JSON.parse(...) as Interface`、`Record<string, Object>` 到 interface 的断言，以及 `navDestination` builder 的第二参数类型（当前为 `Object`）——按当前 SDK 报错提示微调为 `ESObject` 或 `object`。
2. **明文 HTTP**：`resources/base/profile/network_security_config.json` 已放行联调 IP；`module.json5` 中引用该配置的 `metadata` 字段名随 SDK 版本变化，按 DevEco 提示补上（Release 禁止明文）。
3. **hvigor 版本**：`hvigorfile.ts` 使用 `@ohos/hvigor-ohos-plugin` 的 `appTasks` / `hapTasks`，`oh-package.json5` 的 `modelVersion` 与 `build-profile.json5` 的 `compatibleSdkVersion` 以 IDE 新建工程的同版本值为准。
4. **App Linking**：`module.json5` 的 skills 已配 `https://iorbitapp.com/payment/return` 与 `orbit://payment/return`；域名未备案前需在 AGC 完成归属验证后才能生效。
5. **支付 SDK**：当前走 Web 收银台 + scheme 拦截，未引入 OHPM 依赖；接入 `@tencent/wechat_open_sdk` 或支付宝鸿蒙 SDK 时需登记 Bundle Name + AppIdentifier 与同一套签名证书。
6. **图标**：`app_icon.png` / `icon.png` 为纯色占位，发布前替换为正式应用图标。

## 验收清单

按 `../鸿蒙开发说明.md` 第 9 节 11 类验收项执行：构建、启动、专注闭环、杀进程恢复、保护、记录、账户、支付、弹窗、宽屏、错误态。当前静态校验已覆盖：相对导入解析、JSON/JSON5 语法、接口路径与 OpenAPI 对照、`build()` 内无局部变量声明、无对象展开运算符。
