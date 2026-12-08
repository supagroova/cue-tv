import XCTest
import CoreGraphics
import CoreFoundation

/// Opt-in: scripts/fixtures/serve-addon.py supplies real Stremio protocol resources.
nonisolated final class StandaloneJourneyTests: XCTestCase {
    @MainActor func testShowRSSReleasePlaysAndResumes() throws {
        continueAfterFailure = false
        try journey(play: true, resume: true, relaunch: true, feed: true)
    }
    @MainActor func testBackRestoresSelectedEpisodeAndTitle() throws { try journey(play: false) }
    @MainActor func testSelectedEpisodePlaysFromPeerAndCloses() throws { try journey(play: true, resume: true) }
    @MainActor func testHomeInterruptionReturnsToSourceAndPreservesResume() throws { try journey(play: true, resume: true, background: true) }
    @MainActor func testPeriodicProgressSurvivesAbruptTermination() throws { try journey(play: true, resume: true, relaunch: true, abrupt: true) }
    @MainActor func testProgressSurvivesProcessRelaunch() throws { try journey(play: true, resume: true, relaunch: true) }
    @MainActor func testStreamSubtitleAppearsAndCanBeTurnedOff() throws { try journey(play: true, captions: true) }
    @MainActor func testSeasonFilterPreservesEpisodeSelectionAndBackFocus() throws { try journey(play: false, filterSeason: true) }
    @MainActor func testMovieWithoutEpisodesChoosesSourceAndRestoresFocus() throws { try movieJourney(library: false) }
    @MainActor func testMovieLibraryMembershipCanBeAddedAndRemoved() throws { try movieJourney(library: true) }
    @MainActor func testSavedFilmReopensFromLibraryAndRemovalUpdatesList() throws { try movieJourney(library: true, browseLibrary: true) }
    @MainActor func testFilmWatchedStateCanBeChangedAndSurvivesReturningToDetails() throws { try movieJourney(library: false, watched: true) }
    @MainActor func testMovieWithSeveralSourcesOffersAChoice() throws { try movieJourney(library: false, multiple: true) }

    @MainActor func testProviderFailureOffersRetry() throws {
        try movieJourney(library: false, outcome: ("Unavailable film", "Sources unavailable"))
    }

    @MainActor func testUnsupportedSourcesHaveTheirOwnExplanation() throws {
        try movieJourney(library: false, outcome: ("Unsupported film", "These sources use unsupported formats"))
    }

    @MainActor func testPlayableSourceOnLaterPageDoesNotShowAMiss() throws {
        try movieJourney(library: false, outcome: ("Later source film", nil))
    }

    @MainActor func testPlayableProviderSurvivesAnotherProviderFailure() throws {
        try movieJourney(library: false, partialProvider: true)
    }

    @MainActor func testBackDuringSourceLookupNeverStartsPlayback() throws {
        try movieJourney(library: false, leaveLookup: .back)
    }

    @MainActor func testHomeDuringSourceLookupNeverStartsPlayback() throws {
        try movieJourney(library: false, leaveLookup: .home)
    }

    private enum LookupExit { case back, home }

    @MainActor private func movieJourney(library: Bool, browseLibrary: Bool = false, watched: Bool = false,
                                         multiple: Bool = false, outcome: (title: String, message: String?)? = nil,
                                         partialProvider: Bool = false, leaveLookup: LookupExit? = nil) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        if leaveLookup != nil { app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42533" }
        if multiple { app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42529" }
        if outcome != nil || partialProvider { app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42531" }
        if partialProvider { app.launchEnvironment["CUE_JOURNEY_PARTIAL_PROVIDER"] = "1" }
        app.launch()
        openCatalogBrowser(app)
        let catalog = app.buttons["browse-catalog-Owned films-movie"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 20))
        for _ in 0..<8 where !catalog.hasFocus { XCUIRemote.shared.press(.down) }
        for _ in 0..<8 where !catalog.hasFocus { XCUIRemote.shared.press(.up) }
        XCTAssertTrue(catalog.hasFocus)
        XCUIRemote.shared.press(.select)
        let title = app.buttons[partialProvider ? "Unavailable film" : outcome?.title ?? "Owned film"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let first = app.buttons["Owned film"]
        for _ in 0..<8 where !title.hasFocus && !first.hasFocus { XCUIRemote.shared.press(.down) }
        for _ in 0..<8 where !title.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(title.hasFocus)
        XCUIRemote.shared.press(.select)
        if library {
            let add = app.buttons["Add to library"]
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            for _ in 0..<8 where !add.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(add.hasFocus)
            XCUIRemote.shared.press(.select)
            if browseLibrary {
                XCTAssertTrue(app.buttons["Remove from library"].waitForExistence(timeout: 5))
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(title.waitForExistence(timeout: 5))
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(catalog.waitForExistence(timeout: 5))
                XCTAssertTrue(catalog.hasFocus)
                XCUIRemote.shared.press(.menu)
                let myLibrary = app.buttons["My library"]
                XCTAssertTrue(myLibrary.waitForExistence(timeout: 5))
                for _ in 0..<8 where !myLibrary.hasFocus { XCUIRemote.shared.press(.up) }
                for _ in 0..<4 where !myLibrary.hasFocus { XCUIRemote.shared.press(.left) }
                for _ in 0..<4 where !myLibrary.hasFocus { XCUIRemote.shared.press(.right) }
                XCTAssertTrue(myLibrary.hasFocus)
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(title.waitForExistence(timeout: 5))
                for _ in 0..<8 where !title.hasFocus { XCUIRemote.shared.press(.down) }
                XCTAssertTrue(title.hasFocus)
                XCUIRemote.shared.press(.select)
                XCTAssertTrue(app.staticTexts["Owned film without episode metadata"].waitForExistence(timeout: 5))
            }
            let remove = app.buttons["Remove from library"]
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            for _ in 0..<8 where !remove.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(remove.hasFocus)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            if browseLibrary {
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(app.staticTexts["Your library is empty. Add a title from its details."].waitForExistence(timeout: 5))
                XCTAssertFalse(title.exists)
                XCUIRemote.shared.press(.menu)
                let myLibrary = app.buttons["My library"]
                XCTAssertTrue(myLibrary.waitForExistence(timeout: 5))
                XCTAssertTrue(myLibrary.hasFocus)
                return
            }
        }
        if watched {
            let mark = app.buttons["Mark as watched"]
            XCTAssertTrue(mark.waitForExistence(timeout: 5))
            for _ in 0..<8 where !mark.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(mark.hasFocus)
            XCUIRemote.shared.press(.select)
            let unmark = app.buttons["Mark as unwatched"]
            XCTAssertTrue(unmark.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Add to library"].exists)
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            XCTAssertTrue(title.hasFocus)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(unmark.waitForExistence(timeout: 5))
            for _ in 0..<8 where !unmark.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(unmark.hasFocus)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(mark.waitForExistence(timeout: 5))
        }
        let choose = app.buttons["film-primary-play"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        XCTAssertEqual(choose.label, "Check sources")
        XCTAssertTrue(app.staticTexts["Owned film without episode metadata"].exists)
        XCTAssertFalse(app.buttons["Season 1"].exists)
        for _ in 0..<8 where !choose.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(choose.hasFocus)
        XCUIRemote.shared.press(.select)
        if let leaveLookup {
            XCTAssertTrue(app.staticTexts["Finding sources…"].waitForExistence(timeout: 3), app.debugDescription)
            switch leaveLookup {
            case .back:
                XCUIRemote.shared.press(.menu)
            case .home:
                XCUIRemote.shared.press(.home)
                let background = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                    app.state == .runningBackground || app.state == .runningBackgroundSuspended
                }, object: nil)
                wait(for: [background], timeout: 5)
                app.activate()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            }
            XCTAssertTrue(choose.waitForExistence(timeout: 5), app.debugDescription)
            let playback = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                app.buttons["source-show-controls"].exists || app.staticTexts["source-playback-time"].exists
            }, object: nil)
            playback.isInverted = true
            wait(for: [playback], timeout: 6)
            XCTAssertTrue(choose.exists && choose.hasFocus, app.debugDescription)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["Owned film peer fixture"].waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertTrue(app.buttons["Owned alternate film source"].exists)
            return
        }
        if let messageText = outcome?.message {
            let message = app.staticTexts[messageText]
            XCTAssertTrue(message.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertFalse(app.staticTexts["No sources found"].exists)
            let retry = app.buttons["retry-episode-sources"]
            XCTAssertTrue(retry.exists)
            XCTAssertTrue(retry.hasFocus)
            XCTAssertFalse(app.buttons["source-show-controls"].exists)
            return
        }
        if outcome != nil {
            let more = app.buttons["More sources"]
            XCTAssertTrue(more.waitForExistence(timeout: 10), app.debugDescription)
            XCTAssertFalse(app.staticTexts["No sources found"].exists)
            XCTAssertFalse(app.staticTexts["These sources use unsupported formats"].exists)
            XCTAssertFalse(app.buttons["source-show-controls"].exists)
            for _ in 0..<8 where !more.hasFocus { XCUIRemote.shared.press(.down) }
            for _ in 0..<8 where !more.hasFocus { XCUIRemote.shared.press(.up) }
            XCTAssertTrue(more.hasFocus, app.debugDescription)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.buttons["Owned playable source on page two"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Previous sources"].exists)
            XCTAssertFalse(app.buttons["source-show-controls"].exists)
            return
        }
        if multiple {
            let alternative = app.buttons["Owned alternate film source"]
            XCTAssertTrue(alternative.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["Owned film peer fixture"].exists)
            XCTAssertFalse(app.buttons["source-show-controls"].exists)
            return
        }
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 25), app.debugDescription)
        XCUIRemote.shared.press(.up)
        let clock = app.staticTexts["source-playback-time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 2 }, evaluatedWith: nil)
        waitForExpectations(timeout: 12)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            choose.exists && choose.hasFocus
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 8), .completed, app.debugDescription)
        XCTAssertEqual(choose.label, "Play")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.hasFocus)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(catalog.waitForExistence(timeout: 5))
        XCTAssertTrue(catalog.hasFocus)
    }
    @MainActor private func openSearch(_ app: XCUIApplication) {
        let search = app.buttons["Search"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        for _ in 0..<8 where !app.buttons["Home"].hasFocus && !search.hasFocus { XCUIRemote.shared.press(.up) }
        for _ in 0..<4 where !search.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(search.hasFocus)
        XCUIRemote.shared.press(.select)
    }

    @MainActor private func openCatalogBrowser(_ app: XCUIApplication) {
        openSearch(app)
        let browse = app.buttons["Browse catalogs"]
        XCTAssertTrue(browse.waitForExistence(timeout: 20))
        for _ in 0..<18 where !browse.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(browse.hasFocus)
        XCUIRemote.shared.press(.select)
    }

    @MainActor func testSearchOpensMatchingTitleAndPreservesQueryOnBack() throws { try searchJourney(empty: false) }
    @MainActor func testEmptySearchExplainsResultAndReturnsToQuery() throws { try searchJourney(empty: true) }
    @MainActor func testFailedSearchRetriesWithoutLosingQuery() throws { try searchJourney(empty: false, retry: true) }
    @MainActor func testSearchBadgesOnlyTheExactSavedFeedMatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42527"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launch()
        defer { app.terminate() }
        openSearch(app)

        let search = app.textFields["home-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        for _ in 0..<8 where !search.hasFocus { remote.press(.down) }
        XCTAssertTrue(search.hasFocus)
        remote.press(.select)
        search.typeText("feedcheck")
        remote.press(.menu)
        let catalog = app.buttons["Search TV shows"]
        for _ in 0..<8 where !catalog.hasFocus { remote.press(.down) }
        XCTAssertTrue(catalog.hasFocus)
        remote.press(.select)

        let feed = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Owned feed result")).firstMatch
        let catalogOnly = app.buttons["Catalog-only result"]
        XCTAssertTrue(feed.waitForExistence(timeout: 10))
        XCTAssertTrue(feed.label.contains("In your feeds"))
        XCTAssertTrue(catalogOnly.exists)
        XCTAssertFalse(catalogOnly.label.contains("In your feeds"))
        for _ in 0..<8 where !feed.hasFocus { remote.press(.down) }
        XCTAssertTrue(feed.hasFocus)
        remote.press(.right)
        XCTAssertTrue(catalogOnly.hasFocus)
        remote.press(.left)
        XCTAssertTrue(feed.hasFocus)
        remote.press(.menu)
        XCTAssertEqual(search.value as? String, "feedcheck")
    }

    @MainActor func testSourceFilterFindsAReleaseBeyondTheFirstPage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let remote = XCUIRemote.shared
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_FIXTURE_PORT"] = "42527"
        app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1"
        app.launchEnvironment["CUE_JOURNEY_DIRECT_EPISODE"] = "1"
        app.launchEnvironment["CUE_JOURNEY_PAGED_FEED"] = "1"
        app.launch()
        defer { app.terminate() }

        let show = app.buttons["showrss-show-tt0000043"]
        XCTAssertTrue(show.waitForExistence(timeout: 10))
        for _ in 0..<8 where !show.hasFocus { remote.press(.down) }
        XCTAssertTrue(show.hasFocus)
        remote.press(.select)

        let summary = app.buttons["title-summary-toggle"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertEqual(summary.label, "Read full summary")
        for _ in 0..<8 where !summary.hasFocus { remote.press(.down) }
        for _ in 0..<8 where !summary.hasFocus { remote.press(.up) }
        XCTAssertTrue(summary.hasFocus, app.debugDescription)
        remote.press(.select)
        let expanded = NSPredicate(format: "label == %@", "Show less")
        expectation(for: expanded, evaluatedWith: summary)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(summary.hasFocus)
        captureScreen(app, named: "Title details with expanded summary")
        remote.press(.select)

        let empty = app.staticTexts["No matched episodes on this page. Try another page or show all episodes."]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        let filter = app.buttons["episode-source-filter"]
        XCTAssertEqual(filter.label, "All episodes")
        XCTAssertFalse(app.buttons["episode-tt0000043:1:1"].exists)
        let more = app.buttons["More episodes"]
        for _ in 0..<12 where !more.hasFocus { remote.press(.down) }
        for _ in 0..<12 where !more.hasFocus { remote.press(.up) }
        XCTAssertTrue(more.hasFocus, app.debugDescription)
        remote.press(.select)

        let match = app.buttons["episode-tt0000043:1:26"]
        XCTAssertTrue(match.waitForExistence(timeout: 10))
        XCTAssertTrue(match.label.contains("Source found"))
        XCTAssertFalse(empty.exists)
        XCTAssertFalse(app.buttons["episode-tt0000043:1:25"].exists)
        XCTAssertTrue(app.buttons["Previous episodes"].exists)
    }

    @MainActor private func searchJourney(empty: Bool, retry: Bool = false) throws {
        continueAfterFailure = false
        let query = retry ? "retry" : (empty ? "missing" : "needle")
        let app = XCUIApplication()
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        app.launch()
        openSearch(app)
        let search = app.textFields["home-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        for _ in 0..<8 where !search.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(search.hasFocus)
        XCUIRemote.shared.press(.select)
        search.typeText(query)
        XCUIRemote.shared.press(.menu)
        let catalog = app.buttons["Search TV shows"]
        XCTAssertTrue(catalog.exists)
        XCTAssertFalse(app.buttons["browse-catalog-Owned films-movie"].exists, "Catalog shortcuts belong in Browse catalogs")
        for _ in 0..<8 where !catalog.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(catalog.hasFocus)
        XCUIRemote.shared.press(.select)
        if retry {
            let retryButton = app.buttons["Retry titles"]
            XCTAssertTrue(retryButton.waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["Titles could not be loaded. Try again."].exists)
            XCTAssertFalse(app.staticTexts["No titles found. Try a different search."].exists)
            for _ in 0..<8 where !retryButton.hasFocus { XCUIRemote.shared.press(.down) }
            XCTAssertTrue(retryButton.hasFocus)
            XCUIRemote.shared.press(.select)
        }
        if empty {
            XCTAssertTrue(app.staticTexts["No titles found. Try a different search."].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Owned series 1"].exists)
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(catalog.waitForExistence(timeout: 5))
            XCTAssertTrue(catalog.hasFocus)
            XCTAssertEqual(search.value as? String, query)
            return
        }
        let result = app.buttons["Needle search result"]
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Owned series 1"].exists, "Search must use the query endpoint, not the browse catalog")
        for _ in 0..<8 where !result.hasFocus { XCUIRemote.shared.press(.down) }
        XCTAssertTrue(result.hasFocus)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["episode-cue-owned-2:2:2"].waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(result.hasFocus)
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(catalog.waitForExistence(timeout: 5))
        XCTAssertTrue(catalog.hasFocus)
        XCTAssertEqual(search.value as? String, query)
    }
    @MainActor func testEpisodeWatchedControlChangesOnlySelectedEpisodeAndPreservesBackFocus() throws { try journey(play: false, watched: true) }
    @MainActor private func captureScreen(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    @MainActor private func journey(play: Bool, resume: Bool = false, background: Bool = false, relaunch: Bool = false, abrupt: Bool = false, captions: Bool = false, filterSeason: Bool = false, watched: Bool = false, feed: Bool = false) throws {
        let app = XCUIApplication()
        app.launchEnvironment["CUE_JOURNEY_FIXTURE"] = "1"
        if feed { app.launchEnvironment["CUE_JOURNEY_SHOWRSS"] = "1" }
        func revealControls() {
            let video = app.buttons["source-show-controls"]
            XCTAssertTrue(video.waitForExistence(timeout: 25))
            XCTAssertTrue(video.hasFocus)
            XCUIRemote.shared.press(.up)
            XCTAssertTrue(app.staticTexts["source-playback-time"].waitForExistence(timeout: 5))
        }
        func openPlayerOption(_ name: String) {
            let button = app.buttons[name]
            for _ in 0..<6 where !button.hasFocus { XCUIRemote.shared.press(.right) }
            XCTAssertTrue(button.hasFocus)
            XCUIRemote.shared.press(.select)
        }
        func chooseFeedFile() {
            guard feed else { return }
            let file = app.buttons.containing(NSPredicate(format: "label ENDSWITH %@", "episode02.mp4")).firstMatch
            XCTAssertTrue(file.waitForExistence(timeout: 20))
            if app.buttons["Close"].hasFocus { XCUIRemote.shared.press(.up) }
            for _ in 0..<4 where !file.hasFocus { XCUIRemote.shared.press(.down) }
            XCTAssertTrue(file.hasFocus)
            XCUIRemote.shared.press(.select)
        }
        if relaunch { app.launchEnvironment["CUE_JOURNEY_STORAGE"] = UUID().uuidString }
        if abrupt { app.launchEnvironment["CUE_JOURNEY_ABRUPT_EXIT"] = "1" }
        let captureTour = play && resume && !background && !relaunch
        defer {
            if relaunch {
                app.terminate()
                app.launchEnvironment["CUE_JOURNEY_CLEAR_STORAGE"] = "1"
                app.launch()
                XCTAssertTrue(app.staticTexts["Journey storage cleared"].waitForExistence(timeout: 10))
                app.terminate()
            }
        }
        app.launch()
        openCatalogBrowser(app)
        let catalog = app.buttons["browse-catalog-Owned series-series"]
        XCTAssertTrue(catalog.waitForExistence(timeout: 20))
        for _ in 0..<8 where !catalog.hasFocus { XCUIRemote.shared.press(.down) }
        for _ in 0..<8 where !catalog.hasFocus { XCUIRemote.shared.press(.up) }
        XCTAssertTrue(catalog.hasFocus)
        if captureTour { captureScreen(app, named: "Tour 1 - Home and catalogs") }
        XCUIRemote.shared.press(.select)
        let title = app.buttons["Owned series 2"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        if !title.hasFocus && !app.buttons["Owned series 1"].hasFocus { XCUIRemote.shared.press(.down) }
        for _ in 0..<3 where !title.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(title.hasFocus, app.debugDescription)
        if captureTour { captureScreen(app, named: "Tour 2 - Catalog titles") }
        XCUIRemote.shared.press(.select)
        if filterSeason {
            let first = app.buttons["Season 1"]
            let second = app.buttons["Season 2"]
            XCTAssertTrue(second.waitForExistence(timeout: 5))
            let firstEpisode = app.buttons["episode-cue-owned-2:1:1"]
            XCTAssertTrue(firstEpisode.exists)
            for _ in 0..<10 where !first.hasFocus && !second.hasFocus { XCUIRemote.shared.press(.down) }
            for _ in 0..<10 where !first.hasFocus && !second.hasFocus { XCUIRemote.shared.press(.up) }
            if first.hasFocus { XCUIRemote.shared.press(.right) }
            XCTAssertTrue(second.hasFocus, "Season selection must be reachable with the remote")
            XCUIRemote.shared.press(.select)
            expectation(for: NSPredicate { _, _ in !app.buttons["episode-cue-owned-2:1:1"].exists }, evaluatedWith: nil)
            waitForExpectations(timeout: 5)
            XCTAssertTrue(app.buttons["episode-cue-owned-2:2:1"].exists)
        }
        let episode = app.buttons["episode-cue-owned-2:2:2"]
        XCTAssertTrue(episode.waitForExistence(timeout: 5))
        let firstCard = app.buttons[filterSeason ? "episode-cue-owned-2:2:1" : "episode-cue-owned-2:1:1"]
        if !filterSeason {
            let primary = app.buttons["title-primary-play"]
            let episodes = app.buttons["title-episodes"]
            for _ in 0..<8 where !primary.hasFocus && !episodes.hasFocus { XCUIRemote.shared.press(.down) }
            for _ in 0..<8 where !primary.hasFocus && !episodes.hasFocus { XCUIRemote.shared.press(.up) }
            if primary.hasFocus { XCUIRemote.shared.press(.right) }
            XCTAssertTrue(episodes.hasFocus, app.debugDescription)
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(firstCard.hasFocus)
        } else {
            for _ in 0..<8 where !episode.hasFocus && !firstCard.hasFocus { XCUIRemote.shared.press(.down) }
            for _ in 0..<8 where !episode.hasFocus && !firstCard.hasFocus { XCUIRemote.shared.press(.up) }
        }
        for _ in 0..<8 where !episode.hasFocus { XCUIRemote.shared.press(.right) }
        XCTAssertTrue(episode.hasFocus, app.debugDescription)
        if captureTour { captureScreen(app, named: "Tour 3 - Details and episodes") }
        let neighbor = app.buttons["episode-cue-owned-2:2:1"]
        func setEpisodeWatched(_ watched: Bool) {
            let action = watched ? "Mark as watched" : "Mark as unwatched"
            XCUIRemote.shared.press(.select, forDuration: 1)
            let item = app.cells.containing(.other, identifier: action).firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
            let choose = app.cells.containing(.other, identifier: "Choose Source").firstMatch
            XCTAssertTrue(choose.exists, app.debugDescription)
            let offset = CGVector(dx: item.frame.midX - choose.frame.midX, dy: item.frame.midY - choose.frame.midY)
            XCTAssertNotEqual(offset, .zero, app.debugDescription)
            if abs(offset.dx) > abs(offset.dy) {
                XCUIRemote.shared.press(offset.dx > 0 ? .right : .left)
            } else {
                XCUIRemote.shared.press(offset.dy > 0 ? .down : .up)
            }
            XCUIRemote.shared.press(.select)
            let changed = NSPredicate { _, _ in episode.exists && episode.label.contains("Watched") == watched }
            expectation(for: changed, evaluatedWith: nil)
            waitForExpectations(timeout: 5)
            XCTAssertTrue(neighbor.exists, app.debugDescription)
            XCTAssertFalse(neighbor.label.contains("Watched"))
            XCTAssertTrue(episode.hasFocus)
        }
        if watched {
            setEpisodeWatched(true)
            XCTAssertTrue(app.buttons["Add to library"].exists)
        }
        XCUIRemote.shared.press(.select, forDuration: 1)
        XCTAssertTrue(app.cells.containing(.other, identifier: "Choose Source").firstMatch.waitForExistence(timeout: 5))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.buttons["Owned peer fixture cue-owned-2:2:2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Cue journey fixture"].exists, "Sources identify their supplying add-on")
        XCTAssertTrue(app.staticTexts["Torrent · Size unknown"].exists)
        XCTAssertTrue(app.staticTexts["Owned synthetic H.264/AAC"].exists)
        if play {
            let source = app.buttons[feed ? "Owned showRSS 2x02" : "Owned peer fixture cue-owned-2:2:2"]
            for _ in 0..<8 where !source.hasFocus { XCUIRemote.shared.press(.down) }
            XCTAssertTrue(source.hasFocus)
            if captureTour { captureScreen(app, named: "Tour 4 - Source selection") }
            XCUIRemote.shared.press(.select)
            chooseFeedFile()
            revealControls()
            let clock = app.staticTexts["source-playback-time"]
            XCTAssertTrue(clock.waitForExistence(timeout: 25))
            expectation(for: NSPredicate { _, _ in clock.exists && (clock.playbackSeconds ?? 0) >= (abrupt ? 20 : (resume ? 8 : 3)) }, evaluatedWith: nil)
            waitForExpectations(timeout: abrupt ? 30 : 20)
            XCTAssertFalse(app.staticTexts["source-playback-error"].exists)
            XCTAssertEqual(clock.value as? String, "Duration: 36 seconds", "Duration must come from the selected decoded fixture")
            XCTAssertEqual(app.staticTexts["source-playback-title"].label, "Owned series 2")
            let transportFrame = XCTAttachment(screenshot: app.screenshot())
            transportFrame.name = "Full-screen playback transport"
            transportFrame.lifetime = .keepAlways
            add(transportFrame)
            openPlayerOption("Playback details")
            let diagnostics = app.descendants(matching: .any).matching(identifier: "source-diagnostics").firstMatch
            XCTAssertTrue(diagnostics.waitForExistence(timeout: 5))
            expectation(for: NSPredicate { _, _ in diagnostics.label.contains("Decoder buffer readiness: 100%") }, evaluatedWith: nil)
            waitForExpectations(timeout: 5)
            XCTAssertTrue(diagnostics.label.contains("Cache allocated:"))
            XCTAssertTrue(diagnostics.label.contains("Verified:"))
            XCTAssertFalse(diagnostics.label.contains("Unknown"))
            for privateValue in ["http", "cue-owned", "urn:btih", "episode02"] {
                XCTAssertFalse(diagnostics.label.contains(privateValue), "Diagnostic presentation must omit source identifiers")
            }
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(clock.waitForExistence(timeout: 5))
            XCUIRemote.shared.press(.menu)
            XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 5))
            XCTAssertFalse(clock.exists, "The overlay must leave the video unobstructed")
            let screenshot = app.screenshot()
            let frame = XCTAttachment(screenshot: screenshot)
            frame.name = "Selected episode two peer playback"
            frame.lifetime = .keepAlways
            add(frame)
            // Owned media encode episode one blue, episode two green, and the tail-index file red.
            // Inspect decoded pixels, independently of source labels and the requested file index.
            let image = try XCTUnwrap(screenshot.image.cgImage)
            let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: image.width / 10, y: image.height / 3, width: 1, height: 1)))
            let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            XCTAssertLessThan(rgba[0], 40, "Episode two must not show the red tail-index file")
            XCTAssertGreaterThan(rgba[1], 70, "Episode two must show its green decoded frame")
            XCTAssertLessThan(rgba[2], 40, "Episode two must not show the blue first episode")
            revealControls()
            if captions {
                openPlayerOption("Audio & Subtitles")
                XCUIRemote.shared.press(.down)
                let english = app.buttons["Owned English"]
                for _ in 0..<4 where !english.hasFocus { XCUIRemote.shared.press(.down) }
                XCTAssertTrue(english.hasFocus)
                let tracksFrame = XCTAttachment(screenshot: app.screenshot())
                tracksFrame.name = "Playback subtitles panel"
                tracksFrame.lifetime = .keepAlways
                add(tracksFrame)
                XCUIRemote.shared.press(.select)
                XCUIRemote.shared.press(.menu)
                XCUIRemote.shared.press(.menu)
                let hasCaption = NSPredicate { _, _ in ((try? self.brightVideoPixels(app)) ?? 0) > 20 }
                expectation(for: hasCaption, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                let subtitleFrame = XCTAttachment(screenshot: app.screenshot())
                subtitleFrame.name = "Rendered owned subtitle"
                subtitleFrame.lifetime = .keepAlways
                add(subtitleFrame)
                revealControls()
                openPlayerOption("Audio & Subtitles")
                let subtitlesOff = app.buttons["Subtitles off"]
                for _ in 0..<4 where !subtitlesOff.hasFocus { XCUIRemote.shared.press(.down) }
                XCTAssertTrue(subtitlesOff.hasFocus)
                XCUIRemote.shared.press(.select)
                XCUIRemote.shared.press(.menu)
                XCUIRemote.shared.press(.menu)
                expectation(for: NSPredicate { _, _ in (try? self.brightVideoPixels(app)) == 0 }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                revealControls()
                let positionBeforeReselect = clock.playbackSeconds ?? 0
                openPlayerOption("Audio & Subtitles")
                XCUIRemote.shared.press(.down)
                for _ in 0..<4 where !english.hasFocus { XCUIRemote.shared.press(.down) }
                XCTAssertTrue(english.hasFocus)
                XCUIRemote.shared.press(.select)
                XCUIRemote.shared.press(.menu)
                XCUIRemote.shared.press(.menu)
                expectation(for: hasCaption, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                revealControls()
                XCTAssertGreaterThanOrEqual(clock.playbackSeconds ?? 0, positionBeforeReselect - 1)
                XCUIRemote.shared.press(.down)
            }
            if feed {
                let beforeSeek = try XCTUnwrap(clock.playbackSeconds)
                let forward = app.buttons["Forward 10 seconds"]
                let pause = app.buttons["Pause"]
                let back = app.buttons["Back 10 seconds"]
                for _ in 0..<4 where !forward.hasFocus && !pause.hasFocus && !back.hasFocus {
                    XCUIRemote.shared.press(.up)
                }
                for _ in 0..<3 where !forward.hasFocus { XCUIRemote.shared.press(.right) }
                XCTAssertTrue(forward.hasFocus, app.debugDescription)
                XCUIRemote.shared.press(.select)
                expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= beforeSeek + 8 }, evaluatedWith: nil)
                waitForExpectations(timeout: 10)
            }
            let lastVisibleSeconds = try XCTUnwrap(clock.playbackSeconds)
            if abrupt {
                let namespace = try XCTUnwrap(app.launchEnvironment["CUE_JOURNEY_STORAGE"])
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                    CFNotificationName("cue.journey.kill.\(namespace)" as CFString), nil, nil, true)
                XCTAssertTrue(app.wait(for: .notRunning, timeout: 5), "SIGKILL must end playback without Close, Home or lifecycle cleanup")
            } else if background {
                XCUIRemote.shared.press(.home)
                expectation(for: NSPredicate { _, _ in
                    app.state == .runningBackground || app.state == .runningBackgroundSuspended
                }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                XCTAssertNotEqual(app.state, .notRunning, "Home must not crash or terminate the app")
                app.activate()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
                XCTAssertFalse(app.otherElements["vlc-video-surface"].exists, "Returning from Home must not restart playback automatically")
            } else {
                XCUIRemote.shared.press(.menu)
                XCUIRemote.shared.press(.menu)
            }
            if !abrupt {
                XCTAssertTrue(source.waitForExistence(timeout: 5))
                expectation(for: NSPredicate { _, _ in source.hasFocus }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                XCTAssertTrue(source.hasFocus, "Closing playback restores the chosen source")
            }
            if resume {
                if relaunch {
                    if !abrupt { app.terminate() }
                    app.launchEnvironment.removeValue(forKey: "CUE_JOURNEY_ABRUPT_EXIT")
                    app.launch()
                    for (index, button) in [catalog, title, episode, source].enumerated() {
                        XCTAssertTrue(button.waitForExistence(timeout: 20))
                        for _ in 0..<20 where !button.hasFocus { XCUIRemote.shared.press(.down) }
                        XCTAssertTrue(button.hasFocus)
                        if index < 3 { XCUIRemote.shared.press(.select) }
                    }
                }
                XCUIRemote.shared.press(.select)
                chooseFeedFile()
                revealControls()
                XCTAssertTrue(clock.waitForExistence(timeout: 25))
                let earliestResume = max(8, lastVisibleSeconds - 15)
                expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= earliestResume }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                let resumedSeconds = try XCTUnwrap(clock.playbackSeconds)
                XCTAssertLessThanOrEqual(abs(resumedSeconds - lastVisibleSeconds), 15, "Restored position meets the resume tolerance")
                if relaunch {
                    print("CUE_RESUME_MEASUREMENT last=\(lastVisibleSeconds) resumed=\(resumedSeconds)")
                }
                openPlayerOption("Start from beginning")
                expectation(for: NSPredicate { _, _ in
                    guard let time = clock.playbackSeconds else { return false }
                    return time < 5
                }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                expectation(for: NSPredicate { _, _ in (clock.playbackSeconds ?? 0) >= 1 }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
                XCTAssertLessThan(try XCTUnwrap(clock.playbackSeconds), 5, "Restart plays from the beginning")
                XCTAssertFalse(app.staticTexts["source-accounting-error"].exists)
                XCUIRemote.shared.press(.menu)
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(source.waitForExistence(timeout: 5))
                expectation(for: NSPredicate { _, _ in source.hasFocus }, evaluatedWith: nil)
                waitForExpectations(timeout: 5)
            }
        }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(episode.waitForExistence(timeout: 5))
        XCTAssertTrue(episode.hasFocus, "Back must restore the selected stable episode identity")
        if watched {
            XCTAssertTrue(episode.label.contains("Watched"))
            setEpisodeWatched(false)
        }
        if filterSeason { XCTAssertFalse(app.buttons["episode-cue-owned-2:1:1"].exists, "Back preserves the season filter") }
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.hasFocus, "Back must restore the selected title")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(catalog.waitForExistence(timeout: 5))
        XCTAssertTrue(catalog.hasFocus, "Back must restore the selected catalog")
        let frame = XCTAttachment(screenshot: app.screenshot())
        frame.name = "Restored catalog focus"
        frame.lifetime = .keepAlways
        add(frame)
    }
    @MainActor private func brightVideoPixels(_ app: XCUIApplication) throws -> Int {
        let surface = app.descendants(matching: .any)["vlc-video-surface"].firstMatch
        guard surface.exists else { return -1 }
        let frame = surface.frame
        let screenshot = XCUIScreen.main.screenshot().image
        let image = try XCTUnwrap(screenshot.cgImage)
        let scale = screenshot.scale
        let rect = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        guard rect.width > 0, rect.height > 0, let video = image.cropping(to: rect) else { return -1 }
        // Downsampling the wide, letterboxed surface erased thin caption strokes.
        // Classify original pixels; the uniform owned video has no white pixels.
        let width = video.width, height = video.height
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
        context.draw(video, in: CGRect(x: 0, y: 0, width: width, height: height))
        let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<(width * height)).reduce(into: 0) { count, pixel in
            let base = pixel * 4
            if rgba[base] > 180 && rgba[base + 1] > 180 && rgba[base + 2] > 180 { count += 1 }
        }
    }

}
