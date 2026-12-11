import SwiftUI

/// 与 Android `Theme.kt` 保持一致的配色
enum OrbitTheme {
    static let indigo = Color(hex: 0x5B6EF5)
    static let mist = Color(hex: 0xF4F7FC)
    static let ink = Color(hex: 0x1D2433)
    static let subInk = Color(hex: 0x6B7385)
    static let mint = Color(hex: 0x4FBFA3)
    static let amber = Color(hex: 0xE0A34C)
    static let primaryContainer = Color(hex: 0xE4E8FF)
    static let surfaceVariant = Color(hex: 0xEFF2F9)
    static let outline = Color(hex: 0xD8DEEA)
    static let error = Color(hex: 0xC4655A)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
