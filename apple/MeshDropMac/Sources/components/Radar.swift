import SwiftUI
import MeshDropKit

enum RadarVariant { case sweep, pulse, grid, orbit }

struct Radar: View {
    var devices: [MockDevice] = []
    var variant: RadarVariant = .sweep
    var selectedDeviceID: String? = nil
    var staticTime: Double? = nil
    var onSelect: (String) -> Void = { _ in }
    var onFiles: (String, [URL]) -> Void = { _, _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var targetedID: String? = nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || staticTime != nil)) { context in
            GeometryReader { geometry in
                let side = max(0, min(geometry.size.width, geometry.size.height))
                let center = CGPoint(x: side / 2, y: side / 2)
                let radius = max(0, side / 2 - 26)
                let time = staticTime ?? context.date.timeIntervalSinceReferenceDate
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    MeshDropColor.accent.opacity(scheme == .dark ? 0.16 : 0.12),
                                    MeshDropColor.accent.opacity(0.02),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: radius
                            )
                        )
                        .frame(width: radius * 2, height: radius * 2)

                    ForEach([0.34, 0.67, 1.0], id: \.self) { fraction in
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        MeshDropColor.accent.opacity(0.24),
                                        MeshDropColor.divider
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                            .frame(width: radius * 2 * fraction, height: radius * 2 * fraction)
                    }

                    if variant == .sweep, !reduceMotion {
                        let sweepAngle = time.truncatingRemainder(dividingBy: 7.0) / 7.0 * 360
                        AngularGradient(
                            gradient: Gradient(colors: [
                                .clear,
                                MeshDropColor.accent.opacity(0.02),
                                MeshDropColor.accent.opacity(0.18)
                            ]),
                            center: .center,
                            startAngle: .degrees(sweepAngle - 55),
                            endAngle: .degrees(sweepAngle)
                        )
                        .clipShape(Circle())
                        .frame(width: radius * 2, height: radius * 2)
                        .allowsHitTesting(false)
                    }

                    ForEach(devices) { device in
                        let angle = device.angle * .pi / 180 - .pi / 2
                        let distance = radius * min(0.76, max(0.54, device.dist))
                        let point = CGPoint(x: center.x + cos(angle) * distance,
                                            y: center.y + sin(angle) * distance)
                        let isSelected = device.id == selectedDeviceID || device.id == targetedID

                        if isSelected {
                            Path { path in
                                path.move(to: center)
                                path.addLine(to: point)
                            }
                            .stroke(MeshDropColor.accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                        }

                        Button { onSelect(device.id) } label: {
                            VStack(spacing: 6) {
                                Avatar(
                                    initials: device.initials,
                                    color: device.color,
                                    size: 38,
                                    ring: true,
                                    ringColor: isSelected ? MeshDropColor.accent : Color.white.opacity(0.6)
                                )
                                .scaleEffect(device.id == targetedID ? 1.12 : 1.0)
                                Text(device.who)
                                    .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                                    .foregroundStyle(MeshDropColor.textPrimary)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .dropletCapsule(tint: isSelected ? MeshDropColor.accent : nil)
                            }
                            .frame(width: 128)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(device.name)
                        .accessibilityLabel(device.who)
                        .dropDestination(for: URL.self) { urls, _ in
                            let files = urls.filter(\.isFileURL)
                            guard !files.isEmpty else { return false }
                            onFiles(device.id, files)
                            return true
                        } isTargeted: { targeted in
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                                targetedID = targeted ? device.id : (targetedID == device.id ? nil : targetedID)
                            }
                        }
                        .position(x: point.x, y: point.y + 12)
                    }

                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 58, height: 58)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                            .shadow(color: Color(hex: 0x0284C7, opacity: 0.35), radius: 12, x: 0, y: 5)
                        Image(systemName: "laptopcomputer")
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: side, height: side)
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
            }
        }
    }
}
