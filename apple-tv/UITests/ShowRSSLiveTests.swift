import XCTest

/// Opt-in against public showRSS and Stremio services on a disposable guest simulator.
nonisolated final class ShowRSSLiveTests: XCTestCase {
    @MainActor func testPublicFeedAddsAndOpensSeries() throws {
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
        let manage = app.buttons["manage-addons"]
        func openFeeds() {
            XCTAssertTrue(manage.waitForExistence(timeout: 20))
            for _ in 0..<8 where !manage.hasFocus { remote.press(.up) }
            focus(manage, by: .down, attempts: 24)
            remote.press(.select)
            let official = app.buttons["addon-tab-Official"]
            XCTAssertTrue(official.waitForExistence(timeout: 10))
            let feeds = app.buttons["addon-tab-showRSS"]
            for _ in 0..<4 where !feeds.hasFocus { remote.press(.up) }
            focus(feeds, by: .left, attempts: 5)
            remote.press(.select)
        }

        openFeeds()
        let url = app.secureTextFields["showrss-feed-url"]
        XCTAssertTrue(url.waitForExistence(timeout: 5))
        // Do not touch a simulator that already contains subscriptions.
        XCTAssertFalse(app.buttons["Remove feed"].exists)
        focus(url, by: .down)
        remote.press(.select)
        url.typeText("https://showrss.info/show/1952.rss")
        remote.press(.menu)
        let preview = app.buttons["Preview feed"]
        focus(preview, by: .down)
        remote.press(.select)
        let add = app.buttons["Add feed"]
        XCTAssertTrue(add.waitForExistence(timeout: 60))
        XCTAssertTrue(app.staticTexts["Lioness"].exists)
        focus(add, by: .down)
        remote.press(.select)
        XCTAssertTrue(app.buttons["Remove feed"].waitForExistence(timeout: 5))
        remote.press(.menu)

        let recent = app.buttons["Recently released · showRSS"]
        XCTAssertTrue(recent.waitForExistence(timeout: 10))
        focus(recent, by: .up)
        remote.press(.select)
        let release = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lioness ")).firstMatch
        XCTAssertTrue(release.waitForExistence(timeout: 10))
        focus(release, by: .down)
        let releaseTitle = release.label
        let episode = try XCTUnwrap(releaseTitle.firstMatch(of: /\b([0-9]+)x([0-9]+)\b/))
        let seasonNumber = try XCTUnwrap(Int(episode.1))
        let episodeNumber = try XCTUnwrap(Int(episode.2))
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["Lioness"].waitForExistence(timeout: 25))
        XCTAssertTrue(app.buttons["All episodes"].waitForExistence(timeout: 20))
        let first = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "S[0-9]+ · E[0-9]+ · .*")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        focus(first, by: .down)
        remote.press(.up)
        let season = app.buttons[seasonNumber == 0 ? "Specials" : "Season \(seasonNumber)"]
        for _ in 0..<8 where !season.hasFocus { remote.press(.left) }
        focus(season, by: .right, attempts: 10)
        remote.press(.select)
        let prefix = "S\(seasonNumber) · E\(episodeNumber) · "
        let selectedEpisode = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
        XCTAssertTrue(selectedEpisode.waitForExistence(timeout: 10))
        focus(selectedEpisode, by: .down)
        remote.press(.select)
        XCTAssertTrue(app.buttons[releaseTitle].waitForExistence(timeout: 10))
        remote.press(.menu)
        remote.press(.menu)
        remote.press(.menu)
        openFeeds()
        let remove = app.buttons["Remove feed"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        focus(remove, by: .down)
        remote.press(.select)
        remote.press(.menu)
        XCTAssertFalse(recent.exists)
    }
}
