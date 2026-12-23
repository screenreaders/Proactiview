import Foundation
import Security

struct APIKeyStore: Sendable {
    private final class KeychainLock: @unchecked Sendable {
        let lock = NSRecursiveLock()
    }

    private static let keychainLock = KeychainLock()
    private let service: String
    private let legacyAccount = "gemini-api-key"
    private let ringAccount = "gemini-api-keys"

    private static func withKeychainLock<T>(_ operation: () throws -> T) rethrows -> T {
        keychainLock.lock.lock()
        defer { keychainLock.lock.unlock() }
        return try operation()
    }

    init(service: String = "pl.proactivelive.app") {
        self.service = service
    }

    func read() throws -> String? {
        try readAll().first
    }

    func readAll() throws -> [String] {
        try Self.withKeychainLock { try readAllUnlocked() }
    }

    func replaceAll(_ keys: [String]) throws {
        let normalized = try GeminiAPIKeyFileParser.normalize(keys)
        try Self.withKeychainLock { try replaceAllUnlocked(normalized) }
    }

    func replaceAllIfUnchanged(expected: [String], replacement: [String]) throws -> Bool {
        let expectedKeys = try Self.normalizeExpected(expected)
        let replacementKeys = try GeminiAPIKeyFileParser.normalize(replacement)
        return try Self.withKeychainLock {
            guard try readAllUnlocked() == expectedKeys else { return false }
            try replaceAllUnlocked(replacementKeys)
            return true
        }
    }

    func promoteIfUnchanged(expected: [String], acceptedKey: String) throws -> Bool {
        let expectedKeys = try Self.normalizeExpected(expected)
        let normalizedKey = try GeminiAPIKeyFileParser.normalize([acceptedKey])[0]
        return try Self.withKeychainLock {
            let current = try readAllUnlocked()
            guard current == expectedKeys, let index = current.firstIndex(of: normalizedKey) else {
                return false
            }
            guard index != 0 else { return true }
            var promoted = current
            promoted.remove(at: index)
            promoted.insert(normalizedKey, at: 0)
            try replaceAllUnlocked(promoted)
            return true
        }
    }

    private static func normalizeExpected(_ keys: [String]) throws -> [String] {
        guard !keys.isEmpty else { return [] }
        return try GeminiAPIKeyFileParser.normalize(keys)
    }

    func add(_ key: String) throws {
        let normalized = try GeminiAPIKeyFileParser.normalize([key])[0]
        try Self.withKeychainLock {
            var keys = try readAllUnlocked()
            guard !keys.contains(normalized) else { return }
            keys.append(normalized)
            try replaceAllUnlocked(keys)
        }
    }

    func promote(index: Int) throws {
        try Self.withKeychainLock {
            var keys = try readAllUnlocked()
            guard keys.indices.contains(index) else { throw KeyStoreError.indexOutOfRange }
            guard index != 0 else { return }
            let promoted = keys.remove(at: index)
            keys.insert(promoted, at: 0)
            try replaceAllUnlocked(keys)
        }
    }

    func save(_ key: String) throws {
        try replaceAll([key])
    }

    func delete() throws {
        try Self.withKeychainLock {
            var firstFailure: Error?
            for account in [ringAccount, legacyAccount] {
                do {
                    try deleteAccount(account)
                } catch {
                    if firstFailure == nil { firstFailure = error }
                }
            }
            if let firstFailure { throw firstFailure }
        }
    }

    private func readAllUnlocked() throws -> [String] {
        if let ringData = try readData(account: ringAccount) {
            guard let keys = try? JSONDecoder().decode([String].self, from: ringData) else {
                throw KeyStoreError.invalidStoredKeys
            }
            do {
                return try GeminiAPIKeyFileParser.normalize(keys)
            } catch {
                throw KeyStoreError.invalidStoredKeys
            }
        }

        guard let legacyData = try readData(account: legacyAccount) else { return [] }
        guard let legacyKey = String(data: legacyData, encoding: .utf8) else {
            throw KeyStoreError.invalidStoredKeys
        }
        let trimmed = legacyKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        do {
            return try GeminiAPIKeyFileParser.normalize([trimmed])
        } catch {
            throw KeyStoreError.invalidStoredKeys
        }
    }

    private func replaceAllUnlocked(_ keys: [String]) throws {
        let normalized = try GeminiAPIKeyFileParser.normalize(keys)
        let data = try JSONEncoder().encode(normalized)
        try writeData(data, account: ringAccount)
        try? deleteAccount(legacyAccount)
    }

    private func readData(account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeyStoreError.status(status)
        }
        return data
    }

    private func writeData(_ data: Data, account: String) throws {
        let identity: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(identity as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = identity
            attributes.forEach { item[$0.key] = $0.value }
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeyStoreError.status(addStatus) }
        } else if status != errSecSuccess {
            throw KeyStoreError.status(status)
        }
    }

    private func deleteAccount(_ account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeyStoreError.status(status)
        }
    }
}

enum KeyStoreError: LocalizedError {
    case emptyKey
    case invalidStoredKeys
    case indexOutOfRange
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .emptyKey: "Klucz API nie może być pusty."
        case .invalidStoredKeys: "Zapisany zestaw kluczy API jest nieprawidłowy."
        case .indexOutOfRange: "Nie znaleziono klucza API do ustawienia jako główny."
        case let .status(status): "Nie udało się użyć Pęku kluczy. Kod błędu: \(status)."
        }
    }
}
