import SwiftUI

/// 原生 TabView 使用的标签模型。
/// 底栏本体与 Liquid Glass 完全由 iOS 26+/27 的 TabView 绘制，不添加任何自定义背景或 blur。
struct LiquidGlassTab: Identifiable {
    let route: String
    let label: String
    /// HIG 建议 Tab 图标优先使用填充版 SF Symbols，系统会自动处理选中/未选中态与无障碍。
    let systemImage: String

    var id: String { route }
}

extension LiquidGlassTab {
    static let home = LiquidGlassTab(route: "home", label: "今日", systemImage: "sunrise.fill")
    static let records = LiquidGlassTab(route: "records", label: "记录", systemImage: "chart.bar.fill")
    static let photon = LiquidGlassTab(route: "photon", label: "光子", systemImage: "bolt.fill")
    static let profile = LiquidGlassTab(route: "profile", label: "我的", systemImage: "person.crop.circle.fill")

    static var defaultTabs: [LiquidGlassTab] {
        [.home, .records, .photon, .profile]
    }
}

/// 交给 `TabView.tabItem` 的标签。用 `Label` 让系统提取图标与文字，
/// 系统玻璃材质、选中形变与 Dynamic Type 全部走官方实现。
struct OrbitTabLabel: View {
    let tab: LiquidGlassTab

    var body: some View {
        Label(tab.label, systemImage: tab.systemImage)
    }
}
