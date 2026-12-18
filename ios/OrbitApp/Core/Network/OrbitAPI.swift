import Foundation

enum APIError: Error, LocalizedError {
    case invalidURL
    case unauthorized
    case server(code: String, message: String, status: Int, details: [String: AnyCodable] = [:])
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "服务器地址无效"
        case .unauthorized: return "登录已过期，请重新开始"
        case .server(_, let message, _, _): return message
        case .network(let msg): return "网络异常：\(msg)"
        }
    }

    var code: String {
        switch self {
        case .invalidURL: return "INVALID_URL"
        case .unauthorized: return "AUTH_REQUIRED"
        case .server(let c, _, _, _): return c
        case .network: return "NETWORK_ERROR"
        }
    }
}

/// 本地会话模型（对齐 Android SessionEntity，计时模式不需要真实目标应用）
struct OrbitSession: Codable, Identifiable {
    let sessionId: String
    var status: String
    let mode: String
    var title: String?
    let durationSec: Int
    let holdAmount: Int
    let startAt: Date
    let plannedEndAt: Date
    var endAt: Date?
    let ruleVersion: String
    var protectionReason: String?
    var result: SessionResultDto?

    var id: String { sessionId }
    var isActive: Bool { status == "RUNNING" || status == "ACTIVE" }
}

/// 本地目标应用规则（计时模式下用于记录"意图"，不依赖真实应用列表）
struct AppRule: Codable, Identifiable, Hashable {
    let packageName: String
    let label: String
    let whitelisted: Bool
    var id: String { packageName }
}

/// 对齐 Android OrbitApi 的全部接口
final class OrbitAPI {
    static let shared = OrbitAPI()

    private let baseURL: String
    private let session = URLSession.shared
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .useDefaultKeys
        return d
    }()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .useDefaultKeys
        return e
    }()

    /// 从构建配置读取；默认指向联调服务器
    init(baseURL: String? = nil) {
        if let u = baseURL {
            self.baseURL = u
        } else if let configured = Bundle.main.object(forInfoDictionaryKey: "ORBIT_BASE_URL") as? String,
                  !configured.isEmpty {
            self.baseURL = configured
        } else {
            self.baseURL = "http://1.15.102.120:8000/"
        }
    }

    var token: String?
    var deviceId: String {
        if let id = UserDefaults.standard.string(forKey: "orbit_device_id") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "orbit_device_id")
        return id
    }

    // MARK: - 通用请求

    private func request<T: Decodable>(
        _ method: String,
        _ path: String,
        body: Encodable? = nil,
        query: [String: String]? = nil
    ) async throws -> T {
        var components = URLComponents(string: baseURL + path)
        if let query = query, !query.isEmpty {
            components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components?.url else { throw APIError.invalidURL }

        var req = URLRequest(url: url)
        req.httpMethod = method
        // 弱网/验签期避免长时间挂起：10 秒超时，快速失败而不是卡在「连接中」。
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token = token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body = body { req.httpBody = try encoder.encode(body) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("无效响应")
        }

        if !(200..<300).contains(http.statusCode) {
            if let env = try? decoder.decode(ErrorEnvelope.self, from: data) {
                // 403 也可能是「光子不足」等业务错误，只有明确的鉴权码才当作登录过期。
                if http.statusCode == 401 || env.error.code == "AUTH_REQUIRED" {
                    throw APIError.unauthorized
                }
                throw APIError.server(
                    code: env.error.code,
                    message: env.error.message,
                    status: http.statusCode,
                    details: env.error.details
                )
            }
            if http.statusCode == 401 { throw APIError.unauthorized }
            throw APIError.server(
                code: "HTTP_\(http.statusCode)",
                message: "请求失败（\(http.statusCode)）",
                status: http.statusCode
            )
        }

        // DELETE 等无返回体接口
        if data.isEmpty {
            if let empty = EmptyResponse() as? T { return empty }
            throw APIError.network("响应为空")
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.network("解析失败：\(error.localizedDescription)")
        }
    }

    // MARK: - 账户

    func createAnonymous(deviceId: String, consent: Bool, adult: Bool) async throws -> AnonymousAccountResponse {
        let body = AnonymousAccountRequest(
            deviceId: deviceId, consentAccepted: consent, adultConfirmed: adult
        )
        return try await request("POST", "api/v1/account/anonymous", body: body)
    }

    func accountProfile() async throws -> AccountProfileDto {
        try await request("GET", "api/v1/account")
    }

    func requestLoginCode(_ phone: String) async throws -> SmsChallengeDto {
        try await request("POST", "api/v1/auth/phone/code", body: PhoneRequest(phone: phone))
    }

    func requestBindCode(_ phone: String) async throws -> SmsChallengeDto {
        try await request("POST", "api/v1/account/phone/code", body: PhoneRequest(phone: phone))
    }

    func phoneLogin(requestId: String, code: String, deviceId: String,
                    consent: Bool, adult: Bool) async throws -> AnonymousAccountResponse {
        let body = PhoneLoginRequest(
            requestId: requestId, code: code, deviceId: deviceId,
            consentAccepted: consent, adultConfirmed: adult
        )
        return try await request("POST", "api/v1/auth/phone/login", body: body)
    }

    func bindPhone(requestId: String, code: String) async throws -> AccountProfileDto {
        try await request("POST", "api/v1/account/phone/bind",
                          body: PhoneBindRequest(requestId: requestId, code: code))
    }

    func verifyRealName(name: String, idNumber: String) async throws -> RealNameDto {
        try await request("POST", "api/v1/account/real-name",
                          body: RealNameRequest(name: name, idNumber: idNumber, consentAccepted: true))
    }

    func deleteAccount() async throws {
        let _: EmptyResponse = try await request("DELETE", "api/v1/account")
    }

    // MARK: - 订阅与实验

    func subscription() async throws -> SubscriptionDto {
        try await request("GET", "api/v1/subscriptions/current")
    }

    func experiments() async throws -> ExperimentsResponse {
        try await request("GET", "api/v1/experiments/assignments")
    }

    // MARK: - 规则

    func currentRule() async throws -> RuleEnvelope {
        try await request("GET", "api/v1/rules/current")
    }

    // MARK: - 会话

    func createSession(_ body: SessionCreateRequest) async throws -> SessionDto {
        try await request("POST", "api/v1/sessions", body: body)
    }

    func session(id: String) async throws -> SessionDto {
        try await request("GET", "api/v1/sessions/\(id)")
    }

    func sessions(page: Int = 1, size: Int = 20) async throws -> SessionsPageDto {
        try await request("GET", "api/v1/sessions",
                          query: ["page": "\(page)", "page_size": "\(size)"])
    }

    func settle(id: String, idempotencyKey: String, exitRequested: Bool = false) async throws -> SessionResultDto {
        let body = SettleRequest(idempotencyKey: idempotencyKey, exitRequested: exitRequested)
        return try await request("POST", "api/v1/sessions/\(id)/settle", body: body)
    }

    func protect(id: String, reason: String) async throws -> SessionDto {
        try await request("POST", "api/v1/sessions/\(id)/protect", body: ProtectRequest(reason: reason))
    }

    /// 上报应用事件批次（iOS 用生命周期检测生成「离开 App」中断候选事件）
    func uploadEvents(sessionId: String, body: EventBatchRequest) async throws -> EventBatchResponse {
        try await request("POST", "api/v1/sessions/\(sessionId)/events:batch", body: body)
    }

    // MARK: - 光子账本与记录

    func photonAccount() async throws -> AccountDto {
        try await request("GET", "api/v1/photon/account")
    }

    func ledger(page: Int = 1, size: Int = 50) async throws -> LedgerPageDto {
        try await request("GET", "api/v1/photon/ledger",
                          query: ["page": "\(page)", "page_size": "\(size)"])
    }

    func records(days: Int = 7) async throws -> RecordsResponse {
        try await request("GET", "api/v1/records/daily", query: ["days": "\(days)"])
    }

    func insights(days: Int = 30, timezone: String = "Asia/Shanghai") async throws -> InsightsResponse {
        try await request("GET", "api/v1/records/insights",
                          query: ["days": "\(days)", "timezone": timezone])
    }

    func submitAppeal(eventId: String, reason: String, note: String?) async throws -> AppealDto {
        let body = AppealRequest(reason: reason, note: note, appealKey: UUID().uuidString)
        return try await request("POST", "api/v1/events/\(eventId)/appeals", body: body)
    }

    // MARK: - 支付

    func paymentProducts() async throws -> PaymentCatalogDto {
        try await request("GET", "api/v1/payments/products")
    }

    func createPaymentOrder(productId: String, method: String,
                            cardBindingId: String? = nil) async throws -> PaymentOrderActionDto {
        let body = CreatePaymentOrderRequest(
            productId: productId, method: method,
            idempotencyKey: UUID().uuidString,
            consentAccepted: true, cardBindingId: cardBindingId
        )
        return try await request("POST", "api/v1/payments/orders", body: body)
    }

    func paymentOrders() async throws -> PaymentOrdersDto {
        try await request("GET", "api/v1/payments/orders")
    }

    func paymentOrder(id: String) async throws -> PaymentOrderStatusDto {
        try await request("GET", "api/v1/payments/orders/\(id)")
    }

    func testConfirmOrder(id: String) async throws -> PaymentOrderStatusDto {
        try await request("POST", "api/v1/payments/orders/\(id)/test-confirm")
    }

    func bankCards() async throws -> BankCardsDto {
        try await request("GET", "api/v1/payments/cards")
    }

    func startCardBinding() async throws -> CardBindingActionDto {
        try await request("POST", "api/v1/payments/cards/bindings",
                          body: CardBindingRequest(consentAccepted: true))
    }

    func testConfirmCard(id: String) async throws -> BankCardDto {
        try await request("POST", "api/v1/payments/cards/bindings/\(id)/test-confirm")
    }

    func unbindCard(id: String) async throws {
        let _: EmptyResponse = try await request("DELETE", "api/v1/payments/cards/\(id)")
    }

    // MARK: - 呼吸放松

    func relaxConfig() async throws -> RelaxConfigDto {
        try await request("GET", "api/v1/relax/config")
    }

    func uploadRelaxSession(_ body: RelaxSessionRequest) async throws -> RelaxSessionResponse {
        try await request("POST", "api/v1/relax/sessions", body: body)
    }

    func relaxStats() async throws -> RelaxStatsDto {
        try await request("GET", "api/v1/relax/stats")
    }

    // MARK: - 健康检查

    func health() async throws -> String {
        struct Health: Codable { let status: String; let service: String?; let env: String? }
        let h: Health = try await request("GET", "api/v1/health")
        return h.status
    }
}

/// 用于无响应体接口
struct EmptyResponse: Codable {}
