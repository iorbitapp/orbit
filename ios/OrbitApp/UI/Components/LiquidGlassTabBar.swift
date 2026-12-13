import SwiftUI

/// 单个底部导航项。`icon` 接收选中态，返回 24×24 的图标视图。
struct LiquidGlassTab: Identifiable {
    let route: String
    let label: String
    let icon: (Bool) -> AnyView

    var id: String { route }

    init(route: String, label: String, icon: @escaping (Bool) -> AnyView) {
        self.route = route
        self.label = label
        self.icon = icon
    }
}

/// 兼容以 `Tab` 作为导航项类型名的调用方。
typealias Tab = LiquidGlassTab

extension LiquidGlassTab {
    /// 今日 / 记录 / 光子 / 我的 四个预置项。
    static var defaultTabs: [LiquidGlassTab] {
        [.home, .records, .photon, .profile]
    }

    static let home = LiquidGlassTab(route: "home", label: "今日", icon: OrbitTabIcon.home)
    static let records = LiquidGlassTab(route: "records", label: "记录", icon: OrbitTabIcon.records)
    static let photon = LiquidGlassTab(route: "photon", label: "光子", icon: OrbitTabIcon.photon)
    static let profile = LiquidGlassTab(route: "profile", label: "我的", icon: OrbitTabIcon.profile)
}

// MARK: - LiquidGlassTabBar

/// 悬浮式液态玻璃底部导航：毛玻璃半透明底、顶部高光、每个图标独立玻璃透镜。
struct LiquidGlassTabBar: View {
    let selected: String
    let tabs: [LiquidGlassTab]
    let onSelect: (String) -> Void

    init(selected: String, tabs: [LiquidGlassTab], onSelect: @escaping (String) -> Void) {
        self.selected = selected
        self.tabs = tabs
        self.onSelect = onSelect
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            glassBackground
                .frame(height: 72)

            // 玻璃折射高光
            VStack(spacing: 0) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.clear, OrbitTheme.glassHighlight, Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 150, height: 1)
                    .padding(.top, 7)
                Spacer(minLength: 0)
            }
            .frame(height: 72)
            .allowsHitTesting(false)

            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    Button {
                        onSelect(tab.route)
                    } label: {
                        tabItem(tab, isSelected: tab.route == selected)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(tab.label)
                }
            }
            .frame(height: 72)
            .padding(.horizontal, 6)
        }
        .frame(height: 72)
    }

    private var glassBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        return shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(OrbitTheme.glassOverlay))
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [
                            OrbitTheme.glassStroke,
                            OrbitTheme.accent.opacity(0.42),
                            OrbitTheme.glassStroke
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.25
                )
            )
            .shadow(color: OrbitTheme.indigo.opacity(0.15), radius: 22, x: 0, y: 8)
            .shadow(color: OrbitTheme.mint.opacity(0.12), radius: 14, x: 0, y: 4)
    }

    @ViewBuilder
    private func tabItem(_ tab: LiquidGlassTab, isSelected: Bool) -> some View {
        VStack(spacing: 2) {
            ZStack {
                // 圆形半透明玻璃透镜 + 白色高光描边
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                OrbitTheme.lensStart,
                                isSelected
                                    ? OrbitTheme.lensSelectedEnd
                                    : OrbitTheme.lensUnselectedEnd
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        Circle().stroke(
                            isSelected ? OrbitTheme.lensStrokeSelected : OrbitTheme.lensStrokeNormal,
                            lineWidth: 0.75
                        )
                    )
                    .shadow(
                        color: OrbitTheme.indigo.opacity(isSelected ? 0.22 : 0.10),
                        radius: isSelected ? 8 : 4,
                        x: 0,
                        y: 2
                    )

                if isSelected {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [OrbitTheme.lensGlow, Color.clear],
                                center: .center,
                                startRadius: 0,
                                endRadius: 15
                            )
                        )
                }

                tab.icon(isSelected)
                    .frame(width: 24, height: 24)
            }
            .frame(width: 30, height: 30)

            Text(tab.label)
                .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? OrbitTheme.accent : OrbitTheme.subInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(
            ZStack {
                if isSelected {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    OrbitTheme.accent.opacity(0.22),
                                    OrbitTheme.mintText.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(isSelected ? OrbitTheme.selectionStroke : Color.clear, lineWidth: 1)
        )
        .scaleEffect(isSelected ? 1.04 : 1.0)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isSelected)
        .contentShape(Rectangle())
    }
}

// MARK: - 自绘图标

/// 四个图标构造器，可直接赋给 `LiquidGlassTab.icon`。
enum OrbitTabIcon {
    static func home(_ selected: Bool) -> AnyView {
        AnyView(TabGlyph(kind: .home, selected: selected))
    }

    static func records(_ selected: Bool) -> AnyView {
        AnyView(TabGlyph(kind: .records, selected: selected))
    }

    static func photon(_ selected: Bool) -> AnyView {
        AnyView(TabGlyph(kind: .photon, selected: selected))
    }

    static func profile(_ selected: Bool) -> AnyView {
        AnyView(TabGlyph(kind: .profile, selected: selected))
    }
}

private enum GlyphKind {
    case home, records, photon, profile
}

private struct GlyphPalette {
    /// 主色调：选中 indigo，未选中 subInk。
    let tint: Color
    /// 渐变亮部。
    let light: Color
    /// 轨道点强调色。
    let accent: Color
}

private struct TabGlyph: View {
    let kind: GlyphKind
    let selected: Bool

    private static let side: CGFloat = 24

    private var palette: GlyphPalette {
        selected
            ? GlyphPalette(tint: OrbitTheme.accent,
                           light: Color(light: 0x9DACFF, dark: 0xD3DAFF),
                           accent: OrbitTheme.amber)
            : GlyphPalette(tint: OrbitTheme.subInk,
                           light: Color(light: 0xB6BDCC, dark: 0x6F7B94),
                           accent: OrbitTheme.subInk)
    }

    private var gradient: LinearGradient {
        LinearGradient(
            colors: [palette.light, palette.tint],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        let w = Self.side
        let h = Self.side

        ZStack {
            switch kind {
            case .home:
                homeGlyph(w: w, h: h)
            case .records:
                recordsGlyph(w: w, h: h)
            case .photon:
                photonGlyph(w: w, h: h)
            case .profile:
                profileGlyph(w: w, h: h)
            }

            // 四个图标共用的轨道弧线
            orbitArc(cx: w * 0.5, cy: h * 0.49, rx: w * 0.42, ry: h * 0.39,
                     from: 202, to: 338)
                .stroke(
                    palette.tint.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
                )

            // 暖色轨道点
            Circle()
                .fill(palette.accent)
                .frame(width: 4.4, height: 4.4)
                .offset(x: w * 0.32, y: -h * 0.14)
        }
        .frame(width: w, height: h)
    }

    /// 用采样点构造椭圆弧，避开 addArc 方向歧义。
    private func orbitArc(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat,
                          from startDeg: CGFloat, to endDeg: CGFloat) -> Path {
        var path = Path()
        let steps = 28
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let radians = (startDeg + (endDeg - startDeg) * t) * .pi / 180
            let point = CGPoint(x: cx + rx * cos(radians),
                                y: cy + ry * sin(radians))
            if i == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }

    /// 闭合的椭圆弧，用于填充半圆/半身形状。
    private func closedArc(cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat,
                           from startDeg: CGFloat, to endDeg: CGFloat) -> Path {
        var path = orbitArc(cx: cx, cy: cy, rx: rx, ry: ry,
                            from: startDeg, to: endDeg)
        path.closeSubpath()
        return path
    }

    /// “今日”：地平线上升起的太阳。
    @ViewBuilder
    private func homeGlyph(w: CGFloat, h: CGFloat) -> some View {
        let horizon = h * 0.72
        let sun = closedArc(cx: w * 0.5, cy: horizon, rx: w * 0.25, ry: h * 0.25,
                            from: 180, to: 360)

        ZStack {
            sun.fill(gradient)
            Path { path in
                path.move(to: CGPoint(x: w * 0.12, y: horizon))
                path.addLine(to: CGPoint(x: w * 0.88, y: horizon))
            }
            .stroke(palette.tint, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
        }
    }

    /// “记录”：三根高低不同的圆头刻度 + 基线。
    @ViewBuilder
    private func recordsGlyph(w: CGFloat, h: CGFloat) -> some View {
        let base = h * 0.72
        let bars: [(x: CGFloat, top: CGFloat)] = [
            (0.32, 0.52), (0.50, 0.34), (0.68, 0.60)
        ]

        ZStack {
            ForEach(bars.indices, id: \.self) { i in
                Path { path in
                    path.move(to: CGPoint(x: w * bars[i].x, y: base))
                    path.addLine(to: CGPoint(x: w * bars[i].x, y: h * bars[i].top))
                }
                .stroke(gradient, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            }
            Path { path in
                path.move(to: CGPoint(x: w * 0.18, y: h * 0.80))
                path.addLine(to: CGPoint(x: w * 0.82, y: h * 0.80))
            }
            .stroke(palette.tint.opacity(0.45),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
    }

    /// “光子”：渐变闪电。
    private func photonGlyph(w: CGFloat, h: CGFloat) -> some View {
        Path { path in
            path.move(to: CGPoint(x: w * 0.56, y: h * 0.14))
            path.addLine(to: CGPoint(x: w * 0.30, y: h * 0.54))
            path.addLine(to: CGPoint(x: w * 0.49, y: h * 0.54))
            path.addLine(to: CGPoint(x: w * 0.42, y: h * 0.86))
            path.addLine(to: CGPoint(x: w * 0.72, y: h * 0.42))
            path.addLine(to: CGPoint(x: w * 0.53, y: h * 0.42))
            path.closeSubpath()
        }
        .fill(gradient)
    }

    /// “我的”：头像圆 + 肩部弧线。
    @ViewBuilder
    private func profileGlyph(w: CGFloat, h: CGFloat) -> some View {
        let shoulders = closedArc(cx: w * 0.5, cy: h * 0.54, rx: w * 0.24, ry: h * 0.17,
                                  from: 0, to: 180)

        ZStack {
            Circle()
                .fill(gradient)
                .frame(width: w * 0.30, height: w * 0.30)
                .position(x: w * 0.50, y: h * 0.38)

            shoulders.fill(gradient)
        }
    }
}
