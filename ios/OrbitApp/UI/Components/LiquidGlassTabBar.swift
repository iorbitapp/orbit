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
/// - **按住态**：`glassEffect(.regular.interactive(true))` 生成无色透明液态玻璃「横向椭圆」透镜，
///   中心与被按住图标中心重合，图标原地放大、不变位置上移；手滑到哪儿水滴跟到哪儿。
///   滑动到两 Tab 之间时椭圆横向拉伸、纵向略收（果冻形变），图标平滑替换，按下/吸附均为弹簧动画。
/// - 松手时水滴收回，并吸附到最近的 Tab 切换页面；点击图标直接切换。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    /// 水滴的连续位置（0 .. count-1），与手指连续移动。
    @State private var highlightPos: CGFloat = 0
    @State private var isDragging = false

    /// 手势视图左边缘到 tab 行 HStack 左边缘的距离：外层胶囊 padding 16 + tabRow padding 8。
    /// 拖拽定位用它把手指坐标换算成 tab 连续序号，必须与下面两处 padding 保持一致。
    private let barHorizontalPadding: CGFloat = 16
    private let tabRowPadding: CGFloat = 8

    private var currentIndex: Int {
        tabs.firstIndex { $0.route == selection } ?? 0
    }

    /// 水滴当前覆盖的 tab 序号，决定放大哪个图标、以及图标/文字颜色。
    private var visualIndex: Int {
        min(max(Int(highlightPos.rounded()), 0), tabs.count - 1)
    }

    /// 横向椭圆透镜尺寸：比原来的 48×48 正圆更宽、略高，形成放大的横向玻璃椭圆。
    private let lensWidth: CGFloat = 72
    private let lensHeight: CGFloat = 50
    /// 图标区高 42，中心 y = 21；透镜左上角 y = 21 - 高度/2，两者中心重合、不遮挡文字。
    private var lensOffsetY: CGFloat { 21 - lensHeight / 2 }

    /// 手指滑到两个 Tab 之间时椭圆被轻微横向拉伸，模拟水滴被「拉扯」的果冻形变，
    /// 离中心越远拉伸越明显；即时计算、不引入延迟，保持精确跟手。
    private var lensStretch: CGFloat {
        let d = highlightPos - highlightPos.rounded()   // [-0.5, 0.5]
        return min(abs(d) * 0.26, 0.14)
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
                    .padding(.horizontal, barHorizontalPadding)
                    .padding(.bottom, 8)
                    .simultaneousGesture(
                        // minimumDistance 0：手指一按下就出现水滴，符合「按住图标时出现」
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if !isDragging {
                                    // 按下瞬间：弹性出场，quick 但有回弹质感
                                    withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) {
                                        isDragging = true
                                    }
                                }
                                // 直接按「手指当前位置」定位水滴，而不是以当前选中项为起点累加位移：
                                // 后者会让按住任意图标时水滴先跳回上次选中的那一格（常在两端），
                                // 这正是「按不住、总跳到两侧」的根因。
                                let originX = barHorizontalPadding + tabRowPadding
                                let pos = (value.location.x - originX) / tabWidth - 0.5
                                // 跟手位置用极短 spring 抹平手势采样的抖动，阻尼高所以不粘手
                                withAnimation(.spring(response: 0.10, dampingFraction: 1.0)) {
                                    highlightPos = min(max(pos, 0), CGFloat(tabs.count - 1))
                                }
                            }
                            .onEnded { _ in
                                let target = Int(highlightPos.rounded())
                                // 松手吸附：弹簧回位 + 水滴收回，带轻微回弹
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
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
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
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
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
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

            // 按住时才出现的横向椭圆玻璃透镜：只在原地放大，不做上移。
            // 透镜中心与图标中心重合；滑动到两 Tab 之间时横向拉伸、纵向略收，模拟果冻形变。
            if isDragging {
                WaterDropLens(
                    systemImage: tabs[visualIndex].systemImage,
                    width: lensWidth,
                    height: lensHeight
                )
                    .offset(
                        x: (highlightPos + 0.5) * tabWidth - lensWidth / 2,
                        y: lensOffsetY
                    )
                    // 果冻形变：横向拉长、纵向略收，中心不变所以仍精确跟手
                    .scaleEffect(
                        x: 1 + lensStretch,
                        y: 1 - lensStretch * 0.45,
                        anchor: .center
                    )
                    // 出场/收回用 spring，配合内部图标的平滑替换
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.7).combined(with: .opacity),
                            removal: .scale(scale: 0.85).combined(with: .opacity)
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, tabRowPadding)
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

/// 按住图标时出现的「水滴 / 透镜」：无色透明液态玻璃圆，内含放大图标与顶部高光。
private struct WaterDropLens: View {
    let systemImage: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .bold))
                // 透明玻璃无底色，图标用主题自适应高级色，深浅色模式下都清晰
                .foregroundStyle(OrbitTheme.glassSelectedLabel)
                // 滑到相邻 Tab 时图标平滑替换，而不是瞬间跳变
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
            // 顶部高光弧，模拟玻璃反光（深色下更明显，浅色下自动减弱）
            Ellipse()
                .fill(Color.white.opacity(0.45))
                .frame(width: 34, height: 12)
                .offset(y: -16)
                .blur(radius: 3)
        }
        .frame(width: width, height: height)
        .modifier(LensGlassModifier())
    }
}

/// 透明液态玻璃透镜：不注入任何 tint，保留系统玻璃自身的折射与高光，呈现无色透明质感。
/// 形状为横向椭圆（Capsule），比原来的正圆更宽、更有「水滴被按扁」的观感。
/// iOS 26+ 用官方无色 `.regular` interactive 玻璃；旧系统降级为超薄材质 + 细白描边。
private struct LensGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content.glassEffect(
                    .regular.interactive(true),
                    in: Capsule(style: .continuous)
                )
            } else {
                content
                    .background(Capsule(style: .continuous).fill(.ultraThinMaterial))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.65), lineWidth: 0.8)
                    )
            }
        }
    }
}
