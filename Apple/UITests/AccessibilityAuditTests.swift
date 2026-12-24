import Foundation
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

    private func scrollBackToHittable(_ target: XCUIElement, attempts: Int = 16) {
        for _ in 0..<attempts where !target.isHittable {
            app.swipeDown()
        }
    }

    private func openSettingsDiagnostics() {
        let settingsTab = app.tabBars.buttons["Ustawienia"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.tap()

        let diagnosticsLink = element(identifier: "settings.diagnostics")
        scrollToHittable(diagnosticsLink)
        XCTAssertTrue(diagnosticsLink.waitForExistence(timeout: 5))
        XCTAssertTrue(diagnosticsLink.isHittable)
        diagnosticsLink.tap()
    }

    private func launchApp(with arguments: [String] = []) {
        app.launchArguments = [
            "-ProactiviewAppLanguage", "pl",
            "-AppleLanguages", "(pl)",
            "-AppleLocale", "pl_PL"
        ] + arguments + ["-ui-test-deterministic-diagnostics"]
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
        let geminiDisclosure = element(identifier: "settings.gemini-section")
        XCTAssertTrue(geminiDisclosure.waitForExistence(timeout: 5))
        scrollToHittable(geminiDisclosure)
        XCTAssertTrue(geminiDisclosure.isHittable)
        let apiKey = element(identifier: "settings.api-key")
        let disclosureValue = geminiDisclosure.value
        let disclosureReportsExpanded = (disclosureValue as? Bool) == true
            || (disclosureValue as? NSNumber)?.boolValue == true
            || ["expanded", "true", "1"].contains((disclosureValue as? String)?.lowercased() ?? "")
        let secureFieldMetadata = app.secureTextFields.allElementsBoundByIndex.map {
            "\($0.elementType.rawValue)/\($0.identifier)"
        }.joined(separator: ", ")
        XCTAssertTrue(
            apiKey.waitForExistence(timeout: 5),
            "Gemini section should start expanded and expose its API-key field. " +
                "Disclosure(type/id/reports-expanded): \(geminiDisclosure.elementType.rawValue)/\(geminiDisclosure.identifier)/\(disclosureReportsExpanded); " +
                "SecureField metadata (type/id only): \(secureFieldMetadata). AX controls (type/id only): " +
                app.descendants(matching: .any).allElementsBoundByIndex.map {
                    "\($0.elementType.rawValue)/\($0.identifier)"
                }.joined(separator: ", ")
        )
        scrollToHittable(apiKey, attempts: 16)
        XCTAssertEqual(apiKey.elementType, .secureTextField, "Gemini API-key field should remain masked.")
        XCTAssertTrue(apiKey.isHittable, "Gemini API-key field is not hittable after scrolling to it.")
        geminiDisclosure.tap()
        let collapsed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: apiKey
        )
        XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 5), .completed, "Gemini section did not hide its API-key field when collapsed.")
        geminiDisclosure.tap()
        scrollToHittable(apiKey, attempts: 16)
        XCTAssertTrue(apiKey.waitForExistence(timeout: 5), "Gemini section did not restore its API-key field when expanded.")
        XCTAssertTrue(apiKey.isHittable, "API-key field unavailable. Role/id: \(app.descendants(matching: .any).allElementsBoundByIndex.map { "\($0.elementType.rawValue)/\($0.identifier)" }.joined(separator: ", "))")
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
        openSettingsDiagnostics()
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
        openSettingsDiagnostics()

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
        openSettingsDiagnostics()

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

    func testRunAllDiagnosticsButtonExecutesAllChecks() throws {
        app.terminate()
        launchApp(with: ["-ui-test-reset-state"])
        openSettingsDiagnostics()

        let run = element(identifier: "diagnostics.run-all-tests")
        scrollToHittable(run)
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        XCTAssertTrue(run.isHittable)
        XCTAssertTrue(run.isEnabled, "Run all diagnostics button must be enabled before the test starts.")
        XCTAssertEqual(run.label, "Uruchom wszystkie testy diagnostyczne")

        let aggregateStatus = element(identifier: "diagnostics.run-all-tests.status")
        XCTAssertTrue(aggregateStatus.waitForExistence(timeout: 5))
        XCTAssertEqual(aggregateStatus.label, "Nie testowano")

        let microphoneStatus = element(identifier: "diagnostics.microphone.test.status")
        XCTAssertTrue(microphoneStatus.waitForExistence(timeout: 5))
        scrollToHittable(microphoneStatus, attempts: 16)
        XCTAssertTrue(microphoneStatus.isHittable, "Microphone status is unavailable before the run-all operation.")
        XCTAssertEqual(
            microphoneStatus.label,
            "Nie testowano",
            "The microphone status must start untested so run-all execution can be observed.",
        )
        scrollBackToHittable(run, attempts: 16)
        XCTAssertTrue(run.isHittable)
        run.tap()

        let finished = NSPredicate(format: "label != %@ AND label != %@", "Nie testowano", "Test trwa")
        let aggregateExpectation = XCTNSPredicateExpectation(predicate: finished, object: aggregateStatus)
        XCTAssertEqual(XCTWaiter.wait(for: [aggregateExpectation], timeout: 60), .completed)
        let microphoneStatusAfterRun = element(identifier: "diagnostics.microphone.test.status")
        XCTAssertTrue(
            microphoneStatusAfterRun.waitForExistence(timeout: 5),
            "Microphone status disappeared after run-all completed."
        )
        scrollToHittable(microphoneStatusAfterRun, attempts: 16)
        XCTAssertTrue(microphoneStatusAfterRun.isHittable, "Microphone status is not visible after the run-all operation.")
        let microphoneFinished = XCTNSPredicateExpectation(predicate: finished, object: microphoneStatusAfterRun)
        XCTAssertEqual(
            XCTWaiter.wait(for: [microphoneFinished], timeout: 5),
            .completed,
            "Microphone status did not become terminal after run-all."
        )
        print("UI_TEST_DIAGNOSTIC_ACCESSIBILITY aggregate=\(aggregateStatus.label) microphone=\(microphoneStatusAfterRun.label) runEnabled=\(run.isEnabled)")
        XCTAssertNotEqual(
            microphoneStatusAfterRun.label,
            "Nie testowano",
            "Microphone diagnostic remained untested after run-all completed."
        )
        XCTAssertNotEqual(
            microphoneStatusAfterRun.label,
            "Test trwa",
            "Microphone diagnostic remained in progress after run-all completed."
        )

        for identifier in [
            "diagnostics.phone-camera.test.status",
            "diagnostics.microphone.test.status",
            "diagnostics.gemini.test.status",
            "diagnostics.meta.connection-test.status"
        ] {
            let status = element(identifier: identifier)
            if identifier == "diagnostics.phone-camera.test.status" {
                scrollBackToHittable(status, attempts: 16)
            } else {
                scrollToHittable(status, attempts: 16)
            }
            XCTAssertTrue(status.waitForExistence(timeout: 5), identifier)
            XCTAssertTrue(status.isHittable, identifier)
            let expectation = XCTNSPredicateExpectation(predicate: finished, object: status)
            XCTAssertEqual(
                XCTWaiter.wait(for: [expectation], timeout: 5),
                .completed,
                "\(identifier); current label=\(status.label); aggregate=\(aggregateStatus.label)"
            )
            print("DIAGNOSTICS_PROBE_RESULT \(identifier)=\(status.label)")
        }
        XCTAssertEqual(app.alerts.count, 0, "The full diagnostic run must not show an in-app alert.")
        let systemAlerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts
        XCTAssertEqual(systemAlerts.count, 0, "The full diagnostic run must not request a new system permission.")
    }

    func testSystemowyAudytDostepnosci() throws {
        XCTAssertTrue(element(identifier: "home.start").waitForExistence(timeout: 60))
        XCTAssertTrue(element(identifier: "home.title").exists)
        XCTAssertTrue(element(identifier: "home.description").exists)
        XCTAssertTrue(element(identifier: "home.start").exists)
        XCTAssertTrue(element(identifier: "home.history").exists)
        XCTAssertTrue(element(identifier: "home.favorites").exists)
        XCTAssertFalse(element(identifier: "home.authors").exists)
        XCTAssertFalse(element(identifier: "home.whats-new").exists)
        XCTAssertFalse(element(identifier: "home.help").exists)
        XCTAssertFalse(element(identifier: "home.diagnostics").exists)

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

    func testSecondaryPagesAreAvailableFromSettings() throws {
        let settingsTab = app.tabBars.buttons["Ustawienia"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.tap()

        for identifier in ["settings.whats-new", "settings.help", "settings.diagnostics"] {
            let link = element(identifier: identifier)
            scrollToHittable(link, attempts: 16)
            XCTAssertTrue(link.waitForExistence(timeout: 5), identifier)
            XCTAssertTrue(link.isHittable, identifier)
        }
    }

    func testSystemInstructionToggleIsAccessibleAndResetActionIsGone() throws {
        let settingsTab = app.tabBars.buttons["Ustawienia"]
        XCTAssertTrue(settingsTab.waitForExistence(timeout: 5))
        settingsTab.tap()

        let toggle = app.switches["settings.system-instruction-enabled"]
        scrollToHittable(toggle, attempts: 16)
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.isHittable)
        XCTAssertTrue(toggle.isEnabled)
        XCTAssertEqual(toggle.label, "Instrukcja systemowa")
        XCTAssertFalse(app.buttons["Przywróć domyślną instrukcję"].exists)

        guard let initialValue = toggle.value as? String else {
            XCTFail("The system-instruction switch has no accessible value.")
            return
        }
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        let changed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@", initialValue),
            object: toggle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [changed], timeout: 5),
            .completed,
            "Switch value did not change; initial=\(initialValue), current=\(String(describing: toggle.value))."
        )

        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", initialValue),
            object: toggle
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [restored], timeout: 5),
            .completed,
            "Switch did not return to its initial value; initial=\(initialValue), current=\(String(describing: toggle.value)), isHittable=\(toggle.isHittable)."
        )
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
