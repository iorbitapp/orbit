package com.orbit.app.feature.relax

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.VolumeOff
import androidx.compose.material.icons.automirrored.filled.VolumeUp
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.orbit.app.core.network.BreathPatternDto
import com.orbit.app.core.network.NoiseSourceDto
import com.orbit.app.core.network.RelaxConfigDto
import com.orbit.app.core.network.RelaxSessionRequest
import com.orbit.app.core.network.RelaxStatsDto
import com.orbit.app.core.platform.RelaxAudioEngine
import com.orbit.app.core.platform.RelaxCue
import com.orbit.app.ui.components.GlassCard
import com.orbit.app.ui.components.OrbitBackground
import com.orbit.app.ui.theme.OrbitIndigo
import com.orbit.app.ui.theme.OrbitInk
import com.orbit.app.ui.theme.OrbitMint
import com.orbit.app.ui.theme.OrbitSubInk
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.UUID
import kotlin.math.roundToInt

@Composable
fun RelaxScreen(
    loadConfig: suspend () -> RelaxConfigDto,
    uploadSession: suspend (RelaxSessionRequest) -> Any,
    loadStats: suspend () -> RelaxStatsDto,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val audio = remember(context) { RelaxAudioEngine(context) }

    var config by remember { mutableStateOf(RelaxConfigDto.FALLBACK) }
    var selectedPatternId by remember { mutableStateOf(config.patterns.firstOrNull()?.id ?: "478") }
    var selectedTimerSec by remember { mutableIntStateOf(config.timerOptionsSec.firstOrNull() ?: 300) }
    val mix = remember { mutableStateMapOf<String, Float>() }

    var phase by remember { mutableStateOf(Phase.Idle) }
    var phaseRemaining by remember { mutableIntStateOf(0) }
    var cyclesDone by remember { mutableIntStateOf(0) }
    var elapsed by remember { mutableIntStateOf(0) }
    var isRunning by remember { mutableStateOf(false) }
    var stats by remember { mutableStateOf<RelaxStatsDto?>(null) }
    var finished by remember { mutableStateOf(false) }

    val pattern = config.patterns.firstOrNull { it.id == selectedPatternId } ?: config.patterns.firstOrNull()
    val timerStep = config.timerStepSec.coerceAtLeast(1)
    val timerMax = config.maxTimerSec.coerceAtLeast(timerStep)
    val totalProgress = if (selectedTimerSec > 0) (elapsed.toFloat() / selectedTimerSec).coerceIn(0f, 1f) else 0f
    val phaseTotal = phaseSecondsFor(pattern, phase)
    val phaseProgress = if (phaseTotal > 0) ((phaseTotal - phaseRemaining).toFloat() / phaseTotal).coerceIn(0f, 1f) else 0f

    fun applyMix() { audio.setMix(mix.toMap(), config.noises) }

    fun phaseSeconds(p: Phase): Int = phaseSecondsFor(pattern, p)

    fun setPhase(p: Phase) {
        phase = p
        phaseRemaining = phaseSeconds(p)
        if (isRunning) { audio.playCue(RelaxCue.fromPhase(p.name.replaceFirstChar { it.lowercase() })) }
    }

    fun advance() {
        val pat = pattern ?: return
        when (phase) {
            Phase.Inhale -> if (pat.holdSec > 0) setPhase(Phase.Hold) else setPhase(Phase.Exhale)
            Phase.Hold -> setPhase(Phase.Exhale)
            Phase.Exhale -> if (pat.holdAfterSec > 0) setPhase(Phase.HoldAfter)
                            else { cyclesDone++; setPhase(Phase.Inhale) }
            Phase.HoldAfter -> { cyclesDone++; setPhase(Phase.Inhale) }
            Phase.Idle -> {}
        }
    }

    fun commitReport() {
        val pat = pattern ?: return
        scope.launch {
            runCatching {
                uploadSession(
                    RelaxSessionRequest(
                        patternId = pat.id,
                        noiseId = mix.keys.firstOrNull(),
                        plannedSec = selectedTimerSec,
                        actualSec = elapsed,
                        cycles = cyclesDone,
                        completed = elapsed >= selectedTimerSec,
                        idempotencyKey = UUID.randomUUID().toString()
                    )
                )
                stats = loadStats()
            }
        }
    }

    fun stopExercise(report: Boolean) {
        isRunning = false
        scope.launch { audio.stop() }
        if (report) { commitReport(); finished = true }
    }

    LaunchedEffect(Unit) {
        runCatching {
            val remote = loadConfig()
            if (remote.patterns.isNotEmpty()) {
                config = remote
                if (remote.patterns.none { it.id == selectedPatternId }) {
                    selectedPatternId = remote.patterns.first().id
                }
                selectedTimerSec = remote.timerOptionsSec.firstOrNull() ?: selectedTimerSec
            }
        }
        runCatching { stats = loadStats() }
    }

    LaunchedEffect(isRunning, elapsed, phaseRemaining) {
        if (!isRunning) return@LaunchedEffect
        delay(1000)
        if (!isRunning) return@LaunchedEffect
        elapsed++
        if (elapsed >= selectedTimerSec) { stopExercise(report = true); return@LaunchedEffect }
        val next = phaseRemaining - 1
        if (next <= 0) advance() else phaseRemaining = next
    }

    DisposableEffect(Unit) {
        onDispose { scope.launch { audio.stop() } }
    }

    val targetScale by animateFloatAsState(
        targetValue = if (phase == Phase.Inhale || phase == Phase.Hold) 1f else 0.72f,
        animationSpec = tween(durationMillis = if (isRunning) 1000 else 300),
        label = "breathScale"
    )

    if (finished) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = {
                finished = false
                elapsed = 0; cyclesDone = 0; phase = Phase.Idle
            },
            confirmButton = {
                TextButton(onClick = {
                    finished = false
                    elapsed = 0; cyclesDone = 0; phase = Phase.Idle
                }) { Text("好的") }
            },
            title = { Text("练习完成") },
            text = { Text("本次完成 $cyclesDone 轮呼吸，坚持得很好。") }
        )
    }

    OrbitBackground {
        Column(Modifier.fillMaxSize()) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = onBack) {
                    Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = OrbitInk)
                }
                Column {
                    Text("呼吸放松", fontSize = 20.sp, color = OrbitInk)
                    Text("跟随节奏，慢慢呼吸", fontSize = 12.sp, color = OrbitSubInk)
                }
            }
            Column(
                Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                Text("呼吸方式", fontSize = 14.sp, color = OrbitInk)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    config.patterns.forEach { p ->
                        FilterChip(
                            selected = selectedPatternId == p.id,
                            onClick = { if (!isRunning) selectedPatternId = p.id },
                            enabled = !isRunning,
                            label = { Text(p.name) },
                            colors = FilterChipDefaults.filterChipColors(
                                selectedContainerColor = OrbitIndigo,
                                selectedLabelColor = Color.White
                            )
                        )
                    }
                }
                pattern?.let {
                    Text(it.description ?: "", fontSize = 12.sp, color = OrbitSubInk)
                    Text("吸 ${it.inhaleSec} · 屏 ${it.holdSec} · 呼 ${it.exhaleSec} · 每轮 ${it.cycleSec} 秒",
                        fontSize = 11.sp, color = OrbitSubInk)
                }

                Box(
                    Modifier.fillMaxWidth().height(270.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Box(
                        Modifier.size(250.dp).border(1.dp, Color(0xFFD8DEEA), CircleShape)
                    )
                    Box(
                        Modifier.size(220.dp).scale(targetScale)
                            .background(OrbitMint.copy(alpha = 0.22f), CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Box(
                            Modifier.size(120.dp).scale(targetScale)
                                .background(OrbitMint.copy(alpha = 0.4f), CircleShape),
                            contentAlignment = Alignment.Center
                        ) {
                            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                Text(phase.label, fontSize = 24.sp, color = OrbitInk)
                                if (isRunning) {
                                    Text("$phaseRemaining", fontSize = 40.sp, color = OrbitIndigo)
                                } else {
                                    Text("点击开始", fontSize = 13.sp, color = OrbitSubInk)
                                }
                                if (isRunning) {
                                    Box(
                                        Modifier.fillMaxWidth(0.62f).height(3.dp)
                                            .clip(RoundedCornerShape(2.dp))
                                            .background(OrbitSubInk.copy(alpha = 0.25f))
                                    ) {
                                        Box(
                                            Modifier.fillMaxWidth(fraction = phaseProgress).height(3.dp)
                                                .clip(RoundedCornerShape(2.dp))
                                                .background(OrbitMint)
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("练习时长", fontSize = 14.sp, color = OrbitInk)
                    Spacer(Modifier.weight(1f))
                    Text("${selectedTimerSec / 60} 分钟 · 最长 60 分钟", fontSize = 12.sp, color = OrbitIndigo)
                }
                if (isRunning) {
                    Box(
                        Modifier.fillMaxWidth().height(8.dp)
                            .clip(RoundedCornerShape(4.dp))
                            .background(OrbitSubInk.copy(alpha = 0.18f))
                    ) {
                        Box(
                            Modifier.fillMaxWidth(fraction = totalProgress).height(8.dp)
                                .clip(RoundedCornerShape(4.dp))
                                .background(OrbitMint)
                        )
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("已进行 ${clockText(elapsed)}", fontSize = 11.sp, color = OrbitSubInk)
                        Text("剩余 ${clockText((selectedTimerSec - elapsed).coerceAtLeast(0))}",
                            fontSize = 11.sp, color = OrbitSubInk)
                    }
                } else {
                    Slider(
                        value = selectedTimerSec.toFloat(),
                        onValueChange = {
                            val stepped = (it / timerStep).roundToInt() * timerStep
                            selectedTimerSec = stepped.coerceIn(timerStep, timerMax)
                        },
                        valueRange = timerStep.toFloat()..timerMax.toFloat(),
                        steps = ((timerMax / timerStep) - 1).coerceAtLeast(0),
                        colors = SliderDefaults.colors(thumbColor = OrbitMint, activeTrackColor = OrbitMint)
                    )
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("1 分钟", fontSize = 10.sp, color = OrbitSubInk)
                        Text("60 分钟", fontSize = 10.sp, color = OrbitSubInk)
                    }
                    Text("拖动横线自定义时长，开始后可查看实时进度", fontSize = 11.sp, color = OrbitSubInk)
                }

                Text("自然白噪声（可叠加）", fontSize = 14.sp, color = OrbitInk)
                config.noises.forEach { noise -> NoiseRow(noise, mix, config.maxMix) { applyMix() } }

                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Button(
                        modifier = Modifier.weight(1f),
                        onClick = {
                            if (isRunning) { isRunning = false; scope.launch { audio.stop() } }
                            else {
                                audio.setMix(mix.toMap(), config.noises)
                                isRunning = true
                                if (elapsed == 0) setPhase(Phase.Inhale)
                            }
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = OrbitIndigo)
                    ) {
                        Text(if (isRunning) "暂停" else if (elapsed > 0) "继续" else "开始练习")
                    }
                    if (elapsed > 0) {
                        TextButton(onClick = { stopExercise(report = true) }) { Text("结束") }
                    }
                }

                stats?.let { s ->
                    GlassCard {
                        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("我的练习", fontSize = 14.sp, color = OrbitInk)
                            Row(horizontalArrangement = Arrangement.SpaceEvenly, modifier = Modifier.fillMaxWidth()) {
                                StatCell("${s.totalSec / 60} 分钟", "累计时长")
                                StatCell("${s.totalSessions}", "练习次数")
                                StatCell("${s.streakDays} 天", "连续天数")
                            }
                        }
                    }
                }

                Text(
                    config.disclaimer ?: "呼吸练习为放松辅助，如感不适请立即停止。",
                    fontSize = 11.sp, color = OrbitSubInk, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(top = 4.dp)
                )
                Spacer(Modifier.height(24.dp))
            }
        }
    }
}

@Composable
private fun StatCell(value: String, label: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, fontSize = 17.sp, color = OrbitIndigo)
        Text(label, fontSize = 11.sp, color = OrbitSubInk)
    }
}

@Composable
private fun NoiseRow(noise: NoiseSourceDto, mix: MutableMap<String, Float>, maxMix: Int, onMixChanged: () -> Unit) {
    val enabled = (mix[noise.id] ?: 0f) > 0f
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        IconButton(onClick = {
            if (enabled) mix.remove(noise.id)
            else if (mix.size < maxMix) mix[noise.id] = noise.defaultVolume.toFloat()
            onMixChanged()
        }) {
            Icon(
                if (enabled) Icons.AutoMirrored.Filled.VolumeUp else Icons.AutoMirrored.Filled.VolumeOff,
                contentDescription = noise.name,
                tint = if (enabled) OrbitIndigo else OrbitSubInk
            )
        }
        Text(noise.name, fontSize = 13.sp, color = OrbitInk, modifier = Modifier.width(52.dp))
        Slider(
            value = if (enabled) (mix[noise.id] ?: 0f) else noise.defaultVolume.toFloat(),
            onValueChange = { mix[noise.id] = it; onMixChanged() },
            enabled = enabled,
            valueRange = 0.05f..1f,
            colors = SliderDefaults.colors(thumbColor = OrbitMint, activeTrackColor = OrbitMint),
            modifier = Modifier.weight(1f)
        )
        Text(if (enabled) "${((mix[noise.id] ?: 0f) * 100).toInt()}%" else "关",
             fontSize = 11.sp, color = OrbitSubInk, modifier = Modifier.width(36.dp))
    }
}

private fun phaseSecondsFor(pattern: BreathPatternDto?, phase: Phase): Int = when (phase) {
    Phase.Inhale -> pattern?.inhaleSec ?: 4
    Phase.Hold -> pattern?.holdSec ?: 0
    Phase.Exhale -> pattern?.exhaleSec ?: 4
    Phase.HoldAfter -> pattern?.holdAfterSec ?: 0
    Phase.Idle -> 0
}

private fun clockText(sec: Int): String = "%02d:%02d".format(sec / 60, sec % 60)

private enum class Phase {
    Idle, Inhale, Hold, Exhale, HoldAfter;
    val label: String get() = when (this) {
        Idle -> "准备开始"
        Inhale -> "吸气"
        Hold, HoldAfter -> "屏息"
        Exhale -> "呼气"
    }
}
