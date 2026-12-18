import SwiftUI

/// 呼吸放松练习页：按服务端下发的节奏引导呼吸，可叠加自然白噪声，结束后上报练习记录。
/// 引导圆随「吸气→屏息→呼气→屏息」平滑缩放，阶段文字与倒计时同步；完全离线可运行。
struct RelaxScreen: View {
    let onBack: () -> Void

    private let api = OrbitAPI.shared
    private let audio = RelaxAudioEngine.shared

    /// 优先服务端配置，失败用内置兜底，保证离线可用
    @State private var config: RelaxConfigDto = .fallback
    @State private var selectedPatternId: String
    @State private var selectedTimerSec: Int
    @State private var mix: [String: Float] = [:]
    @State private var phase: Phase = .idle
    @State private var phaseRemaining: Int = 0
    @State private var cyclesDone: Int = 0
    @State private var elapsedSec: Int = 0
    @State private var isRunning = false
    @State private var showFinish = false
    @State private var stats: RelaxStatsDto? = nil
    @State private var notice: String? = nil

    private enum Phase {
        case idle, inhale, hold, exhale, holdAfter
        var label: String {
            switch self {
            case .idle: return "准备开始"
            case .inhale: return "吸气"
            case .hold: return "屏息"
            case .exhale: return "呼气"
            case .holdAfter: return "屏息"
            }
        }
        /// 引导圆目标缩放：吸气扩张、呼气收缩、屏息保持
        var scale: CGFloat {
            switch self {
            case .idle, .exhale, .holdAfter: return 0.72
            case .inhale, .hold: return 1.0
            }
        }
        /// 阶段提示音与震动类型
        var cue: RelaxCue {
            switch self {
            case .idle: return .holdAfter
            case .inhale: return .inhale
            case .hold: return .hold
            case .exhale: return .exhale
            case .holdAfter: return .holdAfter
            }
        }
    }

    private var pattern: BreathPatternDto? {
        config.patterns.first { $0.id == selectedPatternId } ?? config.patterns.first
    }

    /// 当前阶段时长（秒）
    private func phaseSeconds(_ p: Phase) -> Int {
        guard let pat = pattern else { return 4 }
        switch p {
        case .inhale: return pat.inhaleSec
        case .hold: return pat.holdSec
        case .exhale: return pat.exhaleSec
        case .holdAfter: return pat.holdAfterSec
        default: return 0
        }
    }

    private var timerStep: Int { max(1, config.timerStepSec) }
    private var timerMax: Int { max(timerStep, config.maxTimerSec) }

    private var totalProgress: Double {
        guard selectedTimerSec > 0 else { return 0 }
        return min(1, max(0, Double(elapsedSec) / Double(selectedTimerSec)))
    }

    private var phaseProgress: Double {
        let total = phaseSeconds(phase)
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(total - phaseRemaining) / Double(total)))
    }

    private func clockText(_ sec: Int) -> String {
        let s = max(0, sec)
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// 按当前阶段推进到下一阶段，跳过 0 秒阶段；一轮结束回到吸气并计数。
    private func advancePhase() {
        guard let pat = pattern else { return }
        switch phase {
        case .inhale:
            if pat.holdSec > 0 { setPhase(.hold) }
            else { setPhase(.exhale) }
        case .hold:
            setPhase(.exhale)
        case .exhale:
            if pat.holdAfterSec > 0 { setPhase(.holdAfter) }
            else { completeCycle() }
        case .holdAfter:
            completeCycle()
        default:
            break
        }
    }

    private func completeCycle() {
        cyclesDone += 1
        setPhase(.inhale)
    }

    private func setPhase(_ newPhase: Phase) {
        phase = newPhase
        phaseRemaining = phaseSeconds(newPhase)
        if isRunning {
            audio.playCue(newPhase.cue)
        }
    }

    init(onBack: @escaping () -> Void) {
        self.onBack = onBack
        let fallback = RelaxConfigDto.fallback
        _selectedPatternId = State(initialValue: fallback.patterns.first?.id ?? "478")
        _selectedTimerSec = State(initialValue: fallback.timerOptionsSec.first ?? 300)
    }

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    patternPicker
                    breathingCircle
                    timerPicker
                    noiseMixer
                    controls
                    if let stats { statsCard(stats) }
                    disclaimer
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
        }
        .navigationBarBackButtonHidden(true)
        .onAppear {
            Task {
                if let remote = try? await api.relaxConfig(), !remote.patterns.isEmpty {
                    config = remote
                    if !remote.patterns.contains(where: { $0.id == selectedPatternId }) {
                        selectedPatternId = remote.patterns.first?.id ?? selectedPatternId
                    }
                }
                await loadStats()
            }
        }
        .onDisappear { stopExercise(report: false) }
        .overlay(alignment: .top) {
            if let notice {
                ToastView(text: notice, color: OrbitTheme.mint)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.notice = nil }
                    }
            }
        }
        .alert("练习完成", isPresented: $showFinish) {
            Button("好的") { stopExercise(report: false) }
        } message: {
            Text("本次完成 \(cyclesDone) 轮呼吸，坚持得很好。")
        }
    }

    // MARK: - 页面区块

    private var header: some View {
        HStack(spacing: 10) {
            Button { onBack() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                    .frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("呼吸放松")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                Text("跟随节奏，慢慢呼吸")
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitTheme.subInk)
            }
            Spacer()
        }
    }

    private var patternPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("呼吸方式").font(.system(size: 14, weight: .semibold)).foregroundStyle(OrbitTheme.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(config.patterns) { p in
                        Button {
                            guard !isRunning else { return }
                            selectedPatternId = p.id
                        } label: {
                            Text(p.name)
                                .font(.system(size: 13, weight: selectedPatternId == p.id ? .semibold : .regular))
                                .foregroundStyle(selectedPatternId == p.id ? OrbitTheme.onBrand : OrbitTheme.subInk)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule().fill(selectedPatternId == p.id
                                                   ? OrbitTheme.indigo : OrbitTheme.surfaceVariant)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(isRunning)
                    }
                }
            }
            if let pat = pattern {
                Text(pat.description ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitTheme.subInk)
                Text("吸 \(pat.inhaleSec) · 屏 \(pat.holdSec) · 呼 \(pat.exhaleSec) · 每轮 \(pat.cycleSec) 秒")
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
            }
        }
    }

    private var breathingCircle: some View {
        ZStack {
            Circle()
                .stroke(OrbitTheme.outline, lineWidth: 1)
                .frame(width: 250, height: 250)
            Circle()
                .fill(OrbitTheme.mint.opacity(0.22))
                .frame(width: 220, height: 220)
                .scaleEffect(phase.scale)
                .animation(.easeInOut(duration: isRunning ? 1.0 : 0.3), value: phase)
            Circle()
                .fill(OrbitTheme.mint.opacity(0.4))
                .frame(width: 120, height: 120)
                .scaleEffect(phase.scale)
                .animation(.easeInOut(duration: isRunning ? 1.0 : 0.3), value: phase)
            VStack(spacing: 4) {
                Text(phase.label)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                if isRunning {
                    Text("\(phaseRemaining)")
                        .font(.system(size: 40, weight: .light))
                        .foregroundStyle(OrbitTheme.accent)
                        .monospacedDigit()
                } else {
                    Text("点击开始")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                }
            }
            if isRunning {
                ZStack(alignment: .leading) {
                    Capsule().fill(OrbitTheme.outline).frame(width: 150, height: 3)
                    Capsule().fill(OrbitTheme.mint)
                        .frame(width: 150 * phaseProgress, height: 3)
                        .animation(.linear(duration: 0.25), value: phaseProgress)
                }
                .padding(.top, 6)
            }
        }
        .frame(height: 270)
    }

    private var timerPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("练习时长").font(.system(size: 14, weight: .semibold)).foregroundStyle(OrbitTheme.ink)
                Spacer()
                Text("\(selectedTimerSec / 60) 分钟 · 最长 60 分钟")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OrbitTheme.accent)
            }
            if isRunning {
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(OrbitTheme.outline).frame(height: 8)
                            Capsule().fill(OrbitTheme.mint)
                                .frame(width: geo.size.width * totalProgress, height: 8)
                                .animation(.linear(duration: 0.25), value: totalProgress)
                        }
                    }
                    .frame(height: 8)
                    HStack {
                        Text("已进行 \(clockText(elapsedSec))")
                        Spacer()
                        Text("剩余 \(clockText(max(0, selectedTimerSec - elapsedSec)))")
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
                }
            } else {
                Slider(
                    value: Binding(
                        get: { Double(selectedTimerSec) },
                        set: { raw in
                            let stepped = Int(raw) / timerStep * timerStep
                            selectedTimerSec = min(timerMax, max(timerStep, stepped))
                        }
                    ),
                    in: Double(timerStep)...Double(timerMax),
                    step: Double(timerStep)
                )
                .accentColor(OrbitTheme.mint)
                HStack {
                    Text("1 分钟")
                    Spacer()
                    Text("60 分钟")
                }
                .font(.system(size: 10))
                .foregroundStyle(OrbitTheme.subInk)
                Text("拖动横线自定义时长，开始后可查看实时进度")
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
            }
        }
    }

    private var noiseMixer: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("自然白噪声（可叠加）")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(OrbitTheme.ink)
            ForEach(config.noises) { noise in
                NoiseRow(
                    noise: noise,
                    volume: Binding(
                        get: { mix[noise.id] ?? 0 },
                        set: { newVal in
                            if newVal > 0 {
                                if mix[noise.id] == nil && mix.count >= config.maxMix { return }
                                mix[noise.id] = newVal
                            } else {
                                mix.removeValue(forKey: noise.id)
                            }
                            applyMix()
                        }
                    )
                )
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            PrimaryButton(text: isRunning ? "暂停" : (elapsedSec > 0 ? "继续" : "开始练习")) {
                if isRunning { pauseExercise() } else { startExercise() }
            }
            if elapsedSec > 0 {
                GhostButton(text: "结束") { finishExercise() }
            }
        }
    }

    private func statsCard(_ s: RelaxStatsDto) -> some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("我的练习").font(.system(size: 14, weight: .semibold)).foregroundStyle(OrbitTheme.ink)
                HStack {
                    stat(title: "累计时长", value: "\(s.totalSec / 60) 分钟")
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 30)
                    stat(title: "练习次数", value: "\(s.totalSessions)")
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 30)
                    stat(title: "连续天数", value: "\(s.streakDays) 天")
                }
            }
        }
    }

    private func stat(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.system(size: 17, weight: .semibold)).foregroundStyle(OrbitTheme.accent)
            Text(title).font(.system(size: 11)).foregroundStyle(OrbitTheme.subInk)
        }
        .frame(maxWidth: .infinity)
    }

    private var disclaimer: some View {
        Text(config.disclaimer ?? "呼吸练习为放松辅助，如感不适请立即停止。")
            .font(.system(size: 11))
            .foregroundStyle(OrbitTheme.subInk)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }

    // MARK: - 逻辑

    private func applyMix() {
        audio.setMix(mix, config: config)
    }

    private func startExercise() {
        guard pattern != nil else { return }
        audio.ensureStarted()
        applyMix()
        isRunning = true
        if phase == .idle || elapsedSec == 0 { setPhase(.inhale) }
        tick()
    }

    private func pauseExercise() {
        isRunning = false
        audio.stop()
    }

    /// 每秒推进一次：阶段倒计时 → 阶段切换；时长到 → 自动完成。
    private func tick() {
        guard isRunning else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard self.isRunning else { return }
            self.elapsedSec += 1
            if self.elapsedSec >= self.selectedTimerSec {
                self.finishExercise()
                return
            }
            self.phaseRemaining -= 1
            if self.phaseRemaining <= 0 {
                self.advancePhase()
            }
            self.tick()
        }
    }

    private func finishExercise() {
        let wasRunning = isRunning
        stopExercise(report: true, wasRunning: wasRunning)
        showFinish = true
    }

    private func stopExercise(report: Bool, wasRunning: Bool = true) {
        isRunning = false
        audio.stop()
        guard report, let pat = pattern else { return }
        let req = RelaxSessionRequest(
            patternId: pat.id,
            noiseId: mix.keys.first,
            plannedSec: selectedTimerSec,
            actualSec: elapsedSec,
            cycles: cyclesDone,
            completed: elapsedSec >= selectedTimerSec,
            idempotencyKey: UUID().uuidString
        )
        Task {
            _ = try? await api.uploadRelaxSession(req)
            await loadStats()
        }
    }

    private func loadStats() async {
        stats = try? await api.relaxStats()
    }
}

/// 单行音源：名称 + 开关音量滑块
private struct NoiseRow: View {
    let noise: NoiseSourceDto
    @Binding var volume: Float

    private var enabled: Bool { volume > 0 }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                volume = enabled ? 0 : Float(noise.defaultVolume)
            } label: {
                Image(systemName: enabled ? "speaker.wave.2.fill" : "speaker.slash")
                    .font(.system(size: 16))
                    .foregroundStyle(enabled ? OrbitTheme.accent : OrbitTheme.subInk)
                    .frame(width: 24)
            }
            .buttonStyle(.plain)
            Text(noise.name)
                .font(.system(size: 13))
                .foregroundStyle(OrbitTheme.ink)
                .frame(width: 52, alignment: .leading)
            Slider(
                value: Binding(
                    get: { enabled ? volume : Float(noise.defaultVolume) },
                    set: { volume = $0 }
                ),
                in: 0.05...1
            )
            .disabled(!enabled)
            .accentColor(OrbitTheme.mint)
            Text(enabled ? "\(Int(volume * 100))%" : "关")
                .font(.system(size: 11))
                .foregroundStyle(OrbitTheme.subInk)
                .frame(width: 34, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(GlassCardShape())
    }
}

private struct GlassCardShape: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(OrbitTheme.cardFill)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(OrbitTheme.cardBorder, lineWidth: 0.8)
            )
    }
}

/// 简化版 Toast，避免依赖 OrbitApp 内的私有类型
private struct ToastView: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(OrbitTheme.toastText)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(color.opacity(0.92))
            .cornerRadius(20)
            .padding(.top, 44)
            .shadow(radius: 8)
    }
}
