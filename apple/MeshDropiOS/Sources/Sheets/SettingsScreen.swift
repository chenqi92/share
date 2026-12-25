import SwiftUI
import UIKit
import MeshDropKit

struct SettingsScreen: View {
    var showsModalDismiss: Bool = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var engine: ShareEngine
    @State private var confirmingReset: Bool = false
    @State private var vpnPeerInput: String = ""

    private var me: MockMe { engine.displaySelf }

    private var appVersionLabel: String {
        let info = Bundle.main.infoDictionary
        let ver = info?["CFBundleShortVersionString"] as? String ?? "1.3.1"
        let build = info?["CFBundleVersion"] as? String ?? "11"
        return "\(ver) · build \(build)"
    }

    var body: some View {
        ZStack {
            (scheme == .dark ? MeshDropColor.dink : MeshDropColor.paper).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sectionHeader(MD("settings.section.visibility"))
                    visibilityCard
                    sectionHeader("跨网段与 IP 直连")
                    vpnCard
                    sectionHeader(MD("settings.section.security"))
                    securityCard
                    sectionHeader(MD("settings.section.behavior"))
                    behaviorCard
                    sectionHeader(MD("settings.section.about"))
                    aboutCard
                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .mdReadableColumn(maxWidth: 740)
            }
            .mdVerticalBarTitleEdge()
        }
        .navigationTitle(MD("settings.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsModalDismiss {
                ToolbarItem(placement: .topBarLeading) {
                    Button(MD("common.done")) { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func sectionHeader(_ s: String) -> some View {
        AsciiDivider(s)
    }

    private var visibilityCard: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $engine.visibleOnLan) {
                row(title: MD("settings.visibility.visible.title"),
                    detail: engine.visibleOnLan ? MD("settings.visibility.visible.detail.on") : MD("settings.visibility.visible.detail.off"))
            }
            .tint(MeshDropColor.lime)
            .padding(14)
            divider
            TransportSettingsView(engine: engine).padding(14)
            divider
            HStack {
                row(title: MD("settings.visibility.deviceName.title"), detail: me.name)
                Spacer()
                Image(systemName: "chevron.right").opacity(0.4)
            }
            .padding(14)
        }
        .background(sectionBg)
        .overlay(sectionBorder)
    }

    private var vpnCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !RegionCompliance.isMainlandChina {
                HStack {
                    Text("虚拟网卡接口")
                        .font(MeshDropFont.body(14, weight: .semibold))
                    Spacer()
                    Text(engine.vpnAddresses.isEmpty ? "未检测到" : engine.vpnAddresses.joined(separator: ", "))
                        .font(MeshDropFont.mono(11))
                        .foregroundStyle(engine.vpnAddresses.isEmpty ? .secondary : MeshDropColor.online)
                }
            }

            HStack(spacing: 8) {
                TextField("IP、网段（如 192.168.50.0/24）或主机名", text: $vpnPeerInput)
                    .font(MeshDropFont.mono(12))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))

                Button("添加") {
                    let raw = vpnPeerInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !raw.isEmpty, engine.addVPNPeer(raw) {
                        vpnPeerInput = ""
                    }
                }
                .font(MeshDropFont.body(13, weight: .semibold))
                .disabled(vpnPeerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            ForEach(engine.vpnPeers, id: \.self) { peer in
                HStack {
                    Image(systemName: "network")
                        .foregroundStyle(MeshDropColor.lime)
                    Text(peer)
                        .font(MeshDropFont.mono(12))
                    Spacer()
                    Button(role: .destructive) {
                        engine.removeVPNPeer(peer)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                    }
                }
            }
        }
        .padding(14)
        .background(sectionBg)
        .overlay(sectionBorder)
    }

    private var securityCard: some View {
        VStack(spacing: 0) {
            HStack {
                row(title: MD("settings.security.transport.title"), detail: MD("settings.security.transport.detail"))
                Spacer()
                Chip(MD("status.encrypted"), tone: .flame, mono: true, uppercased: true)
            }
            .padding(14)
            divider
            HStack {
                row(title: MD("settings.security.fingerprint.title"), detail: me.fingerprint)
                Spacer()
                IconBtn("doc.on.doc", size: 28, variant: .ghost) {
                    UIPasteboard.general.string = me.fingerprint
                }
            }
            .padding(14)
            divider
            HStack {
                row(title: MD("settings.security.trust.title"), detail: MD("me.action.trust.detail", engine.trusted.count))
                Spacer()
                Image(systemName: "chevron.right").opacity(0.4)
            }
            .padding(14)
            divider
            Button {
                confirmingReset = true
            } label: {
                HStack {
                    row(title: MD("settings.security.reset.title"), detail: MD("settings.security.reset.detail"))
                    Spacer()
                    Image(systemName: "arrow.counterclockwise")
                        .foregroundStyle(MeshDropColor.flame)
                }
                .padding(14)
            }
            .buttonStyle(.plain)
            .confirmationDialog(
                MD("settings.security.resetConfirm.message"),
                isPresented: $confirmingReset,
                titleVisibility: .visible
            ) {
                Button(MD("settings.security.reset.confirm"), role: .destructive) { engine.resetIdentity() }
                Button(MD("common.cancel"), role: .cancel) {}
            }
        }
        .background(sectionBg)
        .overlay(sectionBorder)
    }

    private var behaviorCard: some View {
        VStack(spacing: 0) {
            Toggle(isOn: $engine.autoCopyReceivedText) {
                row(title: MD("settings.clipboard.autoCopy"), detail: MD("settings.clipboard.autoCopy.detail"))
            }
            .tint(MeshDropColor.lime).padding(14)
            divider
            Toggle(isOn: $engine.autoAcceptFromTrusted) {
                row(title: MD("settings.behavior.autoAccept.title"), detail: MD("settings.behavior.autoAccept.detail"))
            }
            .tint(MeshDropColor.lime).padding(14)
            divider
            Toggle(isOn: $engine.notificationsEnabled) {
                row(title: MD("settings.behavior.notifications.title"), detail: MD("settings.behavior.notifications.detail"))
            }
            .tint(MeshDropColor.lime).padding(14)
            divider
            HStack {
                row(title: MD("settings.behavior.saveTo.title"), detail: MD("settings.behavior.saveTo.detail"))
                Spacer()
                Image(systemName: "chevron.right").opacity(0.4)
            }
            .padding(14)
        }
        .background(sectionBg)
        .overlay(sectionBorder)
    }

    private var aboutCard: some View {
        VStack(spacing: 0) {
            HStack {
                row(title: MD("settings.about.version"), detail: appVersionLabel)
                Spacer()
            }
            .padding(14)
            divider
            HStack {
                row(title: MD("settings.about.serviceType"), detail: "_meshdrop._tcp")
                Spacer()
            }
            .padding(14)
            divider
            HStack {
                row(title: MD("settings.about.bundleId"), detail: "com.welape.landrop")
                Spacer()
            }
            .padding(14)
            divider
            aboutLinkRow(title: MD("settings.about.website"), destination: MeshDropLinks.websiteURL)
            divider
            aboutLinkRow(title: MD("settings.about.support"), destination: MeshDropLinks.supportURL)
            divider
            aboutLinkRow(title: MD("settings.about.privacy"), destination: MeshDropLinks.privacyPolicyURL)
        }
        .background(sectionBg)
        .overlay(sectionBorder)
    }

    private func aboutLinkRow(title: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack {
                Text(title)
                    .font(MeshDropFont.body(14.5, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.45) : MeshDropColor.ink45)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func row(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(MeshDropFont.body(14.5, weight: .semibold))
            Text(detail).font(MeshDropFont.mono(11))
                .foregroundStyle(scheme == .dark ? Color.white.opacity(0.5) : MeshDropColor.ink45)
                .lineLimit(1)
        }
    }

    private var divider: some View {
        Rectangle().fill(scheme == .dark ? MeshDropColor.dline : MeshDropColor.line)
            .frame(height: 0.5).padding(.leading, 14)
    }

    private var sectionBg: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(scheme == .dark ? MeshDropColor.dink2 : MeshDropColor.card)
    }

    private var sectionBorder: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(scheme == .dark ? MeshDropColor.dline : MeshDropColor.line, lineWidth: 0.5)
    }
}
