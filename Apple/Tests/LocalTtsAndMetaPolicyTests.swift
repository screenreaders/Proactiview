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

    func testVoicePolicySelectsBestAvailableVoiceForConversationLanguage() {
        let voices = [
            LocalVoiceDescriptor(identifier: "en-US", language: "en-US", quality: 5),
            LocalVoiceDescriptor(identifier: "pl-basic", language: "pl-PL", quality: 1),
            LocalVoiceDescriptor(identifier: "pl-enhanced", language: "pl-PL", quality: 3)
        ]

        XCTAssertEqual(
            LocalTtsVoicePolicy.selectAvailableVoice(voices: voices, languageCode: "pl")?.identifier,
            "pl-enhanced"
        )
    }

    func testVoicePolicyReturnsNoVoiceWhenLanguageIsUnavailable() {
        let voices = [
            LocalVoiceDescriptor(identifier: "en-US", language: "en-US", quality: 5)
        ]

        XCTAssertNil(LocalTtsVoicePolicy.selectAvailableVoice(voices: voices, languageCode: "pl"))
    }

    func testPlaybackUsesLocalTtsOnlyWhenEnabledAndAVoiceIsAvailable() {
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: true, voiceAvailable: false))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldUseLocalTts(preferenceEnabled: false, voiceAvailable: true))
        XCTAssertFalse(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: true))
        XCTAssertTrue(LocalTtsPlaybackPolicy.shouldPlayGeminiAudio(localTtsActive: false))
    }

#if canImport(ProactiviewMeta)
    @MainActor
    func testMetaControllerConfigurationFailureDoesNotAccessWearablesShared() {
        var sharedAccessCount = 0
        let result = MetaWearablesControllerInitializationPolicy.resolve(
            configure: { throw NSError(domain: "configuration-test", code: 1) },
            shared: { sharedAccessCount += 1; return NSObject() }
        )

        guard case let .failure(error) = result else {
            XCTFail("configuration failure must be returned without accessing Wearables.shared")
            return
        }
        XCTAssertEqual((error as NSError).domain, "configuration-test")
        XCTAssertEqual(sharedAccessCount, 0)
    }

    @MainActor
    func testMetaControllerUsesWearablesSharedOnlyAfterSuccessfulConfiguration() {
        let marker = NSObject()
        var sharedAccessCount = 0
        let result = MetaWearablesControllerInitializationPolicy.resolve(
            configure: {},
            shared: { sharedAccessCount += 1; return marker }
        )

        guard case let .success(interface) = result else {
            XCTFail("successful configuration must access and return Wearables.shared")
            return
        }
        XCTAssertTrue(interface === marker)
        XCTAssertEqual(sharedAccessCount, 1)
    }
#endif

    func testMetaCallbackRequiresTheAppSchemeAndActionParameter() throws {
        let callback = try XCTUnwrap(URL(string: "proactiviewmeta://callback?metaWearablesAction=register"))
        let missingAction = try XCTUnwrap(URL(string: "proactiviewmeta://callback?source=other"))
        let foreignScheme = try XCTUnwrap(URL(string: "https://example.com/callback?metaWearablesAction=register"))

        XCTAssertTrue(MetaURLPolicy.shouldHandle(callback))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(missingAction))
        XCTAssertFalse(MetaURLPolicy.shouldHandle(foreignScheme))
    }
}
