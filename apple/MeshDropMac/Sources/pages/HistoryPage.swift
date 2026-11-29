import SwiftUI
import MeshDropKit

/// HistoryPage：升级为多媒体内联预览网格（直接播放视频/音频、直渲 PDF 首页与 Markdown/代码、一键打开）。
struct HistoryPage: View {
    @EnvironmentObject var state: AppState
    @StateObject private var preview = ContentPreviewPresenter()
    @State private var confirmingClear = false

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 18) {
                if !state.engineHistoryItems.isEmpty {
                    HStack {
                        Spacer()
                        Button { confirmingClear = true } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("history.clear")
                                    .font(MeshDropFont.body(size: 12, weight: .semibold))
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .foregroundStyle(MeshDropColor.error)
                            .dropletCapsule(tint: MeshDropColor.error)
                        }
                        .buttonStyle(.plain)
                        .confirmationDialog(
                            "history.clear.confirm.title",
                            isPresented: $confirmingClear,
                            titleVisibility: .visible
                        ) {
                            Button("history.clear.confirm.button", role: .destructive) { state.clearHistory() }
                            Button("common.cancel", role: .cancel) {}
                        }
                    }
                }

                if state.engineHistoryItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tray")
                            .font(.system(size: 38, weight: .light))
                            .foregroundStyle(MeshDropColor.textMuted)
                        Text("history.empty.title")
                            .font(MeshDropFont.body(size: 14, weight: .semibold))
                            .foregroundStyle(MeshDropColor.textPrimary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 64)
                    .waterDroplet(cornerRadius: 22, elevated: false)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                        ForEach(state.engineHistoryItems) { item in
                            historyCard(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 6)
            .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentPreviewHost(preview)
    }

    @ViewBuilder
    private func historyCard(_ item: HistoryItem) -> some View {
        let outgoing = item.direction == .outgoing
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: outgoing ? "arrow.up.right.circle.fill" : "arrow.down.left.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(outgoing ? MeshDropColor.limeDeep : MeshDropColor.sky)
                Text(item.peer.name)
                    .font(MeshDropFont.body(size: 12.5, weight: .semibold))
                    .foregroundStyle(MeshDropColor.textPrimary)
                Spacer()
                Text(Self.timeFormatter.string(from: item.createdAt))
                    .font(MeshDropFont.mono(size: 10.5))
                    .foregroundStyle(MeshDropColor.textMuted)
                HistoryDeleteButton(id: item.id).labelStyle(.iconOnly)
            }

            switch item.kind {
            case .text(let content):
                CollapsibleRichMessageView(content, isOutgoing: false)
                    .font(MeshDropFont.body(size: 13))
                TextContentActions(content)
                    .font(MeshDropFont.body(size: 11.5))
            case .file(let name, let size, let url):
                RichFileBubbleView(
                    fileName: name,
                    sizeLabel: Self.byteFormatter.string(fromByteCount: Int64(size)),
                    url: url,
                    completed: item.status == .completed,
                    progress: {
                        if case let .transferring(d, t) = item.status, t > 0 { return Double(d) / Double(t) }
                        return nil
                    }(),
                    isOutgoing: false,
                    onCancel: { state.cancelTransfer(item.id) },
                    onRetry: outgoing ? { state.retryTransfer(item.id) } : nil
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .waterDroplet(cornerRadius: 20, elevated: false)
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()
}
