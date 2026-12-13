import SwiftUI

/// 「开启专注」配置页：两步流程（配置 -> 规则确认），iOS 采用计时模式。
struct SetupScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onStart: () -> Void
    let onBack: (() -> Void)?

    @State private var step = 0
    @State private var mode = "light"
    @State private var durationMin = 30
    @State private var durationTouched = false
    @State private var intentInput = ""
    @State private var punishmentEnabled = true
    @State private var acknowledged = false
    @State private var starting = false

    init(vm: OrbitViewModel, onStart: @escaping () -> Void, onBack: (() -> Void)? = nil) {
        self.vm = vm
        self.onStart = onStart
        self.onBack = onBack
    }

    // MARK: - 派生状态

    private var recommendedMinutes: Int {
        let value = vm.experiments["focus_onboarding"]?.recommendedMinutes ?? 30
        return [15, 30, 45, 60].contains(value) ? value : 30
    }

    private var hold: Int {
        vm.rule?.config.modes[mode]?.hold ?? (mode == "light" ? 100 : 300)
    }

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
                    ChoiceChip(text: "轻度 · 封存 100", selected: mode == "light") {
                        mode = "light"
                    }
                    ChoiceChip(text: "中度 · 封存 300", selected: mode == "medium") {
                        mode = "medium"
                    }
                }
            }
        }

        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("时长")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        ChoiceChip(text: "\(minutes) 分钟", selected: durationMin == minutes) {
                            durationTouched = true
                            durationMin = minutes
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
                Text("iOS 版不读取具体应用使用记录，但会检测离开 App：切到其它应用或回主屏即记为中断，按规则在结算时扣除；锁屏/息屏不影响计时。")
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
                ruleLine("封存光子", "\(hold) 光子（启动时从可用余额预扣）")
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
