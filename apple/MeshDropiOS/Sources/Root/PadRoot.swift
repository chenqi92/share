import SwiftUI
import MeshDropKit

struct PadRoot: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.mdHingeState) private var hingeState
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var containerWidth: CGFloat = 951
    @State private var didSyncInitialColumnVisibility = false

    private var prefersOverlayCollapse: Bool {
        DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: containerWidth)
            || hingeState.isPartiallyOpen
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            DiscoverSidebar(section: $state.padSection) {
                if prefersOverlayCollapse {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        columnVisibility = .detailOnly
                    }
                }
            }
            .navigationSplitViewColumnWidth(
                min: 248,
                ideal: DuoLayoutPolicy.splitSidebarIdealWidth(containerWidth: containerWidth),
                max: 380
            )
        } detail: {
            NavigationStack {
                detailContent
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            let oldCollapse = DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: containerWidth)
            containerWidth = width
            let newCollapse = DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: width)
            if !didSyncInitialColumnVisibility {
                didSyncInitialColumnVisibility = true
                columnVisibility = (newCollapse || hingeState.isPartiallyOpen) ? .detailOnly : .all
            } else if oldCollapse != newCollapse {
                columnVisibility = newCollapse ? .detailOnly : .all
            }
        }
        .onChange(of: hingeState.isPartiallyOpen) { _, partiallyOpen in
            if partiallyOpen {
                columnVisibility = .detailOnly
            } else if !DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: containerWidth) {
                columnVisibility = .all
            }
        }
        .onChange(of: state.padSection) { _, section in
            if section == .chat {
                state.hasActiveChatContext = !state.selectedDeviceID.isEmpty
            } else {
                state.hasActiveChatContext = false
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch state.padSection {
        case .chat:
            let device = state.selectedDeviceDisplay(engine: engine)
            ChatDetailScreen(device: device)
                .id(device.conversationID)
        case .transfers:
            TransferTab()
        case .clipboard:
            ClipboardTab(showsModalDismiss: false)
        case .history:
            HistoryScreen(showsModalDismiss: false)
        case .trust:
            TrustManagerScreen(showsModalDismiss: false)
        case .me:
            MeTab(embeddedInSplitDetail: true)
        case .settings:
            SettingsScreen(showsModalDismiss: false)
        }
    }
}
