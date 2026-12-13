import SwiftUI

/// 悬浮半透明底栏的 Tab 模型。图标使用填充版 SF Symbols，与支付宝底栏的
/// 实心图标保持一致，同时保留系统无障碍与 Dynamic Type。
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

/// 支付宝风格悬浮胶囊底栏 + iOS 26/27 官方液态玻璃「水滴」放大效果。
///
/// 交互约定（与支付宝参考一致）：
/// - **默认态**：没有常驻的圆/光晕，四个图标与文字固定在各自位置；选中项只把图标与文字变蓝。
/// - **按住态**：`glassEffect(.regular.tint(...).interactive(true))` 生成半透明蓝色水滴/透镜，
///   中心与被按住图标中心重合，图标原地放大、不变位置上移；手滑到哪儿水滴跟到哪儿。
/// - 松手时水滴收回，并吸附到最近的 Tab 切换页面；点击图标直接切换。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    /// 水滴的连续位置（0 .. count-1），与手指连续移动。
    @State private var highlightPos: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartPos: CGFloat = 0

    private var currentIndex: Int {
        tabs.firstIndex { $0.route == selection } ?? 0
    }

    /// 水滴当前覆盖的 tab 序号，决定放大哪个图标、以及图标/文字颜色。
    private var visualIndex: Int {
        min(max(Int(highlightPos.rounded()), 0), tabs.count - 1)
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
                        // minimumDistance 0：手指一按下就出现水滴，符合「按住图标时出现」
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !isDragging {
                                    dragStartPos = highlightPos
                                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.72)) {
                                        isDragging = true
                                    }
                                }
                                let raw = dragStartPos + value.translation.width / tabWidth
                                highlightPos = min(max(raw, 0), CGFloat(tabs.count - 1))
                            }
                            .onEnded { _ in
                                let target = Int(highlightPos.rounded())
                                withAnimation(.smooth(duration: 0.28)) {
                                    isDragging = false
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
        // 与悬浮胶囊高度一致（内容 ~57 + 上下 16 + 贴底 8），不留多余空白，
        // 避免透明区域挡住上方内容点击
        .frame(height: 84)
        .onAppear {
            #if DEBUG
            // 自动化截图：ORBIT_DEBUG_DROP=<pos> 模拟按住态并指定水滴位置
            if let drop = ProcessInfo.processInfo.environment["ORBIT_DEBUG_DROP"] {
                highlightPos = CGFloat(Double(drop) ?? 2)
                isDragging = true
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
                GlassEffectContainer(spacing: 12) { tabRow(tabWidth: tabWidth) }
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
                                    index == visualIndex
                                        ? OrbitTheme.glassSelectedLabel
                                        : OrbitTheme.glassIcon
                                )
                                .frame(width: 42, height: 42)
                                // 按住时被覆盖的原图标隐藏，由水滴内的放大图标取代
                                .opacity(isDragging && index == visualIndex ? 0 : 1)
                            Text(tab.label)
                                .font(.system(size: 10, weight: index == visualIndex ? .semibold : .regular))
                                .foregroundStyle(
                                    index == visualIndex
                                        ? OrbitTheme.glassSelectedLabel
                                        : OrbitTheme.glassLabel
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

            // 按住时才出现的半透明「水滴」玻璃透镜：只在原地放大，不做上移。
            // 图标区为 42pt 高，中心 y = 21；透镜 48pt，故 offset.y = 21 - 24 = -3，
            // 两者中心完全重合；透镜底边 y = 45 恰好在文字上方，不遮挡 label。
            if isDragging {
                WaterDropLens(systemImage: tabs[visualIndex].systemImage)
                    .offset(
                        x: (highlightPos + 0.5) * tabWidth - 24,
                        y: -3
                    )
                    .transition(.scale(scale: 0.65).combined(with: .opacity))
                    .allowsHitTesting(false)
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

/// 按住图标时出现的「水滴 / 透镜」：官方 interactive 玻璃圆，内含放大图标与顶部高光。
private struct WaterDropLens: View {
    let systemImage: String

    var body: some View {
        ZStack {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
            // 顶部高光弧，模拟水滴反光
            Ellipse()
                .fill(Color.white.opacity(0.55))
                .frame(width: 28, height: 11)
                .offset(y: -15)
                .blur(radius: 3)
        }
        .frame(width: 48, height: 48)
        .modifier(LensGlassModifier())
    }
}

/// iOS 26+ 用官方 interactive 玻璃（系统自带放大、折射与高光），旧系统降级为半透明蓝圆。
private struct LensGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content.glassEffect(
                    .regular.tint(OrbitTheme.glassSelection.opacity(0.55)).interactive(true),
                    in: Circle()
                )
            } else {
                content.background(
                    Circle().fill(OrbitTheme.glassSelection.opacity(0.82))
                )
            }
        }
    }
}
