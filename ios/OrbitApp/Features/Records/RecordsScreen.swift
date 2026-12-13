import SwiftUI
import Foundation

/// 「记录」页：专注概览、近 7 日明细、高效时段与环比趋势。
struct RecordsScreen: View {
    @ObservedObject var vm: OrbitViewModel

    // MARK: - 派生数据

    private static let isoDay: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }()

    private func dayDate(from value: String) -> Date? {
        let day = value.count >= 10 ? String(value.prefix(10)) : value
        return Self.isoDay.date(from: day)
    }

    private func dateLabel(_ value: String) -> String {
        guard let date = dayDate(from: value) else { return value }
        return Self.shortDateFormatter.string(from: date)
    }

    private var recentRecords: [DailyRecordDto] {
        Array(
            vm.records
                .sorted { left, right in
                    let l = dayDate(from: left.date) ?? Date.distantPast
                    let r = dayDate(from: right.date) ?? Date.distantPast
                    return l > r
                }
                .prefix(7)
        )
    }

    private var maxFocusMinutes: Int {
        recentRecords.map { $0.focusDurationSec / 60 }.max() ?? 0
    }

    private var bestHoursText: String {
        (vm.insights?.bestFocusHours ?? [])
            .prefix(5)
            .map { String(format: "%02d:00", $0.hour) }
            .joined(separator: "、")
    }

    // MARK: - 页面

    var body: some View {
        OrbitBackground {
            ScrollView {
                VStack(spacing: 0) {
                    ScreenHeader(title: "记录", subtitle: "每一次停下都有迹可循")

                    VStack(alignment: .leading, spacing: 16) {
                        overviewCard
                        recentCard
                        bestHoursCard
                        trendCard
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
                }
            }
        }
        .task { await vm.refresh() }
    }

    // MARK: - 专注概览

    private var overviewCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                Text("专注概览")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if let insights = vm.insights {
                    let summary = insights.summary

                    HStack(spacing: 10) {
                        StatTile(title: "总会话数", value: "\(summary.totalSessions)", tint: OrbitTheme.accent)
                        StatTile(
                            title: "完成率",
                            value: "\(Int(summary.completionRate * 100))%",
                            tint: OrbitTheme.mintText
                        )
                    }
                    HStack(spacing: 10) {
                        StatTile(
                            title: "累计专注时长",
                            value: "\(summary.focusDurationSec / 60) 分钟",
                            tint: OrbitTheme.accent
                        )
                        StatTile(
                            title: "净扣除光子",
                            value: "\(summary.netDeductedPhotons)",
                            tint: OrbitTheme.amberText
                        )
                    }
                    StatTile(title: "连续天数", value: "\(insights.streakDays) 天", tint: OrbitTheme.mintText)
                } else {
                    Text("暂无统计数据，完成任务后自动生成。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - 近 7 日

    private var recentCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text("近 7 日")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if recentRecords.isEmpty {
                    Text("暂无每日记录，完成一次专注后这里会出现每天的进展。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(recentRecords, id: \.date) { record in
                        recordRow(record)
                    }
                }
            }
        }
    }

    private func recordRow(_ record: DailyRecordDto) -> some View {
        let focusMinutes = record.focusDurationSec / 60
        let ratio: CGFloat = maxFocusMinutes > 0
            ? CGFloat(focusMinutes) / CGFloat(maxFocusMinutes)
            : 0

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(dateLabel(record.date))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(OrbitTheme.ink)
                Spacer(minLength: 4)
                Text("\(focusMinutes) 分钟")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OrbitTheme.accent)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(OrbitTheme.surfaceVariant)
                    Capsule()
                        .fill(OrbitTheme.indigo)
                        .frame(width: geo.size.width * min(1, max(0, ratio)))
                }
            }
            .frame(height: 8)

            HStack(spacing: 8) {
                Text("完成 \(record.completed) · 保护 \(record.protected)")
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitTheme.subInk)
                Spacer(minLength: 4)
                Text(record.deductedPhotons > 0 ? "扣除 \(record.deductedPhotons) 光子" : "无扣除")
                    .font(.system(size: 12))
                    .foregroundStyle(record.deductedPhotons > 0 ? OrbitTheme.amberText : OrbitTheme.mintText)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 最佳专注时段

    private var bestHoursCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("最佳专注时段")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if bestHoursText.isEmpty {
                    Text("数据不足，完成几次专注后即可看到高效时段。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    Text(bestHoursText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(OrbitTheme.accent)
                    Text("这些时段的累计专注时长最高，适合安排重要任务。")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitTheme.subInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - 洞察趋势

    private var trendCard: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("洞察趋势")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)

                if let change = vm.insights?.trend.focusChangePct {
                    HStack(spacing: 6) {
                        Image(systemName: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.system(size: 15, weight: .semibold))
                        Text("\(change >= 0 ? "+" : "")\(String(format: "%.1f", change))%")
                            .font(.system(size: 20, weight: .semibold))
                    }
                    .foregroundStyle(change >= 0 ? OrbitTheme.mintText : OrbitTheme.amberText)

                    Text("较上一周期的专注时长变化")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitTheme.subInk)
                } else {
                    Text("上一周期暂无可比数据，继续专注即可生成趋势。")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitTheme.subInk)
                }
            }
        }
    }
}

// MARK: - 统计小格

private struct StatTile: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(OrbitTheme.subInk)
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(OrbitTheme.surfaceVariant.opacity(0.8))
        )
    }
}
