import SwiftUI
import MeshDropKit

struct DiscoveryPage: View {
    @EnvironmentObject var state: AppState
    @ObservedObject private var engine = ShareEngine.shared
    @StateObject private var preview = ContentPreviewPresenter()
    private var screenshotTime: Double? {
        ProcessInfo.processInfo.environment["MESHDROP_SCREENSHOT"] == "1" ? 1.4 : nil
    }

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 18) {
                if (!RegionCompliance.isMainlandChina && !engine.vpnAddresses.isEmpty) || !engine.vpnPeers.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "point.3.connected.trianglepath.dotted")
                            .foregroundStyle(MeshDropColor.accent)
                        if !RegionCompliance.isMainlandChina, let vpnIP = engine.vpnAddresses.first {
                            Text("虚拟网段 \(vpnIP)")
                                .font(MeshDropFont.mono(size: 11.5, weight: .semibold))
                        }
                        if !engine.vpnPeers.isEmpty {
                            Text("已配置 \(engine.vpnPeers.count) 个跨网段直连节点")
                                .font(MeshDropFont.body(size: 12))
                                .foregroundStyle(MeshDropColor.textSecondary)
                        }
                        Spacer()
                        Button {
                            engine.probeVPNPeersNow()
                        } label: {
                            Text("探测")
                                .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .dropletCapsule()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .waterDroplet(cornerRadius: 14, elevated: false)
                }

                if let err = state.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(MeshDropColor.error)
                        Text(err)
                            .font(MeshDropFont.body(size: 12))
                            .foregroundStyle(MeshDropColor.error)
                        Spacer()
                        Button("common.close") { state.clearError() }
                            .buttonStyle(.plain)
                            .font(MeshDropFont.body(size: 11.5, weight: .semibold))
                    }
                    .padding(12)
                    .waterDroplet(cornerRadius: 14, tint: MeshDropColor.error, elevated: false)
                }

                // 冰川水滴雷达主画布（点选即开对话，拖入文件即发送）
                ZStack {
                    if state.engineDevices.isEmpty {
                        emptyDeviceCard
                            .frame(height: 360)
                    } else {
                        Radar(
                            devices: state.engineDevices,
                            variant: .sweep,
                            selectedDeviceID: state.selectedDeviceID,
                            staticTime: screenshotTime,
                            onSelect: { id in
                                state.selectedDeviceID = id
                                state.tab = .chat
                            },
                            onFiles: { id, urls in
                                state.selectedDeviceID = id
                                state.sendFiles(toDeviceID: id, fileURLs: urls)
                                state.tab = .chat
                            }
                        )
                        .frame(height: 360)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .waterDroplet(cornerRadius: 26)

                // 最近活动流（支持直接打开/预览）
                if !state.engineHistoryItems.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(state.engineHistoryItems.prefix(4)) { item in
                            recentActivityCard(item)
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

    private var emptyDeviceCard: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(MeshDropColor.limeFill)
                    .frame(width: 72, height: 72)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(MeshDropColor.limeDeep)
            }
            Text("discovery.empty.title")
                .font(MeshDropFont.body(size: 15, weight: .semibold))
                .foregroundStyle(MeshDropColor.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func recentActivityCard(_ item: HistoryItem) -> some View {
        let outgoing = item.direction == .outgoing
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(outgoing ? MeshDropColor.limeFill : MeshDropColor.sky.opacity(0.14))
                    .frame(width: 36, height: 36)
                Image(systemName: outgoing ? "arrow.up.right" : "arrow.down.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(outgoing ? MeshDropColor.limeDeep : MeshDropColor.sky)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(summaryText(for: item))
                    .font(MeshDropFont.body(size: 13, weight: .semibold))
                    .foregroundStyle(MeshDropColor.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.peer.name)
                    .font(MeshDropFont.mono(size: 10.5))
                    .foregroundStyle(MeshDropColor.textMuted)
            }
            Spacer(minLength: 4)
            switch item.kind {
            case .text(let text):
                CopyTextButton(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(MeshDropColor.textSecondary)
            case .file(_, _, let url):
                if item.status == .completed, let readable = LocalFileContent.readableURL(url) {
                    Button {
                        NSWorkspace.shared.open(readable)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(MeshDropColor.limeDeep)
                            .frame(width: 28, height: 28)
                            .dropletCapsule()
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .waterDroplet(cornerRadius: 18, elevated: false)
        .onTapGesture {
            state.selectedDeviceID = item.peer.id
            state.tab = .chat
        }
    }

    private func summaryText(for item: HistoryItem) -> String {
        switch item.kind {
        case .text(let t): return t
        case .file(let name, _, _): return name
        }
    }
}
