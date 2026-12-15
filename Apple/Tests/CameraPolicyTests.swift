import XCTest
#if canImport(ProactiviewMeta)
@testable import ProactiviewMeta
#else
@testable import Proactiview
#endif

final class CameraPolicyTests: XCTestCase {
    func testBrakLubNieznanaPreferencjaJakosciWracaDoWysokiej() {
        XCTAssertEqual(CameraFrameQuality.fromPreference(nil), .high)
        XCTAssertEqual(CameraFrameQuality.fromPreference("nieznana"), .high)
    }

    func testProfileJakosciZachowujaWymiaryAndroida() {
        XCTAssertEqual(CameraFrameQuality.low.preferenceValue, "low")
        XCTAssertEqual(CameraFrameQuality.low.metaWidth, 360)
        XCTAssertEqual(CameraFrameQuality.low.metaHeight, 640)
        XCTAssertEqual(CameraFrameQuality.low.phoneReferenceWidth, 360)
        XCTAssertEqual(CameraFrameQuality.low.phoneReferenceHeight, 640)

        XCTAssertEqual(CameraFrameQuality.medium.preferenceValue, "medium")
        XCTAssertEqual(CameraFrameQuality.medium.metaWidth, 504)
        XCTAssertEqual(CameraFrameQuality.medium.metaHeight, 896)
        XCTAssertEqual(CameraFrameQuality.medium.phoneReferenceWidth, 960)
        XCTAssertEqual(CameraFrameQuality.medium.phoneReferenceHeight, 540)

        XCTAssertEqual(CameraFrameQuality.high.preferenceValue, "high")
        XCTAssertEqual(CameraFrameQuality.high.metaWidth, 720)
        XCTAssertEqual(CameraFrameQuality.high.metaHeight, 1280)
        XCTAssertEqual(CameraFrameQuality.high.phoneReferenceWidth, 1920)
        XCTAssertEqual(CameraFrameQuality.high.phoneReferenceHeight, 1080)
    }

    func testPreferencjaJakosciJestBezWielkosciLiterIZachowujeWartosc() throws {
        for quality in CameraFrameQuality.allCases {
            XCTAssertEqual(CameraFrameQuality.fromPreference(quality.preferenceValue), quality)
            let encoded = try JSONEncoder().encode(quality)
            XCTAssertEqual(try JSONDecoder().decode(CameraFrameQuality.self, from: encoded), quality)
        }
        XCTAssertEqual(CameraFrameQuality.fromPreference("MEDIUM"), .medium)
    }

    func testNieznanaWartoscJSONNieUszkadzaStarychUstawien() throws {
        XCTAssertEqual(
            try JSONDecoder().decode(CameraFrameQuality.self, from: Data("\"future-tier\"".utf8)),
            .high
        )
    }

    func testDoborKameryWybieraNajblizszePoleObrazu() {
        XCTAssertEqual(CameraFrameQuality.high.closestOutputAreaIndex([307_200, 921_600, 2_073_600]), 2)
        XCTAssertEqual(CameraFrameQuality.medium.closestOutputAreaIndex([307_200, 518_400, 2_073_600]), 1)
        XCTAssertEqual(CameraFrameQuality.low.closestOutputAreaIndex([230_400, 460_800]), 0)
        XCTAssertNil(CameraFrameQuality.high.closestOutputAreaIndex([]))
        XCTAssertNil(CameraFrameQuality.high.closestOutputAreaIndex([0, -1]))
    }

    func testProfileWybieraOdpowiedniPresetPrzechwytywaniaTelefonu() {
        XCTAssertEqual(CameraFrameQuality.low.phoneCapturePreset, .vga640x480)
        XCTAssertEqual(CameraFrameQuality.medium.phoneCapturePreset, .hd1280x720)
        XCTAssertEqual(CameraFrameQuality.high.phoneCapturePreset, .hd1920x1080)
    }

    func testSkalowanieKlatekTelefonuDopasowujePoleINiePowiekszaObrazu() {
        XCTAssertEqual(
            CameraFrameQuality.high.phoneFrameScale(sourceWidth: 3840, sourceHeight: 2160)!,
            0.5,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CameraFrameQuality.medium.phoneFrameScale(sourceWidth: 3840, sourceHeight: 2160)!,
            0.25,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            CameraFrameQuality.low.phoneFrameScale(sourceWidth: 640, sourceHeight: 480)!,
            sqrt(0.75),
            accuracy: 0.0001
        )
        XCTAssertEqual(CameraFrameQuality.high.phoneFrameScale(sourceWidth: 640, sourceHeight: 480), 1)
        XCTAssertNil(CameraFrameQuality.high.phoneFrameScale(sourceWidth: 0, sourceHeight: 480))
    }

    func testAutoWybieraOkularyGdySaPolaczone() {
        XCTAssertEqual(
            CameraSourcePolicy.preferredSource(automaticSelectionEnabled: true, connectionStateKnown: true, glassesConnected: true),
            .meta
        )
    }

    func testAutoWracaDoKameryTelefonuGdyOkularySaOdlaczone() {
        XCTAssertEqual(
            CameraSourcePolicy.preferredSource(automaticSelectionEnabled: true, connectionStateKnown: true, glassesConnected: false),
            .phone
        )
    }

    func testAutoCzekaNaZnanyStanPolaczenia() {
        XCTAssertEqual(
            CameraSourcePolicy.preferredSource(automaticSelectionEnabled: true, connectionStateKnown: false, glassesConnected: false),
            .waiting
        )
    }

    func testPoBledzieSesjiMetaDoPonownegoPolaczeniaUzywaKameryTelefonu() {
        XCTAssertEqual(
            CameraSourcePolicy.preferredSource(
                automaticSelectionEnabled: true,
                connectionStateKnown: true,
                glassesConnected: true,
                metaCameraUnavailableForCurrentConnection: true
            ),
            .phone
        )
    }

    func testWylaczenieAutomatycznegoWyboruZostawiaTelefon() {
        XCTAssertEqual(
            CameraSourcePolicy.preferredSource(automaticSelectionEnabled: false, connectionStateKnown: true, glassesConnected: true),
            .phone
        )
    }

    func testStareUstawieniaDostajaBezpieczneDomyslneWartosciNowychOpcii() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))

        XCTAssertEqual(settings.cameraFrameQuality, .high)
        XCTAssertTrue(settings.automaticCameraSource)
        XCTAssertFalse(settings.localTtsEnabled)
    }

    func testNoweUstawieniaZachowujaWartosciPoSerializacji() throws {
        var settings = AppSettings()
        settings.cameraFrameQuality = .low
        settings.automaticCameraSource = false
        settings.localTtsEnabled = true

        let data = try JSONEncoder().encode(settings)
        let restored = try JSONDecoder().decode(AppSettings.self, from: data)

        XCTAssertEqual(restored.cameraFrameQuality, .low)
        XCTAssertFalse(restored.automaticCameraSource)
        XCTAssertTrue(restored.localTtsEnabled)
    }
}
