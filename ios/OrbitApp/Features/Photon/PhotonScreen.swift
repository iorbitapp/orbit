import SwiftUI
import Foundation

/// 「光子」页：光子账户余额与近期流水。
struct PhotonScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onRecharge: () -> Void

    init(vm: OrbitViewModel, onRecharge: @escaping () -> Void) {
        self.vm = vm
        self.onRecharge = onRecharge
    }

    // MARK: - 格式化

    private static let displayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private func timeLabel(_ value: String) -> String {
        if let date = Self.isoFormatter.date(from: value) {
            return Self.displayFormatter.string(from: date)
        }
        var fallback = ISO8601DateFormatter()
        fallback.formatOptions = [.withInternetDateTime]
        if let date = fallback.date(from: value) {
            return Self.displayFormatter.string(from: date)
        }
        return value
    }

    private func typeLabel(_ type: String) -> String {
        switch type {
        case "TASK_HOLD": return "封存"
        case "TASK_RELEASE": return "返还"
        case "VIOLATION_DEDUCT": return "违规扣除"
        case "TASK_EXIT_DEDUCT": return "提前结束扣除"
        case "CORRECTION_CREDIT": return "申诉返还"
        case "REWARD_CREDIT": return "赠送 / 奖励"
        case "RECHARGE_CREDIT": return "充值"
        case "MEMBER_MONTHLY_GRANT": return "会员月度赠送"
        default: return type
        }
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "光子", subtitle: "每一次克制都在积累")

                    VStack(alignment: .leading, spacing: 16) {
                        balanceCard
                        ledgerCard
                        PrimaryButton(text: "充值光子") {
                            onRecharge()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .task { await vm.refreshAccount() }
    }

    // MARK: - 余额大卡片

    private var balanceCard: some View {
        GlassCard(padding: 18) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text("光子账户")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                    Spacer(minLength: 4)
                    StatusPill(text: vm.account == nil ? "加载中" : "已同步", color: OrbitTheme.mintText)
                }

                if let account = vm.account {
                    Text(account.plan == "pro"
                         ? "会员 · 每月赠送 \(account.monthlyPhotons) 光子（\(account.monthlyPeriod ?? "")），仍可充值"
                         : "免费用户 · 注册赠送 \(vm.rule?.config.initialPhotons ?? 500) 光子，可充值升级会员")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    statColumn(
                        title: "可用光子",
                        value: "\(vm.account?.available ?? 0)",
                        unit: "光子",
                        color: OrbitTheme.accent
                    )
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 34)
                    statColumn(
                        title: "累计获得",
                        value: "\(vm.account?.totalEarned ?? 0)",
                        unit: "光子",
                        color: OrbitTheme.mintText
                    )
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 34)
                    statColumn(
                        title: "累计扣除",
                        value: "\(vm.account?.totalDeducted ?? 0)",
                        unit: "光子",
                        color: OrbitTheme.amberText
                    )
                }
            }
        }
    }

    private func statColumn(title: String, value: String, unit: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(OrbitTheme.subInk)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    // MARK: - 近期流水

    private var ledgerCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("近期流水")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if vm.ledger.isEmpty {
                    Text("暂无流水记录。完成专注或充值后，光子变动会记录在这里。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(Array(vm.ledger.prefix(30)), id: \.ledgerId) { item in
                        ledgerRow(item)
                    }
                }
            }
        }
    }

    private func ledgerRow(_ item: LedgerItemDto) -> some View {
        let isGain = item.amount >= 0
        let tint = isGain ? OrbitTheme.mintText : OrbitTheme.errorText

        return HStack(spacing: 10) {
            Image(systemName: isGain ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(tint)

            VStack(alignment: .leading, spacing: 3) {
                Text(typeLabel(item.type))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(OrbitTheme.ink)
                Text(timeLabel(item.createdAt))
                    .font(.system(size: 11))
                    .foregroundStyle(OrbitTheme.subInk)
            }

            Spacer(minLength: 4)

            Text("\(isGain ? "+" : "-")\(abs(item.amount))")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
        }
        .padding(.vertical, 5)
    }
}
