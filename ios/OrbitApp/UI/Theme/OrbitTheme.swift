import SwiftUI
import UIKit

/// 与 Android `Theme.kt` 保持品牌一致，同时按 iOS 规范提供浅色/深色两套语义色。
///
/// 使用原则：
/// - 背景、卡片、分隔线、文字一律使用这里的语义色，不写死 `Color.white/black`。
/// - `indigo/mint/amber/error` 是填充色；在文字/图标上优先使用带 `Text` 后缀的高对比版本。
/// - 颜色由 `UITraitCollection` 动态解析，系统切换外观时 SwiftUI 会自动重绘。
enum OrbitTheme {
    // MARK: - 品牌填充色

    /// 主品牌色：保持与 Android 一致，按钮上配白色文字（16pt semibold，满足 3:1 大字要求）。
    static let indigo = Color(hex: 0x5B6EF5)
    /// 强调色文字/图标：深色模式下提亮，保证在小字号下仍有足够对比度。
    static let accent = Color(light: 0x4658D8, dark: 0xA8B4FF)

    static let mint = Color(light: 0x4FBFA3, dark: 0x5FC9AE)
    static let mintText = Color(light: 0x1E8B70, dark: 0x7CE2C8)

    static let amber = Color(light: 0xE0A34C, dark: 0xE9AE5F)
    static let amberText = Color(light: 0xA96C16, dark: 0xF2BE6B)

    static let error = Color(light: 0xC4655A, dark: 0xD96A5C)
    static let errorText = Color(light: 0xA9483D, dark: 0xFF9A8B)

    // MARK: - 文字与表面

    static let ink = Color(light: 0x1D2433, dark: 0xF3F6FF)
    static let subInk = Color(light: 0x6B7385, dark: 0xAAB4C8)

    /// 加载页底色、通用浅底。
    static let mist = Color(light: 0xF4F7FC, dark: 0x0D1424)
    /// 禁用按钮、选中档位底色。
    static let primaryContainer = Color(light: 0xE4E8FF, dark: 0x283255)
    /// 统计格、未选中档位底色。
    static let surfaceVariant = Color(light: 0xEFF2F9, dark: 0x1E283C)
    /// 分隔线、未选中勾选框。
    static let outline = Color(light: 0xD8DEEA, dark: 0x3B4760)

    /// 玻璃卡片填充：浅色半透明白，深色半透明抬升面。
    static let cardFill = Color(light: 0xFFFFFF, dark: 0x1A2337,
                                lightAlpha: 0.80, darkAlpha: 0.86)
    static let cardBorder = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                  lightAlpha: 0.90, darkAlpha: 0.10)

    // MARK: - 背景渐变

    static let backgroundTop = Color(light: 0xF8FAFE, dark: 0x0B1120)
    static let backgroundMiddle = Color(light: 0xF1F5FC, dark: 0x111A2D)
    static let backgroundBottom = Color(light: 0xF7F5FE, dark: 0x141B30)

    // MARK: - 液态玻璃导航层

    static let glassOverlay = Color(light: 0xFFFFFF, dark: 0x0E172A,
                                    lightAlpha: 0.55, darkAlpha: 0.48)
    static let glassStroke = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                   lightAlpha: 0.95, darkAlpha: 0.14)
    static let glassHighlight = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                      lightAlpha: 0.90, darkAlpha: 0.18)

    static let lensStart = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                 lightAlpha: 0.78, darkAlpha: 0.12)
    static let lensSelectedEnd = Color(light: 0xFFFFFF, dark: 0x5B6EF5,
                                       lightAlpha: 0.38, darkAlpha: 0.32)
    static let lensUnselectedEnd = Color(light: 0xE8F0FF, dark: 0xFFFFFF,
                                         lightAlpha: 0.30, darkAlpha: 0.05)
    static let lensStrokeSelected = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                          lightAlpha: 0.85, darkAlpha: 0.16)
    static let lensStrokeNormal = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                        lightAlpha: 0.60, darkAlpha: 0.08)
    static let lensGlow = Color(light: 0xFFFFFF, dark: 0xA8B4FF,
                                lightAlpha: 0.45, darkAlpha: 0.22)
    static let selectionStroke = Color(light: 0xFFFFFF, dark: 0xFFFFFF,
                                       lightAlpha: 0.60, darkAlpha: 0.12)

    /// 品牌填充色上的固定前景（靛蓝按钮/选中 chip/进行中卡片，两种模式均为白字）。
    static let onBrand = Color.white

    /// Toast 彩色底上的文字：浅色底用白字，深色模式状态色变亮后改用深字。
    static let toastText = Color(light: 0xFFFFFF, dark: 0x101728)
}

extension Color {
    /// 固定 8 位 RGB 十六进制颜色（不随外观变化）。
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// 按 `UITraitCollection.userInterfaceStyle` 动态解析的语义色。
    init(light: UInt32,
         dark: UInt32,
         lightAlpha: CGFloat = 1,
         darkAlpha: CGFloat = 1) {
        let lightColor = UIColor(hex: light, alpha: lightAlpha)
        let darkColor = UIColor(hex: dark, alpha: darkAlpha)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
