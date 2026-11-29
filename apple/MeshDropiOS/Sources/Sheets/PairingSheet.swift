import SwiftUI
import MeshDropKit

struct PairingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var engine: ShareEngine

    var body: some View {
        NavigationStack {
            ZStack {
                GlacierBackdrop()

                if let pending = engine.pendingPairings.first {
                    let mock = pending.peer.displayMock
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 12) {
                                Avatar(initials: mock.initials, color: mock.color, size: 46, ring: .lime, online: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pending.peer.name)
                                        .font(MeshDropFont.body(17, weight: .semibold))
                                        .lineLimit(1)
                                    Text(pending.peer.model ?? mock.os)
                                        .font(MeshDropFont.mono(11))
                                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.6) : MeshDropColor.ink60)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Image(systemName: "link.badge.plus")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(MeshDropColor.lime)
                            }

                            Text(pending.peer.humanFingerprint)
                                .font(MeshDropFont.mono(12.5, weight: .medium))
                                .textSelection(.enabled)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlass(.rect(16))
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                        .padding(.bottom, 12)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .safeAreaInset(edge: .bottom) {
                        HStack(spacing: 12) {
                            Button {
                                engine.respondToPairing(pending.id, decision: .reject)
                                dismiss()
                            } label: {
                                Text(MD("common.reject"))
                                    .font(MeshDropFont.body(15, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .liquidGlass(.capsule)
                            }
                            .buttonStyle(.plain)

                            Button {
                                engine.respondToPairing(pending.id, decision: pending.canRemember ? .trust : .allowOnce)
                                dismiss()
                            } label: {
                                Text(MD(pending.canRemember ? "pairing.primary.trust" : "pairing.once"))
                                    .font(MeshDropFont.body(15, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(
                                        Capsule().fill(
                                            LinearGradient(
                                                colors: [MeshDropColor.limeDeep, MeshDropColor.lime],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 16)
                        .background(.ultraThinMaterial)
                    }
                    .mdFittingSheetDetents(preferredMinHeight: 310)
                } else {
                    Text(MD("pairing.empty.title"))
                        .font(MeshDropFont.body(15, weight: .semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .presentationDetents([.medium])
                }
            }
            .navigationTitle(MD("pairing.title"))
            .navigationBarTitleDisplayMode(.inline)
            .mdSheetSymmetricMargins()
        }
    }
}
