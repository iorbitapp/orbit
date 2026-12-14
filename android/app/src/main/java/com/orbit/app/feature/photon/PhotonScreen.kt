package com.orbit.app.feature.photon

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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.orbit.app.core.util.formatDate
import com.orbit.app.core.util.isoToMillis
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitInk
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk

@Composable
fun PhotonScreen(state: OrbitUiState, onRefresh: () -> Unit, onRecharge: () -> Unit) {
    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 24.dp)
        ) {
            ScreenHeader("光子", null)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                GlassCard {
                    Text("可用", style = MaterialTheme.typography.bodyMedium)
                    Text(
                        "${state.account?.available ?: 0}",
                        style = MaterialTheme.typography.displaySmall
                    )
                    Spacer(Modifier.height(8.dp))
                    state.account?.let { acc ->
                        Text(
                            if (acc.plan == "pro")
                                "会员 · 每月赠送 ${acc.monthlyPhotons} 光子（${acc.monthlyPeriod ?: ""}），仍可充值"
                            else "免费用户 · 注册赠送 500 光子，可充值升级会员",
                            style = MaterialTheme.typography.bodyMedium,
                            color = OrbitSubInk
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(26.dp)) {
                        Column {
                            Text("封存中", style = MaterialTheme.typography.bodyMedium)
                            Text("${state.account?.held ?: 0}", style = MaterialTheme.typography.titleLarge)
                        }
                        Column {
                            Text("累计获得", style = MaterialTheme.typography.bodyMedium)
                            Text("${state.account?.totalEarned ?: 0}", style = MaterialTheme.typography.titleLarge)
                        }
                        Column {
                            Text("累计扣除", style = MaterialTheme.typography.bodyMedium)
                            Text(
                                "${state.account?.totalDeducted ?: 0}",
                                style = MaterialTheme.typography.titleLarge,
                                color = OrbitAmber
                            )
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    GhostButton(text = "充值光子", onClick = onRecharge)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "光子为虚拟计量单位，不可提现、转账或兑换现金。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                GlassCard {
                    Text("流水", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    if (state.ledger.isEmpty()) {
                        Text("暂无流水。", style = MaterialTheme.typography.bodyMedium)
                    }
                    state.ledger.forEach { item ->
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 7.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(typeText(item.type), style = MaterialTheme.typography.bodyLarge)
                                Text(
                                    formatDate(isoToMillis(item.createdAt)),
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = OrbitSubInk
                                )
                            }
                            Text(
                                signedAmount(item.type, item.amount),
                                style = MaterialTheme.typography.titleMedium,
                                color = amountColor(item.type)
                            )
                        }
                    }
                }

                GhostButton(text = "刷新", onClick = onRefresh)
                Spacer(Modifier.height(12.dp))
            }
        }
    }
}

private fun typeText(type: String): String = when (type) {
    "TASK_HOLD" -> "任务封存"
    "TASK_RELEASE" -> "任务返还"
    "VIOLATION_DEDUCT" -> "违规扣除"
    "TASK_EXIT_DEDUCT" -> "主动退出扣除"
    "CORRECTION_CREDIT" -> "申诉返还"
    "REWARD_CREDIT" -> "光子获得"
    "RECHARGE_CREDIT" -> "充值到账"
    "MEMBER_MONTHLY_GRANT" -> "会员月度赠送"
    else -> type
}

// 服务端已按流水类型返回带符号金额：充值/奖励/返还为 +，封存/扣除为 -。
private fun signedAmount(type: String, amount: Int): String =
    if (amount < 0) "−${-amount}" else "+$amount"

private fun amountColor(type: String): androidx.compose.ui.graphics.Color = when (type) {
    "TASK_RELEASE", "CORRECTION_CREDIT", "REWARD_CREDIT", "RECHARGE_CREDIT" -> OrbitMint
    "VIOLATION_DEDUCT", "TASK_EXIT_DEDUCT" -> OrbitAmber
    else -> OrbitInk
}
