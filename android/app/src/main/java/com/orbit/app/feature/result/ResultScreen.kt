package com.orbit.app.feature.result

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
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.network.ApiClient
import com.orbit.app.core.network.DeductionDto
import com.orbit.app.core.network.SessionResultDto
import com.orbit.app.core.util.formatDuration
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.PrimaryButton
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.components.StatTile
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk

@Composable
fun ResultScreen(
    state: OrbitUiState,
    sessionId: String,
    loadSession: (String, (SessionEntity?) -> Unit) -> Unit,
    onSubmitAppeal: (String, String, String?, (Boolean) -> Unit) -> Unit,
    onHome: () -> Unit,
    onRecords: () -> Unit
) {
    var session by remember { mutableStateOf<SessionEntity?>(null) }
    var appealTarget by remember { mutableStateOf<DeductionDto?>(null) }
    var submittedEvents by remember { mutableStateOf<Set<String>>(emptySet()) }

    LaunchedEffect(sessionId) {
        loadSession(sessionId) { session = it }
    }

    val result = remember(session?.resultJson) {
        session?.resultJson?.let {
            runCatching {
                ApiClient.json.decodeFromString(SessionResultDto.serializer(), it)
            }.getOrNull()
        }
    }

    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 24.dp)
        ) {
            ScreenHeader("本次结果", null)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                val protected = result?.status == "PROTECTED"
                val deducted = result?.deducted ?: 0

                GlassCard {
                    Text(
                        when {
                            protected -> "监测暂不可用，本次任务已按保护规则结算。"
                            deducted == 0 -> "你守住了这段时间，光子已返还。"
                            else -> "本次出现目标应用使用。你可以查看记录，继续调整计划。"
                        },
                        style = MaterialTheme.typography.titleLarge
                    )
                    Spacer(Modifier.height(8.dp))
                    Text(
                        when {
                            protected -> "系统异常或证据不足时不会进行惩罚性扣除。"
                            deducted == 0 -> "保持这个节奏，下一次可以尝试更长的专注。"
                            else -> "失败只是行为数据，下一次可以试试更短时长或轻度模式。"
                        },
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                GlassCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                        StatTile("封存", "${result?.holdAmount ?: session?.holdAmount ?: 0}", tint = MaterialTheme.colorScheme.onSurface)
                        StatTile("扣除", "${deducted + (result?.exitDeducted ?: 0)}", "光子", OrbitAmber)
                        StatTile("返还", "${result?.released ?: 0}", "光子", OrbitMint)
                    }
                    Spacer(Modifier.height(14.dp))
                    Text(
                        "本次时长 ${formatDuration((session?.durationSec ?: 0) * 1000L)}",
                        style = MaterialTheme.typography.bodyMedium
                    )
                    if (protected && result?.protectionReason != null) {
                        Spacer(Modifier.height(4.dp))
                        Text(
                            "保护原因：${protectionText(result.protectionReason)}",
                            style = MaterialTheme.typography.bodyMedium,
                            color = OrbitSubInk
                        )
                    }
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "规则版本：${result?.ruleVersion ?: session?.ruleVersion ?: "-"}",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                val deductions = result?.deductions.orEmpty()
                if (deductions.isNotEmpty()) {
                    GlassCard {
                        Text("扣除明细", style = MaterialTheme.typography.titleMedium)
                        Spacer(Modifier.height(8.dp))
                        deductions.forEach { deduction ->
                            Row(
                                modifier = Modifier.padding(vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(
                                        categoryText(deduction.category),
                                        style = MaterialTheme.typography.bodyLarge
                                    )
                                    Text(
                                        "${deduction.appToken} · ${deduction.durationSec} 秒",
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = OrbitSubInk
                                    )
                                }
                                Text(
                                    "-${deduction.amount}",
                                    style = MaterialTheme.typography.titleMedium,
                                    color = OrbitAmber
                                )
                                if (deduction.eventId in submittedEvents) {
                                    Text(
                                        "已申诉",
                                        style = MaterialTheme.typography.bodyMedium,
                                        color = OrbitMint,
                                        modifier = Modifier.padding(start = 8.dp)
                                    )
                                } else {
                                    TextButton(onClick = { appealTarget = deduction }) {
                                        Text("申诉")
                                    }
                                }
                            }
                        }
                    }
                }

                PrimaryButton(text = "返回首页", onClick = onHome)
                GhostButton(text = "查看记录", onClick = onRecords)
                Spacer(Modifier.height(12.dp))
            }
        }
    }

    appealTarget?.let { deduction ->
        AppealDialog(
            onDismiss = { appealTarget = null },
            onSubmit = { reason, note ->
                onSubmitAppeal(deduction.eventId, reason, note) { ok ->
                    if (ok) {
                        submittedEvents = submittedEvents + deduction.eventId
                        appealTarget = null
                    }
                }
            }
        )
    }
}

@Composable
private fun AppealDialog(
    onDismiss: () -> Unit,
    onSubmit: (String, String?) -> Unit
) {
    val reasons = listOf("误触", "白名单内", "非本人操作")
    var reason by remember { mutableStateOf(reasons.first()) }
    var note by remember { mutableStateOf("") }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("提交申诉") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    reasons.forEach { item ->
                        FilterChip(
                            selected = reason == item,
                            onClick = { reason = item },
                            label = { Text(item) }
                        )
                    }
                }
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it },
                    label = { Text("补充说明（可选）") },
                    modifier = Modifier.fillMaxWidth().height(90.dp)
                )
                Text(
                    "复核期间不会重复扣除；撤销时将追加返还流水并保留原记录。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = OrbitSubInk
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { onSubmit(reason, note.ifBlank { null }) }) { Text("提交") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("取消") }
        }
    )
}

private fun categoryText(category: String): String = when (category) {
    "short_video" -> "短视频应用"
    "social" -> "社交应用"
    else -> "应用使用"
}

private fun protectionText(reason: String): String = when (reason) {
    "PROTECTED_PERMISSION" -> "权限被关闭，监测中断"
    "PROTECTED_LOW_CONFIDENCE" -> "事件证据不足"
    "PROTECTED_OUT_OF_WINDOW" -> "事件不在任务时间窗内"
    "PUNISHMENT_DISABLED" -> "已切换为无处罚模式"
    else -> "系统保护结算"
}
