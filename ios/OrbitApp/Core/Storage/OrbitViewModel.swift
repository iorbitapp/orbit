import Foundation
import Combine

@MainActor
final class OrbitViewModel: ObservableObject {
    @Published var ready = false
    @Published var needsConsent = false
    @Published var online = true
    @Published var busy = false
    @Published var errorMessage: String?
    @Published var notice: String?

    @Published var account: AccountDto?
    @Published var profile: AccountProfileDto?
    @Published var subscription: SubscriptionDto?
    @Published var rule: RuleEnvelope?
    @Published var experiments: [String: ExperimentAssignmentDto] = [:]
    @Published var records: [DailyRecordDto] = []
    @Published var ledger: [LedgerItemDto] = []
    @Published var insights: InsightsResponse?
    @Published var paymentCatalog: PaymentCatalogDto?
    @Published var paymentOrders: [PaymentOrderDto] = []
    @Published var bankCards: [BankCardDto] = []

    @Published var smsChallenge: SmsChallengeDto?

    let api = OrbitAPI.shared
    let store = OrbitStore.shared
    /// 离开 App 检测（对齐 Android FocusMonitorService 的违规事件上报）
    let focusMonitor = FocusLifecycleMonitor.shared

    var activeSession: OrbitSession? { store.activeSession }
    var sessions: [OrbitSession] { store.sessions }
    var appRules: [AppRule] { store.appRules }

    init() {
        api.token = store.token
        #if DEBUG
        // 自动化验收：用指定 token 覆盖本地偏好（由 App 自己写入，避免容器偏好缓存不一致）
        if let debugToken = ProcessInfo.processInfo.environment["ORBIT_DEBUG_TOKEN"], !debugToken.isEmpty {
            store.token = debugToken
            api.token = debugToken
        }
        #endif
        focusMonitor.configure()
        focusMonitor.onInterruption = { [weak self] text in self?.notice = text }
        if store.hasConsented && store.token != nil {
            // 已有本地数据：先进主界面（离线可用），网络在后台刷新，
            // 避免弱网时长时间卡在「连接中…」或被误判为网络错误。
            ready = true
            online = true
            Task { await refresh() }
        } else {
            ready = true
            needsConsent = true
        }
    }

    // MARK: - 启动与刷新

    func refresh() async {
        busy = true
        defer { busy = false }
        do {
            if api.token == nil {
                let acc = try await api.createAnonymous(
                    deviceId: api.deviceId, consent: true, adult: true
                )
                api.token = acc.accessToken
                store.token = acc.accessToken
                store.hasConsented = true
            }
            // 规则不是进入 App 的强依赖：网络抖动/超时不能因此阻断启动或弹出网络错误。
            // 失败时用本地默认规则兜底，其余接口会随网络恢复在下一次 refresh 刷新。
            let rule = (try? await api.currentRule())
                ?? RuleEnvelope(ruleVersion: "rv-default", config: RuleConfigDto(), disclaimer: nil)
            self.rule = rule

            async let acc = try? api.photonAccount()
            async let rec = try? api.records(days: 7)
            async let led = try? api.ledger(page: 1, size: 50)
            async let prof = try? api.accountProfile()
            async let sub = try? api.subscription()
            async let exp = try? api.experiments()
            async let ins = try? api.insights(days: 30)

            self.account = await acc
            self.records = (await rec)?.items ?? []
            self.ledger = (await led)?.items ?? []
            self.profile = await prof
            self.subscription = await sub
            self.experiments = Dictionary(uniqueKeysWithValues: (await exp)?.items.map { ($0.experimentKey, $0) } ?? [])
            self.insights = await ins

            ready = true
            needsConsent = false
            online = true
            errorMessage = nil
        } catch {
            ready = true
            // 本地残留的失效 token（覆盖安装/旧调试数据）导致鉴权失败时，
            // 静默清理并返回同意页，让用户重新授权，而不是弹出误导性的网络错误。
            if case APIError.unauthorized = error {
                api.token = nil
                store.token = nil
                store.hasConsented = false
                needsConsent = true
                online = true
                errorMessage = nil
                return
            }
            // 真正的网络不可用：标记离线、用本地数据，不阻断进入。
            online = false
            errorMessage = error.localizedDescription
        }
    }

    func createAnonymousAccount() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let acc = try await api.createAnonymous(
                deviceId: api.deviceId, consent: true, adult: true
            )
            api.token = acc.accessToken
            store.token = acc.accessToken
            store.hasConsented = true
            needsConsent = false
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 账户

    func requestPhoneCode(_ phone: String, login: Bool) async {
        guard !phone.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            smsChallenge = login
                ? try await api.requestLoginCode(phone)
                : try await api.requestBindCode(phone)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func bindPhone(code: String) async {
        guard let challenge = smsChallenge else { return }
        busy = true
        defer { busy = false }
        do {
            profile = try await api.bindPhone(requestId: challenge.requestId, code: code)
            smsChallenge = nil
            notice = "手机号已绑定，原有光子与任务记录已保留"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func phoneLogin(code: String) async {
        guard let challenge = smsChallenge else { return }
        busy = true
        defer { busy = false }
        do {
            let acc = try await api.phoneLogin(
                requestId: challenge.requestId, code: code,
                deviceId: api.deviceId, consent: true, adult: true
            )
            api.token = acc.accessToken
            store.token = acc.accessToken
            store.hasConsented = true
            smsChallenge = nil
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func verifyRealName(name: String, idNumber: String) async {
        busy = true
        defer { busy = false }
        do {
            let result = try await api.verifyRealName(name: name, idNumber: idNumber)
            if var p = profile {
                p.realName = result
                profile = p
            } else {
                profile = try? await api.accountProfile()
            }
            notice = result.status == "verified" ? "实名认证通过" : "实名结果已更新"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 应用规则（计时模式下的"意图"记录）

    func addRule(label: String, whitelisted: Bool) {
        let rule = AppRule(packageName: "intent.\(UUID().uuidString)", label: label, whitelisted: whitelisted)
        if !store.appRules.contains(where: { $0.label == label && $0.whitelisted == whitelisted }) {
            store.appRules.append(rule)
        }
    }

    func removeRule(_ rule: AppRule) {
        store.appRules.removeAll { $0.id == rule.id }
    }

    // MARK: - 专注会话（计时模式）

    func startSession(mode: String, durationMin: Int, hold: Int, title: String?) async -> Bool {
        guard let rule = rule else { return false }
        busy = true
        defer { busy = false }
        do {
            let now = Date()
            let req = SessionCreateRequest(
                mode: mode,
                durationSec: durationMin * 60,
                holdAmount: hold,
                targetApps: store.appRules.filter { !$0.whitelisted }.map { $0.packageName },
                whitelistApps: store.appRules.filter { $0.whitelisted }.map { $0.packageName },
                ruleVersion: rule.ruleVersion,
                idempotencyKey: UUID().uuidString,
                title: title
            )
            let dto = try await api.createSession(req)
            let session = OrbitSession(
                sessionId: dto.sessionId,
                status: dto.status,
                mode: dto.mode,
                title: dto.title,
                durationSec: dto.durationSec,
                holdAmount: dto.holdAmount,
                startAt: Self.parseDate(dto.startAt),
                plannedEndAt: Self.parseDate(dto.plannedEndAt),
                ruleVersion: dto.ruleVersion
            )
            store.saveSession(session)
            focusMonitor.beginSession(sessionId: dto.sessionId)
            return true
        } catch {
            if case APIError.server(let code, let message, _, let details) = error,
               code == "INSUFFICIENT_PHOTONS" {
                let required = details["required"]?.value as? Int ?? 0
                let available = details["available"]?.value as? Int ?? 0
                errorMessage = "光子不足：本次需预扣 \(required) 光子，当前可用 \(available) 光子，请先充值。\(message)"
            } else {
                errorMessage = error.localizedDescription
            }
            return false
        }
    }

    /// 计时完成 / 提前结束结算：先把未上报的「离开 App」中断事件补齐，
    /// 否则服务端结算时读不到事件、不会按规则扣除。
    func settleActive(exitRequested: Bool = false) async -> SessionResultDto? {
        guard let active = store.activeSession else { return nil }
        await focusMonitor.flush(force: true)
        busy = true
        defer { busy = false }
        do {
            let result = try await api.settle(
                id: active.sessionId,
                idempotencyKey: UUID().uuidString,
                exitRequested: exitRequested
            )
            var done = active
            done.status = exitRequested ? "EXIT" : "SETTLED"
            done.endAt = Date()
            done.result = result
            store.saveSession(done)
            focusMonitor.endSession()
            await refreshAccount()
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func protectActive(reason: String) async {
        guard let active = store.activeSession else { return }
        busy = true
        defer { busy = false }
        do {
            let dto = try await api.protect(id: active.sessionId, reason: reason)
            var protected = active
            protected.status = dto.status
            protected.protectionReason = dto.protectionReason ?? reason
            protected.endAt = Date()
            store.saveSession(protected)
            focusMonitor.endSession()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshAccount() async {
        account = try? await api.photonAccount()
        ledger = (try? await api.ledger(page: 1, size: 50))?.items ?? []
        records = (try? await api.records(days: 7))?.items ?? []
    }

    // MARK: - 支付

    func loadPaymentData() async {
        async let catalog = try? api.paymentProducts()
        async let orders = try? api.paymentOrders()
        async let cards = try? api.bankCards()
        paymentCatalog = await catalog
        paymentOrders = (await orders)?.items ?? []
        bankCards = (await cards)?.items ?? []
    }

    func createOrder(productId: String, method: String) async -> PaymentOrderActionDto? {
        busy = true
        defer { busy = false }
        do {
            let action = try await api.createPaymentOrder(productId: productId, method: method)
            await loadPaymentData()
            return action
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func confirmOrder(id: String) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await api.testConfirmOrder(id: id)
            await loadPaymentData()
            await refreshAccount()
            notice = "支付成功，光子已到账"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func dismissNotice() { notice = nil }
    func dismissError() { errorMessage = nil }

    // MARK: - 工具

    static func parseDate(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s) ?? Date()
    }
}
