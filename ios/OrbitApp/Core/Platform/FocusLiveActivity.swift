import ActivityKit
import Foundation

/// 专注状态的灵动岛展示。Live Activity 只依赖 ActivityKit，不需要特殊 entitlement；
/// 状态由 App 端更新，Widget 扩展仅负责渲染。
@MainActor
enum FocusLiveActivity {
    private static var activity: Activity<FocusActivityAttributes>?

    static func start(session: OrbitSession) {
        guard #available(iOS 16.1, *) else { return }
        end()
        let attributes = FocusActivityAttributes(sessionId: session.sessionId)
        let state = FocusActivityAttributes.ContentState(
            title: session.title ?? "专注",
            endAt: session.plannedEndAt,
            hold: session.holdAmount,
            interruptions: 0,
            phase: "focusing"
        )
        do {
            activity = try Activity.request(
                attributes: attributes,
                contentState: state,
                pushType: nil
            )
            #if DEBUG
            NSLog("[Orbit] LiveActivity started id=\(activity?.id ?? "nil")")
            #endif
        } catch {
            // 灵动岛不可用时不影响专注主流程
            activity = nil
            #if DEBUG
            NSLog("[Orbit] LiveActivity failed: \(error)")
            #endif
        }
    }

    static func update(phase: String, interruptions: Int? = nil, session: OrbitSession? = nil) {
        guard #available(iOS 16.1, *), let activity else { return }
        let state = FocusActivityAttributes.ContentState(
            title: session?.title ?? "专注",
            endAt: session?.plannedEndAt ?? Date().addingTimeInterval(1800),
            hold: session?.holdAmount ?? 0,
            interruptions: interruptions ?? 0,
            phase: phase
        )
        Task { try? await activity.update(using: state) }
    }

    static func end() {
        guard #available(iOS 16.1, *), let activity else { return }
        Task { try? await activity.end(nil, dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
