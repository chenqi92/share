import AppKit
import SwiftUI
import MeshDropKit

/// 冰川水滴统一设置页：无顶栏横条断层，所有分段胶囊、开关（`MeshToggle`）与操作按钮（`SettingsActionPill`）与全局设计系统 100% 统一。
struct SettingsPage: View {
    private enum Pane: String, CaseIterable, Identifiable {
        case general = "通用"
        case network = "网络与直连"
        case receive = "接收与剪贴板"
        case security = "安全与信任"
        case gateway = "网页网关"
        case about = "关于"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .general:  return "slider.horizontal.3"
            case .network:  return "point.3.connected.trianglepath.dotted"
            case .receive:  return "tray.and.arrow.down"
            case .security: return "checkmark.shield"
            case .gateway:  return "globe"
            case .about:    return "info.circle"
            }
        }
    }

    @EnvironmentObject var state: AppState
    @EnvironmentObject var gateway: GatewayService
    @ObservedObject private var engine = ShareEngine.shared
    @State private var selectedPane: Pane = .general
    @State private var keepHistoryDays = 30
    @State private var displayNameEdit = ""
    @State private var vpnPeerInput = ""
    @State private var confirmingReset = false
    @State private var pathSelectionError: String?
    @State private var launchAtLogin = LoginItemManager.isEnabled

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 18) {
                paneSegmentedCapsule

                switch selectedPane {
                case .general:
                    generalPane
                case .network:
                    networkPane
                case .receive:
                    receivePane
                case .security:
                    securityPane
                case .gateway:
                    cardSection(String(localized: "settings.section.webGateway")) {
                        PairingCodeView()
                    }
                case .about:
                    aboutPane
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 6)
            .padding(.bottom, 26)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if displayNameEdit.isEmpty { displayNameEdit = state.displayName }
            launchAtLogin = LoginItemManager.isEnabled
        }
        .alert(
            String(localized: "settings.receive.pathError.title"),
            isPresented: Binding(
                get: { pathSelectionError != nil },
                set: { if !$0 { pathSelectionError = nil } }
            )
        ) {
            Button("common.close", role: .cancel) { pathSelectionError = nil }
        } message: {
            Text(pathSelectionError ?? "")
        }
    }

    private var paneSegmentedCapsule: some View {
        HStack(spacing: 4) {
            ForEach(Pane.allCases) { pane in
                let active = selectedPane == pane
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        selectedPane = pane
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: pane.icon)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(pane.rawValue)
                            .font(MeshDropFont.body(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(active ? Color.white : MeshDropColor.textSecondary)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: Color(hex: 0x0284C7, opacity: 0.25), radius: 5, x: 0, y: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .waterDroplet(cornerRadius: 15, elevated: false)
    }

    // MARK: - 1. 通用

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardSection(String(localized: "settings.section.visibility")) {
                rowItem(String(localized: "settings.displayName")) {
                    HStack(spacing: 8) {
                        TextField("", text: $displayNameEdit)
                            .textFieldStyle(.plain)
                            .font(MeshDropFont.body(size: 13, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(width: 210)
                            .waterDroplet(cornerRadius: 10, elevated: false)
                            .onSubmit { state.applyDisplayName(displayNameEdit) }

                        if displayNameEdit.trimmingCharacters(in: .whitespacesAndNewlines) != state.displayName {
                            SettingsActionPill(title: "保存", icon: "checkmark", style: .primary) {
                                state.applyDisplayName(displayNameEdit)
                            }
                        }
                    }
                }
                rowDivider
                toggleRow(String(localized: "settings.visibleOnLan"), on: $engine.visibleOnLan)
                rowDivider
                toggleRow(String(localized: "settings.pairedOnly"), on: $engine.trustedOnly)
                rowDivider
                rowItem(String(localized: "settings.deviceType")) {
                    Text("macOS")
                        .font(MeshDropFont.mono(size: 12, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                }
            }

            cardSection(String(localized: "settings.section.behavior")) {
                toggleRow(String(localized: "settings.behavior.launchAtLogin"), on: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        LoginItemManager.setEnabled(newValue)
                        launchAtLogin = LoginItemManager.isEnabled || newValue
                    }
                ))
                rowDivider
                toggleRow("入站系统通知", on: $engine.notificationsEnabled)
                rowDivider
                rowItem(String(localized: "settings.behavior.keepHistoryDays")) {
                    Text(String(format: String(localized: "settings.behavior.keepHistoryDays.value"), keepHistoryDays))
                        .font(MeshDropFont.mono(size: 12, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                }
            }
        }
    }

    // MARK: - 2. 网络与跨网段直连

    private var networkPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardSection("传输通道") {
                rowItem("首选路由") {
                    HStack(spacing: 4) {
                        ForEach(TransferRoute.allCases) { route in
                            let selected = engine.preferredRoute == route
                            Button {
                                engine.preferredRoute = route
                            } label: {
                                Text(route.title)
                                    .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                                    .foregroundStyle(selected ? Color.white : MeshDropColor.textSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 5)
                                    .background {
                                        if selected {
                                            Capsule().fill(MeshDropColor.accent)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .waterDroplet(cornerRadius: 14, elevated: false)
                }
                rowDivider
                toggleRow("启用蓝牙近场发现与传输", on: $engine.bluetoothEnabled)
                rowDivider
                rowItem("局域网 IPv4") {
                    Text(state.localIPSummary)
                        .font(MeshDropFont.mono(size: 12, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                        .textSelection(.enabled)
                }
            }

            cardSection("跨网段 / IP 单播直连") {
                if !RegionCompliance.isMainlandChina {
                    rowItem("活跃虚拟网卡") {
                        if engine.vpnAddresses.isEmpty {
                            Text("未检测到")
                                .font(MeshDropFont.mono(size: 11.5))
                                .foregroundStyle(MeshDropColor.textMuted)
                        } else {
                            HStack(spacing: 6) {
                                ForEach(engine.vpnAddresses, id: \.self) { ip in
                                    Chip(text: ip, tone: .lime, mono: true)
                                }
                            }
                        }
                    }
                    rowDivider
                }

                rowItem("直连监听端口") {
                    Text("TCP 9580 · UDP 9581")
                        .font(MeshDropFont.mono(size: 11.5, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                }
                rowDivider

                HStack(spacing: 8) {
                    TextField("输入对端 IP、网段（如 192.168.50.0/24）或主机名", text: $vpnPeerInput)
                        .textFieldStyle(.plain)
                        .font(MeshDropFont.mono(size: 12))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .waterDroplet(cornerRadius: 11, elevated: false)
                        .onSubmit(addVPNPeer)

                    SettingsActionPill(
                        title: "添加节点",
                        icon: "plus",
                        style: .primary,
                        disabled: vpnPeerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        action: addVPNPeer
                    )

                    SettingsActionPill(title: "立即探测", icon: "arrow.clockwise", style: .normal) {
                        engine.probeVPNPeersNow()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                ForEach(engine.vpnPeers, id: \.self) { peer in
                    rowDivider
                    HStack(spacing: 10) {
                        Image(systemName: "network")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MeshDropColor.accent)
                        Text(peer)
                            .font(MeshDropFont.mono(size: 12, weight: .medium))
                            .foregroundStyle(MeshDropColor.textPrimary)
                        Spacer()
                        SettingsActionPill(title: "移除", icon: "trash", style: .destructive) {
                            engine.removeVPNPeer(peer)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
            }
        }
    }

    // MARK: - 3. 接收与剪贴板

    private var receivePane: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardSection(String(localized: "settings.section.receive")) {
                toggleRow(String(localized: "settings.receive.autoAcceptTrusted"), on: $engine.autoAcceptFromTrusted)
                rowDivider
                rowItem(String(localized: "settings.receive.defaultPath")) {
                    HStack(spacing: 8) {
                        Text(receiveDirectoryDisplayPath)
                            .font(MeshDropFont.mono(size: 11.5))
                            .foregroundStyle(MeshDropColor.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 260, alignment: .trailing)
                        SettingsActionPill(title: String(localized: "settings.receive.changePath"), icon: "folder.badge.gearshape") {
                            chooseReceiveDirectory()
                        }
                        SettingsActionPill(title: "打开", icon: "arrow.up.forward.app") {
                            NSWorkspace.shared.open(engine.receiveDirectoryURL)
                        }
                    }
                }
            }

            cardSection(String(localized: "settings.section.clipboard")) {
                toggleRow(String(localized: "settings.clipboard.enableSync"), on: $engine.clipboardSyncEnabled)
                rowDivider
                toggleRow(String(localized: "settings.clipboard.autoCopy"), on: $engine.autoCopyReceivedText)
                rowDivider
                rowItem(String(localized: "settings.clipboard.keepDuration")) {
                    Text("settings.clipboard.keepDuration.value")
                        .font(MeshDropFont.mono(size: 12))
                        .foregroundStyle(MeshDropColor.textSecondary)
                }
            }
        }
    }

    // MARK: - 4. 安全与信任

    private var securityPane: some View {
        VStack(alignment: .leading, spacing: 18) {
            cardSection(String(localized: "settings.section.security")) {
                rowItem(String(localized: "settings.security.fingerprint")) {
                    Text(state.localFingerprintFull)
                        .font(MeshDropFont.mono(size: 11))
                        .foregroundStyle(MeshDropColor.textSecondary)
                        .textSelection(.enabled)
                        .multilineTextAlignment(.trailing)
                }
                rowDivider
                HStack(spacing: 10) {
                    SettingsActionPill(title: String(localized: "settings.security.copyFingerprint"), icon: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(state.localFingerprintFull, forType: .string)
                    }
                    SettingsActionPill(title: String(localized: "settings.security.resetIdentity"), icon: "arrow.counterclockwise", style: .destructive) {
                        confirmingReset = true
                    }
                    .confirmationDialog(
                        "settings.security.resetIdentity.confirm.title",
                        isPresented: $confirmingReset,
                        titleVisibility: .visible
                    ) {
                        Button("settings.security.resetIdentity.confirm.button", role: .destructive) {
                            ShareEngine.shared.resetIdentity()
                        }
                        Button("common.cancel", role: .cancel) {}
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }

            cardSection("已信任设备 (\(state.engineTrusted.count))") {
                if state.engineTrusted.isEmpty {
                    Text("trust.empty")
                        .font(MeshDropFont.body(size: 12.5))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .padding(16)
                } else {
                    ForEach(Array(state.engineTrusted.enumerated()), id: \.element.id) { idx, trusted in
                        if idx > 0 { rowDivider }
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.shield.fill")
                                .foregroundStyle(MeshDropColor.online)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(trusted.name)
                                    .font(MeshDropFont.body(size: 13, weight: .semibold))
                                    .foregroundStyle(MeshDropColor.textPrimary)
                                Text(trusted.fingerprint)
                                    .font(MeshDropFont.mono(size: 10.5))
                                    .foregroundStyle(MeshDropColor.textMuted)
                            }
                            Spacer()
                            SettingsActionPill(title: String(localized: "trust.revoke"), icon: "shield.slash", style: .destructive) {
                                state.revokeTrust(fingerprint: trusted.id)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    // MARK: - 5. 关于

    private var aboutPane: some View {
        cardSection(String(localized: "settings.section.about")) {
            HStack(spacing: 16) {
                MeshDropMark(size: 54)
                VStack(alignment: .leading, spacing: 4) {
                    MeshDropWordmark(size: 24)
                    Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.1")")
                        .font(MeshDropFont.mono(size: 11.5, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                    Text("about.tagline")
                        .font(MeshDropFont.body(size: 12))
                        .foregroundStyle(MeshDropColor.textMuted)
                    Text("about.copyright")
                        .font(MeshDropFont.mono(size: 10.5))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                Spacer()
            }
            .padding(18)
            rowDivider
            aboutLinkRow(String(localized: "settings.about.website"), destination: MeshDropLinks.websiteURL)
            rowDivider
            aboutLinkRow(String(localized: "settings.about.support"), destination: MeshDropLinks.supportURL)
            rowDivider
            aboutLinkRow(String(localized: "settings.about.privacy"), destination: MeshDropLinks.privacyPolicyURL)
        }
    }

    private func aboutLinkRow(_ label: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(alignment: .center, spacing: 12) {
                Text(label)
                    .font(MeshDropFont.body(size: 13, weight: .medium))
                    .foregroundStyle(MeshDropColor.textPrimary)
                Spacer(minLength: 12)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MeshDropColor.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 统一卡片与控件辅助

    @ViewBuilder
    private func cardSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(MeshDropFont.body(size: 12, weight: .bold))
                .foregroundStyle(MeshDropColor.textMuted)
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .waterDroplet(cornerRadius: 20, elevated: false)
        }
    }

    @ViewBuilder
    private func rowItem<Trailing: View>(_ label: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .font(MeshDropFont.body(size: 13, weight: .medium))
                .foregroundStyle(MeshDropColor.textPrimary)
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private func toggleRow(_ label: String, on: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(MeshDropFont.body(size: 13, weight: .medium))
                .foregroundStyle(MeshDropColor.textPrimary)
            Spacer()
            MeshToggle(on: on)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(MeshDropColor.divider.opacity(0.6))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }

    private func addVPNPeer() {
        let trimmed = vpnPeerInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if engine.addVPNPeer(trimmed) {
            vpnPeerInput = ""
        }
    }

    private var receiveDirectoryDisplayPath: String {
        (engine.receiveDirectoryURL.path as NSString).abbreviatingWithTildeInPath
    }

    private func chooseReceiveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = engine.receiveDirectoryURL
        panel.title = String(localized: "settings.receive.pathPicker.title")
        panel.prompt = String(localized: "settings.receive.pathPicker.prompt")

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }
        do {
            try engine.setReceiveDirectory(selectedURL)
            pathSelectionError = nil
        } catch {
            pathSelectionError = error.localizedDescription
        }
    }
}

/// 设置页统一冰川胶囊按钮（全页面操作按钮高度、圆角、边框与色彩语义一致）。
struct SettingsActionPill: View {
    enum Style { case normal, primary, destructive }

    let title: String
    var icon: String? = nil
    var style: Style = .normal
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(MeshDropFont.body(size: 12, weight: .semibold))
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                switch style {
                case .primary:
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                case .destructive:
                    Capsule(style: .continuous)
                        .fill(.clear)
                        .dropletCapsule(tint: MeshDropColor.error)
                case .normal:
                    Capsule(style: .continuous)
                        .fill(.clear)
                        .dropletCapsule()
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
    }

    private var foregroundColor: Color {
        switch style {
        case .primary:     return .white
        case .destructive: return MeshDropColor.error
        case .normal:      return MeshDropColor.textPrimary
        }
    }
}

/// 冰川水滴统一开关组件。
struct MeshToggle: View {
    @Binding var on: Bool

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? MeshDropColor.accent : MeshDropColor.divider)
                .frame(width: 40, height: 22)
            Circle()
                .fill(.white)
                .frame(width: 18, height: 18)
                .padding(2)
                .shadow(color: MeshDropColor.ink12, radius: 1.5, x: 0, y: 1)
        }
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                on.toggle()
            }
        }
    }
}
