import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#elseif canImport(Proactiview)
@testable import Proactiview
#endif

final class MetaCameraQualityPolicyTests: XCTestCase {
    func testReusesActiveMetaStreamOnlyWhenQualityMatches() {
        XCTAssertTrue(
            CameraSourcePolicy.canReuseActiveMetaCamera(activeQuality: .high, requestedQuality: .high)
        )
        XCTAssertFalse(
            CameraSourcePolicy.canReuseActiveMetaCamera(activeQuality: .high, requestedQuality: .medium)
        )
        XCTAssertFalse(
            CameraSourcePolicy.canReuseActiveMetaCamera(activeQuality: nil, requestedQuality: .high)
        )
    }
}
