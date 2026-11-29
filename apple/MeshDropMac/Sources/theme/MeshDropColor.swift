import SwiftUI

/// MeshDrop 冰川水滴（Glacier Liquid Glass）跨模式色彩规范。
enum MeshDropColor {

    // MARK: ─── 深海冰岩墨色阶梯 ───────────────────────────

    static let ink   = Color(hex: 0x0B192C)
    static let ink80 = Color(hex: 0x0B192C, opacity: 0.80)
    static let ink60 = Color(hex: 0x0B192C, opacity: 0.64)
    static let ink45 = Color(hex: 0x0B192C, opacity: 0.44)
    static let ink30 = Color(hex: 0x0B192C, opacity: 0.28)
    static let ink12 = Color(hex: 0x0E4173, opacity: 0.12)
    static let ink06 = Color(hex: 0x0E4173, opacity: 0.06)

    // MARK: ─── 清透冰川浅色底景 ───────────────────────────

    static let paper  = Color(hex: 0xEEF4FA)
    static let paper2 = Color(hex: 0xE2ECF6)
    static let card   = Color(hex: 0xFFFFFF, opacity: 0.78)
    static let line   = Color(hex: 0x0F2942, opacity: 0.09)

    // MARK: ─── 深海冰渊暗色底景 ───────────────────────────

    static let dink   = Color(hex: 0x070D17)
    static let dink2  = Color(hex: 0x0E1829, opacity: 0.72)
    static let dink3  = Color(hex: 0x15233B, opacity: 0.78)
    static let dpaper = Color(hex: 0xF0F6FC)
    static let dline  = Color.white.opacity(0.11)

    // MARK: ─── 冰川水滴语义强调色（兼容既有引用名）──────────

    /// 主冰川水滴蓝青（原 lime 主按钮/选中态位置平滑升级）
    static let accent    = Color(hex: 0x0EA5E9)
    static let accentDeep = Color(hex: 0x0284C7)
    static let emerald   = Color(hex: 0x10B981)
    static let aqua      = Color(hex: 0x06B6D4)
    static let indigo    = Color(hex: 0x6366F1)

    static let lime      = Color.adaptive(light: Color(hex: 0x0284C7), dark: Color(hex: 0x38BDF8))
    static let limeDeep  = Color.adaptive(light: Color(hex: 0x0369A1), dark: Color(hex: 0x38BDF8))
    static let flame     = Color.adaptive(light: Color(hex: 0x0891B2), dark: Color(hex: 0x22D3EE))
    static let flameDeep = Color.adaptive(light: Color(hex: 0x0E7490), dark: Color(hex: 0x06B6D4))
    static let sky       = Color.adaptive(light: Color(hex: 0x4F46E5), dark: Color(hex: 0x818CF8))
    static let online    = Color.adaptive(light: Color(hex: 0x059669), dark: Color(hex: 0x34D399))
    static let error     = Color.adaptive(light: Color(hex: 0xDC2626), dark: Color(hex: 0xF87171))

    // MARK: ─── 自适应语义表面 ──────────────────────────────

    static let background = Color.adaptive(light: paper, dark: dink)
    static let cardBg     = Color.adaptive(light: Color.white.opacity(0.76), dark: Color(hex: 0x101C30, opacity: 0.68))
    static let cardBg2    = Color.adaptive(light: Color(hex: 0xE5EFFA, opacity: 0.72), dark: Color(hex: 0x182842, opacity: 0.68))
    static let textPrimary = Color.adaptive(light: ink, dark: dpaper)
    static let textSecondary = Color.adaptive(
        light: ink60,
        dark: Color(hex: 0xE2EEFC, opacity: 0.70)
    )
    static let textMuted = Color.adaptive(
        light: ink45,
        dark: Color(hex: 0xE2EEFC, opacity: 0.46)
    )
    static let divider = Color.adaptive(light: line, dark: dline)
    static let rimHighlight = Color.adaptive(
        light: Color.white.opacity(0.92),
        dark: Color.white.opacity(0.22)
    )

    static let outgoingBubble = Color.adaptive(
        light: Color(hex: 0x0284C7),
        dark: Color(hex: 0x0369A1, opacity: 0.72)
    )
    static let outgoingText = Color.white

    static let incomingBubble = Color.adaptive(
        light: Color.white.opacity(0.84),
        dark: Color(hex: 0x132036, opacity: 0.76)
    )

    static let limeFill = Color.adaptive(
        light: Color(hex: 0x0EA5E9, opacity: 0.14),
        dark: Color(hex: 0x38BDF8, opacity: 0.16)
    )

    static let limeFillSelected = Color.adaptive(
        light: Color(hex: 0x0EA5E9, opacity: 0.18),
        dark: Color(hex: 0x38BDF8, opacity: 0.22)
    )

    static let glassBg = Color.adaptive(
        light: Color.white.opacity(0.58),
        dark: Color(hex: 0x0B1526, opacity: 0.56)
    )

    static let primaryOnAccent = Color.adaptive(
        light: .white,
        dark: Color(hex: 0x041321)
    )
}

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >>  8) & 0xFF) / 255.0
        let b = Double( hex        & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }

    static func adaptive(light: Color, dark: Color) -> Color {
        Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil
            return NSColor(isDark ? dark : light)
        })
    }
}
