import SwiftUI

// MARK: - GlassCard

/// 半透明圆角玻璃卡片：浅色为白色 80%，深色为抬升面 86%，对齐 Android `GlassCard`。
struct GlassCard<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    init(padding: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(OrbitTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(OrbitTheme.cardBorder, lineWidth: 1)
            )
            .shadow(color: OrbitTheme.indigo.opacity(0.08), radius: 14, x: 0, y: 6)
    }
}

// MARK: - PrimaryButton

/// 靛蓝主按钮，禁用时呈浅紫。
struct PrimaryButton: View {
    let text: String
    let enabled: Bool
    let action: () -> Void

    init(text: String, enabled: Bool = true, action: @escaping () -> Void) {
        self.text = text
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(enabled ? OrbitTheme.onBrand : OrbitTheme.subInk)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(enabled ? AnyShapeStyle(OrbitTheme.indigo)
                                      : AnyShapeStyle(OrbitTheme.primaryContainer))
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .disabled(!enabled)
    }
}

// MARK: - GhostButton

/// 描边幽灵按钮。
struct GhostButton: View {
    let text: String
    let action: () -> Void

    init(text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(OrbitTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(OrbitTheme.accent.opacity(0.20), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}

// MARK: - ScreenHeader

/// 页面顶部标题栏，可选返回按钮与副标题。
struct ScreenHeader: View {
    let title: String
    let subtitle: String?
    let onBack: (() -> Void)?

    init(title: String, subtitle: String? = nil, onBack: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
    }

    var body: some View {
        HStack(spacing: 12) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(OrbitTheme.ink)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(OrbitTheme.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(OrbitTheme.subInk)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

// MARK: - StatusPill

/// 状态胶囊标签。
struct StatusPill: View {
    let text: String
    let color: Color

    init(text: String, color: Color = .green) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

// MARK: - OrbitBackground

/// 低饱和 mist 渐变背景，带柔和光斑；背景铺满 safe area，内容保持在安全区内。
struct OrbitBackground<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                LinearGradient(
                    colors: [
                        OrbitTheme.backgroundTop,
                        OrbitTheme.backgroundMiddle,
                        OrbitTheme.backgroundBottom
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 左上靛蓝光斑
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                gradient: Gradient(colors: [
                                    OrbitTheme.indigo.opacity(0.20),
                                    Color.clear
                                ]),
                                center: .center,
                                startRadius: 0,
                                endRadius: 140
                            )
                        )
                        .frame(width: 280, height: 280)
                        .blur(radius: 60)
                        .offset(x: -70, y: -60)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                // 右下薄荷光斑
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                gradient: Gradient(colors: [
                                    OrbitTheme.mint.opacity(0.18),
                                    Color.clear
                                ]),
                                center: .center,
                                startRadius: 0,
                                endRadius: 120
                            )
                        )
                        .frame(width: 240, height: 240)
                        .blur(radius: 70)
                        .offset(x: 60, y: 40)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .ignoresSafeArea()
        )
    }
}
