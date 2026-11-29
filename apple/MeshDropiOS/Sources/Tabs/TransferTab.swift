import SwiftUI
import MeshDropKit
import QuickLook

struct TransferTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var previewURL: URL?

    private var transfers: [MockTransfer] {
        engine.history.compactMap { h in
            h.displayTransfer(metrics: engine.transferMetrics[h.id])
        }
    }

    private var active: [MockTransfer]   { transfers.filter { $0.state == .transferring } }
    private var queued: [MockTransfer]   { transfers.filter { $0.state == .queued } }
    private var done: [MockTransfer]     { transfers.filter { $0.state == .done } }
    private var failed: [MockTransfer]   { transfers.filter { $0.state == .failed } }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(MD("transfer.title"))
                        .font(MeshDropFont.display(28, weight: .bold))

                    if transfers.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 26, weight: .light))
                                .foregroundStyle(MeshDropColor.lime)
                            Text(MD("transfer.empty.title"))
                                .font(MeshDropFont.body(14, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 140)
                        .liquidGlass(.rect(20))
                    } else {
                        if !active.isEmpty {
                            AsciiDivider(MD("transfer.section.active", active.count))
                            ForEach(active) { item in
                                TransferRow(item, onCancel: { cancel(item) })
                            }
                        }
                        if !queued.isEmpty {
                            AsciiDivider(MD("transfer.section.queued", queued.count))
                            ForEach(queued) { TransferRow($0) }
                        }
                        if !done.isEmpty {
                            AsciiDivider(MD("transfer.section.completed", done.count))
                            ForEach(done) { item in
                                TransferRow(item, onOpen: openClosure(for: item))
                            }
                        }
                        if !failed.isEmpty {
                            AsciiDivider(MD("transfer.section.failed", failed.count))
                            ForEach(failed) { item in
                                TransferRow(item, onRetry: retryClosure(for: item))
                            }
                        }
                    }
                    Spacer(minLength: 60)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .mdReadableColumn(maxWidth: 740)
            }
            .mdVerticalBarTitleEdge()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if hSize != .regular {
                ToolbarItem(placement: .principal) { MeshDropLockup(size: 17) }
                    .mdHorizontalOnlyAxis()
            }
        }
        .quickLookPreview($previewURL)
    }

    private func cancel(_ item: MockTransfer) {
        guard let id = UUID(uuidString: item.id) else { return }
        engine.cancelTransfer(id)
    }

    private func retryClosure(for item: MockTransfer) -> (() -> Void)? {
        guard item.direction == .outgoing,
              let id = UUID(uuidString: item.id) else { return nil }
        return { [engine] in engine.retryTransfer(id) }
    }

    private func openClosure(for item: MockTransfer) -> (() -> Void)? {
        guard let id = UUID(uuidString: item.id),
              let entry = engine.history.first(where: { $0.id == id }),
              case .file(_, _, let url) = entry.kind,
              let fileURL = LocalFileContent.readableURL(url) else { return nil }
        return { previewURL = fileURL }
    }
}
