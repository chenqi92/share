import CoreGraphics
import Foundation

/// iPhone Duo 折叠形态下的折痕方向。
public enum DuoFoldAxis: Equatable, Sendable {
    /// 书本半折（竖向折痕把画面分为左右两半）。
    case vertical
    /// 桌面半折（横向折痕把画面分为上下两半）。
    case horizontal
}

/// 跨折叠 / 展开姿态共享的纯布局与导航策略（与 SwiftUI / UIKit 解耦，便于单元测试）。
public enum DuoLayoutPolicy {
    /// 发现页主布局模式。
    public enum DiscoverArrangement: Equatable, Sendable {
        /// 常规竖排（普通 iPhone、iPhone Duo 外屏竖握）。
        case stacked
        /// 宽屏左右并排（iPhone Duo 外屏横握或书本半折）。
        case sideBySide
        /// 桌面半折上下分屏（上屏雷达，下屏快捷栏与设备列表）。
        case tabletop(foldY: CGFloat, foldHeight: CGFloat)
    }

    /// 根据活动分割区（`ReservedRegion.Kind.division`）判断当前折痕方向及最显著的折痕矩形。
    public static func primaryDivision(
        from divisions: [CGRect],
        in containerSize: CGSize
    ) -> (axis: DuoFoldAxis, rect: CGRect)? {
        guard containerSize.width > 0, containerSize.height > 0 else { return nil }
        let valid = divisions.filter { $0.width > 0 && $0.height > 0 }
        guard let best = valid.max(by: { ($0.width * $0.height) < ($1.width * $1.height) }) else {
            return nil
        }
        let axis: DuoFoldAxis = best.width >= best.height ? .horizontal : .vertical
        return (axis, best)
    }

    /// 计算发现页在给定容器尺寸、竖栏与折痕下的最佳布局模式。
    public static func discoverArrangement(
        containerSize: CGSize,
        divisions: [CGRect] = []
    ) -> DiscoverArrangement {
        if let division = primaryDivision(from: divisions, in: containerSize) {
            switch division.axis {
            case .horizontal:
                let topSpace = division.rect.minY
                let bottomSpace = containerSize.height - division.rect.maxY
                if topSpace >= 160 && bottomSpace >= 160 {
                    return .tabletop(foldY: division.rect.minY, foldHeight: division.rect.height)
                }
            case .vertical:
                if containerSize.width >= 480 {
                    return .sideBySide
                }
            }
        }
        if containerSize.width >= 500 && containerSize.height < 560 {
            return .sideBySide
        }
        return .stacked
    }

    /// 发现页雷达直径：保证外屏竖握留出下方设备卡、外屏横握不撑破高度、大屏保持舒展。
    public static func discoverRadarDiameter(
        containerSize: CGSize,
        hasVerticalBar: Bool,
        arrangement: DiscoverArrangement
    ) -> CGFloat {
        guard containerSize.width > 0, containerSize.height > 0 else { return 256 }
        switch arrangement {
        case .sideBySide:
            let byWidth = containerSize.width * 0.42
            let byHeight = containerSize.height - 96
            return clamp(min(byWidth, byHeight), min: 176, max: 268)
        case .tabletop(let foldY, _):
            let byTop = foldY - 64
            let byWidth = containerSize.width - 72
            return clamp(min(byTop, byWidth), min: 164, max: 268)
        case .stacked:
            let horizontalBudget = containerSize.width - 56
            let heightRatio: CGFloat = hasVerticalBar ? 0.37 : 0.35
            let byHeight = containerSize.height * heightRatio
            let cap: CGFloat = hasVerticalBar ? 256 : 288
            return clamp(min(horizontalBudget, byHeight), min: 196, max: cap)
        }
    }

    /// 展开内屏 / iPad 侧栏中的雷达直径，避免窄侧栏裁切。
    public static func sidebarRadarDiameter(sidebarWidth: CGFloat) -> CGFloat {
        guard sidebarWidth > 0 else { return 224 }
        return clamp(sidebarWidth - 44, min: 164, max: 244)
    }

    /// 聊天页表情抽屉高度：外屏横握与矮屏下收紧，确保消息流仍可阅读。
    public static func emojiDrawerHeight(
        containerHeight: CGFloat,
        isVerticallyCompact: Bool
    ) -> CGFloat {
        if isVerticallyCompact || (containerHeight > 0 && containerHeight < 520) {
            return clamp(containerHeight > 0 ? containerHeight * 0.40 : 172, min: 156, max: 192)
        }
        if containerHeight > 0 && containerHeight < 700 {
            return 236
        }
        return 272
    }

    /// 聊天富媒体卡片宽度：外屏紧凑不挤出气泡，展开内屏适度放宽。
    public static func richFileBubbleWidth(
        isRegularWidth: Bool,
        isCompactCard: Bool
    ) -> CGFloat {
        if isRegularWidth {
            return isCompactCard ? 280 : 308
        }
        return isCompactCard ? 232 : 248
    }

    /// 判断底部弹窗在竖栏模式下是否完全避开了竖排状态栏 / 前置摄像头遮挡区。
    public static func isSheetClearOfOcclusions(
        _ occlusions: [CGRect],
        sheetHeight: CGFloat
    ) -> Bool {
        guard sheetHeight > 0 else { return false }
        return occlusions.allSatisfy { rect in
            rect.maxY <= 0 || rect.minY >= sheetHeight
        }
    }

    /// 展开态 NavigationSplitView 侧栏理想宽度：iPhone Duo 内屏竖握（669pt）收紧以保留聊天主栏。
    public static func splitSidebarIdealWidth(containerWidth: CGFloat) -> CGFloat {
        if containerWidth > 0 && containerWidth < 760 {
            return 276
        }
        if containerWidth >= 1024 {
            return 340
        }
        return 316
    }

    /// iPhone Duo 内屏竖握（669pt）等较窄常规宽度下，系统 SplitView 侧栏会以浮层盖住详情栏；
    /// 此时应默认收起侧栏（`.detailOnly`），横屏展开（>= 760pt）恢复双栏常驻（`.all`）。
    public static func shouldAutoCollapseSplitSidebar(containerWidth: CGFloat) -> Bool {
        containerWidth > 0 && containerWidth < 760
    }

    /// 雷达上节点与圆心的最小归一化半径，避免头像胶囊与中心图标重叠。
    public static func radarNormalizedDistance(_ rawDist: Double, diameter: CGFloat) -> Double {
        let clampedRaw = min(1.0, max(0.0, rawDist))
        let maxR = max(1, Double(diameter / 2 - 32))
        let centerClearance = Double(min(56, max(40, diameter * 0.20)) / 2 + 28)
        let minNorm = min(0.72, centerClearance / maxR)
        return minNorm + clampedRaw * (0.94 - minNorm)
    }

    private static func clamp(_ value: CGFloat, min low: CGFloat, max high: CGFloat) -> CGFloat {
        Swift.min(high, Swift.max(low, value))
    }
}

/// 折叠（紧凑 Tab）与展开（双栏 SplitView）之间的统一路由映射。
public enum DuoNavigationSection: String, Hashable, Sendable {
    case discover
    case chats
    case transfers
    case clipboard
    case history
    case trust
    case settings
    case me
}

public enum DuoNavigationMapper {
    public struct CompactSnapshot: Equatable, Sendable {
        public var tab: DuoNavigationSection
        public var activeChatConversationID: String?
        public var modalSection: DuoNavigationSection?

        public init(
            tab: DuoNavigationSection,
            activeChatConversationID: String? = nil,
            modalSection: DuoNavigationSection? = nil
        ) {
            self.tab = tab
            self.activeChatConversationID = activeChatConversationID
            self.modalSection = modalSection
        }
    }

    /// 从折叠外屏（compact）展开到内屏（regular）时，计算应落到的 SplitView 分区。
    public static func regularSection(from compact: CompactSnapshot) -> DuoNavigationSection {
        if let modal = compact.modalSection {
            switch modal {
            case .settings, .history, .trust, .clipboard:
                return modal
            default:
                break
            }
        }
        switch compact.tab {
        case .transfers:
            return .transfers
        case .clipboard:
            return .clipboard
        case .me:
            return .me
        case .discover, .chats:
            return .chats
        case .history, .trust, .settings:
            return compact.tab
        }
    }

    /// 从展开内屏（regular）折回外屏（compact）时，恢复对应的 Tab、聊天堆栈与二级面板。
    public static func compactSnapshot(
        from regularSection: DuoNavigationSection,
        selectedConversationID: String?,
        shouldRestoreChatDetail: Bool
    ) -> CompactSnapshot {
        switch regularSection {
        case .chats:
            if shouldRestoreChatDetail, let convID = selectedConversationID, !convID.isEmpty {
                return CompactSnapshot(tab: .chats, activeChatConversationID: convID)
            }
            return CompactSnapshot(tab: .discover)
        case .discover:
            return CompactSnapshot(tab: .discover)
        case .transfers:
            return CompactSnapshot(tab: .transfers)
        case .clipboard:
            return CompactSnapshot(tab: .chats, modalSection: .clipboard)
        case .history:
            return CompactSnapshot(tab: .me, modalSection: .history)
        case .trust:
            return CompactSnapshot(tab: .me, modalSection: .trust)
        case .settings:
            return CompactSnapshot(tab: .me, modalSection: .settings)
        case .me:
            return CompactSnapshot(tab: .me)
        }
    }
}
