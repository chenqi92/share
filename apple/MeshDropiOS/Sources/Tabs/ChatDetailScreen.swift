import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit
import MeshDropKit

struct ChatDetailScreen: View {
    private enum ComposerDrawer {
        case none
        case emoji
        case actions
    }

    let device: MockDevice
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @StateObject private var preview = ContentPreviewPresenter()
    @StateObject private var voiceRecorder = VoiceMessageRecorder()
    @State private var activeDrawer: ComposerDrawer = .none
    @State private var showFileImporter: Bool = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var pairing = Set<String>()
    @State private var isDropTargeted = false
    @State private var containerSize: CGSize = CGSize(width: 390, height: 678)
    @State private var activeDivisions: [CGRect] = []
    @FocusState private var composerFocused: Bool

    private var composerText: String {
        get { state.composerDrafts[device.conversationID] ?? "" }
    }

    private var composerTextBinding: Binding<String> {
        state.draftBinding(for: device.conversationID)
    }

    private var isCompactHeight: Bool {
        vSize == .compact || (containerSize.height > 0 && containerSize.height < 520)
    }

    private var horizontalFoldCrease: CGRect? {
        guard let primary = DuoLayoutPolicy.primaryDivision(from: activeDivisions, in: containerSize),
              primary.axis == .horizontal,
              primary.rect.minY >= 140,
              containerSize.height - primary.rect.maxY >= 120 else {
            return nil
        }
        return primary.rect
    }

    private var currentDevice: MockDevice {
        if let online = engine.displayDevices.first(where: { $0.conversationID == device.conversationID }) {
            return online
        }
        if let historical = engine.history.first(where: { $0.peer.conversationID == device.conversationID }) {
            return historical.peer.displayMock(isOnline: false)
        }
        return device
    }

    private var realTarget: Device? {
        engine.devices.first(where: { $0.conversationID == device.conversationID })
    }

    private var conversationItems: [HistoryItem] {
        engine.history
            .filter { $0.peer.conversationID == device.conversationID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var hasTextToSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            if conversationItems.isEmpty {
                                emptyHint
                            } else {
                                ForEach(conversationItems) { item in
                                    MsgBubble(
                                        item.displayMessage,
                                        progress: progressFraction(item.status),
                                        onCancel: progressFraction(item.status) != nil ? { engine.cancelTransfer(item.id) } : nil,
                                        onRetry: canRetry(item) ? { engine.retryTransfer(item.id) } : nil
                                    )
                                    .id(item.id)
                                }
                            }
                            Color.clear.frame(height: 12).id("ios-bottom")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .defaultScrollAnchor(.bottom)
                    .mdVerticalBarTitleEdge()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissInputAndDrawer()
                    }
                    .onChange(of: conversationItems.last?.id) { _, _ in
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo("ios-bottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: activeDrawer) { _, newDrawer in
                        if newDrawer != .none {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo("ios-bottom", anchor: .bottom)
                            }
                        }
                    }
                }
                .frame(height: horizontalFoldCrease?.minY)

                if let crease = horizontalFoldCrease {
                    Color.clear.frame(height: max(8, crease.height))
                    Spacer(minLength: 0)
                }

                composerDock
                    .mdVerticalBarEdgeFill()
            }

            if isDropTargeted {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(MeshDropColor.lime, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    )
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName: "arrow.down.doc.fill")
                                .font(.system(size: 36, weight: .semibold))
                                .foregroundStyle(MeshDropColor.lime)
                            Text(MD("tab.send"))
                                .font(MeshDropFont.body(16, weight: .semibold))
                        }
                    }
                    .padding(20)
            }
        }
        .onGeometryChange(for: ChatGeometrySnapshot.self) { proxy in
            ChatGeometrySnapshot(
                size: proxy.size,
                divisions: MDReservedRegions.activeDivisions(in: proxy)
            )
        } action: { snapshot in
            containerSize = snapshot.size
            activeDivisions = snapshot.divisions
        }
        .navigationBarTitleDisplayMode(.inline)
        .contentPreviewHost(preview)
        .toolbar(hSize == .regular ? .automatic : .hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Avatar(initials: currentDevice.initials,
                           color: currentDevice.color,
                           size: 28,
                           online: currentDevice.isOnline)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Text(currentDevice.who)
                                .font(MeshDropFont.body(14.5, weight: .semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let target = realTarget, engine.trusted.contains(where: { $0.fingerprint == target.fingerprint }) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(MeshDropColor.online)
                            }
                        }
                        Text(currentDevice.isOnline ? "\(currentDevice.os) · \(engine.routeLabel(for: realTarget))" : "\(currentDevice.os) · \(MD("status.offline"))")
                            .font(MeshDropFont.mono(9.5))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .foregroundStyle(scheme == .dark ? Color.white.opacity(0.55) : MeshDropColor.ink45)
                    }
                }
            }
            .mdHorizontalOnlyAxis()

            if let target = realTarget,
               target.discoveryEndpoint != nil,
               !engine.trusted.contains(where: { $0.fingerprint == target.fingerprint }) {
                ToolbarItem(placement: .topBarTrailing) {
                    if pairing.contains(target.fingerprint) {
                        ProgressView()
                    } else {
                        Button {
                            pairing.insert(target.fingerprint)
                            Task {
                                _ = await engine.requestPairing(to: target)
                                pairing.remove(target.fingerprint)
                            }
                        } label: {
                            MDToolbarIconLabel(MD("pairing.title"), systemImage: "link.badge.plus")
                        }
                    }
                }
                .mdHighVisibilityPriority()
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard realTarget != nil, !urls.isEmpty else { return false }
            sendFiles(urls)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted && realTarget != nil
        }
        .onAppear(perform: markConversationRead)
        .onChange(of: conversationItems.count) { _, _ in markConversationRead() }
        .onChange(of: composerFocused) { _, focused in
            if focused && activeDrawer != .none {
                withAnimation(.easeOut(duration: 0.16)) {
                    activeDrawer = .none
                }
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { sendFiles(urls) }
        }
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            withAnimation(.easeOut(duration: 0.16)) { activeDrawer = .none }
            Task { await sendPhotos(items) }
        }
    }

    private func dismissInputAndDrawer() {
        composerFocused = false
        if activeDrawer != .none {
            withAnimation(.easeOut(duration: 0.18)) {
                activeDrawer = .none
            }
        }
    }

    private func toggleDrawer(_ target: ComposerDrawer) {
        guard realTarget != nil else { return }
        if activeDrawer == target {
            withAnimation(.easeOut(duration: 0.18)) {
                activeDrawer = .none
            }
            composerFocused = true
        } else {
            composerFocused = false
            withAnimation(.easeOut(duration: 0.2)) {
                activeDrawer = target
            }
        }
    }

    private func progressFraction(_ status: TransferStatus) -> Double? {
        if case let .transferring(done, total) = status, total > 0 {
            return Double(done) / Double(total)
        }
        return nil
    }

    private func canRetry(_ item: HistoryItem) -> Bool {
        guard realTarget != nil, item.direction == .outgoing else { return false }
        switch item.status {
        case .failed, .canceled: return true
        default: return false
        }
    }

    private func markConversationRead() {
        let peerIDs = engine.history
            .filter { $0.peer.conversationID == device.conversationID }
            .map { $0.peer.id }
        for id in Set(peerIDs + [device.id, currentDevice.id]) { engine.markRead(peerID: id) }
    }

    private var emptyHint: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(MeshDropColor.lime.opacity(0.14))
                    .frame(width: 56, height: 56)
                Image(systemName: "arrow.up.and.down.and.sparkles")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(MeshDropColor.lime)
            }
            Text(MD("chat.empty.title"))
                .font(MeshDropFont.body(14, weight: .semibold))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
    }

    // MARK: - 主流单行输入栏 + 底部抽屉（表情 / 更多功能）

    private var composerDock: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.35)

            VStack(spacing: 6) {
                if let err = voiceRecorder.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "mic.slash.fill")
                            .foregroundStyle(MeshDropColor.error)
                        Text(err)
                            .font(MeshDropFont.body(12))
                            .foregroundStyle(MeshDropColor.error)
                        Spacer()
                        Button("关闭") { voiceRecorder.lastError = nil }
                            .buttonStyle(.plain)
                            .font(MeshDropFont.body(12, weight: .semibold))
                    }
                    .padding(.horizontal, 4)
                }

                if voiceRecorder.isRecording {
                    VoiceRecordingBar(
                        recorder: voiceRecorder,
                        onCancel: { voiceRecorder.cancelRecording() },
                        onSend: {
                            if let url = voiceRecorder.stopAndFinalize(), let real = realTarget {
                                engine.sendFile(to: real, sourceURL: url)
                            }
                        }
                    )
                } else {
                    HStack(alignment: .bottom, spacing: 8) {
                        // 左侧：语音按钮
                        Button {
                            dismissInputAndDrawer()
                            voiceRecorder.startRecording()
                        } label: {
                            Image(systemName: "mic")
                                .font(.system(size: 19, weight: .regular))
                                .foregroundStyle(scheme == .dark ? Color.white.opacity(0.82) : MeshDropColor.ink80)
                                .frame(width: 34, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(realTarget == nil)
                        .opacity(realTarget == nil ? 0.4 : 1)

                        // 中央：宽敞自适应多行输入框
                        ZStack(alignment: .leading) {
                            if composerText.isEmpty {
                                Text(realTarget == nil ? MD("chat.composer.offline.placeholder") : MD("chat.composer.placeholder"))
                                    .font(MeshDropFont.body(15))
                                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.42) : MeshDropColor.ink45)
                                    .allowsHitTesting(false)
                            }
                            TextField("", text: composerTextBinding, axis: .vertical)
                                .lineLimit(isCompactHeight ? 1...3 : 1...5)
                                .font(MeshDropFont.body(15))
                                .textFieldStyle(.plain)
                                .submitLabel(.send)
                                .focused($composerFocused)
                                .onSubmit(sendComposed)
                                .disabled(realTarget == nil)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .frame(minHeight: 36)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 19, style: .continuous)
                                .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.86))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 19, style: .continuous)
                                .strokeBorder(scheme == .dark ? Color.white.opacity(0.14) : MeshDropColor.ink12, lineWidth: 0.8)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                        .onTapGesture {
                            if realTarget != nil {
                                activeDrawer = .none
                                composerFocused = true
                            }
                        }

                        // 右侧 1：表情 / 键盘切换
                        Button {
                            toggleDrawer(.emoji)
                        } label: {
                            Image(systemName: activeDrawer == .emoji ? "keyboard" : "face.smiling")
                                .font(.system(size: 20, weight: .regular))
                                .foregroundStyle(activeDrawer == .emoji ? MeshDropColor.limeDeep : (scheme == .dark ? Color.white.opacity(0.82) : MeshDropColor.ink80))
                                .frame(width: 34, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(realTarget == nil)
                        .opacity(realTarget == nil ? 0.4 : 1)

                        // 右侧 2：有字时显示发送，无字时显示 + 功能抽屉
                        if hasTextToSend && realTarget != nil {
                            Button(action: sendComposed) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(MeshDropColor.limeDeep, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, 1)
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        } else {
                            Button {
                                toggleDrawer(.actions)
                            } label: {
                                Image(systemName: "plus.circle")
                                    .font(.system(size: 22, weight: .regular))
                                    .rotationEffect(.degrees(activeDrawer == .actions ? 45 : 0))
                                    .foregroundStyle(activeDrawer == .actions ? MeshDropColor.limeDeep : (scheme == .dark ? Color.white.opacity(0.82) : MeshDropColor.ink80))
                                    .frame(width: 34, height: 36)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(realTarget == nil)
                            .opacity(realTarget == nil ? 0.4 : 1)
                        }
                    }
                    .animation(.easeOut(duration: 0.16), value: hasTextToSend)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)

            if activeDrawer == .emoji {
                EmojiDrawerPanel(
                    preferredHeight: DuoLayoutPolicy.emojiDrawerHeight(
                        containerHeight: containerSize.height,
                        isVerticallyCompact: vSize == .compact
                    ),
                    onSelectEmoji: { emoji in
                        composerTextBinding.wrappedValue += emoji
                    },
                    onSendSticker: { sticker in
                        if let real = realTarget {
                            engine.sendText(to: real, content: sticker)
                        }
                    },
                    onDeleteBackward: {
                        if !composerTextBinding.wrappedValue.isEmpty {
                            composerTextBinding.wrappedValue.removeLast()
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if activeDrawer == .actions {
                actionDrawerGrid
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onDisappear {
            if voiceRecorder.isRecording { voiceRecorder.cancelRecording() }
        }
    }

    private var actionDrawerGrid: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.45)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 18) {
                PhotosPicker(selection: $photoSelection,
                             maxSelectionCount: 0,
                             matching: .any(of: [.images, .videos])) {
                    actionTile(icon: "photo.on.rectangle.angled", title: "相册", tint: MeshDropColor.lime)
                }
                .buttonStyle(.plain)

                Button {
                    activeDrawer = .none
                    showFileImporter = true
                } label: {
                    actionTile(icon: "folder.fill", title: "文件", tint: MeshDropColor.sky)
                }
                .buttonStyle(.plain)

                Button {
                    activeDrawer = .none
                    pasteAndSend()
                } label: {
                    actionTile(icon: "doc.on.clipboard.fill", title: "剪贴板", tint: MeshDropColor.online)
                }
                .buttonStyle(.plain)

                Button {
                    activeDrawer = .none
                    voiceRecorder.startRecording()
                } label: {
                    actionTile(icon: "mic.fill", title: "语音", tint: MeshDropColor.flame)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, isCompactHeight ? 12 : 22)
        }
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private func actionTile(icon: String, title: String, tint: Color) -> some View {
        let tileSize: CGFloat = isCompactHeight ? 46 : 58
        return VStack(spacing: isCompactHeight ? 5 : 8) {
            RoundedRectangle(cornerRadius: isCompactHeight ? 13 : 16, style: .continuous)
                .fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.88))
                .overlay(
                    RoundedRectangle(cornerRadius: isCompactHeight ? 13 : 16, style: .continuous)
                        .strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : MeshDropColor.ink12, lineWidth: 0.7)
                )
                .frame(width: tileSize, height: tileSize)
                .overlay {
                    Image(systemName: icon)
                        .font(.system(size: isCompactHeight ? 18 : 22, weight: .medium))
                        .foregroundStyle(tint)
                }

            Text(title)
                .font(MeshDropFont.body(12, weight: .medium))
                .foregroundStyle(scheme == .dark ? Color.white.opacity(0.76) : MeshDropColor.ink60)
        }
    }

    private func sendComposed() {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let real = realTarget else { return }
        engine.sendText(to: real, content: trimmed)
        composerTextBinding.wrappedValue = ""
    }

    private func pasteAndSend() {
        guard let real = realTarget else { return }
        let pb = UIPasteboard.general
        if let image = pb.image, let png = image.pngData() {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Clipboard-\(Int(Date().timeIntervalSince1970)).png")
            if (try? png.write(to: url)) != nil {
                engine.sendFile(to: real, sourceURL: url)
                return
            }
        }
        if let text = pb.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            engine.sendText(to: real, content: text)
        }
    }

    private func sendFiles(_ urls: [URL]) {
        guard let real = realTarget else { return }
        for url in urls {
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            engine.sendFile(to: real, sourceURL: url)
        }
    }

    private func sendPhotos(_ items: [PhotosPickerItem]) async {
        defer { photoSelection = [] }
        guard let real = realTarget else { return }
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let ext = item.supportedContentTypes.first(where: { $0.preferredFilenameExtension != nil })?
                .preferredFilenameExtension ?? "jpg"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("MEDIA-\(UUID().uuidString).\(ext)")
            do {
                try data.write(to: url)
                engine.sendFile(to: real, sourceURL: url)
            } catch {
                continue
            }
        }
    }
}

private struct ChatGeometrySnapshot: Equatable {
    let size: CGSize
    let divisions: [CGRect]
}
