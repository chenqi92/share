import SwiftUI
import MeshDropKit

/// iPhone Duo 铰链姿态快照（低版本 SDK / 非折叠设备默认 `.unavailable`）。
struct DuoHingeState: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case unavailable
        case closed
        case partiallyOpen
        case fullyOpen
    }

    var status: Status = .unavailable
    var angleDegrees: Double = 0

    static let unavailable = DuoHingeState()
    var isFoldableHardware: Bool { status != .unavailable }
    var isPartiallyOpen: Bool { status == .partiallyOpen }
}

private struct DuoHingeStateKey: EnvironmentKey {
    static let defaultValue = DuoHingeState.unavailable
}

extension EnvironmentValues {
    /// 系统工具栏 / 标签栏是否竖排到屏幕一侧（iPhone Duo 外屏及内屏横握）。
    /// 普通 iPhone、iPad、iOS 27.1 之前与旧版 Xcode SDK 下恒为 `nil`。
    var mdVerticalBarEdge: HorizontalEdge? {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            return toolbarVerticalEdge
        }
        #endif
        return nil
    }

    var mdHingeState: DuoHingeState {
        get { self[DuoHingeStateKey.self] }
        set { self[DuoHingeStateKey.self] = newValue }
    }
}

/// 读取 iOS 27.1+ 预留区域（竖排状态栏/前置摄像头遮挡区、半折铰链分割区）。
enum MDReservedRegions {
    static func activeOcclusions(in proxy: GeometryProxy) -> [CGRect] {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .occlusion)
                .filter(\.isActive)
                .map(\.frame)
        }
        #endif
        return []
    }

    static func activeDivisions(in proxy: GeometryProxy) -> [CGRect] {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .division)
                .filter { $0.isActive && $0.frame.width > 0 && $0.frame.height > 0 }
                .map(\.frame)
        }
        #endif
        return []
    }
}

// MARK: - 铰链监听

private struct DuoHingeObserverModifier: ViewModifier {
    @Binding var state: DuoHingeState

    func body(content: Content) -> some View {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                guard let hinge = context.hinge else {
                    state = .unavailable
                    return
                }
                let mapped: DuoHingeState.Status
                if hinge.status == .closed {
                    mapped = .closed
                } else if hinge.status == .partiallyOpen {
                    mapped = .partiallyOpen
                } else if hinge.status == .fullyOpen {
                    mapped = .fullyOpen
                } else {
                    mapped = .unavailable
                }
                let next = DuoHingeState(status: mapped, angleDegrees: hinge.angle.degrees)
                if next != state {
                    state = next
                }
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - 竖栏与顶部滚动边缘

private struct MDVerticalBarTitleEdgeModifier: ViewModifier {
    @Environment(\.mdVerticalBarEdge) private var verticalBarEdge

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 26.0, *), verticalBarEdge != nil {
            content.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Sheet 对称边距（避免 iPhone Duo 竖栏在弹窗右侧留下空带）

private struct MDSheetSymmetricMarginsModifier: ViewModifier {
    @Environment(\.mdVerticalBarEdge) private var verticalBarEdge
    @State private var isClearOfOcclusion = false

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(
                .container,
                edges: verticalBarEdge != nil && isClearOfOcclusion ? .horizontal : []
            )
            .onGeometryChange(for: Bool.self) { proxy in
                DuoLayoutPolicy.isSheetClearOfOcclusions(
                    MDReservedRegions.activeOcclusions(in: proxy),
                    sheetHeight: proxy.size.height
                )
            } action: { isClear in
                isClearOfOcclusion = isClear
            }
    }
}

/// 底部输入栏在竖栏模式下（如隐藏了 TabBar 的聊天详情页）若未与摄像头/状态栏重叠，
/// 仅在**竖栏所在那一侧**向屏幕边缘铺满，绝不越过 SplitView 左侧分栏边界。
private struct MDVerticalBarEdgeFillModifier: ViewModifier {
    @Environment(\.mdVerticalBarEdge) private var verticalBarEdge
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var isClearOfOcclusion = false

    private var ignoredEdges: Edge.Set {
        guard isClearOfOcclusion, let edge = verticalBarEdge else { return [] }
        switch edge {
        case .trailing:
            return .trailing
        case .leading:
            // 在 SplitView 右栏中绝不忽略前沿安全区，避免输入栏被左侧边栏遮挡。
            return hSize == .regular ? [] : .leading
        }
    }

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.container, edges: ignoredEdges)
            .onGeometryChange(for: Bool.self) { proxy in
                DuoLayoutPolicy.isSheetClearOfOcclusions(
                    MDReservedRegions.activeOcclusions(in: proxy),
                    sheetHeight: proxy.size.height
                )
            } action: { isClear in
                isClearOfOcclusion = isClear
            }
    }
}

// MARK: - 矮屏自适应 Sheet Detents（iPhone Duo 外屏竖/横握不裁切底部按钮）

private struct MDContentFittingSheetModifier: ViewModifier {
    let preferredMinHeight: CGFloat
    @State private var requiredHeight: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0
    @State private var bottomSafeArea: CGFloat = 0
    @State private var fittedHeight: CGFloat?
    @State private var selection: PresentationDetent = .medium
    @State private var adjustments = 0

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom
                } action: { _, value in
                    requiredHeight = value
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                } action: { height in
                    visibleHeight = height
                }
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.safeAreaInsets.bottom
                } action: { inset in
                    bottomSafeArea = inset
                }
                .onChange(of: requiredHeight) { _, _ in fit() }
                .onChange(of: visibleHeight) { _, _ in fit() }
                .presentationDetents(detentSet, selection: $selection)
                .presentationDragIndicator(.visible)
        } else {
            content
                .presentationDetents([.height(preferredMinHeight), .medium, .large])
                .presentationDragIndicator(.visible)
        }
        #else
        content
        #endif
    }

    private var detentSet: Set<PresentationDetent> {
        if let fittedHeight {
            return [.height(fittedHeight), .large]
        }
        return [.medium, .large]
    }

    private func fit() {
        guard visibleHeight > 0, requiredHeight > 1, adjustments < 4 else { return }
        let overflow = requiredHeight - visibleHeight
        if let fittedHeight {
            guard selection == .height(fittedHeight), abs(overflow) > 1 else { return }
            adjustments += 1
            let height = max(fittedHeight + overflow.rounded(.up), preferredMinHeight)
            self.fittedHeight = height
            selection = .height(height)
        } else {
            guard selection == .medium, overflow > 1 else { return }
            adjustments += 1
            let height = max((requiredHeight - bottomSafeArea).rounded(.up), preferredMinHeight)
            fittedHeight = height
            selection = .height(height)
        }
    }
}

// MARK: - 工具栏适配（竖栏溢出菜单带标题 + 高优先级 + 轴向控制）

/// 在 iPhone Duo 系统竖栏中提供带标题的 `Label`（收进溢出菜单时显示清晰文案），
/// 非竖栏环境下保持纯图标与无障碍标签一致。
struct MDToolbarIconLabel: View {
    let title: String
    let systemImage: String
    @Environment(\.mdVerticalBarEdge) private var verticalBarEdge

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        if verticalBarEdge != nil {
            Label(title, systemImage: systemImage)
        } else {
            Image(systemName: systemImage)
                .accessibilityLabel(title)
        }
    }
}

extension ToolbarContent {
    @MainActor @ToolbarContentBuilder
    func mdHighVisibilityPriority() -> some ToolbarContent {
        #if os(iOS)
        if #available(iOS 27.0, *) {
            visibilityPriority(.high)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ToolbarContentBuilder
    func mdHorizontalOnlyAxis() -> some ToolbarContent {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            axisBehavior(.horizontalOnly)
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ToolbarContentBuilder
    func mdVerticalPreferredAxis() -> some ToolbarContent {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            axisBehavior(.verticalPreferred)
        } else {
            self
        }
        #else
        self
        #endif
    }
}

extension View {
    func mdObserveHinge(_ state: Binding<DuoHingeState>) -> some View {
        modifier(DuoHingeObserverModifier(state: state))
    }

    func mdVerticalBarTitleEdge() -> some View {
        modifier(MDVerticalBarTitleEdgeModifier())
    }

    func mdSheetSymmetricMargins() -> some View {
        modifier(MDSheetSymmetricMarginsModifier())
    }

    func mdVerticalBarEdgeFill() -> some View {
        modifier(MDVerticalBarEdgeFillModifier())
    }

    func mdFittingSheetDetents(preferredMinHeight: CGFloat = 340) -> some View {
        modifier(MDContentFittingSheetModifier(preferredMinHeight: preferredMinHeight))
    }

    /// 在展开内屏等宽幅容器中为表单/列表收口可读宽度，普通紧凑屏保持铺满。
    @ViewBuilder
    func mdReadableColumn(maxWidth: CGFloat = 720) -> some View {
        frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    func mdDuoVerticalCompressionAutomatic() -> some View {
        #if os(iOS) && canImport(SwiftUI, _version: 8.0.85)
        if #available(iOS 27.1, *) {
            toolbarVerticalCompressionBehavior(.automatic)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
