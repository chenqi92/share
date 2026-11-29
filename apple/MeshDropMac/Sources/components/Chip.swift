import SwiftUI

enum ChipTone { case mute, lime, ink, outline, flame }

struct Chip: View {
    let text: String
    var tone: ChipTone = .mute
    var mono: Bool = false
    var leading: String? = nil

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            if let leading {
                Text(leading)
                    .font(MeshDropFont.chip(11, isMono: true))
            }
            Text(text)
                .font(MeshDropFont.chip(11, isMono: mono))
        }
        .padding(.horizontal, 10)
        .frame(height: 22)
        .foregroundStyle(fg)
        .background(bg, in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
    }

    private var fg: Color {
        switch tone {
        case .mute:    return MeshDropColor.textSecondary
        case .lime:    return MeshDropColor.limeDeep
        case .ink:     return .white
        case .outline: return MeshDropColor.textSecondary
        case .flame:   return MeshDropColor.flameDeep
        }
    }
    private var bg: Color {
        switch tone {
        case .mute:    return MeshDropColor.cardBg2
        case .lime:    return MeshDropColor.limeFill
        case .ink:     return MeshDropColor.accentDeep
        case .outline: return .clear
        case .flame:   return MeshDropColor.flame.opacity(0.16)
        }
    }
    private var border: Color {
        switch tone {
        case .outline: return MeshDropColor.divider
        case .lime:    return MeshDropColor.accent.opacity(0.28)
        default:       return .clear
        }
    }
}
