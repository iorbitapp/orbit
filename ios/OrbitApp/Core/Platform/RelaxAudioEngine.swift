import AVFoundation
import Foundation
import UIKit

/// 呼吸阶段的提示音与震动类型。提示音为柔和低音量的单频滑音，
/// 配合不同触感强度，让用户闭眼时也能感知吸气、屏息与呼气。
enum RelaxCue: String {
    case inhale
    case hold
    case exhale
    case holdAfter

    var startHz: Double {
        switch self {
        case .inhale: return 392
        case .hold: return 262
        case .exhale: return 494
        case .holdAfter: return 294
        }
    }

    var endHz: Double {
        switch self {
        case .inhale: return 523
        case .hold: return 247
        case .exhale: return 330
        case .holdAfter: return 277
        }
    }

    var durationSec: Double {
        switch self {
        case .inhale: return 0.42
        case .hold: return 0.40
        case .exhale: return 0.46
        case .holdAfter: return 0.24
        }
    }

    var intensity: Double {
        switch self {
        case .inhale: return 0.20
        case .hold: return 0.16
        case .exhale: return 0.19
        case .holdAfter: return 0.13
        }
    }
}

/// 自然声环境音引擎：播放内置的真实田野录音（CC0，SpritePilot Ambient Loops），
/// 22.05kHz / 16-bit 单声道无缝循环 PCM，支持最多 3 路叠加混音与独立音量。
/// 同时负责柔和的呼吸阶段提示音（AVAudioPlayerNode）与触感反馈。
@MainActor
final class RelaxAudioEngine {
    static let shared = RelaxAudioEngine()

    private static let pcmSampleRate: Double = 22050

    private let engine = AVAudioEngine()
    private var sources: [String: SourceVoice] = [:]
    private var isRunning = false

    private var cuePlayer: AVAudioPlayerNode?
    private var cueFormat: AVAudioFormat?
    private var cueBuffers: [RelaxCue: AVAudioPCMBuffer] = [:]

    private final class SourceVoice {
        var sourceNode: AVAudioSourceNode?
        let pcm: [Float]
        var cursor: Int = 0
        var volume: Float = 0
        var targetVolume: Float

        init(pcm: [Float], volume: Float) {
            self.pcm = pcm
            self.targetVolume = volume
        }
    }

    // MARK: - 生命周期

    func ensureStarted() {
        guard !isRunning else { return }

        // 显式声明播放类别，否则默认 soloAmbient 会被静音键/系统低音量吞掉。
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(
            .playback,
            mode: .default,
            options: [.mixWithOthers, .allowBluetooth]
        )
        try? session.setActive(true, options: [])

        if cuePlayer == nil {
            let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
            let sampleRate = rate > 0 ? rate : 44100
            let channels = max(1, engine.outputNode.outputFormat(forBus: 0).channelCount)
            let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)
                ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            cuePlayer = player
            cueFormat = format
        }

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

        for id in Array(sources.keys) where mix[id] == nil {
            removeVoice(id: id)
        }
        for (id, volume) in mix {
            if let voice = sources[id] {
                voice.targetVolume = volume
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
        if let node = voice.sourceNode { engine.detach(node) }
    }

    private func addVoice(id: String, noise: NoiseSourceDto, volume: Float) {
        guard let pcm = loadSamples(asset: noise.asset.isEmpty ? "\(id).pcm" : noise.asset),
              !pcm.isEmpty else {
            #if DEBUG
            NSLog("[Relax] missing ambience asset: \(noise.asset)")
            #endif
            return
        }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.pcmSampleRate, channels: 1)
            ?? AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1) else { return }
        let voice = SourceVoice(pcm: pcm, volume: volume)

        let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            let count = voice.pcm.count
            for buffer in abl {
                guard let data = buffer.mData, count > 0 else { continue }
                let samples = data.assumingMemoryBound(to: Float.self)
                for i in 0..<frames {
                    // 平滑逼近目标音量，避免推滑块时爆音
                    if abs(voice.volume - voice.targetVolume) > 0.0005 {
                        voice.volume += (voice.targetVolume - voice.volume) * 0.0015
                    } else {
                        voice.volume = voice.targetVolume
                    }
                    samples[i] = voice.pcm[voice.cursor] * voice.volume
                    voice.cursor += 1
                    if voice.cursor >= count { voice.cursor = 0 }
                }
            }
            return noErr
        }
        voice.sourceNode = node
        sources[id] = voice
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    /// 读取内置 16-bit 小端单声道 PCM 并归一化为 Float 采样。
    private func loadSamples(asset: String) -> [Float]? {
        let base = (asset as NSString).deletingPathExtension
        guard let url = Bundle.main.url(forResource: base, withExtension: "pcm", subdirectory: "Ambience"),
              let data = try? Data(contentsOf: url) else { return nil }
        var out: [Float] = []
        out.reserveCapacity(data.count / 2)
        var offset = 0
        while offset + 1 < data.count {
            let u = UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
            out.append(Float(Int16(bitPattern: u)) / 32768.0)
            offset += 2
        }
        return out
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
                // 线性滑音，避免突变产生刺耳谐波
                let freq = cue.startHz + (cue.endHz - cue.startHz) * progress
                let attack = min(1, t / 0.05)
                let decay = pow(max(0, 1 - progress), 1.4)
                data[i] = Float(sin(2 * Double.pi * freq * t) * attack * decay * cue.intensity)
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
}
