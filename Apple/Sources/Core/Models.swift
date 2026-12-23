import Foundation
import VenaArchiveCore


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
    var friendlyCaptureNames: Bool?
    var captureNameDateTime: Bool?

    static func isValidAPIKey(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            vena_archive_api_key_valid(buffer.baseAddress, buffer.count) == 1
        }
    }

    init(
        apiKey: String? = nil,
        voice: String? = nil,
        language: String? = nil,
        windowsCameraId: String? = nil,
        echoProtection: Bool? = nil,
        prompts: [String: String]? = nil,
        friendlyCaptureNames: Bool? = nil,
        captureNameDateTime: Bool? = nil
    ) {
        self.apiKey = apiKey
        self.voice = voice
        self.language = language
        self.windowsCameraId = windowsCameraId
        self.echoProtection = echoProtection
        self.prompts = prompts
        self.friendlyCaptureNames = friendlyCaptureNames
        self.captureNameDateTime = captureNameDateTime
    }
}

struct PortableArchive: Codable, Equatable, Sendable {
    static let maximumBytes = 32 * 1024 * 1024

    var format: String
    var version: Int
    var settings: PortableSettings
    var conversations: [Conversation]

    func validate() throws {
        guard format == "Proactiview" else { throw ArchiveError.unsupportedFormat }
        guard version == 1 else { throw ArchiveError.unsupportedVersion(version) }
        var packedUUIDs: [UInt8] = []
        var timestamps: [Int64] = []
        for conversation in conversations {
            var uuidBytes = conversation.id.uuid
            withUnsafeBytes(of: &uuidBytes) { bytes in
                packedUUIDs.append(contentsOf: bytes)
            }
            timestamps.append(conversation.updatedAt)
        }
        let result = packedUUIDs.withUnsafeBufferPointer { uuidBuffer in
            timestamps.withUnsafeBufferPointer { timestampBuffer in
                vena_archive_validate_conversations(
                    uuidBuffer.baseAddress,
                    uuidBuffer.count,
                    timestampBuffer.baseAddress,
                    timestampBuffer.count
                )
            }
        }
        switch result {
        case Int32(VENA_ARCHIVE_VALID.rawValue):
            break
        case Int32(VENA_ARCHIVE_INVALID_CONVERSATION_ID.rawValue):
            throw ArchiveError.invalidConversationID
        case Int32(VENA_ARCHIVE_INVALID_CONVERSATION_DATE.rawValue):
            throw ArchiveError.invalidConversationDate
        case Int32(VENA_ARCHIVE_DUPLICATE_CONVERSATION_ID.rawValue):
            throw ArchiveError.duplicateConversationID
        default:
            throw ArchiveError.invalidConversationID
        }
        guard let voice = settings.voice,
              Self.isValidVoiceIdentifier(voice),
              let language = settings.language,
              language.isEmpty || Self.isSupportedLanguageCode(language),
              settings.windowsCameraId != nil,
              settings.echoProtection != nil,
              let prompts = settings.prompts,
              prompts.keys.allSatisfy({ Self.isSupportedLanguageCode($0) }) else {
            throw ArchiveError.invalidSettings
        }
        if let apiKey = settings.apiKey, !PortableSettings.isValidAPIKey(apiKey) {
            throw ArchiveError.invalidSettings
        }
    }

    private static func isSupportedLanguageCode(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            vena_archive_language_supported(buffer.baseAddress, buffer.count) == 1
        }
    }

    private static func isValidVoiceIdentifier(_ value: String) -> Bool {
        let bytes = Array(value.utf8)
        return bytes.withUnsafeBufferPointer { buffer in
            vena_archive_voice_identifier_valid(buffer.baseAddress, buffer.count) == 1
        }
    }
}

enum ArchiveError: LocalizedError, Equatable {
    case unsupportedFormat
    case unsupportedVersion(Int)
    case duplicateConversationID
    case invalidConversationID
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
        case .invalidConversationID:
            return "Archiwum Proactiview zawiera nieprawidłowy identyfikator rozmowy."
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
