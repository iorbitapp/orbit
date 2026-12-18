package com.orbit.app.core.platform

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import com.orbit.app.core.network.NoiseSourceDto
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random

/** 呼吸阶段的提示音与震动参数：吸气上扬、屏息低沉、呼气下沉。 */
enum class RelaxCue(
    val startHz: Double,
    val endHz: Double,
    val durationSec: Double,
    val intensity: Double,
    val hapticPattern: LongArray
) {
    INHALE(420.0, 660.0, 0.36, 0.42, longArrayOf(0, 28)),
    HOLD(260.0, 240.0, 0.42, 0.34, longArrayOf(0, 45, 35, 25)),
    EXHALE(620.0, 330.0, 0.44, 0.40, longArrayOf(0, 80)),
    HOLD_AFTER(320.0, 300.0, 0.20, 0.26, longArrayOf(0, 18));

    companion object {
        fun fromPhase(phase: String): RelaxCue = when (phase) {
            "inhale" -> INHALE
            "hold" -> HOLD
            "exhale" -> EXHALE
            "holdAfter" -> HOLD_AFTER
            else -> HOLD_AFTER
        }
    }
}

/**
 * 白噪声实时合成引擎：不依赖音频素材，按服务端下发的合成参数生成
 * 微风 / 海浪 / 细雨 / 溪流 / 篝火，支持最多 3 路叠加混音。
 *
 * 每路音源用一个独立 AudioTrack 推 PCM 流：噪声基底（white/pink/brown）
 * → 一阶滤波 → LFO 缓慢起伏 → 随机爆裂，离线可用。
 * 同时负责呼吸阶段的短提示音与触感反馈。
 */
class RelaxAudioEngine(private val context: Context) {
    private val tracks = mutableMapOf<String, Voice>()
    private val sampleRate = 44100
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val vibrator: Vibrator? = context.getSystemService(Vibrator::class.java)
    private val audioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()
    private val focusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
        .setAudioAttributes(audioAttributes)
        .setAcceptsDelayedFocusGain(false)
        .build()
    private var focusGranted = false

    private class Voice(
        val track: android.media.AudioTrack,
        val state: Generator,
        var volume: Float
    )

    private class Generator(val noise: NoiseSourceDto) {
        var b0 = 0f; var b1 = 0f; var b2 = 0f
        var p0 = 0f; var p1 = 0f; var p2 = 0f
        var brown = 0f
        var phase = 0.0
        var crackleEnv = 0f
        var crackleCountdown = 0f

        fun next(): Float {
            val base = when (noise.kind) {
                "white" -> Random.nextFloat() * 2f - 1f
                "brown" -> {
                    val w = Random.nextFloat() * 2f - 1f
                    brown = (brown + 0.02f * w) / 1.02f
                    brown * 3.5f
                }
                else -> {
                    val w = Random.nextFloat() * 2f - 1f
                    p0 = 0.99765f * p0 + w * 0.0990460f
                    p1 = 0.96300f * p1 + w * 0.2965164f
                    p2 = 0.57000f * p2 + w * 1.0526913f
                    (p0 + p1 + p2 + w * 0.1848f) * 0.28f
                }
            }
            val cutoff = Math.max(40.0, noise.filter.cutoffHz)
            val rc = (1.0 / (2.0 * PI * cutoff)).toFloat()
            val a = rc / (rc + 1f / sampleRate)
            val filtered = when (noise.filter.type) {
                "highpass" -> {
                    b1 = a * (b1 + base - b0); b0 = base; b1 - b0
                }
                "bandpass" -> {
                    b0 = a * (b0 + base - b0); b1 = 0.02f * (b1 + b0 - b1); b0 - b1
                }
                else -> { b0 = b0 + a * (base - b0); b0 }
            }
            phase += 2.0 * PI * noise.lfo.freqHz / sampleRate
            if (phase > 2.0 * PI) phase -= 2.0 * PI
            val lfo = 1.0 - noise.lfo.depth * 0.5 * (1.0 - cos(phase))
            var out = filtered * lfo.toFloat()

            if (noise.crackle > 0) {
                crackleCountdown -= 1f / sampleRate
                if (crackleCountdown <= 0f) {
                    crackleCountdown = (1f / Math.max(0.5, noise.crackle).toFloat()) *
                            (0.5f + Random.nextFloat())
                    crackleEnv = 0.3f + Random.nextFloat() * 0.7f
                }
                crackleEnv *= 0.985f
                out += (Random.nextFloat() * 2f - 1f) * crackleEnv * 0.35f
            }
            return Math.max(-1f, Math.min(1f, out * 2.2f))
        }

        companion object { const val sampleRate = 44100 }
    }

    /** 设置混音。id → 音量 0..1；传空停止全部。 */
    fun setMix(mix: Map<String, Float>, noises: List<NoiseSourceDto>) {
        if (mix.isNotEmpty()) requestAudioFocus()
        for (id in tracks.keys.toList()) {
            if (!mix.containsKey(id)) removeVoice(id)
        }
        for ((id, vol) in mix) {
            val voice = tracks[id]
            if (voice != null) {
                voice.volume = vol
            } else {
                noises.firstOrNull { it.id == id }?.let { addVoice(id, it, vol) }
            }
        }
    }

    /** 呼吸阶段切换时调用：播放阶段专属提示音，并触发对应强度震动。 */
    fun playCue(cue: RelaxCue) {
        playCueTone(cue)
        vibrate(cue)
    }

    private fun requestAudioFocus() {
        if (focusGranted) return
        focusGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioManager.requestAudioFocus(focusRequest) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                null,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        if (!focusGranted) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioManager.abandonAudioFocusRequest(focusRequest)
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(null)
        }
        focusGranted = false
    }

    private fun playCueTone(cue: RelaxCue) {
        requestAudioFocus()
        val frames = (sampleRate * cue.durationSec).toInt()
        val pcm = ShortArray(frames)
        for (i in 0 until frames) {
            val t = i.toDouble() / sampleRate
            val progress = (t / cue.durationSec).coerceIn(0.0, 1.0)
            val freq = cue.startHz + (cue.endHz - cue.startHz) * progress
            val attack = (t / 0.018).coerceAtMost(1.0)
            val decay = Math.pow((1.0 - progress).coerceAtLeast(0.0), 1.7)
            val wave = sin(2.0 * PI * freq * t) + 0.22 * sin(4.0 * PI * freq * t)
            pcm[i] = (wave * attack * decay * cue.intensity * 0.5 * 32767).toInt().toShort()
        }
        val bufferSize = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(pcm.size * 2)
        val track = AudioTrack.Builder()
            .setAudioAttributes(audioAttributes)
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(bufferSize)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        track.play()
        track.write(pcm, 0, frames)
        scope.launch {
            delay((cue.durationSec * 1000 + 140).toLong())
            try {
                track.stop()
                track.release()
            } catch (_: Exception) {}
        }
    }

    @SuppressLint("MissingPermission")
    private fun vibrate(cue: RelaxCue) {
        val v = vibrator ?: return
        if (!v.hasVibrator()) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                v.vibrate(VibrationEffect.createWaveform(cue.hapticPattern, -1))
            } else {
                @Suppress("DEPRECATION")
                v.vibrate(cue.hapticPattern, -1)
            }
        } catch (_: Exception) {}
    }

    private fun addVoice(id: String, noise: NoiseSourceDto, volume: Float) {
        val bufSize = AudioTrack.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(sampleRate / 2)
        val track = AudioTrack.Builder()
            .setAudioAttributes(audioAttributes)
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(bufSize)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        track.play()
        val gen = Generator(noise)
        val voice = Voice(track, gen, volume)
        tracks[id] = voice
        scope.launch {
            val chunk = 2048
            val buffer = ShortArray(chunk)
            while (tracks[id] === voice) {
                for (i in 0 until chunk) {
                    buffer[i] = (gen.next() * voice.volume * 32767).toInt().toShort()
                }
                track.write(buffer, 0, chunk)
            }
        }
    }

    private fun removeVoice(id: String) {
        val voice = tracks.remove(id) ?: return
        try {
            voice.track.stop()
            voice.track.release()
        } catch (_: Exception) {}
    }

    suspend fun stop() = withContext(Dispatchers.Main) {
        for (id in tracks.keys.toList()) removeVoice(id)
        abandonAudioFocus()
    }
}
