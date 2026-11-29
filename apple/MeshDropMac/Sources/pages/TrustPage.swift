import SwiftUI
import MeshDropKit

struct TrustPage: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 14) {
                if state.engineTrusted.isEmpty {
                    Text("trust.empty")
                        .font(MeshDropFont.body(size: 13))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                        .waterDroplet(cornerRadius: 20)
                } else {
                    VStack(spacing: 10) {
                        ForEach(state.engineTrusted) { t in
                            row(t)
                        }
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func row(_ t: MockTrustedDevice) -> some View {
        HStack(spacing: 14) {
            Avatar(initials: String(t.who.prefix(2)), color: avatar(for: t.kind), size: 36)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.name)
                        .font(MeshDropFont.body(size: 13.5, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    Circle()
                        .fill(t.online ? MeshDropColor.online : MeshDropColor.textMuted)
                        .frame(width: 6, height: 6)
                }
                Text(t.fingerprint)
                    .font(MeshDropFont.mono(size: 11))
                    .foregroundStyle(MeshDropColor.textMuted)
                    .lineLimit(1)
            }
            Spacer()
            Text(t.lastSeen)
                .font(MeshDropFont.mono(size: 11))
                .foregroundStyle(MeshDropColor.textMuted)
            Button {
                state.revokeTrust(fingerprint: t.id)
            } label: {
                Text("trust.revoke")
                    .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                    .foregroundStyle(MeshDropColor.error)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .dropletCapsule()
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .waterDroplet(cornerRadius: 18)
    }

    private func avatar(for kind: DeviceKind) -> Color {
        switch kind {
        case .mac:     return Color(hex: 0xBAE6FD)
        case .ios:     return Color(hex: 0x99F6E4)
        case .ipad:    return Color(hex: 0xC7D2FE)
        case .android: return Color(hex: 0xA7F3D0)
        case .win:     return Color(hex: 0xDDD6FE)
        }
    }
}
