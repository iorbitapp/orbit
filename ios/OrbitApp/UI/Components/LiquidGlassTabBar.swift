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
    static let home = LiquidGlassTab(route: "home", label: "今日", systemImage: "sun.max.fill")
    static let records = LiquidGlassTab(route: "records", label: "记录", systemImage: "chart.bar.fill")
    static let photon = LiquidGlassTab(route: "photon", label: "光子", systemImage: "bolt.fill")
    static let profile = LiquidGlassTab(route: "profile", label: "我的", systemImage: "person.crop.circle.fill")

    static var defaultTabs: [LiquidGlassTab] {
        [.home, .records, .photon, .profile]
    }
}

/// 悬浮胶囊底栏，按 Apple《Applying Liquid Glass to custom views》实现。
///
/// 结构（官方「Combine multiple views with Liquid Glass containers」+「Morph during transitions」）：
/// 一个 `GlassEffectContainer` 里**并列**放两块玻璃：常驻的胶囊玻璃、按住时才插入的透镜玻璃。
/// 两者由容器统一渲染、互不裁剪，因此透镜可以上下对称溢出胶囊；透镜通过
/// `glassEffectID` + `glassEffectTransition(.matchedGeometry)` 由系统做官方玻璃形变。
/// 折射色散、暗边缘、镜面高光、手指下的光全部由系统材质绘制，不自绘任何描边/渐变/高光。
///
/// 遵循的官方指导（逐条对应，勿回退）：
/// 0. 常驻底栏胶囊用官方 `.clear` 变体——比 `.regular` 更透、磨砂底更弱，接近纯透明玻璃；
///    选中胶囊仍用 `.regular.interactive(true)` 保留液态按压反应与可见的选中指示。
/// 1. `.interactive(_:)` "applies the same responsive and fluid reactions that glass
///    provides to standard buttons" —— 透镜是**真正接收触摸的 Button**，按压液态效果由系统给出；
///    `.glassEffect` 放在所有影响外观/布局的 modifier **之后**（它会捕获 content 送到容器渲染）。
/// 2. "do not add another glass background behind them" / "Should I stack glass on glass? No." ——
///    胶囊与透镜是容器里并列的两块玻璃，tab 内容只是普通 Button，不额外叠玻璃。
/// 3. `glassEffectID` + `glassEffectTransition(.matchedGeometry)` 协调容器内玻璃形变；
///    Reduce Motion 用 `.identity`。容器 `spacing` 控制两块玻璃靠近时的官方融合距离。
/// 4. iOS 27：材质自动精修（更强扩散、更暗边缘、更亮镜面高光），自定义 `.glassEffect`
///    同样跟随系统「Liquid Glass 外观」滑块；不加 tint，保持无色透明玻璃。
/// 注：不使用 `glassEffectUnion` —— 它把多个几何并成单一形状，会抹掉单个 tab 被按下时的透镜。
///
/// 交互约定（历次反馈形成，不可回退）：
/// - **选中胶囊（常驻）**：Apple DTS 明确 "the selected capsule is the system-standard
///   visual indicator for the active tab"。选中项上常驻一块官方交互式玻璃胶囊，
///   内含放大版的图标与文字；其余三项图标文字保持原位、灰色。
/// - **点击**：胶囊是真实 Button + `.interactive(true)`，由系统给出缩放/摆动/闪烁的液态反应；
///   在 `GlassEffectContainer` 里用 `glassEffectID` + `matchedGeometry` 在 tab 间液态移动。
/// - **按住放大**：胶囊以中心为锚点放大，与底栏胶囊同心、上下对称溢出，图标文字一起原地放大不上移。
/// - **拖动**：手指绝对定位，滑到哪儿胶囊跟到哪儿，不做累加位移，不跳两侧。
/// - **松手**：吸附到最近的 Tab 切换页面；点击图标直接切换。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    @State private var highlightPos: CGFloat = 0
    @State private var isDragging = false

    @Namespace private var glassNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let barHorizontalPadding: CGFloat = 16
    private let bottomPadding: CGFloat = 8
    private let glassHeight: CGFloat = 52
    /// 底栏容器总高：玻璃体 52 + 贴底 8 + 顶部留白 8。
    private var containerHeight: CGFloat { glassHeight + bottomPadding + 8 }

    /// 选中胶囊的静止尺寸与底栏胶囊等高；按住时整体放大 1.16 倍，
    /// 高度变为胶囊的 1.16 倍（上下各溢出约 4pt）、宽度约为 tab 宽的 1.28 倍，
    /// 与参考图的溢出比例一致。以中心为锚点 → 上下对称。
    private let lensBaseHeight: CGFloat = 52
    private func lensBaseWidth(_ tabWidth: CGFloat) -> CGFloat { min(tabWidth * 1.10, 102) }
    private let lensHeldScale: CGFloat = 1.16
    /// 胶囊中心（容器内坐标），选中胶囊与它同心 → 放大后上下对称溢出。
    private var barCenterY: CGFloat { containerHeight - bottomPadding - glassHeight / 2 }

    /// 容器融合距离：让透镜靠近胶囊时有官方液态流动，又不至于吞掉透镜轮廓。
    private let glassSpacing: CGFloat = 10

    private var currentIndex: Int {
        tabs.firstIndex { $0.route == selection } ?? 0
    }

    private var visualIndex: Int {
        min(max(Int(highlightPos.rounded()), 0), tabs.count - 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let tabWidth = max(1, (proxy.size.width - 2 * barHorizontalPadding) / CGFloat(tabs.count))

            glassContainer {
                ZStack(alignment: .bottom) {
                    // 1) 常驻胶囊玻璃：官方 .clear 透明玻璃，不加 tint，跟随系统 Liquid Glass 外观滑块
                    Color.clear
                        .frame(height: glassHeight)
                        .modifier(BarGlassModifier(namespace: glassNamespace))
                        .padding(.horizontal, barHorizontalPadding)
                        .padding(.bottom, bottomPadding)

                    // 2) tab 内容只是普通 Button，不叠玻璃（官方「不要玻璃叠玻璃」）
                    HStack(spacing: 0) {
                        ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                            Button {
                                select(index)
                            } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: tab.systemImage)
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundStyle(
                                            index == visualIndex
                                                ? OrbitTheme.glassSelectedLabel
                                                : OrbitTheme.glassIcon
                                        )
                                        .frame(height: 24)
                                    Text(tab.label)
                                        .font(.system(size: 10, weight: index == visualIndex ? .semibold : .regular))
                                        .foregroundStyle(
                                            index == visualIndex
                                                ? OrbitTheme.glassSelectedLabel
                                                : OrbitTheme.glassLabel
                                        )
                                }
                                .frame(maxWidth: .infinity, minHeight: glassHeight)
                                .contentShape(Rectangle())
                                // 被选中胶囊覆盖的图标与文字一起隐藏，由胶囊内的放大版取代
                                .opacity(index == visualIndex ? 0 : 1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(tab.label)
                            .accessibilityIdentifier("tab.\(tab.route)")
                        }
                    }
                    .frame(height: glassHeight)
                    .padding(.horizontal, barHorizontalPadding)
                    .padding(.bottom, bottomPadding)

                    // 3) 选中胶囊：容器的第二块玻璃，与底栏胶囊并列（不是胶囊 content，
                    //    因此不会被 glassEffect 捕获/裁剪，放大后上下可对称溢出）。
                    //    常驻、真实 Button + interactive → 系统提供点击液态反应；
                    //    位置随 highlightPos 在 withAnimation 中变化 → 官方 matchedGeometry 形变移动。
                    let w = lensBaseWidth(tabWidth)
                    Button {
                        select(visualIndex)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: tabs[visualIndex].systemImage)
                                .font(.system(size: 21, weight: .bold))
                                .frame(height: 25)
                                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
                            Text(tabs[visualIndex].label)
                                .font(.system(size: 11, weight: .semibold))
                                .contentTransition(.opacity)
                        }
                        .foregroundStyle(OrbitTheme.glassSelectedLabel)
                        .frame(width: w, height: lensBaseHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // 布局/外观 modifier 在前，glassEffect 在后（官方要求顺序）
                    .position(
                        x: barHorizontalPadding + (highlightPos + 0.5) * tabWidth,
                        y: barCenterY
                    )
                    .scaleEffect(
                        x: (isDragging ? lensHeldScale : 1) + lensStretch,
                        y: (isDragging ? lensHeldScale : 1) - lensStretch * 0.45,
                        anchor: .center
                    )
                    .animation(.spring(response: 0.32, dampingFraction: 0.82), value: isDragging)
                    .modifier(LensGlassModifier(
                        namespace: glassNamespace,
                        reduceMotion: reduceMotion
                    ))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .simultaneousGesture(dragGesture(tabWidth: tabWidth))
            }
        }
        .frame(height: containerHeight)
        .onAppear {
            #if DEBUG
            // 自动化截图：ORBIT_DEBUG_DROP=<pos> 模拟按住态并指定手指位置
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
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                highlightPos = CGFloat(currentIndex)
            }
        }
    }

    /// 滑到两 Tab 之间时轻微横向拉伸，模拟官方玻璃被拉扯的液态形变；中心不变，仍精确跟手。
    private var lensStretch: CGFloat {
        let d = highlightPos - highlightPos.rounded()
        return min(abs(d) * 0.16, 0.09)
    }

    private func select(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
            selection = tabs[index].route
            highlightPos = CGFloat(index)
        }
    }

    /// iOS 26+ 才有 GlassEffectContainer；旧系统由各 Modifier 降级为超薄材质。
    @ViewBuilder
    private func glassContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: glassSpacing) { content() }
        } else {
            content()
        }
    }

    private func dragGesture(tabWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) {
                        isDragging = true
                    }
                }
                // 绝对定位：直接按手指所在 tab 计算，不以选中项为起点累加，
                // 避免按住任意图标时透镜先跳回上次选中的那一格（常在两端）。
                let pos = (value.location.x - barHorizontalPadding) / tabWidth - 0.5
                withAnimation(.spring(response: 0.10, dampingFraction: 1.0)) {
                    highlightPos = min(max(pos, 0), CGFloat(tabs.count - 1))
                }
            }
            .onEnded { _ in
                let target = Int(highlightPos.rounded())
                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                    isDragging = false
                    highlightPos = CGFloat(target)
                    if tabs.indices.contains(target),
                       tabs[target].route != selection {
                        selection = tabs[target].route
                    }
                }
            }
    }
}

/// 常驻胶囊玻璃：官方无色 `.clear`（比 `.regular` 更透、磨砂底更弱，接近纯透明玻璃），
/// 不加 tint；`glassEffectID` 给透镜的 matchedGeometry 形变提供锚点。旧系统降级为超薄材质。
private struct BarGlassModifier: ViewModifier {
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.clear, in: Capsule(style: .continuous))
                    .glassEffectID("orbit.tabbar.capsule", in: namespace)
            } else {
                content.background(.ultraThinMaterial, in: Capsule(style: .continuous))
            }
        }
    }
}

/// 交互式透镜玻璃：官方无色 `.regular.interactive(true)`，加在真实 Button 上，
/// 由系统提供 press response、touch-illumination、折射色散与镜面高光。
/// `glassEffectID` + `glassEffectTransition(.matchedGeometry)` 让透镜从容器里
/// 由系统玻璃形变驱动，而非手写缩放动画。
private struct LensGlassModifier: ViewModifier {
    let namespace: Namespace.ID
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(
                        .regular.interactive(true),
                        in: Capsule(style: .continuous)
                    )
                    .glassEffectID("orbit.tabbar.lens", in: namespace)
                    .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
            } else {
                content
                    .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.65), lineWidth: 0.8)
                    )
            }
        }
    }
}
