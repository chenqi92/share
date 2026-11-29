import Foundation
import Security
import OSLog

#if os(macOS)
import CryptoKit
import Network
#endif

private let log = Logger(subsystem: "com.welape.meshdrop", category: "GatewayCert")

/// **Web Gateway 自签 TLS 证书** —— 生成 + 单条目持久化 + 内存拼装 `SecIdentity`。
///
/// 与 companion-bridges.md §4.3 对齐：CN=`meshdrop.local`，2 年有效期。
/// 用 P-256 (ECDSA-SHA256) — 浏览器兼容性最广，TLS 1.3 baseline。
///
/// 持久化策略：cert DER + P-256 私钥 x963 合并为单条记录存入 `KeychainStore`，
/// 启动时直接通过 `SecIdentityCreate` 在内存中构造 `SecIdentity`，不再写入 `kSecClassKey`。
///
/// **平台**：实装仅 macOS（companion-bridges.md §4.3 规定 Web Gateway 只在
/// macOS / Windows / Linux GUI 上运行）。iOS / tvOS / visionOS 调用会抛
/// `unsupportedPlatform`。
public enum GatewayCertStore {
    private static let unifiedAccount = "gateway.tls.v2"
    private static let legacyCertAccount = "gateway.cert.der"
    private static let legacyKeyAccount = "gateway.cert.key.x963"

    private struct PersistedCert: Codable {
        let commonName: String?
        let certDER: Data
        let keyX963: Data
        let expiresAt: TimeInterval?
    }

    private struct CachedEntry {
        let commonName: String
        let identity: SecIdentity
    }

    private static let cache = LockedBox<CachedEntry?>(nil)

    /// 加载已有证书；不存在或即将过期则生成新的并持久化。
    /// 返回 `SecIdentity` —— 可直接 `sec_identity_create()` 给 NWProtocolTLS.Options。
    public static func loadOrCreate(commonName: String = "meshdrop.local") throws -> SecIdentity {
        #if os(macOS)
        return try cache.withLock { cached in
            if let cached, cached.commonName == commonName {
                return cached.identity
            }

            // 1. 统一单条目命中
            switch KeychainStore.read(account: unifiedAccount) {
            case .found(let data):
                if let decoded = try? JSONDecoder().decode(PersistedCert.self, from: data),
                   (decoded.commonName == nil || decoded.commonName == commonName),
                   Self.isStillValid(expiresAt: decoded.expiresAt),
                   let identity = try? buildIdentity(certDER: decoded.certDER, keyX963: decoded.keyX963) {
                    log.info("gateway cert: loaded from store")
                    cached = CachedEntry(commonName: commonName, identity: identity)
                    return identity
                }
            case .unavailable(let status):
                log.warning("gateway cert store unavailable (\(status)); generating ephemeral cert without overwriting")
                let identity = try generateIdentity(commonName: commonName, persist: false)
                cached = CachedEntry(commonName: commonName, identity: identity)
                return identity
            case .notFound:
                break
            }

            // 2. 兼容旧版双条目迁移（gateway.cert.der + gateway.cert.key.x963）
            if commonName == "meshdrop.local" {
                switch KeychainStore.read(account: legacyCertAccount) {
                case .found(let certDER):
                    switch KeychainStore.read(account: legacyKeyAccount) {
                    case .found(let keyX963):
                        if let identity = try? buildIdentity(certDER: certDER, keyX963: keyX963) {
                            if Self.persist(commonName: commonName, certDER: certDER, keyX963: keyX963, expiresAt: nil) == errSecSuccess {
                                _ = KeychainStore.delete(account: legacyCertAccount)
                                _ = KeychainStore.delete(account: legacyKeyAccount)
                            }
                            cached = CachedEntry(commonName: commonName, identity: identity)
                            return identity
                        }
                    case .unavailable(let status):
                        log.warning("legacy gateway key unavailable (\(status)); generating ephemeral cert")
                        let identity = try generateIdentity(commonName: commonName, persist: false)
                        cached = CachedEntry(commonName: commonName, identity: identity)
                        return identity
                    case .notFound:
                        break
                    }
                case .unavailable(let status):
                    log.warning("legacy gateway cert unavailable (\(status)); generating ephemeral cert")
                    let identity = try generateIdentity(commonName: commonName, persist: false)
                    cached = CachedEntry(commonName: commonName, identity: identity)
                    return identity
                case .notFound:
                    break
                }
            }

            // 3. 生成新自签证书并持久化
            log.info("gateway cert: generating new self-signed cert (CN=\(commonName))")
            let identity = try generateIdentity(commonName: commonName, persist: true)
            cached = CachedEntry(commonName: commonName, identity: identity)
            return identity
        }
        #else
        throw CertError.unsupportedPlatform
        #endif
    }

    #if os(macOS)
    static func clearMemoryCacheForTesting() {
        cache.withLock { $0 = nil }
    }

    private static func isStillValid(expiresAt: TimeInterval?) -> Bool {
        guard let expiresAt else { return true }
        return Date().timeIntervalSince1970 + 86_400 < expiresAt
    }

    private static func generateIdentity(commonName: String, persist: Bool) throws -> SecIdentity {
        let key = P256.Signing.PrivateKey()
        let now = Date()
        let notAfter = now.addingTimeInterval(2 * 365 * 24 * 3600)
        let certDER = try SystemCertificate.make(
            key: key,
            commonName: commonName,
            notBefore: now.addingTimeInterval(-60),
            notAfter: notAfter,
            alternativeNames: [
                (0x82, Data(commonName.utf8)),
                (0x82, Data("localhost".utf8)),
                (0x87, Data([127, 0, 0, 1])),
            ],
            keyEncipherment: true
        )
        let keyX963 = key.x963Representation
        let identity = try buildIdentity(certDER: certDER, keyX963: keyX963)

        if persist {
            let status = Self.persist(
                commonName: commonName,
                certDER: certDER,
                keyX963: keyX963,
                expiresAt: notAfter.timeIntervalSince1970
            )
            if status != errSecSuccess {
                throw CertError.keychainAddFailed(status)
            }
        }
        return identity
    }

    @discardableResult
    private static func persist(commonName: String, certDER: Data, keyX963: Data, expiresAt: TimeInterval?) -> OSStatus {
        let payload = PersistedCert(
            commonName: commonName,
            certDER: certDER,
            keyX963: keyX963,
            expiresAt: expiresAt
        )
        guard let data = try? JSONEncoder().encode(payload) else {
            return errSecParam
        }
        return KeychainStore.write(account: unifiedAccount, data: data)
    }

    /// 直接在内存中将 DER 证书与 x963 私钥组合为 `SecIdentity`，不向钥匙串写入 `kSecClassKey`。
    private static func buildIdentity(certDER: Data, keyX963: Data) throws -> SecIdentity {
        guard let cert = SecCertificateCreateWithData(nil, certDER as CFData) else {
            throw CertError.secCertFailed
        }
        let keyAttrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits as String: 256,
        ]
        var keyErr: Unmanaged<CFError>?
        guard let secKey = SecKeyCreateWithData(keyX963 as CFData, keyAttrs as CFDictionary, &keyErr) else {
            throw CertError.secKeyFailed(keyErr?.takeRetainedValue())
        }
        guard let identity = SecIdentityCreate(nil, cert, secKey) else {
            throw CertError.identityCreateFailed(errSecItemNotFound)
        }
        return identity
    }
    #endif // os(macOS)

    // MARK: - 删除（reset）— 跨平台 stub（iOS 等不会触达，但保持 API 对称）

    public static func reset() {
        cache.withLock { $0 = nil }
        #if os(macOS)
        _ = KeychainStore.delete(account: unifiedAccount)
        _ = KeychainStore.delete(account: legacyCertAccount)
        _ = KeychainStore.delete(account: legacyKeyAccount)
        let q: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: Data("com.welape.meshdrop.gateway".utf8),
            kSecUseDataProtectionKeychain as String: true,
        ]
        _ = SecItemDelete(q as CFDictionary)
        #endif
    }

    // MARK: - Errors

    public enum CertError: Error {
        case notFound
        case secCertFailed
        case secKeyFailed(CFError?)
        case identityCreateFailed(OSStatus)
        case keychainAddFailed(OSStatus)
        case unsupportedPlatform
    }
}
