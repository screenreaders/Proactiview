import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class GeminiLiveFrameRateCoreTests: XCTestCase {
    func testCanonicalCorpusUsesTheSharedCFrameRatePolicy() throws {
        let expectedCaseIDs = [
            "first_frame_at_zero",
            "first_frame_at_large_time",
            "same_timestamp",
            "before_one_second",
            "exactly_one_second",
            "seven_fps",
            "below_one_second",
            "exact_zero_boundary",
            "backwards_clock",
            "largest_valid_now",
            "reserved_now_sentinel",
            "near_max_clock_regression",
            "negative_now_without_last"
        ]
        let fixtureURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../core/live/tests/frame_rate_policy_cases.csv")
            .standardizedFileURL
        let contents = try String(contentsOf: fixtureURL, encoding: .utf8)
        let rows = contents.split(whereSeparator: \.isNewline).dropFirst()
        XCTAssertEqual(rows.count, 13)

        var identifiers = Set<String>()
        for row in rows {
            let fields = row.split(separator: ",", omittingEmptySubsequences: false)
            XCTAssertEqual(fields.count, 4)
            let identifier = String(fields[0])
            XCTAssertTrue(identifiers.insert(identifier).inserted, identifier)

            let lastUptime: Int64
            if fields[1] == "no_frame" {
                lastUptime = Int64.min
            } else {
                lastUptime = try XCTUnwrap(Int64(String(fields[1])), identifier)
            }
            let nowUptime = try XCTUnwrap(Int64(String(fields[2])), identifier)
            let expected: Bool
            switch fields[3] {
            case "allow": expected = true
            case "deny": expected = false
            default: XCTFail("Nieznany wynik w przypadku \(identifier)"); continue
            }

            XCTAssertEqual(
                GeminiLiveFrameRatePolicy.canPublishNanoseconds(
                    lastFrameUptimeNanoseconds: lastUptime,
                    nowUptimeNanoseconds: nowUptime
                ),
                expected,
                identifier
            )
        }
        XCTAssertEqual(identifiers, Set(expectedCaseIDs))
        XCTAssertEqual(GeminiLiveFrameRatePolicy.maximumFramesPerSecond, 1)
    }
}
