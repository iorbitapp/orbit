package com.orbit.app.core.platform

import com.orbit.app.core.network.NoiseSourceDto
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.cos
import kotlin.random.Random

/**
 * 白噪声实时合成引擎：不依赖音频素材，按服务端下发的合成参数生成
 * 微风 / 海浪 / 细雨 / 溪流 / 篝火，支持最多 3 路叠加混音。
 *
 * 每路音源用一个独立 AudioTrack 推 PCM 流：噪声基底（white/pink/brown）
 * → 一阶滤波 → LFO 缓慢起伏 → 随机爆裂，离线可用。
 */
class RelaxAudioEngine {
    private val tracks = mutableMapOf<String, Voice>()
    private val sampleRate = 44100
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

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

    private fun addVoice(id: String, noise: NoiseSourceDto, volume: Float) {
        val bufSize = android.media.AudioTrack.getMinBufferSize(
            sampleRate,
            android.media.AudioFormat.CHANNEL_OUT_MONO,
            android.media.AudioFormat.ENCODING_PCM_16BIT
        ).coerceAtLeast(sampleRate / 2)
        val track = android.media.AudioTrack.Builder()
            .setAudioAttributes(
                android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            .setAudioFormat(
                android.media.AudioFormat.Builder()
                    .setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT)
                    .setSampleRate(sampleRate)
                    .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setBufferSizeInBytes(bufSize)
            .setTransferMode(android.media.AudioTrack.MODE_STREAM)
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
    }
}
