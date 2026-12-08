import XCTest

nonisolated final class ShowRSSDirectPlaybackTests: XCTestCase {
    @MainActor func testAddShowOpensFeedSetupAndRestoresFocus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launch()
        defer { app.terminate() }
        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        let addShow = app.buttons["home-showrss-feeds"]
        remote.press(.right)
        XCTAssertTrue(addShow.hasFocus, "Add a show should follow the last cover")
        remote.press(.select)
        XCTAssertTrue(app.secureTextFields["showrss-feed-url"].waitForExistence(timeout: 5))
        remote.press(.menu)
        let returnedToAdd = NSPredicate { _, _ in addShow.exists && addShow.hasFocus }
        expectation(for: returnedToAdd, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        remote.press(.left)
        XCTAssertTrue(show.hasFocus)
    }

    @MainActor func testHomeShelfFocusReachesBothEdgesWithoutOpeningAShow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42535"
        app.launchEnvironment["CUE_JOURNEY_HOME_SHELF"] = "1"
        app.launch()
        defer { app.terminate() }

        let first = app.buttons["showrss-show-tt0000100"]
        let last = app.buttons["showrss-show-tt0000107"]
        let addShow = app.buttons["home-showrss-feeds"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !first.hasFocus { remote.press(.down) }
        XCTAssertTrue(first.hasFocus, app.debugDescription)
        XCTAssertTrue(first.label.contains("A long title for the first show in the collection"))
        captureShelf(app, named: "Home shelf first show focused")

        for _ in 0..<7 where !last.hasFocus { remote.press(.right) }
        XCTAssertTrue(last.hasFocus, app.debugDescription)
        XCTAssertTrue(last.label.contains("Harbor"))
        captureShelf(app, named: "Home shelf last show focused")
        remote.press(.right)
        XCTAssertTrue(addShow.hasFocus, app.debugDescription)
        captureShelf(app, named: "Home shelf add show focused")
        XCTAssertTrue(app.staticTexts["Your shows"].exists)
        XCTAssertFalse(app.buttons["source-show-controls"].exists)
        XCTAssertFalse(app.secureTextFields["showrss-feed-url"].exists)

        for _ in 0..<8 where !first.hasFocus { remote.press(.left) }
        XCTAssertTrue(first.hasFocus, app.debugDescription)
    }

    @MainActor private func captureShelf(_ app: XCUIApplication, named name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor func testRetryKeepsAnUnmatchedEpisodeSelected() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launch()
        defer { app.terminate() }

        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        remote.press(.select)
        let filter = app.buttons["episode-source-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        // The large title header can initially focus an action above the filter.
        for _ in 0..<10 where !filter.hasFocus { remote.press(.down) }
        for _ in 0..<10 where !filter.hasFocus { remote.press(.up) }
        XCTAssertTrue(filter.hasFocus)
        remote.press(.select)

        let episode = app.buttons["episode-tt0000042:1:1"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        for _ in 0..<8 where !episode.hasFocus { remote.press(.down) }
        XCTAssertTrue(episode.hasFocus)
        remote.press(.select)

        let retry = app.buttons["retry-episode-sources"]
        let identity = app.staticTexts["Season 1 · Episode 1"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertTrue(identity.exists)
        let feedSetup = app.buttons["Add showRSS feed"]
        for _ in 0..<8 where !feedSetup.hasFocus { remote.press(.down) }
        XCTAssertTrue(feedSetup.hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.secureTextFields["showrss-feed-url"].waitForExistence(timeout: 10))
        remote.press(.menu)
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(identity.exists)

        let addonSetup = app.buttons["add-sources"]
        for _ in 0..<8 where !addonSetup.hasFocus { remote.press(.down) }
        for _ in 0..<8 where !addonSetup.hasFocus { remote.press(.up) }
        XCTAssertTrue(addonSetup.hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.buttons["addon-tab-Installed"].waitForExistence(timeout: 10))
        remote.press(.menu)
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(identity.exists)
        XCTAssertFalse(app.buttons["source-show-controls"].exists)

        for _ in 0..<2 {
            XCTAssertTrue(retry.waitForExistence(timeout: 15))
            XCTAssertTrue(identity.exists)
            for _ in 0..<8 where !retry.hasFocus { remote.press(.down) }
            for _ in 0..<8 where !retry.hasFocus { remote.press(.up) }
            XCTAssertTrue(retry.hasFocus)
            remote.press(.select)
        }
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertTrue(identity.exists)
        XCTAssertFalse(app.buttons["source-show-controls"].exists)
    }

    @MainActor func testInstallSourceAndPlayTheSameEpisode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42531"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launch()
        defer { app.terminate() }

        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        remote.press(.select)
        let filter = app.buttons["episode-source-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        for _ in 0..<10 where !filter.hasFocus { remote.press(.down) }
        for _ in 0..<10 where !filter.hasFocus { remote.press(.up) }
        XCTAssertTrue(filter.hasFocus)
        remote.press(.select)

        let episode = app.buttons["episode-tt0000042:1:1"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        for _ in 0..<8 where !episode.hasFocus { remote.press(.down) }
        XCTAssertTrue(episode.hasFocus)
        remote.press(.select)

        let retry = app.buttons["retry-episode-sources"]
        let identity = app.staticTexts["Season 1 · Episode 1"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertTrue(identity.exists)
        let setup = app.buttons["add-sources"]
        for _ in 0..<8 where !setup.hasFocus { remote.press(.down) }
        XCTAssertTrue(setup.hasFocus)
        remote.press(.select)

        let custom = app.buttons["addon-tab-Manifest URL"]
        XCTAssertTrue(custom.waitForExistence(timeout: 10))
        for _ in 0..<8 where !custom.hasFocus { remote.press(.up) }
        for _ in 0..<8 where !custom.hasFocus { remote.press(.right) }
        XCTAssertTrue(custom.hasFocus, app.debugDescription)
        remote.press(.select)
        let field = app.textFields["addon-manifest-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        for _ in 0..<8 where !field.hasFocus { remote.press(.down) }
        XCTAssertTrue(field.hasFocus)
        remote.press(.select)
        field.typeText("http://127.0.0.1:42531/recovery/manifest.json")
        remote.press(.menu)
        let preview = app.buttons["Preview add-on"]
        for _ in 0..<8 where !preview.hasFocus { remote.press(.down) }
        XCTAssertTrue(preview.hasFocus)
        remote.press(.select)
        let install = app.buttons["install-addon"]
        XCTAssertTrue(install.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !install.hasFocus { remote.press(.up) }
        for _ in 0..<8 where !install.hasFocus { remote.press(.down) }
        XCTAssertTrue(install.hasFocus)
        remote.press(.select)
        XCTAssertTrue(app.staticTexts["addon-installed"].waitForExistence(timeout: 10))
        let done = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "addon-manager-back", "Done")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        for _ in 0..<8 where !done.hasFocus { remote.press(.down) }
        XCTAssertTrue(done.hasFocus)
        remote.press(.select)

        XCTAssertTrue(identity.waitForExistence(timeout: 10), app.debugDescription)
        let playerControls = app.buttons["source-show-controls"]
        XCTAssertFalse(playerControls.exists)
        let recovered = app.buttons["Owned recovered episode"]
        XCTAssertTrue(recovered.waitForExistence(timeout: 10), app.debugDescription)
        remote.press(.menu)
        let primary = app.buttons["title-primary-play"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(primary.label, "Play first episode")
        XCTAssertTrue(episode.hasFocus)
        let episodeShortcut = app.buttons["title-episodes"]
        for _ in 0..<8 where !primary.hasFocus && !episodeShortcut.hasFocus { remote.press(.up) }
        if episodeShortcut.hasFocus { remote.press(.left) }
        XCTAssertTrue(primary.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(playerControls.waitForExistence(timeout: 25), app.debugDescription)
        remote.press(.up)
        XCTAssertTrue(identity.exists)
        let clock = app.staticTexts["source-playback-time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 3 }, evaluatedWith: nil)
        waitForExpectations(timeout: 15)
    }

    @MainActor func testSourceFilterStaysSelectedInAnUnmatchedSeason() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42537"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launch()
        defer { app.terminate() }

        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        remote.press(.select)

        let matched = app.buttons["episode-tt0000042:2:2"]
        XCTAssertTrue(matched.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(matched.label.contains("Season 2, episode 2"))
        XCTAssertTrue(matched.label.contains("An owned playback sample for season 2, episode 2."))
        XCTAssertTrue(matched.label.contains("Source found"))

        let filter = app.buttons["episode-source-filter"]
        XCTAssertTrue(filter.waitForExistence(timeout: 10))
        XCTAssertEqual(filter.label, "All episodes")
        let first = app.buttons["Season 1"]
        let second = app.buttons["Season 2"]
        for _ in 0..<10 where !first.hasFocus && !second.hasFocus { remote.press(.down) }
        for _ in 0..<10 where !first.hasFocus && !second.hasFocus { remote.press(.up) }
        if second.hasFocus { remote.press(.left) }
        XCTAssertTrue(first.hasFocus, app.debugDescription)
        remote.press(.select)

        let empty = app.staticTexts["No matched episodes here. Try another season or show all episodes."]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        XCTAssertEqual(filter.label, "All episodes")
        XCTAssertTrue(filter.hasFocus)
        let allSeasons = app.buttons["All seasons"]
        for _ in 0..<2 {
            for _ in 0..<8 where !second.hasFocus && !allSeasons.hasFocus { remote.press(.up) }
            if allSeasons.hasFocus { remote.press(.right) }
            XCTAssertTrue(second.hasFocus, app.debugDescription)
            remote.press(.select)
            XCTAssertTrue(matched.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(empty.exists)
            XCTAssertEqual(filter.label, "All episodes")

            for _ in 0..<8 where !first.hasFocus && !allSeasons.hasFocus { remote.press(.up) }
            if allSeasons.hasFocus { remote.press(.right) }
            XCTAssertTrue(first.hasFocus, app.debugDescription)
            remote.press(.select)
            XCTAssertTrue(empty.waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(matched.exists)
            XCTAssertTrue(filter.hasFocus)
        }
        let unmatched = app.buttons["episode-tt0000042:1:1"]
        XCTAssertFalse(unmatched.exists)
        remote.press(.select)
        XCTAssertTrue(unmatched.waitForExistence(timeout: 10))
        XCTAssertTrue(unmatched.label.contains("Season 1, episode 1"))
        XCTAssertTrue(unmatched.label.contains("Check sources"))
        XCTAssertFalse(unmatched.label.contains("Source found"))
        XCTAssertEqual(filter.label, "Episodes with sources")
    }

    @MainActor func testSingleSelectionPlaysMatchedFile() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_STORAGE"] = UUID().uuidString
        app.launch()
        defer {
            app.terminate()
            app.launchEnvironment["CUE_JOURNEY_CLEAR_STORAGE"] = "1"
            app.launch()
            _ = app.staticTexts["Journey storage cleared"].waitForExistence(timeout: 10)
            app.terminate()
        }

        let show = app.buttons["showrss-show-tt0000042"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["playback-lab-open"].exists)
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        remote.press(.select)

        let primary = app.buttons["title-primary-play"]
        XCTAssertTrue(primary.waitForExistence(timeout: 10))
        XCTAssertEqual(primary.label, "Play S2 · E2")

        let episode = app.buttons["episode-tt0000042:2:2"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        XCTAssertTrue(episode.label.contains("Source found"))
        let shortcut = app.buttons["title-episodes"]
        XCTAssertTrue(shortcut.exists)
        for _ in 0..<12 where !primary.hasFocus && !shortcut.hasFocus { remote.press(.down) }
        for _ in 0..<12 where !primary.hasFocus && !shortcut.hasFocus { remote.press(.up) }
        if primary.hasFocus { remote.press(.right) }
        XCTAssertTrue(shortcut.hasFocus, app.debugDescription)
        remote.press(.select)
        let focused = NSPredicate { _, _ in episode.hasFocus }
        expectation(for: focused, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        remote.press(.select)

        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 25))
        remote.press(.up)
        let clock = app.staticTexts["source-playback-time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let advancing = NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 3 }
        expectation(for: advancing, evaluatedWith: nil)
        waitForExpectations(timeout: 15)
        remote.press(.menu)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 5))
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let sample = try XCTUnwrap(image.cropping(to: CGRect(x: image.width / 2, y: image.height / 3, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertLessThan(rgba[0], 40)
        XCTAssertGreaterThan(rgba[1], 70, "Only the matched episode has a green decoded frame")
        XCTAssertLessThan(rgba[2], 40)
        remote.press(.menu)
        let restored = NSPredicate { _, _ in episode.exists && episode.hasFocus }
        expectation(for: restored, evaluatedWith: nil)
        waitForExpectations(timeout: 10)

        app.terminate()
        app.launch()
        let resume = app.buttons["showrss-resume-tt0000042:2:2"]
        XCTAssertTrue(resume.waitForExistence(timeout: 20), app.debugDescription)
        for _ in 0..<8 where !resume.hasFocus { remote.press(.down) }
        XCTAssertTrue(resume.hasFocus)
        XCTAssertTrue(resume.label.contains("1 min left"))
        let home = XCTAttachment(screenshot: app.screenshot())
        home.name = "Continue Watching with episode progress"
        home.lifetime = .keepAlways
        add(home)
        remote.press(.select)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 25))
        remote.press(.up)
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(clock.playbackSeconds ?? 0, 3)
        remote.press(.menu)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 5))
        remote.press(.menu)

        XCTAssertTrue(show.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(primary.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(primary.label, "Resume")
        for _ in 0..<8 where !primary.hasFocus { remote.press(.down) }
        for _ in 0..<8 where !primary.hasFocus { remote.press(.up) }
        XCTAssertTrue(primary.hasFocus, app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 15), app.debugDescription)
        remote.press(.up)
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(clock.playbackSeconds ?? 0, 3)
        XCTAssertTrue(app.staticTexts["Season 2 · Episode 2"].exists)
        let restart = app.buttons["Start from beginning"]
        XCTAssertTrue(restart.exists, app.debugDescription)
        for _ in 0..<8 where !restart.hasFocus { remote.press(.right) }
        XCTAssertTrue(restart.hasFocus, app.debugDescription)
        remote.press(.select)
        let restarted = NSPredicate { _, _ in
            guard clock.exists, let seconds = clock.playbackSeconds else { return false }
            return seconds < 3
        }
        expectation(for: restarted, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
    }
}
