import SwiftUI
import MeshDropKit

struct DeviceCard: View {
    let device: MockDevice
    var selected: Bool = false
    var trusted: Bool = false
    var unreadCount: Int = 0
    var isDropTargeted: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Avatar(initials: device.initials, color: device.color, size: 34, ring: selected, ringColor: MeshDropColor.accent)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(device.who)
                        .font(MeshDropFont.body(size: 13.5, weight: selected ? .bold : .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                        .lineLimit(1)
                    if trusted {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(MeshDropColor.online)
                    }
                    if device.isVPN {
                        Text("直连")
                            .font(MeshDropFont.mono(size: 8.5, weight: .bold))
                            .foregroundStyle(Color(hex: 0x0284C7))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(hex: 0x0EA5E9, opacity: 0.16), in: Capsule())
                    }
                }
                HStack(spacing: 4) {
                    KindGlyph(kind: device.kind, size: 10)
                    Text(device.hostIP.isEmpty ? device.os : "\(device.os) · \(device.hostIP)")
                        .font(MeshDropFont.mono(size: 10))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if unreadCount > 0 {
                Text("\(unreadCount)")
                    .font(MeshDropFont.mono(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(MeshDropColor.accent, in: Capsule())
            } else if device.online {
                Circle()
                    .fill(MeshDropColor.online)
                    .frame(width: 7, height: 7)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDropTargeted ? MeshDropColor.limeFillSelected : (selected ? MeshDropColor.limeFill : .clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? MeshDropColor.accent : (selected ? MeshDropColor.accent.opacity(0.55) : .clear),
                    lineWidth: isDropTargeted ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
    }
}
