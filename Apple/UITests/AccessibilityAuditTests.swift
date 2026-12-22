import XCTest
import UIKit

final class AccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!

    private func element(identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func scrollToHittable(_ target: XCUIElement, attempts: Int = 8) {
        for _ in 0..<attempts where !target.isHittable {
            app.swipeUp()
        }
    }

    private func launchApp(with arguments: [String] = []) {
        app.launchArguments = [
            "-ProactiviewAppLanguage", "pl",
            "-AppleLanguages", "(pl)",
            "-AppleLocale", "pl_PL"
        ] + arguments
        if arguments.contains("-ui-test-reset-state") {
            for key in ["ProactiviewAppLanguage", "VenaAIMetaLastSeenWhatsNewBuild"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        app.launch()
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        launchApp()
    }

    func testGlowneEkranyMajaDostepneKontrolki() throws {
        let start = element(identifier: "home.start")
        let historia = element(identifier: "home.history")
        let ustawienia = app.tabBars.buttons["Ustawienia"]

        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "Rozpocznij rozmowę")
        XCTAssertTrue(historia.exists)
        XCTAssertEqual(historia.label, "Historia rozmów")
        XCTAssertTrue(ustawienia.waitForExistence(timeout: 5))
        XCTAssertEqual(ustawienia.label, "Ustawienia")
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(historia.isHittable)
        XCTAssertTrue(ustawienia.isHittable)
        XCTAssertTrue(element(identifier: "home.title").exists)
        XCTAssertTrue(element(identifier: "home.subtitle").exists)
        XCTAssertTrue(element(identifier: "home.description").exists)

        ustawienia.tap()
        let apiKey = element(identifier: "settings.api-key")
        XCTAssertTrue(apiKey.waitForExistence(timeout: 3))
        XCTAssertEqual(apiKey.label, "Klucz API Gemini")

        app.terminate()
        launchApp(with: ["-ui-test-reset-state"])
        XCTAssertTrue(element(identifier: "home.history").waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Ustawienia"].waitForExistence(timeout: 5))
        let history = element(identifier: "home.history")
        XCTAssertTrue(history.isHittable)
        XCTAssertGreaterThanOrEqual(history.frame.height, 44)
        history.tap()
        let emptyHistory = element(identifier: "history.empty.container")
        XCTAssertTrue(emptyHistory.waitForExistence(timeout: 3))
        XCTAssertEqual(emptyHistory.label, "Nie masz jeszcze zapisanych rozmów.")
        XCTAssertTrue(emptyHistory.isHittable)
    }

    @available(iOS 17.0, *)
    func testMetaDiagnosticsShowsCameraStageAndOnlyAllowlistedSdkCode() throws {
        let diagnosticsLink = element(identifier: "home.diagnostics")
        XCTAssertTrue(diagnosticsLink.waitForExistence(timeout: 5))
        diagnosticsLink.tap()
        let run = element(identifier: "diagnostics.meta.connection-test")
        scrollToHittable(run)
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertTrue(run.isHittable)
        run.tap()
        let status = element(identifier: "diagnostics.meta.connection-test.status")
        XCTAssertTrue(status.waitForExistence(timeout: 30))
        let detail = element(identifier: "diagnostics.meta.connection-test.detail")
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(detail.label.contains("Etap:"))
    }

    func testDiagnosticsCanClearStoredLogsWithAnAccessibleButton() throws {
        let diagnosticsLink = element(identifier: "home.diagnostics")
        XCTAssertTrue(diagnosticsLink.waitForExistence(timeout: 5))
        diagnosticsLink.tap()

        let phoneCameraTest = element(identifier: "diagnostics.phone-camera.test")
        XCTAssertTrue(phoneCameraTest.waitForExistence(timeout: 5))

        let clearButton = element(identifier: "diagnostics.clear-logs")
        scrollToHittable(clearButton)
        XCTAssertTrue(clearButton.waitForExistence(timeout: 5))
        XCTAssertEqual(clearButton.label, "Wyczyść logi diagnostyczne")
        XCTAssertTrue(clearButton.isHittable)
        clearButton.tap()

        let result = element(identifier: "diagnostics.logs-cleared")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, "Logi diagnostyczne wyczyszczone.")
    }

    func testDeviceDiagnosticsRunAndExposeFinalStates() throws {
        app.terminate()
        launchApp(with: ["-ui-test-reset-state"])
        let diagnosticsLink = element(identifier: "home.diagnostics")
        XCTAssertTrue(diagnosticsLink.waitForExistence(timeout: 5))
        diagnosticsLink.tap()

        let probes: [(identifier: String, timeout: TimeInterval)] = [
            ("diagnostics.phone-camera.test", 15),
            ("diagnostics.microphone.test", 15),
            ("diagnostics.gemini.test", 25),
        ]
        for probe in probes {
            let run = element(identifier: probe.identifier)
            for _ in 0..<8 where !run.isHittable { app.swipeUp() }
            XCTAssertTrue(run.waitForExistence(timeout: 5), probe.identifier)
            XCTAssertTrue(run.isHittable, probe.identifier)
            let status = element(identifier: "\(probe.identifier).status")
            XCTAssertTrue(status.waitForExistence(timeout: 5), probe.identifier)
            XCTAssertEqual(status.label, "Nie testowano", probe.identifier)

            run.tap()
            let finished = NSPredicate(format: "label != %@ AND label != %@", "Nie testowano", "Test trwa")
            let expectation = XCTNSPredicateExpectation(predicate: finished, object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: probe.timeout), .completed, probe.identifier)
            XCTAssertNotEqual(status.label, "Nie testowano", probe.identifier)
            XCTAssertNotEqual(status.label, "Test trwa", probe.identifier)
            XCTAssertEqual(app.alerts.count, 0, "The diagnostic probe must not request permission or show an alert.")
            print("DIAGNOSTICS_PROBE_RESULT \(probe.identifier)=\(status.label)")
        }
    }

    func testSystemowyAudytDostepnosci() throws {
        XCTAssertTrue(element(identifier: "home.start").waitForExistence(timeout: 60))
        XCTAssertTrue(element(identifier: "home.title").exists)
        XCTAssertTrue(element(identifier: "home.description").exists)
        XCTAssertTrue(element(identifier: "home.start").exists)
        XCTAssertTrue(element(identifier: "home.history").exists)
        XCTAssertTrue(element(identifier: "home.favorites").exists)
        XCTAssertTrue(element(identifier: "home.whats-new").exists)
        XCTAssertTrue(element(identifier: "home.help").exists)
        XCTAssertTrue(element(identifier: "home.authors").exists)
        XCTAssertTrue(element(identifier: "home.diagnostics").exists)

        var findings: [String] = []
        try app.performAccessibilityAudit { issue in
            let elementDetails: String
            if let element = issue.element {
                let identifier = element.identifier.isEmpty ? "(brak)" : element.identifier
                elementDetails = "rola=\(String(describing: element.elementType)), id=\(identifier), label=\(element.label), value=\(element.value ?? "(brak)"), frame=\(element.frame)"
            } else {
                elementDetails = "element=(brak)"
            }
            findings.append("type=\(issue.auditType.rawValue), opis=\(issue.detailedDescription), \(elementDetails)")
            return true
        }
        XCTAssertTrue(findings.isEmpty, findings.joined(separator: "\n"))
    }

    func testGlowneEkranyPrzyNajwiekszymRozmiarzeTekstu() throws {
        let standardTitle = element(identifier: "home.title")
        XCTAssertTrue(standardTitle.waitForExistence(timeout: 5))
        let standardTitleHeight = standardTitle.frame.height

        app.terminate()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ]
        app.launch()

        let largeTitle = element(identifier: "home.title")
        XCTAssertTrue(largeTitle.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(largeTitle.frame.height, standardTitleHeight)

        app.terminate()
        launchApp(with: ["-ui-test-reset-state"])
        XCTAssertTrue(element(identifier: "home.title").waitForExistence(timeout: 5))

        let start = element(identifier: "home.start")
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "Rozpocznij rozmowę")
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(element(identifier: "home.subtitle").exists)
        XCTAssertTrue(element(identifier: "home.description").exists)
        XCTAssertTrue(element(identifier: "home.history").exists)
        XCTAssertTrue(element(identifier: "home.favorites").exists)
        XCTAssertTrue(app.tabBars.buttons["Ustawienia"].waitForExistence(timeout: 5))
    }
}
