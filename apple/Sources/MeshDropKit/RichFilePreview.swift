#if os(macOS) || os(iOS)
import SwiftUI
import AVKit
import AVFoundation
import PDFKit
import QuickLook
import QuickLookThumbnailing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// 跨 macOS / iOS 共享的多媒体与文档内联直渲卡片。
/// 支持：视频内联播放（AVPlayer）、音频水滴播放条、PDF 首页缩略图 + 应用内多页阅读器、
/// Markdown / 代码 / 文本直接内联预览、图片高清缩略图、系统文件缩略图，以及一键快捷操作与拖出（onDrag）。
public struct RichFileBubbleView: View {
    public let fileName: String
    public let sizeLabel: String
    public let url: URL?
    public let previewBase64: String?
    public let completed: Bool
    public let progress: Double?
    public let isOutgoing: Bool
    public var onCancel: (() -> Void)? = nil
    public var onRetry: (() -> Void)? = nil

    @Environment(\.colorScheme) private var scheme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSize
    #endif
    @State private var quickLookURL: URL?
    @State private var showPDFReader = false
    @State private var textReaderContent: String?
    @State private var copied = false

    public init(
        fileName: String,
        sizeLabel: String,
        url: URL?,
        previewBase64: String? = nil,
        completed: Bool,
        progress: Double? = nil,
        isOutgoing: Bool = false,
        onCancel: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.fileName = fileName
        self.sizeLabel = sizeLabel
        self.url = url
        self.previewBase64 = previewBase64
        self.completed = completed
        self.progress = progress
        self.isOutgoing = isOutgoing
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    private var readableURL: URL? { completed ? LocalFileContent.readableURL(url) : nil }
    private var category: FileRenderCategory { LocalFileContent.category(name: fileName, url: url) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            previewBody
            if let progress, !completed {
                dropletProgressBar(progress)
            }
            footerBar
        }
        .frame(width: cardWidth)
        .quickLookPreview($quickLookURL)
        .sheet(isPresented: $showPDFReader) {
            if let file = readableURL {
                PDFReaderSheet(url: file, title: fileName)
            }
        }
        .sheet(isPresented: Binding(
            get: { textReaderContent != nil },
            set: { if !$0 { textReaderContent = nil } }
        )) {
            if let content = textReaderContent {
                TextContentDetail(content)
            }
        }
        .modifier(DraggableFileModifier(url: readableURL))
    }

    private var cardWidth: CGFloat {
        #if os(macOS)
        switch category {
        case .video, .pdf, .markdown, .codeOrText, .image: return 320
        case .audio, .other: return 296
        }
        #else
        let isCompactCard = (category == .audio || category == .other)
        return DuoLayoutPolicy.richFileBubbleWidth(
            isRegularWidth: hSize == .regular,
            isCompactCard: isCompactCard
        )
        #endif
    }

    @ViewBuilder
    private var previewBody: some View {
        switch category {
        case .image:
            InlineImagePreviewCard(url: readableURL ?? url, base64: previewBase64) {
                if let file = readableURL { quickLookURL = file }
            }
        case .video:
            InlineVideoPlayerCard(url: readableURL, base64: previewBase64) {
                if let file = readableURL { quickLookURL = file }
            }
        case .audio:
            InlineAudioPlayerCard(url: readableURL, fileName: fileName, isOutgoing: isOutgoing)
        case .pdf:
            InlinePDFPreviewCard(url: readableURL, fileName: fileName, isOutgoing: isOutgoing) {
                if readableURL != nil { showPDFReader = true }
            }
        case .markdown:
            InlineTextDocumentCard(url: readableURL, fileName: fileName, isMarkdown: true, isOutgoing: isOutgoing) { fullText in
                textReaderContent = fullText
            }
        case .codeOrText:
            InlineTextDocumentCard(url: readableURL, fileName: fileName, isMarkdown: false, isOutgoing: isOutgoing) { fullText in
                textReaderContent = fullText
            }
        case .other:
            InlineGenericDocumentCard(url: readableURL, fileName: fileName, isOutgoing: isOutgoing) {
                if let file = readableURL { quickLookURL = file }
            }
        }
    }

    private func dropletProgressBar(_ value: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isOutgoing ? Color.white.opacity(0.24) : Color.primary.opacity(0.10))
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: isOutgoing
                                ? [Color.white, Color.white.opacity(0.82)]
                                : [Color(red: 0.055, green: 0.647, blue: 0.914), Color(red: 0.220, green: 0.741, blue: 0.973)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, geo.size.width * CGFloat(min(1, max(0, value)))))
            }
        }
        .frame(height: 5)
    }

    private var footerBar: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                if category == .image || category == .video {
                    Text(fileName)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text(sizeLabel)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .opacity(0.76)
            }
            Spacer(minLength: 4)

            if let onCancel, progress != nil && !completed {
                actionPill(icon: "xmark", helpText: String(localized: "common.cancel", defaultValue: "取消")) {
                    onCancel()
                }
            }
            if let onRetry, !completed && progress == nil {
                actionPill(icon: "arrow.clockwise", helpText: String(localized: "content.retry", bundle: .module)) {
                    onRetry()
                }
            }
            if let file = readableURL {
                actionPill(icon: "eye", helpText: String(localized: "content.preview", bundle: .module)) {
                    openPrimaryPreview(file)
                }
                #if os(macOS)
                actionPill(icon: "arrow.up.forward.app", helpText: String(localized: "content.open", defaultValue: "打开")) {
                    NSWorkspace.shared.open(file)
                }
                actionPill(icon: "folder", helpText: String(localized: "content.reveal", bundle: .module)) {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
                #endif
                actionPill(icon: copied ? "checkmark" : "doc.on.doc", helpText: String(localized: "content.copy", bundle: .module)) {
                    copyFileOrText(file)
                }
                ShareLink(item: file) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(pillBackground, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private var pillBackground: Color {
        isOutgoing ? Color.white.opacity(0.20) : Color.primary.opacity(0.08)
    }

    private func actionPill(icon: String, helpText: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(pillBackground, in: Circle())
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .help(helpText)
        #endif
    }

    private func openPrimaryPreview(_ file: URL) {
        switch category {
        case .pdf:
            showPDFReader = true
        case .markdown, .codeOrText:
            if let text = LocalFileContent.textSnippet(file, maxBytes: 512_000) {
                textReaderContent = text
            } else {
                quickLookURL = file
            }
        default:
            quickLookURL = file
        }
    }

    private func copyFileOrText(_ file: URL) {
        if (category == .markdown || category == .codeOrText),
           let text = LocalFileContent.textSnippet(file, maxBytes: 512_000) {
            SystemClipboard.copy(text)
        } else {
            #if os(macOS)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([file as NSURL])
            #else
            UIPasteboard.general.url = file
            #endif
        }
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            copied = false
        }
    }
}

private struct DraggableFileModifier: ViewModifier {
    let url: URL?
    func body(content: Content) -> some View {
        if let url {
            content.onDrag {
                NSItemProvider(contentsOf: url) ?? NSItemProvider()
            }
        } else {
            content
        }
    }
}

// MARK: - 1. 图片内联卡片

private struct InlineImagePreviewCard: View {
    let url: URL?
    let base64: String?
    let onTap: () -> Void
    @State private var cgImage: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.06))
            if let cgImage {
                Image(decorative: cgImage, scale: 1.0)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 186)
                    .clipped()
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 26, weight: .light))
                    .opacity(0.5)
            }
        }
        .frame(height: 186)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .task(id: "\(url?.path ?? "")|\(base64?.prefix(24) ?? "")") {
            cgImage = await MediaThumbnail.image(url: url, base64: base64, isVideo: false)
        }
    }
}

// MARK: - 2. 视频内联播放器卡片（点击即在气泡内直接播放）

private struct InlineVideoPlayerCard: View {
    let url: URL?
    let base64: String?
    let onExpand: () -> Void

    @State private var poster: CGImage?
    @State private var durationText: String?
    @State private var isPlayingInline = false
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if isPlayingInline, let player {
                VideoPlayer(player: player)
                    .frame(height: 192)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onDisappear { player.pause() }
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.black.opacity(0.28))
                    if let poster {
                        Image(decorative: poster, scale: 1.0)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 192)
                            .clipped()
                    }
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.42)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    Button {
                        guard let url else { return }
                        let p = AVPlayer(url: url)
                        player = p
                        isPlayingInline = true
                        p.play()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .frame(width: 50, height: 50)
                                .overlay(
                                    Circle().strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.28), radius: 10, x: 0, y: 4)
                            Image(systemName: "play.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(url == nil)
                }
                .frame(height: 192)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !isPlayingInline, let durationText {
                Text(durationText)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(8)
            }
        }
        .task(id: url?.path) {
            poster = await MediaThumbnail.image(url: url, base64: base64, isVideo: true)
            if let url {
                let asset = AVURLAsset(url: url)
                if let dur = try? await asset.load(.duration), dur.seconds.isFinite, dur.seconds > 0 {
                    durationText = formatMediaSeconds(dur.seconds)
                }
            }
        }
    }
}

// MARK: - 3. 音频内联水滴播放条

private struct InlineAudioPlayerCard: View {
    let url: URL?
    let fileName: String
    let isOutgoing: Bool

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var currentSec: Double = 0
    @State private var totalSec: Double = 0
    @State private var timerTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(action: togglePlay) {
                    ZStack {
                        Circle()
                            .fill(isOutgoing ? Color.white.opacity(0.24) : Color(red: 0.055, green: 0.647, blue: 0.914))
                            .frame(width: 36, height: 36)
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: isPlaying ? 0 : 1)
                    }
                }
                .buttonStyle(.plain)
                .disabled(url == nil)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        if fileName.lowercased().hasPrefix("voice-") {
                            Image(systemName: "waveform")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(fileName.lowercased().hasPrefix("voice-") ? "语音消息" : fileName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    WaveformProgressStrip(
                        seed: fileName,
                        progress: totalSec > 0 ? min(1, max(0, currentSec / totalSec)) : 0,
                        isOutgoing: isOutgoing
                    ) { ratio in
                        guard totalSec > 0 else { return }
                        let target = totalSec * ratio
                        currentSec = target
                        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                    }
                    HStack {
                        Text(formatMediaSeconds(isPlaying || currentSec > 0 ? currentSec : totalSec))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .opacity(0.78)
                        Spacer()
                        Text((fileName as NSString).pathExtension.uppercased())
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .opacity(0.6)
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isOutgoing ? Color.white.opacity(0.14) : Color.primary.opacity(0.05))
        )
        .task(id: url?.path) {
            guard let url else { return }
            let asset = AVURLAsset(url: url)
            if let dur = try? await asset.load(.duration), dur.seconds.isFinite, dur.seconds > 0 {
                totalSec = dur.seconds
            }
        }
        .onDisappear {
            player?.pause()
            isPlaying = false
            timerTask?.cancel()
        }
    }

    private func togglePlay() {
        guard let url else { return }
        if player == nil {
            player = AVPlayer(url: url)
        }
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            timerTask?.cancel()
        } else {
            if totalSec > 0 && currentSec >= totalSec - 0.2 {
                player.seek(to: .zero)
                currentSec = 0
            }
            player.play()
            isPlaying = true
            timerTask?.cancel()
            timerTask = Task { @MainActor in
                while !Task.isCancelled && isPlaying {
                    let sec = player.currentTime().seconds
                    if sec.isFinite { currentSec = sec }
                    if totalSec > 0 && currentSec >= totalSec - 0.15 {
                        isPlaying = false
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
    }
}

// MARK: - 4. PDF 首页直渲卡片 + 应用内多页阅读器

private struct InlinePDFPreviewCard: View {
    let url: URL?
    let fileName: String
    let isOutgoing: Bool
    let onOpenReader: () -> Void

    @State private var pageImage: CGImage?
    @State private var pageCount: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isOutgoing ? 0.92 : 0.96))
                if let pageImage {
                    Image(decorative: pageImage, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(height: 168)
                        .padding(6)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.richtext")
                            .font(.system(size: 30, weight: .light))
                            .foregroundStyle(Color(red: 0.02, green: 0.52, blue: 0.78))
                        Text("PDF")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(red: 0.02, green: 0.52, blue: 0.78))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 148)
                }

                if pageCount > 0 {
                    Text("\(pageCount) P")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpenReader)

            Text(fileName)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
        }
        .task(id: url?.path) {
            guard let url else { return }
            let rendered: (CGImage?, Int) = await Task.detached(priority: .userInitiated) {
                guard let doc = PDFDocument(url: url) else { return (nil, 0) }
                let count = doc.pageCount
                guard let page = doc.page(at: 0) else { return (nil, count) }
                let img = page.thumbnail(of: CGSize(width: 560, height: 420), for: .cropBox)
                #if os(macOS)
                var rect = CGRect(origin: .zero, size: img.size)
                return (img.cgImage(forProposedRect: &rect, context: nil, hints: nil), count)
                #else
                return (img.cgImage, count)
                #endif
            }.value
            pageImage = rendered.0
            pageCount = rendered.1
        }
    }
}

struct PDFReaderSheet: View {
    let url: URL
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            GlacierBackdrop()

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "doc.richtext")
                        .foregroundStyle(Color(red: 0.055, green: 0.647, blue: 0.914))
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .dropletCapsule()
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .dropletCapsule()
                    }
                    .buttonStyle(.plain)
                    #endif
                    Button {
                        dismiss()
                    } label: {
                        Text(String(localized: "content.close", bundle: .module))
                            .font(.system(size: 12.5, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .dropletCapsule()
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }

                PDFKitRepresentedView(url: url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .waterDroplet(cornerRadius: 16, elevated: false)
            }
            .padding(16)
        }
        #if os(macOS)
        .frame(minWidth: 680, idealWidth: 860, minHeight: 520, idealHeight: 700)
        #endif
    }
}

#if os(macOS)
private struct PDFKitRepresentedView: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(url: url)
        return view
    }
    func updateNSView(_ nsView: PDFView, context: Context) {
        if nsView.document?.documentURL != url {
            nsView.document = PDFDocument(url: url)
        }
    }
}
#else
private struct PDFKitRepresentedView: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.document = PDFDocument(url: url)
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            uiView.document = PDFDocument(url: url)
        }
    }
}
#endif

// MARK: - 5. Markdown / 代码 / 文本内联直渲卡片

private struct InlineTextDocumentCard: View {
    let url: URL?
    let fileName: String
    let isMarkdown: Bool
    let isOutgoing: Bool
    let onExpand: (String) -> Void

    @State private var snippet: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isMarkdown ? "doc.text" : "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.8)
                Text(fileName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text((fileName as NSString).pathExtension.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isOutgoing ? Color.white.opacity(0.20) : Color.primary.opacity(0.08))
                    )
            }

            if let snippet, !snippet.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    if isMarkdown {
                        MarkdownContentView(String(snippet.prefix(1200)))
                            .font(.system(size: 12))
                            .frame(maxHeight: 148, alignment: .topLeading)
                            .clipped()
                    } else {
                        Text(verbatim: previewLines(snippet, maxLines: 8))
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isOutgoing ? Color.black.opacity(0.18) : Color.primary.opacity(0.05))
                )
                .contentShape(Rectangle())
                .onTapGesture { onExpand(snippet) }
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .task(id: url?.path) {
            guard let url else { return }
            snippet = await Task.detached(priority: .userInitiated) {
                LocalFileContent.textSnippet(url, maxBytes: 256_000)
            }.value
        }
    }

    private func previewLines(_ raw: String, maxLines: Int) -> String {
        let lines = raw.split(separator: "\n", omittingEmptySubsequences: false).prefix(maxLines)
        return lines.joined(separator: "\n")
    }
}

// MARK: - 6. 通用文档卡片（QuickLookThumbnailing 真实缩略图）

private struct InlineGenericDocumentCard: View {
    let url: URL?
    let fileName: String
    let isOutgoing: Bool
    let onTap: () -> Void

    @State private var thumb: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOutgoing ? Color.white.opacity(0.20) : Color.primary.opacity(0.07))
                    .frame(width: 44, height: 48)
                if let thumb {
                    Image(decorative: thumb, scale: 1.0)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 38, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                } else {
                    VStack(spacing: 2) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 18))
                        Text(extLabel)
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    }
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(fileName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isOutgoing ? Color.white.opacity(0.12) : Color.primary.opacity(0.04))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .task(id: url?.path) {
            guard let url else { return }
            let req = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: 96, height: 96),
                scale: 2.0,
                representationTypes: .all
            )
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                thumb = rep.cgImage
            }
        }
    }

    private var extLabel: String {
        let ext = (fileName as NSString).pathExtension.uppercased()
        return ext.isEmpty ? "FILE" : String(ext.prefix(5))
    }
}

private struct WaveformProgressStrip: View {
    let seed: String
    let progress: Double
    let isOutgoing: Bool
    let onSeek: (Double) -> Void

    private var bars: [CGFloat] {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return (0..<26).map { idx in
            let v = (h >> UInt64((idx * 3) % 48)) & 0xFF
            return 0.25 + CGFloat(v % 75) / 100.0
        }
    }

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 2.5) {
                let list = bars
                ForEach(list.indices, id: \.self) { idx in
                    let filled = Double(idx) / Double(max(list.count - 1, 1)) <= progress
                    Capsule()
                        .fill(filled
                            ? (isOutgoing ? Color.white : Color(red: 0.055, green: 0.647, blue: 0.914))
                            : (isOutgoing ? Color.white.opacity(0.32) : Color.primary.opacity(0.18)))
                        .frame(width: 3, height: max(4, list[idx] * 20))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onEnded { value in
                        guard geo.size.width > 0 else { return }
                        onSeek(min(1, max(0, value.location.x / geo.size.width)))
                    }
            )
        }
        .frame(height: 22)
    }
}

private func formatMediaSeconds(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds > 0 else { return "00:00" }
    let total = Int(seconds.rounded())
    return String(format: "%02d:%02d", total / 60, total % 60)
}
#endif
