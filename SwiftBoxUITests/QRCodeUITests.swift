import XCTest

/// The QR sheet must open both from the toolbar menu and from the item row,
/// with or without a server (demo mode has no server URL).
@MainActor
final class QRCodeUITests: XCTestCase {
    private let app = XCUIApplication()

    func testQRCodeAppearsInDemoMode() {
        app.launchArguments = ["-demo", "-screenshots", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons.element(boundBy: 0).waitForExistence(timeout: 20))
        app.tabBars.buttons.element(boundBy: 0).tap()
        let item = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", "Perceuse sans fil")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 15), "No demo item")
        item.tap()

        app.buttons["item.showQRCode"].tap()
        XCTAssertTrue(app.images["item.qr.image"].waitForExistence(timeout: 10))
        dismiss()

        app.buttons["Actions"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS[c] 'QR'")).firstMatch.tap()
        XCTAssertTrue(app.images["item.qr.image"].waitForExistence(timeout: 10))
    }

    private func dismiss() {
        app.swipeDown()
    }
}
