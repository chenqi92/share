#if os(macOS) || os(iOS)
import SwiftUI
import QuickLook
#if os(macOS)
import AppKit
#endif

public struct CopyTextButton: View {
    private let text: String
    @State private var copied = false

    public init(_ text: String) { self.text = text }

    public var body: some View {
        Button {
            SystemClipboard.copy(text)
            copied = true
        } label: {
            Label(String(localized: copied ? "content.copied" : "content.copy", bundle: .module),
                  systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.plain)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

public struct TextContentActions: View {
    private let text: String
    @State private var showingDetail = false

    public init(_ text: String) { self.text = text }

    public var body: some View {
        HStack(spacing: 12) {
            CopyTextButton(text)
            Button {
                showingDetail = true
            } label: {
                Label(String(localized: "content.viewText", bundle: .module), systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showingDetail) { TextContentDetail(text) }
    }
}

struct TextContentDetail: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @State private var showSource = false

    private static let accent = Color(red: 0.055, green: 0.647, blue: 0.914)

    init(_ text: String) { self.text = text }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        modeButton(title: String(localized: "content.preview", bundle: .module), active: !showSource) {
                            showSource = false
                        }
                        modeButton(title: String(localized: "content.source", bundle: .module), active: showSource) {
                            showSource = true
                        }
                    }
                    .padding(3)
                    .dropletCapsule()

                    Spacer(minLength: 8)

                    CopyTextButton(text)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Self.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .dropletCapsule()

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

                ScrollView {
                    Group {
                        if showSource {
                            Text(verbatim: text)
                                .font(.system(size: 13, design: .monospaced))
                                .textSelection(.enabled)
                        } else {
                            MarkdownContentView(text)
                                .font(.system(size: 14))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(18)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .waterDroplet(cornerRadius: 18, elevated: false)
            }
            .padding(18)
        }
        #if os(macOS)
        .frame(minWidth: 580, idealWidth: 740, minHeight: 430, idealHeight: 600)
        #endif
    }

    private func modeButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? .white : .primary.opacity(0.75))
                .padding(.horizontal, 14)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(active ? Self.accent : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }
}

public struct FileContentActions: View {
    private let url: URL?
    private let completed: Bool
    @State private var previewURL: URL?
    @State private var unavailable = false
    @State private var markdownFile: MarkdownFile?

    private struct MarkdownFile: Identifiable {
        let id: URL
        let text: String
    }

    public init(url: URL?, completed: Bool) {
        self.url = url
        self.completed = completed
    }

    public var body: some View {
        HStack(spacing: 12) {
            if completed {
                Button {
                    if let file = readableURL {
                        if let text = LocalFileContent.markdownText(file) {
                            markdownFile = MarkdownFile(id: file, text: text)
                        } else {
                            previewURL = file
                        }
                    } else {
                        unavailable = true
                    }
                } label: {
                    Label(String(localized: "content.preview", bundle: .module), systemImage: "eye")
                }
                .buttonStyle(.plain)
                if let file = readableURL {
                    ShareLink(item: file) {
                        Label(String(localized: "content.share", bundle: .module), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    #if os(macOS)
                    Menu {
                        Button(String(localized: "content.copyFile", bundle: .module), systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.writeObjects([file as NSURL])
                        }
                        Button(String(localized: "content.reveal", bundle: .module), systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([file])
                        }
                    } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    #endif
                }
            }
        }
        .quickLookPreview($previewURL)
        .sheet(item: $markdownFile) { TextContentDetail($0.text) }
        .alert(String(localized: "content.fileUnavailable", bundle: .module), isPresented: $unavailable) {
            Button(String(localized: "content.close", bundle: .module), role: .cancel) {}
        }
    }

    private var readableURL: URL? { LocalFileContent.readableURL(url) }
}
#endif
