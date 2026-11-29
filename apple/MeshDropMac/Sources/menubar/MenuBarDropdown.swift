import SwiftUI
import AppKit
import MeshDropKit

struct MenuBarDropdown: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var engine = ShareEngine.shared
    @State private var targetedDeviceID: String? = nil
    @State private var hoveredRow: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MeshDropLockup(size: 18)
                Spacer()
                Chip(text: engine.routeLabel, tone: .lime, mono: true)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)

            VStack(alignment: .leading, spacing: 4) {
                if state.engineDevices.isEmpty {
                    Text(state.isScanning ? "menubar.scanning" : "menubar.noDevices")
                        .font(MeshDropFont.body(size: 12))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                } else {
                    ForEach(state.engineDevices.prefix(5)) { dev in
                        DeviceCard(
                            device: dev,
                            selected: false,
                            trusted: engine.trusted.contains { $0.fingerprint == dev.fingerprint },
                            isDropTargeted: targetedDeviceID == dev.id
                        )
                        .onTapGesture {
                            state.selectedDeviceID = dev.id
                            openMainWindow(tab: .chat)
                        }
                        .dropDestination(for: URL.self) { urls, _ in
                            let files = urls.filter(\.isFileURL)
                            guard !files.isEmpty else { return false }
                            state.sendFiles(toDeviceID: dev.id, fileURLs: files)
                            return true
                        } isTargeted: { targeted in
                            targetedDeviceID = targeted ? dev.id : nil
                        }
                    }
                }
            }
            .padding(.horizontal, 8)

            Divider().overlay(MeshDropColor.divider)

            VStack(spacing: 2) {
                actionRow(String(localized: "menubar.action.open"), "macwindow") { openMainWindow(tab: nil) }
                actionRow(String(localized: "menubar.action.clipboardHistory"), "doc.on.clipboard") { openMainWindow(tab: .clipboard) }
                actionRow(String(localized: "menubar.action.settings"), "gearshape") { openMainWindow(tab: .settings) }
                actionRow(String(localized: "menubar.action.quit"), "power") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
        }
        .frame(width: 332)
    }

    private func openMainWindow(tab: MainTab?) {
        if let tab { state.tab = tab }
        openWindow(id: "main")
        MeshDropAppDelegate.ensureMainWindowVisible()
    }

    @ViewBuilder
    private func actionRow(_ text: String, _ icon: String, action: @escaping () -> Void) -> some View {
        let isHovered = hoveredRow == icon
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(isHovered ? MeshDropColor.accent : MeshDropColor.textSecondary)
                Text(text)
                    .font(MeshDropFont.body(size: 12.5))
                    .foregroundStyle(MeshDropColor.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? MeshDropColor.accent.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredRow = hovering ? icon : (hoveredRow == icon ? nil : hoveredRow)
        }
    }
}
