import XCTest

/// Opt-in against public showRSS and Stremio services on a disposable simulator with a signed-in test account.
nonisolated final class ShowRSSLiveTests: XCTestCase {
    @MainActor func testPublicFeedAddsAndOffersSources() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CUE_SHOWRSS_LIVE"] == "1")
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launch()
        defer { app.terminate() }

        func focus(_ element: XCUIElement, by direction: XCUIRemote.Button, attempts: Int = 18) {
            for _ in 0..<attempts where !element.hasFocus { remote.press(direction) }
            XCTAssertTrue(element.hasFocus, "Could not focus \(element.identifier)")
        }
        let manage = app.buttons["home-showrss-feeds"]
        func openFeeds() {
            XCTAssertTrue(manage.waitForExistence(timeout: 20))
            let show = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "showrss-show-")).firstMatch
            if show.exists {
                for _ in 0..<8 where !show.hasFocus && !manage.hasFocus { remote.press(.up) }
                focus(manage, by: .right)
            } else {
                for _ in 0..<8 where !manage.hasFocus { remote.press(.up) }
                focus(manage, by: .down)
            }
            remote.press(.select)
        }

        try XCTSkipUnless(manage.waitForExistence(timeout: 20), "Sign in to Stremio on a dedicated test simulator first.")
        openFeeds()
        let url = app.secureTextFields["showrss-feed-url"]
        XCTAssertTrue(url.waitForExistence(timeout: 5))
        // Do not touch a simulator that already contains subscriptions.
        XCTAssertFalse(app.buttons["Remove feed"].exists)
        focus(url, by: .down)
        remote.press(.select)
        url.typeText("https://showrss.info/show/1952.rss")
        remote.press(.menu)
        let add = app.buttons["showrss-add-feed"]
        XCTAssertTrue(add.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["Lioness"].exists)
        focus(add, by: .down)
        remote.press(.select)
        let show = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "showrss-show-")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        focus(show, by: .up)
        remote.press(.select)
        let episode = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "episode-")).firstMatch
        XCTAssertTrue(episode.waitForExistence(timeout: 20))
        focus(episode, by: .down)
        remote.press(.select, forDuration: 1)
        let choose = app.cells.containing(.other, identifier: "Choose Source").firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        remote.press(.select)
        let release = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lioness ")).firstMatch
        XCTAssertTrue(release.waitForExistence(timeout: 25))
        remote.press(.menu)
        remote.press(.menu)
        openFeeds()
        let remove = app.buttons["Remove feed"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        focus(remove, by: .down)
        remote.press(.select)
        remote.press(.menu)
        XCTAssertFalse(show.exists)
    }
}
