import Foundation

struct LocalVoiceDescriptor: Equatable, Sendable {
    let identifier: String
    let language: String
    let requiresNetwork: Bool
    let quality: Int
}

struct TranscriptTextChunker {
    private static let maximumPendingCharacters = 100
    private static let minimumSplitCharacters = 40
    private var pending = ""

    mutating func append(_ fragment: String) -> [String] {
        guard !fragment.isEmpty else { return [] }
        pending.append(fragment)
        return drain(finishing: false)
    }

    mutating func finishTurn() -> [String] {
        drain(finishing: true)
    }

    mutating func clear() {
        pending.removeAll(keepingCapacity: true)
    }

    private mutating func drain(finishing: Bool) -> [String] {
        var ready: [String] = []
        while !pending.isEmpty {
            if let boundary = sentenceBoundary() {
                var end = pending.index(after: boundary)
                while end < pending.endIndex, pending[end].isWhitespace {
                    end = pending.index(after: end)
                }
                emit(through: end, into: &ready)
                continue
            }

            if pending.count > Self.maximumPendingCharacters,
               let split = lastWhitespace(atOrBefore: Self.maximumPendingCharacters),
               pending.distance(from: pending.startIndex, to: split) >= Self.minimumSplitCharacters {
                emit(through: split, into: &ready)
                continue
            }

            if finishing {
                emit(through: pending.endIndex, into: &ready)
            }
            break
        }
        return ready
    }

    private func sentenceBoundary() -> String.Index? {
        pending.firstIndex { character in
            character == "\n" || character == "." || character == "?" || character == "!"
                || character == "。" || character == "？" || character == "！"
                || character == "؟" || character == "؛"
        }
    }

    private func lastWhitespace(atOrBefore characterLimit: Int) -> String.Index? {
        let limit = pending.index(pending.startIndex, offsetBy: min(characterLimit, pending.count))
        var index = limit
        while index > pending.startIndex {
            index = pending.index(before: index)
            if pending[index].isWhitespace { return index }
        }
        return nil
    }

    private mutating func emit(through end: String.Index, into output: inout [String]) {
        let value = String(pending[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty { output.append(value) }
        pending.removeSubrange(..<end)
        pending = pending.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum LocalTtsVoicePolicy {
    static func selectOfflineVoice(
        voices: [LocalVoiceDescriptor],
        languageCode: String
    ) -> LocalVoiceDescriptor? {
        let requestedLocale = normalizedLocale(languageCode)
        let requestedLanguage = Locale(identifier: languageCode).language.languageCode?.identifier
            ?? languageCode.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
            ?? ""
        guard !requestedLanguage.isEmpty else { return nil }

        return voices
            .filter { voice in
                guard !voice.requiresNetwork else { return false }
                let candidateLanguage = Locale(identifier: voice.language).language.languageCode?.identifier
                    ?? voice.language.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
                    ?? ""
                return candidateLanguage.caseInsensitiveCompare(requestedLanguage) == .orderedSame
            }
            .sorted { left, right in
                let leftExact = normalizedLocale(left.language) == requestedLocale
                let rightExact = normalizedLocale(right.language) == requestedLocale
                if leftExact != rightExact { return leftExact }
                if left.quality != right.quality { return left.quality > right.quality }
                return left.identifier < right.identifier
            }
            .first
    }

    private static func normalizedLocale(_ value: String) -> String {
        Locale(identifier: value).identifier
            .replacingOccurrences(of: "-", with: "_")
            .lowercased()
    }
}

enum LocalTtsPlaybackPolicy {
    static func shouldUseLocalTts(preferenceEnabled: Bool, voiceAvailable: Bool) -> Bool {
        preferenceEnabled && voiceAvailable
    }

    static func shouldPlayGeminiAudio(localTtsActive: Bool) -> Bool {
        !localTtsActive
    }
}

enum MetaURLPolicy {
    static func shouldHandle(_ url: URL) -> Bool {
        guard url.scheme?.caseInsensitiveCompare("proactiviewmeta") == .orderedSame,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        return components.queryItems?.contains {
            $0.name == "metaWearablesAction" && !($0.value ?? "").isEmpty
        } == true
    }
}
