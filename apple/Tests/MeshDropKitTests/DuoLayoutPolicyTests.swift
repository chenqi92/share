import CoreGraphics
import XCTest
@testable import MeshDropKit

final class DuoLayoutPolicyTests: XCTestCase {

    func testDiscoverArrangementAdaptsToDuoPostures() {
        // iPhone Duo outer display portrait (usable area beside vertical bar ~382 x 678)
        XCTAssertEqual(
            DuoLayoutPolicy.discoverArrangement(containerSize: CGSize(width: 382, height: 678)),
            .stacked
        )

        // iPhone Duo outer display landscape (usable ~594 x 466)
        XCTAssertEqual(
            DuoLayoutPolicy.discoverArrangement(containerSize: CGSize(width: 594, height: 466)),
            .sideBySide
        )

        // Tabletop half-fold with horizontal division crease across middle
        let horizontalCrease = CGRect(x: 0, y: 310, width: 669, height: 18)
        XCTAssertEqual(
            DuoLayoutPolicy.discoverArrangement(
                containerSize: CGSize(width: 669, height: 669),
                divisions: [horizontalCrease]
            ),
            .tabletop(foldY: 310, foldHeight: 18)
        )

        // Book half-fold with vertical division crease
        let verticalCrease = CGRect(x: 466, y: 0, width: 18, height: 669)
        XCTAssertEqual(
            DuoLayoutPolicy.discoverArrangement(
                containerSize: CGSize(width: 951, height: 669),
                divisions: [verticalCrease]
            ),
            .sideBySide
        )
    }

    func testRadarSizingAndCenterClearance() {
        // Duo outer portrait keeps radar compact enough so device list stays visible
        let outerPortrait = DuoLayoutPolicy.discoverRadarDiameter(
            containerSize: CGSize(width: 382, height: 678),
            hasVerticalBar: true,
            arrangement: .stacked
        )
        XCTAssertGreaterThanOrEqual(outerPortrait, 196)
        XCTAssertLessThanOrEqual(outerPortrait, 256)

        // Duo outer landscape fits comfortably inside 466pt height
        let outerLandscape = DuoLayoutPolicy.discoverRadarDiameter(
            containerSize: CGSize(width: 594, height: 466),
            hasVerticalBar: true,
            arrangement: .sideBySide
        )
        XCTAssertGreaterThanOrEqual(outerLandscape, 176)
        XCTAssertLessThanOrEqual(outerLandscape, 268)

        // Narrow sidebar radar never exceeds sidebar width minus padding
        let narrowSidebar = DuoLayoutPolicy.sidebarRadarDiameter(sidebarWidth: 248)
        XCTAssertLessThanOrEqual(narrowSidebar, 204)
        XCTAssertGreaterThanOrEqual(narrowSidebar, 164)

        // Device dots remain clear of center hub even when rawDist is 0
        for diameter in [CGFloat(180), 240, 288] {
            let norm = DuoLayoutPolicy.radarNormalizedDistance(0.0, diameter: diameter)
            let maxR = Double(diameter / 2 - 32)
            let centerHalf = Double(min(56, max(40, diameter * 0.20)) / 2)
            XCTAssertGreaterThan(norm * maxR, centerHalf + 18)
        }
    }

    func testEmojiDrawerAndRichBubbleSizing() {
        let landscapeHeight = DuoLayoutPolicy.emojiDrawerHeight(
            containerHeight: 466,
            isVerticallyCompact: true
        )
        XCTAssertLessThanOrEqual(landscapeHeight, 192)
        XCTAssertGreaterThanOrEqual(landscapeHeight, 156)

        let outerPortraitHeight = DuoLayoutPolicy.emojiDrawerHeight(
            containerHeight: 678,
            isVerticallyCompact: false
        )
        XCTAssertEqual(outerPortraitHeight, 236)

        let tallPhoneHeight = DuoLayoutPolicy.emojiDrawerHeight(
            containerHeight: 852,
            isVerticallyCompact: false
        )
        XCTAssertEqual(tallPhoneHeight, 272)

        XCTAssertGreaterThan(
            DuoLayoutPolicy.richFileBubbleWidth(isRegularWidth: true, isCompactCard: false),
            DuoLayoutPolicy.richFileBubbleWidth(isRegularWidth: false, isCompactCard: false)
        )
    }

    func testSheetOcclusionClearanceAndSplitSidebarWidth() {
        // Occlusion sits above the sheet (negative maxY in sheet's local coordinates)
        let aboveSheet = CGRect(x: 380, y: -120, width: 84, height: 110)
        XCTAssertTrue(DuoLayoutPolicy.isSheetClearOfOcclusions([aboveSheet], sheetHeight: 480))

        // Occlusion overlaps top-trailing corner of full-height sheet
        let overlapping = CGRect(x: 380, y: 12, width: 84, height: 120)
        XCTAssertFalse(DuoLayoutPolicy.isSheetClearOfOcclusions([overlapping], sheetHeight: 640))

        // Inner portrait (669pt) uses tighter sidebar and auto-collapses overlay sidebar
        XCTAssertTrue(DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: 669))
        XCTAssertFalse(DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: 951))
        XCTAssertFalse(DuoLayoutPolicy.shouldAutoCollapseSplitSidebar(containerWidth: 1194))
        XCTAssertLessThan(
            DuoLayoutPolicy.splitSidebarIdealWidth(containerWidth: 669),
            DuoLayoutPolicy.splitSidebarIdealWidth(containerWidth: 951)
        )
        XCTAssertLessThan(
            DuoLayoutPolicy.splitSidebarIdealWidth(containerWidth: 951),
            DuoLayoutPolicy.splitSidebarIdealWidth(containerWidth: 1194)
        )
    }

    func testNavigationMapperRoundTripsAcrossFoldAndUnfold() {
        // Unfolding while viewing modal Settings routes straight to split-view Settings
        XCTAssertEqual(
            DuoNavigationMapper.regularSection(
                from: .init(tab: .me, modalSection: .settings)
            ),
            .settings
        )

        // Unfolding while on Transfers stays on Transfers
        XCTAssertEqual(
            DuoNavigationMapper.regularSection(from: .init(tab: .transfers)),
            .transfers
        )

        // Unfolding from Me stays on Me
        XCTAssertEqual(
            DuoNavigationMapper.regularSection(from: .init(tab: .me)),
            .me
        )

        // Folding closed while actively chatting restores exact ChatDetailScreen stack
        let foldedChat = DuoNavigationMapper.compactSnapshot(
            from: .chats,
            selectedConversationID: "peer-conv-123",
            shouldRestoreChatDetail: true
        )
        XCTAssertEqual(foldedChat.tab, .chats)
        XCTAssertEqual(foldedChat.activeChatConversationID, "peer-conv-123")
        XCTAssertNil(foldedChat.modalSection)

        // Folding closed while browsing Discover/chat without explicit conversation returns to Discover
        let foldedDiscover = DuoNavigationMapper.compactSnapshot(
            from: .chats,
            selectedConversationID: "peer-conv-123",
            shouldRestoreChatDetail: false
        )
        XCTAssertEqual(foldedDiscover.tab, .discover)
        XCTAssertNil(foldedDiscover.activeChatConversationID)

        // Folding closed from split-view History restores Me + History modal
        let foldedHistory = DuoNavigationMapper.compactSnapshot(
            from: .history,
            selectedConversationID: nil,
            shouldRestoreChatDetail: false
        )
        XCTAssertEqual(foldedHistory.tab, .me)
        XCTAssertEqual(foldedHistory.modalSection, .history)
    }
}
