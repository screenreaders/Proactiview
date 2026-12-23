import Foundation

enum GeminiAPIKeyFileParser {
    enum ParseError: LocalizedError {
        case invalidUTF8
        case invalidJSON
        case unsupportedFormat
        case empty
        case tooLarge
        case tooManyKeys
        case duplicateKeys
        case invalidKey

        var errorDescription: String? {
            switch self {
            case .invalidUTF8: "Plik kluczy nie jest poprawnym tekstem UTF-8."
            case .invalidJSON: "Plik zawiera niepoprawny dokument JSON."
            case .unsupportedFormat: "Plik musi zawierać klucze w osobnych wierszach albo obsługiwany dokument JSON."
            case .empty: "Plik nie zawiera żadnego klucza API."
            case .tooLarge: "Plik z kluczami przekracza dozwolony rozmiar 64 KiB."
            case .tooManyKeys: "Można zapisać najwyżej 10 kluczy API."
            case .duplicateKeys: "Plik zawiera powtórzony klucz API."
            case .invalidKey: "Klucz API zawiera niedozwolone znaki albo przekracza dozwoloną długość."
            }
        }
    }

    static let maximumKeyCount = 10
    private static let maximumKeyLength = 4_096
    private static let maximumFileLength = 64 * 1024

    static func parse(_ data: Data) throws -> [String] {
        guard data.count <= maximumFileLength else { throw ParseError.tooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw ParseError.invalidUTF8 }
        if text.unicodeScalars.first == "\u{feff}" { text.removeFirst() }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError.empty }

        if trimmed.first == "[" || trimmed.first == "{" {
            guard let json = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) else {
                throw ParseError.invalidJSON
            }
            return try parseJSON(json)
        }

        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return try normalize(lines)
    }

    static func normalize(_ keys: [String]) throws -> [String] {
        guard !keys.isEmpty else { throw ParseError.empty }
        guard keys.count <= maximumKeyCount else { throw ParseError.tooManyKeys }

        let normalized = keys.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard normalized.allSatisfy({ key in
            !key.isEmpty
                && key.count <= maximumKeyLength
                && sharedAPIKeyIsValid(key)
        }) else {
            throw ParseError.invalidKey
        }
        guard Set(normalized).count == normalized.count else { throw ParseError.duplicateKeys }
        return normalized
    }

    private static func sharedAPIKeyIsValid(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            vena_archive_api_key_valid(buffer.baseAddress, buffer.count) == 1
        }
    }

    private static func parseJSON(_ value: Any) throws -> [String] {
        if let values = value as? [Any] {
            guard values.allSatisfy({ $0 is String }) else { throw ParseError.unsupportedFormat }
            return try normalize(values.compactMap { $0 as? String })
        }
        guard let object = value as? [String: Any] else { throw ParseError.unsupportedFormat }
        if object.keys.contains("apiKeys") {
            guard let keys = object["apiKeys"] as? [Any], keys.allSatisfy({ $0 is String }) else {
                throw ParseError.unsupportedFormat
            }
            return try normalize(keys.compactMap { $0 as? String })
        }
        if object.keys.contains("apiKey") {
            guard let key = object["apiKey"] as? String else { throw ParseError.unsupportedFormat }
            return try normalize([key])
        }
        if object.keys.contains("settings") {
            guard let settings = object["settings"] as? [String: Any],
                  settings.keys.contains("apiKey"),
                  let key = settings["apiKey"] as? String else {
                throw ParseError.unsupportedFormat
            }
            return try normalize([key])
        }
        throw ParseError.unsupportedFormat
    }
}
