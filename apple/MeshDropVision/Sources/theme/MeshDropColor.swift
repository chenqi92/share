import SwiftUI

/// visionOS 空间冰川水滴色板。
enum MD {

    static let paper      = Color(red: 238/255, green: 244/255, blue: 250/255)
    static let paper2     = Color(red: 226/255, green: 236/255, blue: 246/255)
    static let card       = Color.white

    static let ink        = Color(red: 11/255, green: 25/255, blue: 44/255)
    static func ink(_ a: Double) -> Color { ink.opacity(a) }

    static let dink       = Color(red: 7/255, green: 13/255, blue: 23/255)
    static let dink2      = Color(red: 16/255, green: 28/255, blue: 48/255)
    static let dink3      = Color(red: 24/255, green: 40/255, blue: 66/255)
    static let dpaper     = Color(red: 240/255, green: 246/255, blue: 252/255)
    static func dpaper(_ a: Double) -> Color { dpaper.opacity(a) }
    static let dline      = Color.white.opacity(0.12)

    static let lime       = Color(red: 56/255, green: 189/255, blue: 248/255)
    static let limeDeep   = Color(red: 14/255, green: 165/255, blue: 233/255)
    static let flame      = Color(red: 34/255, green: 211/255, blue: 238/255)
    static let flameDeep  = Color(red: 6/255, green: 182/255, blue: 212/255)
    static let sky        = Color(red: 129/255, green: 140/255, blue: 248/255)
    static let error      = Color(red: 248/255, green: 113/255, blue: 113/255)

    static let glassTint        = Color(red: 56/255, green: 189/255, blue: 248/255).opacity(0.06)
    static let glassStroke      = Color.white.opacity(0.18)
    static let glassStrokeHi    = Color.white.opacity(0.36)
    static let glassFloorTint   = Color(red: 4/255, green: 12/255, blue: 24/255).opacity(0.24)
}

struct MDPassthroughBackground: View {
    let hue: Double

    init(hue: Double = 205) { self.hue = hue }

    var body: some View {
        ZStack {
            LinearGradient(colors: [
                Color(hue: hue/360, saturation: 0.36, brightness: 0.12),
                Color(hue: (hue+12)/360, saturation: 0.28, brightness: 0.07),
                Color(hue: (hue+24)/360, saturation: 0.18, brightness: 0.04),
            ], startPoint: .top, endPoint: .bottom)

            RadialGradient(colors: [
                MD.lime.opacity(0.12),
                Color.clear,
            ], center: UnitPoint(x: 0.18, y: 0.22), startRadius: 40, endRadius: 600)

            RadialGradient(colors: [
                MD.sky.opacity(0.09),
                Color.clear,
            ], center: UnitPoint(x: 0.88, y: 0.75), startRadius: 40, endRadius: 460)
        }
        .ignoresSafeArea()
    }
}
