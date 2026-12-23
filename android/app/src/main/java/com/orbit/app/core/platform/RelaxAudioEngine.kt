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
import kotlin.math.sin

/** 呼吸阶段的柔和提示音与震动参数：低音量单频滑音，配合不同触感强度。 */
enum class RelaxCue(
    val startHz: Double,
    val endHz: Double,
    val durationSec: Double,
    val intensity: Double,
    val hapticPattern: LongArray
) {
    INHALE(392.0, 523.0, 0.42, 0.20, longArrayOf(0, 28)),
    HOLD(262.0, 247.0, 0.40, 0.16, longArrayOf(0, 45, 35, 25)),
    EXHALE(494.0, 330.0, 0.46, 0.19, longArrayOf(0, 80)),
    HOLD_AFTER(294.0, 277.0, 0.24, 0.13, longArrayOf(0, 18));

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
 * 自然声环境音引擎：播放内置的真实田野录音（Mixkit 免费许可），
 * 22.05kHz / 16-bit 单声道无缝循环 PCM，支持最多 3 路叠加混音与独立音量。
 * 同时负责柔和的阶段提示音与触感反馈。
 */
class RelaxAudioEngine(private val context: Context) {
    private val tracks = mutableMapOf<String, Voice>()
    private val sampleRate = 22050
    private val cueSampleRate = 44100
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
        val track: AudioTrack,
        val pcm: ShortArray,
        var cursor: Int,
        var volume: Float,
        var targetVolume: Float
    )

    /** 设置混音。id → 音量 0..1；传空停止全部。 */
    fun setMix(mix: Map<String, Float>, noises: List<NoiseSourceDto>) {
        if (mix.isNotEmpty()) requestAudioFocus()
        for (id in tracks.keys.toList()) {
            if (!mix.containsKey(id)) removeVoice(id)
        }
        for ((id, vol) in mix) {
            val voice = tracks[id]
            if (voice != null) {
                voice.targetVolume = vol
            } else {
                val noise = noises.firstOrNull { it.id == id }
                val asset = if (noise != null && noise.asset.isNotEmpty()) noise.asset else "$id.pcm"
                loadPcm(asset)?.let { addVoice(id, it, vol) }
            }
        }
    }

    /** 呼吸阶段切换时调用：播放柔和提示音，并触发对应强度震动。 */
    fun playCue(cue: RelaxCue) {
        playCueTone(cue)
        vibrate(cue)
    }

    /** 从 assets/ambience 读取 16-bit 小端单声道 PCM。 */
    private fun loadPcm(asset: String): ShortArray? {
        val name = asset.substringAfterLast('/')
        return try {
            context.assets.open("ambience/$name").use { input ->
                val bytes = input.readBytes()
                val count = bytes.size / 2
                ShortArray(count) { i ->
                    ((bytes[i * 2].toInt() and 0xFF) or ((bytes[i * 2 + 1].toInt() and 0xFF) shl 8)).toShort()
                }
            }
        } catch (_: Exception) {
            null
        }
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
        val frames = (cueSampleRate * cue.durationSec).toInt()
        val pcm = ShortArray(frames)
        for (i in 0 until frames) {
            val t = i.toDouble() / cueSampleRate
            val progress = (t / cue.durationSec).coerceIn(0.0, 1.0)
            val freq = cue.startHz + (cue.endHz - cue.startHz) * progress
            val attack = (t / 0.05).coerceAtMost(1.0)
            val decay = Math.pow((1.0 - progress).coerceAtLeast(0.0), 1.4)
            pcm[i] = (sin(2.0 * PI * freq * t) * attack * decay * cue.intensity * 32767).toInt().toShort()
        }
        val bufferSize = AudioTrack.getMinBufferSize(
            cueSampleRate,
            AudioFormat.CHANNEL_OUT_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(pcm.size * 2)
        val track = AudioTrack.Builder()
            .setAudioAttributes(audioAttributes)
            .setAudioFormat(
                AudioFormat.Builder()
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(cueSampleRate)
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

    private fun addVoice(id: String, pcm: ShortArray, volume: Float) {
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
        val voice = Voice(track, pcm, 0, 0f, volume)
        tracks[id] = voice
        scope.launch {
            val chunk = 2048
            val buffer = ShortArray(chunk)
            val count = pcm.size
            while (tracks[id] === voice && count > 0) {
                for (i in 0 until chunk) {
                    voice.volume += (voice.targetVolume - voice.volume) * 0.0015f
                    buffer[i] = (pcm[voice.cursor] * voice.volume).toInt().toShort()
                    voice.cursor++
                    if (voice.cursor >= count) voice.cursor = 0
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
