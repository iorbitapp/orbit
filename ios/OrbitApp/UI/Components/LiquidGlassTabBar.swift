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
/// iOS 26+ 使用官方 `glassEffect` / `GlassEffectContainer` / `glassEffectID`，
/// 选中光晕在四个 Tab 间平滑形变；旧系统降级为 `.ultraThinMaterial`。
struct OrbitGlassTabBar: View {
    @Binding var selection: String
    let tabs: [LiquidGlassTab]

    @Namespace private var glassNamespace

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 8) { barContent }
            } else {
                barContent
            }
        }
        .modifier(GlassCapsuleModifier())
        .overlay(
            Capsule(style: .continuous)
                .stroke(OrbitTheme.glassBarStroke, lineWidth: 0.8)
        )
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    private var barContent: some View {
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
                }
                .buttonStyle(.plain)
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
