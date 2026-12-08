import XCTest

/// Run on an isolated guest simulator; never changes a real account collection.
nonisolated final class AddonManagerTests: XCTestCase {
    @MainActor func testInstalledListAndCustomManifestNavigation() throws {
        let app = XCUIApplication()
        app.launch()
        defer { app.terminate() }
        let manage = app.buttons["manage-addons"]
        XCTAssertTrue(manage.waitForExistence(timeout: 20))
        for _ in 0..<30 where !manage.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(manage.hasFocus)
        XCUIRemote.shared.press(.select)
        let refresh = app.buttons["refresh-addons"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        XCTAssertFalse(refresh.isEnabled)
        XCTAssertTrue(app.staticTexts["installed-addon-count"].exists)
        XCTAssertTrue(app.buttons["addon-tab-Official"].exists)
        XCTAssertTrue(app.buttons["addon-tab-Community"].exists)
        let custom = app.buttons["addon-tab-Manifest URL"]
        for _ in 0..<8 where !custom.hasFocus { XCUIRemote.shared.press(.up) }
        for _ in 0..<4 where !custom.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(custom.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.textFields["addon-manifest-url"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Preview add-on"].isEnabled)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
    }
}
