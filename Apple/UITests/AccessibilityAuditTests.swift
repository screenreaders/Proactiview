import XCTest

final class AccessibilityAuditTests: XCTestCase {
    private var app: XCUIApplication!

    private func element(identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-ProactiviewAppLanguage", "pl",
            "-AppleLanguages", "(pl)",
            "-AppleLocale", "pl_PL"
        ]
        app.launch()
    }

    func testGlowneEkranyMajaDostepneKontrolki() throws {
        let start = element(identifier: "home.start")
        let historia = element(identifier: "home.history")
        let ustawienia = element(identifier: "home.settings")

        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "Rozpocznij rozmowę")
        XCTAssertTrue(historia.exists)
        XCTAssertEqual(historia.label, "Historia rozmów")
        XCTAssertTrue(ustawienia.exists)
        XCTAssertEqual(ustawienia.label, "Ustawienia")
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(historia.isHittable)
        XCTAssertTrue(ustawienia.isHittable)

        ustawienia.tap()
        let apiKey = element(identifier: "settings.api-key")
        XCTAssertTrue(apiKey.waitForExistence(timeout: 3))
        XCTAssertEqual(apiKey.label, "Klucz API Gemini")

        app.navigationBars.buttons.firstMatch.tap()
        historia.tap()
        let emptyHistory = element(identifier: "history.empty")
        XCTAssertTrue(emptyHistory.waitForExistence(timeout: 3))
        XCTAssertEqual(emptyHistory.label, "Nie masz jeszcze zapisanych rozmów.")
        XCTAssertTrue(emptyHistory.isHittable)
        XCTAssertTrue(emptyHistory.frame.height >= 44)
    }

    @available(iOS 17.0, *)
    func testSystemowyAudytDostepnosci() throws {
        try app.performAccessibilityAudit()
    }

    func testGlowneEkranyPrzyNajwiekszymRozmiarzeTekstu() throws {
        app.terminate()
        app.launchArguments += [
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"
        ]
        app.launch()

        let start = element(identifier: "home.start")
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertEqual(start.label, "Rozpocznij rozmowę")
        XCTAssertTrue(start.isHittable)
        XCTAssertTrue(element(identifier: "home.history").exists)
        XCTAssertTrue(element(identifier: "home.favorites").exists)
        XCTAssertTrue(element(identifier: "home.settings").exists)
    }
}
