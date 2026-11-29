import SwiftUI
import MeshDropKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct DiscoverTab: View {
    @EnvironmentObject var state: AppState
    @EnvironmentObject var engine: ShareEngine
    @Environment(\.colorScheme) private var scheme
    @Environment(\.mdVerticalBarEdge) private var verticalBarEdge
    @State private var showFileImporter: Bool = false
    @State private var showPhotoPicker: Bool = false
    @State private var showVPNSheet: Bool = false
    @State private var photoSelection: [PhotosPickerItem] = []
    @State private var quickNotice: QuickNotice?
    @State private var quickStatus: String?
    @State private var containerSize: CGSize = CGSize(width: 390, height: 678)
    @State private var activeDivisions: [CGRect] = []

    private var devices: [MockDevice] { engine.displayDevices }
    private var me: MockMe { engine.displaySelf }
    private var quickTarget: Device? {
        engine.devices.first(where: { $0.id == state.selectedDeviceID }) ?? engine.devices.first
    }

    private var arrangement: DuoLayoutPolicy.DiscoverArrangement {
        DuoLayoutPolicy.discoverArrangement(containerSize: containerSize, divisions: activeDivisions)
    }

    private var radarDiameter: CGFloat {
        DuoLayoutPolicy.discoverRadarDiameter(
            containerSize: containerSize,
            hasVerticalBar: verticalBarEdge != nil,
            arrangement: arrangement
        )
    }

    var body: some View {
        ZStack {
            GlacierBackdrop()

            Group {
                switch arrangement {
                case .stacked:
                    stackedBody
                case .sideBySide:
                    sideBySideBody
                case .tabletop(let foldY, let foldHeight):
                    tabletopBody(foldY: foldY, foldHeight: foldHeight)
                }
            }
        }
        .onGeometryChange(for: DiscoverGeometrySnapshot.self) { proxy in
            DiscoverGeometrySnapshot(
                size: proxy.size,
                divisions: MDReservedRegions.activeDivisions(in: proxy)
            )
        } action: { snapshot in
            containerSize = snapshot.size
            activeDivisions = snapshot.divisions
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                MeshDropLockup(size: 17)
            }
            .mdHorizontalOnlyAxis()

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showVPNSheet = true
                } label: {
                    MDToolbarIconLabel(MD("discovery.directConnect"), systemImage: "network.badge.shield.half.filled")
                }
                .popover(isPresented: $showVPNSheet) {
                    VPNQuickConnectPopover(engine: engine)
                        .presentationCompactAdaptation(.popover)
                }

                Button {
                    engine.refreshDiscovery()
                    engine.probeVPNPeersNow()
                } label: {
                    MDToolbarIconLabel(MD("discovery.refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(engine.isStarting)

                Button {
                    state.showSettings = true
                } label: {
                    MDToolbarIconLabel(MD("me.action.settings.title"), systemImage: "gearshape")
                }
            }
            .mdHighVisibilityPriority()
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                sendPickedFiles(urls)
            case .failure(let error):
                quickNotice = QuickNotice(title: MD("discovery.fileUnreadable.title"), message: error.localizedDescription)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker,
                      selection: $photoSelection,
                      maxSelectionCount: 0,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: photoSelection) { _, items in
            guard !items.isEmpty else { return }
            Task { await sendPickedPhotos(items) }
        }
        .onChange(of: quickStatus) { _, value in
            guard let value else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if quickStatus == value { quickStatus = nil }
            }
        }
        .alert(item: $quickNotice) { notice in
            Alert(title: Text(notice.title),
                  message: Text(notice.message),
                  dismissButton: .default(Text(MD("common.ok"))))
        }
    }

    // MARK: - 自适应容器姿态

    private var stackedBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: verticalBarEdge != nil ? 14 : 18) {
                statusStrip
                if let err = engine.lastError {
                    errorBanner(err)
                }
                radarBlock
                quickStripBlock
                deviceListBlock
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
        }
        .refreshable {
            engine.refreshDiscovery()
            engine.probeVPNPeersNow()
        }
        .mdVerticalBarTitleEdge()
    }

    private var sideBySideBody: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(spacing: 10) {
                statusStrip
                radarBlock
            }
            .frame(maxWidth: containerSize.width * 0.45, maxHeight: .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let err = engine.lastError {
                        errorBanner(err)
                    }
                    quickStripBlock
                    deviceListBlock
                    Spacer(minLength: 24)
                }
                .padding(.vertical, 8)
            }
            .refreshable {
                engine.refreshDiscovery()
                engine.probeVPNPeersNow()
            }
            .mdVerticalBarTitleEdge()
        }
        .padding(.horizontal, 16)
    }

    private func tabletopBody(foldY: CGFloat, foldHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                statusStrip
                radarBlock
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .frame(height: max(160, foldY), alignment: .center)

            Color.clear.frame(height: max(8, foldHeight))

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let err = engine.lastError {
                        errorBanner(err)
                    }
                    quickStripBlock
                    deviceListBlock
                    Spacer(minLength: 24)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            .refreshable {
                engine.refreshDiscovery()
                engine.probeVPNPeersNow()
            }
        }
    }

    private var statusStrip: some View {
        HStack(spacing: 8) {
            Chip(engine.routeLabel, tone: .lime, mono: true)
            Chip(
                String(format: MD("live.count"), devices.filter(\.isOnline).count),
                tone: .outline,
                mono: true,
                icon: "circle.fill"
            )
            Spacer()
        }
    }

    private func errorBanner(_ msg: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(MeshDropColor.error)
            Text(msg)
                .font(MeshDropFont.body(12))
                .lineLimit(2)
            Spacer()
            Button {
                engine.clearLastError()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .liquidGlass(.rect(14), tint: MeshDropColor.error)
    }

    private var radarBlock: some View {
        HStack {
            Spacer(minLength: 0)
            Radar(
                devices: devices.filter(\.isOnline),
                mode: .sweep,
                selectedDevice: state.selectedDeviceDisplay(engine: engine),
                meIP: me.ip,
                diameter: radarDiameter,
                onSelect: { d in
                    state.openChat(with: d, inCompact: true)
                }
            )
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var deviceListBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if devices.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 24, weight: .light))
                        .foregroundStyle(MeshDropColor.lime)
                    Text(MD("discovery.devices.empty.title"))
                        .font(MeshDropFont.body(14, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .liquidGlass(.rect(20))
            } else {
                ForEach(devices) { d in
                    let unread = engine.unreadByPeer[d.id] ?? 0
                    DeviceCard(d, selected: state.selectedDeviceID == d.id, unreadCount: unread)
                        .onTapGesture {
                            state.openChat(with: d, inCompact: true)
                        }
                        .contextMenu {
                            Button(MD("discovery.menu.send")) {
                                state.selectedDeviceID = d.id
                                state.presentSend(.text)
                            }
                            Divider()
                            Button(MD("discovery.menu.revokeTrust"), role: .destructive) {
                                if let real = engine.realDevice(for: d.id) {
                                    engine.revokeTrust(fingerprint: real.fingerprint)
                                }
                            }
                        }
                }
            }
        }
    }

    private var quickStripBlock: some View {
        let compactButtons = arrangement != .stacked
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: compactButtons ? 6 : 10) {
                quickItem(MD("discovery.quick.text"),      "text.bubble.fill",    variant: .lime,  compact: compactButtons, action: openQuickText)
                quickItem(MD("discovery.quick.clipboard"), "doc.on.clipboard",    variant: .ghost, compact: compactButtons, action: sendClipboardNow)
                quickItem(MD("discovery.quick.photo"),     "photo.on.rectangle",  variant: .ghost, compact: compactButtons, action: openPhotoPickerNow)
                quickItem(MD("discovery.quick.file"),      "folder.fill",         variant: .ghost, compact: compactButtons, action: openFilePickerNow)
            }
            .padding(compactButtons ? 10 : 12)
            .liquidGlass(.rect(22))

            if let quickStatus {
                Text(quickStatus)
                    .font(MeshDropFont.mono(11, weight: .semibold))
                    .foregroundStyle(MeshDropColor.limeDeep)
                    .padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private func quickItem(
        _ label: String,
        _ symbol: String,
        variant: IconBtn.Variant,
        compact: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: compact ? 4 : 6) {
                IconBtn(symbol, size: compact ? 38 : 44, variant: variant, shape: .circle, wrapInButton: false)
                Text(label)
                    .font(MeshDropFont.body(compact ? 11 : 11.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func openQuickText() {
        guard let target = ensureQuickTarget() else { return }
        state.selectedDeviceID = target.id
        state.presentSend(.text, allowsKindSwitch: false)
    }

    private func sendClipboardNow() {
        guard let target = ensureQuickTarget() else { return }
        let content = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else {
            quickNotice = QuickNotice(title: MD("discovery.quickTarget.clipboardEmpty.title"), message: MD("discovery.quickTarget.clipboardEmpty.message"))
            return
        }
        engine.pushClipboard(to: target, content: content, kind: ClipboardTab.clipKind(content))
        showQuickSuccess(MD("discovery.quickStatus.clipboardSent", target.name))
    }

    private func openPhotoPickerNow() {
        guard let target = ensureQuickTarget() else { return }
        state.selectedDeviceID = target.id
        showPhotoPicker = true
    }

    private func openFilePickerNow() {
        guard let target = ensureQuickTarget() else { return }
        state.selectedDeviceID = target.id
        showFileImporter = true
    }

    private func ensureQuickTarget() -> Device? {
        guard let target = quickTarget else {
            quickNotice = QuickNotice(title: MD("discovery.quickTarget.noDevice.title"), message: MD("discovery.quickTarget.noDevice.message"))
            return nil
        }
        state.selectedDeviceID = target.id
        return target
    }

    private func sendPickedFiles(_ urls: [URL]) {
        guard let target = ensureQuickTarget(), !urls.isEmpty else { return }
        urls.forEach { engine.sendFile(to: target, sourceURL: $0) }
        showQuickSuccess(MD("discovery.quickStatus.filesSent", urls.count, target.name))
    }

    private func sendPickedPhotos(_ items: [PhotosPickerItem]) async {
        defer { photoSelection = [] }
        guard let target = ensureQuickTarget() else { return }
        var sent = 0
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let ext = item.supportedContentTypes.first(where: { $0.preferredFilenameExtension != nil })?
                .preferredFilenameExtension ?? "jpg"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("IMG-\(UUID().uuidString).\(ext)")
            do {
                try data.write(to: url)
                engine.sendFile(to: target, sourceURL: url)
                sent += 1
            } catch {
                continue
            }
        }
        if sent > 0 {
            showQuickSuccess(MD("discovery.quickStatus.photosSent", sent, target.name))
        } else {
            quickNotice = QuickNotice(title: MD("discovery.photosUnreadable.title"), message: MD("discovery.photosUnreadable.message"))
        }
    }

    private func showQuickSuccess(_ message: String) {
        quickStatus = message
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

private struct DiscoverGeometrySnapshot: Equatable {
    let size: CGSize
    let divisions: [CGRect]
}

private struct QuickNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
