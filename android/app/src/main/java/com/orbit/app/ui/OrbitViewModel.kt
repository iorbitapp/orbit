package com.orbit.app.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.orbit.app.OrbitApplication
import com.orbit.app.core.data.toUserMessage
import com.orbit.app.core.db.AppRuleEntity
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.network.AccountDto
import com.orbit.app.core.network.AccountProfileDto
import com.orbit.app.core.network.BankCardDto
import com.orbit.app.core.network.CardBindingActionDto
import com.orbit.app.core.network.DailyRecordDto
import com.orbit.app.core.network.ExperimentAssignmentDto
import com.orbit.app.core.network.InsightsResponse
import com.orbit.app.core.network.LedgerItemDto
import com.orbit.app.core.network.PaymentCatalogDto
import com.orbit.app.core.network.PaymentOrderActionDto
import com.orbit.app.core.network.PaymentOrderDto
import com.orbit.app.core.network.RuleEnvelope
import com.orbit.app.core.network.SmsChallengeDto
import com.orbit.app.core.network.SubscriptionDto
import com.orbit.app.core.platform.FocusMonitorService
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

data class OrbitUiState(
    val ready: Boolean = false,
    val needsConsent: Boolean = false,
    val online: Boolean = true,
    val account: AccountDto? = null,
    val profile: AccountProfileDto? = null,
    val subscription: SubscriptionDto? = null,
    val smsChallenge: SmsChallengeDto? = null,
    val insights: InsightsResponse? = null,
    val insightDays: Int = 30,
    val experiments: Map<String, ExperimentAssignmentDto> = emptyMap(),
    val paymentCatalog: PaymentCatalogDto? = null,
    val paymentOrders: List<PaymentOrderDto> = emptyList(),
    val bankCards: List<BankCardDto> = emptyList(),
    val currentPayment: PaymentOrderActionDto? = null,
    val pendingCard: CardBindingActionDto? = null,
    val rule: RuleEnvelope? = null,
    val active: SessionEntity? = null,
    val sessions: List<SessionEntity> = emptyList(),
    val appRules: List<AppRuleEntity> = emptyList(),
    val records: List<DailyRecordDto> = emptyList(),
    val ledger: List<LedgerItemDto> = emptyList(),
    val busy: Boolean = false,
    val error: String? = null,
    val notice: String? = null
)

class OrbitViewModel(application: Application) : AndroidViewModel(application) {

    private val container = (application as OrbitApplication).container
    private val repository = container.repository

    private val _state = MutableStateFlow(OrbitUiState())
    val state = _state.asStateFlow()

    private var monitoredSessionId: String? = null
    private var paymentPollJob: Job? = null

    init {
        viewModelScope.launch {
            repository.sessions().collect { list ->
                _state.update { it.copy(sessions = list) }
            }
        }
        viewModelScope.launch {
            repository.activeSession().collect { active ->
                _state.update { it.copy(active = active) }
                if (active == null) {
                    monitoredSessionId = null
                } else {
                    restoreMonitoring(active)
                }
            }
        }
        viewModelScope.launch {
            repository.appRules().collect { rules ->
                _state.update { it.copy(appRules = rules) }
            }
        }
        if (repository.hasAccount()) {
            refresh()
        } else {
            _state.update { it.copy(ready = true, needsConsent = true) }
        }
    }

    fun refresh() {
        viewModelScope.launch {
            _state.update { it.copy(busy = true) }
            try {
                val account = repository.createAccountIfNeeded()
                val rule = repository.rule()
                val records = runCatching { repository.records() }.getOrNull()?.items.orEmpty()
                val ledger = runCatching { repository.ledger() }.getOrNull()?.items.orEmpty()
                val profile = runCatching { repository.accountProfile() }.getOrNull()
                val subscription = runCatching { repository.subscription() }.getOrNull()
                val insights = runCatching { repository.insights(_state.value.insightDays) }.getOrNull()
                val experiments = runCatching { repository.experiments() }.getOrNull()
                    ?.items.orEmpty().associateBy { it.experimentKey }
                _state.update {
                    it.copy(
                        ready = true,
                        needsConsent = false,
                        online = true,
                        account = account,
                        profile = profile,
                        subscription = subscription,
                        insights = insights,
                        experiments = experiments,
                        rule = rule,
                        records = records,
                        ledger = ledger,
                        busy = false,
                        error = null
                    )
                }
                consumePaymentReturn()
            } catch (t: Throwable) {
                _state.update {
                    it.copy(ready = true, online = false, busy = false, error = t.toUserMessage())
                }
            }
        }
    }

    fun createAnonymousAccount() {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val account = repository.createAccountIfNeeded(
                    consentAccepted = true,
                    adultConfirmed = true
                )
                _state.update {
                    it.copy(account = account, needsConsent = false, busy = false)
                }
                refresh()
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun requestPhoneCode(phone: String, login: Boolean) {
        if (phone.isBlank() || _state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null, smsChallenge = null) }
            try {
                val challenge = repository.requestPhoneCode(phone.trim(), login)
                _state.update { it.copy(smsChallenge = challenge, busy = false) }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun bindPhone(code: String) {
        val challenge = _state.value.smsChallenge ?: return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val profile = repository.bindPhone(challenge.requestId, code)
                _state.update {
                    it.copy(
                        profile = profile,
                        smsChallenge = null,
                        busy = false,
                        notice = "手机号已绑定，原有光子与任务记录已保留"
                    )
                }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun loginPhone(code: String, consentAccepted: Boolean, adultConfirmed: Boolean, onDone: () -> Unit) {
        val challenge = _state.value.smsChallenge ?: return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val account = repository.phoneLogin(
                    challenge.requestId,
                    code,
                    consentAccepted,
                    adultConfirmed
                )
                _state.update {
                    it.copy(
                        account = account,
                        needsConsent = false,
                        paymentCatalog = null,
                        paymentOrders = emptyList(),
                        bankCards = emptyList(),
                        currentPayment = null,
                        pendingCard = null,
                        smsChallenge = null,
                        busy = false,
                        notice = "手机号登录成功"
                    )
                }
                onDone()
                refresh()
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun verifyRealName(name: String, idNumber: String, consentAccepted: Boolean) {
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val result = repository.verifyRealName(name, idNumber, consentAccepted)
                _state.update {
                    val currentProfile = it.profile
                    it.copy(
                        profile = currentProfile?.copy(
                            realName = result,
                            isMinor = result.isMinor ?: currentProfile.isMinor,
                            canStartFocus = !(result.isMinor ?: currentProfile.isMinor)
                        ),
                        busy = false,
                        notice = if (result.testMode) {
                            "测试认证结果已保存；这不是生产实名核验"
                        } else {
                            if (result.status == "verified") "实名认证已完成" else "认证结果已更新"
                        }
                    )
                }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun verifySubscription(productId: String, purchaseToken: String, onVerified: (Boolean) -> Unit) {
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val subscription = repository.verifySubscription(productId, purchaseToken)
                _state.update {
                    it.copy(subscription = subscription, busy = false, notice = "订阅状态已由服务端确认")
                }
                onVerified(true)
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
                onVerified(false)
            }
        }
    }

    fun clearSmsChallenge() = _state.update { it.copy(smsChallenge = null) }

    /** 冷启动恢复：剩余时间按持久化时间戳重算，超时则自动结算，不重复预扣。 */
    private fun restoreMonitoring(active: SessionEntity) {
        if (monitoredSessionId == active.sessionId) return
        monitoredSessionId = active.sessionId
        if (System.currentTimeMillis() >= active.plannedEndMs) {
            finishSession(exitRequested = false)
        } else {
            FocusMonitorService.start(getApplication(), active)
        }
    }

    fun startSession(
        mode: String,
        durationSec: Int,
        holdAmount: Int,
        targetApps: List<String>,
        whitelistApps: List<String>,
        title: String?
    ) {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val ruleVersion = _state.value.rule?.ruleVersion ?: "rv-default"
                val session = repository.startSession(
                    mode = mode,
                    durationSec = durationSec,
                    holdAmount = holdAmount,
                    targetApps = targetApps,
                    whitelistApps = whitelistApps,
                    ruleVersion = ruleVersion,
                    title = title
                )
                _state.update { it.copy(busy = false, active = session) }
                FocusMonitorService.start(getApplication(), session)
                refreshBalances()
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun finishSession(exitRequested: Boolean, onSettled: ((String) -> Unit)? = null) {
        val active = _state.value.active ?: return
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val protectedReason =
                    if (!repository.isPunishmentEnabled()) "PUNISHMENT_DISABLED" else null
                val result = repository.settle(
                    active.sessionId,
                    exitRequested = exitRequested,
                    protectedReason = protectedReason
                )
                FocusMonitorService.stop(getApplication())
                _state.update { it.copy(busy = false, active = null, notice = "任务已结算") }
                refreshBalances()
                onSettled?.invoke(result.status)
            } catch (t: Throwable) {
                repository.scheduleSettlementRetry(
                    active.sessionId,
                    exitRequested,
                    if (!repository.isPunishmentEnabled()) "PUNISHMENT_DISABLED" else null
                )
                _state.update {
                    it.copy(
                        busy = false,
                        online = false,
                        notice = "联网后将自动补报事件并结算，不会重复扣除；也可返回本页手动重试"
                    )
                }
            }
        }
    }

    fun refreshBalances() {
        viewModelScope.launch {
            runCatching { repository.account() }.onSuccess { account ->
                _state.update { it.copy(account = account) }
            }
            runCatching { repository.records() }.onSuccess { records ->
                _state.update { it.copy(records = records.items) }
            }
            runCatching { repository.ledger() }.onSuccess { ledger ->
                _state.update { it.copy(ledger = ledger.items) }
            }
            runCatching { repository.insights(_state.value.insightDays) }.onSuccess { insights ->
                _state.update { it.copy(insights = insights) }
            }
            runCatching { repository.subscription() }.onSuccess { subscription ->
                _state.update { it.copy(subscription = subscription) }
            }
        }
    }

    fun loadPayments() {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val catalog = repository.paymentCatalog()
                val orders = runCatching { repository.paymentOrders() }.getOrDefault(emptyList())
                val cards = runCatching { repository.bankCards() }.getOrDefault(emptyList())
                _state.update {
                    it.copy(
                        paymentCatalog = catalog,
                        paymentOrders = orders,
                        bankCards = cards,
                        busy = false
                    )
                }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun createPaymentOrder(
        productId: String,
        method: String,
        cardBindingId: String?,
        onAction: (PaymentOrderActionDto) -> Unit
    ) {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null, currentPayment = null) }
            try {
                val action = repository.createPaymentOrder(productId, method, cardBindingId)
                _state.update {
                    it.copy(
                        currentPayment = action,
                        paymentOrders = listOf(action.order) + it.paymentOrders.filter {
                            it.orderId != action.order.orderId
                        },
                        busy = false
                    )
                }
                onAction(action)
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun refreshPaymentOrder() {
        val action = _state.value.currentPayment ?: return
        if (action.order.status == "paid" || _state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val order = repository.refreshPaymentOrder(action.order.orderId)
                _state.update { it.copy(currentPayment = action.copy(order = order), busy = false) }
                if (order.status == "paid") syncPaidOrder(order)
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun confirmTestPayment() {
        val action = _state.value.currentPayment ?: return
        if (!action.testMode || _state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val order = repository.testConfirmPayment(action.order.orderId)
                _state.update { it.copy(currentPayment = action.copy(order = order), busy = false) }
                syncPaidOrder(order)
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    private suspend fun syncPaidOrder(order: PaymentOrderDto) {
        val account = repository.account()
        val ledger = runCatching { repository.ledger() }.getOrNull()?.items.orEmpty()
        val orders = runCatching { repository.paymentOrders() }.getOrDefault(emptyList())
        _state.update {
            it.copy(
                account = account,
                ledger = ledger,
                paymentOrders = orders,
                notice = "支付已确认，${order.photonAmount} 光子已入账"
            )
        }
    }

    fun clearCurrentPayment() = _state.update { it.copy(currentPayment = null) }

    /** App Link 回跳后按订单号找回订单，结果仍以服务端状态为准。 */
    private fun consumePaymentReturn() {
        viewModelScope.launch {
            val orderNo = repository.consumePaymentReturnOrder() ?: return@launch
            val orders = runCatching { repository.paymentOrders() }.getOrDefault(emptyList())
            val matched = orders.firstOrNull { it.orderNo == orderNo } ?: return@launch
            val order = runCatching { repository.refreshPaymentOrder(matched.orderId) }
                .getOrDefault(matched)
            _state.update { state ->
                state.copy(
                    currentPayment = PaymentOrderActionDto(order),
                    paymentOrders = listOf(order) + state.paymentOrders.filterNot {
                        it.orderId == order.orderId
                    }
                )
            }
            if (order.status == "paid") syncPaidOrder(order) else startPaymentPolling()
        }
    }

    /** 页面可见时每 2s 轮询一次，最长 5 分钟；终态立即停止。 */
    fun startPaymentPolling() {
        if (paymentPollJob?.isActive == true) return
        paymentPollJob = viewModelScope.launch {
            val startedAt = System.currentTimeMillis()
            while (isActive && System.currentTimeMillis() - startedAt < POLL_WINDOW_MS) {
                delay(POLL_INTERVAL_MS)
                val current = _state.value.currentPayment ?: break
                if (current.order.status in TERMINAL_PAYMENT_STATUSES) break
                val order = runCatching { repository.refreshPaymentOrder(current.order.orderId) }
                    .getOrNull() ?: continue
                _state.update { state ->
                    val active = state.currentPayment ?: return@update state
                    state.copy(currentPayment = active.copy(order = order))
                }
                if (order.status in TERMINAL_PAYMENT_STATUSES) {
                    if (order.status == "paid") syncPaidOrder(order)
                    break
                }
            }
        }
    }

    fun stopPaymentPolling() {
        paymentPollJob?.cancel()
        paymentPollJob = null
    }

    fun startCardBinding(onAction: (CardBindingActionDto) -> Unit) {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null, pendingCard = null) }
            try {
                val action = repository.startCardBinding()
                _state.update { it.copy(pendingCard = action, busy = false) }
                onAction(action)
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun confirmTestCard() {
        val action = _state.value.pendingCard ?: return
        if (!action.testMode || _state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                val card = repository.testConfirmCard(action.bindingId)
                _state.update {
                    it.copy(
                        bankCards = it.bankCards.filterNot { old -> old.bindingId == card.bindingId } + card,
                        pendingCard = null,
                        busy = false,
                        notice = "测试银行卡已绑定；未采集真实卡号"
                    )
                }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun unbindCard(bindingId: String) {
        if (_state.value.busy) return
        viewModelScope.launch {
            _state.update { it.copy(busy = true, error = null) }
            try {
                repository.unbindCard(bindingId)
                _state.update {
                    it.copy(
                        bankCards = it.bankCards.filterNot { card -> card.bindingId == bindingId },
                        busy = false,
                        notice = "银行卡已解绑"
                    )
                }
            } catch (t: Throwable) {
                _state.update { it.copy(busy = false, error = t.toUserMessage()) }
            }
        }
    }

    fun loadInsights(days: Int) {
        if (days > 30 && _state.value.subscription?.active != true) {
            _state.update { it.copy(notice = "90 天深度统计需要有效 Pro 订阅") }
            return
        }
        viewModelScope.launch {
            try {
                val insights = repository.insights(days)
                _state.update { it.copy(insights = insights, insightDays = days) }
            } catch (t: Throwable) {
                _state.update { it.copy(error = t.toUserMessage()) }
            }
        }
    }

    suspend fun relaxConfig() = repository.relaxConfig()

    suspend fun uploadRelaxSession(body: com.orbit.app.core.network.RelaxSessionRequest) =
        repository.uploadRelaxSession(body)

    suspend fun relaxStats() = repository.relaxStats()

    fun countEvents(sessionId: String, onCount: (Int) -> Unit) {
        viewModelScope.launch {
            onCount(repository.countEvents(sessionId))
        }
    }

    fun eventsOf(sessionId: String, onEvents: (List<com.orbit.app.core.db.EventEntity>) -> Unit) {
        viewModelScope.launch {
            onEvents(repository.events(sessionId))
        }
    }

    fun sessionById(id: String, onSession: (SessionEntity?) -> Unit) {
        viewModelScope.launch { onSession(repository.sessionById(id)) }
    }

    fun submitAppeal(eventId: String, reason: String, note: String?, onDone: (Boolean) -> Unit) {
        viewModelScope.launch {
            try {
                repository.submitAppeal(eventId, reason, note)
                _state.update { it.copy(notice = "申诉已提交，复核期间不会重复扣除") }
                onDone(true)
            } catch (t: Throwable) {
                _state.update { it.copy(error = t.toUserMessage()) }
                onDone(false)
            }
        }
    }

    fun setPunishmentEnabled(enabled: Boolean) {
        repository.setPunishmentEnabled(enabled)
        _state.update { it.copy(notice = if (enabled) "已开启违规扣除" else "已切换为无处罚模式") }
    }

    fun saveAppRule(packageName: String, label: String, whitelisted: Boolean) {
        viewModelScope.launch {
            repository.upsertAppRule(
                AppRuleEntity(
                    packageName = packageName,
                    label = label,
                    category = "short_video",
                    whitelisted = whitelisted
                )
            )
        }
    }

    fun removeAppRule(packageName: String) {
        viewModelScope.launch { repository.removeAppRule(packageName) }
    }

    fun punishmentEnabled(): Boolean = repository.isPunishmentEnabled()

    fun deleteAccount(onDone: () -> Unit) {
        viewModelScope.launch {
            try {
                repository.deleteAccount()
                _state.update {
                    it.copy(
                        account = null,
                        profile = null,
                        subscription = null,
                        insights = null,
                        experiments = emptyMap(),
                        paymentCatalog = null,
                        paymentOrders = emptyList(),
                        bankCards = emptyList(),
                        currentPayment = null,
                        pendingCard = null,
                        active = null,
                        sessions = emptyList(),
                        ledger = emptyList(),
                        records = emptyList(),
                        needsConsent = true,
                        notice = "账户已注销"
                    )
                }
                onDone()
            } catch (t: Throwable) {
                _state.update { it.copy(error = t.toUserMessage()) }
            }
        }
    }

    fun clearError() = _state.update { it.copy(error = null) }

    fun reportError(message: String) = _state.update { it.copy(error = message) }

    fun clearNotice() = _state.update { it.copy(notice = null) }

    fun currentUserId(): String? = repository.currentUserId()

    fun deviceId(): String = repository.deviceId()

    companion object {
        private const val POLL_INTERVAL_MS = 2_000L
        private const val POLL_WINDOW_MS = 5 * 60_000L
        private val TERMINAL_PAYMENT_STATUSES = setOf("paid", "expired", "failed", "refunded")
    }
}
