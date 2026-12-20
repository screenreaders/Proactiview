import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class GeminiLiveTextMessageTests: XCTestCase {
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
