import Foundation

/// MeshDrop 官网、技术支持与隐私政策链接（统一指向 palveni.com 并匹配应用语言）。
public enum MeshDropLinks {
    public static let baseURLString = "https://palveni.com"

    public static func localeSlug(for preferredLanguages: [String]? = nil) -> String {
        for raw in preferredLanguages ?? preferredLanguageTags() {
            let tag = raw.lowercased().replacingOccurrences(of: "_", with: "-")
            if tag.hasPrefix("zh-hant") || tag.hasPrefix("zh-tw") || tag.hasPrefix("zh-hk") || tag.hasPrefix("zh-mo") {
                return "zh-Hant"
            }
            if tag.hasPrefix("zh") {
                return "zh-Hans"
            }
            if tag.hasPrefix("ja") {
                return "ja"
            }
            if tag.hasPrefix("ko") {
                return "ko"
            }
            if tag.hasPrefix("fr") {
                return "fr"
            }
            if tag.hasPrefix("de") {
                return "de"
            }
            if tag.hasPrefix("es") {
                return "es-MX"
            }
            if tag.hasPrefix("en") {
                return "en"
            }
        }
        return "en"
    }

    public static func websiteURL(for preferredLanguages: [String]? = nil) -> URL {
        URL(string: "\(baseURLString)/\(localeSlug(for: preferredLanguages))/tools/meshdrop")!
    }

    public static func supportURL(for preferredLanguages: [String]? = nil) -> URL {
        URL(string: "\(baseURLString)/\(localeSlug(for: preferredLanguages))/tools/meshdrop/support")!
    }

    public static func privacyPolicyURL(for preferredLanguages: [String]? = nil) -> URL {
        URL(string: "\(baseURLString)/\(localeSlug(for: preferredLanguages))/tools/meshdrop/privacy")!
    }

    public static var websiteURL: URL { websiteURL() }
    public static var supportURL: URL { supportURL() }
    public static var privacyPolicyURL: URL { privacyPolicyURL() }

    private static func preferredLanguageTags() -> [String] {
        let bundleLocs = Bundle.main.preferredLocalizations
        return bundleLocs.isEmpty ? Locale.preferredLanguages : bundleLocs + Locale.preferredLanguages
    }
}
