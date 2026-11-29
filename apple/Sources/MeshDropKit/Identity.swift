import Foundation
import CryptoKit
import Security
import OSLog

private let identityLog = Logger(subsystem: "com.welape.meshdrop", category: "IdentityStore")

/// 设备身份：UUID + Ed25519 长期密钥。指纹 `fp` = SHA-256(pubkey) 的前 16 字节 hex。
///
/// 私钥存储遵循 [security.md](../../../protocol/security.md)：
/// iOS / macOS → Keychain (`kSecClassGenericPassword`，
/// `kSecAttrAccessibleAfterFirstUnlock`)；macOS 无签名调试构建回退到本地 `0600` 文件。
public struct Identity: Sendable {
    public let id: String              // 32 hex (UUID 去横线小写)
    public let privateKey: Curve25519.Signing.PrivateKey
    public let publicKey: Curve25519.Signing.PublicKey
    public let fingerprint: String     // 32 hex

    public init(
        id: String,
        privateKey: Curve25519.Signing.PrivateKey
    ) {
        self.id = id
        self.privateKey = privateKey
        self.publicKey = privateKey.publicKey
        self.fingerprint = Self.computeFingerprint(publicKey: privateKey.publicKey)
    }

    public static func computeFingerprint(publicKey: Curve25519.Signing.PublicKey) -> String {
        let digest = SHA256.hash(data: publicKey.rawRepresentation)
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

/// 持久化封装。单条目存储 + 进程内缓存；首次启动自动兼容旧版双条目与 UserDefaults 数据。
public enum IdentityStore {
    private static let unifiedAccount = "identity.v2"
    private static let legacyIdAccount = "identity.id"
    private static let legacyPrivateKeyAccount = "identity.privatekey"

    // 旧的 UserDefaults key（v0.1 骨架阶段用过），仅作迁移路径保留。
    private static let legacyIDKey = "meshdrop.identity.id"
    private static let legacyPrivateKeyKey = "meshdrop.identity.privatekey"

    private struct PersistedIdentity: Codable {
        let id: String
        let privateKey: Data
    }

    private static let cache = LockedBox<Identity?>(nil)

    public static func loadOrCreate() -> Identity {
        cache.withLock { cached in
            if let cached { return cached }

            // 1. 统一单条目命中（正常启动最多 1 次读取）
            switch KeychainStore.read(account: unifiedAccount) {
            case .found(let data):
                if let decoded = try? JSONDecoder().decode(PersistedIdentity.self, from: data),
                   let pk = try? Curve25519.Signing.PrivateKey(rawRepresentation: decoded.privateKey) {
                    let identity = Identity(id: decoded.id, privateKey: pk)
                    cached = identity
                    return identity
                }
            case .unavailable(let status):
                identityLog.warning("Keychain temporarily unavailable (\(status)); using session identity without overwriting")
                let ephemeral = Self.generateNewIdentity()
                cached = ephemeral
                return ephemeral
            case .notFound:
                break
            }

            // 2. 旧版双 Keychain 条目迁移（identity.id + identity.privatekey）
            switch KeychainStore.read(account: legacyIdAccount) {
            case .found(let idData):
                switch KeychainStore.read(account: legacyPrivateKeyAccount) {
                case .found(let pkData):
                    if let id = String(data: idData, encoding: .utf8),
                       let pk = try? Curve25519.Signing.PrivateKey(rawRepresentation: pkData) {
                        let identity = Identity(id: id, privateKey: pk)
                        if Self.persist(identity) == errSecSuccess {
                            _ = KeychainStore.delete(account: legacyIdAccount)
                            _ = KeychainStore.delete(account: legacyPrivateKeyAccount)
                        }
                        cached = identity
                        return identity
                    }
                case .unavailable(let status):
                    identityLog.warning("Legacy private key temporarily unavailable (\(status)); using session identity")
                    let ephemeral = Self.generateNewIdentity()
                    cached = ephemeral
                    return ephemeral
                case .notFound:
                    break
                }
            case .unavailable(let status):
                identityLog.warning("Legacy identity id temporarily unavailable (\(status)); using session identity")
                let ephemeral = Self.generateNewIdentity()
                cached = ephemeral
                return ephemeral
            case .notFound:
                break
            }

            // 3. UserDefaults 历史迁移
            let defaults = UserDefaults.standard
            if let id = defaults.string(forKey: legacyIDKey),
               let pkData = defaults.data(forKey: legacyPrivateKeyKey),
               let pk = try? Curve25519.Signing.PrivateKey(rawRepresentation: pkData) {
                let identity = Identity(id: id, privateKey: pk)
                if Self.persist(identity) == errSecSuccess {
                    defaults.removeObject(forKey: legacyIDKey)
                    defaults.removeObject(forKey: legacyPrivateKeyKey)
                }
                cached = identity
                return identity
            }

            // 4. 首次启动生成新身份
            let created = Self.generateNewIdentity()
            _ = Self.persist(created)
            cached = created
            return created
        }
    }

    public static func reset() {
        cache.withLock { cached in
            cached = nil
            _ = KeychainStore.delete(account: unifiedAccount)
            _ = KeychainStore.delete(account: legacyIdAccount)
            _ = KeychainStore.delete(account: legacyPrivateKeyAccount)
            let defaults = UserDefaults.standard
            defaults.removeObject(forKey: legacyIDKey)
            defaults.removeObject(forKey: legacyPrivateKeyKey)
        }
    }

    static func clearMemoryCacheForTesting() {
        cache.withLock { $0 = nil }
    }

    private static func generateNewIdentity() -> Identity {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let pk = Curve25519.Signing.PrivateKey()
        return Identity(id: id, privateKey: pk)
    }

    @discardableResult
    private static func persist(_ identity: Identity) -> OSStatus {
        let payload = PersistedIdentity(
            id: identity.id,
            privateKey: identity.privateKey.rawRepresentation
        )
        guard let data = try? JSONEncoder().encode(payload) else {
            return errSecParam
        }
        return KeychainStore.write(account: unifiedAccount, data: data)
    }
}

// MARK: - 跨组件共享的本地安全存储（Data Protection Keychain + macOS 无签名回退）

enum KeychainReadResult: Equatable {
    case found(Data)
    case notFound
    case unavailable(OSStatus)
}

protocol KeychainBackend: Sendable {
    func read(account: String) -> KeychainReadResult
    @discardableResult
    func write(account: String, data: Data) -> OSStatus
    @discardableResult
    func delete(account: String) -> OSStatus
}

final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<T>(_ body: (inout Value) throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

enum KeychainStore {
    private static let defaultBackend: KeychainBackend = SystemKeychainBackend()
    private static let customBackend = LockedBox<KeychainBackend?>(nil)

    static func setBackendForTesting(_ backend: KeychainBackend?) {
        customBackend.withLock { $0 = backend }
    }

    private static var active: KeychainBackend {
        customBackend.withLock { $0 ?? defaultBackend }
    }

    static func read(account: String) -> KeychainReadResult {
        active.read(account: account)
    }

    @discardableResult
    static func write(account: String, data: Data) -> OSStatus {
        active.write(account: account, data: data)
    }

    @discardableResult
    static func delete(account: String) -> OSStatus {
        active.delete(account: account)
    }
}

private final class SystemKeychainBackend: KeychainBackend {
    private static let service = "com.welape.meshdrop"

    private let isRunningTests: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }()

    private let testFallbackStore = LocalFileKeystore(
        fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("com.welape.meshdrop.xctest-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
            .appendingPathComponent("keystore.json")
    )

    private let devFallbackStore = LocalFileKeystore(fileURL: SystemKeychainBackend.defaultStoreFileURL())

    func read(account: String) -> KeychainReadResult {
        if isRunningTests {
            return testFallbackStore.read(account: account)
        }
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return .notFound }
            return .found(data)
        case errSecItemNotFound:
            return .notFound
        #if os(macOS)
        case errSecMissingEntitlement:
            // 无嵌入描述文件的本地/无签名构建（如 CODE_SIGNING_ALLOWED=NO）无法访问
            // Data Protection Keychain；回退到 0600 本地文件，避免污染传统文件钥匙串导致每次重编弹窗。
            return devFallbackStore.read(account: account)
        #endif
        default:
            return .unavailable(status)
        }
    }

    @discardableResult
    func write(account: String, data: Data) -> OSStatus {
        if isRunningTests {
            return testFallbackStore.write(account: account, data: data)
        }
        let query = baseQuery(account: account)
        var addAttrs = query
        addAttrs[kSecValueData as String] = data
        addAttrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let addStatus = SecItemAdd(addAttrs as CFDictionary, nil)
        switch addStatus {
        case errSecSuccess:
            return errSecSuccess
        case errSecDuplicateItem:
            let updateAttrs: [String: Any] = [kSecValueData as String: data]
            return SecItemUpdate(query as CFDictionary, updateAttrs as CFDictionary)
        #if os(macOS)
        case errSecMissingEntitlement:
            return devFallbackStore.write(account: account, data: data)
        #endif
        default:
            return addStatus
        }
    }

    @discardableResult
    func delete(account: String) -> OSStatus {
        if isRunningTests {
            return testFallbackStore.delete(account: account)
        }
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        #if os(macOS)
        let fallbackStatus = devFallbackStore.delete(account: account)
        if status == errSecMissingEntitlement {
            return fallbackStatus
        }
        #endif
        return status
    }

    private func baseQuery(account: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
        ]
        #if os(macOS)
        q[kSecUseDataProtectionKeychain as String] = true
        #endif
        return q
    }

    private static func defaultStoreFileURL() -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return base
            .appendingPathComponent("MeshDrop", isDirectory: true)
            .appendingPathComponent("keystore.json")
    }
}

private final class LocalFileKeystore: @unchecked Sendable {
    private let lock = NSLock()
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func read(account: String) -> KeychainReadResult {
        lock.lock()
        defer { lock.unlock() }
        let entries = loadUnlocked()
        guard let data = entries[account] else { return .notFound }
        return .found(data)
    }

    func write(account: String, data: Data) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        var entries = loadUnlocked()
        entries[account] = data
        return saveUnlocked(entries)
    }

    func delete(account: String) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        var entries = loadUnlocked()
        guard entries.removeValue(forKey: account) != nil else {
            return errSecItemNotFound
        }
        return saveUnlocked(entries)
    }

    private func loadUnlocked() -> [String: Data] {
        guard let raw = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: Data].self, from: raw) else {
            return [:]
        }
        return decoded
    }

    private func saveUnlocked(_ entries: [String: Data]) -> OSStatus {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        do {
            try fm.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let encoded = try JSONEncoder().encode(entries)
            try encoded.write(to: fileURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return errSecSuccess
        } catch {
            return errSecIO
        }
    }
}
