import AVFoundation
import Foundation

/// 白噪声实时合成引擎：不依赖任何音频素材，按服务端下发的合成参数生成
/// 微风 / 海浪 / 细雨 / 溪流 / 篝火，支持最多 3 路叠加混音与独立音量。
///
/// 实现：AVAudioSourceNode 逐采样生成噪声基底（white/pink/brown），
/// 一阶低通/高通/带通滤波塑造音色，LFO 做缓慢起伏（海浪潮汐感），
/// 可选 crackle 每秒随机爆裂（雨滴 / 柴火噼啪）。整条链路离线可用。
@MainActor
final class RelaxAudioEngine {
    static let shared = RelaxAudioEngine()

    private let engine = AVAudioEngine()
    private var sources: [String: SourceVoice] = [:]
    private var isRunning = false

    private final class SourceVoice {
        let sourceNode: AVAudioSourceNode
        var state: GeneratorState
        var volume: Float
        var targetVolume: Float

        init(node: AVAudioSourceNode, state: GeneratorState, volume: Float) {
            self.sourceNode = node
            self.state = state
            self.volume = volume
            self.targetVolume = volume
        }
    }

    /// 逐采样生成器状态。 audioBuffer 回调在实时线程，故用类+引用，字段单线程访问。
    private final class GeneratorState {
        var kind: String
        var filterType: String
        var cutoff: Float
        var q: Float
        var lfoFreq: Float
        var lfoDepth: Float
        var cracklePerSec: Float
        var sampleRate: Float

        // 噪声滤波状态
        var b0: Float = 0; var b1: Float = 0; var b2: Float = 0
        var pink0: Float = 0; var pink1: Float = 0; var pink2: Float = 0
        var brown: Float = 0
        // 相位
        var phase: Float = 0
        var crackleEnv: Float = 0
        var crackleCountdown: Float = 0
        var seed: UInt64

        init(config: NoiseSourceDto, sampleRate: Float) {
            self.kind = config.kind
            self.filterType = config.filter.type
            self.cutoff = Float(config.filter.cutoffHz)
            self.q = Float(config.filter.q)
            self.lfoFreq = Float(config.lfo.freqHz)
            self.lfoDepth = Float(config.lfo.depth)
            self.cracklePerSec = Float(config.crackle)
            self.sampleRate = sampleRate
            self.seed = UInt64.random(in: 1...UInt64.max)
        }
    }

    // MARK: - 生命周期

    func ensureStarted() {
        guard !isRunning else { return }
        let main = engine.mainMixerNode
        // 先把输出接好再启动，source node 在 setMix 时按需插入
        engine.connect(main, to: engine.outputNode, format: nil)
        do {
            try engine.start()
            isRunning = true
        } catch {
            #if DEBUG
            NSLog("[Relax] audio engine start failed: \(error)")
            #endif
        }
    }

    /// 设置当前混音：key = 音源 id，value = 音量 0...1。传空即停止全部。
    func setMix(_ mix: [String: Float], config: RelaxConfigDto) {
        ensureStarted()
        guard isRunning else { return }

        // 移除不再需要的音源
        for id in Array(sources.keys) where mix[id] == nil {
            removeVoice(id: id)
        }
        // 添加或更新
        for (id, volume) in mix {
            if let voice = sources[id] {
                voice.targetVolume = volume
            } else if let noise = config.noises.first(where: { $0.id == id }) {
                addVoice(id: id, noise: noise, volume: volume)
            }
        }
    }

    func stop() {
        for id in Array(sources.keys) { removeVoice(id: id) }
        if isRunning {
            engine.stop()
            isRunning = false
        }
    }

    private func removeVoice(id: String) {
        guard let voice = sources.removeValue(forKey: id) else { return }
        engine.detach(voice.sourceNode)
    }

    private func addVoice(id: String, noise: NoiseSourceDto, volume: Float) {
        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let state = GeneratorState(config: noise, sampleRate: Float(sampleRate))
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
            ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)

        let voice = SourceVoice(
            node: AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                for buffer in abl {
                    guard let data = buffer.mData else { continue }
                    let samples = data.assumingMemoryBound(to: Float.self)
                    for i in 0..<Int(frameCount) {
                        samples[i] = Self.nextSample(state)
                    }
                }
                return noErr
            },
            state: state,
            volume: volume
        )
        engine.attach(voice.sourceNode)
        engine.connect(voice.sourceNode, to: engine.mainMixerNode, format: format)
        sources[id] = voice
    }

    // MARK: - DSP

    /// 生成单个采样：噪声基底 → 滤波 → LFO 幅度 → 爆裂叠加。
    private static func nextSample(_ s: GeneratorState) -> Float {
        let base: Float
        switch s.kind {
        case "white":
            base = Float.random(in: -1...1)
        case "brown":
            let w = Float.random(in: -1...1)
            s.brown = (s.brown + 0.02 * w) / 1.02
            base = s.brown * 3.5
        default: // pink（Paul Kellet 近似）
            let w = Float.random(in: -1...1)
            s.pink0 = 0.99765 * s.pink0 + w * 0.0990460
            s.pink1 = 0.96300 * s.pink1 + w * 0.2965164
            s.pink2 = 0.57000 * s.pink2 + w * 1.0526913
            base = (s.pink0 + s.pink1 + s.pink2 + w * 0.1848) * 0.28
        }

        // 一阶滤波
        let rc = 1.0 / (2 * Float.pi * max(40, s.cutoff))
        let a = rc / (rc + 1.0 / s.sampleRate)
        var filtered: Float
        switch s.filterType {
        case "highpass":
            s.b1 = a * (s.b1 + base - s.b0)
            s.b0 = base
            filtered = s.b1 - s.b0
        case "bandpass":
            s.b0 = a * (s.b0 + base - s.b0)
            s.b1 = 0.02 * (s.b1 + s.b0 - s.b1)
            filtered = s.b0 - s.b1
        default: // lowpass
            s.b0 = s.b0 + a * (base - s.b0)
            filtered = s.b0
        }

        // LFO 缓慢起伏：depth 越大越像海浪涨落
        s.phase += 2 * Float.pi * s.lfoFreq / s.sampleRate
        if s.phase > 2 * Float.pi { s.phase -= 2 * Float.pi }
        let lfo = 1.0 - s.lfoDepth * 0.5 * (1 - cos(s.phase))
        var out = filtered * lfo

        // 随机爆裂（雨滴 / 柴火）
        if s.cracklePerSec > 0 {
            s.crackleCountdown -= 1.0 / s.sampleRate
            if s.crackleCountdown <= 0 {
                s.crackleCountdown = 1.0 / max(0.5, s.cracklePerSec) * Float.random(in: 0.5...1.5)
                s.crackleEnv = Float.random(in: 0.3...1.0)
            }
            s.crackleEnv *= 0.985
            out += (Float.random(in: -1...1)) * s.crackleEnv * 0.35
        }

        return max(-1, min(1, out * 2.2))
    }
}
