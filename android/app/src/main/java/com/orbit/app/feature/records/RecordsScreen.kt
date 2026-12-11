package com.orbit.app.feature.records

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.util.formatDate
import com.orbit.app.core.util.formatMinutes
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.components.StatTile
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk
import kotlin.math.roundToInt

@Composable
fun RecordsScreen(
    state: OrbitUiState,
    onRefresh: () -> Unit,
    onRangeChange: (Int) -> Unit
) {
    OrbitBackground {
        Column(Modifier.fillMaxSize()) {
            ScreenHeader("记录与洞察", null)
            BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal = 20.dp)) {
                if (maxWidth < 840.dp) {
                    Column(
                        Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
                        verticalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        InsightsPanel(state, onRangeChange)
                        DailyPanel(state)
                        HistoryPanel(state.sessions)
                        GhostButton("刷新数据", onRefresh)
                        Spacer(Modifier.height(16.dp))
                    }
                } else {
                    // 平板/展开折叠屏：左侧历史列表，右侧统计详情，避免内容被拉成一整行。
                    Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Column(
                            Modifier.weight(1f).fillMaxSize().verticalScroll(rememberScrollState()),
                            verticalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            DailyPanel(state)
                            HistoryPanel(state.sessions)
                            GhostButton("刷新数据", onRefresh)
                        }
                        Column(
                            Modifier.weight(1.1f).fillMaxSize().verticalScroll(rememberScrollState()),
                            verticalArrangement = Arrangement.spacedBy(14.dp)
                        ) { InsightsPanel(state, onRangeChange) }
                    }
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.InsightsPanel(state: OrbitUiState, onRangeChange: (Int) -> Unit) {
    GlassCard {
        Text("深度统计", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(7, 30, 90).forEach { days ->
                FilterChip(
                    selected = state.insightDays == days,
                    onClick = { onRangeChange(days) },
                    label = { Text(if (days == 90) "90 天 Pro" else "$days 天") }
                )
            }
        }
        val insights = state.insights
        if (insights == null) {
            Text("暂无统计数据，完成任务后自动生成。", color = OrbitSubInk)
        } else {
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(22.dp)) {
                StatTile("专注", formatMinutes(insights.summary.focusDurationSec))
                StatTile("完成率", "${(insights.summary.completionRate * 100).roundToInt()}%")
                StatTile("连续", "${insights.streakDays}", "天")
            }
            Spacer(Modifier.height(10.dp))
            Text(
                "净扣除 ${insights.summary.netDeductedPhotons} 光子 · 保护 ${insights.summary.protectedSessions} 次",
                color = OrbitSubInk
            )
            insights.trend.focusChangePct?.let {
                Text("较上一周期专注时长 ${if (it >= 0) "+" else ""}$it%", color = OrbitMint)
            } ?: Text("上一周期暂无可比数据。", color = OrbitSubInk)
            if (insights.bestFocusHours.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                Text(
                    "高效时段：" + insights.bestFocusHours.joinToString("、") {
                        "${it.hour}:00（${formatMinutes(it.focusDurationSec)}）"
                    }
                )
            }
            insights.byCategory.forEach { category ->
                Row(Modifier.fillMaxWidth().padding(top = 8.dp)) {
                    Text(
                        if (category.category == "short_video") "短视频" else category.category,
                        modifier = Modifier.weight(1f)
                    )
                    Text("${category.eventCount} 次 · ${formatMinutes(category.durationSec)}")
                }
            }
            Spacer(Modifier.height(6.dp))
            Text("统计口径 ${insights.metricVersion}，申诉返还会计入净扣除。", color = OrbitSubInk)
        }
    }
}

@Composable
private fun ColumnScope.DailyPanel(state: OrbitUiState) {
    GlassCard {
        Text("近 7 天", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        if (state.records.isEmpty()) Text("暂无云端统计。", style = MaterialTheme.typography.bodyMedium)
        state.records.reversed().forEach { day ->
            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 7.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(day.date, modifier = Modifier.weight(1f))
                Column(horizontalAlignment = Alignment.End) {
                    Text(formatMinutes(day.focusDurationSec))
                    Text(
                        "${day.sessions} 次 · 扣除 ${day.deductedPhotons}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }
            }
        }
    }
}

@Composable
private fun ColumnScope.HistoryPanel(sessions: List<SessionEntity>) {
    GlassCard {
        Text("历史任务", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        if (sessions.isEmpty()) Text("还没有任务记录。")
        sessions.take(50).forEach { session ->
            Row(
                modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text(session.title ?: "专注")
                    Text(
                        "${formatDate(session.startAtMs)} · 封存 ${session.holdAmount}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }
                Text(
                    statusText(session.status),
                    color = when (session.status) {
                        "SETTLED" -> OrbitMint
                        "PROTECTED", "SETTLEMENT_RETRY" -> OrbitAmber
                        else -> OrbitSubInk
                    }
                )
            }
        }
    }
}

private fun statusText(status: String): String = when (status) {
    "ACTIVE", "EXIT_CONFIRM" -> "进行中"
    "SETTLED" -> "已完成"
    "PROTECTED" -> "保护结算"
    "SETTLEMENT_RETRY" -> "待同步"
    else -> status
}
