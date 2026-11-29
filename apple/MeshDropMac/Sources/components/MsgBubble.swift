import SwiftUI
import AppKit
import MeshDropKit

enum BubbleSide { case incoming, outgoing }
enum BubbleKind { case text, document, file, image }

/// 冰川水滴聊天气泡：带顶部折射高光边缘与一键复制快捷胶囊。
struct MsgBubble<Content: View>: View {
    let side: BubbleSide
    var kind: BubbleKind = .text
    var time: String = ""
    var delivered: Bool = false
    var copyText: String? = nil
    var fileURL: URL? = nil
    var fileCompleted: Bool = false
    var status: TransferStatus? = nil
    var onRetry: (() -> Void)? = nil
    var historyID: UUID? = nil
    @ViewBuilder var content: Content

    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false
    @State private var copied = false

    var body: some View {
        let shape = BubbleShape(side: side, radius: 20, inset: 6)
        VStack(alignment: side == .outgoing ? .trailing : .leading, spacing: 5) {
            content
                .padding(padding)
                .background(bubbleFill(in: shape))
                .foregroundStyle(fg)
                .clipShape(shape)
                .overlay(
                    shape.stroke(
                        LinearGradient(
                            colors: side == .outgoing
                                ? [Color.white.opacity(0.45), Color.white.opacity(0.10)]
                                : (scheme == .dark
                                    ? [Color.white.opacity(0.24), Color.white.opacity(0.05)]
                                    : [Color.white.opacity(0.95), Color(hex: 0x0EA5E9, opacity: 0.16)]),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(
                    color: side == .outgoing
                        ? Color(hex: 0x0284C7, opacity: scheme == .dark ? 0.28 : 0.20)
                        : Color.black.opacity(scheme == .dark ? 0.25 : 0.06),
                    radius: 12,
                    x: 0,
                    y: 5
                )
                .messageActions(text: copyText, fileURL: fileURL, completed: fileCompleted,
                                historyID: historyID, retry: canRetry ? onRetry : nil)
                .frame(maxWidth: 640, alignment: side == .outgoing ? .trailing : .leading)

            HStack(spacing: 6) {
                if side == .outgoing { Spacer() }
                if let copyText, isHovered || copied {
                    Button {
                        SystemClipboard.copy(copyText)
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(copied ? MeshDropColor.online : MeshDropColor.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                if !time.isEmpty {
                    Text(time)
                        .font(MeshDropFont.mono(size: 10))
                        .foregroundStyle(MeshDropColor.textMuted)
                }
                if delivered && side == .outgoing {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(MeshDropColor.online)
                }
                if side == .incoming { Spacer() }
            }

            if let status {
                HStack(spacing: 6) {
                    switch status {
                    case .failed(let reason):
                        Image(systemName: "exclamationmark.circle.fill")
                        Text(reason).lineLimit(2).textSelection(.enabled)
                        if let onRetry {
                            Button(action: onRetry) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 10.5, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                    case .pending:
                        Text("chat.sending")
                    case .waitingApproval:
                        Text("chat.waitingApproval")
                    case .canceled:
                        Text("chat.canceled")
                    default: EmptyView()
                    }
                }
                .font(MeshDropFont.body(size: 10.5))
                .foregroundStyle(status.isFailure ? MeshDropColor.error : MeshDropColor.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: side == .outgoing ? .trailing : .leading)
        .onHover { isHovered = $0 }
    }

    private var canRetry: Bool {
        switch status {
        case .failed, .canceled: return true
        default: return false
        }
    }

    private var padding: EdgeInsets {
        switch kind {
        case .text:     return EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        case .document: return EdgeInsets(top: 6,  leading: 6,  bottom: 6,  trailing: 6)
        case .file:     return EdgeInsets(top: 8,  leading: 8,  bottom: 8,  trailing: 8)
        case .image:    return EdgeInsets(top: 6,  leading: 6,  bottom: 6,  trailing: 6)
        }
    }

    @ViewBuilder
    private func bubbleFill(in shape: BubbleShape) -> some View {
        switch side {
        case .outgoing:
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(hex: 0x0284C7, opacity: 0.86), Color(hex: 0x0EA5E9, opacity: 0.72)]
                    : [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .incoming:
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: scheme == .dark
                        ? [Color(hex: 0x16253E, opacity: 0.72), Color(hex: 0x0E1829, opacity: 0.56)]
                        : [Color.white.opacity(0.88), Color(hex: 0xF0F7FF, opacity: 0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var fg: Color {
        switch side {
        case .outgoing: return .white
        case .incoming: return MeshDropColor.textPrimary
        }
    }
}

private extension TransferStatus {
    var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }
}

struct BubbleShape: Shape {
    let side: BubbleSide
    var radius: CGFloat = 20
    var inset: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let r = radius
        let i = inset
        let tl: CGFloat = (side == .incoming) ? i : r
        let tr: CGFloat = (side == .outgoing) ? i : r
        let br: CGFloat = r
        let bl: CGFloat = r

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
                 radius: tr, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br),
                 radius: br, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl),
                 radius: bl, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        p.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
                 radius: tl, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}
