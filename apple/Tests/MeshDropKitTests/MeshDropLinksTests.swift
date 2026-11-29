import XCTest
@testable import MeshDropKit

final class MeshDropLinksTests: XCTestCase {
    func testLocalizedSlugsMatchPalveniRoutes() {
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["zh-Hans-CN"]), "zh-Hans")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["zh-CN"]), "zh-Hans")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["zh-Hant-TW"]), "zh-Hant")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["zh-HK"]), "zh-Hant")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["en-US"]), "en")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["ja-JP"]), "ja")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["ko-KR"]), "ko")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["fr-FR"]), "fr")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["de-DE"]), "de")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["es-ES"]), "es-MX")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["es-MX"]), "es-MX")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: ["it-IT"]), "en")
        XCTAssertEqual(MeshDropLinks.localeSlug(for: []), "en")
    }

    func testResolvedURLsPointToPalveni() {
        XCTAssertEqual(
            MeshDropLinks.websiteURL(for: ["zh-Hans"]).absoluteString,
            "https://palveni.com/zh-Hans/tools/meshdrop"
        )
        XCTAssertEqual(
            MeshDropLinks.supportURL(for: ["es-ES"]).absoluteString,
            "https://palveni.com/es-MX/tools/meshdrop/support"
        )
        XCTAssertEqual(
            MeshDropLinks.privacyPolicyURL(for: ["ja"]).absoluteString,
            "https://palveni.com/ja/tools/meshdrop/privacy"
        )
    }
}
