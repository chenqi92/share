import SwiftUI

/// 极简玻璃分组标题（取代旧版 ASCII 横线噪音）。
struct AsciiDivider: View {
    let text: String

    var body: some View {
        if !text.isEmpty {
            HStack(spacing: 8) {
                Text(text)
                    .font(MeshDropFont.body(size: 12, weight: .semibold))
                    .foregroundStyle(MeshDropColor.textSecondary)
                Spacer()
            }
            .padding(.top, 4)
        }
    }
}
