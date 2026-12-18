import ActivityKit
import SwiftUI
import WidgetKit

@main
struct OrbitFocusWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            // 锁屏 / 通知中心横幅
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(context.attributes.sessionId.isEmpty ? "知止 Orbit" : "知止 Orbit",
                          systemImage: "bolt.fill")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Text(context.state.phaseLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Text(context.state.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    Text(context.state.endAt, style: .timer)
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("预扣 \(context.state.hold) 光子")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                    if context.state.interruptions > 0 {
                        Text("中断 \(context.state.interruptions)")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.12, green: 0.24, blue: 0.52, opacity: 0.92))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "orbit://focus"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "bolt.fill")
                        .foregroundStyle(.yellow)
                        .font(.title2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.endAt, style: .timer)
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(context.state.title)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.state.phaseLabel)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.phase == "away"
                         ? "正在检测离开 · 返回 Orbit 可撤销"
                         : "预扣 \(context.state.hold) 光子 · 回到主屏不算退出")
                        .font(.caption)
                        .foregroundStyle(context.state.phase == "away" ? .orange : .white.opacity(0.85))
                }
            } compactLeading: {
                Image(systemName: "bolt.fill").foregroundStyle(.yellow)
            } compactTrailing: {
                Text(context.state.endAt, style: .timer)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(minWidth: 44)
            } minimal: {
                Image(systemName: context.state.phase == "focusing" ? "bolt.fill" : "bolt.horizontal.fill")
                    .foregroundStyle(.yellow)
            }
            .keylineTint(.yellow)
            .widgetURL(URL(string: "orbit://focus"))
        }
    }
}
