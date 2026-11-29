import SwiftUI

enum MD {
    // OLED 深海暗底
    static let dink   = Color(red: 0x05/255.0, green: 0x0A/255.0, blue: 0x12/255.0)
    static let dink2  = Color(red: 0x0E/255.0, green: 0x18/255.0, blue: 0x29/255.0)
    static let dink3  = Color(red: 0x16/255.0, green: 0x25/255.0, blue: 0x3D/255.0)
    static let dpaper = Color(red: 0xF0/255.0, green: 0xF6/255.0, blue: 0xFC/255.0)

    // 冰川水滴强调色
    static let lime      = Color(red: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0)
    static let limeDeep  = Color(red: 0x0E/255.0, green: 0xA5/255.0, blue: 0xE9/255.0)
    static let flame     = Color(red: 0x22/255.0, green: 0xD3/255.0, blue: 0xEE/255.0)
    static let flameDeep = Color(red: 0x06/255.0, green: 0xB6/255.0, blue: 0xD4/255.0)
    static let sky       = Color(red: 0x81/255.0, green: 0x8C/255.0, blue: 0xF8/255.0)
    static let error     = Color(red: 0xF8/255.0, green: 0x71/255.0, blue: 0x71/255.0)

    static let dline = Color.white.opacity(0.12)
    static let muted = Color(red: 0xE2/255.0, green: 0xEE/255.0, blue: 0xFC/255.0).opacity(0.55)
    static let dim   = Color(red: 0xE2/255.0, green: 0xEE/255.0, blue: 0xFC/255.0).opacity(0.34)
    static let limeFill16 = Color(red: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0).opacity(0.18)
    static let limeFill10 = Color(red: 0x38/255.0, green: 0xBD/255.0, blue: 0xF8/255.0).opacity(0.11)
}

enum MDFont {
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    static func body(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}
