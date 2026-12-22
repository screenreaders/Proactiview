import Security
import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class APIKeyStoreTests: XCTestCase {
    func testReplaceAllPromoteAndDeleteUseKeychainRing() throws {
        let service = "pl.proactivelive.app.tests.\(UUID().uuidString)"
        let store = APIKeyStore(service: service)
        defer { try? store.delete() }

        try store.replaceAll(["synthetic_key_one", "synthetic_key_two"])
        XCTAssertEqual(try store.readAll(), ["synthetic_key_one", "synthetic_key_two"])

        try store.promote(index: 1)
        XCTAssertEqual(try store.readAll(), ["synthetic_key_two", "synthetic_key_one"])

        try store.delete()
        XCTAssertEqual(try store.readAll(), [])
    }

    func testLegacySingleKeyRemainsReadableAndCanBeExtended() throws {
        let service = "pl.proactivelive.app.tests.\(UUID().uuidString)"
        let legacyKey = "synthetic_legacy_key"
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "gemini-api-key"
        ]
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "gemini-api-key",
            kSecValueData as String: Data(legacyKey.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemDelete(identity as CFDictionary)
        XCTAssertEqual(SecItemAdd(item as CFDictionary, nil), errSecSuccess)

        let store = APIKeyStore(service: service)
        defer { try? store.delete() }
        XCTAssertEqual(try store.readAll(), [legacyKey])

        try store.add("synthetic_second_key")
        XCTAssertEqual(try store.readAll(), [legacyKey, "synthetic_second_key"])
    }

    func testInvalidReplacementDoesNotOverwriteExistingKeychainRing() throws {
        let service = "pl.proactivelive.app.tests.\(UUID().uuidString)"
        let store = APIKeyStore(service: service)
        defer { try? store.delete() }
        try store.replaceAll(["synthetic_key_one"])

        XCTAssertThrowsError(try store.replaceAll(["synthetic_key_one", "synthetic_key_one"]))
        XCTAssertEqual(try store.readAll(), ["synthetic_key_one"])
    }
}
