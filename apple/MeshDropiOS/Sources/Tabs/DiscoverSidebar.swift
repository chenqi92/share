import SwiftUI
import MeshDropKit

struct DiscoverSidebar: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.meshLimeWash) private var limeWash
    @Environment(\.meshMuted) private var muted
    @Binding var section: PadSection
    var onSelectDestination: (() -> Void)? = nil

    @State private var sidebarWidth: CGFloat = 300
    @State private var showVPNSheet = false

    private var devices: [MockDevice] { engine.displayDevices }
    private var me: MockMe { engine.displaySelf }

    private var activeTransferCount: Int {
        engine.history.filter {
            if case .transferring = $0.status { return true }
            return false
        }.count
    }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        MeshDropLockup(size: 16)
                        Spacer(minLength: 4)
                        Chip(engine.routeLabel, tone: .lime, mono: true)
                        Chip(
                            String(format: MD("live.count"), devices.filter(\.isOnline).count),
                            tone: .outline,
                            mono: true,
                            icon: "circle.fill"
                        )
                    }

                    Radar(
                        devices: devices.filter(\.isOnline),
                        mode: .sweep,
                        selectedDevice: state.selectedDeviceDisplay(engine: engine),
                        meIP: me.ip,
                        diameter: DuoLayoutPolicy.sidebarRadarDiameter(sidebarWidth: sidebarWidth),
                        onSelect: { d in
                            state.selectedDeviceID = d.id
                            state.hasActiveChatContext = true
                            section = .chat
                            onSelectDestination?()
                        }
                    )
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 6) {
                        if devices.isEmpty {
                            Text(MD("discovery.sidebar.devices.empty"))
                                .font(MeshDropFont.body(12))
                                .foregroundStyle(muted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        } else {
                            ForEach(devices) { d in
                                let unread = engine.unreadByPeer[d.id] ?? 0
                                DeviceCard(
                                    d,
                                    selected: section == .chat && state.selectedDeviceDisplay(engine: engine).conversationID == d.conversationID,
                                    dense: true,
                                    unreadCount: unread
                                )
                                .onTapGesture {
                                    state.selectedDeviceID = d.id
                                    state.hasActiveChatContext = true
                                    engine.markRead(peerID: d.id)
                                    section = .chat
                                    onSelectDestination?()
                                }
                                .contextMenu {
                                    Button(MD("discovery.menu.send")) {
                                        state.selectedDeviceID = d.id
                                        state.presentSend(.text)
                                    }
                                    Divider()
                                    Button(MD("discovery.menu.revokeTrust"), role: .destructive) {
                                        if let real = engine.realDevice(for: d.id) {
                                            engine.revokeTrust(fingerprint: real.fingerprint)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Divider().opacity(0.45)

                    VStack(alignment: .leading, spacing: 4) {
                        sectionRow(
                            MD("discovery.sidebar.section.chat"),
                            "paperplane",
                            .chat,
                            badge: engine.unreadTotal > 0 ? "\(engine.unreadTotal)" : nil
                        )
                        sectionRow(
                            MD("discovery.sidebar.section.transfers"),
                            "arrow.up.arrow.down",
                            .transfers,
                            badge: activeTransferCount > 0 ? "\(activeTransferCount)" : nil
                        )
                        sectionRow(
                            MD("discovery.quick.clipboard"),
                            "doc.on.clipboard",
                            .clipboard,
                            badge: engine.clipboardInbox.isEmpty ? nil : "\(engine.clipboardInbox.count)"
                        )
                        sectionRow(
                            MD("discovery.sidebar.section.history"),
                            "clock.arrow.circlepath",
                            .history
                        )
                        sectionRow(
                            MD("discovery.sidebar.section.trust"),
                            "checkmark.shield",
                            .trust,
                            badge: engine.trusted.isEmpty ? nil : "\(engine.trusted.count)"
                        )
                        sectionRow(
                            MD("tab.me"),
                            "person.circle",
                            .me
                        )
                        sectionRow(
                            MD("discovery.sidebar.section.settings"),
                            "gearshape",
                            .settings
                        )
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .refreshable {
                engine.refreshDiscovery()
                engine.probeVPNPeersNow()
            }
            .mdVerticalBarTitleEdge()
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            sidebarWidth = width
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showVPNSheet = true
                } label: {
                    MDToolbarIconLabel(MD("discovery.directConnect"), systemImage: "network.badge.shield.half.filled")
                }
                .popover(isPresented: $showVPNSheet) {
                    VPNQuickConnectPopover(engine: engine)
                }

                Button {
                    engine.refreshDiscovery()
                    engine.probeVPNPeersNow()
                } label: {
                    MDToolbarIconLabel(MD("discovery.refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(engine.isStarting)

                Button {
                    state.presentSend(.text)
                } label: {
                    MDToolbarIconLabel(MD("tab.send"), systemImage: "square.and.pencil")
                }
            }
            .mdHighVisibilityPriority()
        }
    }

    @ViewBuilder
    private func sectionRow(
        _ label: String,
        _ symbol: String,
        _ target: PadSection,
        badge: String? = nil
    ) -> some View {
        let selected = section == target
        let textPrimary = scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink
        Button {
            section = target
            onSelectDestination?()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                Text(label)
                    .font(MeshDropFont.body(13.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(MeshDropFont.mono(10, weight: .bold))
                        .foregroundStyle(selected ? .white : MeshDropColor.limeDeep)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(selected ? MeshDropColor.limeDeep : MeshDropColor.lime.opacity(0.18))
                        )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .foregroundStyle(selected ? textPrimary : muted)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? limeWash : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? MeshDropColor.lime.opacity(0.5) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
