import SwiftUI
import MeshDropKit

struct IconBtn: View {
    let systemName: String
    var size: CGFloat = 32
    var accent: Bool = false
    var rounded: Bool = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(accent ? Color.white : MeshDropColor.textPrimary)
                .frame(width: size, height: size)
                .background {
                    if accent {
                        if rounded {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: Color(hex: 0x0284C7, opacity: 0.32), radius: 6, x: 0, y: 3)
                        } else {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(hex: 0x0284C7), Color(hex: 0x0EA5E9)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: Color(hex: 0x0284C7, opacity: 0.32), radius: 6, x: 0, y: 3)
                        }
                    } else {
                        if rounded {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(MeshDropColor.divider, lineWidth: 1)
                                )
                        } else {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Circle()
                                        .strokeBorder(MeshDropColor.divider, lineWidth: 1)
                                )
                        }
                    }
                }
        }
        .buttonStyle(.plain)
    }
}
