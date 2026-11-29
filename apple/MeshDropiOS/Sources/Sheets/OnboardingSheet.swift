import SwiftUI

struct OnboardingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var page: Int = 0
    @State private var containerSize: CGSize = CGSize(width: 466, height: 678)

    private var isLandscapeCompact: Bool {
        containerSize.width > containerSize.height && containerSize.height < 540
    }

    private var isShortPortrait: Bool {
        containerSize.height > 0 && containerSize.height < 720
    }

    private var pages: [(String, String, String, String)] {
        [
            ("dot.radiowaves.left.and.right", MD("onboarding.page1.title"),
             MD("onboarding.page1.subtitle"), MD("onboarding.page1.body")),
            ("hand.draw", MD("onboarding.page2.title"),
             MD("onboarding.page2.subtitle"), MD("onboarding.page2.body")),
            ("wifi", MD("onboarding.page3.title"),
             MD("onboarding.page3.subtitle"), MD("onboarding.page3.body")),
        ]
    }

    var body: some View {
        ZStack {
            (scheme == .dark ? MeshDropColor.dink : MeshDropColor.paper).ignoresSafeArea()

            VStack(alignment: .leading, spacing: isLandscapeCompact ? 10 : (isShortPortrait ? 14 : 20)) {
                HStack {
                    MeshDropLockup(size: isLandscapeCompact ? 19 : 22)
                    Spacer()
                    Button(MD("onboarding.skip")) { dismiss() }
                        .font(MeshDropFont.body(13, weight: .medium))
                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.6) : MeshDropColor.ink60)
                }
                .padding(.horizontal, 20)
                .padding(.top, isLandscapeCompact ? 10 : 16)

                TabView(selection: $page) {
                    ForEach(0..<pages.count, id: \.self) { i in
                        slide(pages[i]).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(spacing: isLandscapeCompact ? 10 : 14) {
                    indicators

                    Button {
                        if page < pages.count - 1 { page += 1 } else { dismiss() }
                    } label: {
                        Text(page < pages.count - 1 ? MD("onboarding.primary.next") : MD("onboarding.primary.start"))
                            .font(MeshDropFont.body(15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, isLandscapeCompact ? 11 : 14)
                            .background(Capsule().fill(MeshDropColor.lime))
                            .foregroundStyle(MeshDropColor.ink)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 20)
                    .padding(.bottom, isLandscapeCompact ? 12 : 20)
                }
                .mdSheetSymmetricMargins()
            }
            .mdReadableColumn(maxWidth: 680)
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            containerSize = size
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func slide(_ tuple: (String, String, String, String)) -> some View {
        if isLandscapeCompact {
            HStack(alignment: .center, spacing: 24) {
                heroBadge(symbol: tuple.0, diameter: 124, glyphSize: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tuple.1).font(MeshDropFont.display(22, weight: .bold))
                    Text(tuple.2).font(MeshDropFont.display(16, weight: .semibold))
                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.55) : MeshDropColor.ink60)
                    Text(tuple.3).font(MeshDropFont.body(13))
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let circleSize: CGFloat = isShortPortrait ? 148 : 196
            let glyphSize: CGFloat = isShortPortrait ? 46 : 60
            VStack(alignment: .leading, spacing: isShortPortrait ? 12 : 16) {
                Spacer(minLength: 4)
                HStack {
                    Spacer()
                    heroBadge(symbol: tuple.0, diameter: circleSize, glyphSize: glyphSize)
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tuple.1).font(MeshDropFont.display(isShortPortrait ? 24 : 28, weight: .bold))
                    Text(tuple.2).font(MeshDropFont.display(isShortPortrait ? 17 : 20, weight: .semibold))
                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.55) : MeshDropColor.ink60)
                    Text(tuple.3).font(MeshDropFont.body(14))
                        .padding(.top, 4)
                }
                .padding(.horizontal, 20)
                Spacer(minLength: 4)
            }
        }
    }

    private func heroBadge(symbol: String, diameter: CGFloat, glyphSize: CGFloat) -> some View {
        ZStack {
            Circle().fill(MeshDropColor.lime.opacity(0.18)).frame(width: diameter, height: diameter)
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .medium))
                .foregroundStyle(scheme == .dark ? MeshDropColor.dpaper : MeshDropColor.ink)
        }
    }

    private var indicators: some View {
        HStack(spacing: 6) {
            ForEach(0..<pages.count, id: \.self) { i in
                Capsule()
                    .fill(page == i ? MeshDropColor.lime : (scheme == .dark ? Color.white.opacity(0.18) : MeshDropColor.ink12))
                    .frame(width: page == i ? 18 : 6, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
