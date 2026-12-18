import Foundation

struct TranscriptEntry: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var gemini: Bool
    var text: String

    init(id: UUID = UUID(), gemini: Bool, text: String) {
        self.id = id
        self.gemini = gemini
        self.text = text
    }

    private enum CodingKeys: String, CodingKey { case id, gemini, text }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        gemini = try values.decode(Bool.self, forKey: .gemini)
        text = try values.decode(String.self, forKey: .text)
    }
}

struct Conversation: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var updatedAt: Int64
    var name: String
    var favorite: Bool
    var transcript: [TranscriptEntry]

    init(
        id: UUID = UUID(),
        updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1_000),
        name: String,
        favorite: Bool = false,
        transcript: [TranscriptEntry] = []
    ) {
        self.id = id
        self.updatedAt = updatedAt
        self.name = name
        self.favorite = favorite
        self.transcript = transcript
    }
}

struct PortableSettings: Codable, Equatable, Sendable {
    var apiKey: String?
    var voice: String?
    var language: String?
    var windowsCameraId: String?
    var echoProtection: Bool?
    var prompts: [String: String]?

    init(
        apiKey: String? = nil,
        voice: String? = nil,
        language: String? = nil,
        windowsCameraId: String? = nil,
        echoProtection: Bool? = nil,
        prompts: [String: String]? = nil
    ) {
        self.apiKey = apiKey
        self.voice = voice
        self.language = language
        self.windowsCameraId = windowsCameraId
        self.echoProtection = echoProtection
        self.prompts = prompts
    }
}

struct PortableArchive: Codable, Equatable, Sendable {
    static let maximumBytes = 32 * 1024 * 1024
    private static let supportedLanguages: Set<String> = [
        "ar", "bn", "de", "en", "es", "fr", "hi", "id", "ja", "pl", "pt", "ru", "ur", "zh-Hans"
    ]
    private static let allowedAPIKeyCharacters = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-")

    var format: String
    var version: Int
    var settings: PortableSettings
    var conversations: [Conversation]

    func validate() throws {
        guard format == "Proactiview" else { throw ArchiveError.unsupportedFormat }
        guard version == 1 else { throw ArchiveError.unsupportedVersion(version) }
        guard Set(conversations.map(\.id)).count == conversations.count else {
            throw ArchiveError.duplicateConversationID
        }
        guard conversations.allSatisfy({
            (-62_135_596_800_000...253_402_300_799_999).contains($0.updatedAt)
        }) else {
            throw ArchiveError.invalidConversationDate
        }
        guard let voice = settings.voice,
              Self.isValidVoiceIdentifier(voice),
              let language = settings.language,
              language.isEmpty || Self.supportedLanguages.contains(language),
              settings.windowsCameraId != nil,
              settings.echoProtection != nil,
              let prompts = settings.prompts,
              prompts.keys.allSatisfy({ Self.supportedLanguages.contains($0) }) else {
            throw ArchiveError.invalidSettings
        }
        if let apiKey = settings.apiKey, !apiKey.isEmpty,
           !apiKey.unicodeScalars.allSatisfy({
               $0.value < 128 && Self.allowedAPIKeyCharacters.contains($0)
           }) {
            throw ArchiveError.invalidSettings
        }
    }

    private static func isValidVoiceIdentifier(_ value: String) -> Bool {
        let scalars = Array(value.unicodeScalars)
        guard value.utf16.count <= 256,
              scalars.first.map({ $0.value > 0x20 }) ?? true,
              scalars.last.map({ $0.value > 0x20 }) ?? true else {
            return false
        }
        return scalars.allSatisfy {
            $0.value > 0x1F && !((0x7F...0x9F).contains($0.value))
        }
    }
}

enum ArchiveError: LocalizedError, Equatable {
    case unsupportedFormat
    case unsupportedVersion(Int)
    case duplicateConversationID
    case invalidConversationDate
    case invalidSettings
    case archiveTooLarge

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "Wybrany plik nie jest archiwum Proactiview."
        case let .unsupportedVersion(version):
            return "Wersja archiwum Proactiview \(version) nie jest obsługiwana."
        case .duplicateConversationID:
            return "Archiwum Proactiview zawiera powtórzone identyfikatory rozmów."
        case .invalidConversationDate:
            return "Archiwum Proactiview zawiera nieprawidłową datę rozmowy."
        case .invalidSettings:
            return "Archiwum Proactiview zawiera nieprawidłowe ustawienia."
        case .archiveTooLarge:
            return "Archiwum Proactiview przekracza dozwolony rozmiar."
        }
    }
}

enum CallState: Equatable, Sendable {
    case idle
    case connecting
    case connected
    case reconnecting
    case ended
    case failed(String)

    var accessibilityDescription: String {
        switch self {
        case .idle: L("call.state_idle")
        case .connecting: L("call.state_connecting")
        case .connected: L("call.state_connected")
        case .reconnecting: L("call.state_reconnecting")
        case .ended: L("call.state_ended")
        case let .failed(message): String(format: L("call.state_failed"), message)
        }
    }
}
