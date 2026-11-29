import AppKit
import SwiftUI
import UniformTypeIdentifiers
import MeshDropKit

struct ChatPage: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared
    var forceDragOverlay: Bool = false
    @StateObject private var preview = ContentPreviewPresenter()
    @StateObject private var voiceRecorder = VoiceMessageRecorder()
    @State private var composer: String = ""
    @State private var isDropTargeted: Bool = false
    @State private var pairingInFlight: Bool = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if let target = liveTarget, !isTrustedPeer {
                    untrustedPeerBanner(target: target)
                }
                ZStack {
                    messages
                    if forceDragOverlay || isDropTargeted {
                        dropOverlay
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                composerBar
            }
            .contentPreviewHost(preview)
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty, canSend else { return false }
            state.sendFiles(toDeviceID: state.selectedDeviceID, fileURLs: files)
            return true
        } isTargeted: { targeted in
            withAnimation(.easeOut(duration: 0.16)) {
                isDropTargeted = targeted && canSend
            }
        }
        .onAppear {
            if !state.selectedDeviceID.isEmpty {
                engine.markRead(peerID: state.selectedDeviceID)
            }
        }
        .onChange(of: state.selectedDeviceID) { _, newID in
            if !newID.isEmpty { engine.markRead(peerID: newID) }
        }
        .onDisappear {
            if voiceRecorder.isRecording {
                voiceRecorder.cancelRecording()
            }
        }
    }

    private var dev: MockDevice { state.selectedDevice }
    private var canSend: Bool { state.canSendToSelectedDevice }
    private var liveTarget: Device? {
        engine.devices.first { $0.conversationID == state.selectedConversationID }
    }
    private var isTrustedPeer: Bool {
        let fp = liveTarget?.fingerprint ?? dev.fingerprint
        return !fp.isEmpty && engine.trusted.contains { $0.fingerprint == fp }
    }

    private var conversation: [HistoryItem] {
        state.engineHistoryItems
            .filter { $0.peer.conversationID == state.selectedConversationID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: - 未配对轻量提示条（主标题与按钮已迁入原生 macOS 顶栏工具栏）

    private func untrustedPeerBanner(target: Device) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled")
                .foregroundStyle(MeshDropColor.accent)
            Text(target.humanFingerprint)
                .font(MeshDropFont.mono(size: 10.5))
                .foregroundStyle(MeshDropColor.textSecondary)
                .lineLimit(1)
            Spacer()
            Button {
                pairingInFlight = true
                Task {
                    _ = await engine.requestPairing(to: target)
                    pairingInFlight = false
                }
            } label: {
                HStack(spacing: 5) {
                    if pairingInFlight {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    Text("pairing.request")
                        .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .dropletCapsule(tint: MeshDropColor.accent)
            }
            .buttonStyle(.plain)
            .disabled(pairingInFlight)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .waterDroplet(cornerRadius: 14, elevated: false)
        .padding(.horizontal, 24)
        .padding(.top, 4)
    }

    // MARK: - 消息流

    private var messages: some View {
        ScrollViewReader { proxy in
            PageScroll {
                VStack(spacing: 14) {
                    if conversation.isEmpty {
                        emptyHint
                    } else {
                        ForEach(conversation) { item in
                            bubble(for: item)
                                .id(item.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("latest-message")
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: state.selectedConversationID) { _, _ in proxy.scrollTo("latest-message", anchor: .bottom) }
            .onChange(of: conversation.last?.id) { _, _ in proxy.scrollTo("latest-message", anchor: .bottom) }
        }
    }

    private var emptyHint: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(MeshDropColor.limeFill)
                    .frame(width: 64, height: 64)
                Image(systemName: state.selectedDeviceID.isEmpty ? "dot.radiowaves.left.and.right" : "arrow.up.and.down.and.sparkles")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(MeshDropColor.limeDeep)
            }
            Text(state.selectedDeviceID.isEmpty ? "chat.empty.noDevice.title" : "chat.empty.noMessages.title")
                .font(MeshDropFont.body(size: 14, weight: .semibold))
                .foregroundStyle(MeshDropColor.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }

    @ViewBuilder
    private func bubble(for item: HistoryItem) -> some View {
        let side: BubbleSide = item.direction == .outgoing ? .outgoing : .incoming
        let time = Self.timeFormatter.string(from: item.createdAt)
        switch item.kind {
        case .text(let content):
            let isStructuredDoc = ParsedRichDocument(content).isStructuredCardPreferred
            MsgBubble(
                side: side,
                kind: isStructuredDoc ? .document : .text,
                time: time,
                delivered: isDelivered(item),
                copyText: content,
                status: item.status,
                onRetry: retryAction(for: item),
                historyID: item.id
            ) {
                CollapsibleRichMessageView(content, isOutgoing: side == .outgoing)
                    .font(MeshDropFont.body(size: 13.5))
            }
        case .file(let name, let size, let url):
            let prog = progressFraction(item.status)
            MsgBubble(
                side: side,
                kind: .file,
                time: time,
                delivered: isDelivered(item),
                fileURL: url,
                fileCompleted: item.status == .completed,
                status: item.status,
                onRetry: retryAction(for: item),
                historyID: item.id
            ) {
                RichFileBubbleView(
                    fileName: name,
                    sizeLabel: fileSizeLabel(size: size, status: item.status, id: item.id),
                    url: url,
                    completed: item.status == .completed,
                    progress: prog,
                    isOutgoing: side == .outgoing,
                    onCancel: prog != nil ? { state.cancelTransfer(item.id) } : nil,
                    onRetry: retryAction(for: item)
                )
            }
        }
    }

    // MARK: - 桌面端双层输入坞（工具图标条 + 全宽多行输入区）

    private var composerBar: some View {
        VStack(spacing: 8) {
            if let err = voiceRecorder.lastError {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .foregroundStyle(MeshDropColor.error)
                    Text(err)
                        .font(MeshDropFont.body(size: 11.5))
                        .foregroundStyle(MeshDropColor.error)
                    Spacer()
                    Button("关闭") { voiceRecorder.lastError = nil }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 6)
            }

            if voiceRecorder.isRecording {
                VoiceRecordingBar(
                    recorder: voiceRecorder,
                    onCancel: { voiceRecorder.cancelRecording() },
                    onSend: {
                        if let url = voiceRecorder.stopAndFinalize(), let target = liveTarget {
                            engine.sendFile(to: target, sourceURL: url)
                        }
                    }
                )
            } else {
                VStack(spacing: 0) {
                    // 顶栏工具条：表情 / 图片与视频 / 文件 / 剪贴板 / 语音
                    HStack(spacing: 4) {
                        EmojiPickerButton(
                            size: 28,
                            flatToolbarStyle: true,
                            onInsertEmoji: { emoji in composer += emoji },
                            onSendStickerEmoji: { sticker in
                                guard canSend else { return }
                                state.sendText(toDeviceID: state.selectedDeviceID, content: sticker)
                            }
                        )
                        .help("表情与贴纸")

                        composerToolButton(icon: "photo.on.rectangle.angled", helpText: "发送图片或视频") {
                            pickFiles(mediaOnly: true)
                        }
                        composerToolButton(icon: "paperclip", helpText: String(localized: "chat.picker.files.title")) {
                            pickFiles(mediaOnly: false)
                        }
                        composerToolButton(icon: "doc.on.clipboard", helpText: String(localized: "clipboard.push.help")) {
                            pasteAndSendFromClipboard()
                        }
                        composerToolButton(icon: "mic", helpText: "录制语音消息") {
                            voiceRecorder.startRecording()
                        }

                        Spacer()
                    }
                    .disabled(!canSend)
                    .opacity(canSend ? 1 : 0.4)
                    .padding(.horizontal, 10)
                    .padding(.top, 7)
                    .padding(.bottom, 4)

                    // 主输入区 + 右下角发送按钮
                    HStack(alignment: .bottom, spacing: 10) {
                        TextField(composerPlaceholder, text: $composer, axis: .vertical)
                            .lineLimit(2...6)
                            .textFieldStyle(.plain)
                            .font(MeshDropFont.body(size: 13.5))
                            .foregroundStyle(MeshDropColor.textPrimary)
                            .onSubmit(sendComposed)
                            .disabled(!canSend)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .topLeading)

                        let canSubmit = canSend && !composer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        Button(action: sendComposed) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(canSubmit ? .white : MeshDropColor.textMuted)
                                .frame(width: 30, height: 30)
                                .background(
                                    Circle().fill(canSubmit ? MeshDropColor.accent : MeshDropColor.ink06)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
                }
                .waterDroplet(cornerRadius: 16, elevated: false)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .onPasteCommand(of: [.fileURL, .png, .tiff, .plainText]) { providers in
            handleItemProvidersPaste(providers)
        }
    }

    private func composerToolButton(icon: String, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(MeshDropColor.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func retryAction(for item: HistoryItem) -> (() -> Void)? {
        guard canSend, item.direction == .outgoing else { return nil }
        switch item.status {
        case .failed, .canceled: break
        default: return nil
        }
        if case .file(_, _, let url) = item.kind, LocalFileContent.readableURL(url) == nil { return nil }
        return { engine.retryTransfer(item.id) }
    }

    private var composerPlaceholder: String {
        if state.selectedDeviceID.isEmpty { return String(localized: "chat.composer.placeholder.waiting") }
        if !canSend { return String(localized: "chat.composer.placeholder.offline") }
        return String(format: String(localized: "chat.composer.placeholder.send"), dev.who)
    }

    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(MeshDropColor.limeFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(
                            MeshDropColor.accent,
                            style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                        )
                )
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(MeshDropColor.limeDeep)
                Text("chat.drop.title")
                    .font(MeshDropFont.display(size: 24, weight: .bold))
                    .foregroundStyle(MeshDropColor.textPrimary)
                if !state.dragFileSummary.isEmpty {
                    Text(state.dragFileSummary)
                        .font(MeshDropFont.mono(size: 12, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textSecondary)
                }
            }
        }
        .padding(20)
    }

    // MARK: - 发送与粘贴

    private func sendComposed() {
        let trimmed = composer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, canSend else { return }
        state.sendText(toDeviceID: state.selectedDeviceID, content: trimmed)
        composer = ""
    }

    private func pickFiles(mediaOnly: Bool) {
        guard canSend, let target = liveTarget else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.title = mediaOnly ? "选择图片或视频" : String(localized: "chat.picker.files.title")
        panel.prompt = String(localized: "chat.picker.send")
        if mediaOnly {
            panel.allowedContentTypes = [.image, .movie, .video, .audiovisualContent]
        }
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            engine.sendFiles(to: target, sourceURLs: panel.urls)
        }
    }

    private func pasteAndSendFromClipboard() {
        guard canSend, let target = liveTarget else { return }
        let pb = NSPasteboard.general

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            engine.sendFiles(to: target, sourceURLs: urls)
            return
        }

        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let stamp = Int(Date().timeIntervalSince1970)
            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("Clipboard-\(stamp).png")
            if (try? png.write(to: tempURL)) != nil {
                engine.sendFile(to: target, sourceURL: tempURL)
                return
            }
        }

        if let str = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !str.isEmpty {
            engine.sendText(to: target, content: str)
        }
    }

    private func handleItemProvidersPaste(_ providers: [NSItemProvider]) {
        guard canSend else { return }
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty, let target = liveTarget {
            engine.sendFiles(to: target, sourceURLs: urls)
            return
        }
        if pb.string(forType: .string) == nil, NSImage(pasteboard: pb) != nil {
            pasteAndSendFromClipboard()
            return
        }
        if let str = pb.string(forType: .string), !str.isEmpty {
            composer += str
        }
        _ = providers
    }

    private func isDelivered(_ item: HistoryItem) -> Bool {
        item.direction == .outgoing && item.status == .completed
    }

    private func progressFraction(_ status: TransferStatus) -> Double? {
        if case let .transferring(done, total) = status, total > 0 {
            return Double(done) / Double(total)
        }
        return nil
    }

    private func fileSizeLabel(size: UInt64, status: TransferStatus, id: UUID) -> String {
        let base = Self.byteFormatter.string(fromByteCount: Int64(size))
        switch status {
        case .completed:
            return base
        case let .transferring(done, total) where total > 0:
            let pct = Int(Double(done) / Double(total) * 100)
            if let m = state.transferMetrics[id], m.bytesPerSec > 1 {
                let spd = Self.byteFormatter.string(fromByteCount: Int64(m.bytesPerSec))
                return "\(base) · \(pct)% · \(spd)/s"
            }
            return "\(base) · \(pct)%"
        case .waitingApproval, .pending:
            return String(format: String(localized: "chat.file.waiting"), base)
        case .failed:
            return String(format: String(localized: "chat.file.failed"), base)
        case .canceled:
            return String(format: String(localized: "chat.file.canceled"), base)
        default:
            return base
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()
}
