import SwiftUI

public struct Chip: View {
    public enum Tone { case mute, lime, ink, outline, flame, sky }

    let text: String
    var tone: Tone = .mute
    var mono: Bool = false
    var uppercased: Bool = false
    var icon: String? = nil

    @Environment(\.colorScheme) private var scheme

    public init(_ text: String, tone: Tone = .mute, mono: Bool = false,
                uppercased: Bool = false, icon: String? = nil) {
        self.text = text
        self.tone = tone
        self.mono = mono
        self.uppercased = uppercased
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 8.5, weight: .bold))
            }
            Text(uppercased ? text.uppercased() : text)
                .font(mono ? MeshDropFont.chipMono : MeshDropFont.chipText)
                .tracking(uppercased ? 0.6 : 0)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .foregroundStyle(textColor)
        .background(backgroundShape)
        .overlay(borderShape)
    }

    private var textColor: Color {
        switch tone {
        case .mute, .outline:
            return scheme == .dark ? Color.white.opacity(0.72) : MeshDropColor.ink60
        case .lime:
            return scheme == .dark ? MeshDropColor.lime : MeshDropColor.limeDeep
        case .ink, .flame, .sky:
            return .white
        }
    }

    @ViewBuilder
    private var backgroundShape: some View {
        switch tone {
        case .mute:
            Capsule().fill(scheme == .dark ? Color.white.opacity(0.08) : MeshDropColor.ink06)
        case .lime:
            Capsule().fill(MeshDropColor.lime.opacity(scheme == .dark ? 0.18 : 0.14))
        case .ink:
            Capsule().fill(MeshDropColor.limeDeep)
        case .outline:
            Capsule().fill(.ultraThinMaterial)
        case .flame:
            Capsule().fill(MeshDropColor.flameDeep)
        case .sky:
            Capsule().fill(MeshDropColor.sky)
        }
    }

    @ViewBuilder
    private var borderShape: some View {
        switch tone {
        case .outline:
            Capsule().strokeBorder(scheme == .dark ? MeshDropColor.dline : MeshDropColor.line, lineWidth: 1)
        case .lime:
            Capsule().strokeBorder(MeshDropColor.lime.opacity(0.32), lineWidth: 0.8)
        default:
            EmptyView()
        }
    }
}
