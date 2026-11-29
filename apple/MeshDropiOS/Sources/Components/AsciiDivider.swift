import SwiftUI

/// 极简玻璃分组标题（取代旧版 ASCII 横线噪音）。
public struct AsciiDivider: View {
    let label: String
    @Environment(\.colorScheme) private var scheme

    public init(_ label: String) { self.label = label }

    public var body: some View {
        if !label.isEmpty {
            HStack {
                Text(label)
                    .font(MeshDropFont.body(12, weight: .semibold))
                    .foregroundStyle(scheme == .dark ? Color.white.opacity(0.62) : MeshDropColor.ink60)
                Spacer()
            }
        }
    }
}
