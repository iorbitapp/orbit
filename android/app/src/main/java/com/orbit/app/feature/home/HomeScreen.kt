package com.orbit.app.feature.home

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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.orbit.app.core.util.formatDuration
import com.orbit.app.core.util.formatMinutes
import com.orbit.app.core.util.remainingMillis
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.PrimaryButton
import com.orbit.app.ui.components.StatTile
import com.orbit.app.ui.components.StatusPill
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitSubInk
import java.time.LocalDate
import kotlinx.coroutines.delay
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive

@Composable
fun HomeScreen(
    state: OrbitUiState,
    usageGranted: Boolean,
    onStart: () -> Unit,
    onContinue: () -> Unit,
    onGrantUsage: () -> Unit,
    onOpenRecords: () -> Unit,
    onOpenRelax: () -> Unit = {}
) {
    val today = LocalDate.now().toString()
    val todayRecord = state.records.lastOrNull { it.date == today }
    val account = state.account
    val active = state.active
    val recommendation = state.experiments["focus_onboarding"]?.params
        ?.get("copy")?.jsonPrimitive?.contentOrNull

    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp, vertical = 18.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text("知止", style = MaterialTheme.typography.headlineMedium)
                    Text(
                        "懂停止，才走得远",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }
                StatusPill(
                    text = if (state.online) "已连接" else "离线",
                    color = if (state.online) com.orbit.app.ui.theme.OrbitMint else OrbitAmber
                )
            }

            if (!usageGranted) {
                GlassCard(padding = androidx.compose.foundation.layout.PaddingValues(16.dp)) {
                    Text("需要“使用情况访问”权限", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "仅用于识别你设定的目标应用是否在前台，不读取应用内内容。未授权时任务只能计时，不产生扣除。",
                        style = MaterialTheme.typography.bodyMedium
                    )
                    Spacer(Modifier.height(10.dp))
                    GhostButton(text = "去开启", onClick = onGrantUsage)
                }
            }

            GlassCard {
                Text("可用光子", style = MaterialTheme.typography.bodyMedium)
                Spacer(Modifier.height(4.dp))
                Text(
                    "${account?.available ?: 0}",
                    style = MaterialTheme.typography.displaySmall,
                    fontWeight = FontWeight.Light
                )
                Spacer(Modifier.height(12.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                    StatTile(
                        "今日专注",
                        formatMinutes(todayRecord?.focusDurationSec ?: 0),
                        tint = MaterialTheme.colorScheme.onSurface
                    )
                    StatTile(
                        "今日扣除",
                        "${todayRecord?.deductedPhotons ?: 0}",
                        unit = "光子",
                        tint = MaterialTheme.colorScheme.onSurface
                    )
                }
                Spacer(Modifier.height(18.dp))
                if (active == null) {
                    PrimaryButton(text = "开启专注", onClick = onStart)
                } else {
                    ActiveSessionCard(
                        title = active.title ?: "专注中",
                        holdAmount = active.holdAmount,
                        plannedEndMs = active.plannedEndMs,
                        onContinue = onContinue
                    )
                }
            }

            androidx.compose.material3.OutlinedButton(
                onClick = onOpenRelax,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text("呼吸放松 · 4-7-8 / 箱式呼吸 · 自然白噪声")
            }
            Spacer(Modifier.height(12.dp))

            if (active == null) {
                GlassCard(padding = androidx.compose.foundation.layout.PaddingValues(16.dp)) {
                    Text("今日建议", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        recommendation ?: "从 25 分钟的轻度自控开始，把这段时间留给你的目标。",
                        style = MaterialTheme.typography.bodyMedium
                    )
                }
            }

            GhostButton(text = "查看记录", onClick = onOpenRecords)
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun ActiveSessionCard(
    title: String,
    holdAmount: Int,
    plannedEndMs: Long,
    onContinue: () -> Unit
) {
    val remaining by produceState(initialValue = remainingMillis(plannedEndMs)) {
        while (true) {
            value = remainingMillis(plannedEndMs)
            delay(500)
        }
    }
    Column {
        Row(verticalAlignment = Alignment.CenterVertically) {
            StatusPill("进行中")
            Spacer(Modifier.weight(1f))
            Text(formatDuration(remaining), style = MaterialTheme.typography.titleLarge)
        }
        Spacer(Modifier.height(6.dp))
        Text(
            "$title · 已封存 $holdAmount 光子",
            style = MaterialTheme.typography.bodyMedium
        )
        Spacer(Modifier.height(14.dp))
        PrimaryButton(text = "继续专注", onClick = onContinue)
    }
}
