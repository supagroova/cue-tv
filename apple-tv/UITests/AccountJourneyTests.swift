import XCTest
import CoreFoundation

/// Opt-in; requires scripts/fixtures/check-account-journey.sh.
nonisolated final class AccountJourneyTests: XCTestCase {
    @MainActor func testRejectedPasswordCanRetryThenBrowseLibraryAndSignOut() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"] = UUID().uuidString
        registerCleanup(app)
        app.launch()
        let open = app.buttons["Sign in again"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        try focus(open, direction: .down)
        XCUIRemote.shared.press(.select)
        let email = app.textFields["account-refresh-email"]
        let password = app.secureTextFields["account-refresh-password"]
        let submit = app.buttons["account-refresh-submit"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        try focus(email, direction: .up)
        XCUIRemote.shared.press(.select)
        email.typeText("fixture@example.test")
        XCUIRemote.shared.press(.menu)
        try enterPassword("wrong-password", field: password, direction: .down)
        try focus(submit, direction: .down)
        XCUIRemote.shared.press(.select)
        let error = app.staticTexts["account-refresh-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "Check your email and password, then try again.")
        XCTAssertFalse(submit.isEnabled, "A rejected attempt must clear the password before another submission")
        try enterPassword("replacement-password", field: password, direction: .up)
        try focus(submit, direction: .down)
        XCUIRemote.shared.press(.select)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: submit)
        waitForExpectations(timeout: 10)
        let browseAnyway = app.buttons["Browse anyway"]
        if browseAnyway.exists {
            try focus(browseAnyway, direction: .down)
            XCUIRemote.shared.press(.select)
        }
        XCTAssertTrue(app.buttons["My library"].waitForExistence(timeout: 5))
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: open)
        waitForExpectations(timeout: 10)
        let library = app.buttons["My library"]
        try focusNavigation(library, in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Owned account title"].waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Recovered account library"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.menu)
        try openSettings(app)
        let signOut = app.buttons["stremio-logout"]
        try focus(signOut, direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Sign in to Stremio"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Sign in to Stremio"].exists)
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_EXPECT_EMPTY"] = "1"
    }

    @MainActor func testGuestCanRejectThenAdoptAccountAndSignOut() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIRST_SIGN_IN"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"] = UUID().uuidString
        registerCleanup(app)
        app.launch()
        let open = app.buttons["Sign in to Stremio"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["My library"].exists)
        XCTAssertFalse(app.buttons["playback-lab-open"].exists)
        try focus(open, direction: .down)
        XCUIRemote.shared.press(.select)
        let email = app.textFields["account-signin-email"]
        let password = app.secureTextFields["account-signin-password"]
        let submit = app.buttons["account-signin-submit"]
        XCTAssertTrue(email.waitForExistence(timeout: 10))
        try focus(email, direction: .down)
        XCUIRemote.shared.press(.select)
        email.typeText("fixture@example.test")
        XCUIRemote.shared.press(.menu)
        try enterPassword("wrong-password", field: password, direction: .down)
        try focus(submit, direction: .down)
        XCUIRemote.shared.press(.select)
        let error = app.staticTexts["account-signin-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        XCTAssertEqual(error.label, "Sign-in failed. Check your details and connection, then try again.")
        XCTAssertFalse(submit.isEnabled)
        try enterPassword("fixture-password", field: password, direction: .up)
        try focus(submit, direction: .down)
        XCUIRemote.shared.press(.select)
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: submit)
        waitForExpectations(timeout: 10)
        let browseAnyway = app.buttons["Browse anyway"]
        XCTAssertTrue(browseAnyway.waitForExistence(timeout: 10))
        let addFeed = app.buttons["Add a showRSS feed"]
        let addAddon = app.buttons["Set up a Stremio stream add-on"]
        XCTAssertTrue(addFeed.exists)
        XCTAssertTrue(addFeed.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.secureTextFields["showrss-feed-url"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(addFeed.waitForExistence(timeout: 5))
        XCTAssertTrue(addFeed.hasFocus)
        try focus(addAddon, direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["Community add-ons are maintained by their authors."].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(addAddon.waitForExistence(timeout: 5))
        XCTAssertTrue(addAddon.hasFocus)
        try focus(browseAnyway, direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["My library"].waitForExistence(timeout: 10))
        try focus(app.buttons["Search"], direction: .right)
        XCUIRemote.shared.press(.select)
        try focus(app.buttons["Browse catalogs"], direction: .down)
        XCUIRemote.shared.press(.select)
        let catalog = app.buttons["browse-catalog-Owned-movie"]
        try focus(catalog, direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Owned account title"].waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Signed-in account catalog"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
        try openSettings(app)
        let signOut = app.buttons["stremio-logout"]
        try focus(signOut, direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Sign in to Stremio"].waitForExistence(timeout: 10))
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_EXPECT_EMPTY"] = "1"
    }

    @MainActor func testFirstStreamAddonOpensHomeWithoutSigningInAgain() throws {
        continueAfterFailure = false
        let app = try signInForFirstSource()
        let remote = XCUIRemote.shared

        try focus(app.buttons["Set up a Stremio stream add-on"], direction: .down)
        remote.press(.select)
        let manifestTab = app.buttons["addon-tab-Manifest URL"]
        XCTAssertTrue(manifestTab.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !manifestTab.hasFocus { remote.press(.up) }
        try focus(manifestTab, direction: .right)
        remote.press(.select)
        let field = app.textFields["addon-manifest-url"]
        try focus(field, direction: .down)
        remote.press(.select)
        field.typeText("https://api.strem.io/fixture/stream-addon/manifest.json")
        remote.press(.menu)
        try focus(app.buttons["Preview add-on"], direction: .down)
        remote.press(.select)

        let install = app.buttons["install-addon"]
        XCTAssertTrue(install.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !install.hasFocus { remote.press(.up) }
        try focus(install, direction: .down)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["addon-installed"].waitForExistence(timeout: 10))
        let done = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "addon-manager-back", "Done")).firstMatch
        try focus(done, direction: .down)
        remote.press(.select)

        XCTAssertTrue(app.buttons["My library"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["Browse anyway"].exists)
        XCTAssertFalse(app.buttons["Sign in to Stremio"].exists)
        try openSettings(app)
        XCTAssertTrue(app.buttons["stremio-logout"].exists)
    }

    @MainActor func testFirstMatchedFeedOpensHomeWithoutSigningInAgain() throws {
        continueAfterFailure = false
        let app = try signInForFirstSource()
        let remote = XCUIRemote.shared
        let addFeed = app.buttons["Add a showRSS feed"]
        try focus(addFeed, direction: .down)
        remote.press(.select)
        try saveFirstFeed("424241", expectedMatches: 0, in: app)
        XCTAssertTrue(app.staticTexts["Feed added. There are no matched episodes yet."].waitForExistence(timeout: 5))
        remote.press(.menu)
        XCTAssertTrue(addFeed.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(addFeed.hasFocus)
        remote.press(.select)
        try saveFirstFeed("424242", expectedMatches: 1, in: app)

        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(show.label.contains("Owned account series"))
        XCTAssertTrue(app.buttons["My library"].exists)
        XCTAssertFalse(app.buttons["Browse anyway"].exists)
        XCTAssertFalse(app.buttons["Sign in to Stremio"].exists)
    }

    @MainActor private func saveFirstFeed(_ id: String, expectedMatches: Int, in app: XCUIApplication) throws {
        let remote = XCUIRemote.shared
        let field = app.secureTextFields["showrss-feed-url"]
        try focus(field, direction: .down)
        remote.press(.select)
        field.typeText("https://showrss.info/show/\(id).rss")
        remote.press(.menu)
        let add = app.buttons["showrss-add-feed"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1 releases · \(expectedMatches) matched shows"].exists)
        try focus(add, direction: .down)
        remote.press(.select)
    }

    @MainActor private func signInForFirstSource() throws -> XCUIApplication {
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIRST_SIGN_IN"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"] = UUID().uuidString
        registerCleanup(app)
        app.launch()
        try focus(app.buttons["Sign in to Stremio"], direction: .down)
        remote.press(.select)
        let email = app.textFields["account-signin-email"]
        try focus(email, direction: .down)
        remote.press(.select)
        email.typeText("fixture@example.test")
        remote.press(.menu)
        try enterPassword("fixture-password", field: app.secureTextFields["account-signin-password"], direction: .down)
        try focus(app.buttons["account-signin-submit"], direction: .down)
        remote.press(.select)

        return app
    }

    @MainActor func testUnreadableSelectionRequiresConfirmationAndReturnsToGuest() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_INVALID_SELECTION"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"] = UUID().uuidString
        registerCleanup(app)
        app.launch()
        let reset = app.buttons["reset-account-selection"]
        XCTAssertTrue(reset.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Sign in to Stremio"].exists)
        try focus(reset, direction: .down)
        XCUIRemote.shared.press(.select)
        let confirm = app.buttons["Reset selection"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Unreadable account selection confirmation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        try focus(app.buttons["Cancel"].firstMatch, direction: .left)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Sign in to Stremio"].exists)
        try focus(reset, direction: .up)
        XCUIRemote.shared.press(.select)
        try focus(confirm, direction: .right)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Sign in to Stremio"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["My library"].exists)
        XCTAssertFalse(reset.exists)
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_EXPECT_EMPTY"] = "1"
    }

    @MainActor func testFailedCredentialSaveRetainsPendingLibraryAndCanRetry() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_FAILED_SAVE"] = "1"
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"] = UUID().uuidString
        registerCleanup(app)
        app.launch()
        let open = app.buttons["Sign in again"]
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        for attempt in 0..<2 {
            try focus(open, direction: .down)
            XCUIRemote.shared.press(.select)
            let email = app.textFields["account-refresh-email"]
            let password = app.secureTextFields["account-refresh-password"]
            let submit = app.buttons["account-refresh-submit"]
            XCTAssertTrue(email.waitForExistence(timeout: 10))
            try focus(email, direction: .up)
            XCUIRemote.shared.press(.select)
            email.typeText("fixture@example.test")
            XCUIRemote.shared.press(.menu)
            try enterPassword("replacement-password", field: password, direction: .down)
            try focus(submit, direction: .down)
            XCUIRemote.shared.press(.select)
            if attempt == 0 {
                let error = app.staticTexts["account-refresh-error"]
                XCTAssertTrue(error.waitForExistence(timeout: 10))
                XCTAssertEqual(error.label, "Sign-in could not be saved. Your pending changes have been kept.")
                XCTAssertFalse(submit.isEnabled, "Failed save must clear the submitted password")
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "Credential save failure retains pending changes"
                screenshot.lifetime = .keepAlways
                add(screenshot)
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(open.waitForExistence(timeout: 10))
                let namespace = try XCTUnwrap(app.launchEnvironment["CUE_ACCOUNT_JOURNEY_STORAGE"])
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                    CFNotificationName("cue.account.restore.\(namespace)" as CFString), nil, nil, true)
            } else {
                expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: submit)
                waitForExpectations(timeout: 10)
            }
        }
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: open)
        waitForExpectations(timeout: 10)
        let browseAnyway = app.buttons["Browse anyway"]
        if browseAnyway.exists {
            try focus(browseAnyway, direction: .down)
            XCUIRemote.shared.press(.select)
        }
        XCTAssertTrue(app.buttons["My library"].waitForExistence(timeout: 5))
        try focusNavigation(app.buttons["My library"], in: app)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Owned account title"].waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.menu)
        try openSettings(app)
        try focus(app.buttons["stremio-logout"], direction: .down)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Sign in to Stremio"].waitForExistence(timeout: 10))
        app.launchEnvironment["CUE_ACCOUNT_JOURNEY_EXPECT_EMPTY"] = "1"
    }

    @MainActor private func openSettings(_ app: XCUIApplication) throws {
        let settings = app.buttons["Settings"]
        try focusNavigation(settings, in: app)
        XCUIRemote.shared.press(.select)
    }

    @MainActor private func focusNavigation(_ target: XCUIElement, in app: XCUIApplication) throws {
        for _ in 0..<8 where !target.hasFocus { XCUIRemote.shared.press(.up) }
        if target.hasFocus { return }
        let home = app.buttons["Home"]
        try focus(home, direction: .left)
        try focus(target, direction: .right)
    }

    private enum NavigationFailure: Error { case missingElement, missingFocus }

    @MainActor private func registerCleanup(_ app: XCUIApplication) {
        addTeardownBlock { @MainActor () async throws in
            app.terminate()
            app.launchEnvironment["CUE_ACCOUNT_JOURNEY_CLEAR"] = "1"
            app.launch()
            XCTAssertTrue(app.staticTexts["Account journey storage cleared"].waitForExistence(timeout: 10))
            app.terminate()
        }
    }
    @MainActor private func focus(_ element: XCUIElement, direction: XCUIRemote.Button) throws {
        guard element.waitForExistence(timeout: 5) else {
            XCTFail("Expected navigation element is missing")
            throw NavigationFailure.missingElement
        }
        for _ in 0..<16 where !element.hasFocus { XCUIRemote.shared.press(direction) }
        guard element.hasFocus else {
            XCTFail("Remote navigation did not focus the expected element")
            throw NavigationFailure.missingFocus
        }
    }
    @MainActor private func enterPassword(_ value: String, field: XCUIElement, direction: XCUIRemote.Button) throws {
        try focus(field, direction: direction)
        XCUIRemote.shared.press(.select)
        field.typeText(value)
        XCUIRemote.shared.press(.menu)
    }
}
