import AVFoundation
import Foundation
import UIKit

/// 呼吸阶段的提示音与震动类型。每种阶段使用不同的音高走向与触感强度，
/// 让用户在闭眼练习时也能仅凭声音/震动感知当前处于吸气、屏息还是呼气。
enum RelaxCue: String {
    case inhale
    case hold
    case exhale
    case holdAfter

    /// 提示音起始频率（Hz）
    var startHz: Double {
        switch self {
        case .inhale: return 420
        case .hold: return 260
        case .exhale: return 620
        case .holdAfter: return 320
        }
    }

    /// 提示音结束频率（Hz）；吸气上扬、呼气下沉、屏息保持低频
    var endHz: Double {
        switch self {
        case .inhale: return 660
        case .hold: return 240
        case .exhale: return 330
        case .holdAfter: return 300
        }
    }

    var durationSec: Double {
        switch self {
        case .inhale: return 0.36
        case .hold: return 0.42
        case .exhale: return 0.44
        case .holdAfter: return 0.20
        }
    }

    var intensity: Double {
        switch self {
        case .inhale: return 0.42
        case .hold: return 0.34
        case .exhale: return 0.40
        case .holdAfter: return 0.26
        }
    }
}

/// 白噪声实时合成引擎：不依赖任何音频素材，按服务端下发的合成参数生成
/// 微风 / 海浪 / 细雨 / 溪流 / 篝火，支持最多 3 路叠加混音与独立音量。
///
/// 实现：AVAudioSourceNode 逐采样生成噪声基底（white/pink/brown），
/// 一阶低通/高通/带通滤波塑造音色，LFO 做缓慢起伏（海浪潮汐感），
/// 可选 crackle 每秒随机爆裂（雨滴 / 柴火噼啪）。同时负责呼吸阶段的
/// 提示音（AVAudioPlayerNode 合成短 PCM）与触感反馈（UIFeedbackGenerator）。
@MainActor
final class RelaxAudioEngine {
    static let shared = RelaxAudioEngine()

    private let engine = AVAudioEngine()
    private var sources: [String: SourceVoice] = [:]
    private var isRunning = false

    private var cuePlayer: AVAudioPlayerNode?
    private var cueFormat: AVAudioFormat?
    private var cueBuffers: [RelaxCue: AVAudioPCMBuffer] = [:]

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
            self.state.targetVolume = volume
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
        var volume: Float = 0
        var targetVolume: Float = 0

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

        // 关键：显式声明播放类别，否则默认 soloAmbient 会被静音键/系统低音量吞掉，
        // 表现就是「白噪声开关打开了但没有声音」。
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playback,
            mode: .default,
            options: [.mixWithOthers, .allowBluetooth]
        )
        try? session.setActive(true, options: [])

        let outputFormat = engine.outputNode.outputFormat(forBus: 0)
        let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100
        let channels = max(1, outputFormat.channelCount)

        if cuePlayer == nil {
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)
                ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            cuePlayer = player
            cueFormat = format
        }

        // 先把输出接好再启动，source node 在 setMix 时按需插入
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: nil)
        do {
            try engine.prepare()
            try engine.start()
            cuePlayer?.play()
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
                voice.state.targetVolume = volume
            } else if let noise = config.noises.first(where: { $0.id == id }) {
                addVoice(id: id, noise: noise, volume: volume)
            }
        }
    }

    /// 呼吸阶段切换时调用：播放该阶段专属提示音并触发对应强度震动。
    func playCue(_ cue: RelaxCue) {
        ensureStarted()
        guard isRunning, let player = cuePlayer, let format = cueFormat else { triggerHaptic(cue); return }
        if cueBuffers[cue] == nil {
            cueBuffers[cue] = makeCueBuffer(cue, format: format)
        }
        if let buffer = cueBuffers[cue] {
            player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        }
        triggerHaptic(cue)
    }

    func stop() {
        for id in Array(sources.keys) { removeVoice(id: id) }
        cuePlayer?.stop()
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
                        // 平滑逼近目标音量，避免推滑块时爆音；此前未乘音量导致推子无效。
                        if abs(state.volume - state.targetVolume) > 0.001 {
                            state.volume += (state.targetVolume - state.volume) * 0.002
                        } else {
                            state.volume = state.targetVolume
                        }
                        samples[i] = Self.nextSample(state) * state.volume
                    }
                }
                return noErr
            },
            state: state,
            volume: 0
        )
        voice.state.targetVolume = volume
        engine.attach(voice.sourceNode)
        engine.connect(voice.sourceNode, to: engine.mainMixerNode, format: format)
        sources[id] = voice
    }

    // MARK: - 阶段提示音 / 震动

    private func makeCueBuffer(_ cue: RelaxCue, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let sampleRate = format.sampleRate > 0 ? format.sampleRate : 44100
        let frames = Int(sampleRate * cue.durationSec)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        guard let channels = buffer.floatChannelData else { return buffer }

        for c in 0..<Int(format.channelCount) {
            let data = channels[c]
            for i in 0..<frames {
                let t = Double(i) / sampleRate
                let progress = min(1, t / cue.durationSec)
                let freq = cue.startHz + (cue.endHz - cue.startHz) * progress
                let attack = min(1, t / 0.018)
                let decay = pow(max(0, 1 - progress), 1.7)
                let wave = sin(2 * Double.pi * freq * t) + 0.22 * sin(4 * Double.pi * freq * t)
                data[i] = Float(wave * attack * decay * cue.intensity * 0.5)
            }
        }
        return buffer
    }

    private func triggerHaptic(_ cue: RelaxCue) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch cue {
        case .inhale: style = .soft
        case .hold: style = .medium
        case .exhale: style = .light
        case .holdAfter: style = .soft
        }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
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
