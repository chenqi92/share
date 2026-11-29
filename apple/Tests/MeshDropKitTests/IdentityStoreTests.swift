import XCTest
import CryptoKit
import Security
@testable import MeshDropKit

final class IdentityStoreTests: XCTestCase {

    override func setUp() {
        super.setUp()
        KeychainStore.setBackendForTesting(nil)
        IdentityStore.reset()
    }

    override func tearDown() {
        KeychainStore.setBackendForTesting(nil)
        IdentityStore.reset()
        super.tearDown()
    }

    func testCreateThenLoadReturnsSameIdentity() {
        let a = IdentityStore.loadOrCreate()
        IdentityStore.clearMemoryCacheForTesting()
        let b = IdentityStore.loadOrCreate()
        XCTAssertEqual(a.id, b.id)
        XCTAssertEqual(a.fingerprint, b.fingerprint)
        XCTAssertEqual(a.privateKey.rawRepresentation, b.privateKey.rawRepresentation)
    }

    func testResetGeneratesNewIdentity() {
        let a = IdentityStore.loadOrCreate()
        IdentityStore.reset()
        let b = IdentityStore.loadOrCreate()
        XCTAssertNotEqual(a.id, b.id)
        XCTAssertNotEqual(a.fingerprint, b.fingerprint)
    }

    func testFingerprintFormat() {
        let id = IdentityStore.loadOrCreate()
        // 32 hex chars, all lowercase
        XCTAssertEqual(id.fingerprint.count, 32)
        XCTAssertNil(id.fingerprint.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789abcdef").inverted))
    }

    @MainActor
    func testShareEngineResetIdentityChangesFingerprint() {
        let engine = ShareEngine.shared
        let oldFP = engine.identity.fingerprint
        let oldID = engine.identity.id
        engine.resetIdentity()
        XCTAssertNotEqual(engine.identity.fingerprint, oldFP, "fp should change after reset")
        XCTAssertNotEqual(engine.identity.id, oldID, "device id should change after reset")
    }

    func testMigratesLegacyUserDefaultsIntoKeychain() {
        let pk = Curve25519.Signing.PrivateKey()
        let oldId = "abcdef1234567890abcdef1234567890"
        let defaults = UserDefaults.standard
        defaults.set(oldId, forKey: "meshdrop.identity.id")
        defaults.set(pk.rawRepresentation, forKey: "meshdrop.identity.privatekey")

        let loaded = IdentityStore.loadOrCreate()
        XCTAssertEqual(loaded.id, oldId)
        XCTAssertEqual(loaded.privateKey.rawRepresentation, pk.rawRepresentation)

        XCTAssertNil(defaults.string(forKey: "meshdrop.identity.id"))
        XCTAssertNil(defaults.data(forKey: "meshdrop.identity.privatekey"))

        IdentityStore.clearMemoryCacheForTesting()
        let again = IdentityStore.loadOrCreate()
        XCTAssertEqual(again.id, oldId)
        XCTAssertEqual(again.privateKey.rawRepresentation, pk.rawRepresentation)
    }

    func testMigratesLegacyTwoItemKeychainIntoSingleBlob() {
        let mock = MockKeychainBackend()
        let pk = Curve25519.Signing.PrivateKey()
        let legacyID = "0123456789abcdef0123456789abcdef"
        _ = mock.write(account: "identity.id", data: Data(legacyID.utf8))
        _ = mock.write(account: "identity.privatekey", data: pk.rawRepresentation)
        KeychainStore.setBackendForTesting(mock)
        IdentityStore.clearMemoryCacheForTesting()

        let migrated = IdentityStore.loadOrCreate()
        XCTAssertEqual(migrated.id, legacyID)
        XCTAssertEqual(migrated.privateKey.rawRepresentation, pk.rawRepresentation)
        XCTAssertEqual(mock.read(account: "identity.id"), .notFound)
        XCTAssertEqual(mock.read(account: "identity.privatekey"), .notFound)

        // 后续冷启动只触发 1 次单条目读取
        mock.resetCounters()
        IdentityStore.clearMemoryCacheForTesting()
        let reloaded = IdentityStore.loadOrCreate()
        XCTAssertEqual(reloaded.fingerprint, migrated.fingerprint)
        XCTAssertEqual(mock.readCount, 1)
        XCTAssertEqual(mock.writeCount, 0)
    }

    func testUnavailableKeychainDoesNotOverwritePersistedIdentity() {
        let mock = MockKeychainBackend()
        KeychainStore.setBackendForTesting(mock)
        IdentityStore.clearMemoryCacheForTesting()

        let persisted = IdentityStore.loadOrCreate()
        mock.resetCounters()
        mock.forcedUnavailableStatus = errSecUserCanceled
        IdentityStore.clearMemoryCacheForTesting()

        let sessionIdentity = IdentityStore.loadOrCreate()
        XCTAssertNotEqual(sessionIdentity.id, persisted.id)
        XCTAssertEqual(mock.writeCount, 0, "user cancel / locked keychain must not overwrite stored identity")

        mock.forcedUnavailableStatus = nil
        IdentityStore.clearMemoryCacheForTesting()
        let recovered = IdentityStore.loadOrCreate()
        XCTAssertEqual(recovered.id, persisted.id)
        XCTAssertEqual(recovered.fingerprint, persisted.fingerprint)
    }
}

final class MockKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    var forcedUnavailableStatus: OSStatus?
    private(set) var readCount = 0
    private(set) var writeCount = 0

    func resetCounters() {
        lock.lock()
        defer { lock.unlock() }
        readCount = 0
        writeCount = 0
    }

    func read(account: String) -> KeychainReadResult {
        lock.lock()
        defer { lock.unlock() }
        readCount += 1
        if let status = forcedUnavailableStatus {
            return .unavailable(status)
        }
        guard let data = items[account] else { return .notFound }
        return .found(data)
    }

    func write(account: String, data: Data) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        writeCount += 1
        items[account] = data
        return errSecSuccess
    }

    func delete(account: String) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        return items.removeValue(forKey: account) != nil ? errSecSuccess : errSecItemNotFound
    }
}
