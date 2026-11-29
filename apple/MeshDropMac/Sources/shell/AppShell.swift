import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MeshDropKit

/// macOS 零断层全通透冰川主窗口：
/// `GlacierBackdrop()` 从窗口 `(0, 0)` 贯通到底部，顶栏 `52pt` 区域与红黄绿窗口控制钮共面、无背景色阶断层，
/// 所有顶栏与侧栏工具按钮统一使用相同尺寸与光学折射参数的 `MacToolbarPill`。
struct AppShell: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared
    @State private var sidebarCollapsed = false
    @State private var showDirectPopover = false

    private var isScreenshotMode: Bool {
        ProcessInfo.processInfo.environment["MESHDROP_SCREENSHOT"] == "1"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            GlacierBackdrop()
            if !isScreenshotMode {
                SeamlessWindowBridge()
                    .frame(width: 0, height: 0)
            }

            if showsSidebar {
                HStack(spacing: 0) {
                    if !sidebarCollapsed {
                        Sidebar(onCollapseSidebar: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                sidebarCollapsed = true
                            }
                        })
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }

                    VStack(spacing: 0) {
                        workspaceTopBar
                        GeometryReader { viewport in
                            contentRouter
                                .frame(width: viewport.size.width, height: viewport.size.height)
                        }
                        .clipped()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                contentRouter
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            GlobalOverlay()
        }
        .frame(minWidth: 1060, minHeight: 700)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var showsSidebar: Bool {
        switch state.tab {
        case .onboarding, .receive, .menubar: return false
        default: return true
        }
    }

    // MARK: - 52pt 零断层一体化 macOS 顶栏工具区（支持鼠标按住空白区拖拽窗口）

    private var workspaceTopBar: some View {
        ZStack {
            if !isScreenshotMode {
                WindowDragArea()
            }

            HStack(spacing: 10) {
                if sidebarCollapsed {
                    // 红黄绿窗口按钮避让 + 侧栏展开钮
                    Spacer().frame(width: 68)
                    MacToolbarPill(icon: "sidebar.left", helpText: "展开侧边栏") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            sidebarCollapsed = false
                        }
                    }
                }

                titleCluster

                Spacer(minLength: 12)

                // 右侧统一冰川水滴工具栏按钮组（高度、圆角、材质、图标字重 100% 统一）
                HStack(spacing: 7) {
                    MacToolbarPill(
                        icon: "point.3.connected.trianglepath.dotted",
                        label: (!RegionCompliance.isMainlandChina && !engine.vpnAddresses.isEmpty) || !engine.vpnPeers.isEmpty ? "直连" : nil,
                        active: showDirectPopover || !engine.vpnPeers.isEmpty,
                        helpText: "跨网段 / IP 直连"
                    ) {
                        showDirectPopover.toggle()
                    }
                    .popover(isPresented: $showDirectPopover, arrowEdge: .bottom) {
                        VPNQuickConnectPopover(engine: engine)
                    }

                    routeMenuPill

                    if state.tab == .chat || state.tab == .dragdrop {
                        MacToolbarPill(
                            icon: "paperclip",
                            disabled: !state.canSendToSelectedDevice,
                            helpText: String(localized: "chat.picker.files.title")
                        ) {
                            pickAndSendFiles()
                        }

                        MacToolbarPill(
                            icon: "arrow.up.doc.on.clipboard",
                            disabled: !state.canSendToSelectedDevice,
                            helpText: String(localized: "clipboard.push.help")
                        ) {
                            if let str = NSPasteboard.general.string(forType: .string), !str.isEmpty {
                                state.pushClipboard(toDeviceID: state.selectedDeviceID, content: str)
                            }
                        }
                    }

                    MacToolbarPill(
                        icon: "arrow.clockwise",
                        helpText: String(localized: "discovery.refresh")
                    ) {
                        engine.refreshDiscovery()
                        engine.probeVPNPeersNow()
                    }

                    if sidebarCollapsed {
                        MacToolbarPill(
                            icon: "gearshape",
                            active: state.tab == .settings,
                            helpText: String(localized: "sidebar.nav.settings")
                        ) {
                            state.tab = .settings
                        }
                    }
                }
            }
            .padding(.leading, sidebarCollapsed ? 6 : 24)
            .padding(.trailing, 22)
        }
        .frame(height: 52)
    }

    @ViewBuilder
    private var titleCluster: some View {
        if (state.tab == .chat || state.tab == .dragdrop), !state.selectedDeviceID.isEmpty {
            let dev = state.selectedDevice
            let live = engine.devices.first { $0.conversationID == state.selectedConversationID }
            let trusted = !dev.fingerprint.isEmpty && engine.trusted.contains { $0.fingerprint == dev.fingerprint }
            HStack(spacing: 10) {
                Avatar(initials: dev.initials, color: dev.color, size: 30, ring: dev.online, ringColor: MeshDropColor.online)
                HStack(spacing: 6) {
                    Text(dev.who)
                        .font(MeshDropFont.body(size: 15, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    if trusted {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(MeshDropColor.online)
                    }
                    Text(dev.online ? "\(dev.os) · \(engine.routeLabel(for: live))" : dev.os)
                        .font(MeshDropFont.mono(size: 10.5))
                        .foregroundStyle(MeshDropColor.textMuted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .dropletCapsule()
                }
            }
            .allowsHitTesting(false)
        } else {
            HStack(spacing: 10) {
                Text(pageTitle)
                    .font(MeshDropFont.body(size: 16, weight: .bold))
                    .foregroundStyle(MeshDropColor.textPrimary)
                if let sub = pageBadge, !sub.isEmpty {
                    Text(sub)
                        .font(MeshDropFont.mono(size: 10.5, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .dropletCapsule()
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var routeMenuPill: some View {
        Menu {
            Picker("chat.route", selection: $engine.preferredRoute) {
                ForEach(TransferRoute.allCases) { route in
                    Text(route.title).tag(route)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 11.5, weight: .semibold))
                Text(engine.routeLabel)
                    .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(MeshDropColor.textPrimary)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .dropletCapsule()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var pageTitle: String {
        switch state.tab {
        case .discovery:  return String(format: String(localized: "discovery.title"), state.engineDevices.count)
        case .chat, .dragdrop: return String(localized: "sidebar.nav.chat")
        case .transfers:  return String(localized: "transfers.title")
        case .history:    return String(localized: "history.title")
        case .clipboard:  return String(localized: "clipboard.title")
        case .trust:      return String(localized: "trust.title")
        case .settings:   return String(localized: "settings.title")
        case .pairing:    return String(localized: "pairing.request")
        default:          return "MeshDrop"
        }
    }

    private var pageBadge: String? {
        switch state.tab {
        case .discovery:
            return state.localIPSummary
        case .history:
            return String(format: String(localized: "history.items"), state.engineHistoryItems.count)
        case .trust:
            return "\(state.engineTrusted.count)"
        case .settings:
            return "v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.2")"
        default:
            return nil
        }
    }

    private func pickAndSendFiles() {
        guard state.canSendToSelectedDevice else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = String(localized: "chat.picker.send")
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            state.sendFiles(toDeviceID: state.selectedDeviceID, fileURLs: panel.urls)
        }
    }

    @ViewBuilder
    private var contentRouter: some View {
        switch state.tab {
        case .discovery:  DiscoveryPage()
        case .chat:       ChatPage()
        case .transfers:  TransfersPage()
        case .history:    HistoryPage()
        case .clipboard:  ClipboardPage()
        case .trust:      TrustPage()
        case .settings:   SettingsPage()
        case .pairing:    PairingPage()
        case .onboarding: OnboardingPage()
        case .receive:    ReceivePage()
        case .menubar:    MenuBarPreviewPage()
        case .dragdrop:   ChatPage(forceDragOverlay: true)
        }
    }
}

/// 统一顶栏与侧栏按钮组件（固定 30pt 高度、统一冰川折射胶囊与激活态）。
struct MacToolbarPill: View {
    let icon: String
    var label: String? = nil
    var active: Bool = false
    var disabled: Bool = false
    var helpText: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                if let label {
                    Text(label)
                        .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                }
            }
            .foregroundStyle(active ? Color.white : MeshDropColor.textPrimary)
            .padding(.horizontal, label == nil ? 0 : 10)
            .frame(minWidth: 30, minHeight: 30, maxHeight: 30)
            .background {
                if active {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: Color(hex: 0x0284C7, opacity: 0.28), radius: 6, x: 0, y: 2)
                } else {
                    Capsule(style: .continuous)
                        .fill(.clear)
                        .dropletCapsule()
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1)
        .help(helpText)
    }
}

/// 让 NSWindow 启用无分割线透明全尺寸内容视图。
private struct SeamlessWindowBridge: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            if let win = v.window {
                MeshDropAppDelegate.configureSeamlessChrome(win)
            }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        if let win = nsView.window {
            MeshDropAppDelegate.configureSeamlessChrome(win)
        }
    }
}

/// 原生 macOS 顶栏空白拖拽移动窗口区域（双击自动触发系统窗口缩放）。
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableHeaderNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableHeaderNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.zoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }
}
