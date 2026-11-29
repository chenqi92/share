import SwiftUI
import MeshDropKit

struct RootView: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.colorScheme) private var scheme
    @State private var hingeState: DuoHingeState = .unavailable

    var body: some View {
        Group {
            if hSize == .regular {
                PadRoot()
            } else {
                PhoneRoot()
            }
        }
        .environment(\.mdHingeState, hingeState)
        .mdObserveHinge($hingeState)
        .mdDuoVerticalCompressionAutomatic()
        .background(scheme == .dark ? MeshDropColor.dink : MeshDropColor.paper)
        .onAppear {
            presentIncomingPromptsIfNeeded()
            // 预览路由启动在展开内屏（regular）时，不重复以紧凑态 sheet 覆盖 detail 页面。
            if hSize == .regular {
                if state.showSettings { state.padSection = .settings; state.showSettings = false }
                else if state.showHistory { state.padSection = .history; state.showHistory = false }
                else if state.showTrustManager { state.padSection = .trust; state.showTrustManager = false }
                else if state.showClipboardSheet { state.padSection = .clipboard; state.showClipboardSheet = false }
            }
        }
        .onChange(of: hSize) { oldSize, newSize in
            state.handleHorizontalSizeClassChange(from: oldSize, to: newSize, engine: engine)
        }
        .onChange(of: engine.pendingPairings.first?.id) { _, _ in
            presentIncomingPromptsIfNeeded()
        }
        .onChange(of: engine.pendingFileOffers.first?.id) { _, _ in
            presentIncomingPromptsIfNeeded()
        }
        // 共享模态面板统一托管在 RootView，确保 iPhone Duo 折叠 ⇄ 展开时已打开的弹窗不被销毁。
        .sheet(isPresented: $state.showSendSheet) {
            SendSheet(initialKind: state.sendSheetInitialKind,
                      allowsKindSwitch: state.sendSheetAllowsKindSwitch)
        }
        .sheet(isPresented: $state.showOfferSheet) { FileOfferSheet() }
        .sheet(isPresented: $state.showPairingSheet) { PairingSheet() }
        .sheet(isPresented: $state.showOnboarding) { OnboardingSheet() }
        .sheet(isPresented: $state.showClipboardSheet) {
            NavigationStack { ClipboardTab(showsModalDismiss: true) }
                .mdSheetSymmetricMargins()
        }
#if DEBUG
        .sheet(isPresented: $state.showShareExt) {
            NavigationStack { ShareExtensionMock() }
                .mdSheetSymmetricMargins()
        }
#endif
        .sheet(isPresented: $state.showLiveActivity) {
            NavigationStack { LiveActivityMock() }
                .mdSheetSymmetricMargins()
        }
        .sheet(isPresented: $state.showPendingShareResolver, onDismiss: {
            state.pendingShares = PendingShareQueue.shared.unresolvedItems()
        }) {
            PendingShareResolverSheet(items: state.pendingShares)
                .environmentObject(engine)
        }
    }

    private func presentIncomingPromptsIfNeeded() {
        if !engine.pendingPairings.isEmpty {
            state.showPairingSheet = true
        } else if !engine.pendingFileOffers.isEmpty {
            state.showOfferSheet = true
        }
    }
}
