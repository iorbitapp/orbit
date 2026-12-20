import SwiftUI

/// 「开启专注」配置页：两步流程（配置 -> 规则确认），iOS 采用计时模式。
struct SetupScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onStart: () -> Void
    let onBack: (() -> Void)?
    /// 光子不足时跳转充值页（为主屏导航栈注入）
    let onRecharge: (() -> Void)?

    @State private var step = 0
    @State private var mode = "light"
    @State private var durationMin = 30
    @State private var durationTouched = false
    @State private var intentInput = ""
    @State private var punishmentEnabled = true
    @State private var acknowledged = false
    @State private var starting = false

    init(vm: OrbitViewModel, onStart: @escaping () -> Void, onBack: (() -> Void)? = nil,
         onRecharge: (() -> Void)? = nil) {
        self.vm = vm
        self.onStart = onStart
        self.onBack = onBack
        self.onRecharge = onRecharge
    }

    // MARK: - 派生状态

    private var recommendedMinutes: Int {
        let value = vm.experiments["focus_onboarding"]?.recommendedMinutes ?? 30
        return [15, 30, 45, 60].contains(value) ? value : 30
    }

    /// 服务端按分钟计费：100 光子 / 10 分钟 = 10 光子 / 分钟；不足 1 分钟按 1 分钟计。
    private var photonsPerMinute: Int {
        max(1, vm.rule?.config.photonsPerMinute ?? 10)
    }

    private var hold: Int {
        durationMin * photonsPerMinute
    }

    private var availablePhotons: Int { vm.account?.available ?? 0 }

    private var insufficient: Bool { availablePhotons < hold }

    private var modeLabel: String {
        mode == "light" ? "轻度自控" : "中度自控"
    }

    /// 计时模式下 appRules 仅作为「专注意图」标签使用（whitelisted = false）。
    private var intents: [AppRule] {
        vm.appRules.filter { !$0.whitelisted }
    }

    private var sessionTitle: String {
        let labels = intents.map(\.label)
        return labels.isEmpty ? "专注" : labels.joined(separator: "、")
    }

    // MARK: - 动作

    private func applyRecommendationIfNeeded() {
        guard !durationTouched else { return }
        let next = recommendedMinutes
        if durationMin != next { durationMin = next }
    }

    private func addIntent() {
        let label = intentInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        vm.addRule(label: label, whitelisted: false)
        intentInput = ""
    }

    private func start() {
        guard !starting, !vm.busy, acknowledged else { return }
        starting = true
        // 「违规扣除」开关真正生效：关闭时只提示中断、不上传事件
        vm.focusMonitor.punishmentEnabled = punishmentEnabled
        Task { @MainActor in
            let ok = await vm.startSession(
                mode: mode,
                durationMin: durationMin,
                hold: hold,
                title: sessionTitle
            )
            starting = false
            if ok { onStart() }
        }
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(
                        title: step == 0 ? "开启专注" : "规则确认",
                        subtitle: step == 0 ? "先设定这段时间的边界" : "开始前，请确认全部规则",
                        onBack: onBack
                    )

                    VStack(alignment: .leading, spacing: 16) {
                        if step == 0 {
                            configStep
                        } else {
                            confirmStep
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .onAppear {
            punishmentEnabled = vm.focusMonitor.punishmentEnabled
            applyRecommendationIfNeeded()
            Task { await vm.refreshAccount() }
        }
        .onReceive(vm.$experiments) { _ in applyRecommendationIfNeeded() }
    }

    // MARK: - Step 0

    @ViewBuilder
    private var configStep: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("模式")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    ChoiceChip(text: "轻度自控", selected: mode == "light") {
                        mode = "light"
                    }
                    ChoiceChip(text: "中度自控", selected: mode == "medium") {
                        mode = "medium"
                    }
                }
            }
        }

        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("时长")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                    Spacer()
                    Text("\(durationMin) 分钟 · 最长 60 分钟")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OrbitTheme.accent)
                }
                Slider(
                    value: Binding(
                        get: { Double(durationMin) },
                        set: { raw in
                            durationTouched = true
                            durationMin = min(60, max(1, Int(raw.rounded())))
                        }
                    ),
                    in: 1...60,
                    step: 1
                )
                .accentColor(OrbitTheme.mint)
                HStack {
                    Text("1 分钟")
                    Spacer()
                    Text("60 分钟")
                }
                .font(.system(size: 10))
                .foregroundStyle(OrbitTheme.subInk)
                Text("拖动横线自定义时长，预扣随分钟数实时变化")
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
            }
        }

        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("本次预扣")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                    Spacer()
                    Text("\(hold) 光子")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(insufficient ? OrbitTheme.errorText : OrbitTheme.accent)
                }
                Text("计费 \(photonsPerMinute * 10) 光子 / 10 分钟（\(photonsPerMinute) 光子 / 分钟），\(durationMin) 分钟预扣 \(hold) 光子；当前可用 \(availablePhotons) 光子。")
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)

                if insufficient {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(OrbitTheme.errorText)
                        Text("光子不足，还差 \(hold - availablePhotons) 光子，请先充值后再开始。")
                            .font(.system(size: 12))
                            .foregroundStyle(OrbitTheme.errorText)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let onRecharge {
                            Button("去充值") { onRecharge() }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(OrbitTheme.accent)
                        }
                    }
                }
            }
        }

        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("专注意图")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                Text("写下这段时间想完成的事，作为本次专注的意图标签。")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitTheme.subInk)

                HStack(spacing: 8) {
                    TextField("例如：完成方案初稿", text: $intentInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 14))
                    Button {
                        addIntent()
                    } label: {
                        Text("添加")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OrbitTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(intentInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if intents.isEmpty {
                    Text("至少添加一个意图标签后再开始。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(intents) { rule in
                            HStack(spacing: 4) {
                                Text(rule.label)
                                    .font(.system(size: 13))
                                    .foregroundStyle(OrbitTheme.accent)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button {
                                    vm.removeRule(rule)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(OrbitTheme.subInk)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(OrbitTheme.primaryContainer.opacity(0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
        }

        GlassCard(padding: 16) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(OrbitTheme.mintText)
                Text("iOS 版不读取具体应用使用记录，但会检测离开 App：切到其它应用记为中断；仅回到主屏且没有其它操作时不算退出。锁屏/息屏不影响计时，专注状态会显示在灵动岛。")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        GlassCard(padding: 16) {
            Toggle(isOn: $punishmentEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("违规扣除")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                    Text("开启后，检测到离开 App 会上传中断事件并在结算时按规则扣除；关闭则只提示、不扣光子。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(OrbitTheme.accent)
        }

        PrimaryButton(text: "下一步", enabled: !intents.isEmpty) {
            step = 1
        }
    }

    // MARK: - Step 1

    @ViewBuilder
    private var confirmStep: some View {
        GlassCard(padding: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("本次规则")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                ruleLine("模式", modeLabel)
                ruleLine("时长", "\(durationMin) 分钟")
                ruleLine("计费标准", "\(photonsPerMinute) 光子 / 分钟（100 光子 / 10 分钟）")
                ruleLine("封存光子", "\(hold) 光子（启动时从可用余额预扣，可用 \(availablePhotons)）")
                ruleLine("专注意图", sessionTitle)
                ruleLine(
                    "违规扣除",
                    punishmentEnabled ? "离开 App 记为中断，结算时按规则扣除" : "已关闭（仅提示，不扣除）"
                )
                ruleLine("保护规则", "权限失效、系统异常等情形按保护结算，不按违规处理")
                ruleLine("申诉说明", "结果页可对扣除提交申诉，复核期间不重复扣除")
                ruleLine("规则版本", vm.rule?.ruleVersion ?? "rv-default")

                Text("扣减合计不会超过本次封存额度；离开 App 的中断事件会一并计入结算。")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }

        Button {
            acknowledged.toggle()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: acknowledged ? "checkmark.square.fill" : "square")
                    .font(.system(size: 19))
                    .foregroundStyle(acknowledged ? OrbitTheme.accent : OrbitTheme.outline)
                Text("我已了解封存、扣除、上限、保护与申诉规则")
                    .font(.system(size: 14))
                    .foregroundStyle(OrbitTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        PrimaryButton(
            text: starting || vm.busy ? "启动中…" : "开始专注",
            enabled: acknowledged && !starting && !vm.busy
        ) {
            start()
        }

        GhostButton(text: "返回修改") {
            step = 0
        }
    }

    private func ruleLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(OrbitTheme.subInk)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 14))
                .foregroundStyle(OrbitTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 选择 chip

private struct ChoiceChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? OrbitTheme.onBrand : OrbitTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 38)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected ? OrbitTheme.indigo : OrbitTheme.surfaceVariant)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(selected ? Color.clear : OrbitTheme.outline.opacity(0.6), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}
