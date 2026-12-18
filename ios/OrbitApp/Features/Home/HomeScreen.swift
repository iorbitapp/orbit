import SwiftUI
import Foundation

/// 「今日」主页：光子余额、今日进度、进行中的会话与个性化建议。
struct HomeScreen: View {
    @ObservedObject var vm: OrbitViewModel

    let onStartFocus: () -> Void
    let onOpenFocus: () -> Void
    let onViewRecords: () -> Void
    let onOpenRelax: () -> Void

    init(
        vm: OrbitViewModel,
        onStartFocus: @escaping () -> Void,
        onOpenFocus: @escaping () -> Void,
        onViewRecords: @escaping () -> Void,
        onOpenRelax: @escaping () -> Void
    ) {
        self.vm = vm
        self.onStartFocus = onStartFocus
        self.onOpenFocus = onOpenFocus
        self.onViewRecords = onViewRecords
        self.onOpenRelax = onOpenRelax
    }

    // MARK: - 日期与统计

    private static let isoDay: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter
    }()

    private func dayDate(from value: String) -> Date? {
        let day = value.count >= 10 ? String(value.prefix(10)) : value
        return Self.isoDay.date(from: day)
    }

    private var todayRecords: [DailyRecordDto] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return vm.records.filter { record in
            guard let date = dayDate(from: record.date) else { return false }
            return calendar.isDate(date, inSameDayAs: today)
        }
    }

    private var todayFocusMinutes: Int {
        todayRecords.reduce(0) { $0 + $1.focusDurationSec } / 60
    }

    private var todayDeductedPhotons: Int {
        todayRecords.reduce(0) { $0 + $1.deductedPhotons }
    }

    private var completionRateText: String {
        let rate = vm.insights?.summary.completionRate ?? 0
        return "\(Int(rate * 100))%"
    }

    private var adviceText: String {
        guard let insights = vm.insights, insights.summary.totalSessions > 0 else {
            return "还没有专注记录。先完成一次 15 分钟的小目标，让今天有个好的开始。"
        }
        if insights.summary.completionRate < 0.5 {
            return "最近完成率只有 \(completionRateText)。先完成一次 15 分钟的小目标，把节奏找回来。"
        }
        if insights.streakDays == 0 {
            return "今天完成一次专注，就能重新点亮连续天数。"
        }
        if let hour = insights.bestFocusHours.max(by: { $0.focusDurationSec < $1.focusDurationSec })?.hour {
            return "你通常在 \(String(format: "%02d:00", hour)) 前后更专注，把重要任务安排在这个时段吧。"
        }
        return "保持现在的节奏，每一次按时停下都在积累信任。"
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        ScreenHeader(title: "知止", subtitle: "懂停止，才走得远")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        StatusPill(
                            text: vm.online ? "已连接" : "离线",
                            color: vm.online ? OrbitTheme.mintText : OrbitTheme.amberText
                        )
                        .padding(.trailing, 20)
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        photonCard

                        if vm.activeSession != nil {
                            continueCard
                        }

                        PrimaryButton(text: "开启专注") {
                            onStartFocus()
                        }

                        relaxEntryCard

                        adviceCard

                        GhostButton(text: "查看记录") {
                            onViewRecords()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .task { await vm.refresh() }
    }

    // MARK: - 卡片

    private var photonCard: some View {
        GlassCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Text("光子账户")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    statColumn(
                        title: "可用光子",
                        value: "\(vm.account?.available ?? 0)",
                        unit: "光子",
                        color: OrbitTheme.accent
                    )
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 34)
                    statColumn(
                        title: "今日专注",
                        value: "\(todayFocusMinutes)",
                        unit: "分钟",
                        color: OrbitTheme.mintText
                    )
                    Rectangle().fill(OrbitTheme.outline).frame(width: 1, height: 34)
                    statColumn(
                        title: "今日扣除",
                        value: "\(todayDeductedPhotons)",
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

    private var continueCard: some View {
        Button { onOpenFocus() } label: {
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(.system(size: 22, weight: .semibold))
                VStack(alignment: .leading, spacing: 3) {
                    Text("继续专注")
                        .font(.system(size: 16, weight: .semibold))
                    Text(vm.activeSession?.title ?? "有一段专注正在进行")
                        .font(.system(size: 12))
                        .opacity(0.85)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(OrbitTheme.onBrand)
            .padding(16)
            .background(
                LinearGradient(
                    colors: [OrbitTheme.indigo, OrbitTheme.indigo.opacity(0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: OrbitTheme.indigo.opacity(0.22), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    private var relaxEntryCard: some View {
        Button { onOpenRelax() } label: {
            HStack(spacing: 12) {
                Image(systemName: "wind")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(OrbitTheme.mintText)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(OrbitTheme.mint.opacity(0.16)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("呼吸放松")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                    Text("4-7-8、箱式呼吸 · 自然白噪声")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitTheme.subInk)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(OrbitTheme.subInk)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(OrbitTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(OrbitTheme.cardBorder, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private var adviceCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(OrbitTheme.accent)
                    Text("今日建议")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                }
                Text(adviceText)
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitTheme.subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
