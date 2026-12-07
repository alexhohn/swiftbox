import XCTest

/// Settings › Language: the choice is saved and the app opens in that
/// language next time. Works whatever the simulator's language is.
@MainActor
final class LanguageUITests: XCTestCase {
    private let app = XCUIApplication()

    func testChosenLanguageAppliesAfterRelaunch() {
        // No `-AppleLanguages` argument: it would override the saved choice.
        app.launchArguments = ["-demo"]
        app.launch()
        openSettings()
        // Pick the language the app is not showing.
        let startsInEnglish = app.tabBars.buttons["Settings"].exists
        let target = startsInEnglish ? "Français" : "English"
        choose(target)
        XCTAssertTrue(app.staticTexts["settings.language.restart"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        let settingsTab = startsInEnglish ? "Réglages" : "Settings"
        XCTAssertTrue(app.tabBars.buttons[settingsTab].waitForExistence(timeout: 20), "The app did not open in \(target)")

        // Back to the iPhone's language, so other runs are not affected.
        openSettings()
        choose(startsInEnglish ? "Comme l'iPhone" : "Same as iPhone")
        app.terminate()
    }

    private func openSettings() {
        let settings = app.tabBars.buttons.element(boundBy: 2)
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
    }

    private func choose(_ option: String) {
        let row = app.buttons["settings.language"]
        for _ in 0..<6 where !row.isHittable { app.swipeUp() }
        row.tap()
        let item = app.buttons[option]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "No \(option) in the language menu")
        item.tap()
    }
}
