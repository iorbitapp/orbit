package com.orbit.app.feature.focus

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.orbit.app.core.db.SessionEntity
import com.orbit.app.core.util.formatDuration
import com.orbit.app.core.util.remainingMillis
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.components.StatusPill
import com.orbit.app.ui.theme.OrbitSubInk
import kotlinx.coroutines.delay

@Composable
fun FocusScreen(
    state: OrbitUiState,
    onFinished: (String) -> Unit,
    onExit: () -> Unit,
    onComplete: () -> Unit,
    countEvents: (String, (Int) -> Unit) -> Unit
) {
    var session by remember { mutableStateOf(state.active) }
    var finishing by remember { mutableStateOf(false) }
    var showExitDialog by remember { mutableStateOf(false) }
    var eventCount by remember { mutableIntStateOf(0) }

    LaunchedEffect(state.active) {
        if (state.active != null) session = state.active
    }

    LaunchedEffect(session?.sessionId) {
        val id = session?.sessionId ?: return@LaunchedEffect
        while (true) {
            countEvents(id) { eventCount = it }
            delay(3_000)
        }
    }

    LaunchedEffect(finishing, state.active, session) {
        if (finishing && state.active == null) {
            session?.let { onFinished(it.sessionId) }
        }
    }

    val current = session
    if (current == null) {
        OrbitBackground {
            Column(Modifier.fillMaxSize().padding(24.dp)) {
                ScreenHeader("专注", null)
                Text("当前没有进行中的任务。", style = MaterialTheme.typography.bodyLarge)
            }
        }
        return
    }

    val remaining by androidx.compose.runtime.produceState(
        initialValue = remainingMillis(current.plannedEndMs)
    ) {
        while (true) {
            value = remainingMillis(current.plannedEndMs)
            if (value == 0L && !finishing) {
                finishing = true
                onComplete()
            }
            delay(500)
        }
    }

    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 24.dp)
        ) {
            ScreenHeader(current.title ?: "专注中", null)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp)
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(top = 20.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    StatusPill("监测中")
                    Spacer(Modifier.height(18.dp))
                    Text(
                        formatDuration(remaining),
                        fontSize = 64.sp,
                        fontWeight = FontWeight.Light,
                        color = MaterialTheme.colorScheme.onBackground
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        if (current.mode == "light") "轻度自控" else "中度自控",
                        style = MaterialTheme.typography.bodyMedium,
                        color = OrbitSubInk
                    )
                }

                GlassCard {
                    Text("已封存 ${current.holdAmount} 光子", style = MaterialTheme.typography.titleMedium)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "本次已记录 $eventCount 个目标应用使用事件",
                        style = MaterialTheme.typography.bodyMedium
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "规则已确认。接下来，把这段时间留给你的目标。",
                        style = MaterialTheme.typography.bodyMedium
                    )
                }

                GhostButton(
                    text = "结束本次任务",
                    onClick = { showExitDialog = true }
                )
                Text(
                    "息屏、锁屏、接听电话不会触发扣除。",
                    style = MaterialTheme.typography.bodyMedium,
                    color = OrbitSubInk
                )
            }
        }
    }

    if (showExitDialog) {
        AlertDialog(
            onDismissRequest = { showExitDialog = false },
            title = { Text("结束本次任务？") },
            text = {
                Text(
                    "结算规则如下：本次封存 ${current.holdAmount} 光子；" +
                        "已记录的合规事件会按规则扣除，其余返还。" +
                        "主动退出不会追加未事前告知的处罚。"
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    showExitDialog = false
                    finishing = true
                    onExit()
                }) { Text("确认结束") }
            },
            dismissButton = {
                TextButton(onClick = { showExitDialog = false }) { Text("继续专注") }
            }
        )
    }
}
