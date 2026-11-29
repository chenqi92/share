import SwiftUI

/// MeshDrop 冰川水滴（Glacier Liquid Glass）iOS / iPadOS 色彩规范。
public enum MeshDropColor {

    // MARK: - Light

    public static let ink     = Color(red: 0x0B/255, green: 0x19/255, blue: 0x2C/255)
    public static let ink80   = Color(red: 0x0B/255, green: 0x19/255, blue: 0x2C/255).opacity(0.80)
    public static let ink60   = Color(red: 0x0B/255, green: 0x19/255, blue: 0x2C/255).opacity(0.64)
    public static let ink45   = Color(red: 0x0B/255, green: 0x19/255, blue: 0x2C/255).opacity(0.44)
    public static let ink30   = Color(red: 0x0B/255, green: 0x19/255, blue: 0x2C/255).opacity(0.28)
    public static let ink12   = Color(red: 0x0E/255, green: 0x41/255, blue: 0x73/255).opacity(0.12)
    public static let ink06   = Color(red: 0x0E/255, green: 0x41/255, blue: 0x73/255).opacity(0.06)

    public static let paper   = Color(red: 0xEE/255, green: 0xF4/255, blue: 0xFA/255)
    public static let paper2  = Color(red: 0xE2/255, green: 0xEC/255, blue: 0xF6/255)
    public static let card    = Color.white.opacity(0.80)
    public static let line    = Color(red: 0x0F/255, green: 0x29/255, blue: 0x42/255).opacity(0.09)

    // MARK: - Dark

    public static let dink    = Color(red: 0x07/255, green: 0x0D/255, blue: 0x17/255)
    public static let dink2   = Color(red: 0x10/255, green: 0x1C/255, blue: 0x30/255).opacity(0.76)
    public static let dink3   = Color(red: 0x18/255, green: 0x28/255, blue: 0x42/255).opacity(0.78)
    public static let dpaper  = Color(red: 0xF0/255, green: 0xF6/255, blue: 0xFC/255)
    public static let dline   = Color.white.opacity(0.11)

    // MARK: - Glacier Droplet Accents

    public static let lime       = Color(red: 0x0E/255, green: 0xA5/255, blue: 0xE9/255)
    public static let limeDeep   = Color(red: 0x02/255, green: 0x84/255, blue: 0xC7/255)
    public static let flame      = Color(red: 0x06/255, green: 0xB6/255, blue: 0xD4/255)
    public static let flameDeep  = Color(red: 0x08/255, green: 0x91/255, blue: 0xB2/255)
    public static let sky        = Color(red: 0x63/255, green: 0x66/255, blue: 0xF1/255)
    public static let online     = Color(red: 0x10/255, green: 0xB9/255, blue: 0x81/255)
    public static let error      = Color(red: 0xEF/255, green: 0x44/255, blue: 0x44/255)
}

public func meshColor(_ scheme: ColorScheme, light: Color, dark: Color) -> Color {
    scheme == .dark ? dark : light
}

public extension EnvironmentValues {
    var meshBackground: Color { colorScheme == .dark ? MeshDropColor.dink   : MeshDropColor.paper }
    var meshSurface:    Color { colorScheme == .dark ? MeshDropColor.dink2  : MeshDropColor.card  }
    var meshSurface2:   Color { colorScheme == .dark ? MeshDropColor.dink3  : MeshDropColor.paper2 }
    var meshInk:        Color { colorScheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink   }
    var meshMuted:      Color { colorScheme == .dark ? Color.white.opacity(0.50) : MeshDropColor.ink45 }
    var meshHairline:   Color { colorScheme == .dark ? MeshDropColor.dline  : MeshDropColor.line  }
    var meshOutgoingFill: Color {
        colorScheme == .dark
            ? Color(red: 0x03/255, green: 0x69/255, blue: 0xA1/255).opacity(0.78)
            : MeshDropColor.limeDeep
    }
    var meshOutgoingText: Color { .white }
    var meshLimeWash: Color { colorScheme == .dark ? MeshDropColor.lime.opacity(0.20) : MeshDropColor.lime.opacity(0.14) }
    var meshLimeWashSoft: Color { colorScheme == .dark ? MeshDropColor.lime.opacity(0.12) : MeshDropColor.lime.opacity(0.08) }
}
