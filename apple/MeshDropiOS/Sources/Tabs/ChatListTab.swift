import SwiftUI
import MeshDropKit

struct ChatListTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme

    private func mergeKey(_ device: MockDevice) -> String {
        device.conversationID
    }

    private var devices: [MockDevice] {
        var seen = Set<String>()
        var merged: [MockDevice] = []

        func append(_ device: MockDevice) {
            let key = mergeKey(device)
            guard !seen.contains(key) else { return }
            seen.insert(key)
            merged.append(device)
        }

        engine.displayDevices.forEach(append)
        engine.history
            .sorted { $0.createdAt > $1.createdAt }
            .forEach { item in
                append(item.peer.displayMock(isOnline: false))
            }
        return merged
    }

    private var recents: [(device: MockDevice, lastMsg: String?, lastTime: String?, unread: Int)] {
        let history = engine.history
        return devices.map { d in
            let key = mergeKey(d)
            let related = history.first(where: { $0.peer.conversationID == key })
            return (d, ChatListTab.previewLine(related),
                    related.map { HistoryItem.timeFormatter.string(from: $0.createdAt) },
                    engine.unreadByPeer[d.id] ?? 0)
        }
    }

    static func previewLine(_ item: HistoryItem?) -> String? {
        guard let item else { return nil }
        switch item.kind {
        case .text(let t):
            return t.count > 28 ? String(t.prefix(28)) + "…" : t
        case .file(let name, let size, _):
            return "\(name) · \(HistoryItem.byteFormatter.string(fromByteCount: Int64(size)))"
        }
    }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(MD("chatList.title"))
                        .font(MeshDropFont.display(28, weight: .bold))
                        .padding(.bottom, 2)

                    if devices.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.left.arrow.right.circle")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(MeshDropColor.lime)
                            Text(MD("chatList.empty.title"))
                                .font(MeshDropFont.body(14, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 140)
                        .liquidGlass(.rect(20))
                    } else {
                        ForEach(recents, id: \.device.id) { r in
                            chatRow(r.device, unread: r.unread,
                                    last: r.lastMsg ?? r.device.os, lastTime: r.lastTime ?? "")
                        }
                    }
                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .mdReadableColumn(maxWidth: 740)
            }
            .mdVerticalBarTitleEdge()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                MeshDropLockup(size: 17)
            }
            .mdHorizontalOnlyAxis()

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { state.showClipboardSheet = true } label: {
                    MDToolbarIconLabel(MD("discovery.quick.clipboard"), systemImage: "doc.on.clipboard")
                }
                Button { state.presentSend(.text) } label: {
                    MDToolbarIconLabel(MD("tab.send"), systemImage: "square.and.pencil")
                }
            }
            .mdHighVisibilityPriority()
        }
        .navigationDestination(for: String.self) { id in
            ChatDetailScreen(device: deviceForChat(id) ?? MockDevice.placeholder)
        }
    }

    private func chatRow(_ d: MockDevice, unread: Int, last: String, lastTime: String) -> some View {
        NavigationLink(value: d.conversationID) {
            HStack(spacing: 12) {
                Avatar(initials: d.initials, color: d.color, size: 44,
                       ring: unread > 0 ? .lime : .none, online: d.isOnline)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(d.who)
                            .font(MeshDropFont.body(15, weight: .semibold))
                            .foregroundStyle(scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink)
                        KindGlyph(d.kind, size: 10)
                        Spacer(minLength: 4)
                        Text(lastTime)
                            .font(MeshDropFont.mono(10))
                            .foregroundStyle(muted)
                    }
                    HStack(spacing: 6) {
                        Text(last)
                            .font(MeshDropFont.body(13))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if unread > 0 {
                            Text("\(unread)")
                                .font(MeshDropFont.mono(10.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(MeshDropColor.limeDeep))
                        }
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .liquidGlass(.rect(18))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded {
            state.selectedDeviceID = d.id
            state.hasActiveChatContext = true
            engine.markRead(peerID: d.id)
        })
    }

    private func deviceForChat(_ id: String) -> MockDevice? {
        engine.displayDevices.first(where: { $0.conversationID == id })
        ?? engine.history.first(where: { $0.peer.conversationID == id })?.peer.displayMock(isOnline: false)
    }

    private var muted: Color { scheme == .dark ? Color.white.opacity(0.55) : MeshDropColor.ink45 }
}
