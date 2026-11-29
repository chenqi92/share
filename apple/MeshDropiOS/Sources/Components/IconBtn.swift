import SwiftUI

public struct IconBtn: View {
    public enum Variant { case ghost, lime, ink, flame, outline }
    public enum ShapeKind { case circle, square }

    let symbol: String
    var size: CGFloat = 32
    var variant: Variant = .ghost
    var shape: ShapeKind = .circle
    var wrapInButton: Bool = true
    var action: () -> Void = {}

    @Environment(\.colorScheme) private var scheme

    public init(_ symbol: String, size: CGFloat = 32, variant: Variant = .ghost,
                shape: ShapeKind = .circle, wrapInButton: Bool = true,
                action: @escaping () -> Void = {}) {
        self.symbol = symbol
        self.size = size
        self.variant = variant
        self.shape = shape
        self.wrapInButton = wrapInButton
        self.action = action
    }

    public var body: some View {
        if wrapInButton {
            Button(action: action) { iconView }
                .buttonStyle(.plain)
        } else {
            iconView
        }
    }

    private var iconView: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(fg)
            .frame(width: size, height: size)
            .background(bgView)
            .overlay(borderOverlay)
            .clipShape(maskShape)
    }

    @ViewBuilder
    private var bgView: some View {
        switch variant {
        case .ghost:
            Rectangle().fill(.ultraThinMaterial)
        case .lime, .ink:
            LinearGradient(
                colors: [MeshDropColor.limeDeep, MeshDropColor.lime],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .flame:
            LinearGradient(
                colors: [MeshDropColor.flameDeep, MeshDropColor.flame],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .outline:
            Color.clear
        }
    }

    private var fg: Color {
        switch variant {
        case .ghost, .outline:
            return scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink
        case .lime, .ink, .flame:
            return .white
        }
    }

    @ViewBuilder private var borderOverlay: some View {
        switch shape {
        case .circle:
            Circle().strokeBorder(
                variant == .ghost || variant == .outline
                    ? (scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.85))
                    : Color.white.opacity(0.32),
                lineWidth: 0.8
            )
        case .square:
            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(
                variant == .ghost || variant == .outline
                    ? (scheme == .dark ? Color.white.opacity(0.16) : Color.white.opacity(0.85))
                    : Color.white.opacity(0.32),
                lineWidth: 0.8
            )
        }
    }

    private var maskShape: AnyShape {
        switch shape {
        case .circle: return AnyShape(Circle())
        case .square: return AnyShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
