import SwiftUI
import MeshDropKit

/// iOS / iPadOS 冰川水滴聊天气泡：直接内联渲染视频、音频、PDF、Markdown、代码与图片。
public struct MsgBubble: View {
    public enum Kind { case text, file, image }

    let message: MockMessage
    var progress: Double? = nil
    var onCancel: (() -> Void)? = nil
    var onRetry: (() -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize

    public init(
        _ message: MockMessage,
        progress: Double? = nil,
        onCancel: (() -> Void)? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.message = message
        self.progress = progress
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    public var body: some View {
        let shape = BubbleShape(side: message.dir)
        let opposingGap: CGFloat = hSize == .regular ? 110 : 36
        HStack(alignment: .bottom, spacing: 0) {
            if message.dir == .outgoing { Spacer(minLength: opposingGap) }
            VStack(alignment: message.dir == .outgoing ? .trailing : .leading, spacing: 5) {
                bubbleContent
                    .background(bubbleFill)
                    .foregroundStyle(textColor)
                    .clipShape(shape)
                    .overlay(
                        shape.stroke(
                            LinearGradient(
                                colors: message.dir == .outgoing
                                    ? [Color.white.opacity(0.42), Color.white.opacity(0.08)]
                                    : (scheme == .dark
                                        ? [Color.white.opacity(0.24), Color.white.opacity(0.05)]
                                        : [Color.white.opacity(0.92), MeshDropColor.lime.opacity(0.18)]),
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                    )
                    .shadow(
                        color: message.dir == .outgoing
                            ? MeshDropColor.limeDeep.opacity(0.22)
                            : Color.black.opacity(scheme == .dark ? 0.25 : 0.06),
                        radius: 10,
                        x: 0,
                        y: 4
                    )
                    .messageActions(
                        text: message.kind == .text ? (message.text ?? "") : nil,
                        fileURL: message.fileURL,
                        completed: message.delivered,
                        historyID: UUID(uuidString: message.id),
                        retry: onRetry
                    )

                HStack(spacing: 5) {
                    if message.kind == .text, let txt = message.text {
                        CopyTextButton(txt)
                            .labelStyle(.iconOnly)
                            .font(.system(size: 10))
                            .foregroundStyle(timeColor)
                    }
                    Text(message.time)
                        .font(MeshDropFont.mono(10))
                        .foregroundStyle(timeColor)
                    if message.dir == .outgoing && message.delivered {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(MeshDropColor.online)
                    }
                }
            }
            if message.dir == .incoming { Spacer(minLength: opposingGap) }
        }
    }

    @ViewBuilder private var bubbleContent: some View {
        switch message.kind {
        case .text:
            let txt = message.text ?? ""
            let isStructured = ParsedRichDocument(txt).isStructuredCardPreferred
            CollapsibleRichMessageView(txt, isOutgoing: message.dir == .outgoing)
                .font(MeshDropFont.body(14.5))
                .lineSpacing(2)
                .padding(.vertical, isStructured ? 6 : 10)
                .padding(.horizontal, isStructured ? 6 : 14)
                .fixedSize(horizontal: false, vertical: true)
        case .file, .image:
            RichFileBubbleView(
                fileName: message.fileName ?? "",
                sizeLabel: message.fileSize ?? "",
                url: message.fileURL,
                previewBase64: message.previewBase64,
                completed: message.delivered,
                progress: progress,
                isOutgoing: message.dir == .outgoing,
                onCancel: onCancel,
                onRetry: onRetry
            )
            .padding(7)
        }
    }

    @ViewBuilder
    private var bubbleFill: some View {
        if message.dir == .outgoing {
            LinearGradient(
                colors: scheme == .dark
                    ? [MeshDropColor.limeDeep.opacity(0.88), MeshDropColor.lime.opacity(0.72)]
                    : [MeshDropColor.limeDeep, MeshDropColor.lime],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                LinearGradient(
                    colors: scheme == .dark
                        ? [Color(red: 0.086, green: 0.145, blue: 0.243).opacity(0.72), Color(red: 0.055, green: 0.094, blue: 0.161).opacity(0.56)]
                        : [Color.white.opacity(0.88), Color(red: 0.94, green: 0.97, blue: 1.0).opacity(0.72)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var textColor: Color {
        if message.dir == .outgoing {
            return .white
        } else {
            return scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink
        }
    }

    private var timeColor: Color {
        scheme == .dark ? Color.white.opacity(0.46) : MeshDropColor.ink45
    }
}

private struct BubbleShape: Shape {
    let side: MockDir

    func path(in rect: CGRect) -> Path {
        let big: CGFloat = 20
        let small: CGFloat = 6
        let tl: CGFloat = side == .incoming ? small : big
        let tr: CGFloat = side == .outgoing ? small : big
        let bl: CGFloat = big
        let br: CGFloat = big

        var p = Path()
        p.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + tr),
                       control: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - br, y: rect.maxY),
                       control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - bl),
                       control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        p.addQuadCurve(to: CGPoint(x: rect.minX + tl, y: rect.minY),
                       control: CGPoint(x: rect.minX, y: rect.minY))
        return p
    }
}
