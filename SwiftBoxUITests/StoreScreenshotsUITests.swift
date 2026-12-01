import XCTest

/// Drives the demo inventory to the screens used on the App Store listing and
/// leaves a marker file at each step, so `scripts/capture-store-screenshots.py`
/// can take plain and masked `simctl` screenshots of the same screen. Run with:
/// `TEST_RUNNER_STORE_SCREENSHOTS=1 xcodebuild test ... -only-testing:SwiftBoxUITests/StoreScreenshotsUITests`
@MainActor
final class StoreScreenshotsUITests: XCTestCase {
    private struct Labels {
        let itemsTab: String
        let locationsTab: String
        let drill: String
        let actions: String
        let edit: String
        let cancel: String
        let warrantyTag: String
    }

    private static let labels: [String: Labels] = [
        "en": Labels(itemsTab: "Items", locationsTab: "Locations", drill: "Cordless drill",
                     actions: "Actions", edit: "Edit", cancel: "Cancel", warrantyTag: "Under warranty"),
        "fr": Labels(itemsTab: "Objets", locationsTab: "Emplacements", drill: "Perceuse sans fil",
                     actions: "Actions", edit: "Modifier", cancel: "Annuler", warrantyTag: "Sous garantie"),
    ]

    func testCaptureStoreScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["STORE_SCREENSHOTS"] == "1",
                          "Screenshot capture only; set TEST_RUNNER_STORE_SCREENSHOTS=1")
        let language = environment["STORE_SCREENSHOT_LANGUAGE"] ?? "en"
        let locale = environment["STORE_SCREENSHOT_LOCALE"] ?? "en_US"
        guard let labels = Self.labels[language] else { return XCTFail("No labels for \(language)") }

        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screenshots",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons[labels.itemsTab].waitForExistence(timeout: 30))

        let drill = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", labels.drill)).firstMatch
        XCTAssertTrue(drill.waitForExistence(timeout: 15), "No demo item")
        pause("01")

        drill.tap()
        XCTAssertTrue(app.buttons[labels.actions].waitForExistence(timeout: 15))
        pause("02")

        app.buttons[labels.actions].tap()
        app.buttons[labels.edit].tap()
        XCTAssertTrue(app.buttons[labels.cancel].waitForExistence(timeout: 15))
        pause("03")
        app.buttons[labels.cancel].tap()
        XCTAssertTrue(app.tabBars.buttons[labels.locationsTab].waitForExistence(timeout: 15))

        // Back to the item list before visiting another tab: the Items stack
        // would otherwise still show the detail screen when we return.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons[labels.locationsTab].waitForExistence(timeout: 15))

        app.tabBars.buttons[labels.locationsTab].tap()
        pause("04")

        app.tabBars.buttons[labels.itemsTab].tap()
        let warranty = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", labels.warrantyTag)).firstMatch
        XCTAssertTrue(warranty.waitForExistence(timeout: 15), "No tag chip")
        warranty.tap()
        pause("05")
    }

    /// Marks a screen as ready for the host, then holds it long enough to
    /// capture it twice (plain and masked).
    private func pause(_ name: String) {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let marker = directory.appendingPathComponent("screen-\(name)")
        try? Data().write(to: marker)
        sleep(10)
    }
}
