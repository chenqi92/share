import SwiftUI
import MeshDropKit

struct MeTab: View {
    var embeddedInSplitDetail: Bool = false

    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var containerWidth: CGFloat = 390

    private var me: MockMe { engine.displaySelf }
    private var historyToday: Int {
        let cal = Calendar.current
        return engine.history.filter { cal.isDateInToday($0.createdAt) }.count
    }
    private var trustedCount: Int { engine.trusted.count }
    private var pendingShareCount: Int { PendingShareQueue.shared.unresolvedItems().count }

    private var gridColumns: [GridItem] {
        if containerWidth >= 520 {
            return [GridItem(.adaptive(minimum: 154, maximum: 260), spacing: 12)]
        }
        return [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ]
    }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(MD("me.title"))
                        .font(MeshDropFont.display(28, weight: .bold))

                    selfCard
                    actionList
                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .mdReadableColumn(maxWidth: 740)
            }
            .mdVerticalBarTitleEdge()
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            containerWidth = width
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !embeddedInSplitDetail && hSize != .regular {
                ToolbarItem(placement: .principal) { MeshDropLockup(size: 17) }
                    .mdHorizontalOnlyAxis()
            }
            if !embeddedInSplitDetail {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { state.showSettings = true } label: {
                        MDToolbarIconLabel(MD("me.action.settings.title"), systemImage: "gearshape")
                    }
                }
                .mdHighVisibilityPriority()
            }
        }
    }

    private var selfCard: some View {
        HStack(spacing: 14) {
            Avatar(initials: String(me.name.prefix(2)).uppercased(), color: MeshDropColor.lime,
                   size: 56, ring: .lime, online: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(me.name)
                    .font(MeshDropFont.display(20, weight: .bold))
                    .lineLimit(1)
                Text("\(me.os) · \(me.ip)")
                    .font(MeshDropFont.mono(11))
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.6) : MeshDropColor.ink60)
                    .lineLimit(1)
                Text(me.fingerprint)
                    .font(MeshDropFont.mono(10.5, weight: .medium))
                    .textSelection(.enabled)
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.75) : MeshDropColor.ink80)
            }
            Spacer()
        }
        .padding(18)
        .liquidGlass(.rect(22))
    }

    private var actionList: some View {
        LazyVGrid(columns: gridColumns, spacing: 12) {
            actionTile(MD("me.action.history.title"), "clock.arrow.circlepath",
                       badge: "\(historyToday)") {
                if embeddedInSplitDetail { state.padSection = .history } else { state.showHistory = true }
            }
            actionTile(MD("me.action.trust.title"), "checkmark.shield",
                       badge: "\(trustedCount)") {
                if embeddedInSplitDetail { state.padSection = .trust } else { state.showTrustManager = true }
            }
            actionTile(MD("me.action.settings.title"), "gearshape",
                       badge: nil) {
                if embeddedInSplitDetail { state.padSection = .settings } else { state.showSettings = true }
            }
            actionTile(MD("discovery.quick.clipboard"), "doc.on.clipboard",
                       badge: engine.clipboardInbox.isEmpty ? nil : "\(engine.clipboardInbox.count)") {
                if embeddedInSplitDetail { state.padSection = .clipboard } else { state.showClipboardSheet = true }
            }
            if pendingShareCount > 0 {
                actionTile(MD("me.action.pendingShare.title"), "tray.and.arrow.up",
                           badge: "\(pendingShareCount)") {
                    state.pendingShares = PendingShareQueue.shared.unresolvedItems()
                    state.showPendingShareResolver = true
                }
            }
        }
    }

    @ViewBuilder
    private func actionTile(_ title: String, _ icon: String, badge: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(MeshDropColor.limeDeep)
                        .frame(width: 34, height: 34)
                        .background(MeshDropColor.lime.opacity(0.14), in: Circle())
                    Spacer()
                    if let badge {
                        Chip(badge, tone: .lime, mono: true)
                    }
                }
                Text(title)
                    .font(MeshDropFont.body(14.5, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
            .padding(14)
            .liquidGlass(.rect(20))
        }
        .buttonStyle(.plain)
    }
}
