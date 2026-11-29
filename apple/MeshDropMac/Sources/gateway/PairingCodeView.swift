import SwiftUI
import AppKit

/// Settings → Web 访问 段：开关、输入框与复制/刷新按钮统一采用 `MeshToggle` 与 `SettingsActionPill`。
struct PairingCodeView: View {
    @EnvironmentObject var gateway: GatewayService
    @State private var portText: String = "7384"

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("gateway.entry")
                    .font(MeshDropFont.body(size: 13, weight: .medium))
                    .foregroundStyle(MeshDropColor.textPrimary)
                Spacer()
                MeshToggle(on: Binding(
                    get: { gateway.enabled },
                    set: { gateway.toggle(enabled: $0) }
                ))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Rectangle().fill(MeshDropColor.divider.opacity(0.6)).frame(height: 1).padding(.horizontal, 16)

            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("URL")
                            .font(MeshDropFont.mono(size: 10.5, weight: .bold))
                            .foregroundStyle(MeshDropColor.textMuted)
                        HStack(spacing: 8) {
                            Text(gateway.displayURL)
                                .font(MeshDropFont.mono(size: 13, weight: .semibold))
                                .foregroundStyle(MeshDropColor.textPrimary)
                                .textSelection(.enabled)
                            SettingsActionPill(title: "复制", icon: "doc.on.doc") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(gateway.displayURL, forType: .string)
                            }
                        }
                        Text(gateway.isRunning
                             ? String(format: String(localized: "gateway.running"), "\(gateway.port)")
                             : (gateway.enabled ? String(localized: "gateway.notRunning") : String(localized: "gateway.off")))
                            .font(MeshDropFont.mono(size: 10.5))
                            .foregroundStyle(gateway.isRunning ? MeshDropColor.online : MeshDropColor.textMuted)
                    }
                    Spacer()

                    VStack(alignment: .trailing, spacing: 5) {
                        Text("gateway.pairingCode")
                            .font(MeshDropFont.mono(size: 10.5, weight: .bold))
                            .foregroundStyle(MeshDropColor.textMuted)
                        HStack(spacing: 8) {
                            Text(gateway.displayCode)
                                .font(MeshDropFont.display(size: 20, weight: .bold))
                                .tracking(3)
                                .foregroundStyle(MeshDropColor.accent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .waterDroplet(cornerRadius: 10, tint: MeshDropColor.accent, elevated: false)
                            SettingsActionPill(title: "刷新", icon: "arrow.clockwise") {
                                gateway.rotateCode()
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)

                HStack(spacing: 10) {
                    Text("gateway.port")
                        .font(MeshDropFont.body(size: 12.5, weight: .medium))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    TextField("", text: $portText, onCommit: {
                        if let n = UInt16(portText.trimmingCharacters(in: .whitespaces)), n > 0 {
                            gateway.setPort(n)
                        } else {
                            portText = "\(gateway.port)"
                        }
                    })
                    .textFieldStyle(.plain)
                    .font(MeshDropFont.mono(size: 12, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(width: 84)
                    .waterDroplet(cornerRadius: 9, elevated: false)
                    Spacer()
                    Text("gateway.codeHint")
                        .font(MeshDropFont.body(size: 11))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
            }
            .padding(.top, 12)
        }
        .onAppear { portText = "\(gateway.port)" }
    }
}
