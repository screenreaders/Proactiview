import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class ConversationShareFormatterTests: XCTestCase {
    func testFormatsEveryTranscriptEntryInOriginalOrder() {
        let transcript = [
            TranscriptEntry(gemini: false, text: "Describe this sign."),
            TranscriptEntry(gemini: true, text: "It says Entrance."),
            TranscriptEntry(gemini: false, text: "Read the smaller line too.")
        ]

        let result = ConversationShareFormatter.format(
            name: "Station entrance",
            transcript: transcript,
            userLabel: "You",
            geminiLabel: "Gemini"
        )

        XCTAssertEqual(
            result,
            "Station entrance\n\nYou: Describe this sign.\n\nGemini: It says Entrance.\n\nYou: Read the smaller line too."
        )
    }

    func testEmptyTranscriptKeepsTheConversationName() {
        let result = ConversationShareFormatter.format(
            name: "Untitled conversation",
            transcript: [],
            userLabel: "You",
            geminiLabel: "Gemini"
        )

        XCTAssertEqual(result, "Untitled conversation")
    }
}
