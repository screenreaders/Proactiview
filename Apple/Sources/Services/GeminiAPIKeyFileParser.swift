import Foundation

enum GeminiAPIKeyFileParser {
    enum ParseError: LocalizedError {
        case invalidUTF8
        case invalidJSON
        case unsupportedFormat
        case empty
        case tooManyKeys
        case duplicateKeys
        case invalidKey

        var errorDescription: String? {
            switch self {
            case .invalidUTF8: "Plik kluczy nie jest poprawnym tekstem UTF-8."
            case .invalidJSON: "Plik zawiera niepoprawny dokument JSON."
            case .unsupportedFormat: "Plik musi zawierać klucze w osobnych wierszach albo obsługiwany dokument JSON."
            case .empty: "Plik nie zawiera żadnego klucza API."
            case .tooManyKeys: "Można zapisać najwyżej 10 kluczy API."
            case .duplicateKeys: "Plik zawiera powtórzony klucz API."
            case .invalidKey: "Klucz API zawiera niedozwolone znaki albo przekracza dozwoloną długość."
            }
        }
    }

    static let maximumKeyCount = 10
    private static let maximumKeyLength = 4_096

    static func parse(_ data: Data) throws -> [String] {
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
                && !key.unicodeScalars.contains {
                    CharacterSet.whitespacesAndNewlines.contains($0)
                        || CharacterSet.controlCharacters.contains($0)
                }
        }) else {
            throw ParseError.invalidKey
        }
        guard Set(normalized).count == normalized.count else { throw ParseError.duplicateKeys }
        return normalized
    }

    private static func parseJSON(_ value: Any) throws -> [String] {
        if let values = value as? [Any] {
            guard values.allSatisfy({ $0 is String }) else { throw ParseError.unsupportedFormat }
            return try normalize(values.compactMap { $0 as? String })
        }
        guard let object = value as? [String: Any] else { throw ParseError.unsupportedFormat }
        if let values = object["apiKeys"] {
            guard let keys = values as? [Any], keys.allSatisfy({ $0 is String }) else {
                throw ParseError.unsupportedFormat
            }
            return try normalize(keys.compactMap { $0 as? String })
        }
        if let key = object["apiKey"] as? String {
            return try normalize([key])
        }
        if let settings = object["settings"] as? [String: Any],
           let key = settings["apiKey"] as? String {
            return try normalize([key])
        }
        throw ParseError.unsupportedFormat
    }
}
