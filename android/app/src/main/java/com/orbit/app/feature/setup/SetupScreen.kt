package com.orbit.app.feature.setup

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
import androidx.compose.material3.Checkbox
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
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
import androidx.compose.ui.unit.dp
import com.orbit.app.core.db.AppRuleEntity
import com.orbit.app.feature.apps.AppPickerDialog
import com.orbit.app.ui.OrbitUiState
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.GhostButton
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.components.PrimaryButton
import com.orbit.app.ui.components.ScreenHeader
import com.orbit.app.ui.theme.OrbitAmber
import com.orbit.app.ui.theme.OrbitSubInk
import kotlin.math.roundToInt
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

@Composable
fun SetupScreen(
    state: OrbitUiState,
    usageGranted: Boolean,
    onBack: () -> Unit,
    onGrantUsage: () -> Unit,
    onStart: (
        mode: String,
        durationSec: Int,
        holdAmount: Int,
        targetApps: List<String>,
        whitelistApps: List<String>,
        title: String?
    ) -> Unit,
    onStarted: () -> Unit,
    onSaveRule: (packageName: String, label: String, whitelisted: Boolean) -> Unit,
    onRemoveRule: (String) -> Unit,
    onTogglePunishment: (Boolean) -> Unit,
    initialPunishment: Boolean = true,
    onRecharge: (() -> Unit)? = null
) {
    var step by remember { mutableStateOf(0) }
    val recommendedMinutes = state.experiments["focus_onboarding"]?.params
        ?.get("recommended_minutes")?.jsonPrimitive?.intOrNull ?: 30
    var mode by remember { mutableStateOf("light") }
    var durationMin by remember { mutableIntStateOf(recommendedMinutes) }
    var title by remember { mutableStateOf("专注") }
    var acknowledged by remember { mutableStateOf(false) }
    var punishment by remember { mutableStateOf(initialPunishment) }
    var picker by remember { mutableStateOf<String?>(null) }
    var started by remember { mutableStateOf(false) }

    val config = state.rule?.config
    // 服务端按分钟计费：100 光子 / 10 分钟 = 10 光子 / 分钟。
    val photonsPerMinute = config?.photonsPerMinute?.coerceAtLeast(1) ?: 10
    val hold = durationMin * photonsPerMinute
    val availablePhotons = state.account?.available ?: 0
    val insufficient = availablePhotons < hold
    val targets = state.appRules.filter { !it.whitelisted }
    val whitelist = state.appRules.filter { it.whitelisted }

    LaunchedEffect(state.active?.sessionId, started) {
        if (started && state.active != null) onStarted()
    }

    OrbitBackground {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(bottom = 24.dp)
        ) {
            ScreenHeader(if (step == 0) "开启专注" else "规则确认", onBack)
            Column(
                modifier = Modifier.padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                Text(
                    if (step == 0) "先设定这段时间的边界" else "开始前，请确认全部规则",
                    style = MaterialTheme.typography.bodyMedium
                )

                if (step == 0) {
                    ModeSection(
                        mode = mode,
                        onModeChange = {
                            mode = it
                            durationMin = config?.modes?.get(it)?.durationSec?.div(60) ?: 30
                        }
                    )
                    DurationSection(durationMin) { durationMin = it }
                    GlassCard(padding = androidx.compose.foundation.layout.PaddingValues(16.dp)) {
                        Text(
                            "本次预扣 $hold 光子（$photonsPerMinute 光子/分钟，100 光子/10 分钟）；当前可用 $availablePhotons 光子。",
                            style = MaterialTheme.typography.bodyMedium
                        )
                        if (insufficient) {
                            Spacer(Modifier.height(6.dp))
                            Text(
                                "光子不足，还差 ${hold - availablePhotons} 光子，请先充值。",
                                style = MaterialTheme.typography.bodyMedium,
                                color = OrbitAmber
                            )
                            if (onRecharge != null) {
                                TextButton(onClick = onRecharge) { Text("去充值") }
                            }
                        }
                    }
                    AppSection(
                        title = "目标应用（进入会产生事件）",
                        rules = targets,
                        onAdd = { picker = "target" },
                        onRemove = onRemoveRule
                    )
                    AppSection(
                        title = "允许应用（白名单，不扣除）",
                        rules = whitelist,
                        onAdd = { picker = "whitelist" },
                        onRemove = onRemoveRule
                    )
                    GlassCard(padding = androidx.compose.foundation.layout.PaddingValues(16.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text("违规扣除", style = MaterialTheme.typography.titleMedium)
                                Text(
                                    "开启后，目标应用前台使用达到阈值会按规则扣除光子",
                                    style = MaterialTheme.typography.bodyMedium
                                )
                            }
                            Switch(
                                checked = punishment,
                                onCheckedChange = {
                                    punishment = it
                                    onTogglePunishment(it)
                                }
                            )
                        }
                    }
                    if (!usageGranted) {
                        GlassCard(padding = androidx.compose.foundation.layout.PaddingValues(16.dp)) {
                            Text(
                                "未开启“使用情况访问”，当前只能计时，不会产生扣除。",
                                style = MaterialTheme.typography.bodyMedium
                            )
                            Spacer(Modifier.height(8.dp))
                            TextButton(onClick = onGrantUsage) { Text("去开启") }
                        }
                    }
                    PrimaryButton(
                        text = "下一步",
                        enabled = targets.isNotEmpty() && usageGranted,
                        onClick = { step = 1 }
                    )
                    if (targets.isEmpty()) {
                        Text(
                            "至少选择一个目标应用后再开始。",
                            style = MaterialTheme.typography.bodyMedium,
                            color = OrbitSubInk
                        )
                    }
                } else {
                    RuleConfirmSection(
                        hold = hold,
                        rate = config?.categoryRate?.get("short_video") ?: 0.1,
                        capOncePct = config?.capOncePct ?: 0.15,
                        capDailyPct = config?.capDailyPct ?: 0.5,
                        exitEnabled = config?.exitDeductionEnabled == true,
                        exitPct = config?.exitDeductPct ?: 0.15,
                        ruleVersion = state.rule?.ruleVersion ?: "rv-default",
                        durationMin = durationMin,
                        modeLabel = if (mode == "light") "轻度自控" else "中度自控"
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = acknowledged, onCheckedChange = { acknowledged = it })
                        Text(
                            "我已了解封存、扣除、上限、保护与申诉规则",
                            style = MaterialTheme.typography.bodyLarge
                        )
                    }
                    PrimaryButton(
                        text = if (state.busy) "启动中…" else "开始专注",
                        enabled = acknowledged && !state.busy,
                        onClick = {
                            started = true
                            onStart(
                                mode,
                                durationMin * 60,
                                hold,
                                targets.map { it.packageName },
                                whitelist.map { it.packageName },
                                title
                            )
                        }
                    )
                    GhostButton(text = "返回修改", onClick = { step = 0 })
                }
                Spacer(Modifier.height(12.dp))
            }
        }
    }

    picker?.let { kind ->
        val selected = if (kind == "target") {
            targets.map { it.packageName }.toSet()
        } else {
            whitelist.map { it.packageName }.toSet()
        }
        AppPickerDialog(
            title = if (kind == "target") "选择目标应用" else "选择允许应用",
            selected = selected,
            onToggle = { app, checked ->
                if (checked) {
                    if (kind == "whitelist") {
                        onSaveRule(app.packageName, app.label, true)
                    } else {
                        onSaveRule(app.packageName, app.label, false)
                    }
                } else {
                    onRemoveRule(app.packageName)
                }
            },
            onDismiss = { picker = null }
        )
    }
}

@Composable
private fun ModeSection(mode: String, onModeChange: (String) -> Unit) {
    Column {
        Text("模式", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            FilterChip(
                selected = mode == "light",
                onClick = { onModeChange("light") },
                label = { Text("轻度自控") }
            )
            FilterChip(
                selected = mode == "medium",
                onClick = { onModeChange("medium") },
                label = { Text("中度自控") }
            )
        }
    }
}

@Composable
private fun DurationSection(durationMin: Int, onChange: (Int) -> Unit) {
    Column {
        Text("时长", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(15, 30, 45, 60).forEach { minutes ->
                FilterChip(
                    selected = durationMin == minutes,
                    onClick = { onChange(minutes) },
                    label = { Text("$minutes 分钟") }
                )
            }
        }
    }
}

@Composable
private fun AppSection(
    title: String,
    rules: List<AppRuleEntity>,
    onAdd: () -> Unit,
    onRemove: (String) -> Unit
) {
    Column {
        Text(title, style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(6.dp))
        rules.forEach { rule ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(rule.label, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(1f))
                TextButton(onClick = { onRemove(rule.packageName) }) { Text("移除") }
            }
        }
        TextButton(onClick = onAdd) { Text("+ 添加应用") }
    }
}

@Composable
private fun RuleConfirmSection(
    hold: Int,
    rate: Double,
    capOncePct: Double,
    capDailyPct: Double,
    exitEnabled: Boolean,
    exitPct: Double,
    ruleVersion: String,
    durationMin: Int,
    modeLabel: String
) {
    val ratePercent = (rate * 100).roundToInt()
    val onceCap = (hold * capOncePct).toInt()
    val dailyCap = (hold * capDailyPct).toInt()
    val exitAmount = (hold * exitPct).toInt()

    GlassCard {
        Text("本次规则", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.height(8.dp))
        RuleLine("模式与时长", "$modeLabel · $durationMin 分钟")
        RuleLine(
            "封存光子",
            "$hold 光子（${maxOf(1, hold / maxOf(1, durationMin))} 光子/分钟，启动时从可用余额预扣）"
        )
        RuleLine("短视频事件", "按封存额 $ratePercent% 计，单次最多 $onceCap")
        RuleLine("每日上限", "本任务最多扣 $dailyCap，达到后只记录不再扣")
        RuleLine(
            "主动退出",
            if (exitEnabled) "额外扣除 $exitAmount 光子，其余返还" else "不额外扣除，未使用部分全额返还"
        )
        RuleLine("保护规则", "权限失效、系统异常、证据不足时保护结算，不处罚")
        RuleLine("申诉", "结果页可对每笔扣除提交申诉，复核期间不重复扣除")
        RuleLine("规则版本", ruleVersion)
        Spacer(Modifier.height(8.dp))
        Text(
            "扣减合计不会超过本次封存额度。",
            style = MaterialTheme.typography.bodyMedium
        )
    }
}

@Composable
private fun RuleLine(label: String, value: String) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 5.dp)
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(0.34f))
        Text(value, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.weight(0.66f))
    }
}
