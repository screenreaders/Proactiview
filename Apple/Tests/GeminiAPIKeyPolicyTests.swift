import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class GeminiAPIKeyFileParserTests: XCTestCase {
    func testParsesTrimmedNewlineDelimitedKeys() throws {
        let data = Data("\n test_key_one \n\ttest_key_two\n".utf8)
        XCTAssertEqual(try GeminiAPIKeyFileParser.parse(data), ["test_key_one", "test_key_two"])
    }

    func testParsesJSONKeyArrayAndArchiveShape() throws {
        let array = Data("[\"test_key_one\", \"test_key_two\"]".utf8)
        XCTAssertEqual(try GeminiAPIKeyFileParser.parse(array), ["test_key_one", "test_key_two"])

        let archive = Data("{\"settings\":{\"apiKey\":\"test_key_one\"}}".utf8)
        XCTAssertEqual(try GeminiAPIKeyFileParser.parse(archive), ["test_key_one"])
    }

    func testRejectsDuplicateKeysAndInvalidWhitespaceInsideKey() {
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data("test_key_one\ntest_key_one".utf8)))
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data("test key one".utf8)))
    }

    func testRejectsEmptyInputAndMoreThanTenKeys() {
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data(" \n\n".utf8)))
        let elevenKeys = (1...11).map { "test_key_\($0)" }.joined(separator: "\n")
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data(elevenKeys.utf8)))
    }

    func testParserErrorsNeverIncludeKeyText() {
        let syntheticSecret = "test_secret_not_for_logs"
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data("\(syntheticSecret)\n\(syntheticSecret)".utf8))) { error in
            XCTAssertFalse(error.localizedDescription.contains(syntheticSecret))
        }
    }
}

final class GeminiAPIKeyFailoverPolicyTests: XCTestCase {
    func testPaymentRequiredBeforeSetupRetriesOnlyWhenAnotherKeyExists() {
        XCTAssertTrue(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: false,
            hasNextKey: false
        ))
        XCTAssertFalse(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: 402,
            setupComplete: true,
            isResuming: false,
            hasNextKey: true
        ))
        XCTAssertFalse(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: 402,
            setupComplete: false,
            isResuming: true,
            hasNextKey: true
        ))
    }

    func testOtherHTTPStatusesNeverTriggerBillingFailover() {
        for statusCode in [401, 403, 429, 500] {
            XCTAssertFalse(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
                statusCode: statusCode,
                setupComplete: false,
                isResuming: false,
                hasNextKey: true
            ), "Unexpected failover for HTTP \(statusCode)")
        }
    }

    func testMissingHTTPStatusDoesNotTriggerFailover() {
        XCTAssertFalse(GeminiAPIKeyFailoverPolicy.shouldTryNextKey(
            statusCode: nil,
            setupComplete: false,
            isResuming: false,
            hasNextKey: true
        ))
    }
}
