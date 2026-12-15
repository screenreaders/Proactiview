import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#else
@testable import Proactiview
#endif

final class LocalTtsAndMetaPolicyTests: XCTestCase {
    func testChunkerEmitsCompleteSentenceAndFlushesOnlyRemainingTextAtTurnEnd() {
        var chunker = TranscriptTextChunker()

        XCTAssertEqual(chunker.append("Cześć. Dalej"), ["Cześć."])
        XCTAssertEqual(chunker.finishTurn(), ["Dalej"])
        XCTAssertTrue(chunker.finishTurn().isEmpty)
    }

    func testChunkerSplitsLongTranscriptAtWordBoundaryWithoutLosingText() {
        var chunker = TranscriptTextChunker()
        let text = String(repeating: "słowo ", count: 30).trimmingCharacters(in: .whitespaces)

        var chunks = chunker.append(text)
        chunks += chunker.finishTurn()

        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { !$0.isEmpty })
        XCTAssertEqual(chunks.joined(separator: " "), text)
    }

    func testChunkerDiscardsPartialAnswerOnInterruption() {
        var chunker = TranscriptTextChunker()

        XCTAssertTrue(chunker.append("nieukończona odpowiedź").isEmpty)
        chunker.clear()
        XCTAssertEqual(chunker.append("nowa odpowiedź."), ["nowa odpowiedź."])
    }

    func testVoicePolicySelectsOfflineVoiceForConversationLanguage() {
        let voices = [
            LocalVoiceDescriptor(identifier: "pl-online", language: "pl-PL", requiresNetwork: true, quality: 5),
            LocalVoiceDescriptor(identifier: "en-offline", language: "en-US", requiresNetwork: false, quality: 5),
            LocalVoiceDescriptor(identifier: "pl-basic", language: "pl-PL", requiresNetwork: false, quality: 1),
            LocalVoiceDescriptor(identifier: "pl-enhanced", language: "pl-PL", requiresNetwork: false, quality: 3)
        ]

        XCTAssertEqual(
            LocalTtsVoicePolicy.selectOfflineVoice(voices: voices, languageCode: "pl")?.identifier,
            "pl-enhanced"
        )
    }

    func testVoicePolicyReturnsNoVoiceInsteadOfUsingNetworkOrAnotherLanguage() {
        let voices = [
            LocalVoiceDescriptor(identifier: "pl-online", language: "pl-PL", requiresNetwork: true, quality: 5),
            LocalVoiceDescriptor(identifier: "en-offline", language: "en-US", requiresNetwork: false, quality: 5)
        ]

        XCTAssertNil(LocalTtsVoicePolicy.selectOfflineVoice(voices: voices, languageCode: "pl"))
    }

    func testPlaybackUsesLocalTtsOnlyWhenEnabledAndAnOfflineVoiceExists() {
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: false))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: false, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: true))
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: false))
    }

    func testMetaCallbackRequiresTheAppSchemeAndActionParameter() throws {
        let callback = try XCTUnwrap(URL(string: "proactiviewmeta://callback?metaWearablesAction=register"))
        let missingAction = try XCTUnwrap(URL(string: "proactiviewmeta://callback?source=other"))
        let foreignScheme = try XCTUnwrap(URL(string: "https://example.com/callback?metaWearablesAction=register"))

        XCTAssertTrue(MetaURLPolicy.shouldHandle(callback))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(missingAction))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(foreignScheme))
    }
}
