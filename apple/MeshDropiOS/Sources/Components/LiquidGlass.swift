import SwiftUI
import MeshDropKit

/// iOS 端水滴光学玻璃封装：对齐 MeshDropKit 的 WaterDropletModifier。
public struct LiquidGlass: ViewModifier {
    public enum Shape { case rect(CGFloat), capsule, circle }
    let shape: Shape
    let tint: Color?

    public init(shape: Shape = .rect(22), tint: Color? = nil) {
        self.shape = shape
        self.tint = tint
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        switch shape {
        case .rect(let r):
            content.modifier(WaterDropletModifier(
                shape: RoundedRectangle(cornerRadius: r, style: .continuous),
                tint: tint,
                elevated: true
            ))
        case .capsule:
            content.modifier(WaterDropletModifier(
                shape: Capsule(style: .continuous),
                tint: tint,
                elevated: true
            ))
        case .circle:
            content.modifier(WaterDropletModifier(
                shape: Circle(),
                tint: tint,
                elevated: true
            ))
        }
    }
}

public extension View {
    func liquidGlass(_ shape: LiquidGlass.Shape = .rect(22), tint: Color? = nil) -> some View {
        modifier(LiquidGlass(shape: shape, tint: tint))
    }
}
