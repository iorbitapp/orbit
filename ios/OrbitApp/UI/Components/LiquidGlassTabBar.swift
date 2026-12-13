import SwiftUI

/// 悬浮半透明底栏的 Tab 模型。图标使用填充版 SF Symbols，与支付宝底栏的
/// 实心图标 + 蓝色选中光晕保持一致，同时保留系统无障碍与 Dynamic Type。
struct LiquidGlassTab: Identifiable {
    let route: String
    let label: String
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

/// 支付宝风格悬浮胶囊底栏。
///
/// 交互约定（与支付宝/系统 TabBar 一致）：
/// - 四个图标与文字**固定在各自位置**，按住拖动时绝不跟着手指移动。
/// - 按住胶囊左右拖动时，只有**蓝色高亮圆块**在图标之间连续跟手滑动；
///   图标/文字仅按高亮块当前覆盖的序号切换颜色。
/// - 松手时把高亮块吸附到最近图标并切换页面；点击图标直接切换。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    /// 蓝色高亮块的连续位置（0 .. count-1），与手指连续移动。
    @State private var highlightPos: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartPos: CGFloat = 0

    private var currentIndex: Int {
        tabs.firstIndex { $0.route == selection } ?? 0
    }

    /// 高亮块当前覆盖的 tab 序号，决定图标/文字颜色；页面只在松手或点击时切换。
    private var visualIndex: Int {
        Int(highlightPos.rounded())
    }

    var body: some View {
        GeometryReader { proxy in
            // tabRow 内部平分为 count 份：外层左右 16 + 内层左右 8 共 48
            let tabWidth = max(1, (proxy.size.width - 48) / CGFloat(tabs.count))

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                barContent(tabWidth: tabWidth)
                    .modifier(GlassCapsuleModifier())
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(OrbitTheme.glassBarStroke, lineWidth: 0.8)
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                if !isDragging {
                                    isDragging = true
                                    dragStartPos = highlightPos
                                }
                                // 只移动高亮块，图标位置固定不动
                                let raw = dragStartPos + value.translation.width / tabWidth
                                highlightPos = min(max(raw, 0), CGFloat(tabs.count - 1))
                            }
                            .onEnded { _ in
                                isDragging = false
                                let target = Int(highlightPos.rounded())
                                withAnimation(.smooth(duration: 0.25)) {
                                    highlightPos = CGFloat(target)
                                    if tabs.indices.contains(target),
                                       tabs[target].route != selection {
                                        selection = tabs[target].route
                                    }
                                }
                            }
                    )
            }
        }
        .frame(height: 88)
        .onAppear {
            #if DEBUG
            // 自动化截图用：预设高亮块到两个 Tab 中间，验证图标固定、高亮块跟手
            if let half = ProcessInfo.processInfo.environment["ORBIT_DEBUG_HALF"], half == "1" {
                highlightPos = 0.5
                return
            }
            #endif
            highlightPos = CGFloat(currentIndex)
        }
        .onChange(of: selection) { _, _ in
            guard !isDragging else { return }
            withAnimation(.smooth(duration: 0.25)) {
                highlightPos = CGFloat(currentIndex)
            }
        }
    }

    @ViewBuilder
    private func barContent(tabWidth: CGFloat) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) { tabRow(tabWidth: tabWidth) }
            } else {
                tabRow(tabWidth: tabWidth)
            }
        }
    }

    @ViewBuilder
    private func tabRow(tabWidth: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                    Button {
                        withAnimation(.smooth(duration: 0.25)) {
                            selection = tab.route
                            highlightPos = CGFloat(index)
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(
                                    index == visualIndex ? OrbitTheme.onBrand : OrbitTheme.glassIcon
                                )
                                .frame(width: 42, height: 42)
                            Text(tab.label)
                                .font(.system(size: 10, weight: index == visualIndex ? .semibold : .regular))
                                .foregroundStyle(
                                    index == visualIndex ? OrbitTheme.glassSelectedLabel : OrbitTheme.glassLabel
                                )
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isDragging)
                    .accessibilityLabel(tab.label)
                    .accessibilityIdentifier("tab.\(tab.route)")
                }
            }

            // 蓝色高亮圆块：图标固定在原位，只有它跟手连续滑动
            SelectionHalo()
                .frame(width: 42, height: 42)
                .offset(x: (highlightPos + 0.5) * tabWidth - 21, y: 0)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }
}

/// 把任意内容包成官方玻璃胶囊；旧系统降级为超薄材质。
private struct GlassCapsuleModifier: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content.glassEffect(
                    .regular.tint(OrbitTheme.glassBarTint).interactive(true),
                    in: Capsule(style: .continuous)
                )
            } else {
                content.background(.ultraThinMaterial, in: Capsule(style: .continuous))
            }
        }
    }
}

/// 选中项的蓝色圆块。图标位置固定，此圆块独立跟手滑动，因此无需 glassEffectID 形变。
private struct SelectionHalo: View {
    var body: some View {
        Circle()
            .fill(OrbitTheme.glassSelection)
            .frame(width: 42, height: 42)
    }
}
