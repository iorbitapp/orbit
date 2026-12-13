import SwiftUI

/// 「专注中」页面：纯计时模式，锁屏不影响；完成/提前结束由用户动作触发结算。
struct FocusScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let session: OrbitSession
    let onFinished: () -> Void

    /// 每 0.5 秒推进一次，倒计时只依赖 plannedEndAt，锁屏后回到前台会自动校准。
    @State private var now = Date()
    @State private var timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    /// 防止倒计时归零 / 手动结算 / 保护入口重复触发结算。
    @State private var isFinishing = false
    @State private var showExitDialog = false
    @State private var showProtectDialog = false
    @State private var protectReason = ""

    private var remainingSec: Int {
        max(0, Int(ceil(session.plannedEndAt.timeIntervalSince(now))))
    }

    private var countdown: String {
        let total = remainingSec
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return "\(hours):\(pad(minutes)):\(pad(seconds))"
        }
        return "\(pad(minutes)):\(pad(seconds))"
    }

    private func pad(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }

    private var modeLabel: String {
        session.mode == "light" ? "轻度自控" : "中度自控"
    }

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: session.title ?? "专注中", subtitle: "计时模式")

                    VStack(alignment: .leading, spacing: 16) {
                        VStack(spacing: 10) {
                            StatusPill(text: "计时中", color: OrbitTheme.mintText)
                            Text(countdown)
                                .font(.system(size: 62, weight: .light, design: .monospaced))
                                .foregroundStyle(OrbitTheme.ink)
                                .minimumScaleFactor(0.6)
                                .lineLimit(1)
                            Text(modeLabel)
                                .font(.system(size: 14))
                                .foregroundStyle(OrbitTheme.subInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)

                        GlassCard(padding: 18) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("已封存")
                                        .font(.system(size: 14))
                                        .foregroundStyle(OrbitTheme.subInk)
                                    Spacer(minLength: 8)
                                    Text("\(session.holdAmount) 光子")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(OrbitTheme.ink)
                                }

                                Divider()
                                    .background(OrbitTheme.outline)

                                Text("息屏/锁屏不会影响计时。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(OrbitTheme.subInk)
                                Text("本模式不读取应用使用记录，完成以倒计时为准。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(OrbitTheme.subInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        GhostButton(text: isFinishing ? "结算中…" : "提前结束") {
                            showExitDialog = true
                        }
                        .disabled(isFinishing)

                        Button {
                            if protectReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                protectReason = "设备或系统异常，无法继续专注"
                            }
                            showProtectDialog = true
                        } label: {
                            Text("无法继续 / 系统异常？申请保护")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(OrbitTheme.subInk)
                                .underline()
                        }
                        .buttonStyle(.plain)
                        .disabled(isFinishing)

                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 28)
                }
            }
        }
        .onAppear { now = Date() }
        .onReceive(timer) { now = $0 }
        .task {
            if remainingSec == 0 { settle(exitRequested: false) }
        }
        .onChange(of: remainingSec) { _, newValue in
            if newValue == 0 { settle(exitRequested: false) }
        }
        .alert("结束本次任务？", isPresented: $showExitDialog) {
            Button("确认结束", role: .destructive) {
                settle(exitRequested: true)
            }
            Button("继续专注", role: .cancel) {}
        } message: {
            Text("提前结束将立即结算：本次封存 \(session.holdAmount) 光子，未扣除部分按规则返还；是否额外扣除以当前规则为准。计时模式下没有应用事件扣除。")
        }
        .alert("申请保护结算", isPresented: $showProtectDialog) {
            TextField("请填写原因", text: $protectReason)
            Button("提交保护") {
                let reason = protectReason.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !reason.isEmpty else { return }
                protect(reason: reason)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("如设备异常、系统故障导致无法继续，请说明原因，保护结算不按违规处理。")
        }
    }

    // MARK: - 结算动作

    /// 倒计时归零：正常结算；提前结束：exitRequested = true。仅执行一次。
    private func settle(exitRequested: Bool) {
        guard !isFinishing else { return }
        isFinishing = true
        Task { @MainActor in
            _ = await vm.settleActive(exitRequested: exitRequested)
            onFinished()
        }
    }

    /// 无法继续 / 系统异常：保护结算，不上传任何应用事件。
    private func protect(reason: String) {
        guard !isFinishing else { return }
        isFinishing = true
        Task { @MainActor in
            await vm.protectActive(reason: reason)
            onFinished()
        }
    }
}
