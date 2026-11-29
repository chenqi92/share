import SwiftUI
import MeshDropKit

struct FileOfferSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var vSize
    @EnvironmentObject var engine: ShareEngine

    var body: some View {
        NavigationStack {
            ZStack {
                GlacierBackdrop()

                if let real = engine.pendingFileOffers.first {
                    let offer = real.displayMock
                    let totalCount = engine.pendingFileOffers.count
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack(spacing: 12) {
                                Avatar(initials: Device.initials(real.peer.name),
                                       color: real.peer.displayMock.color, size: 44, ring: .lime, online: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(offer.peer)
                                        .font(MeshDropFont.body(16, weight: .semibold))
                                        .lineLimit(1)
                                    Text(offer.deviceName)
                                        .font(MeshDropFont.mono(11))
                                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.6) : MeshDropColor.ink60)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if totalCount > 1 {
                                    Chip("+\(totalCount - 1)", tone: .lime, mono: true)
                                }
                            }

                            fileCard(offer)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                        .padding(.bottom, 12)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .safeAreaInset(edge: .bottom) {
                        actionButtons(real: real, totalCount: totalCount)
                            .padding(.horizontal, 20)
                            .padding(.top, 8)
                            .padding(.bottom, 16)
                            .background(.ultraThinMaterial)
                    }
                    .mdFittingSheetDetents(preferredMinHeight: 360)
                } else {
                    VStack(spacing: 12) {
                        Text(MD("offer.empty.title"))
                            .font(MeshDropFont.body(15, weight: .semibold))
                        Button(MD("common.close")) { dismiss() }
                    }
                    .presentationDetents([.medium])
                }
            }
            .navigationTitle(MD("offer.title"))
            .navigationBarTitleDisplayMode(.inline)
            .mdSheetSymmetricMargins()
        }
    }

    private func actionButtons(real: PendingFileOffer, totalCount: Int) -> some View {
        HStack(spacing: 12) {
            Button {
                engine.respondToFileOffer(real.id, accept: false)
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
                if totalCount > 1 {
                    engine.respondToAllFileOffers(accept: true)
                } else {
                    engine.respondToFileOffer(real.id, accept: true)
                }
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down")
                    Text(totalCount > 1 ? "\(MD("common.accept")) (\(totalCount))" : MD("common.accept"))
                }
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
    }

    private func fileCard(_ offer: MockPendingOffer) -> some View {
        let ext = (offer.fileName as NSString).pathExtension
        let imageHeight: CGFloat = vSize == .compact ? 128 : 168
        return Group {
            if offer.isImage {
                ImagePreview(url: nil, base64: offer.previewBase64, cornerRadius: 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: imageHeight)
                    .overlay(alignment: .bottomLeading) {
                        HStack {
                            Text(offer.fileName)
                                .font(MeshDropFont.body(13, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(offer.fileSize)
                                .font(MeshDropFont.mono(11))
                        }
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(
                            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                HStack(spacing: 14) {
                    FileTile(ext: ext.isEmpty ? "FILE" : ext, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(offer.fileName)
                            .font(MeshDropFont.body(14.5, weight: .semibold))
                            .lineLimit(2)
                            .truncationMode(.middle)
                        Text(offer.fileSize)
                            .font(MeshDropFont.mono(11))
                            .foregroundStyle(scheme == .dark ? Color.white.opacity(0.6) : MeshDropColor.ink60)
                    }
                    Spacer()
                }
                .padding(14)
                .liquidGlass(.rect(18))
            }
        }
    }
}
