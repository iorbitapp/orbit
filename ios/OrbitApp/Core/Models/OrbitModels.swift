import Foundation

// MARK: - 请求模型

struct AnonymousAccountRequest: Codable {
    let deviceId: String
    let consentVersion: String = "consent-v1"
    let consentAccepted: Bool
    let adultConfirmed: Bool

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case consentVersion = "consent_version"
        case consentAccepted = "consent_accepted"
        case adultConfirmed = "adult_confirmed"
    }
}

struct AnonymousAccountResponse: Codable {
    let userId: String
    let accessToken: String
    let accountType: String
    let available: Int
    let held: Int

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case accessToken = "access_token"
        case accountType = "account_type"
        case available, held
    }
}

struct RealNameDto: Codable {
    var verificationId: String? = nil
    var status: String = "unverified"
    var provider: String? = nil
    var nameMask: String? = nil
    var idNumberMask: String? = nil
    var isMinor: Bool? = nil
    var failureCode: String? = nil
    var testMode: Bool = false
    var updatedAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case verificationId = "verification_id", status, provider
        case nameMask = "name_mask", idNumberMask = "id_number_mask"
        case isMinor = "is_minor", failureCode = "failure_code"
        case testMode = "test_mode", updatedAt = "updated_at"
    }
}

struct AccountProfileDto: Codable {
    let userId: String
    var accountType: String = "anon"
    var phoneMask: String? = nil
    var phoneBound: Bool = false
    var realName: RealNameDto = RealNameDto()
    var isMinor: Bool = false
    var canStartFocus: Bool = true
    var consentVersion: String = "consent-v1"

    enum CodingKeys: String, CodingKey {
        case userId = "user_id", accountType = "account_type"
        case phoneMask = "phone_mask", phoneBound = "phone_bound"
        case realName = "real_name", isMinor = "is_minor"
        case canStartFocus = "can_start_focus", consentVersion = "consent_version"
    }
}

struct PhoneRequest: Codable { let phone: String }

struct SmsChallengeDto: Codable {
    let requestId: String
    let phoneMask: String
    var expiresInSeconds: Int = 300
    var resendAfterSeconds: Int = 60
    var testMode: Bool = false
    var testCode: String? = nil

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id", phoneMask = "phone_mask"
        case expiresInSeconds = "expires_in_seconds", resendAfterSeconds = "resend_after_seconds"
        case testMode = "test_mode", testCode = "test_code"
    }
}

struct PhoneLoginRequest: Codable {
    let requestId: String
    let code: String
    let deviceId: String
    var consentVersion: String = "consent-v1"
    let consentAccepted: Bool
    let adultConfirmed: Bool

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id", code
        case deviceId = "device_id", consentVersion = "consent_version"
        case consentAccepted = "consent_accepted", adultConfirmed = "adult_confirmed"
    }
}

struct PhoneBindRequest: Codable {
    let requestId: String
    let code: String
    enum CodingKeys: String, CodingKey { case requestId = "request_id", code }
}

struct RealNameRequest: Codable {
    let name: String
    let idNumber: String
    let consentAccepted: Bool
    enum CodingKeys: String, CodingKey {
        case name, idNumber = "id_number", consentAccepted = "consent_accepted"
    }
}

struct SubscriptionDto: Codable {
    var plan: String = "free"
    var active: Bool = false
    var status: String = "none"
    var provider: String? = nil
    var providerConfigured: Bool = false
    var productId: String = "orbit_pro_monthly"
    var expiresAt: String? = nil
    var autoRenewing: Bool = false
    var lastVerifiedAt: String? = nil
    var managementUrl: String = "https://apps.apple.com/account/subscriptions"
    var testMode: Bool = false

    enum CodingKeys: String, CodingKey {
        case plan, active, status, provider
        case providerConfigured = "provider_configured", productId = "product_id"
        case expiresAt = "expires_at", autoRenewing = "auto_renewing"
        case lastVerifiedAt = "last_verified_at", managementUrl = "management_url"
        case testMode = "test_mode"
    }
}

struct ExperimentAssignmentDto: Codable {
    let experimentKey: String
    let variant: String
    var params: [String: AnyCodable] = [:]
    var assignmentVersion: String = "ev-1"

    enum CodingKeys: String, CodingKey {
        case experimentKey = "experiment_key", variant, params
        case assignmentVersion = "assignment_version"
    }

    /// 推荐时长（分钟），默认 30
    var recommendedMinutes: Int {
        guard let p = params["recommended_minutes"] else { return 30 }
        if let i = p.value as? Int { return i }
        if let n = p.value as? NSNumber { return n.intValue }
        if let s = p.value as? String { return Int(s) ?? 30 }
        return 30
    }
}

struct ExperimentsResponse: Codable { var items: [ExperimentAssignmentDto] = [] }

struct InsightSummaryDto: Codable {
    var totalSessions: Int = 0
    var completedSessions: Int = 0
    var protectedSessions: Int = 0
    var completionRate: Double = 0
    var focusDurationSec: Int = 0
    var deductedPhotons: Int = 0
    var returnedCorrections: Int = 0
    var netDeductedPhotons: Int = 0

    enum CodingKeys: String, CodingKey {
        case totalSessions = "total_sessions", completedSessions = "completed_sessions"
        case protectedSessions = "protected_sessions", completionRate = "completion_rate"
        case focusDurationSec = "focus_duration_sec", deductedPhotons = "deducted_photons"
        case returnedCorrections = "returned_corrections", netDeductedPhotons = "net_deducted_photons"
    }
}

struct CategoryInsightDto: Codable {
    let category: String
    var eventCount: Int = 0
    var durationSec: Int = 0
    var deductedPhotons: Int = 0
    enum CodingKeys: String, CodingKey {
        case category, eventCount = "event_count", durationSec = "duration_sec"
        case deductedPhotons = "deducted_photons"
    }
}

struct FocusHourDto: Codable {
    let hour: Int
    var focusDurationSec: Int = 0
    enum CodingKeys: String, CodingKey { case hour, focusDurationSec = "focus_duration_sec" }
}

struct InsightTrendDto: Codable {
    var previousFocusDurationSec: Int = 0
    var focusChangePct: Double? = nil
    var previousCompletionRate: Double = 0
    enum CodingKeys: String, CodingKey {
        case previousFocusDurationSec = "previous_focus_duration_sec"
        case focusChangePct = "focus_change_pct"
        case previousCompletionRate = "previous_completion_rate"
    }
}

struct InsightsResponse: Codable {
    var summary: InsightSummaryDto = InsightSummaryDto()
    var streakDays: Int = 0
    var bestFocusHours: [FocusHourDto] = []
    var byCategory: [CategoryInsightDto] = []
    var trend: InsightTrendDto = InsightTrendDto()
    var metricVersion: String = "mv-2"

    enum CodingKeys: String, CodingKey {
        case summary, streakDays = "streak_days", bestFocusHours = "best_focus_hours"
        case byCategory = "by_category", trend, metricVersion = "metric_version"
    }
}

struct ModeSpecDto: Codable {
    let durationSec: Int
    let hold: Int
    enum CodingKeys: String, CodingKey { case durationSec = "duration_sec", hold }
}

struct RuleConfigDto: Codable {
    var initialPhotons: Int = 500
    /// 10 光子 / 分钟（即 100 光子 / 10 分钟）
    var photonsPerMinute: Int = 10
    var memberMonthlyPhotons: Int = 5000
    var modes: [String: ModeSpecDto] = [:]
    var touchThresholdSec: Int = 3
    var aggregationWindowSec: Int = 60
    var capOncePct: Double = 0.15
    var capDailyPct: Double = 0.5
    var categoryRate: [String: Double] = [:]
    var exitDeductPct: Double = 0.15
    var exitDeductionEnabled: Bool = false
    var rewardEnabled: Bool = false
    var rewardCoef: Double = 0
    var confidenceThreshold: Double = 0.5
    var eventGraceWindowSec: Int = 120

    enum CodingKeys: String, CodingKey {
        case initialPhotons = "initial_photons", modes
        case photonsPerMinute = "photons_per_minute"
        case memberMonthlyPhotons = "member_monthly_photons"
        case touchThresholdSec = "touch_threshold_sec", aggregationWindowSec = "aggregation_window_sec"
        case capOncePct = "cap_once_pct", capDailyPct = "cap_daily_pct"
        case categoryRate = "category_rate", exitDeductPct = "exit_deduct_pct"
        case exitDeductionEnabled = "exit_deduction_enabled", rewardEnabled = "reward_enabled"
        case rewardCoef = "reward_coef", confidenceThreshold = "confidence_threshold"
        case eventGraceWindowSec = "event_grace_window_sec"
    }
}

struct RuleEnvelope: Codable {
    let ruleVersion: String
    let config: RuleConfigDto
    var disclaimer: String? = nil
    enum CodingKeys: String, CodingKey {
        case ruleVersion = "rule_version", config, disclaimer
    }
}

struct SessionCreateRequest: Codable {
    let mode: String
    let durationSec: Int
    let holdAmount: Int
    let targetApps: [String]
    let whitelistApps: [String]
    let ruleVersion: String
    let idempotencyKey: String
    let title: String?

    enum CodingKeys: String, CodingKey {
        case mode, durationSec = "duration_sec", holdAmount = "hold_amount"
        case targetApps = "target_apps", whitelistApps = "whitelist_apps"
        case ruleVersion = "rule_version", idempotencyKey = "idempotency_key", title
    }
}

struct DeductionDto: Codable {
    let eventId: String
    let category: String
    let appToken: String
    var startAt: String? = nil
    var endAt: String? = nil
    var durationSec: Int = 0
    let amount: Int
    var reasonCode: String? = nil

    enum CodingKeys: String, CodingKey {
        case eventId = "event_id", category, appToken = "app_token"
        case startAt = "start_at", endAt = "end_at", durationSec = "duration_sec"
        case amount, reasonCode = "reason_code"
    }
}

struct BalanceDto: Codable { let available: Int; let held: Int }

struct SessionResultDto: Codable {
    var sessionId: String = ""
    var status: String = "SETTLED"
    var deducted: Int = 0
    var exitDeducted: Int = 0
    var released: Int = 0
    var rewarded: Int = 0
    var holdAmount: Int = 0
    var before: BalanceDto? = nil
    var after: BalanceDto? = nil
    var deductions: [DeductionDto] = []
    var protectionReason: String? = nil
    var ruleVersion: String? = nil
    var settledAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id", status
        case deducted = "D", exitDeducted = "X", released = "R", rewarded = "B"
        case holdAmount = "hold_amount", before, after, deductions
        case protectionReason = "protection_reason", ruleVersion = "rule_version"
        case settledAt = "settled_at"
    }
}

struct SessionDto: Codable {
    let sessionId: String
    let status: String
    let mode: String
    var title: String? = nil
    let durationSec: Int
    let holdAmount: Int
    let startAt: String
    let plannedEndAt: String
    var endAt: String? = nil
    let ruleVersion: String
    var protectionReason: String? = nil
    var result: SessionResultDto? = nil

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id", status, mode, title
        case durationSec = "duration_sec", holdAmount = "hold_amount"
        case startAt = "start_at", plannedEndAt = "planned_end_at", endAt = "end_at"
        case ruleVersion = "rule_version", protectionReason = "protection_reason", result
    }
}

struct SessionsPageDto: Codable {
    var items: [SessionDto] = []
    var page: Int = 1
    var pageSize: Int = 20
    enum CodingKeys: String, CodingKey { case items, page, pageSize = "page_size" }
}

// MARK: - 支付

struct PaymentProductDto: Codable {
    let productId: String
    let name: String
    let photonAmount: Int
    let amountCents: Int
    var currency: String = "CNY"
    enum CodingKeys: String, CodingKey {
        case productId = "product_id", name, photonAmount = "photon_amount"
        case amountCents = "amount_cents", currency
    }
}

struct PaymentMethodDto: Codable { let method: String; var enabled: Bool = false }

struct PaymentCatalogDto: Codable {
    var products: [PaymentProductDto] = []
    var methods: [PaymentMethodDto] = []
    var testMode: Bool = false
    enum CodingKeys: String, CodingKey { case products, methods, testMode = "test_mode" }
}

struct PaymentOrderDto: Codable {
    let orderId: String
    let orderNo: String
    let productId: String
    let method: String
    let amountCents: Int
    let photonAmount: Int
    var currency: String = "CNY"
    let status: String
    var cardBindingId: String? = nil
    var expiresAt: String? = nil
    var paidAt: String? = nil
    var createdAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case orderId = "order_id", orderNo = "order_no", productId = "product_id"
        case method, amountCents = "amount_cents", photonAmount = "photon_amount"
        case currency, status, cardBindingId = "card_binding_id"
        case expiresAt = "expires_at", paidAt = "paid_at", createdAt = "created_at"
    }
}

struct PaymentOrderActionDto: Codable {
    let order: PaymentOrderDto
    var paymentUrl: String? = nil
    var testMode: Bool = false
    enum CodingKeys: String, CodingKey {
        case order, paymentUrl = "payment_url", testMode = "test_mode"
    }
}

struct PaymentOrderStatusDto: Codable { let order: PaymentOrderDto }
struct PaymentOrdersDto: Codable { var items: [PaymentOrderDto] = [] }

struct CreatePaymentOrderRequest: Codable {
    let productId: String
    let method: String
    let idempotencyKey: String
    let consentAccepted: Bool
    var cardBindingId: String? = nil

    enum CodingKeys: String, CodingKey {
        case productId = "product_id", method, idempotencyKey = "idempotency_key"
        case consentAccepted = "consent_accepted", cardBindingId = "card_binding_id"
    }
}

struct BankCardDto: Codable {
    let bindingId: String
    let status: String
    var bankName: String? = nil
    var cardType: String? = nil
    var last4: String? = nil
    var testMode: Bool = false

    enum CodingKeys: String, CodingKey {
        case bindingId = "binding_id", status, bankName = "bank_name"
        case cardType = "card_type", last4, testMode = "test_mode"
    }
}

struct CardBindingActionDto: Codable {
    let bindingId: String
    let status: String
    var actionUrl: String? = nil
    var testMode: Bool = false
    enum CodingKeys: String, CodingKey {
        case bindingId = "binding_id", status, actionUrl = "action_url", testMode = "test_mode"
    }
}

struct CardBindingRequest: Codable {
    let consentAccepted: Bool
    enum CodingKeys: String, CodingKey { case consentAccepted = "consent_accepted" }
}

struct BankCardsDto: Codable { var items: [BankCardDto] = [] }

// MARK: - 事件与结算

struct EventUploadDto: Codable {
    let eventId: String
    let category: String
    let appToken: String
    let startAt: String
    let endAt: String
    var source: String = "usage_stats"
    var quality: String = "normal"
    var confidence: Double = 1.0

    enum CodingKeys: String, CodingKey {
        case eventId = "event_id", category, appToken = "app_token"
        case startAt = "start_at", endAt = "end_at"
        case source, quality, confidence
    }
}

struct EventBatchRequest: Codable {
    let batchId: String
    let events: [EventUploadDto]
    enum CodingKeys: String, CodingKey { case batchId = "batch_id", events }
}

struct EventBatchResponse: Codable {
    var accepted: Int = 0
    var duplicates: Int = 0
    var protected: Int = 0
    var items: [String] = []
}

struct SettleRequest: Codable {
    let idempotencyKey: String
    var exitRequested: Bool = false
    var protectedReason: String? = nil

    enum CodingKeys: String, CodingKey {
        case idempotencyKey = "idempotency_key"
        case exitRequested = "exit_requested"
        case protectedReason = "protected_reason"
    }
}

struct ProtectRequest: Codable { let reason: String }

// MARK: - 光子账本与记录

struct AccountDto: Codable {
    let available: Int
    let held: Int
    var totalEarned: Int = 0
    var totalDeducted: Int = 0
    var plan: String = "free"
    var monthlyPhotons: Int = 0
    var monthlyPeriod: String?
    var monthlyGranted: Bool = false

    enum CodingKeys: String, CodingKey {
        case available, held, plan
        case totalEarned = "total_earned", totalDeducted = "total_deducted"
        case monthlyPhotons = "monthly_photons"
        case monthlyPeriod = "monthly_period"
        case monthlyGranted = "monthly_granted"
    }
}

struct LedgerItemDto: Codable {
    let ledgerId: String
    let type: String
    let amount: Int
    let availableBefore: Int
    let availableAfter: Int
    let heldBefore: Int
    let heldAfter: Int
    var sessionId: String? = nil
    var eventId: String? = nil
    var ruleVersion: String? = nil
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case ledgerId = "ledger_id", type, amount
        case availableBefore = "available_before", availableAfter = "available_after"
        case heldBefore = "held_before", heldAfter = "held_after"
        case sessionId = "session_id", eventId = "event_id"
        case ruleVersion = "rule_version", createdAt = "created_at"
    }
}

struct LedgerPageDto: Codable {
    var items: [LedgerItemDto] = []
    var page: Int = 1
    var pageSize: Int = 20
    enum CodingKeys: String, CodingKey { case items, page, pageSize = "page_size" }
}

struct DailyRecordDto: Codable {
    let date: String
    var focusDurationSec: Int = 0
    var sessions: Int = 0
    var completed: Int = 0
    var protected: Int = 0
    var deductedPhotons: Int = 0

    enum CodingKeys: String, CodingKey {
        case date, focusDurationSec = "focus_duration_sec", sessions, completed, protected
        case deductedPhotons = "deducted_photons"
    }
}

struct RecordsResponse: Codable { var items: [DailyRecordDto] = [] }

struct AppealRequest: Codable {
    let reason: String
    var note: String? = nil
    let appealKey: String
    enum CodingKeys: String, CodingKey { case reason, note, appealKey = "appeal_key" }
}

struct AppealDto: Codable {
    let appealId: String
    let eventId: String
    let status: String
    let reason: String
    var note: String? = nil
    var reviewResult: String? = nil
    var createdAt: String? = nil
    var resolvedAt: String? = nil

    enum CodingKeys: String, CodingKey {
        case appealId = "appeal_id", eventId = "event_id", status, reason, note
        case reviewResult = "review_result", createdAt = "created_at", resolvedAt = "resolved_at"
    }
}

// MARK: - 呼吸放松

struct BreathPatternDto: Codable, Identifiable {
    let id: String
    let name: String
    var description: String? = nil
    let inhaleSec: Int
    let holdSec: Int
    let exhaleSec: Int
    let holdAfterSec: Int
    var suggestedCycles: Int = 4

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case inhaleSec = "inhale_sec", holdSec = "hold_sec"
        case exhaleSec = "exhale_sec", holdAfterSec = "hold_after_sec"
        case suggestedCycles = "suggested_cycles"
    }

    /// 单轮总时长（秒）
    var cycleSec: Int { inhaleSec + holdSec + exhaleSec + holdAfterSec }
}

struct NoiseFilterDto: Codable {
    var type: String = "lowpass"
    var cutoffHz: Double = 500
    var q: Double = 0.7
    enum CodingKeys: String, CodingKey {
        case type, q
        case cutoffHz = "cutoff_hz"
    }
}

struct NoiseLfoDto: Codable {
    var freqHz: Double = 0.1
    var depth: Double = 0.5
    enum CodingKeys: String, CodingKey {
        case depth
        case freqHz = "freq_hz"
    }
}

struct NoiseSourceDto: Codable, Identifiable {
    let id: String
    let name: String
    var asset: String = ""
    var kind: String = "pink"
    var filter: NoiseFilterDto = NoiseFilterDto()
    var lfo: NoiseLfoDto = NoiseLfoDto()
    var crackle: Double = 0
    var defaultVolume: Double = 0.5

    enum CodingKeys: String, CodingKey {
        case id, name, asset, kind, filter, lfo, crackle
        case defaultVolume = "default_volume"
    }
}

struct RelaxConfigDto: Codable {
    var version: String = "relax-v3"
    var patterns: [BreathPatternDto] = []
    var noises: [NoiseSourceDto] = []
    var maxMix: Int = 3
    var timerOptionsSec: [Int] = [180, 300, 600, 900, 1800, 3600]
    var maxTimerSec: Int = 3600
    var timerStepSec: Int = 60
    var disclaimer: String? = nil

    enum CodingKeys: String, CodingKey {
        case version, patterns, noises, disclaimer
        case maxMix = "max_mix", timerOptionsSec = "timer_options_sec"
        case maxTimerSec = "max_timer_sec", timerStepSec = "timer_step_sec"
    }

    /// 服务端未返回时的内置兜底，保证离线可用
    static let fallback: RelaxConfigDto = {
        var c = RelaxConfigDto()
        c.patterns = [
            BreathPatternDto(id: "478", name: "4-7-8 呼吸", description: "吸 4 · 屏 7 · 呼 8",
                             inhaleSec: 4, holdSec: 7, exhaleSec: 8, holdAfterSec: 0, suggestedCycles: 4),
            BreathPatternDto(id: "even", name: "均匀呼吸", description: "吸 4 · 呼 4",
                             inhaleSec: 4, holdSec: 0, exhaleSec: 4, holdAfterSec: 0, suggestedCycles: 8),
            BreathPatternDto(id: "box", name: "箱式呼吸", description: "吸屏呼屏各 4 秒",
                             inhaleSec: 4, holdSec: 4, exhaleSec: 4, holdAfterSec: 4, suggestedCycles: 6),
            BreathPatternDto(id: "belly", name: "腹式深呼吸", description: "吸 4 · 屏 2 · 呼 6",
                             inhaleSec: 4, holdSec: 2, exhaleSec: 6, holdAfterSec: 0, suggestedCycles: 6),
            BreathPatternDto(id: "calm", name: "舒缓呼吸", description: "吸 5 · 呼 5",
                             inhaleSec: 5, holdSec: 0, exhaleSec: 5, holdAfterSec: 0, suggestedCycles: 6),
        ]
        c.noises = [
            NoiseSourceDto(id: "wind", name: "微风", asset: "wind.pcm", kind: "pink",
                           filter: NoiseFilterDto(type: "lowpass", cutoffHz: 520, q: 0.7),
                           lfo: NoiseLfoDto(freqHz: 0.08, depth: 0.65), crackle: 0, defaultVolume: 0.55),
            NoiseSourceDto(id: "ocean", name: "海浪", asset: "ocean.pcm", kind: "brown",
                           filter: NoiseFilterDto(type: "lowpass", cutoffHz: 860, q: 0.7),
                           lfo: NoiseLfoDto(freqHz: 0.12, depth: 0.85), crackle: 0, defaultVolume: 0.6),
            NoiseSourceDto(id: "rain", name: "细雨", asset: "rain.pcm", kind: "white",
                           filter: NoiseFilterDto(type: "highpass", cutoffHz: 900, q: 0.5),
                           lfo: NoiseLfoDto(freqHz: 0.4, depth: 0.12), crackle: 3, defaultVolume: 0.5),
            NoiseSourceDto(id: "stream", name: "溪流", asset: "stream.pcm", kind: "pink",
                           filter: NoiseFilterDto(type: "bandpass", cutoffHz: 1300, q: 0.9),
                           lfo: NoiseLfoDto(freqHz: 1.1, depth: 0.35), crackle: 0, defaultVolume: 0.5),
            NoiseSourceDto(id: "campfire", name: "篝火", asset: "campfire.pcm", kind: "brown",
                           filter: NoiseFilterDto(type: "lowpass", cutoffHz: 420, q: 0.7),
                           lfo: NoiseLfoDto(freqHz: 0.15, depth: 0.3), crackle: 6, defaultVolume: 0.45),
        ]
        return c
    }()
}

struct RelaxSessionRequest: Codable {
    let patternId: String
    let noiseId: String?
    let plannedSec: Int
    let actualSec: Int
    let cycles: Int
    let completed: Bool
    let idempotencyKey: String

    enum CodingKeys: String, CodingKey {
        case patternId = "pattern_id", noiseId = "noise_id"
        case plannedSec = "planned_sec", actualSec = "actual_sec"
        case cycles, completed, idempotencyKey = "idempotency_key"
    }
}

struct RelaxSessionResponse: Codable {
    var recordId: String = ""
    var created: Bool = false
    var patternId: String = ""
    var actualSec: Int = 0
    enum CodingKeys: String, CodingKey {
        case created
        case recordId = "record_id", patternId = "pattern_id", actualSec = "actual_sec"
    }
}

struct RelaxDayDto: Codable {
    var date: String = ""
    var sec: Int = 0
}

struct RelaxStatsDto: Codable {
    var totalSec: Int = 0
    var totalSessions: Int = 0
    var completedSessions: Int = 0
    var streakDays: Int = 0
    var byPattern: [String: Int] = [:]
    var last7Days: [RelaxDayDto] = []

    enum CodingKeys: String, CodingKey {
        case totalSec = "total_sec", totalSessions = "total_sessions"
        case completedSessions = "completed_sessions", streakDays = "streak_days"
        case byPattern = "by_pattern", last7Days = "last_7_days"
    }
}

struct ErrorEnvelope: Codable { let error: ErrorBody }
struct ErrorBody: Codable {
    var code: String = "UNKNOWN"
    var message: String = "请求失败"
    var details: [String: AnyCodable] = [:]
}

/// 通用 JSON 值容器，用于 experiments.params 等动态字段
struct AnyCodable: Codable {
    let value: Any
    init(_ value: Any) { self.value = value }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { value = b }
        else if let i = try? c.decode(Int.self) { value = i }
        else if let d = try? c.decode(Double.self) { value = d }
        else if let s = try? c.decode(String.self) { value = s }
        else if let a = try? c.decode([AnyCodable].self) { value = a.map { $0.value } }
        else if let o = try? c.decode([String: AnyCodable].self) { value = o.mapValues { $0.value } }
        else { value = NSNull() }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case let v as Bool: try c.encode(v)
        case let v as Int: try c.encode(v)
        case let v as Double: try c.encode(v)
        case let v as String: try c.encode(v)
        default: try c.encodeNil()
        }
    }
}
