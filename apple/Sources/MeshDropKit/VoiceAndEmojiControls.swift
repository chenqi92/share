#if os(macOS) || os(iOS)
import SwiftUI
import AVFoundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - 1. 跨平台语音消息录制器（AAC .m4a + 实时电平波形）

@MainActor
public final class VoiceMessageRecorder: NSObject, ObservableObject {
    @Published public private(set) var isRecording = false
    @Published public private(set) var elapsedSeconds: TimeInterval = 0
    @Published public private(set) var levels: [CGFloat] = Array(repeating: 0.2, count: 18)
    @Published public var lastError: String?

    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var meterTask: Task<Void, Never>?

    public override init() {
        super.init()
    }

    public func startRecording() {
        guard !isRecording else { return }
        lastError = nil
        Task {
            let granted = await Self.requestMicrophoneAccess()
            guard granted else {
                self.lastError = "未开启麦克风权限"
                return
            }
            self.beginSessionAndRecord()
        }
    }

    public func cancelRecording() {
        meterTask?.cancel()
        meterTask = nil
        recorder?.stop()
        recorder = nil
        isRecording = false
        elapsedSeconds = 0
        if let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
            recordingURL = nil
        }
        deactivateSessionIfNeeded()
    }

    public func stopAndFinalize() -> URL? {
        meterTask?.cancel()
        meterTask = nil
        guard isRecording, let rec = recorder, let url = recordingURL else {
            cancelRecording()
            return nil
        }
        let duration = rec.currentTime
        rec.stop()
        recorder = nil
        isRecording = false
        elapsedSeconds = 0
        recordingURL = nil
        deactivateSessionIfNeeded()

        guard duration >= 0.35,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sz = (attrs[.size] as? NSNumber)?.uint64Value,
              sz > 256 else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return url
    }

    private func beginSessionAndRecord() {
        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try session.setActive(true)
        } catch {
            lastError = error.localizedDescription
            return
        }
        #endif

        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        let name = "Voice-\(formatter.string(from: Date())).m4a"
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: outURL)

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            let rec = try AVAudioRecorder(url: outURL, settings: settings)
            rec.isMeteringEnabled = true
            guard rec.prepareToRecord(), rec.record() else {
                lastError = "无法启动麦克风录音"
                return
            }
            recorder = rec
            recordingURL = outURL
            elapsedSeconds = 0
            levels = Array(repeating: 0.2, count: 18)
            isRecording = true

            meterTask = Task { @MainActor [weak self] in
                while let self, !Task.isCancelled, self.isRecording, let r = self.recorder {
                    r.updateMeters()
                    self.elapsedSeconds = r.currentTime
                    let db = r.averagePower(forChannel: 0) // -160 ... 0
                    let normalized = CGFloat(max(0.14, min(1.0, (db + 52) / 52)))
                    var next = self.levels
                    if !next.isEmpty { next.removeFirst() }
                    next.append(normalized)
                    self.levels = next
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func deactivateSessionIfNeeded() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private static func requestMicrophoneAccess() async -> Bool {
        if #available(macOS 14.0, iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await withCheckedContinuation { cont in
                AVCaptureDevice.requestAccess(for: .audio) { ok in
                    cont.resume(returning: ok)
                }
            }
        }
    }
}

public struct VoiceRecordingBar: View {
    @ObservedObject public var recorder: VoiceMessageRecorder
    public let onCancel: () -> Void
    public let onSend: () -> Void

    public init(recorder: VoiceMessageRecorder, onCancel: @escaping () -> Void, onSend: @escaping () -> Void) {
        self.recorder = recorder
        self.onCancel = onCancel
        self.onSend = onSend
    }

    public var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color.red)
                .frame(width: 8, height: 8)

            Text(formatElapsed(recorder.elapsedSeconds))
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .frame(minWidth: 42, alignment: .leading)

            HStack(alignment: .center, spacing: 2.5) {
                ForEach(Array(recorder.levels.suffix(14).enumerated()), id: \.offset) { _, lv in
                    Capsule()
                        .fill(Color(red: 0.055, green: 0.647, blue: 0.914))
                        .frame(width: 3, height: max(4, lv * 20))
                }
            }
            .frame(height: 22)

            Spacer(minLength: 4)

            Button("取消", action: onCancel)
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)

            Button(action: onSend) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("发送")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(red: 0.055, green: 0.647, blue: 0.914), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(minHeight: 40)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color(red: 0.055, green: 0.647, blue: 0.914).opacity(0.35), lineWidth: 1)
        )
    }

    private func formatElapsed(_ sec: TimeInterval) -> String {
        let s = max(0, Int(sec.rounded(.down)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}

// MARK: - 2. Emoji / 贴纸目录与跨平台面板（iOS 底部抽屉 + macOS 桌面浮层）

private enum EmojiCatalog {
    struct Category: Identifiable {
        let id: Int
        let title: String
        let icon: String
        let items: [String]
        let isSticker: Bool
    }

    private static let recentKey = "meshdrop.emoji.recent"

    private static let defaultFrequent: [String] = [
        "👍", "👌", "🎉", "🔥", "✅", "❤️", "😂", "🙌",
        "🚀", "👀", "💯", "🤝", "👏", "🥳", "😎", "🤔",
        "🙏", "💡", "📎", "📦", "⚡", "🌟", "🫡", "🫶"
    ]

    static let smileys: [String] = [
        "😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂",
        "🙂", "🙃", "😉", "😊", "😇", "🥰", "😍", "🤩",
        "😘", "😗", "😋", "😛", "😜", "🤪", "😝", "🤑",
        "🤗", "🤭", "🤫", "🤔", "🫡", "🤐", "🤨", "😐",
        "😑", "😶", "🫠", "😏", "😒", "🙄", "😬", "😮‍💨",
        "😌", "😔", "😪", "🤤", "😴", "😷", "🤒", "🥵",
        "🥶", "🤯", "🤠", "🥳", "🥸", "😎", "🤓", "🧐",
        "😕", "😟", "🙁", "😮", "😲", "😳", "🥺", "🥹",
        "😢", "😭", "😤", "😠", "😡", "🤬", "😱", "😨"
    ]

    static let gestures: [String] = [
        "👋", "🤚", "🖐️", "✋", "🖖", "🫱", "🫲", "👌",
        "🤌", "🤏", "✌️", "🤞", "🫰", "🤟", "🤘", "🤙",
        "👈", "👉", "👆", "👇", "☝️", "👍", "👎", "✊",
        "👊", "🤛", "🤜", "👏", "🙌", "🫶", "👐", "🤲",
        "🤝", "🙏", "✍️", "💪", "🦾", "👀", "❤️", "🧡",
        "💛", "💚", "🩵", "💙", "💜", "🖤", "🤍", "💯"
    ]

    static let objects: [String] = [
        "📎", "📁", "📂", "📄", "📝", "📦", "🔗", "📌",
        "💻", "🖥️", "📱", "⌚", "🎧", "📷", "🎬", "🎵",
        "🚀", "⚡", "🔥", "✨", "🌟", "🌈", "☀️", "🌙",
        "💡", "🔑", "🔒", "🛡️", "✅", "❌", "⚠️", "❓",
        "🎉", "🎊", "🏆", "🎯", "☕", "🧋", "🍕", "🍰"
    ]

    static let stickers: [String] = [
        "🎉", "🚀", "🔥", "👍",
        "❤️", "😂", "🥳", "🙌",
        "😎", "🤔", "🙏", "💯",
        "✨", "🏆", "☕", "🐱",
        "🐶", "🐼", "🦄", "🌸"
    ]

    static func recentItems() -> [String] {
        let saved = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        var merged: [String] = []
        for e in saved + defaultFrequent where !merged.contains(e) {
            merged.append(e)
            if merged.count >= 24 { break }
        }
        return merged
    }

    static func recordRecent(_ emoji: String) {
        var list = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        list.removeAll { $0 == emoji }
        list.insert(emoji, at: 0)
        if list.count > 24 { list = Array(list.prefix(24)) }
        UserDefaults.standard.set(list, forKey: recentKey)
    }

    static func categories(recent: [String]) -> [Category] {
        [
            Category(id: 0, title: "常用", icon: "clock", items: recent, isSticker: false),
            Category(id: 1, title: "表情", icon: "face.smiling", items: smileys, isSticker: false),
            Category(id: 2, title: "手势", icon: "hand.wave", items: gestures, isSticker: false),
            Category(id: 3, title: "物品", icon: "sparkles", items: objects, isSticker: false),
            Category(id: 4, title: "大贴纸", icon: "star.square.on.square", items: stickers, isSticker: true),
        ]
    }
}

/// iOS 底部平推式表情抽屉面板（键盘高度，含底部分类栏与退格键，不弹全屏遮挡窗）。
public struct EmojiDrawerPanel: View {
    public var preferredHeight: CGFloat = 272
    public let onSelectEmoji: (String) -> Void
    public var onSendSticker: ((String) -> Void)? = nil
    public var onDeleteBackward: (() -> Void)? = nil

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSize
    #endif
    @State private var selectedTab = 0
    @State private var recent = EmojiCatalog.recentItems()

    private static let accent = Color(red: 0.055, green: 0.647, blue: 0.914)

    public init(
        preferredHeight: CGFloat = 272,
        onSelectEmoji: @escaping (String) -> Void,
        onSendSticker: ((String) -> Void)? = nil,
        onDeleteBackward: (() -> Void)? = nil
    ) {
        self.preferredHeight = preferredHeight
        self.onSelectEmoji = onSelectEmoji
        self.onSendSticker = onSendSticker
        self.onDeleteBackward = onDeleteBackward
    }

    private var stickerColumnCount: Int {
        #if os(iOS)
        return hSize == .regular ? 6 : 4
        #else
        return 4
        #endif
    }

    private var emojiColumnCount: Int {
        #if os(iOS)
        return hSize == .regular ? 10 : 7
        #else
        return 7
        #endif
    }

    public var body: some View {
        let cats = EmojiCatalog.categories(recent: recent)
        let current = cats[min(selectedTab, cats.count - 1)]

        VStack(spacing: 0) {
            Divider().opacity(0.45)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(current.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    if current.isSticker {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: stickerColumnCount), spacing: 10) {
                            ForEach(current.items, id: \.self) { sticker in
                                Button {
                                    EmojiCatalog.recordRecent(sticker)
                                    recent = EmojiCatalog.recentItems()
                                    if let onSendSticker {
                                        onSendSticker(sticker)
                                    } else {
                                        onSelectEmoji(sticker)
                                    }
                                } label: {
                                    Text(verbatim: sticker)
                                        .font(.system(size: 36))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 62)
                                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: emojiColumnCount), spacing: 6) {
                            ForEach(current.items, id: \.self) { emoji in
                                Button {
                                    EmojiCatalog.recordRecent(emoji)
                                    recent = EmojiCatalog.recentItems()
                                    onSelectEmoji(emoji)
                                } label: {
                                    Text(verbatim: emoji)
                                        .font(.system(size: 28))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 42)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.35)

            HStack(spacing: 6) {
                ForEach(cats) { cat in
                    let active = selectedTab == cat.id
                    Button {
                        selectedTab = cat.id
                    } label: {
                        Image(systemName: cat.icon)
                            .font(.system(size: 16, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? Self.accent : .secondary)
                            .frame(width: 40, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(active ? Self.accent.opacity(0.16) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                if let onDeleteBackward {
                    Button(action: onDeleteBackward) {
                        Image(systemName: "delete.left")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.75))
                            .frame(width: 44, height: 32)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.primary.opacity(0.07))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: preferredHeight)
        .background(.ultraThinMaterial)
    }
}

/// macOS 桌面端工具栏表情按钮与浮层面板。
public struct EmojiPickerButton: View {
    public var size: CGFloat = 28
    public var flatToolbarStyle: Bool = false
    public let onInsertEmoji: (String) -> Void
    public var onSendStickerEmoji: ((String) -> Void)? = nil

    @State private var isPresented = false
    @State private var isHovered = false

    public init(
        size: CGFloat = 28,
        flatToolbarStyle: Bool = false,
        onInsertEmoji: @escaping (String) -> Void,
        onSendStickerEmoji: ((String) -> Void)? = nil
    ) {
        self.size = size
        self.flatToolbarStyle = flatToolbarStyle
        self.onInsertEmoji = onInsertEmoji
        self.onSendStickerEmoji = onSendStickerEmoji
    }

    public var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            if flatToolbarStyle {
                Image(systemName: "face.smiling")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isPresented || isHovered ? Color(red: 0.055, green: 0.647, blue: 0.914) : .secondary)
                    .frame(width: size, height: size)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isPresented || isHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "face.smiling")
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8))
            }
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .onHover { isHovered = $0 }
        #endif
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            EmojiPickerPopover(
                onSelect: { emoji in
                    onInsertEmoji(emoji)
                },
                onSendSticker: { sticker in
                    onSendStickerEmoji?(sticker)
                    isPresented = false
                }
            )
            #if os(iOS)
            .presentationCompactAdaptation(.popover)
            #endif
        }
    }
}

public struct EmojiPickerPopover: View {
    public let onSelect: (String) -> Void
    public var onSendSticker: ((String) -> Void)? = nil

    @State private var selectedTab = 0
    @State private var recent = EmojiCatalog.recentItems()
    @State private var hoveredEmoji: String? = nil

    private static let accent = Color(red: 0.055, green: 0.647, blue: 0.914)

    public init(
        onSelect: @escaping (String) -> Void,
        onSendSticker: ((String) -> Void)? = nil
    ) {
        self.onSelect = onSelect
        self.onSendSticker = onSendSticker
    }

    public var body: some View {
        let cats = EmojiCatalog.categories(recent: recent)
        let current = cats[min(selectedTab, cats.count - 1)]

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text(current.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)

                    if current.isSticker {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach(current.items, id: \.self) { sticker in
                                Button {
                                    EmojiCatalog.recordRecent(sticker)
                                    recent = EmojiCatalog.recentItems()
                                    if let onSendSticker {
                                        onSendSticker(sticker)
                                    } else {
                                        onSelect(sticker)
                                    }
                                } label: {
                                    Text(verbatim: sticker)
                                        .font(.system(size: 30))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 52)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(hoveredEmoji == "s:\(sticker)" ? Self.accent.opacity(0.16) : Color.primary.opacity(0.05))
                                        )
                                }
                                .buttonStyle(.plain)
                                #if os(macOS)
                                .onHover { hoveredEmoji = $0 ? "s:\(sticker)" : nil }
                                #endif
                            }
                        }
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 4) {
                            ForEach(current.items, id: \.self) { emoji in
                                Button {
                                    EmojiCatalog.recordRecent(emoji)
                                    recent = EmojiCatalog.recentItems()
                                    onSelect(emoji)
                                } label: {
                                    Text(verbatim: emoji)
                                        .font(.system(size: 22))
                                        .frame(width: 36, height: 34)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(hoveredEmoji == emoji ? Color.primary.opacity(0.10) : Color.clear)
                                        )
                                }
                                .buttonStyle(.plain)
                                #if os(macOS)
                                .onHover { hoveredEmoji = $0 ? emoji : nil }
                                #endif
                            }
                        }
                    }
                }
                .padding(12)
            }
            .frame(height: 244)

            Divider().opacity(0.4)

            HStack(spacing: 4) {
                ForEach(cats) { cat in
                    let active = selectedTab == cat.id
                    Button {
                        selectedTab = cat.id
                    } label: {
                        Image(systemName: cat.icon)
                            .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? Self.accent : .secondary)
                            .frame(width: 34, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(active ? Self.accent.opacity(0.16) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    .help(cat.title)
                    #endif
                }

                Spacer()

                #if os(macOS)
                Button {
                    NSApp.orderFrontCharacterPalette(nil)
                } label: {
                    Text("系统表情")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Self.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Self.accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                #endif
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        #if os(macOS)
        .frame(width: 344)
        #else
        .frame(minWidth: 280, idealWidth: 332, maxWidth: 360)
        #endif
    }
}

// MARK: - 3. 跨网段 / IP 直连快捷面板（macOS / iOS 共用，自动遵循大陆区合规展示）

public struct VPNQuickConnectPopover: View {
    @ObservedObject public var engine: ShareEngine
    @State private var peerInput: String = ""

    public init(engine: ShareEngine) {
        self.engine = engine
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(Color(red: 0.055, green: 0.647, blue: 0.914))
                Text("跨网段 / IP 直连")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Button {
                    engine.probeVPNPeersNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .dropletCapsule()
                }
                .buttonStyle(.plain)
            }

            if !RegionCompliance.isMainlandChina, !engine.vpnAddresses.isEmpty {
                HStack(spacing: 6) {
                    Text("虚拟网卡")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    ForEach(engine.vpnAddresses, id: \.self) { ip in
                        Text(ip)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(red: 0.063, green: 0.725, blue: 0.506).opacity(0.15), in: Capsule())
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("IP、网段（如 192.168.50.0/24）或主机名", text: $peerInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .waterDroplet(cornerRadius: 10, elevated: false)
                    .onSubmit(submitPeer)

                Button(action: submitPeer) {
                    Text("连接")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 0.008, green: 0.518, blue: 0.780), Color(red: 0.055, green: 0.647, blue: 0.914)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(peerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(peerInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
            }

            if !engine.vpnPeers.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(engine.vpnPeers, id: \.self) { peer in
                        HStack {
                            Image(systemName: "network")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            Text(peer)
                                .font(.system(size: 11.5, design: .monospaced))
                            Spacer()
                            Button {
                                engine.removeVPNPeer(peer)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(14)
        #if os(macOS)
        .frame(width: 330)
        #else
        .frame(minWidth: 260, idealWidth: 312, maxWidth: 340)
        #endif
    }

    private func submitPeer() {
        let raw = peerInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if engine.addVPNPeer(raw) {
            peerInput = ""
        }
    }
}
#endif
