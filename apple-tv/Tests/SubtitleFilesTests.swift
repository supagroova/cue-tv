import Foundation
import Network
import Testing
@testable import SittingRoomTV

@Suite struct SubtitleFilesTests {
    @Test func plainWebVTTPreservesCueTimesTextAndOverlapAsSubRip() {
        let input = "WEBVTT\r\n\r\nfirst\r\n00:01.250 --> 00:36.000\r\nFirst line\r\nSecond line\r\n\r\n00:00:02.000 --> 00:00:04.500\r\nOverlapping cue\r\n"
        #expect(SubtitleFiles.basicWebVTTAsSubRip(input) == "1\n00:00:01,250 --> 00:00:36,000\nFirst line\nSecond line\n\n2\n00:00:02,000 --> 00:00:04,500\nOverlapping cue\n")
    }
    @Test func richOrInvalidWebVTTIsNotLossilyConverted() {
        for body in ["00:00.000 --> 00:03.000 align:start\nPositioned", "00:00.000 --> 00:03.000\n<i>Styled</i>", "00:00.000 --> 00:03.000\nA &amp; B", "00:00.000 --> 00:00.000\nEmpty duration", "00:70.000 --> 01:00.000\nInvalid time", "STYLE\n::cue {color:red}", "NOTE comment"] {
            #expect(SubtitleFiles.basicWebVTTAsSubRip("WEBVTT\n\n" + body) == nil)
        }
    }

    @MainActor @Test func closeCancelsDiscoveryAndRejectsItsLateResult() async throws {
        let model = PlaybackSubtitlesModel()
        var started = false
        var observedCancellation = false
        let loading = Task {
            await model.discover {
                started = true
                do { try await Task.sleep(for: .seconds(60)) }
                catch { observedCancellation = Task.isCancelled }
                return CoreSubtitleDiscovery(tracks: [CoreSubtitle(id: "late", language: "eng", label: nil, url: "https://fixture.test/late.vtt")], failedProviders: 0)
            }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !started, ContinuousClock.now < deadline { await Task.yield() }
        try #require(started)
        let closing = ContinuousClock.now
        #expect(await model.stop())
        await loading.value
        #expect(closing.duration(to: .now) < .seconds(2))
        #expect(observedCancellation)
        #expect(model.discovered.isEmpty)
        #expect(model.discoveryError == nil)
        var calledAfterClose = false
        await model.discover { calledAfterClose = true; return CoreSubtitleDiscovery(tracks: [], failedProviders: 0) }
        #expect(!calledAfterClose)
    }

    @MainActor @Test func replacementDiscoveryRetiresOldQueryAndPreservesPartialSuccess() async throws {
        let model = PlaybackSubtitlesModel()
        var started = false
        var retired = false
        let old = Task {
            await model.discover {
                started = true
                do { try await Task.sleep(for: .seconds(60)) } catch { }
                retired = true
                return CoreSubtitleDiscovery(tracks: [CoreSubtitle(id: "old", language: "eng", label: nil, url: "https://fixture.test/old.vtt")], failedProviders: 0)
            }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !started, ContinuousClock.now < deadline { await Task.yield() }
        try #require(started)
        await model.discover {
            #expect(retired)
            return CoreSubtitleDiscovery(tracks: [CoreSubtitle(id: "new", language: "fra", label: nil, url: "https://fixture.test/new.vtt")], failedProviders: 1)
        }
        await old.value
        #expect(model.discovered.map(\.id) == ["new"])
        #expect(model.discoveryError != nil)
        #expect(model.error == nil)
        #expect(await model.stop())
    }

    @MainActor @Test func turningOffCancelsPendingSelectionAndCloseRemovesSelectedFile() async throws {
        let fixture = try await SubtitleHTTPFixture.start()
        defer { fixture.listener.cancel() }
        let model = PlaybackSubtitlesModel()
        let loading = Task { await model.choose(CoreSubtitle(id: "slow", language: "eng", label: nil, url: fixture.url("stall"))) }
        try await Task.sleep(for: .milliseconds(100))
        model.disable()
        await loading.value
        #expect(model.url == nil)
        #expect(!model.loading)
        await model.choose(CoreSubtitle(id: "good", language: "eng", label: nil, url: fixture.url("good")))
        let file = try #require(model.url)
        #expect(FileManager.default.fileExists(atPath: file.path))
        let previousSelection = try #require(model.selectionID)
        await model.choose(CoreSubtitle(id: "good", language: "eng", label: nil, url: fixture.url("good")))
        model.decoderFailed(selectionID: previousSelection)
        #expect(model.url == file)
        #expect(model.error == nil)
        #expect(await model.stop())
        #expect(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
        await model.choose(CoreSubtitle(id: "late", language: "eng", label: nil, url: fixture.url("good")))
        #expect(model.url == nil)
    }

    @Test func downloadsOwnedTextAndDeletesItAfterStop() async throws {
        let fixture = try await SubtitleHTTPFixture.start()
        defer { fixture.listener.cancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try SubtitleFiles(root: root)
        let url = try await files.load(fixture.url("good"))
        #expect(url.pathExtension == "srt")
        #expect(try String(contentsOf: url, encoding: .utf8) == "1\n00:00:00,000 --> 00:00:10,000\nOwned captions\n")
        #expect(try await files.load(fixture.url("good")) == url)
        try await files.stop()
        #expect(!FileManager.default.fileExists(atPath: root.path))
        await #expect(throws: (any Error).self) { try await files.load(fixture.url("good")) }
    }
    @Test func refusesUnsafeURLsRedirectsAndUnboundedOrNonSubtitleBodies() async throws {
        let fixture = try await SubtitleHTTPFixture.start()
        defer { fixture.listener.cancel() }
        for input in ["file:///private/a.vtt", "https://user:secret@example.test/a.vtt", "https://example.test/a#fragment",
                      fixture.url("declared-large"), fixture.url("streamed-large"), fixture.url("html"), fixture.url("unsafe-redirect")] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let files = try SubtitleFiles(root: root)
            await #expect(throws: (any Error).self) { try await files.load(input) }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
            try await files.stop()
        }
    }
    @Test func callerCancellationJoinsStalledTransferWithoutLeavingAFile() async throws {
        let fixture = try await SubtitleHTTPFixture.start()
        defer { fixture.listener.cancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try SubtitleFiles(root: root)
        let download = Task { try await files.load(fixture.url("stall")) }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        download.cancel()
        await #expect(throws: (any Error).self) { try await download.value }
        #expect(start.duration(to: .now) < .seconds(2))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        try await files.stop()
    }
    @Test func stopCancelsStalledTransferAndPreventsLateFileCreation() async throws {
        let fixture = try await SubtitleHTTPFixture.start()
        defer { fixture.listener.cancel() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try SubtitleFiles(root: root)
        let download = Task { try await files.load(fixture.url("stall")) }
        try await Task.sleep(for: .milliseconds(100))
        try await files.stop()
        await #expect(throws: (any Error).self) { try await download.value }
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}

nonisolated private final class SubtitleHTTPFixture: Sendable {
    let listener: NWListener
    let port: UInt16
    init(listener: NWListener, port: UInt16) { self.listener = listener; self.port = port }
    func url(_ path: String) -> String { "http://127.0.0.1:\(port)/\(path)" }
    static func start() async throws -> SubtitleHTTPFixture {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self)
                var body = Data("WEBVTT\n\n00:00:00.000 --> 00:00:10.000\nOwned captions\n".utf8)
                var header = "HTTP/1.1 200 OK\r\nConnection: close\r\n"
                let stall = request.contains("/stall")
                if request.contains("/unsafe-redirect") { header = "HTTP/1.1 302 Found\r\nLocation: file:///private/a.vtt\r\nContent-Length: 0\r\n"; body = Data() }
                else if request.contains("/declared-large") { header += "Content-Length: 1048577\r\n"; body = Data() }
                else if request.contains("/streamed-large") { body = Data(repeating: 65, count: 1048577) }
                else if request.contains("/html") { body = Data("<html>Not a subtitle</html>".utf8) }
                else if stall { header += "Content-Length: 1000\r\n"; body = Data() }
                connection.send(content: Data((header + "\r\n").utf8) + body, completion: .contentProcessed { _ in if !stall { connection.cancel() } })
            }
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; continuation.resume(returning: listener.port!.rawValue)
                case .failed(let error): listener.stateUpdateHandler = nil; listener.cancel(); continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: .global())
        }
        return SubtitleHTTPFixture(listener: listener, port: port)
    }
}
