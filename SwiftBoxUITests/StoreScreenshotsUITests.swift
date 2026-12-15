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

    private static let iPadLabels: [String: (items: String, locations: String, statistics: String, garage: String)] = [
        "en": ("Items", "Locations", "Statistics", "Garage"),
        "fr": ("Objets", "Emplacements", "Statistiques", "Garage"),
    ]

    /// iPad 13": the same idea in landscape with the sidebar and split views.
    /// `STORE_SCREENSHOT_MODE=portrait` only opens the Items tab in portrait.
    func testCaptureiPadStoreScreens() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["STORE_SCREENSHOTS"] == "1",
                          "Screenshot capture only; set TEST_RUNNER_STORE_SCREENSHOTS=1")
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only")
        let language = environment["STORE_SCREENSHOT_LANGUAGE"] ?? "en"
        let locale = environment["STORE_SCREENSHOT_LOCALE"] ?? "en_US"
        guard let labels = Self.labels[language], let pad = Self.iPadLabels[language] else {
            return XCTFail("No labels for \(language)")
        }
        let portrait = environment["STORE_SCREENSHOT_MODE"] == "portrait"
        XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft

        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-screenshots",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()
        XCUIDevice.shared.orientation = portrait ? .portrait : .landscapeLeft

        let drill = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", labels.drill)).firstMatch
        XCTAssertTrue(drill.waitForExistence(timeout: 30), "No demo item")
        if portrait {
            pause("bug")
            return
        }
        drill.tap()
        XCTAssertTrue(app.buttons[labels.actions].waitForExistence(timeout: 15))
        pause("01")

        // Scroll the detail column (right third of the screen) to purchase and warranty.
        let window = app.windows.firstMatch
        let start = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.8))
        let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.35))
        start.press(forDuration: 0.05, thenDragTo: end)
        sleep(2)
        pause("02")

        app.buttons[labels.actions].tap()
        app.buttons[labels.edit].tap()
        XCTAssertTrue(app.buttons[labels.cancel].waitForExistence(timeout: 15))
        pause("03")
        app.buttons[labels.cancel].tap()
        sleep(1)

        tapSidebar(pad.locations, in: app)
        sleep(2)
        // The Garage row of the tree (middle column), not the sidebar shortcut.
        let sidebarEdge = window.frame.width * 0.2
        let garage = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", pad.garage)).allElementsBoundByIndex
            .first { $0.frame.minX > sidebarEdge && $0.frame.minX < window.frame.width * 0.45 && $0.isHittable }
        XCTAssertNotNil(garage, "No Garage row")
        garage?.tap()
        sleep(2)
        pause("04")

        tapSidebar(pad.statistics, in: app)
        sleep(2)
        pause("05")
    }

    /// Taps a sidebar entry: the topmost element with that label in the
    /// left column.
    private func tapSidebar(_ label: String, in app: XCUIApplication) {
        let edge = app.windows.firstMatch.frame.width * 0.2
        let predicate = NSPredicate(format: "label == %@", label)
        let matches = app.descendants(matching: .any).matching(predicate).allElementsBoundByIndex
            .filter { $0.exists && $0.frame.minX < edge && $0.isHittable }
        guard let entry = matches.min(by: { $0.frame.minY < $1.frame.minY }) else {
            return XCTFail("No sidebar entry \(label)")
        }
        entry.tap()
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
