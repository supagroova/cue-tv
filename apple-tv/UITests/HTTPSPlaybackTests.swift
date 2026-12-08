import XCTest

/// Opt-in transport proof; requires the isolated TLS fixture server and simulator trust setup.
nonisolated final class HTTPSPlaybackTests: XCTestCase {
    @MainActor func testTrustedHTTPSAdvancesPausesSeeksAndCloses() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_HTTPS_TEST_FIXTURE"] = "1"
        app.launch()
        let controls = app.buttons["source-show-controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 15))
        XCTAssertTrue(controls.hasFocus)
        XCUIRemote.shared.press(.select)
        let clock = app.staticTexts["source-playback-time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 15))
        let advanced = NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 5 }
        expectation(for: advanced, evaluatedWith: nil)
        waitForExpectations(timeout: 20)
        XCTAssertFalse(app.staticTexts["source-playback-error"].exists)
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = "Trusted HTTPS playback"
        frame.lifetime = .keepAlways
        add(frame)
        let pause = app.buttons["Pause"]
        if app.buttons["Back 10 seconds"].hasFocus { XCUIRemote.shared.press(.right) }
        for _ in 0..<4 where !pause.hasFocus { XCUIRemote.shared.press(.left) }
        XCTAssertTrue(pause.hasFocus)
        XCUIRemote.shared.press(.select)
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 3))
        let pausedAt = clock.label
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in clock.label != pausedAt }, object: nil)
        moved.isInverted = true
        wait(for: [moved], timeout: 0.5)
        XCUIRemote.shared.press(.left)
        XCTAssertTrue(app.buttons["Back 10 seconds"].hasFocus)
        XCUIRemote.shared.press(.select)
        expectation(for: NSPredicate { _, _ in clock.playbackSeconds == 0 }, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(resume.hasFocus)
        XCUIRemote.shared.press(.select)
        expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 1 }, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCUIRemote.shared.press(.menu)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["Sign in to Stremio"].waitForExistence(timeout: 5))
        XCTAssertFalse(clock.exists)
    }
    @MainActor func testBufferingPatternReturnsDuringNetworkStallAndClears() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CUE_HTTPS_TEST_FIXTURE"] = "1"
        app.launchEnvironment["CUE_HTTPS_TEST_STALL"] = "1"
        app.launch()
        defer { app.terminate() }
        let controls = app.buttons["source-show-controls"]
        XCTAssertTrue(controls.waitForExistence(timeout: 10))
        XCUIRemote.shared.press(.up)
        let clock = app.staticTexts["source-playback-time"]
        let buffering = app.staticTexts["source-buffering"]
        expectation(for: NSPredicate { _, _ in
            clock.exists && (clock.playbackSeconds ?? 0) >= 1 && !buffering.exists
        }, evaluatedWith: nil)
        waitForExpectations(timeout: 12)

        XCTAssertTrue(buffering.waitForExistence(timeout: 18))
        XCTAssertEqual(buffering.label, "Buffering video…")
        let heldPosition = clock.playbackSeconds ?? 0
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = "Broadcast test pattern during a network stall"
        frame.lifetime = .keepAlways
        add(frame)
        expectation(for: NSPredicate { _, _ in
            !buffering.exists && clock.exists && (clock.playbackSeconds ?? 0) > heldPosition
        }, evaluatedWith: nil)
        waitForExpectations(timeout: 22)
        XCTAssertFalse(app.staticTexts["source-playback-error"].exists)
    }

    @MainActor func testUntrustedHTTPSCannotStartPlayback() throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_HTTPS_TEST_FIXTURE"] = "1"
        app.launchEnvironment["CUE_HTTPS_TEST_UNTRUSTED"] = "1"
        app.launch()
        let failure = app.staticTexts["source-playback-error"]
        let clock = app.staticTexts["source-playback-time"]
        let controls = app.buttons["source-show-controls"]
        let opened = NSPredicate { _, _ in failure.exists || controls.exists }
        expectation(for: opened, evaluatedWith: nil)
        waitForExpectations(timeout: 15)
        if controls.exists { XCUIRemote.shared.press(.up) }
        let outcome = NSPredicate { _, _ in
            failure.exists || (clock.exists && (clock.playbackSeconds ?? 0) > 0)
        }
        expectation(for: outcome, evaluatedWith: nil)
        waitForExpectations(timeout: 35)
        XCTAssertTrue(failure.exists, "An untrusted certificate must never produce advancing video")
        XCTAssertFalse(clock.exists)
    }
}
