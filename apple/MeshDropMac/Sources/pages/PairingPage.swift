import SwiftUI
import MeshDropKit

struct PairingPage: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared
    @State private var requesting = Set<String>()
    @State private var results: [String: Bool] = [:]

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 18) {
                Text("pairing.title")
                    .font(MeshDropFont.display(size: 26, weight: .bold))
                    .foregroundStyle(MeshDropColor.textPrimary)

                VStack(alignment: .leading, spacing: 6) {
                    Text("pairing.thisDevice")
                        .font(MeshDropFont.mono(size: 10.5, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textMuted)
                    Text(state.localFingerprintFull)
                        .font(MeshDropFont.mono(size: 13, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                        .textSelection(.enabled)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .waterDroplet(cornerRadius: 18)

                let devices = engine.devices.filter { $0.discoveryEndpoint != nil }
                if devices.isEmpty {
                    Text("discovery.empty.title")
                        .font(MeshDropFont.body(size: 13))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .waterDroplet(cornerRadius: 18)
                } else {
                    VStack(spacing: 10) {
                        ForEach(devices, id: \.conversationID) { device in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(device.name)
                                        .font(MeshDropFont.body(size: 14, weight: .semibold))
                                        .foregroundStyle(MeshDropColor.textPrimary)
                                    Text(device.humanFingerprint)
                                        .font(MeshDropFont.mono(size: 11))
                                        .foregroundStyle(MeshDropColor.textMuted)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                if requesting.contains(device.fingerprint) {
                                    ProgressView().controlSize(.small)
                                    Text("pairing.waiting")
                                        .font(MeshDropFont.body(size: 12))
                                        .foregroundStyle(MeshDropColor.textSecondary)
                                } else if engine.trusted.contains(where: { $0.fingerprint == device.fingerprint }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "checkmark.shield.fill")
                                            .foregroundStyle(MeshDropColor.online)
                                        Text("receive.paired")
                                            .font(MeshDropFont.body(size: 12, weight: .semibold))
                                            .foregroundStyle(MeshDropColor.online)
                                    }
                                } else {
                                    Button {
                                        requesting.insert(device.fingerprint)
                                        Task {
                                            results[device.fingerprint] = await engine.requestPairing(to: device)
                                            requesting.remove(device.fingerprint)
                                        }
                                    } label: {
                                        Text("pairing.request")
                                            .font(MeshDropFont.body(size: 12, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 6)
                                            .background(MeshDropColor.accent, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                            .waterDroplet(cornerRadius: 18)
                        }
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
