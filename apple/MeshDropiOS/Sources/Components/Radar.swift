import SwiftUI
import MeshDropKit

public struct Radar: View {
    public enum Mode { case sweep, pulse }

    let devices: [MockDevice]
    var mode: Mode = .sweep
    var selectedDevice: MockDevice? = nil
    var meIP: String = "—"
    var diameter: CGFloat = 300
    var onSelect: ((MockDevice) -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    @State private var sweepAngle: Double = 0
    @State private var pulseStep: Double = 0

    public init(devices: [MockDevice], mode: Mode = .sweep,
                selectedDevice: MockDevice? = nil,
                meIP: String = "—",
                diameter: CGFloat = 300,
                onSelect: ((MockDevice) -> Void)? = nil) {
        self.devices = devices
        self.mode = mode
        self.selectedDevice = selectedDevice
        self.meIP = meIP
        self.diameter = diameter
        self.onSelect = onSelect
    }

    public var body: some View {
        ZStack {
            radarBackground
            radarRings
            if mode == .sweep {
                sweepArm
            }
            if let sel = selectedDevice {
                selectionLine(to: sel)
            }
            ForEach(devices) { d in
                deviceDot(d)
            }
            centerNode
        }
        .frame(width: diameter, height: diameter)
        .onAppear {
            withAnimation(.linear(duration: 5.5).repeatForever(autoreverses: false)) {
                sweepAngle = 360
            }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
                pulseStep = 1
            }
        }
    }

    private var ringColor: Color {
        scheme == .dark ? Color.white.opacity(0.14) : MeshDropColor.limeDeep.opacity(0.18)
    }

    private var radarBackground: some View {
        Circle()
            .fill(.ultraThinMaterial)
            .overlay(
                RadialGradient(
                    colors: [
                        MeshDropColor.lime.opacity(scheme == .dark ? 0.16 : 0.14),
                        .clear
                    ],
                    center: .center,
                    startRadius: 8,
                    endRadius: diameter * 0.5
                )
                .clipShape(Circle())
            )
            .overlay(
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(scheme == .dark ? 0.28 : 0.92),
                            MeshDropColor.lime.opacity(0.20),
                            Color.white.opacity(scheme == .dark ? 0.05 : 0.35)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.36 : 0.08), radius: 18, x: 0, y: 8)
    }

    private var radarRings: some View {
        ZStack {
            ForEach([0.68, 0.36], id: \.self) { factor in
                Circle()
                    .stroke(ringColor, lineWidth: 0.8)
                    .frame(width: diameter * factor, height: diameter * factor)
            }
        }
    }

    private var sweepArm: some View {
        AngularGradient(
            gradient: Gradient(stops: [
                .init(color: MeshDropColor.lime.opacity(0), location: 0.0),
                .init(color: MeshDropColor.lime.opacity(0.24), location: 0.12),
                .init(color: .clear, location: 0.22),
                .init(color: .clear, location: 1.0)
            ]),
            center: .center,
            startAngle: .degrees(0),
            endAngle: .degrees(360)
        )
        .clipShape(Circle())
        .frame(width: diameter, height: diameter)
        .rotationEffect(.degrees(sweepAngle))
        .allowsHitTesting(false)
    }

    private var centerNodeDiameter: CGFloat {
        min(56, max(40, diameter * 0.20))
    }

    private var dotAvatarSize: CGFloat {
        diameter < 220 ? 28 : 34
    }

    private func deviceOffset(_ d: MockDevice) -> CGPoint {
        let r = max(1, diameter / 2 - 32)
        let normDist = DuoLayoutPolicy.radarNormalizedDistance(d.dist, diameter: diameter)
        let angleRad = (d.angle - 90) * .pi / 180
        return CGPoint(
            x: cos(angleRad) * normDist * r,
            y: sin(angleRad) * normDist * r
        )
    }

    private func deviceDot(_ d: MockDevice) -> some View {
        let pt = deviceOffset(d)
        let isSel = selectedDevice?.id == d.id
        let avatarSize = dotAvatarSize

        return ZStack {
            Circle()
                .fill(MeshDropColor.lime.opacity(0.18))
                .frame(width: avatarSize + 14, height: avatarSize + 14)
                .scaleEffect(0.88 + 0.22 * pulseStep)
                .opacity(0.65 - 0.4 * pulseStep)

            Avatar(initials: d.initials, color: d.color, size: avatarSize, ring: isSel ? .lime : .none)

            Text(d.who)
                .font(MeshDropFont.body(diameter < 220 ? 10 : 11, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(
                        isSel ? MeshDropColor.lime : Color.white.opacity(scheme == .dark ? 0.16 : 0.75),
                        lineWidth: 0.8
                    )
                )
                .offset(x: 0, y: avatarSize * 0.5 + 10)
        }
        .offset(x: pt.x, y: pt.y)
        .onTapGesture { onSelect?(d) }
    }

    private var centerNode: some View {
        let size = centerNodeDiameter
        return ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [MeshDropColor.limeDeep, MeshDropColor.lime],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1))
                .shadow(color: MeshDropColor.limeDeep.opacity(0.35), radius: 10, x: 0, y: 4)
            Image(systemName: "iphone.radiowaves.left.and.right")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(.white)
        }
        .allowsHitTesting(false)
    }

    private func selectionLine(to d: MockDevice) -> some View {
        let pt = deviceOffset(d)

        return Path { p in
            p.move(to: CGPoint(x: diameter / 2, y: diameter / 2))
            p.addLine(to: CGPoint(x: diameter / 2 + pt.x, y: diameter / 2 + pt.y))
        }
        .stroke(MeshDropColor.lime.opacity(0.65), style: StrokeStyle(lineWidth: 1.3, dash: [4, 4]))
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }
}
