import Foundation
import Security

struct APIKeyStore: Sendable {
    private let service: String
    private let legacyAccount = "gemini-api-key"
    private let ringAccount = "gemini-api-keys"

    init(service: String = "pl.proactivelive.app") {
        self.service = service
    }

    func read() throws -> String? {
        try readAll().first
    }

    func readAll() throws -> [String] {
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

    func replaceAll(_ keys: [String]) throws {
        let normalized = try GeminiAPIKeyFileParser.normalize(keys)
        let data = try JSONEncoder().encode(normalized)
        try writeData(data, account: ringAccount)
        try? deleteAccount(legacyAccount)
    }

    func add(_ key: String) throws {
        let normalized = try GeminiAPIKeyFileParser.normalize([key])[0]
        var keys = try readAll()
        guard !keys.contains(normalized) else { return }
        keys.append(normalized)
        try replaceAll(keys)
    }

    func promote(index: Int) throws {
        var keys = try readAll()
        guard keys.indices.contains(index) else { throw KeyStoreError.indexOutOfRange }
        guard index != 0 else { return }
        let promoted = keys.remove(at: index)
        keys.insert(promoted, at: 0)
        try replaceAll(keys)
    }

    func save(_ key: String) throws {
        try replaceAll([key])
    }

    func delete() throws {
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
