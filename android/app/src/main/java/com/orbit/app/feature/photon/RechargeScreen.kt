package com.orbit.app.feature.photon

import android.net.Uri
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.orbit.app.core.network.BankCardDto
import com.orbit.app.core.network.PaymentOrderActionDto
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.PrimaryButton
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.components.StatusPill
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk

@Composable
fun RechargeScreen(
    state: OrbitUiState,
    onBack: () -> Unit,
    onLoad: () -> Unit,
    onOpenAccount: () -> Unit,
    onCreateOrder: (String, String, String?, (PaymentOrderActionDto) -> Unit) -> Unit,
    onRefreshOrder: () -> Unit,
    onStartPolling: () -> Unit,
    onStopPolling: () -> Unit,
    onConfirmTestOrder: () -> Unit,
    onClearOrder: () -> Unit,
    onBindCard: ((com.orbit.app.core.network.CardBindingActionDto) -> Unit) -> Unit,
    onConfirmTestCard: () -> Unit,
    onUnbindCard: (String) -> Unit,
    onExternalError: (String) -> Unit
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    var selectedProduct by remember { mutableStateOf("") }
    var selectedMethod by remember { mutableStateOf("alipay") }
    var selectedCard by remember { mutableStateOf<String?>(null) }
    var paymentConsent by remember { mutableStateOf(false) }
    var unbindTarget by remember { mutableStateOf<BankCardDto?>(null) }
    val catalog = state.paymentCatalog
    val profile = state.profile
    val eligible = profile?.phoneBound == true && profile.realName.status == "verified" &&
        !profile.isMinor && (catalog?.testMode == true || !profile.realName.testMode)
    // 服务端未启用托管绑卡时隐藏入口；已有绑定卡仍可查看和解绑。
    val cardEnabled = catalog?.methods?.firstOrNull { it.method == "card" }?.enabled == true ||
        state.bankCards.isNotEmpty()

    LaunchedEffect(Unit) { onLoad() }
    LaunchedEffect(catalog, state.bankCards) {
        if (selectedProduct.isEmpty()) selectedProduct = catalog?.products?.firstOrNull()?.productId ?: ""
        if (selectedCard !in state.bankCards.map { it.bindingId }) {
            selectedCard = state.bankCards.firstOrNull()?.bindingId
        }
    }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                onRefreshOrder()
                onLoad()
                onStartPolling()
            } else if (event == Lifecycle.Event.ON_PAUSE) {
                onStopPolling()
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            onStopPolling()
        }
    }

    fun openExternal(url: String?) {
        if (url == null) return
        runCatching { CustomTabsIntent.Builder().build().launchUrl(context, Uri.parse(url)) }
            .onFailure { onExternalError("无法打开安全付款页面，请检查支付宝/微信或浏览器是否可用") }
    }

    OrbitBackground {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            ScreenHeader("光子充值", onBack)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                GlassCard {
                    Text("选择充值商品", style = MaterialTheme.typography.titleMedium)
                    Text(
                        "金额与光子数量由服务端定价。充值光子不可提现、转账或兑换现金，并可能按你已确认的任务规则被扣除。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                    catalog?.products?.forEach { product ->
                        FilterChip(
                            selected = selectedProduct == product.productId,
                            onClick = { selectedProduct = product.productId },
                            label = {
                                Text(
                                    "${product.name} · ¥${"%.2f".format(product.amountCents / 100.0)}",
                                    modifier = Modifier.fillMaxWidth()
                                )
                            },
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    if (catalog == null) Text("正在读取商品与支付方式…", color = OrbitSubInk)
                    if (catalog?.testMode == true) {
                        Text("当前为测试支付，不会发生真实扣款。", color = OrbitAmber)
                    }
                }

                GlassCard {
                    Text("支付方式", style = MaterialTheme.typography.titleMedium)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf("alipay" to "支付宝", "wechat" to "微信", "card" to "银行卡").forEach {
                            val (method, label) = it
                            val methodEnabled = catalog?.methods?.firstOrNull { item ->
                                item.method == method
                            }?.enabled == true
                            FilterChip(
                                selected = selectedMethod == method,
                                enabled = methodEnabled && (method != "card" || cardEnabled),
                                onClick = { selectedMethod = method },
                                label = { Text(label) }
                            )
                        }
                    }
                    if (selectedMethod == "card") {
                        if (state.bankCards.isEmpty()) {
                            Text("请先在下方完成托管绑卡。", color = OrbitSubInk)
                        } else {
                            state.bankCards.forEach { card ->
                                FilterChip(
                                    selected = selectedCard == card.bindingId,
                                    onClick = { selectedCard = card.bindingId },
                                    label = {
                                        Text("${card.bankName ?: "银行卡"} · **** ${card.last4 ?: "----"}")
                                    },
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                    }
                    if (!eligible) {
                        Text(
                            "充值前需绑定手机号并完成成年实名认证。",
                            color = OrbitAmber,
                            style = MaterialTheme.typography.bodyMedium
                        )
                        GhostButton("去完成账户认证", onOpenAccount)
                    }
                }

                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = paymentConsent, onCheckedChange = { paymentConsent = it })
                    Text(
                        "我已阅读并同意充值规则（payment-consent-v1），理解光子不可提现且会按任务规则预扣或扣除",
                        style = MaterialTheme.typography.bodyMedium,
                        modifier = Modifier.weight(1f)
                    )
                }

                state.currentPayment?.let { action ->
                    PaymentStatusCard(
                        action = action,
                        busy = state.busy,
                        onRefresh = onRefreshOrder,
                        onConfirmTest = onConfirmTestOrder,
                        onClear = onClearOrder,
                        onOpen = { openExternal(action.paymentUrl) }
                    )
                }

                val product = catalog?.products?.firstOrNull { it.productId == selectedProduct }
                PrimaryButton(
                    text = product?.let { "确认支付 ¥${"%.2f".format(it.amountCents / 100.0)}" }
                        ?: "选择充值商品",
                    enabled = eligible && paymentConsent && product != null && !state.busy &&
                        (selectedMethod != "card" || selectedCard != null),
                    onClick = {
                        if (product != null) {
                            onCreateOrder(selectedProduct, selectedMethod, selectedCard) { action ->
                                openExternal(action.paymentUrl)
                            }
                        }
                    }
                )

                if (!cardEnabled) {
                    GlassCard {
                        Text("银行卡托管", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "支持支付宝 / 微信付款，可直接在钱包中选择已绑定的银行卡。平台当前未启用托管绑卡，无需重复采集卡号。",
                            style = MaterialTheme.typography.bodyMedium,
                            color = OrbitSubInk
                        )
                    }
                } else {
                    GlassCard {
                        Text("银行卡托管", style = MaterialTheme.typography.titleMedium)
                        Text(
                            "卡号、CVV、支付密码只在持牌支付机构页面采集。知止只保存机构绑定编号、银行与卡号后四位。",
                            style = MaterialTheme.typography.bodyMedium,
                            color = OrbitSubInk
                        )
                        state.bankCards.forEach { card ->
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                Text(
                                    "${card.bankName ?: "银行卡"} **** ${card.last4 ?: "----"}",
                                    modifier = Modifier.weight(1f)
                                )
                                TextButton(onClick = { unbindTarget = card }) { Text("解绑") }
                            }
                        }
                        state.pendingCard?.let { pending ->
                            Text("绑卡请求已创建，请在机构页面完成验证后返回。", color = OrbitAmber)
                            if (pending.testMode) {
                                GhostButton("测试确认绑卡（不绑定真实银行卡）", onConfirmTestCard)
                            } else if (pending.actionUrl != null) {
                                GhostButton(
                                    text = "重新打开托管绑卡页",
                                    onClick = { openExternal(pending.actionUrl) }
                                )
                            }
                        }
                        if (state.pendingCard == null) {
                            GhostButton(
                                text = "添加银行卡",
                                enabled = eligible && paymentConsent && !state.busy,
                                onClick = { onBindCard { action -> openExternal(action.actionUrl) } }
                            )
                        }
                    }
                }

                GlassCard {
                    Text("最近充值订单", style = MaterialTheme.typography.titleMedium)
                    if (state.paymentOrders.isEmpty()) Text("暂无充值订单。", color = OrbitSubInk)
                    state.paymentOrders.take(10).forEach { order ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
                            Column(Modifier.weight(1f)) {
                                Text("${order.photonAmount} 光子 · ¥${"%.2f".format(order.amountCents / 100.0)}")
                                Text(order.orderNo, style = MaterialTheme.typography.bodySmall, color = OrbitSubInk)
                            }
                            StatusPill(
                                paymentStatus(order.status),
                                if (order.status == "paid") OrbitMint else OrbitSubInk
                            )
                        }
                    }
                }
            }
        }
    }

    unbindTarget?.let { card ->
        AlertDialog(
            onDismissRequest = { unbindTarget = null },
            title = { Text("确认解绑银行卡") },
            text = { Text("将解除 ${card.bankName ?: "银行卡"} **** ${card.last4} 的托管绑定，不影响已完成订单。") },
            confirmButton = {
                TextButton(onClick = {
                    onUnbindCard(card.bindingId)
                    unbindTarget = null
                }) { Text("确认解绑") }
            },
            dismissButton = { TextButton(onClick = { unbindTarget = null }) { Text("取消") } }
        )
    }
}

@Composable
private fun PaymentStatusCard(
    action: PaymentOrderActionDto,
    busy: Boolean,
    onRefresh: () -> Unit,
    onConfirmTest: () -> Unit,
    onClear: () -> Unit,
    onOpen: () -> Unit
) {
    GlassCard {
        StatusPill(
            paymentStatus(action.order.status),
            if (action.order.status == "paid") OrbitMint else OrbitAmber
        )
        Spacer(Modifier.height(8.dp))
        Text("订单 ${action.order.orderNo}", style = MaterialTheme.typography.bodyMedium)
        if (action.order.status == "paid") {
            Text("${action.order.photonAmount} 光子已由服务端确认入账。", color = OrbitMint)
            GhostButton("继续充值", onClear)
        } else {
            Text("前端返回不代表付款成功，请以服务端验签与主动查询结果为准。", color = OrbitSubInk)
            if (action.testMode) {
                PrimaryButton(
                    text = "测试确认支付（不发生真实扣款）",
                    enabled = !busy,
                    onClick = onConfirmTest
                )
            } else {
                if (action.paymentUrl != null) GhostButton("打开付款页面", onOpen)
                PrimaryButton(text = "查询支付结果", enabled = !busy, onClick = onRefresh)
            }
        }
    }
}

private fun paymentStatus(status: String): String = when (status) {
    "created" -> "待创建支付"
    "paying" -> "待支付"
    "paid" -> "已支付"
    "expired" -> "已过期"
    "failed" -> "支付失败"
    "refunded" -> "已退款"
    else -> status
}
