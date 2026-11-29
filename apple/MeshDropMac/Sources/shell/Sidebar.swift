import SwiftUI
import MeshDropKit

/// 全通透冰川侧边栏：顶部 `52pt` 与主工作区顶栏严丝合缝共面（无断层），底部工具钮与顶栏按钮同构统一。
struct Sidebar: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared
    @Environment(\.colorScheme) private var scheme
    var onCollapseSidebar: (() -> Void)? = nil
    @State private var dropTargetDeviceID: String? = nil

    private var filteredDevices: [MockDevice] {
        let q = state.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return state.engineDevices }
        return state.engineDevices.filter {
            $0.name.lowercased().contains(q)
                || $0.who.lowercased().contains(q)
                || $0.os.lowercased().contains(q)
                || $0.hostIP.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            // 顶部 52pt：红黄绿灯自然留位 + 品牌标识 + 拖拽层 + 统一折叠按钮
            ZStack {
                if ProcessInfo.processInfo.environment["MESHDROP_SCREENSHOT"] != "1" {
                    WindowDragArea()
                }
                HStack(spacing: 8) {
                    Spacer().frame(width: 68)
                    MeshDropLockup(size: 17)
                        .allowsHitTesting(false)
                    Spacer()
                    if let onCollapseSidebar {
                        MacToolbarPill(icon: "sidebar.left", helpText: "收起侧边栏", action: onCollapseSidebar)
                    }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 52)

            // 雷达 / 对话双主模式切换胶囊
            HStack(spacing: 6) {
                modeSegment(
                    tab: .discovery,
                    icon: "dot.radiowaves.left.and.right",
                    label: String(localized: "sidebar.nav.discovery"),
                    badge: state.engineDevices.isEmpty ? nil : "\(state.engineDevices.count)"
                )
                modeSegment(
                    tab: .chat,
                    icon: "bubble.left.and.bubble.right.fill",
                    label: String(localized: "sidebar.nav.chat"),
                    badge: engine.unreadTotal > 0 ? "\(engine.unreadTotal)" : nil
                )
            }
            .padding(4)
            .waterDroplet(cornerRadius: 14, elevated: false)
            .padding(.horizontal, 14)

            // 实时搜索框
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MeshDropColor.textMuted)
                TextField(String(localized: "sidebar.search"), text: $state.searchQuery)
                    .textFieldStyle(.plain)
                    .font(MeshDropFont.body(size: 12.5))
                    .foregroundStyle(MeshDropColor.textPrimary)
                if !state.searchQuery.isEmpty {
                    Button {
                        state.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(MeshDropColor.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .waterDroplet(cornerRadius: 12, elevated: false)
            .padding(.horizontal, 14)

            // 在线设备列表（支持拖拽文件直传）
            PageScroll {
                VStack(alignment: .leading, spacing: 4) {
                    if filteredDevices.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: state.isScanning ? "wave.3.right" : "wifi")
                                .font(.system(size: 20, weight: .light))
                                .foregroundStyle(MeshDropColor.textMuted)
                            Text(state.isScanning ? "sidebar.scanning" : "sidebar.noDevices")
                                .font(MeshDropFont.body(size: 12, weight: .medium))
                                .foregroundStyle(MeshDropColor.textMuted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                    } else {
                        ForEach(filteredDevices) { dev in
                            let isTrusted = engine.trusted.contains { $0.fingerprint == dev.fingerprint }
                            let unread = engine.unreadByPeer[dev.id] ?? 0
                            DeviceCard(
                                device: dev,
                                selected: state.tab == .chat && dev.id == state.selectedDeviceID,
                                trusted: isTrusted,
                                unreadCount: unread,
                                isDropTargeted: dropTargetDeviceID == dev.id
                            )
                            .onTapGesture {
                                state.selectedDeviceID = dev.id
                                engine.markRead(peerID: dev.id)
                                state.tab = .chat
                            }
                            .dropDestination(for: URL.self) { urls, _ in
                                let files = urls.filter(\.isFileURL)
                                guard !files.isEmpty else { return false }
                                state.selectedDeviceID = dev.id
                                state.tab = .chat
                                state.sendFiles(toDeviceID: dev.id, fileURLs: files)
                                return true
                            } isTargeted: { targeted in
                                dropTargetDeviceID = targeted ? dev.id : (dropTargetDeviceID == dev.id ? nil : dropTargetDeviceID)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            let activeCount = state.engineHistory.filter { $0.status == .transferring }.count
            if activeCount > 0 {
                Button {
                    state.tab = .transfers
                } label: {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("\(activeCount)")
                            .font(MeshDropFont.mono(size: 11, weight: .bold))
                        Text("transfers.filter.active")
                            .font(MeshDropFont.body(size: 12, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(MeshDropColor.limeDeep)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .waterDroplet(cornerRadius: 14, tint: MeshDropColor.accent, elevated: false)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
            }

            // 底部统一水滴工具栏 + 本机身份卡
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    utilityPill(.clipboard, icon: "doc.on.clipboard", helpKey: "sidebar.nav.clipboard",
                                badge: state.clipboardInbox.isEmpty ? nil : "\(state.clipboardInbox.count)")
                    utilityPill(.transfers, icon: "arrow.up.arrow.down", helpKey: "sidebar.nav.transfers", badge: nil)
                    utilityPill(.history, icon: "clock.arrow.circlepath", helpKey: "sidebar.nav.history", badge: nil)
                    utilityPill(.trust, icon: "checkmark.shield", helpKey: "trust.title", badge: nil)
                    utilityPill(.settings, icon: "gearshape", helpKey: "sidebar.nav.settings", badge: nil)
                }

                HStack(spacing: 10) {
                    Avatar(
                        initials: String(state.displayName.prefix(2)).uppercased(),
                        color: Color(hex: 0x7DD3FC),
                        size: 32,
                        ring: true,
                        ringColor: engine.visibleOnLan ? MeshDropColor.online : MeshDropColor.textMuted
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: state.displayName)
                            .font(MeshDropFont.body(size: 12.5, weight: .semibold))
                            .foregroundStyle(MeshDropColor.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(engine.visibleOnLan ? MeshDropColor.online : MeshDropColor.textMuted)
                                .frame(width: 6, height: 6)
                            Text(state.localIPSummary)
                                .font(MeshDropFont.mono(size: 10))
                                .foregroundStyle(MeshDropColor.textMuted)
                        }
                    }
                    Spacer(minLength: 0)
                    if let err = state.lastError {
                        Button {
                            state.clearError()
                        } label: {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(MeshDropColor.error)
                        }
                        .buttonStyle(.plain)
                        .help(err)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .waterDroplet(cornerRadius: 16, elevated: false)
                .contentShape(Rectangle())
                .onTapGesture { state.tab = .settings }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .frame(width: 256)
        .background(
            scheme == .dark
                ? Color(hex: 0x091322, opacity: 0.42)
                : Color.white.opacity(0.36)
        )
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(MeshDropColor.divider.opacity(0.65))
                .frame(width: 1)
        }
    }

    @ViewBuilder
    private func modeSegment(tab: MainTab, icon: String, label: String, badge: String?) -> some View {
        let active = state.tab == tab
        Button {
            state.tab = tab
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(label)
                    .font(MeshDropFont.body(size: 12, weight: .semibold))
                    .lineLimit(1)
                if let badge {
                    Text(badge)
                        .font(MeshDropFont.mono(size: 9.5, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule().fill(active ? Color.white.opacity(0.24) : MeshDropColor.limeFill)
                        )
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(active ? Color.white : MeshDropColor.textSecondary)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: Color(hex: 0x0284C7, opacity: 0.28), radius: 6, x: 0, y: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func utilityPill(_ tab: MainTab, icon: String, helpKey: String, badge: String?) -> some View {
        let active = state.tab == tab
        Button {
            state.tab = tab
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(active ? Color.white : MeshDropColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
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
                        } else {
                            Capsule(style: .continuous)
                                .fill(.clear)
                                .dropletCapsule()
                        }
                    }
                if let badge {
                    Text(badge)
                        .font(MeshDropFont.mono(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(MeshDropColor.accent, in: Capsule())
                        .offset(x: -2, y: -2)
                }
            }
        }
        .buttonStyle(.plain)
        .help(LocalizedStringKey(helpKey))
    }
}
