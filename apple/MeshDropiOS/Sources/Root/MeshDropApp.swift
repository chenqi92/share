import SwiftUI
import MeshDropKit

@main
struct MeshDropApp: App {
    @StateObject private var state = AppState()
    @StateObject private var engine = ShareEngine.shared
    @StateObject private var watchSession = WatchSessionController.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .environmentObject(engine)
                .tint(MeshDropColor.lime)
                .task {
                    #if DEBUG
                    if let route = ProcessInfo.processInfo.environment["MESHDROP_PREVIEW_ROUTE"] {
                        // 离线截图预览：只注入演示数据并跳转，不联网、不请求通知权限。
                        engine.seedPreviewData(route: route)
                        state.applyPreviewRouteFromEnvIfNeeded(engine: engine)
                        return
                    }
                    #endif
                    engine.start()
                    IncomingNotifier.startShared(engine: engine)
                    watchSession.start(engine: engine)
                    // 传输进度驱动 Live Activity（灵动岛 / 锁屏）。
                    LiveActivityManager.shared.attach(to: engine)
                    // 已确定 peer 的项直接发；未决项（占位 peer）交给「选目标」面板。
                    PendingShareQueue.shared.drain(engine: engine)
                    state.refreshPendingShares()
                    state.applyPreviewRouteFromEnvIfNeeded(engine: engine)
                }
                .onChange(of: scenePhase) { _, phase in
                    // 从「分享」回到主 app 时再 drain + 刷新一次未决项。
                    guard phase == .active else { return }
                    #if DEBUG
                    guard ProcessInfo.processInfo.environment["MESHDROP_PREVIEW_ROUTE"] == nil else { return }
                    #endif
                    engine.refreshDiscovery()
                    PendingShareQueue.shared.drain(engine: engine)
                    state.refreshPendingShares()
                }
        }
    }
}

/// 全局 UI 状态（导航 / sheet 显隐 + 选中的设备 id + 跨折叠/展开共享的草稿与路由）。
/// 设备 / 历史 / 待审等数据全部走 `ShareEngine.shared`，AppState 不再持有业务数据。
@MainActor
final class AppState: ObservableObject {
    @Published var selectedDeviceID: String = ""
    @Published var phoneTab: PhoneTab = .discover
    @Published var padSection: PadSection = .chat
    /// 紧凑态「发送」标签内的聊天导航栈（存 conversationID），用于折叠/展开间无缝恢复对话。
    @Published var chatNavigationPath: [String] = []
    /// 标记用户当前是否处于具体对话上下文（用于从展开双栏折回外屏时决定回聊天详情还是发现页）。
    @Published var hasActiveChatContext: Bool = false
    /// 按 conversationID 暂存未发送的聊天草稿，确保 iPhone Duo 开合切换不丢输入。
    @Published var composerDrafts: [String: String] = [:]

    @Published var showSendSheet: Bool = false
    @Published var sendSheetInitialKind: SendSheet.SendKind = .text
    @Published var sendSheetAllowsKindSwitch: Bool = true
    @Published var showOfferSheet: Bool = false
    @Published var showPairingSheet: Bool = false
    @Published var showOnboarding: Bool = false
    @Published var showSettings: Bool = false
    @Published var showHistory: Bool = false
    @Published var showTrustManager: Bool = false
    @Published var showClipboardSheet: Bool = false
    @Published var showShareExt: Bool = false
    @Published var showLiveActivity: Bool = false

    /// 来自 Share Extension 的未决分享项（占位 peer）。非空时弹「选目标」面板。
    @Published var pendingShares: [PendingShareQueue.ResolvedPendingItem] = []
    /// 「选目标」面板显隐。
    @Published var showPendingShareResolver: Bool = false

    /// 从队列重新载入未决项，有则弹面板。主 app 启动 / 回前台时调。
    func refreshPendingShares() {
        pendingShares = PendingShareQueue.shared.unresolvedItems()
        if !pendingShares.isEmpty { showPendingShareResolver = true }
    }

    func presentSend(_ kind: SendSheet.SendKind, allowsKindSwitch: Bool = true) {
        sendSheetInitialKind = kind
        sendSheetAllowsKindSwitch = allowsKindSwitch
        showSendSheet = true
    }

    func draftBinding(for conversationID: String) -> Binding<String> {
        Binding(
            get: { self.composerDrafts[conversationID] ?? "" },
            set: { newValue in
                if newValue.isEmpty {
                    self.composerDrafts.removeValue(forKey: conversationID)
                } else {
                    self.composerDrafts[conversationID] = newValue
                }
            }
        )
    }

    /// 选中设备并进入聊天（同时维护紧凑态与展开态上下文）。
    func openChat(with device: MockDevice, inCompact: Bool) {
        selectedDeviceID = device.id
        hasActiveChatContext = true
        padSection = .chat
        if inCompact {
            phoneTab = .chats
            if chatNavigationPath.last != device.conversationID {
                chatNavigationPath = [device.conversationID]
            }
        }
    }

    /// 响应 horizontalSizeClass 变化（iPhone Duo 折叠 ⇄ 展开，或 iPad 分屏宽窄切换），保持用户当前所在页面与对话。
    func handleHorizontalSizeClassChange(
        from oldSize: UserInterfaceSizeClass?,
        to newSize: UserInterfaceSizeClass?,
        engine: ShareEngine
    ) {
        guard let oldSize, let newSize, oldSize != newSize else { return }
        if oldSize == .compact && newSize == .regular {
            let modalSection: DuoNavigationSection? = {
                if showSettings { return .settings }
                if showHistory { return .history }
                if showTrustManager { return .trust }
                if showClipboardSheet { return .clipboard }
                return nil
            }()
            if let lastConvID = chatNavigationPath.last {
                if let matched = engine.displayDevices.first(where: { $0.conversationID == lastConvID }) {
                    selectedDeviceID = matched.id
                } else if let hist = engine.history.first(where: { $0.peer.conversationID == lastConvID }) {
                    selectedDeviceID = hist.peer.id
                }
                hasActiveChatContext = true
            }
            let target = DuoNavigationMapper.regularSection(
                from: .init(
                    tab: phoneTab.duoSection,
                    activeChatConversationID: chatNavigationPath.last,
                    modalSection: modalSection
                )
            )
            padSection = PadSection(duoSection: target)
            if modalSection != nil {
                showSettings = false
                showHistory = false
                showTrustManager = false
                showClipboardSheet = false
            }
        } else if oldSize == .regular && newSize == .compact {
            let activeConvID = selectedDeviceDisplay(engine: engine).conversationID
            let isRealPeer = activeConvID != MockDevice.placeholder.conversationID
            let snapshot = DuoNavigationMapper.compactSnapshot(
                from: padSection.duoSection,
                selectedConversationID: isRealPeer ? activeConvID : nil,
                shouldRestoreChatDetail: hasActiveChatContext && isRealPeer
            )
            phoneTab = PhoneTab(duoSection: snapshot.tab)
            if let convID = snapshot.activeChatConversationID {
                chatNavigationPath = [convID]
            } else {
                chatNavigationPath = []
            }
            showSettings = (snapshot.modalSection == .settings)
            showHistory = (snapshot.modalSection == .history)
            showTrustManager = (snapshot.modalSection == .trust)
            showClipboardSheet = (snapshot.modalSection == .clipboard)
        }
    }

    /// 选中设备的 UI 展示模型。LAN 上没有任何设备时返回一个占位的"等待"卡片。
    func selectedDeviceDisplay(engine: ShareEngine) -> MockDevice {
        if !selectedDeviceID.isEmpty {
            if let real = engine.devices.first(where: {
                $0.id == selectedDeviceID || $0.conversationID == selectedDeviceID
            }) {
                return real.displayMock
            }
            if let historical = engine.history.first(where: {
                $0.peer.id == selectedDeviceID || $0.peer.conversationID == selectedDeviceID
            }) {
                return historical.peer.displayMock(isOnline: false)
            }
        }
        if let any = engine.devices.first {
            return any.displayMock
        }
        return MockDevice.placeholder
    }

    /// 接受 `MESHDROP_PREVIEW_ROUTE` 环境变量，启动后直接跳到指定页面。
    /// 同时设置紧凑态与展开态状态，便于在 iPhone Duo 外屏 / 内屏上直接预览所有路由。
    func applyPreviewRouteFromEnvIfNeeded(engine: ShareEngine? = nil) {
        guard let raw = ProcessInfo.processInfo.environment["MESHDROP_PREVIEW_ROUTE"] else { return }
        switch raw {
        case "discover":
            phoneTab = .discover
            padSection = .chat
            hasActiveChatContext = false
        case "chats":
            phoneTab = .chats
            padSection = .chat
            chatNavigationPath = []
        case "chat-detail":
            phoneTab = .chats
            padSection = .chat
            hasActiveChatContext = true
            if let first = engine?.displayDevices.first {
                selectedDeviceID = first.id
                chatNavigationPath = [first.conversationID]
            }
        case "transfers":
            phoneTab = .transfers
            padSection = .transfers
        case "me":
            phoneTab = .me
            padSection = .me
        case "history":
            phoneTab = .me
            padSection = .history
            showHistory = true
        case "settings":
            phoneTab = .me
            padSection = .settings
            showSettings = true
        case "trust":
            phoneTab = .me
            padSection = .trust
            showTrustManager = true
        case "clipboard":
            phoneTab = .chats
            padSection = .clipboard
            showClipboardSheet = true
        case "pairing":
            phoneTab = .me
            padSection = .chat
            showPairingSheet = true
        case "onboarding":
            showOnboarding = true
        case "receive":
            phoneTab = .me
            padSection = .chat
            showOfferSheet = true
        case "send":
            phoneTab = .discover
            padSection = .chat
            presentSend(.text)
        case "share-ext":
            phoneTab = .me
            showShareExt = true
        case "live-activity":
            phoneTab = .me
            showLiveActivity = true
        default: break
        }
    }
}

enum PhoneTab: Hashable {
    case discover, chats, transfers, clipboard, me

    var duoSection: DuoNavigationSection {
        switch self {
        case .discover:  return .discover
        case .chats:     return .chats
        case .transfers: return .transfers
        case .clipboard: return .clipboard
        case .me:        return .me
        }
    }

    init(duoSection: DuoNavigationSection) {
        switch duoSection {
        case .discover:  self = .discover
        case .chats:     self = .chats
        case .transfers: self = .transfers
        case .clipboard: self = .clipboard
        case .me, .history, .trust, .settings:
            self = .me
        }
    }
}

enum PadSection: Hashable {
    case chat, transfers, clipboard, history, trust, me, settings

    var duoSection: DuoNavigationSection {
        switch self {
        case .chat:      return .chats
        case .transfers: return .transfers
        case .clipboard: return .clipboard
        case .history:   return .history
        case .trust:     return .trust
        case .me:        return .me
        case .settings:  return .settings
        }
    }

    init(duoSection: DuoNavigationSection) {
        switch duoSection {
        case .discover, .chats: self = .chat
        case .transfers:        self = .transfers
        case .clipboard:        self = .clipboard
        case .history:          self = .history
        case .trust:            self = .trust
        case .me:               self = .me
        case .settings:         self = .settings
        }
    }
}

extension MockDevice {
    /// 当 LAN 上一台设备都还没发现时的占位卡片。
    static let placeholder = MockDevice(
        id: "—", name: MD("device.placeholder.name"), who: "—", kind: .ios,
        dist: 0, angle: 0, colorHex: 0xE5E7EB,
        initials: "··", os: "—", rtt: 0, isOnline: false
    )
}
