import SwiftUI
import MeshDropKit

struct TransfersPage: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let allTransfers = engineTransfers
        let filteredTransfers = allTransfers.filter { item in
            guard let filter = state.transferFilter else { return true }
            if filter == .sending {
                return item.state == .sending || item.state == .receiving
            }
            return item.state == filter
        }

        PageScroll {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    filterChip(text: String(localized: "transfers.filter.all"), count: allTransfers.count, active: state.transferFilter == nil) { state.transferFilter = nil }
                    filterChip(text: String(localized: "transfers.filter.active"), count: allTransfers.filter { $0.state == .sending || $0.state == .receiving }.count, active: state.transferFilter == .sending) { state.transferFilter = .sending }
                    filterChip(text: String(localized: "transfers.filter.done"), count: allTransfers.filter { $0.state == .done }.count, active: state.transferFilter == .done) { state.transferFilter = .done }
                    filterChip(text: String(localized: "transfers.filter.failed"), count: allTransfers.filter { $0.state == .failed }.count, active: state.transferFilter == .failed) { state.transferFilter = .failed }
                    Spacer()
                }

                HStack(alignment: .top, spacing: 14) {
                    SpeedChart(
                        bars: displayBars(state.uploadBars, mock: { MockSpeed.uploadBars }),
                        color: MeshDropColor.accent,
                        title: String(localized: "transfers.chart.up"),
                        subtitle: Self.formatSpeed(state.currentUploadBps),
                        arrow: "↑"
                    )
                    .frame(maxWidth: .infinity)

                    SpeedChart(
                        bars: displayBars(state.downloadBars, mock: { MockSpeed.downloadBars }),
                        color: MeshDropColor.online,
                        title: String(localized: "transfers.chart.down"),
                        subtitle: Self.formatSpeed(state.currentDownloadBps),
                        arrow: "↓"
                    )
                    .frame(maxWidth: .infinity)

                    sessionTotal
                        .frame(width: 220)
                }

                if filteredTransfers.isEmpty {
                    emptyView
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredTransfers) { item in
                            TransferRow(
                                item: item,
                                onCancel: { state.cancelTransfer(item.id) },
                                onRetry: item.from == String(localized: "common.me") ? { state.retryTransfer(item.id) } : nil,
                                savedURL: savedURL(for: item)
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func displayBars(_ live: [Int], mock: () -> [Int]) -> [Int] {
        if !live.isEmpty { return live }
        #if DEBUG
        return mock()
        #else
        return []
        #endif
    }

    private var engineTransfers: [MockTransfer] {
        state.engineHistory.compactMap { h in
            guard h.kind == .file, let name = h.name, let size = h.size else { return nil }
            let me = String(localized: "common.me")
            let fromTo: (from: String, to: String) = h.dir == .outgoing ? (me, h.peer) : (h.peer, me)
            let prog = h.progress ?? 0
            let st: TransferState
            switch h.status {
            case .done: st = .done
            case .transferring: st = h.dir == .outgoing ? .sending : .receiving
            case .queued: st = .queued
            case .failed: st = .failed
            }
            let metrics = UUID(uuidString: h.id).flatMap { state.transferMetrics[$0] }
            let speed: String? = {
                guard st == .sending || st == .receiving, let m = metrics, m.bytesPerSec > 1 else { return nil }
                return "\(Self.byteFormatter.string(fromByteCount: Int64(m.bytesPerSec)))/s"
            }()
            let eta: String? = {
                guard st == .sending || st == .receiving, let secs = metrics?.etaSeconds else { return nil }
                return Self.formatEta(secs)
            }()
            let failReason: String? = {
                guard st == .failed,
                      let uuid = UUID(uuidString: h.id),
                      let item = state.engineHistoryItems.first(where: { $0.id == uuid }) else { return nil }
                if case .failed(let reason) = item.status { return reason }
                if case .canceled = item.status { return String(localized: "common.canceled") }
                return nil
            }()
            return MockTransfer(
                id: UUID(uuidString: h.id) ?? UUID(),
                name: name,
                size: size,
                ext: h.ext ?? "bin",
                from: fromTo.from,
                to: fromTo.to,
                progress: prog,
                state: st,
                speed: speed,
                eta: eta,
                failReason: failReason
            )
        }
    }

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useKB, .useMB, .useGB]
        f.countStyle = .file
        return f
    }()

    private static func formatEta(_ secs: Double) -> String {
        if !secs.isFinite || secs < 0 { return "—" }
        if secs < 1 { return "<1s" }
        if secs >= 3600 { return ">1h" }
        let s = Int(secs.rounded())
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private static func formatSpeed(_ bps: Double) -> String {
        guard bps > 1 else { return "—" }
        return "\(byteFormatter.string(fromByteCount: Int64(bps)))/s"
    }

    private func savedURL(for transfer: MockTransfer) -> URL? {
        guard transfer.state == .done else { return nil }
        guard let item = state.engineHistoryItems.first(where: { $0.id == transfer.id }),
              case .file(_, _, let url) = item.kind else { return nil }
        return url
    }

    private static func formatTotal(_ bytes: UInt64) -> (String, String) {
        if bytes == 0 { return ("0", "B") }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return (String(format: "%.1f", kb), "KB") }
        let mb = kb / 1024
        if mb < 1024 { return (String(format: "%.1f", mb), "MB") }
        let gb = mb / 1024
        return (String(format: "%.2f", gb), "GB")
    }

    private var emptyView: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(MeshDropColor.textMuted)
            Text("transfers.empty.title")
                .font(MeshDropFont.body(size: 14, weight: .semibold))
                .foregroundStyle(MeshDropColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .waterDroplet(cornerRadius: 20)
    }

    @ViewBuilder
    private func header(transfers: [MockTransfer]) -> some View {
        HStack(spacing: 8) {
            Text("transfers.title")
                .font(MeshDropFont.display(size: 26, weight: .bold))
                .foregroundStyle(MeshDropColor.textPrimary)
            Spacer()
            filterChip(text: String(localized: "transfers.filter.all"), count: transfers.count, active: state.transferFilter == nil) { state.transferFilter = nil }
            filterChip(text: String(localized: "transfers.filter.active"), count: transfers.filter { $0.state == .sending || $0.state == .receiving }.count, active: state.transferFilter == .sending) { state.transferFilter = .sending }
            filterChip(text: String(localized: "transfers.filter.done"), count: transfers.filter { $0.state == .done }.count, active: state.transferFilter == .done) { state.transferFilter = .done }
            filterChip(text: String(localized: "transfers.filter.failed"), count: transfers.filter { $0.state == .failed }.count, active: state.transferFilter == .failed) { state.transferFilter = .failed }
        }
    }

    @ViewBuilder
    private func filterChip(text: String, count: Int, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text == String(localized: "transfers.filter.all") ? text : "\(text) · \(count)")
                .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(active ? .white : MeshDropColor.textSecondary)
                .background {
                    if active {
                        Capsule(style: .continuous).fill(MeshDropColor.accent)
                    } else {
                        Capsule(style: .continuous).fill(.ultraThinMaterial)
                    }
                }
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(active ? Color.white.opacity(0.35) : MeshDropColor.divider, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var sessionTotal: some View {
        let total = state.sessionUploadBytes + state.sessionDownloadBytes
        let (num, unit) = Self.formatTotal(total)
        return VStack(alignment: .leading, spacing: 8) {
            Text("transfers.sessionTotal")
                .font(MeshDropFont.mono(size: 10.5, weight: .semibold))
                .foregroundStyle(MeshDropColor.textMuted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(num)
                    .font(MeshDropFont.display(size: 34, weight: .bold))
                    .foregroundStyle(MeshDropColor.accent)
                Text(unit)
                    .font(MeshDropFont.mono(size: 13, weight: .semibold))
                    .foregroundStyle(MeshDropColor.textMuted)
            }
            GeometryReader { geo in
                let bars = displayBars(state.sessionBars, mock: { MockSpeed.sessionBars })
                let maxV = max(CGFloat(bars.max() ?? 1), 1)
                let barW = max(2, (geo.size.width - CGFloat(max(bars.count - 1, 0)) * 2) / CGFloat(max(bars.count, 1)))
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, v in
                        Capsule()
                            .fill(MeshDropColor.accent.opacity(0.75))
                            .frame(width: barW, height: max(2, geo.size.height * CGFloat(v) / maxV))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .bottomLeading)
            }
            .frame(height: 56)
        }
        .padding(16)
        .waterDroplet(cornerRadius: 20)
    }
}
