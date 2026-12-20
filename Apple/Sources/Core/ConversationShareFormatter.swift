import Foundation

enum ConversationShareFormatter {
    static func format(
        name: String,
        transcript: [TranscriptEntry],
        userLabel: String,
        geminiLabel: String
    ) -> String {
        let messages = transcript.map { entry in
            "\(entry.gemini ? geminiLabel : userLabel): \(entry.text)"
        }
        return ([name] + messages).joined(separator: "\n\n")
    }
}
