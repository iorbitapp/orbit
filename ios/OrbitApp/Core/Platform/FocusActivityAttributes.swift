import Foundation
import ActivityKit

/// 灵动岛 / 锁屏 Live Activity 的共享模型：主 App 与 Widget 扩展同时编译此文件。
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var endAt: Date
        var hold: Int
        var interruptions: Int
        /// focusing / away / interrupted
        var phase: String

        var phaseLabel: String {
            switch phase {
            case "away": return "暂离宽限中"
            case "interrupted": return "已记录中断"
            default: return "专注中"
            }
        }
    }

    var sessionId: String
}
