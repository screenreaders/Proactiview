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

    func testRejectsFilesLargerThan64KiBEvenWhenPaddingIsIgnored() {
        let padded = "test_key_one\n" + String(repeating: " ", count: 64 * 1024) + "\n"
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data(padded.utf8)))
    }

    func testRejectsKeysOutsideSharedNativeAlphabet() {
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data("bad@key".utf8)))
    }

    func testRejectsMalformedTopLevelKeyInsteadOfFallingBackToNestedKey() {
        let json = "{\"apiKey\":5,\"settings\":{\"apiKey\":\"test_key_one\"}}"
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data(json.utf8)))
    }

    func testParserErrorsNeverIncludeKeyText() {
        let syntheticSecret = "test_secret_not_for_logs"
        XCTAssertThrowsError(try GeminiAPIKeyFileParser.parse(Data("\(syntheticSecret)\n\(syntheticSecret)".utf8))) { error in
            XCTAssertFalse(error.localizedDescription.contains(syntheticSecret))
        }
    }
}

final class GeminiAPIKeyFailoverPolicyTests: XCTestCase {
    func testSharedCanonicalCorpusMatchesProductionCPolicyThroughSwiftAdapter() throws {
        let bundle = Bundle(for: GeminiAPIKeyFailoverPolicyTests.self)
        let fixtureURL = try XCTUnwrap(bundle.url(forResource: "api_key_failover_policy_cases", withExtension: "csv"))
        let lines = try String(contentsOf: fixtureURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
        XCTAssertEqual(lines.first, "id,status_present,status_code,setup_complete,is_resuming,has_next_key,expected")
        var caseIDs: [String] = []
        for line in lines.dropFirst() {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            XCTAssertEqual(fields.count, 7)
            guard fields.count == 7 else { continue }
            caseIDs.append(fields[0])
            let statusCode: Int?
            if fields[1] == "1" {
                statusCode = Int(fields[2])
                XCTAssertNotNil(statusCode, fields[0])
            } else {
                statusCode = nil
            }
            let expected: GeminiAPIKeyFailoverPolicy.Decision
            switch fields[6] {
            case "try_next": expected = .tryNext
            case "exhausted": expected = .exhausted
            case "none": expected = .none
            default:
                XCTFail("Unknown expected failover result for case \(fields[0])")
                continue
            }
            let actual = GeminiAPIKeyFailoverPolicy.decision(
                statusCode: statusCode,
                setupComplete: fields[3] == "1",
                isResuming: fields[4] == "1",
                hasNextKey: fields[5] == "1"
            )
            XCTAssertEqual(actual, expected, fields[0])
        }
        XCTAssertEqual(caseIDs, [
            "pre_setup_402_with_next", "pre_setup_402_exhausted", "post_setup_402",
            "resumption_402", "unauthorized_401", "forbidden_403", "quota_429",
            "server_500", "missing_status", "setup_and_resume_402"
        ])
    }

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
