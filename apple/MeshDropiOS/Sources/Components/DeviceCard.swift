import SwiftUI

public struct DeviceCard: View {
    let device: MockDevice
    var selected: Bool = false
    var dense: Bool = false
    var unreadCount: Int = 0

    @Environment(\.colorScheme) private var scheme

    public init(_ device: MockDevice, selected: Bool = false, dense: Bool = false, unreadCount: Int = 0) {
        self.device = device
        self.selected = selected
        self.dense = dense
        self.unreadCount = unreadCount
    }

    public var body: some View {
        HStack(spacing: 12) {
            Avatar(initials: device.initials, color: device.color,
                   size: dense ? 30 : 36, online: device.isOnline)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.who)
                        .font(MeshDropFont.body(14.5, weight: .semibold))
                        .foregroundStyle(textPrimary)
                        .lineLimit(1)
                    KindGlyph(device.kind, size: 10.5)
                    if device.isVPN {
                        Text("直连")
                            .font(MeshDropFont.mono(8.5, weight: .bold))
                            .foregroundStyle(MeshDropColor.limeDeep)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(MeshDropColor.lime.opacity(0.18), in: Capsule())
                    }
                }
                Text(device.hostIP.isEmpty ? device.os : "\(device.os) · \(device.hostIP)")
                    .font(MeshDropFont.mono(10.5))
                    .foregroundStyle(textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            if unreadCount > 0 {
                Text("\(unreadCount)")
                    .font(MeshDropFont.mono(10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(MeshDropColor.limeDeep))
            } else {
                Circle()
                    .fill(device.isOnline ? MeshDropColor.online : textMuted.opacity(0.35))
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, dense ? 9 : 12)
        .liquidGlass(.rect(18), tint: selected ? MeshDropColor.lime : nil)
    }

    private var textPrimary: Color { scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink }
    private var textMuted:   Color { scheme == .dark ? Color.white.opacity(0.55) : MeshDropColor.ink45 }
}
