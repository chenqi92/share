import SwiftUI
import MeshDropKit

struct PhoneRoot: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine

    var body: some View {
        TabView(selection: $state.phoneTab) {
            NavigationStack { DiscoverTab() }
                .tabItem { Label(MD("tab.discover"), systemImage: "dot.radiowaves.left.and.right") }
                .tag(PhoneTab.discover)

            NavigationStack(path: $state.chatNavigationPath) { ChatListTab() }
                .tabItem { Label(MD("tab.send"), systemImage: "paperplane") }
                .badge(engine.unreadTotal)
                .tag(PhoneTab.chats)

            NavigationStack { TransferTab() }
                .tabItem { Label(MD("tab.transfers"), systemImage: "arrow.up.arrow.down") }
                .tag(PhoneTab.transfers)

            NavigationStack { MeTab() }
                .tabItem { Label(MD("tab.me"), systemImage: "person.circle") }
                .tag(PhoneTab.me)
        }
        .tint(MeshDropColor.limeDeep)
        .onChange(of: state.chatNavigationPath) { _, path in
            state.hasActiveChatContext = !path.isEmpty
        }
        // 以下三项在展开内屏（PadRoot）里直接作为主分栏呈现，仅在紧凑态以 sheet 弹出；
        // 展开时由 RootView.handleHorizontalSizeClassChange 无缝承接到 PadSection。
        .sheet(isPresented: $state.showSettings) {
            NavigationStack { SettingsScreen(showsModalDismiss: true) }
                .mdSheetSymmetricMargins()
        }
        .sheet(isPresented: $state.showTrustManager) {
            NavigationStack { TrustManagerScreen(showsModalDismiss: true) }
                .mdSheetSymmetricMargins()
        }
        .sheet(isPresented: $state.showHistory) {
            NavigationStack { HistoryScreen(showsModalDismiss: true) }
                .mdSheetSymmetricMargins()
        }
    }
}
