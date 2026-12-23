package com.orbit.app.core.network

import com.jakewharton.retrofit2.converter.kotlinx.serialization.asConverterFactory
import java.util.concurrent.TimeUnit
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.logging.HttpLoggingInterceptor
import retrofit2.Retrofit
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Query

@Serializable
data class AnonymousAccountRequest(
    @SerialName("device_id") val deviceId: String,
    @SerialName("consent_version") val consentVersion: String = "consent-v1",
    @SerialName("consent_accepted") val consentAccepted: Boolean,
    @SerialName("adult_confirmed") val adultConfirmed: Boolean
)

@Serializable
data class AnonymousAccountResponse(
    @SerialName("user_id") val userId: String,
    @SerialName("access_token") val accessToken: String,
    @SerialName("account_type") val accountType: String,
    val available: Int,
    val held: Int
)

@Serializable
data class RealNameDto(
    @SerialName("verification_id") val verificationId: String? = null,
    val status: String = "unverified",
    val provider: String? = null,
    @SerialName("name_mask") val nameMask: String? = null,
    @SerialName("id_number_mask") val idNumberMask: String? = null,
    @SerialName("is_minor") val isMinor: Boolean? = null,
    @SerialName("failure_code") val failureCode: String? = null,
    @SerialName("test_mode") val testMode: Boolean = false,
    @SerialName("updated_at") val updatedAt: String? = null
)

@Serializable
data class AccountProfileDto(
    @SerialName("user_id") val userId: String,
    @SerialName("account_type") val accountType: String = "anon",
    @SerialName("phone_mask") val phoneMask: String? = null,
    @SerialName("phone_bound") val phoneBound: Boolean = false,
    @SerialName("real_name") val realName: RealNameDto = RealNameDto(),
    @SerialName("is_minor") val isMinor: Boolean = false,
    @SerialName("can_start_focus") val canStartFocus: Boolean = true,
    @SerialName("consent_version") val consentVersion: String = "consent-v1"
)

@Serializable
data class PhoneRequest(val phone: String)

@Serializable
data class SmsChallengeDto(
    @SerialName("request_id") val requestId: String,
    @SerialName("phone_mask") val phoneMask: String,
    @SerialName("expires_in_seconds") val expiresInSeconds: Int = 300,
    @SerialName("resend_after_seconds") val resendAfterSeconds: Int = 60,
    @SerialName("test_mode") val testMode: Boolean = false,
    @SerialName("test_code") val testCode: String? = null
)

@Serializable
data class PhoneLoginRequest(
    @SerialName("request_id") val requestId: String,
    val code: String,
    @SerialName("device_id") val deviceId: String,
    @SerialName("consent_version") val consentVersion: String = "consent-v1",
    @SerialName("consent_accepted") val consentAccepted: Boolean,
    @SerialName("adult_confirmed") val adultConfirmed: Boolean
)

@Serializable
data class PhoneBindRequest(
    @SerialName("request_id") val requestId: String,
    val code: String
)

@Serializable
data class RealNameRequest(
    val name: String,
    @SerialName("id_number") val idNumber: String,
    @SerialName("consent_accepted") val consentAccepted: Boolean
)

@Serializable
data class SubscriptionDto(
    val plan: String = "free",
    val active: Boolean = false,
    val status: String = "none",
    val provider: String? = null,
    @SerialName("provider_configured") val providerConfigured: Boolean = false,
    @SerialName("product_id") val productId: String = "orbit_pro_monthly",
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("auto_renewing") val autoRenewing: Boolean = false,
    @SerialName("last_verified_at") val lastVerifiedAt: String? = null,
    @SerialName("management_url") val managementUrl: String = "https://play.google.com/store/account/subscriptions",
    @SerialName("test_mode") val testMode: Boolean = false
)

@Serializable
data class GooglePlayVerifyRequest(
    @SerialName("product_id") val productId: String,
    @SerialName("purchase_token") val purchaseToken: String
)

@Serializable
data class ExperimentAssignmentDto(
    @SerialName("experiment_key") val experimentKey: String,
    val variant: String,
    val params: Map<String, JsonElement> = emptyMap(),
    @SerialName("assignment_version") val assignmentVersion: String = "ev-1"
)

@Serializable
data class ExperimentsResponse(val items: List<ExperimentAssignmentDto> = emptyList())

@Serializable
data class InsightSummaryDto(
    @SerialName("total_sessions") val totalSessions: Int = 0,
    @SerialName("completed_sessions") val completedSessions: Int = 0,
    @SerialName("protected_sessions") val protectedSessions: Int = 0,
    @SerialName("completion_rate") val completionRate: Double = 0.0,
    @SerialName("focus_duration_sec") val focusDurationSec: Int = 0,
    @SerialName("deducted_photons") val deductedPhotons: Int = 0,
    @SerialName("returned_corrections") val returnedCorrections: Int = 0,
    @SerialName("net_deducted_photons") val netDeductedPhotons: Int = 0
)

@Serializable
data class CategoryInsightDto(
    val category: String,
    @SerialName("event_count") val eventCount: Int = 0,
    @SerialName("duration_sec") val durationSec: Int = 0,
    @SerialName("deducted_photons") val deductedPhotons: Int = 0
)

@Serializable
data class FocusHourDto(
    val hour: Int,
    @SerialName("focus_duration_sec") val focusDurationSec: Int = 0
)

@Serializable
data class InsightTrendDto(
    @SerialName("previous_focus_duration_sec") val previousFocusDurationSec: Int = 0,
    @SerialName("focus_change_pct") val focusChangePct: Double? = null,
    @SerialName("previous_completion_rate") val previousCompletionRate: Double = 0.0
)

@Serializable
data class InsightsResponse(
    val summary: InsightSummaryDto = InsightSummaryDto(),
    @SerialName("streak_days") val streakDays: Int = 0,
    @SerialName("best_focus_hours") val bestFocusHours: List<FocusHourDto> = emptyList(),
    @SerialName("by_category") val byCategory: List<CategoryInsightDto> = emptyList(),
    val trend: InsightTrendDto = InsightTrendDto(),
    @SerialName("metric_version") val metricVersion: String = "mv-2"
)

@Serializable
data class ModeSpecDto(
    @SerialName("duration_sec") val durationSec: Int,
    val hold: Int
)

@Serializable
data class RuleConfigDto(
    @SerialName("initial_photons") val initialPhotons: Int = 500,
    @SerialName("photons_per_minute") val photonsPerMinute: Int = 10,
    @SerialName("member_monthly_photons") val memberMonthlyPhotons: Int = 5000,
    val modes: Map<String, ModeSpecDto> = emptyMap(),
    @SerialName("touch_threshold_sec") val touchThresholdSec: Int = 3,
    @SerialName("aggregation_window_sec") val aggregationWindowSec: Int = 60,
    @SerialName("cap_once_pct") val capOncePct: Double = 0.15,
    @SerialName("cap_daily_pct") val capDailyPct: Double = 0.5,
    @SerialName("category_rate") val categoryRate: Map<String, Double> = emptyMap(),
    @SerialName("exit_deduct_pct") val exitDeductPct: Double = 0.15,
    @SerialName("exit_deduction_enabled") val exitDeductionEnabled: Boolean = false,
    @SerialName("reward_enabled") val rewardEnabled: Boolean = false,
    @SerialName("reward_coef") val rewardCoef: Double = 0.0,
    @SerialName("confidence_threshold") val confidenceThreshold: Double = 0.5,
    @SerialName("event_grace_window_sec") val eventGraceWindowSec: Int = 120
)

@Serializable
data class RuleEnvelope(
    @SerialName("rule_version") val ruleVersion: String,
    val config: RuleConfigDto,
    val disclaimer: String? = null
)

@Serializable
data class SessionCreateRequest(
    val mode: String,
    @SerialName("duration_sec") val durationSec: Int,
    @SerialName("hold_amount") val holdAmount: Int,
    @SerialName("target_apps") val targetApps: List<String>,
    @SerialName("whitelist_apps") val whitelistApps: List<String>,
    @SerialName("rule_version") val ruleVersion: String,
    @SerialName("idempotency_key") val idempotencyKey: String,
    val title: String? = null
)

@Serializable
data class DeductionDto(
    @SerialName("event_id") val eventId: String,
    val category: String,
    @SerialName("app_token") val appToken: String,
    @SerialName("start_at") val startAt: String? = null,
    @SerialName("end_at") val endAt: String? = null,
    @SerialName("duration_sec") val durationSec: Int = 0,
    val amount: Int,
    @SerialName("reason_code") val reasonCode: String? = null
)

@Serializable
data class BalanceDto(val available: Int, val held: Int)

@Serializable
data class SessionResultDto(
    @SerialName("session_id") val sessionId: String = "",
    val status: String = "SETTLED",
    @SerialName("D") val deducted: Int = 0,
    @SerialName("X") val exitDeducted: Int = 0,
    @SerialName("R") val released: Int = 0,
    @SerialName("B") val rewarded: Int = 0,
    @SerialName("hold_amount") val holdAmount: Int = 0,
    val before: BalanceDto? = null,
    val after: BalanceDto? = null,
    val deductions: List<DeductionDto> = emptyList(),
    @SerialName("protection_reason") val protectionReason: String? = null,
    @SerialName("rule_version") val ruleVersion: String? = null,
    @SerialName("settled_at") val settledAt: String? = null
)

@Serializable
data class SessionDto(
    @SerialName("session_id") val sessionId: String,
    val status: String,
    val mode: String,
    val title: String? = null,
    @SerialName("duration_sec") val durationSec: Int,
    @SerialName("hold_amount") val holdAmount: Int,
    @SerialName("start_at") val startAt: String,
    @SerialName("planned_end_at") val plannedEndAt: String,
    @SerialName("end_at") val endAt: String? = null,
    @SerialName("rule_version") val ruleVersion: String,
    @SerialName("protection_reason") val protectionReason: String? = null,
    val result: SessionResultDto? = null
)

@Serializable
data class SessionsPageDto(
    val items: List<SessionDto> = emptyList(),
    val page: Int = 1,
    @SerialName("page_size") val pageSize: Int = 20
)

@Serializable
data class PaymentProductDto(
    @SerialName("product_id") val productId: String,
    val name: String,
    @SerialName("photon_amount") val photonAmount: Int,
    @SerialName("amount_cents") val amountCents: Int,
    val currency: String = "CNY"
)

@Serializable
data class PaymentMethodDto(val method: String, val enabled: Boolean = false)

@Serializable
data class PaymentCatalogDto(
    val products: List<PaymentProductDto> = emptyList(),
    val methods: List<PaymentMethodDto> = emptyList(),
    @SerialName("test_mode") val testMode: Boolean = false
)

@Serializable
data class PaymentOrderDto(
    @SerialName("order_id") val orderId: String,
    @SerialName("order_no") val orderNo: String,
    @SerialName("product_id") val productId: String,
    val method: String,
    @SerialName("amount_cents") val amountCents: Int,
    @SerialName("photon_amount") val photonAmount: Int,
    val currency: String = "CNY",
    val status: String,
    @SerialName("card_binding_id") val cardBindingId: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("paid_at") val paidAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class PaymentOrderActionDto(
    val order: PaymentOrderDto,
    @SerialName("payment_url") val paymentUrl: String? = null,
    @SerialName("test_mode") val testMode: Boolean = false
)

@Serializable
data class PaymentOrderStatusDto(val order: PaymentOrderDto)

@Serializable
data class PaymentOrdersDto(val items: List<PaymentOrderDto> = emptyList())

@Serializable
data class CreatePaymentOrderRequest(
    @SerialName("product_id") val productId: String,
    val method: String,
    @SerialName("idempotency_key") val idempotencyKey: String,
    @SerialName("consent_accepted") val consentAccepted: Boolean,
    @SerialName("card_binding_id") val cardBindingId: String? = null
)

@Serializable
data class BankCardDto(
    @SerialName("binding_id") val bindingId: String,
    val status: String,
    @SerialName("bank_name") val bankName: String? = null,
    @SerialName("card_type") val cardType: String? = null,
    val last4: String? = null,
    @SerialName("test_mode") val testMode: Boolean = false
)

@Serializable
data class CardBindingActionDto(
    @SerialName("binding_id") val bindingId: String,
    val status: String,
    @SerialName("action_url") val actionUrl: String? = null,
    @SerialName("test_mode") val testMode: Boolean = false
)

@Serializable
data class CardBindingRequest(@SerialName("consent_accepted") val consentAccepted: Boolean)

@Serializable
data class BankCardsDto(val items: List<BankCardDto> = emptyList())

@Serializable
data class EventUploadDto(
    @SerialName("event_id") val eventId: String,
    val category: String,
    @SerialName("app_token") val appToken: String,
    @SerialName("start_at") val startAt: String,
    @SerialName("end_at") val endAt: String,
    val source: String = "usage_stats",
    val quality: String = "normal",
    val confidence: Double = 1.0
)

@Serializable
data class EventBatchRequest(
    @SerialName("batch_id") val batchId: String,
    val events: List<EventUploadDto>
)

@Serializable
data class EventBatchResponse(
    val accepted: Int = 0,
    val duplicates: Int = 0,
    val protected: Int = 0,
    val items: List<String> = emptyList()
)

@Serializable
data class SettleRequest(
    @SerialName("idempotency_key") val idempotencyKey: String,
    @SerialName("exit_requested") val exitRequested: Boolean = false,
    @SerialName("protected_reason") val protectedReason: String? = null
)

@Serializable
data class ProtectRequest(val reason: String)

@Serializable
data class AccountDto(
    val available: Int,
    val held: Int,
    @SerialName("total_earned") val totalEarned: Int = 0,
    @SerialName("total_deducted") val totalDeducted: Int = 0,
    val plan: String = "free",
    @SerialName("monthly_photons") val monthlyPhotons: Int = 0,
    @SerialName("monthly_period") val monthlyPeriod: String? = null,
    @SerialName("monthly_granted") val monthlyGranted: Boolean = false
)

@Serializable
data class LedgerItemDto(
    @SerialName("ledger_id") val ledgerId: String,
    val type: String,
    val amount: Int,
    @SerialName("available_before") val availableBefore: Int,
    @SerialName("available_after") val availableAfter: Int,
    @SerialName("held_before") val heldBefore: Int,
    @SerialName("held_after") val heldAfter: Int,
    @SerialName("session_id") val sessionId: String? = null,
    @SerialName("event_id") val eventId: String? = null,
    @SerialName("rule_version") val ruleVersion: String? = null,
    @SerialName("created_at") val createdAt: String
)

@Serializable
data class LedgerPageDto(
    val items: List<LedgerItemDto> = emptyList(),
    val page: Int = 1,
    @SerialName("page_size") val pageSize: Int = 20
)

@Serializable
data class DailyRecordDto(
    val date: String,
    @SerialName("focus_duration_sec") val focusDurationSec: Int = 0,
    val sessions: Int = 0,
    val completed: Int = 0,
    val protected: Int = 0,
    @SerialName("deducted_photons") val deductedPhotons: Int = 0
)

@Serializable
data class RecordsResponse(val items: List<DailyRecordDto> = emptyList())

@Serializable
data class AppealRequest(
    val reason: String,
    val note: String? = null,
    @SerialName("appeal_key") val appealKey: String
)

@Serializable
data class AppealDto(
    @SerialName("appeal_id") val appealId: String,
    @SerialName("event_id") val eventId: String,
    val status: String,
    val reason: String,
    val note: String? = null,
    @SerialName("review_result") val reviewResult: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("resolved_at") val resolvedAt: String? = null
)

// ===== 呼吸放松 =====

@Serializable
data class BreathPatternDto(
    val id: String,
    val name: String,
    val description: String? = null,
    @SerialName("inhale_sec") val inhaleSec: Int,
    @SerialName("hold_sec") val holdSec: Int,
    @SerialName("exhale_sec") val exhaleSec: Int,
    @SerialName("hold_after_sec") val holdAfterSec: Int,
    @SerialName("suggested_cycles") val suggestedCycles: Int = 4
) {
    val cycleSec: Int get() = inhaleSec + holdSec + exhaleSec + holdAfterSec
}

@Serializable
data class NoiseFilterDto(
    val type: String = "lowpass",
    @SerialName("cutoff_hz") val cutoffHz: Double = 500.0,
    val q: Double = 0.7
)

@Serializable
data class NoiseLfoDto(
    @SerialName("freq_hz") val freqHz: Double = 0.1,
    val depth: Double = 0.5
)

@Serializable
data class NoiseSourceDto(
    val id: String,
    val name: String,
    val asset: String = "",
    val kind: String = "pink",
    val filter: NoiseFilterDto = NoiseFilterDto(),
    val lfo: NoiseLfoDto = NoiseLfoDto(),
    val crackle: Double = 0.0,
    @SerialName("default_volume") val defaultVolume: Double = 0.5
)

@Serializable
data class RelaxConfigDto(
    val version: String = "relax-v3",
    val patterns: List<BreathPatternDto> = emptyList(),
    val noises: List<NoiseSourceDto> = emptyList(),
    @SerialName("max_mix") val maxMix: Int = 3,
    @SerialName("timer_options_sec") val timerOptionsSec: List<Int> = listOf(180, 300, 600, 900, 1800, 3600),
    @SerialName("max_timer_sec") val maxTimerSec: Int = 3600,
    @SerialName("timer_step_sec") val timerStepSec: Int = 60,
    val disclaimer: String? = null
) {
    companion object {
        val FALLBACK = RelaxConfigDto(
            patterns = listOf(
                BreathPatternDto("478", "4-7-8 呼吸", "吸 4 · 屏 7 · 呼 8", 4, 7, 8, 0, 4),
                BreathPatternDto("even", "均匀呼吸", "吸 4 · 呼 4", 4, 0, 4, 0, 8),
                BreathPatternDto("box", "箱式呼吸", "吸屏呼屏各 4 秒", 4, 4, 4, 4, 6),
                BreathPatternDto("belly", "腹式深呼吸", "吸 4 · 屏 2 · 呼 6", 4, 2, 6, 0, 6),
                BreathPatternDto("calm", "舒缓呼吸", "吸 5 · 呼 5", 5, 0, 5, 0, 6)
            ),
            noises = listOf(
                NoiseSourceDto("wind", "微风", "wind.pcm", "pink", NoiseFilterDto("lowpass", 520.0, 0.7), NoiseLfoDto(0.08, 0.65), 0.0, 0.55),
                NoiseSourceDto("ocean", "海浪", "ocean.pcm", "brown", NoiseFilterDto("lowpass", 860.0, 0.7), NoiseLfoDto(0.12, 0.85), 0.0, 0.6),
                NoiseSourceDto("rain", "细雨", "rain.pcm", "white", NoiseFilterDto("highpass", 900.0, 0.5), NoiseLfoDto(0.4, 0.12), 3.0, 0.5),
                NoiseSourceDto("stream", "溪流", "stream.pcm", "pink", NoiseFilterDto("bandpass", 1300.0, 0.9), NoiseLfoDto(1.1, 0.35), 0.0, 0.5),
                NoiseSourceDto("campfire", "篝火", "campfire.pcm", "brown", NoiseFilterDto("lowpass", 420.0, 0.7), NoiseLfoDto(0.15, 0.3), 6.0, 0.45)
            )
        )
    }
}

@Serializable
data class RelaxSessionRequest(
    @SerialName("pattern_id") val patternId: String,
    @SerialName("noise_id") val noiseId: String? = null,
    @SerialName("planned_sec") val plannedSec: Int,
    @SerialName("actual_sec") val actualSec: Int,
    val cycles: Int,
    val completed: Boolean,
    @SerialName("idempotency_key") val idempotencyKey: String
)

@Serializable
data class RelaxSessionResponse(
    @SerialName("record_id") val recordId: String = "",
    val created: Boolean = false,
    @SerialName("pattern_id") val patternId: String = "",
    @SerialName("actual_sec") val actualSec: Int = 0
)

@Serializable
data class RelaxDayDto(val date: String = "", val sec: Int = 0)

@Serializable
data class RelaxStatsDto(
    @SerialName("total_sec") val totalSec: Int = 0,
    @SerialName("total_sessions") val totalSessions: Int = 0,
    @SerialName("completed_sessions") val completedSessions: Int = 0,
    @SerialName("streak_days") val streakDays: Int = 0,
    @SerialName("by_pattern") val byPattern: Map<String, Int> = emptyMap(),
    @SerialName("last_7_days") val last7Days: List<RelaxDayDto> = emptyList()
)

@Serializable
data class ErrorEnvelope(val error: ErrorBody)

@Serializable
data class ErrorBody(
    val code: String = "UNKNOWN",
    val message: String = "请求失败",
    val details: Map<String, JsonElement> = emptyMap()
)

class ApiException(
    val code: String,
    override val message: String,
    val httpStatus: Int
) : Exception(message)

interface OrbitApi {
    @POST("api/v1/account/anonymous")
    suspend fun createAnonymous(@Body body: AnonymousAccountRequest): AnonymousAccountResponse

    @GET("api/v1/account")
    suspend fun accountProfile(): AccountProfileDto

    @POST("api/v1/auth/phone/code")
    suspend fun requestLoginCode(@Body body: PhoneRequest): SmsChallengeDto

    @POST("api/v1/account/phone/code")
    suspend fun requestBindCode(@Body body: PhoneRequest): SmsChallengeDto

    @POST("api/v1/auth/phone/login")
    suspend fun phoneLogin(@Body body: PhoneLoginRequest): AnonymousAccountResponse

    @POST("api/v1/account/phone/bind")
    suspend fun bindPhone(@Body body: PhoneBindRequest): AccountProfileDto

    @POST("api/v1/account/real-name")
    suspend fun verifyRealName(@Body body: RealNameRequest): RealNameDto

    @GET("api/v1/subscriptions/current")
    suspend fun subscription(): SubscriptionDto

    @POST("api/v1/subscriptions/google-play/verify")
    suspend fun verifySubscription(@Body body: GooglePlayVerifyRequest): SubscriptionDto

    @GET("api/v1/experiments/assignments")
    suspend fun experiments(): ExperimentsResponse

    @GET("api/v1/payments/products")
    suspend fun paymentProducts(): PaymentCatalogDto

    @POST("api/v1/payments/orders")
    suspend fun createPaymentOrder(@Body body: CreatePaymentOrderRequest): PaymentOrderActionDto

    @GET("api/v1/payments/orders")
    suspend fun paymentOrders(): PaymentOrdersDto

    @GET("api/v1/payments/orders/{id}")
    suspend fun paymentOrder(@Path("id") id: String): PaymentOrderStatusDto

    @POST("api/v1/payments/orders/{id}/test-confirm")
    suspend fun testConfirmOrder(@Path("id") id: String): PaymentOrderStatusDto

    @GET("api/v1/payments/cards")
    suspend fun bankCards(): BankCardsDto

    @POST("api/v1/payments/cards/bindings")
    suspend fun startCardBinding(@Body body: CardBindingRequest): CardBindingActionDto

    @POST("api/v1/payments/cards/bindings/{id}/test-confirm")
    suspend fun testConfirmCard(@Path("id") id: String): BankCardDto

    @DELETE("api/v1/payments/cards/{id}")
    suspend fun unbindCard(@Path("id") id: String)

    @GET("api/v1/rules/current")
    suspend fun currentRule(): RuleEnvelope

    @POST("api/v1/sessions")
    suspend fun createSession(@Body body: SessionCreateRequest): SessionDto

    @GET("api/v1/sessions/{id}")
    suspend fun session(@Path("id") id: String): SessionDto

    @GET("api/v1/sessions")
    suspend fun sessions(
        @Query("page") page: Int = 1,
        @Query("page_size") size: Int = 20
    ): SessionsPageDto

    @POST("api/v1/sessions/{id}/events:batch")
    suspend fun uploadEvents(@Path("id") id: String, @Body body: EventBatchRequest): EventBatchResponse

    @POST("api/v1/sessions/{id}/settle")
    suspend fun settle(@Path("id") id: String, @Body body: SettleRequest): SessionResultDto

    @POST("api/v1/sessions/{id}/protect")
    suspend fun protect(@Path("id") id: String, @Body body: ProtectRequest): SessionDto

    @GET("api/v1/photon/account")
    suspend fun account(): AccountDto

    @GET("api/v1/photon/ledger")
    suspend fun ledger(
        @Query("page") page: Int = 1,
        @Query("page_size") size: Int = 50
    ): LedgerPageDto

    @GET("api/v1/records/daily")
    suspend fun records(@Query("days") days: Int = 7): RecordsResponse

    @GET("api/v1/records/insights")
    suspend fun insights(
        @Query("days") days: Int = 30,
        @Query("timezone") timezone: String = "Asia/Shanghai"
    ): InsightsResponse

    @POST("api/v1/events/{id}/appeals")
    suspend fun submitAppeal(@Path("id") eventId: String, @Body body: AppealRequest): AppealDto

    @DELETE("api/v1/account")
    suspend fun deleteAccount()

    @GET("api/v1/relax/config")
    suspend fun relaxConfig(): RelaxConfigDto

    @POST("api/v1/relax/sessions")
    suspend fun uploadRelaxSession(@Body body: RelaxSessionRequest): RelaxSessionResponse

    @GET("api/v1/relax/stats")
    suspend fun relaxStats(): RelaxStatsDto
}

class TokenHolder {
    @Volatile
    var token: String? = null
}

object ApiClient {
    val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
        encodeDefaults = true
    }

    fun create(baseUrl: String, tokenHolder: TokenHolder): OrbitApi {
        // 充值 URL 查询串含平台订单号；BASIC 会写进 logcat，这里统一关闭网络日志。
        val logging = HttpLoggingInterceptor().apply {
            level = HttpLoggingInterceptor.Level.NONE
        }
        val client = OkHttpClient.Builder()
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .addInterceptor { chain ->
                val builder = chain.request().newBuilder()
                tokenHolder.token?.let { builder.header("Authorization", "Bearer $it") }
                chain.proceed(builder.build())
            }
            .addInterceptor(logging)
            .build()

        return Retrofit.Builder()
            .baseUrl(baseUrl)
            .client(client)
            .addConverterFactory(json.asConverterFactory("application/json".toMediaType()))
            .build()
            .create(OrbitApi::class.java)
    }
}
