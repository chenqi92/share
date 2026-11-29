import SwiftUI
import MeshDropKit

/// 全局水滴玻璃确认浮层：
/// - 陌生设备首次连接：单卡确认（点「允许并记住」即双向互信，且同连接携带的文件直接自动接收，不再弹二次确认框）。
/// - 文件接收确认（仅在用户手动关闭“已信任设备自动接收”时才会展示）：支持单点接收或一键全部接收。
struct GlobalOverlay: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared

    var body: some View {
        ZStack {
            if let pairing = state.enginePairing {
                scrim
                pairingCard(pairing)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            } else if let offer = state.engineOffer {
                scrim
                offerCard(offer)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: state.enginePairing?.id)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: state.engineOffer?.id)
    }

    private var scrim: some View {
        Rectangle()
            .fill(Color.black.opacity(0.32))
            .ignoresSafeArea()
    }

    private func pairingCard(_ p: MockPendingPairing) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Avatar(initials: String(p.peer.prefix(2)).uppercased(), color: Color(hex: 0x7DD3FC), size: 42, ring: true, ringColor: MeshDropColor.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.deviceName)
                        .font(MeshDropFont.body(size: 15, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    Text(p.peer)
                        .font(MeshDropFont.mono(size: 11))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                Spacer()
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(MeshDropColor.accent)
            }

            Text(p.fingerprint)
                .font(MeshDropFont.mono(size: 11.5, weight: .medium))
                .foregroundStyle(MeshDropColor.textSecondary)
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(MeshDropColor.cardBg2)
                )

            HStack(spacing: 10) {
                Spacer()
                dropletButton(String(localized: "receive.reject"), primary: false) {
                    state.rejectPairing(p.id)
                }
                dropletButton(String(localized: p.canRemember ? "pairing.allowRemember" : "overlay.pairing.thisTime"), primary: true) {
                    state.acceptPairing(p.id, trust: p.canRemember)
                }
            }
        }
        .padding(22)
        .frame(width: 440)
        .waterDroplet(cornerRadius: 26)
    }

    private func offerCard(_ offer: MockPendingOffer) -> some View {
        let totalPending = engine.pendingFileOffers.count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Avatar(initials: String(offer.peer.prefix(2)).uppercased(), color: Color(hex: 0xA5B4FC),
                       size: 42, ring: true, ringColor: MeshDropColor.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(offer.peer) · \(offer.deviceName)")
                        .font(MeshDropFont.body(size: 15, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    Text(offer.receivedAt)
                        .font(MeshDropFont.mono(size: 10.5))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                Spacer()
                if totalPending > 1 {
                    Chip(text: "+\(totalPending - 1)", tone: .lime, mono: true)
                }
            }

            offerPreview(offer)

            HStack(spacing: 10) {
                Spacer()
                dropletButton(String(localized: "receive.reject"), primary: false) {
                    state.respondToOffer(offer.id, accept: false)
                }
                if totalPending > 1 {
                    dropletButton("\(String(localized: "overlay.offer.accept")) (\(totalPending))", primary: true) {
                        engine.respondToAllFileOffers(accept: true)
                    }
                } else {
                    dropletButton(String(localized: "overlay.offer.accept"), primary: true) {
                        state.respondToOffer(offer.id, accept: true)
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 440)
        .waterDroplet(cornerRadius: 26)
    }

    @ViewBuilder
    private func offerPreview(_ offer: MockPendingOffer) -> some View {
        if offer.isImage {
            ImagePreview(url: nil, base64: offer.previewBase64, cornerRadius: 16)
                .frame(height: 210)
                .overlay(alignment: .bottomLeading) {
                    HStack {
                        Text(offer.fileName)
                            .font(MeshDropFont.body(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(offer.fileSize)
                            .font(MeshDropFont.mono(size: 10.5))
                            .opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(
                        LinearGradient(
                            colors: [.black.opacity(0.60), .clear],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            FileChip(
                name: offer.fileName,
                size: offer.fileSize,
                ext: (offer.fileName as NSString).pathExtension.lowercased()
            )
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(MeshDropColor.cardBg2)
            )
        }
    }

    @ViewBuilder
    private func dropletButton(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(MeshDropFont.body(size: 13, weight: .semibold))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .foregroundStyle(primary ? Color.white : MeshDropColor.textPrimary)
                .background {
                    if primary {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.38), lineWidth: 1)
                            )
                            .shadow(color: Color(hex: 0x0284C7, opacity: 0.35), radius: 8, x: 0, y: 4)
                    } else {
                        Capsule(style: .continuous)
                            .fill(MeshDropColor.cardBg2)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(MeshDropColor.divider, lineWidth: 1)
                            )
                    }
                }
        }
        .buttonStyle(.plain)
    }
}
