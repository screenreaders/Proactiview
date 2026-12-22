import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#else
@testable import Proactiview
#endif

final class GeminiLiveGreetingPolicyTests: XCTestCase {
    func testInitialGreetingIsDispatchedOnlyAfterFirstSetupAndNotOnResume() {
        var dispatch = GeminiLiveGreetingDispatchPolicy()
        XCTAssertFalse(dispatch.claim(setupComplete: false))
        XCTAssertTrue(dispatch.claim(setupComplete: true))
        XCTAssertFalse(dispatch.claim(setupComplete: true))
    }

    func testExplicitNewConnectionStartsANewGreetingOpportunity() {
        var dispatch = GeminiLiveGreetingDispatchPolicy()
        XCTAssertTrue(dispatch.claim(setupComplete: true))
        dispatch.resetForNewConnection()
        XCTAssertFalse(dispatch.claim(setupComplete: false))
        XCTAssertTrue(dispatch.claim(setupComplete: true))
    }

    func testSettingsPersistGreetingAndSelectedLiveModel() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("""
        {"languageCode":"pl","greeting":"Dzień dobry","liveModelName":"gemini-4-live"}
        """.utf8))
        XCTAssertEqual(settings.greeting, "Dzień dobry")
        XCTAssertEqual(settings.liveModelName, "gemini-4-live")
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        XCTAssertEqual(decoded.greeting, settings.greeting)
        XCTAssertEqual(decoded.liveModelName, settings.liveModelName)
    }

    func testLegacySettingsReceiveLocalizedGreetingAndDefaultLiveModel() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{\"languageCode\":\"pl\"}".utf8))
        XCTAssertEqual(settings.greeting, AppSettings.defaultGreeting(for: "pl"))
        XCTAssertEqual(settings.liveModelName, "gemini-4-live")
    }

    func testSetupUsesSelectedLiveModelAndCombinesGreetingWithHistory() throws {
        let configuration = GeminiLiveConfiguration(
            instruction: "instrukcja",
            voiceName: "",
            history: [TranscriptEntry(gemini: false, text: "Historia")],
            greeting: "Dzień dobry",
            modelName: "gemini-live-1"
        )
        let setupData = try configuration.setupMessage()
        let setup = try XCTUnwrap(JSONSerialization.jsonObject(with: setupData) as? [String: Any])
        let body = try XCTUnwrap(setup["setup"] as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "models/gemini-live-1")

        let greetingData = try XCTUnwrap(configuration.initialGreetingMessage())
        let message = try XCTUnwrap(JSONSerialization.jsonObject(with: greetingData) as? [String: Any])
        let content = try XCTUnwrap(message["clientContent"] as? [String: Any])
        let turns = try XCTUnwrap(content["turns"] as? [[String: Any]])
        XCTAssertEqual(turns.count, 2)
        XCTAssertEqual((turns.last?["parts"] as? [[String: String]])?.first?["text"], "Dzień dobry")
        XCTAssertEqual(content["turnComplete"] as? Bool, true)
    }
}
