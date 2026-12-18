package com.orbit.app.core.data

import android.content.Context
import android.content.SharedPreferences
import android.provider.Settings
import com.orbit.app.core.db.AppRuleEntity
import com.orbit.app.core.db.EventEntity
import com.orbit.app.core.db.OrbitDatabase
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.network.AccountDto
import com.orbit.app.core.network.AccountProfileDto
import com.orbit.app.core.network.AnonymousAccountRequest
import com.orbit.app.core.network.ApiClient
import com.orbit.app.core.network.ApiException
import com.orbit.app.core.network.AppealDto
import com.orbit.app.core.network.AppealRequest
import com.orbit.app.core.network.BankCardDto
import com.orbit.app.core.network.BankCardsDto
import com.orbit.app.core.network.CardBindingActionDto
import com.orbit.app.core.network.CardBindingRequest
import com.orbit.app.core.network.CreatePaymentOrderRequest
import com.orbit.app.core.network.ErrorEnvelope
import com.orbit.app.core.network.EventBatchRequest
import com.orbit.app.core.network.EventBatchResponse
import com.orbit.app.core.network.EventUploadDto
import com.orbit.app.core.network.ExperimentsResponse
import com.orbit.app.core.network.GooglePlayVerifyRequest
import com.orbit.app.core.network.InsightsResponse
import com.orbit.app.core.network.LedgerPageDto
import com.orbit.app.core.network.OrbitApi
import com.orbit.app.core.network.PaymentCatalogDto
import com.orbit.app.core.network.PaymentOrderActionDto
import com.orbit.app.core.network.PaymentOrderDto
import com.orbit.app.core.network.PhoneBindRequest
import com.orbit.app.core.network.PhoneLoginRequest
import com.orbit.app.core.network.PhoneRequest
import com.orbit.app.core.network.ProtectRequest
import com.orbit.app.core.network.RealNameDto
import com.orbit.app.core.network.RealNameRequest
import com.orbit.app.core.network.RecordsResponse
import com.orbit.app.core.network.RelaxConfigDto
import com.orbit.app.core.network.RelaxSessionRequest
import com.orbit.app.core.network.RelaxSessionResponse
import com.orbit.app.core.network.RelaxStatsDto
import com.orbit.app.core.network.RuleEnvelope
import com.orbit.app.core.network.SessionCreateRequest
import com.orbit.app.core.network.SessionDto
import com.orbit.app.core.network.SessionResultDto
import com.orbit.app.core.network.SettleRequest
import com.orbit.app.core.network.SmsChallengeDto
import com.orbit.app.core.network.SubscriptionDto
import com.orbit.app.core.network.TokenHolder
import com.orbit.app.core.util.isoToMillis
import com.orbit.app.core.util.millisToIso
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext
import retrofit2.HttpException

class OrbitRepository(
    private val context: Context,
    private val db: OrbitDatabase,
    private val api: OrbitApi,
    private val prefs: SharedPreferences,
    private val tokenHolder: TokenHolder
) {

    companion object {
        private const val KEY_TOKEN = "access_token"
        private const val KEY_USER = "user_id"
        private const val KEY_PUNISH = "punishment_enabled"
        private const val KEY_SETTLE_PREFIX = "settle_key_"
    }

    fun deviceId(): String =
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
            ?: UUID.randomUUID().toString()

    fun isPunishmentEnabled(): Boolean = prefs.getBoolean(KEY_PUNISH, true)

    fun setPunishmentEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_PUNISH, enabled).apply()
    }

    fun hasAccount(): Boolean = prefs.getString(KEY_TOKEN, null) != null

    fun currentUserId(): String? = prefs.getString(KEY_USER, null)

    fun restoreToken() {
        tokenHolder.token = prefs.getString(KEY_TOKEN, null)
    }

    suspend fun createAccountIfNeeded(
        consentAccepted: Boolean = false,
        adultConfirmed: Boolean = false
    ): AccountDto = withContext(Dispatchers.IO) {
        val existing = prefs.getString(KEY_TOKEN, null)
        if (existing != null) {
            tokenHolder.token = existing
            return@withContext api.account()
        }
        val response = api.createAnonymous(
            AnonymousAccountRequest(
                deviceId = deviceId(),
                consentAccepted = consentAccepted,
                adultConfirmed = adultConfirmed
            )
        )
        prefs.edit()
            .putString(KEY_TOKEN, response.accessToken)
            .putString(KEY_USER, response.userId)
            .apply()
        tokenHolder.token = response.accessToken
        AccountDto(response.available, response.held)
    }

    suspend fun account(): AccountDto = withContext(Dispatchers.IO) { api.account() }

    suspend fun accountProfile(): AccountProfileDto =
        withContext(Dispatchers.IO) { api.accountProfile() }

    suspend fun requestPhoneCode(phone: String, login: Boolean): SmsChallengeDto =
        withContext(Dispatchers.IO) {
            if (login) api.requestLoginCode(PhoneRequest(phone))
            else api.requestBindCode(PhoneRequest(phone))
        }

    suspend fun bindPhone(requestId: String, code: String): AccountProfileDto =
        withContext(Dispatchers.IO) {
            api.bindPhone(PhoneBindRequest(requestId, code))
        }

    suspend fun phoneLogin(
        requestId: String,
        code: String,
        consentAccepted: Boolean,
        adultConfirmed: Boolean
    ): AccountDto = withContext(Dispatchers.IO) {
        val response = api.phoneLogin(
            PhoneLoginRequest(
                requestId = requestId,
                code = code,
                deviceId = deviceId(),
                consentAccepted = consentAccepted,
                adultConfirmed = adultConfirmed
            )
        )
        androidx.work.WorkManager.getInstance(context).cancelAllWorkByTag("settlement")
        db.clearAllTables()
        prefs.edit()
            .putString(KEY_TOKEN, response.accessToken)
            .putString(KEY_USER, response.userId)
            .apply()
        tokenHolder.token = response.accessToken
        AccountDto(response.available, response.held)
    }

    suspend fun verifyRealName(
        name: String,
        idNumber: String,
        consentAccepted: Boolean
    ): RealNameDto = withContext(Dispatchers.IO) {
        api.verifyRealName(RealNameRequest(name, idNumber, consentAccepted))
    }

    suspend fun subscription(): SubscriptionDto =
        withContext(Dispatchers.IO) { api.subscription() }

    suspend fun verifySubscription(productId: String, purchaseToken: String): SubscriptionDto =
        withContext(Dispatchers.IO) {
            api.verifySubscription(GooglePlayVerifyRequest(productId, purchaseToken))
        }

    suspend fun experiments(): ExperimentsResponse =
        withContext(Dispatchers.IO) { api.experiments() }

    suspend fun insights(days: Int = 30): InsightsResponse =
        withContext(Dispatchers.IO) { api.insights(days) }

    suspend fun relaxConfig(): RelaxConfigDto =
        withContext(Dispatchers.IO) { api.relaxConfig() }

    suspend fun uploadRelaxSession(body: RelaxSessionRequest): RelaxSessionResponse =
        withContext(Dispatchers.IO) { api.uploadRelaxSession(body) }

    suspend fun relaxStats(): RelaxStatsDto =
        withContext(Dispatchers.IO) { api.relaxStats() }

    suspend fun paymentCatalog(): PaymentCatalogDto =
        withContext(Dispatchers.IO) { api.paymentProducts() }

    suspend fun paymentOrders(): List<PaymentOrderDto> =
        withContext(Dispatchers.IO) { api.paymentOrders().items }

    suspend fun createPaymentOrder(
        productId: String,
        method: String,
        cardBindingId: String?
    ): PaymentOrderActionDto = withContext(Dispatchers.IO) {
        api.createPaymentOrder(
            CreatePaymentOrderRequest(
                productId = productId,
                method = method,
                idempotencyKey = "recharge-${UUID.randomUUID()}",
                consentAccepted = true,
                cardBindingId = cardBindingId
            )
        )
    }

    private val returnPrefs = context.getSharedPreferences(
        com.orbit.app.feature.payment.PaymentReturnActivity.PREFS,
        Context.MODE_PRIVATE
    )

    /** 读取并清空 App Link 回跳携带的订单号，避免下次冷启动重复处理。 */
    fun consumePaymentReturnOrder(): String? {
        val key = com.orbit.app.feature.payment.PaymentReturnActivity.KEY_RETURN_ORDER
        val orderNo = returnPrefs.getString(key, null)
        if (orderNo != null) returnPrefs.edit().remove(key).apply()
        return orderNo
    }

    fun savePaymentReturnOrder(orderNo: String) {
        returnPrefs.edit()
            .putString(com.orbit.app.feature.payment.PaymentReturnActivity.KEY_RETURN_ORDER, orderNo)
            .apply()
    }

    suspend fun refreshPaymentOrder(orderId: String): PaymentOrderDto =
        withContext(Dispatchers.IO) { api.paymentOrder(orderId).order }

    suspend fun testConfirmPayment(orderId: String): PaymentOrderDto =
        withContext(Dispatchers.IO) { api.testConfirmOrder(orderId).order }

    suspend fun bankCards(): List<BankCardDto> =
        withContext(Dispatchers.IO) { api.bankCards().items }

    suspend fun startCardBinding(): CardBindingActionDto =
        withContext(Dispatchers.IO) { api.startCardBinding(CardBindingRequest(consentAccepted = true)) }

    suspend fun testConfirmCard(bindingId: String): BankCardDto =
        withContext(Dispatchers.IO) { api.testConfirmCard(bindingId) }

    suspend fun unbindCard(bindingId: String) =
        withContext(Dispatchers.IO) { api.unbindCard(bindingId) }

    suspend fun rule(): RuleEnvelope = withContext(Dispatchers.IO) { api.currentRule() }

    suspend fun startSession(
        mode: String,
        durationSec: Int,
        holdAmount: Int,
        targetApps: List<String>,
        whitelistApps: List<String>,
        ruleVersion: String,
        title: String?
    ): SessionEntity = withContext(Dispatchers.IO) {
        val response = api.createSession(
            SessionCreateRequest(
                mode = mode,
                durationSec = durationSec,
                holdAmount = holdAmount,
                targetApps = targetApps,
                whitelistApps = whitelistApps,
                ruleVersion = ruleVersion,
                idempotencyKey = "sess-${UUID.randomUUID()}",
                title = title
            )
        )
        val entity = response.toEntity(targetApps, whitelistApps)
        db.sessionDao().upsert(entity)
        entity
    }

    private fun SessionDto.toEntity(
        targetApps: List<String>,
        whitelistApps: List<String>
    ): SessionEntity = SessionEntity(
        sessionId = sessionId,
        status = status,
        mode = mode,
        durationSec = durationSec,
        holdAmount = holdAmount,
        title = title,
        startAtMs = isoToMillis(startAt),
        plannedEndMs = isoToMillis(plannedEndAt),
        ruleVersion = ruleVersion,
        targetApps = targetApps.joinToString(","),
        whitelistApps = whitelistApps.joinToString(","),
        protectionReason = protectionReason
    )

    /** 事件先落本地 outbox，联网后按 eventId 幂等补报。 */
    suspend fun recordEvent(
        sessionId: String,
        category: String,
        appToken: String,
        appLabel: String,
        startMs: Long,
        endMs: Long
    ) = withContext(Dispatchers.IO) {
        val bucket = startMs / 60_000
        db.eventDao().insert(
            EventEntity(
                eventId = UUID.randomUUID().toString(),
                sessionId = sessionId,
                category = category,
                appToken = appToken,
                appLabel = appLabel,
                startAtMs = startMs,
                endAtMs = endMs,
                confidence = 0.9,
                dedupKey = "$sessionId:$appToken:$category:$bucket"
            )
        )
    }

    suspend fun countEvents(sessionId: String): Int =
        withContext(Dispatchers.IO) { db.eventDao().countFor(sessionId) }

    suspend fun events(sessionId: String): List<EventEntity> =
        withContext(Dispatchers.IO) { db.eventDao().eventsFor(sessionId) }

    suspend fun uploadPending(sessionId: String): EventBatchResponse? = withContext(Dispatchers.IO) {
        val pending = db.eventDao().pending(sessionId)
        if (pending.isEmpty()) return@withContext null
        val body = EventBatchRequest(
            batchId = UUID.randomUUID().toString(),
            events = pending.map {
                EventUploadDto(
                    eventId = it.eventId,
                    category = it.category,
                    appToken = it.appToken,
                    startAt = millisToIso(it.startAtMs),
                    endAt = millisToIso(it.endAtMs),
                    confidence = it.confidence
                )
            }
        )
        val response = api.uploadEvents(sessionId, body)
        db.eventDao().markUploaded(pending.map { it.eventId })
        response
    }

    suspend fun settle(
        sessionId: String,
        exitRequested: Boolean,
        protectedReason: String?
    ): SessionResultDto = withContext(Dispatchers.IO) {
        uploadPending(sessionId)

        val keyName = "$KEY_SETTLE_PREFIX$sessionId"
        val idempotencyKey = prefs.getString(keyName, null)
            ?: "settle-$sessionId-${UUID.randomUUID()}".also {
                prefs.edit().putString(keyName, it).apply()
            }

        val result = api.settle(
            sessionId,
            SettleRequest(
                idempotencyKey = idempotencyKey,
                exitRequested = exitRequested,
                protectedReason = protectedReason
            )
        )
        val resultJson = ApiClient.json.encodeToString(SessionResultDto.serializer(), result)
        db.sessionDao().updateStatus(sessionId, result.status, resultJson, result.protectionReason)
        result
    }

    fun scheduleSettlementRetry(
        sessionId: String,
        exitRequested: Boolean,
        protectedReason: String?
    ) {
        val request = androidx.work.OneTimeWorkRequestBuilder<com.orbit.app.core.platform.SettlementWorker>()
            .setConstraints(
                androidx.work.Constraints.Builder()
                    .setRequiredNetworkType(androidx.work.NetworkType.CONNECTED)
                    .build()
            )
            .setInputData(
                androidx.work.workDataOf(
                    com.orbit.app.core.platform.SettlementWorker.KEY_SESSION_ID to sessionId,
                    com.orbit.app.core.platform.SettlementWorker.KEY_EXIT_REQUESTED to exitRequested,
                    com.orbit.app.core.platform.SettlementWorker.KEY_PROTECTED_REASON to protectedReason
                )
            )
            .setBackoffCriteria(androidx.work.BackoffPolicy.EXPONENTIAL, 1, java.util.concurrent.TimeUnit.MINUTES)
            .addTag("settlement")
            .build()
        androidx.work.WorkManager.getInstance(context).enqueueUniqueWork(
            "settlement-$sessionId",
            androidx.work.ExistingWorkPolicy.REPLACE,
            request
        )
    }

    suspend fun protect(sessionId: String, reason: String) = withContext(Dispatchers.IO) {
        runCatching { api.protect(sessionId, ProtectRequest(reason)) }
    }

    suspend fun syncSession(sessionId: String): SessionDto = withContext(Dispatchers.IO) {
        api.session(sessionId)
    }

    suspend fun ledger(): LedgerPageDto = withContext(Dispatchers.IO) { api.ledger() }

    suspend fun records(days: Int = 7): RecordsResponse =
        withContext(Dispatchers.IO) { api.records(days) }

    suspend fun submitAppeal(eventId: String, reason: String, note: String?): AppealDto =
        withContext(Dispatchers.IO) {
            api.submitAppeal(
                eventId,
                AppealRequest(
                    reason = reason,
                    note = note,
                    appealKey = "ap-${UUID.randomUUID()}"
                )
            )
        }

    fun sessions(): Flow<List<SessionEntity>> = db.sessionDao().observeAll()

    fun activeSession(): Flow<SessionEntity?> = db.sessionDao().observeActive()

    suspend fun sessionById(id: String): SessionEntity? =
        withContext(Dispatchers.IO) { db.sessionDao().byId(id) }

    fun appRules(): Flow<List<AppRuleEntity>> = db.appRuleDao().observeAll()

    suspend fun allAppRules(): List<AppRuleEntity> =
        withContext(Dispatchers.IO) { db.appRuleDao().all() }

    suspend fun upsertAppRule(rule: AppRuleEntity) = withContext(Dispatchers.IO) {
        db.appRuleDao().upsertAll(listOf(rule))
    }

    suspend fun removeAppRule(packageName: String) = withContext(Dispatchers.IO) {
        db.appRuleDao().delete(packageName)
    }

    suspend fun deleteAccount() = withContext(Dispatchers.IO) {
        api.deleteAccount()
        androidx.work.WorkManager.getInstance(context).cancelAllWorkByTag("settlement")
        db.clearAllTables()
        prefs.edit().remove(KEY_TOKEN).remove(KEY_USER).apply()
        tokenHolder.token = null
    }
}

/** 把网络/业务异常翻译成用户能读懂的提示，内部日志与用户文案分离。 */
fun Throwable.toUserMessage(): String {
    if (this is ApiException) return message
    if (this is HttpException) {
        val body = runCatching { response()?.errorBody()?.string() }.getOrNull()
        val parsed = runCatching {
            body?.let { ApiClient.json.decodeFromString(ErrorEnvelope.serializer(), it) }
        }.getOrNull()
        return parsed?.error?.message ?: "服务暂时不可用（${code()}）"
    }
    return "网络连接不可用，请稍后重试"
}
