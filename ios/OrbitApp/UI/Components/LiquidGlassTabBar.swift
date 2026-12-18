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

/// 支付宝风格悬浮胶囊底栏 + 官方 Liquid Glass 形变（iOS 26/27）。
///
/// 交互约定（与支付宝参考一致，历次反馈形成，不可回退）：
/// - **默认态**：没有常驻的圆/光晕，四个图标与文字固定在各自位置；选中项只把图标与文字变蓝。
/// - **按住态**：`glassEffect(.regular.interactive(true))` 生成无色透明液态玻璃「横向椭圆」透镜，
///   中心与被按住图标中心重合，图标原地放大、不上移；手滑到哪儿水滴跟到哪儿。
///   滑动到两 Tab 之间时椭圆横向拉伸、纵向略收（果冻形变），图标平滑替换，按下/吸附均为弹簧动画。
/// - 松手时水滴收回，并吸附到最近的 Tab 切换页面；点击图标直接切换。
///
/// iOS 27 说明：27 SDK **没有新增玻璃 API**（Glass / glassEffect / GlassEffectContainer 自 26.0 未变），
/// 但编译时材质自动精修（更多扩散、更暗边缘、更亮镜面高光），并自动跟随系统「Liquid Glass 外观」滑块。
/// 因此这里的优化是把官方 API 用对：
/// 1. `GlassEffectContainer` 提到最外层，让**胶囊玻璃与水滴玻璃处于同一渲染组**（此前只包住 tab 行，
///    胶囊在容器外，官方融合/形变完全没生效）；
/// 2. 用 `glassEffectID` + `glassEffectTransition(.matchedGeometry)`，让水滴出现/收回由系统玻璃
///    形变接管，替代手写 scale 过渡；
/// 3. iOS 27 移除自绘描边与自绘高光弧，把边缘与镜面高光交还给系统精修后的材质；
/// 4. iOS 27 收紧容器 spacing，让两块玻璃靠近时按官方融合距离轻微「流动」。
/// 注：`glassEffectUnion` 会把多个玻璃几何并成单一形状，且要求相同 shape 与相同 variant；
/// 胶囊带 tint、水滴无色，合并后水滴轮廓会消失，故不启用。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    /// 水滴的连续位置（0 .. count-1），与手指连续移动。
    @State private var highlightPos: CGFloat = 0
    @State private var isDragging = false

    /// 官方玻璃形变命名空间：胶囊与水滴共享，配合 glassEffectID / glassEffectTransition。
    @Namespace private var glassNamespace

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

    /// 用 iOS 27 SDK 编译时玻璃材质自动精修；此开关只影响「是否让系统材质自己画边缘/高光」，
    /// 不引入任何 27 专属 API（27 没有新增玻璃 API），低版本仍走 26 的原有外观。
    private var refinedGlass: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    /// GlassEffectContainer 的融合距离：27 上收紧，让水滴靠近胶囊时有轻微液态流动；
    /// 26 保持原值，避免改变已调好的观感。
    private var glassSpacing: CGFloat { refinedGlass ? 6 : 12 }

    var body: some View {
        GeometryReader { proxy in
            // tabRow 内部平分为 count 份：外层左右 16 + 内层左右 8 共 48
            let tabWidth = max(1, (proxy.size.width - 48) / CGFloat(tabs.count))

            // 关键：容器必须包住「胶囊玻璃 + 水滴玻璃」两块 glassEffect，
            // 系统才能在同一渲染组里做融合与形变；此前容器只包 tabRow，胶囊在容器外。
            glassContainer {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    barContent(tabWidth: tabWidth)
                        .modifier(GlassCapsuleModifier(namespace: glassNamespace))
                        // iOS 27 的精修材质自带更暗边缘与更亮镜面高光，自绘描边会与之打架
                        .overlay {
                            if !refinedGlass {
                                Capsule(style: .continuous)
                                    .stroke(OrbitTheme.glassBarStroke, lineWidth: 0.8)
                            }
                        }
                        .padding(.horizontal, barHorizontalPadding)
                        .padding(.bottom, 8)
                        .simultaneousGesture(dragGesture(tabWidth: tabWidth))
                }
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

    /// iOS 26+ 才存在 GlassEffectContainer；旧系统直接返回内容，由各 Modifier 降级为超薄材质。
    @ViewBuilder
    private func glassContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: glassSpacing) { content() }
        } else {
            content()
        }
    }

    private func dragGesture(tabWidth: CGFloat) -> some Gesture {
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
    }

    @ViewBuilder
    private func barContent(tabWidth: CGFloat) -> some View {
        tabRow(tabWidth: tabWidth)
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
                    height: lensHeight,
                    namespace: glassNamespace,
                    refined: refinedGlass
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
                    // 玻璃本体的插入/移除交给 glassEffectTransition(.matchedGeometry) 做官方形变，
                    // 这里只让内部图标淡入淡出，不再手写 scale 过渡覆盖系统玻璃动画。
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .padding(.horizontal, tabRowPadding)
        .padding(.vertical, 8)
    }
}

/// 把任意内容包成官方玻璃胶囊；旧系统降级为超薄材质。
private struct GlassCapsuleModifier: ViewModifier {
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(
                        .regular.tint(OrbitTheme.glassBarTint).interactive(true),
                        in: Capsule(style: .continuous)
                    )
                    // 稳定身份：胶囊常驻，主要用于让水滴的 matchedGeometry 形变有明确锚点
                    .glassEffectID("orbit.tabbar.capsule", in: namespace)
            } else {
                content.background(.ultraThinMaterial, in: Capsule(style: .continuous))
            }
        }
    }
}

/// 按住图标时出现的「水滴 / 透镜」：无色透明液态玻璃圆，内含放大图标。
/// iOS 27 精修材质自带镜面高光，不再叠自绘白色高光弧。
private struct WaterDropLens: View {
    let systemImage: String
    let width: CGFloat
    let height: CGFloat
    let namespace: Namespace.ID
    let refined: Bool

    var body: some View {
        ZStack {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .bold))
                // 透明玻璃无底色，图标用主题自适应高级色，深浅色模式下都清晰
                .foregroundStyle(OrbitTheme.glassSelectedLabel)
                // 滑到相邻 Tab 时图标平滑替换，而不是瞬间跳变
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
            if !refined {
                // 旧系统/26 保留原有的自绘顶部高光弧；27 交给系统精修材质
                Ellipse()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 34, height: 12)
                    .offset(y: -16)
                    .blur(radius: 3)
            }
        }
        .frame(width: width, height: height)
        .modifier(LensGlassModifier(namespace: namespace))
    }
}

/// 透明液态玻璃透镜：不注入任何 tint，保留系统玻璃自身的折射与高光，呈现无色透明质感。
/// 形状为横向椭圆（Capsule），比原来的正圆更宽、更有「水滴被按扁」的观感。
/// iOS 26+ 用官方无色 `.regular` interactive 玻璃 + glassEffectID/matchedGeometry 形变；
/// 旧系统降级为超薄材质 + 细白描边。
private struct LensGlassModifier: ViewModifier {
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(
                        .regular.interactive(true),
                        in: Capsule(style: .continuous)
                    )
                    .glassEffectID("orbit.tabbar.drop", in: namespace)
                    .glassEffectTransition(.matchedGeometry)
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
