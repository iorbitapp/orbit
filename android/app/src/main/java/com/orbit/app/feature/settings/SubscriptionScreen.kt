package com.orbit.app.feature.settings

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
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
fun SubscriptionScreen(
    state: OrbitUiState,
    onBack: () -> Unit,
    onSubscribe: (String) -> Unit,
    onRestore: () -> Unit
) {
    val context = LocalContext.current
    val subscription = state.subscription
    val playAvailable = subscription?.provider == "google_play" && subscription.providerConfigured
    OrbitBackground {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
            ScreenHeader("Orbit Pro 订阅", onBack)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                GlassCard {
                    StatusPill(
                        if (subscription?.active == true) "Pro 生效中" else "当前为免费版",
                        if (subscription?.active == true) OrbitMint else OrbitSubInk
                    )
                    Spacer(Modifier.height(10.dp))
                    Text("Pro 提供 90 天深度统计与历史趋势对照。", style = MaterialTheme.typography.titleLarge)
                    Text(
                        "免费版仍可使用完整专注、光子结算、申诉和 30 天统计。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                    if (subscription?.active == true) {
                        Spacer(Modifier.height(8.dp))
                        Text("到期时间：${subscription.expiresAt?.take(10) ?: "以 Play 为准"}")
                        Text(if (subscription.autoRenewing) "已开启自动续订" else "不会自动续订或已取消续订")
                    }
                    if (subscription?.testMode == true) {
                        Text("测试订阅状态，不代表真实支付。", color = OrbitAmber)
                    }
                }
                GlassCard {
                    Text("购买前须知", style = MaterialTheme.typography.titleMedium)
                    Text(
                        "价格、试用、税费与退款条款以 Google Play 支付页为准。只有 Google Play 与 Orbit 服务端均确认后，权益才会生效。",
                        style = MaterialTheme.typography.bodyMedium
                    )
                    if (!playAvailable) {
                        Spacer(Modifier.height(8.dp))
                        Text(
                            "当前环境未配置生产 Google Play 校验，购买按钮已停用，不会创建假订单。",
                            color = OrbitAmber,
                            style = MaterialTheme.typography.bodyMedium
                        )
                    }
                }
                PrimaryButton(
                    text = if (state.busy) "正在校验…" else "通过 Google Play 订阅",
                    enabled = playAvailable && !state.busy,
                    onClick = { subscription?.let { onSubscribe(it.productId) } }
                )
                GhostButton(
                    text = "恢复已有购买",
                    enabled = playAvailable && !state.busy,
                    onClick = onRestore
                )
                if (subscription?.active == true) {
                    GhostButton(text = "在 Google Play 中管理订阅", onClick = {
                        runCatching {
                            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(subscription.managementUrl)))
                        }
                    })
                }
            }
        }
    }
}
