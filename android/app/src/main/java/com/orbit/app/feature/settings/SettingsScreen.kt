package com.orbit.app.feature.settings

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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk

@Composable
fun SettingsScreen(
    state: OrbitUiState,
    usageGranted: Boolean,
    onGrantUsage: () -> Unit,
    punishmentEnabled: Boolean,
    onTogglePunishment: (Boolean) -> Unit,
    onRefresh: () -> Unit,
    onOpenAccount: () -> Unit,
    onOpenSubscription: () -> Unit,
    onDeleteAccount: () -> Unit
) {
    var confirmDelete by remember { mutableStateOf(false) }

    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 24.dp)
        ) {
            ScreenHeader("我的", null)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                GlassCard {
                    Text("账户", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        when {
                            state.profile?.phoneBound == true ->
                                "${state.profile?.phoneMask} · ${state.account?.available ?: 0} 可用光子"
                            else -> "匿名云账户 · ${state.account?.available ?: 0} 可用光子"
                        },
                        style = MaterialTheme.typography.bodyLarge
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "手机号绑定用于跨设备恢复；实名认证单独授权，二者均不会读取通讯录。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                    if (state.profile?.isMinor == true) {
                        Text("未成年人保护已开启，惩罚性任务已停用。", color = OrbitAmber)
                    }
                    GhostButton(text = "管理手机号与实名认证", onClick = onOpenAccount)
                }

                GlassCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                if (state.subscription?.active == true) "Orbit Pro 生效中" else "Orbit 免费版",
                                style = MaterialTheme.typography.titleMedium
                            )
                            Text(
                                if (state.subscription?.active == true) "90 天深度统计已解锁"
                                else "可订阅 90 天深度统计与历史趋势",
                                style = MaterialTheme.typography.bodyMedium,
                                color = OrbitSubInk
                            )
                        }
                        TextButton(onClick = onOpenSubscription) { Text("查看") }
                    }
                }

                GlassCard {
                    Text("能力与授权", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("使用情况访问", style = MaterialTheme.typography.bodyLarge)
                            Text(
                                if (usageGranted) "已授权，可识别目标应用前台使用" else "未授权，仅能计时不扣除",
                                style = MaterialTheme.typography.bodyMedium,
                                color = if (usageGranted) OrbitMint else OrbitAmber
                            )
                        }
                        TextButton(onClick = onGrantUsage) {
                            Text(if (usageGranted) "管理" else "去开启")
                        }
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "不读取应用内内容、消息或视频标题。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                GlassCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("违规扣除", style = MaterialTheme.typography.bodyLarge)
                            Text(
                                "关闭后本次任务不做惩罚性扣除，仅记录",
                                style = MaterialTheme.typography.bodyMedium,
                                color = OrbitSubInk
                            )
                        }
                        Switch(
                            checked = punishmentEnabled,
                            onCheckedChange = onTogglePunishment
                        )
                    }
                }

                GlassCard {
                    Text("规则与隐私", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "当前规则版本：${state.rule?.ruleVersion ?: "-"}",
                        style = MaterialTheme.typography.bodyLarge
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "光子不可提现、转账或兑换现金；系统故障、授权撤回或证据不足时按保护规则全额返还。",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                GhostButton(text = "刷新数据", onClick = onRefresh)
                GhostButton(text = "注销账户", onClick = { confirmDelete = true })
                Spacer(Modifier.height(6.dp))
                Text(
                    "注销后本地与云端账户数据将无法恢复，账本流水按审计要求匿名保留。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = OrbitSubInk
                )
                Spacer(Modifier.height(12.dp))
            }
        }
    }

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("确认注销账户？") },
            text = { Text("注销后可用光子与账户信息将不可恢复。") },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    onDeleteAccount()
                }) { Text("确认注销") }
            },
            dismissButton = {
                TextButton(onClick = { confirmDelete = false }) { Text("取消") }
            }
        )
    }
}
