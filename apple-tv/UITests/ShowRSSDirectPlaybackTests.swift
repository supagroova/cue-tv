import XCTest

nonisolated final class ShowRSSDirectPlaybackTests: XCTestCase {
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

        let episode = app.buttons["showrss-episode-tt0000042:2:2"]
        XCTAssertTrue(episode.waitForExistence(timeout: 10))
        for _ in 0..<8 where !episode.hasFocus { remote.press(.down) }
        XCTAssertTrue(episode.hasFocus)

        remote.press(.select)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 25))
        remote.press(.up)
        let clock = app.staticTexts["source-playback-time"]
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        let advancing = NSPredicate { _, _ in (Int(clock.label.dropLast()) ?? 0) >= 3 }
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
        remote.press(.select)
        XCTAssertTrue(app.buttons["source-show-controls"].waitForExistence(timeout: 25))
        remote.press(.up)
        XCTAssertTrue(clock.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(Int(clock.label.dropLast()) ?? 0, 3)
        remote.press(.menu)
        remote.press(.menu)
    }
}
