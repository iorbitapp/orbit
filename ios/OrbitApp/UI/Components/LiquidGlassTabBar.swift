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
/// iOS 26+ 用官方 `glassEffect` / `GlassEffectContainer` / `glassEffectID`；
/// 按住胶囊左右拖动时，选中光晕实时跟手并按 Tab 宽度吸附切换。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    @Namespace private var glassNamespace
    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartIndex = 0

    private var currentIndex: Int {
        tabs.firstIndex { $0.route == selection } ?? 0
    }

    var body: some View {
        GeometryReader { proxy in
            // 外层 16pt 左右留白 + 内层 8pt 左右内边距
            let tabWidth = max(1, (proxy.size.width - 48) / CGFloat(tabs.count))

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                barContent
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
                                    dragStartIndex = currentIndex
                                    isDragging = true
                                }
                                let dx = value.translation.width
                                guard abs(dx) > 6 else {
                                    dragOffset = 0
                                    return
                                }
                                // p 为连续 Tab 位置：手指向左(p 变小) → 选中左侧 Tab，图标跟手走
                                let p = min(
                                    max(CGFloat(dragStartIndex) + dx / tabWidth, 0),
                                    CGFloat(tabs.count - 1)
                                )
                                // 拖拽中不改 selection，避免页面/图标反复跳变；只让图标跟手
                                dragOffset = (p - CGFloat(dragStartIndex)) * tabWidth
                            }
                            .onEnded { value in
                                isDragging = false
                                let dx = value.translation.width
                                let p = min(
                                    max(CGFloat(dragStartIndex) + dx / tabWidth, 0),
                                    CGFloat(tabs.count - 1)
                                )
                                let target = Int(p.rounded())
                                withAnimation(.smooth(duration: 0.22)) {
                                    if tabs.indices.contains(target),
                                       tabs[target].route != selection {
                                        selection = tabs[target].route
                                    }
                                    dragOffset = 0
                                }
                            }
                    )
            }
        }
        .frame(height: 88)
    }

    @ViewBuilder
    private var barContent: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) { tabRow }
            } else {
                tabRow
            }
        }
    }

    @ViewBuilder
    private var tabRow: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                Button {
                    withAnimation(.smooth(duration: 0.28)) {
                        selection = tab.route
                    }
                } label: {
                    VStack(spacing: 3) {
                        ZStack {
                            if selection == tab.route {
                                SelectionHalo(namespace: glassNamespace)
                            }
                            Image(systemName: tab.systemImage)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(
                                    selection == tab.route
                                        ? OrbitTheme.onBrand
                                        : OrbitTheme.glassIcon
                                )
                                .frame(width: 42, height: 42)
                        }
                        Text(tab.label)
                            .font(.system(size: 10, weight: selection == tab.route ? .semibold : .regular))
                            .foregroundStyle(
                                selection == tab.route
                                    ? OrbitTheme.glassSelectedLabel
                                    : OrbitTheme.glassLabel
                            )
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    // 整个选中项（光晕 + 图标 + 文字）跟手移动，松手归位
                    .offset(x: selection == tab.route ? dragOffset : 0)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(!isDragging)
                .accessibilityLabel(tab.label)
                .accessibilityIdentifier("tab.\(tab.route)")
            }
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

/// 选中项的蓝色光晕。iOS 26+ 用 glassEffectID 让光晕在四个 Tab 间形变。
private struct SelectionHalo: View {
    let namespace: Namespace.ID

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                Circle()
                    .fill(OrbitTheme.glassSelection)
                    .frame(width: 42, height: 42)
                    .glassEffectID("orbit.tab.selection", in: namespace)
            } else {
                Circle()
                    .fill(OrbitTheme.glassSelection)
                    .frame(width: 42, height: 42)
            }
        }
    }
}
