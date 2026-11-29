import SwiftUI

/// 清透冰川水滴（Glacier Liquid Glass）跨平台光学表面与流体底景系统。
/// 适用于 iOS / iPadOS / macOS / tvOS / visionOS：
/// - 26.0+ 优先叠加原生 `.glassEffect` 折射层；
/// - 14.0+ / 17.0+ 采用多层半透明毛玻璃 + 顶部高光折射边（Specular Rim）+ 内部微光体积渐变 + 底部漫射水滴投影。
public struct GlacierBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    public init() {}

    public var body: some View {
        ZStack {
            (scheme == .dark
             ? Color(red: 0.027, green: 0.051, blue: 0.090)
             : Color(red: 0.933, green: 0.957, blue: 0.980))

            GeometryReader { geo in
                let w = max(geo.size.width, 320)
                let h = max(geo.size.height, 320)
                ZStack {
                    RadialGradient(
                        colors: [
                            Color(red: 0.055, green: 0.647, blue: 0.914).opacity(scheme == .dark ? 0.22 : 0.18),
                            .clear
                        ],
                        center: .topLeading,
                        startRadius: 10,
                        endRadius: max(w, h) * 0.72
                    )
                    RadialGradient(
                        colors: [
                            Color(red: 0.388, green: 0.400, blue: 0.945).opacity(scheme == .dark ? 0.14 : 0.10),
                            .clear
                        ],
                        center: .topTrailing,
                        startRadius: 20,
                        endRadius: max(w, h) * 0.64
                    )
                    RadialGradient(
                        colors: [
                            Color(red: 0.078, green: 0.722, blue: 0.651).opacity(scheme == .dark ? 0.12 : 0.10),
                            .clear
                        ],
                        center: .bottom,
                        startRadius: 20,
                        endRadius: max(w, h) * 0.68
                    )
                }
            }
        }
        .ignoresSafeArea()
    }
}

public struct WaterDropletModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S
    let tint: Color?
    let elevated: Bool

    public init(shape: S, tint: Color? = nil, elevated: Bool = true) {
        self.shape = shape
        self.tint = tint
        self.elevated = elevated
    }

    public func body(content: Content) -> some View {
        baseGlass(content)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: scheme == .dark
                            ? [
                                Color.white.opacity(0.26),
                                (tint ?? Color(red: 0.220, green: 0.741, blue: 0.973)).opacity(0.18),
                                Color.white.opacity(0.05)
                              ]
                            : [
                                Color.white.opacity(0.95),
                                (tint ?? Color(red: 0.055, green: 0.647, blue: 0.914)).opacity(0.20),
                                Color.white.opacity(0.40)
                              ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .background {
                if elevated {
                    shape
                        .fill(scheme == .dark ? Color.black.opacity(0.22) : Color.white.opacity(0.01))
                        .shadow(
                            color: scheme == .dark
                                ? Color.black.opacity(0.36)
                                : Color(red: 0.055, green: 0.255, blue: 0.451).opacity(0.08),
                            radius: 16,
                            x: 0,
                            y: 6
                        )
                }
            }
    }

    @ViewBuilder
    private func baseGlass(_ content: Content) -> some View {
        let caustic = LinearGradient(
            colors: scheme == .dark
                ? [
                    (tint ?? Color(red: 0.102, green: 0.165, blue: 0.267)).opacity(tint == nil ? 0.66 : 0.34),
                    Color(red: 0.055, green: 0.090, blue: 0.153).opacity(0.50)
                  ]
                : [
                    Color.white.opacity(0.82),
                    (tint ?? Color(red: 0.925, green: 0.969, blue: 1.0)).opacity(tint == nil ? 0.58 : 0.22)
                  ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        #if compiler(>=6.2) && !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, *) {
            content
                .background(caustic, in: shape)
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .background(caustic, in: shape)
        }
        #else
        content
            .background(.ultraThinMaterial, in: shape)
            .background(caustic, in: shape)
        #endif
    }
}

public extension View {
    @ViewBuilder
    func liquidGlass<S: InsettableShape>(in shape: S) -> some View {
        modifier(WaterDropletModifier(shape: shape))
    }

    func waterDroplet(cornerRadius: CGFloat = 22, tint: Color? = nil, elevated: Bool = true) -> some View {
        modifier(WaterDropletModifier(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            tint: tint,
            elevated: elevated
        ))
    }

    func dropletCapsule(tint: Color? = nil, elevated: Bool = false) -> some View {
        modifier(WaterDropletModifier(
            shape: Capsule(style: .continuous),
            tint: tint,
            elevated: elevated
        ))
    }

    @ViewBuilder
    func liquidGlassContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if compiler(>=6.2) && !os(visionOS)
        if #available(iOS 26.0, macOS 26.0, tvOS 26.0, *) {
            GlassEffectContainer { content() }
        } else {
            ZStack { content() }
        }
        #else
        ZStack { content() }
        #endif
    }
}
