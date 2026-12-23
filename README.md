# 知止 Orbit（第一阶段）

[![GitHub](https://img.shields.io/badge/GitHub-iorbitapp%2Forbit-blue)](https://github.com/iorbitapp/orbit) [![Version](https://img.shields.io/badge/version-v1.0.2-green)](https://github.com/iorbitapp/orbit/tags)

承诺装置式轻量自控工具，Android 单端先行（PRD V1.8 DEC-001）。

- `android/` Kotlin + Jetpack Compose + MVVM + Room + UsageStats
- `ios/` SwiftUI + MVVM + URLSession（计时模式，因平台限制不读取前台应用事件）
- `backend/` Python + FastAPI + SQLAlchemy 2 + Alembic + PostgreSQL
- `contracts/openapi.yaml` 由后端导出的接口契约
- `infra/docker-compose.yml` 本地 PostgreSQL + API
- `开发进度.md` 阶段进展、验证结果与待办快照
- `域名与备案说明.md` 域名 `iorbitapp.com` 现状、ICP 备案流程与备案后上线步骤
- `版本号规则.md` `vX.Y.Z` 三段式版本号规则与历史 tag 映射
- `iOS开发说明.md` iOS 工程结构、平台差异（计时模式）、编译与运行步骤
- `鸿蒙开发说明.md` HarmonyOS NEXT 开发规格：与 Android 功能拉齐、计时模式、工程结构与支付/回跳方案
- `harmony/README.md` 鸿蒙代码工程的目录、关键实现、工具链版本、已跑通的构建/检查命令与遗留事项

## 本地启动后端

仅依赖 Docker：

```bash
cd infra
docker compose up --build
```

服务地址 `http://localhost:8000`，健康检查 `GET /api/v1/health`。

本机开发（不用 Docker）：

```bash
cd backend
python3 -m venv .venv
./.venv/bin/pip install -e ".[dev]"
cp .env.example .env          # 指向本机 PostgreSQL
./.venv/bin/alembic upgrade head
./.venv/bin/uvicorn app.main:app --reload
```

测试：

```bash
cd backend && ./.venv/bin/python -m pytest
```

## 构建 Android

需要 JDK 17 与 Android SDK（compileSdk 35、build-tools 35.0.0）。仓库已自带 JDK17，推荐使用：

```bash
# 在项目根目录执行
export JAVA_HOME="$PWD/.tools/jdk17/Contents/Home"
cd android
./gradlew :app:assembleDebug
```

产物：`android/app/build/outputs/apk/debug/app-debug.apk`。

模拟器访问本机后端默认 `http://10.0.2.2:8000/`；真机/远程服务器联调时：

```bash
./gradlew :app:assembleDebug -PbaseUrl=http://<服务器IP>:8000/
```

### 部署到腾讯云 CVM（HTTP 联调）

`infra/docker-compose.server.yml` + `infra/deploy-server.sh` 提供远程联调的一键部署：

```bash
# 本机打包上传（排除虚拟环境、缓存与 macOS AppleDouble 文件）
tar czf /tmp/orbit-server.tar.gz --exclude='.venv' --exclude='__pycache__' \
  --exclude='.pytest_cache' --exclude='.DS_Store' --exclude='._*' --exclude='*.pyc' backend infra
scp /tmp/orbit-server.tar.gz root@<服务器IP>:/tmp/

# 服务器上执行（root）
tar xzf /tmp/orbit-server.tar.gz -C /opt/orbit
bash /opt/orbit/infra/deploy-server.sh
```

脚本会安装 Docker、首次生成强随机 `.env.server`、启动 api+db、跑 Alembic 迁移并做健康检查。联调配置固定为 `ORBIT_ENVIRONMENT=local` + 测试供应商 + 明文 HTTP，**仅用于联调**。

两个必须注意的点：

1. **安全组**：需在腾讯云控制台放行 `TCP:8000`（系统内防火墙不算）。否则即使容器内健康，公网也连不上（连服务器自己访问自己的公网 IP 都会超时，这是判断依据）。
2. **避坑**：Dockerfile 已把 pip 指向腾讯云镜像源并在构建时清理 `._*` AppleDouble 文件——国内服务器直连 PyPI 会失败，macOS 打包的 `._*.py` 会让 Alembic 报 `source code string cannot contain null bytes`。

当前联调服务器：`1.15.102.120`（OpenCloudOS 9.6）。

### Git 版本化部署（推荐）

服务器已改为从 GitHub 拉取代码，本地仓库是唯一真相源：

- 仓库：`https://github.com/iorbitapp/orbit`（分支 `main`，tag `v1.0.0`/`v1.0.1`/`v1.0.2`，遵循 `版本号规则.md` 的 `vX.Y.Z` 三段式）
- 服务器代码目录：`/opt/orbit-src`（git clone，只读 Deploy Key，走 `ssh.github.com:443`）
- 服务器运行目录：`/opt/orbit`（保留 `.env.server` 密钥与 `infra_postgres_data` 数据卷）
- 部署脚本：`/usr/local/bin/orbit-deploy`（**必须在仓库外**，否则回滚到旧 tag 时脚本会随 checkout 消失）

日常操作（在服务器 root 执行）：

```bash
orbit-deploy status              # 查看当前部署版本
orbit-deploy update              # 拉取 main 最新并重建（保留数据）
orbit-deploy update v1.0.2       # 部署指定 tag
orbit-deploy rollback v1.0.1     # 回滚到指定 tag
```

本地发布新版本：

```bash
git add -A && git commit -m "..." && git push origin main   # 推 GitHub（SSH over 443，免 token）
git tag -a v1.0.3 -m "..." && git push origin v1.0.3        # 打 tag（遵循 vX.Y.Z，满10进位）
# 服务器执行 orbit-deploy update 即可生效
```

回滚演练已验证：v1.0.2 → v1.0.1 → v1.0.2 切换正常，`users` 表数据不变（2 条）。

## 已实现闭环

- 匿名云账户、光子账户与不可变流水（免费用户注册赠送 500 光子，会员每自然月赠送 5000 光子，充值光子可累计）
- 专注按时长计费：100 光子 / 10 分钟（10 光子 / 分钟），预扣由服务端按选中时长统一计算；余额不足返回 `INSUFFICIENT_PHOTONS` 并引导充值
- 光子流水展示带符号：充值/奖励/返还/会员赠送为 `+`，封存/违规扣除/提前退出为 `-`
- 任务创建：幂等键、单 ACTIVE 限制、余额校验、规则快照绑定 `rule_version`
- 本地计时与杀进程恢复（Room 持久化，权威时间为 `start_at/planned_end_at`）
- UsageStats 前台应用监测、白名单快照、误触阈值、事件 outbox 与幂等补报
- 结算：`R = H − min(H, D + X)`，单次/每日封顶，扣减不超过封存额
- 保护结算：权限撤回、证据不足、时间窗外、无处罚开关一律不扣
- 结果卡、扣除明细、申诉提交与复核纠错流水（`CORRECTION_CREDIT` 追加，不删原流水）
- 记录、近 7 天统计、7/30/90 天深度洞察与连续专注/高效时段分析
- 首次隐私政策与成年人确认；手机号登录/匿名账户绑定，原账本不丢失
- 实名认证供应商适配：证件原文仅传输给供应商，服务端只保存掩码、状态与供应商凭证号
- Google Play 订阅购买、服务端校验、恢复购买与 Play 确认；Pro 解锁 90 天统计
- 服务端稳定 A/B 实验分流；Android 平板/展开折叠屏 NavigationRail 与记录双栏布局
- 断网后由 WorkManager 联网重试事件补报与结算，固定幂等键、指数退避、最多 10 次自动尝试
- 运营申诉复核页面 `http://localhost:8000/ops/appeals`：凭据鉴权、证据查看、纠正/维持与不可变审计
- 充值购买光子：服务端定价档位、支付宝/微信 H5 收银台、托管绑卡、验签回调与幂等入账、Android 回跳轮询
- 底部导航采用液态玻璃视觉（半透明渐变、高光、图标玻璃透镜与选中胶囊），四个标签为统一风格自绘图标
- 呼吸放松（四端）：5 种呼吸法（4-7-8 / 均匀 / 箱式 / 腹式 / 舒缓）引导动画；5 种自然声（微风 / 海浪 / 细雨 / 溪流 / 篝火）使用 Mixkit 免费许可的真实田野录音，转 22.05kHz 无缝循环 PCM 内置到四端、离线可用、最多 3 路混音；阶段提示音为柔和低音量滑音并配触感反馈；练习记录上报后端统计累计时长与连续天数。配置由 `/api/v1/relax/config` 下发，客户端内置兜底可离线运行

## 呼吸放松接口

| 方法 | 路径 | 鉴权 | 说明 |
|---|---|---|---|
| GET | `/api/v1/relax/config` | 否 | 呼吸法与噪声合成参数，可缓存离线 |
| POST | `/api/v1/relax/sessions` | 是 | 上报一次练习（`idempotency_key` 幂等） |
| GET | `/api/v1/relax/stats` | 是 | 累计时长 / 次数 / 连续天数 / 近 7 日 |

## 供应商与测试模式

Docker 本地环境显式启用 `test` 供应商，不会发送真实短信、进行真实身份核验或创建支付订单：

- 短信验证码只在客户端标注为“测试模式”后展示。
- 实名测试证件号为 `TEST-ADULT`、`TEST-MINOR`、`TEST-FAILED`；任何其他值均返回失败。
- 订阅测试令牌仅用于后端 API 测试，Android 在测试供应商下停用真实购买按钮。
- `ORBIT_ALLOW_TEST_PROVIDERS=true` 在生产环境会阻止服务启动。

生产短信与实名使用已签约供应商的 HTTPS webhook（见 `backend/.env.example`）。订阅使用 `ORBIT_SUBSCRIPTION_PROVIDER=google_play` 与具有 Android Publisher 权限的服务账号，同时需在 Play 控制台创建 `orbit_pro_monthly` 商品。未配置时接口返回明确错误，页面停用购买，不会伪造成功。

## 充值付款（光子购买）

- 接口：`GET/POST /api/v1/payments/products|orders`、`GET /api/v1/payments/orders/{id}`、回调 `/api/v1/payments/{alipay,wechat,card}/notify`、绑卡 `/api/v1/payments/cards*`。完整契约见 `contracts/openapi.yaml`。
- 入账只认服务端验签后的异步通知或主动反查结果；前端「支付完成」只触发轮询。同一订单重复通知、同一 nonce 重复回调都不会重复入账（行锁 + 状态判断 + 账本幂等键 + 回调事件表）。
- 前置条件：充值前服务端强制校验手机号绑定、实名与成年；未实名返回 `REAL_NAME_REQUIRED`，未成年返回 `MINOR_PROTECTED`。
- 渠道：支付宝 `alipay.trade.wap.pay`（RSA2，支付宝公钥验签）；微信支付 V3 H5（商户私钥签名、平台证书验签 + 双证书轮换、AES-256-GCM 解密、5 分钟时间窗与 nonce 防重放）。
- 未配置商户凭据时，创建订单返回 `503 PAYMENT_NOT_CONFIGURED` 且**不落 pending 订单**；`PAYMENT_MODE=test` 走完整流程但光子不变（测试确认接口仅测试模式可用）。
- 绑卡默认 `ORBIT_CARD_PROVIDER_ENABLED=false`：平台不采集卡号/CVV，只存机构绑定编号、银行名与卡尾号；未启用时前端隐藏入口并提示直接在钱包中选卡。
- 兜底反查：`POST /api/v1/ops/payments/reconcile`（管理员令牌）供外部 cron 每 5 分钟调用；也可设 `ORBIT_PAYMENT_RECONCILE_ENABLED=true` 由后台任务执行。单订单最多主动反查 10 次，超限转人工，不自动退款。
- Android：Custom Tabs 打开收银台，`/payment/return` App Link 回跳后按 `out_trade_no` 找回订单；页面可见时 2s 轮询、最长 5 分钟，隐藏即停。上线需把 `paymentReturnHost` 换成真实域名并部署 `assetlinks.json`。

## 关键约束与已知限制

- 处罚参数为工程默认值，`rule_configs` 可版本化覆盖；上线前仍需 POC、实验与合规评审（DEC-006）。
- 任务启动需要联网；任务进行中断网仍可计时，事件与结算意图本地保存，恢复网络后由系统后台任务重试。
- 匿名账户跨设备恢复需要先绑定手机号；登录到其他账户时会清理本机上一账户的缓存，云端账本仍按各自账户隔离。
- 生产实名认证、短信和订阅上线仍依赖供应商资质、密钥、隐私文本法务审核与 Play 商品配置；这些外部条件不包含在仓库中。
- Release 默认禁止明文 HTTP；真机生产联调必须使用 HTTPS。Debug 保留本机 HTTP 便于模拟器联调。
