import XCTest

/// End-to-end check of Settings › Accounts and Collection against the
/// disposable server from `scripts/test-server.sh`. Skipped unless the
/// HOMEBOX_IT_* variables are set. Never point these at a real server.
///
/// Needs two accounts and two collections on the test server. Optional
/// `*_NAME` variables give the account names shown in Settings; omit
/// `HOMEBOX_IT_USER2` to skip the account switching half of the test.
///
///   HOMEBOX_IT_URL=http://localhost:7799 \
///   HOMEBOX_IT_USER=… HOMEBOX_IT_USER_NAME=… HOMEBOX_IT_PASSWORD=… \
///   HOMEBOX_IT_USER2=… HOMEBOX_IT_USER2_NAME=… HOMEBOX_IT_PASSWORD2=… \
///   HOMEBOX_IT_SECOND_GROUP=… \
///   xcodebuild test -scheme SwiftBox -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.3.1' -only-testing:SwiftBoxUITests
@MainActor
final class SettingsAccountsUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testAccountsAndCollectionsFlow() throws {
        let env = ProcessInfo.processInfo.environment
        let server = env["HOMEBOX_IT_URL"] ?? ""
        let user = env["HOMEBOX_IT_USER"] ?? ""
        let password = env["HOMEBOX_IT_PASSWORD"] ?? ""
        // Unresolved $(VAR) build settings reach the test process as empty
        // strings: treat them as missing so ordinary test runs skip this test.
        guard server.contains("://"), !user.isEmpty, !password.isEmpty else {
            throw XCTSkip("Set HOMEBOX_IT_URL, HOMEBOX_IT_USER and HOMEBOX_IT_PASSWORD to run the live UI test.")
        }

        let name = env["HOMEBOX_IT_USER_NAME"] ?? user
        app.launch()
        if app.buttons["login.submit"].exists {
            logIn(server: server, user: user, password: password)
        } else {
            // A previous run may have left another account active.
            openSettings()
            let primary = accountRow(containing: name)
            XCTAssertTrue(primary.waitForExistence(timeout: 10))
            if !primary.isSelected {
                primary.tap()
                openSettings()
            }
        }
        openSettings()

        // The active account is listed.
        XCTAssertTrue(accountRow(containing: name).waitForExistence(timeout: 10))

        // Two groups on the disposable server: the Collection picker is shown
        // and switching keeps the app usable (the tab view is rebuilt).
        let picker = app.buttons["settings.collection"]
        XCTAssertTrue(picker.waitForExistence(timeout: 15))
        selectCollection(named: env["HOMEBOX_IT_SECOND_GROUP"] ?? "Atelier (test)")
        openSettings()

        // Add a second server account from the sheet, then switch between them.
        if let user2 = env["HOMEBOX_IT_USER2"], let password2 = env["HOMEBOX_IT_PASSWORD2"] {
            let name2 = env["HOMEBOX_IT_USER2_NAME"] ?? user2
            app.buttons["settings.addAccount"].tap()
            XCTAssertTrue(app.buttons["login.submit"].waitForExistence(timeout: 10))
            logIn(server: server, user: user2, password: password2)
            openSettings()
            XCTAssertTrue(accountRow(containing: name2).waitForExistence(timeout: 15))
            XCTAssertTrue(accountRow(containing: name).waitForExistence(timeout: 10))

            accountRow(containing: name2).tap()
            XCTAssertTrue(app.tabBars.buttons.element(boundBy: 2).waitForExistence(timeout: 15))
            openSettings()
            XCTAssertTrue(accountRow(containing: name2).waitForExistence(timeout: 10))

            accountRow(containing: name).tap()
            XCTAssertTrue(app.tabBars.buttons.element(boundBy: 2).waitForExistence(timeout: 15))
            openSettings()
            XCTAssertTrue(accountRow(containing: name).waitForExistence(timeout: 10))
        }
    }

    private func logIn(server: String, user: String, password: String) {
        let serverField = app.textFields["login.server"]
        XCTAssertTrue(serverField.waitForExistence(timeout: 10))
        serverField.tap()
        serverField.typeText(server)
        let userField = app.textFields["login.username"]
        userField.tap()
        userField.typeText(user)
        let passwordField = app.secureTextFields["login.password"]
        passwordField.tap()
        passwordField.typeText(password)
        app.buttons["login.submit"].tap()
    }

    private func openSettings() {
        let settings = app.tabBars.buttons.element(boundBy: 2)
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        for _ in 0..<3 {
            // After re-activating the session the tab bar can briefly report
            // as not hittable; a coordinate tap still reaches the gear tab.
            if settings.isHittable {
                settings.tap()
            } else {
                settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            if app.buttons["settings.addAccount"].waitForExistence(timeout: 5) { return }
        }
        XCTFail("Settings tab did not open")
    }

    private func accountRow(containing text: String) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS[cd] %@", text)).firstMatch
    }

    private func selectCollection(named name: String) {
        app.buttons["settings.collection"].tap()
        let option = app.buttons[name]
        if option.waitForExistence(timeout: 5) {
            option.tap()
        } else {
            let cell = app.tables.cells.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout: 5), "Collection option \(name) not found")
            cell.tap()
        }
    }
}
