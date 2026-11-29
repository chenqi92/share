import SwiftUI

/// tvOS 冰川水滴暗色环境色板。
enum MeshDropColor {
    static let ink   = Color(red: 0.043, green: 0.098, blue: 0.173)
    static let dink  = Color(red: 0.027, green: 0.051, blue: 0.090)
    static let dink2 = Color(red: 0.063, green: 0.110, blue: 0.188)
    static let dink3 = Color(red: 0.094, green: 0.157, blue: 0.259)

    static let dpaper      = Color(red: 0.941, green: 0.965, blue: 0.988)
    static let dpaperDim   = Color(red: 0.886, green: 0.933, blue: 0.988).opacity(0.68)
    static let dpaperMute  = Color(red: 0.886, green: 0.933, blue: 0.988).opacity(0.44)
    static let dline       = Color.white.opacity(0.12)
    static let dlineSoft   = Color.white.opacity(0.06)

    static let lime      = Color(red: 0.220, green: 0.741, blue: 0.973)
    static let limeDeep  = Color(red: 0.055, green: 0.647, blue: 0.914)
    static let limeWash  = Color(red: 0.220, green: 0.741, blue: 0.973).opacity(0.16)
    static let limeFill  = Color(red: 0.220, green: 0.741, blue: 0.973).opacity(0.28)

    static let flame      = Color(red: 0.133, green: 0.827, blue: 0.933)
    static let flameDeep  = Color(red: 0.024, green: 0.714, blue: 0.831)
    static let sky        = Color(red: 0.506, green: 0.549, blue: 0.973)
    static let error      = Color(red: 0.973, green: 0.443, blue: 0.443)

    /// 冰川深海客厅环境光主背景
    static func ambient() -> RadialGradient {
        RadialGradient(
            colors: [
                Color(red: 0.055, green: 0.165, blue: 0.282),
                Color(red: 0.031, green: 0.071, blue: 0.133),
                Color(red: 0.016, green: 0.035, blue: 0.067),
            ],
            center: .center,
            startRadius: 180,
            endRadius: 1200
        )
    }
}
