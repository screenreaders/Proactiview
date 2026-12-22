import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class GeminiLiveTextMessageTests: XCTestCase {
    func testSetupMessageOmitsSystemInstructionWhenDisabledEvenWithAdditions() throws {
        let configuration = GeminiLiveConfiguration(
            instruction: "",
            voiceName: "Kore",
            history: [],
            videoEnabled: false,
            lightControlEnabled: false,
            screenSharingAvailable: false,
            photoCaptureAvailable: false
        )
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: configuration.setupMessage()) as? [String: Any])
        let setup = try XCTUnwrap(object["setup"] as? [String: Any])
        XCTAssertNil(setup["systemInstruction"])
    }

    func testSetupMessageIncludesSystemInstructionWhenPresent() throws {
        let configuration = GeminiLiveConfiguration(
            instruction: "Custom instruction",
            voiceName: "Kore",
            history: [],
            videoEnabled: false,
            lightControlEnabled: false,
            screenSharingAvailable: false,
            photoCaptureAvailable: false
        )
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: configuration.setupMessage()) as? [String: Any])
        let setup = try XCTUnwrap(object["setup"] as? [String: Any])
        XCTAssertNotNil(setup["systemInstruction"])
    }

    func testTextTurnSerializesAsCompletedGeminiUserMessage() throws {
        let sourceText = "Check the sign beside the entrance."
        let data = try GeminiLiveConfiguration.textTurnMessage(sourceText)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let clientContent = try XCTUnwrap(payload["clientContent"] as? [String: Any])
        let turns = try XCTUnwrap(clientContent["turns"] as? [[String: Any]])
        let turn = try XCTUnwrap(turns.first)
        let parts = try XCTUnwrap(turn["parts"] as? [[String: Any]])

        XCTAssertEqual(turn["role"] as? String, "user")
        XCTAssertEqual(parts.first?["text"] as? String, sourceText)
        XCTAssertEqual(clientContent["turnComplete"] as? Bool, true)
    }
}
