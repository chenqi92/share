import AppKit
import SwiftUI
import MeshDropKit

struct ClipboardPage: View {
    private enum LocalPayload {
        case empty
        case text(String, kind: String)
        case files([URL])
        case image(NSImage, Data)
    }

    @EnvironmentObject var state: AppState
    @State private var changeCount: Int = -1
    @State private var localPayload: LocalPayload = .empty
    @State private var sentFeedback: Bool = false

    private var inbox: [ClipboardEntry] { state.clipboardInbox }

    private var onlineDevices: [MockDevice] { state.engineDevices }

    private var targetDevice: MockDevice? {
        if let selected = onlineDevices.first(where: { $0.id == state.selectedDeviceID }) {
            return selected
        }
        return onlineDevices.first
    }

    private var hasSendablePayload: Bool {
        switch localPayload {
        case .empty:
            return false
        case .text(let s, _):
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .files(let urls):
            return !urls.isEmpty
        case .image:
            return true
        }
    }

    private var canPush: Bool {
        targetDevice != nil && hasSendablePayload
    }

    var body: some View {
        PageScroll {
            VStack(alignment: .leading, spacing: 20) {
                localClipboardCard

                if !inbox.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("已接收 (\(inbox.count))")
                            .font(MeshDropFont.mono(size: 11, weight: .bold))
                            .foregroundStyle(MeshDropColor.textMuted)
                            .padding(.leading, 4)

                        ForEach(inbox) { clipRow($0) }
                    }
                }
            }
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { refreshLocalPasteboard(force: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshLocalPasteboard(force: true)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(800))
                refreshLocalPasteboard(force: false)
            }
        }
    }

    // MARK: - 本机剪贴板卡片

    private var localClipboardCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MeshDropColor.accent)
                    Text("本机剪贴板")
                        .font(MeshDropFont.body(size: 14, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    if let badge = localKindBadge {
                        Chip(text: badge.0, tone: badge.1, mono: true)
                    }
                }

                Spacer()

                targetPicker

                pushButton
            }

            localPayloadBody
        }
        .padding(18)
        .waterDroplet(cornerRadius: 20, elevated: false)
    }

    @ViewBuilder
    private var targetPicker: some View {
        if !onlineDevices.isEmpty {
            Menu {
                ForEach(onlineDevices) { dev in
                    Button {
                        state.selectedDeviceID = dev.id
                    } label: {
                        HStack {
                            Text(dev.who)
                            if dev.id == targetDevice?.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(MeshDropColor.online)
                        .frame(width: 6, height: 6)
                    Text(targetDevice?.who ?? "")
                        .font(MeshDropFont.body(size: 12, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .dropletCapsule()
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private var pushButton: some View {
        let buttonTitle: String = {
            if sentFeedback { return "已发送" }
            guard let target = targetDevice else { return "等待在线设备" }
            return "发送到 \(target.who)"
        }()

        return Button(action: pushCurrentClipboard) {
            HStack(spacing: 6) {
                Image(systemName: sentFeedback ? "checkmark" : "paperplane.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text(buttonTitle)
                    .font(MeshDropFont.body(size: 12, weight: .semibold))
            }
            .foregroundStyle(canPush ? .white : MeshDropColor.textMuted)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                Capsule(style: .continuous)
                    .fill(canPush ? MeshDropColor.accent : MeshDropColor.ink06)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canPush)
    }

    @ViewBuilder
    private var localPayloadBody: some View {
        switch localPayload {
        case .empty:
            HStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(MeshDropColor.textMuted)
                Text("当前系统剪贴板为空，复制文本、图片或文件后将自动在此展示")
                    .font(MeshDropFont.body(size: 12.5))
                    .foregroundStyle(MeshDropColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 14)

        case .text(let content, let kind):
            if kind == "code" {
                Text(verbatim: String(content.prefix(2_400)))
                    .font(MeshDropFont.mono(size: 12))
                    .foregroundStyle(MeshDropColor.textPrimary)
                    .lineLimit(10)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(MeshDropColor.ink06)
                    )
            } else {
                CollapsibleRichMessageView(content, isOutgoing: false)
                    .font(MeshDropFont.body(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(MeshDropColor.ink06)
                    )
            }

        case .files(let urls):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(urls.prefix(6), id: \.path) { url in
                    HStack(spacing: 8) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(MeshDropColor.accent)
                        Text(url.lastPathComponent)
                            .font(MeshDropFont.body(size: 12.5, weight: .medium))
                            .foregroundStyle(MeshDropColor.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                }
                if urls.count > 6 {
                    Text("共 \(urls.count) 个文件")
                        .font(MeshDropFont.mono(size: 11))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MeshDropColor.ink06)
            )

        case .image(let nsImage, _):
            HStack(spacing: 14) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("\(Int(nsImage.size.width)) × \(Int(nsImage.size.height))")
                    .font(MeshDropFont.mono(size: 12))
                    .foregroundStyle(MeshDropColor.textSecondary)
                Spacer()
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(MeshDropColor.ink06)
            )
        }
    }

    private var localKindBadge: (String, ChipTone)? {
        switch localPayload {
        case .empty:
            return nil
        case .text(_, let kind):
            return (kindText(kind), kindTone(kind))
        case .files(let urls):
            return ("\(urls.count) FILE", .lime)
        case .image:
            return ("IMAGE", .lime)
        }
    }

    private func refreshLocalPasteboard(force: Bool) {
        let pb = NSPasteboard.general
        guard force || pb.changeCount != changeCount else { return }
        changeCount = pb.changeCount

        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            localPayload = .files(urls)
            return
        }

        if let text = pb.string(forType: .string),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            localPayload = .text(text, kind: AppState.clipKind(for: text))
            return
        }

        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            localPayload = .image(image, png)
            return
        }

        localPayload = .empty
    }

    private func pushCurrentClipboard() {
        guard let target = targetDevice else { return }
        state.selectedDeviceID = target.id

        switch localPayload {
        case .empty:
            return
        case .text(let content, _):
            state.pushClipboard(toDeviceID: target.id, content: content)
        case .files(let urls):
            state.sendFiles(toDeviceID: target.id, fileURLs: urls)
        case .image(_, let pngData):
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Clipboard-\(Int(Date().timeIntervalSince1970)).png")
            do {
                try pngData.write(to: tempURL, options: .atomic)
                state.sendFile(toDeviceID: target.id, fileURL: tempURL)
            } catch {
                return
            }
        }

        sentFeedback = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            sentFeedback = false
        }
    }

    // MARK: - 已接收剪贴板行

    @ViewBuilder
    private func clipRow(_ c: ClipboardEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 5) {
                Avatar(initials: String(c.peerName.prefix(2)), color: avatarColor(for: c.peerName), size: 34)
                Text(Self.ago(c.receivedAt))
                    .font(MeshDropFont.mono(size: 9.5))
                    .foregroundStyle(MeshDropColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(c.peerName)
                        .font(MeshDropFont.body(size: 13, weight: .semibold))
                        .foregroundStyle(MeshDropColor.textPrimary)
                    Chip(text: kindText(c.kind), tone: kindTone(c.kind), mono: true)
                    Spacer()
                    Button(action: { copyToPasteboard(c.content) }) {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("common.copy")
                                .font(MeshDropFont.body(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(MeshDropColor.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .dropletCapsule()
                    }
                    .buttonStyle(.plain)
                }
                if c.kind == "code" {
                    Text(c.content)
                        .font(MeshDropFont.mono(size: 12))
                        .foregroundStyle(MeshDropColor.textPrimary)
                        .lineLimit(8)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(MeshDropColor.ink06)
                        )
                } else {
                    CollapsibleRichMessageView(c.content, isOutgoing: false)
                        .font(MeshDropFont.body(size: 13))
                }
            }
        }
        .padding(16)
        .waterDroplet(cornerRadius: 20, elevated: false)
    }

    private func copyToPasteboard(_ content: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content, forType: .string)
        refreshLocalPasteboard(force: true)
    }

    private func kindText(_ k: String) -> String {
        switch k {
        case "link": return String(localized: "content.link")
        case "code": return String(localized: "content.code")
        default:     return String(localized: "content.text")
        }
    }

    private func kindTone(_ k: String) -> ChipTone {
        switch k {
        case "link": return .lime
        case "code": return .ink
        default:     return .outline
        }
    }

    private func avatarColor(for who: String) -> Color {
        let palette: [UInt32] = [0xBAE6FD, 0xA7F3D0, 0xC7D2FE, 0x99F6E4, 0xDDD6FE]
        let i = abs(who.hashValue) % palette.count
        return Color(hex: palette[i])
    }

    private static func ago(_ date: Date) -> String {
        let s = max(0, Int(Date().timeIntervalSince(date)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return "\(s / 3600)h"
    }
}
