#if DEBUG
import SwiftUI
#if targetEnvironment(simulator)
import Darwin
import CoreFoundation
#endif

/// Installs an owned HTTP add-on through the real Core; never substitutes a UI snapshot.
struct JourneyFixtureView: View {
    @State private var model: StandaloneModel?
    @State private var feedSources: [String: [String: [ShowRSSRelease]]] = [:]
    @State private var showRSS = ShowRSSSubscriptions(file: nil)
    @State private var failed = false
    @State private var cleared = false
    #if targetEnvironment(simulator)
    @State private var interruptionRegistered = false
    #endif
    var body: some View {
        Group {
            if cleared { Text("Journey storage cleared") }
            else if let model { StandaloneHome(model: model, feedSources: feedSources, showRSS: showRSS, previewBrowsing: true, searchProvider: "Cue journey fixture") }
            else if failed { Text("Journey fixture could not start") }
            else { ProgressView("Installing owned fixture…") }
        }
        .task {
            guard model == nil, !cleared else { return }
            var owner: NativeCoreService?
            do {
                let environment = ProcessInfo.processInfo.environment
                let port = environment["CUE_JOURNEY_FIXTURE_PORT"].flatMap(UInt16.init) ?? 42427
                let fixtureURL = "http://127.0.0.1:\(port)"
                let service: NativeCoreService
                if let rawID = environment["CUE_JOURNEY_STORAGE"] {
                    guard let id = UUID(uuidString: rawID) else { throw CoreStorage.Failure.unsafeDirectory }
                    let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                        .appendingPathComponent("CueJourneyTests", isDirectory: true)
                    let storage = CoreStorage.account(id: id, root: root)
                    if environment["CUE_JOURNEY_CLEAR_STORAGE"] == "1" {
                        try await storage.removeUnopenedAccount()
                        cleared = true
                        return
                    }
                    #if targetEnvironment(simulator)
                    if environment["CUE_JOURNEY_ABRUPT_EXIT"] == "1", !interruptionRegistered {
                        // Test-only process boundary: SIGKILL cannot run lifecycle saves.
                        // The random storage namespace prevents another journey triggering it.
                        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                            kill(getpid(), SIGKILL)
                        }, "cue.journey.kill.\(id.uuidString)" as CFString, nil, .deliverImmediately)
                        interruptionRegistered = true
                    }
                    #endif
                    service = NativeCoreService(persistence: try await storage.prepare())
                } else { service = NativeCoreService() }
                if environment["CUE_JOURNEY_SHOWRSS"] == "1" {
                    let paged = environment["CUE_JOURNEY_PAGED_FEED"] == "1"
                    let route = paged ? "/showrss-page-fixture.rss" : "/showrss-fixture.rss"
                    let url = URL(string: fixtureURL + route)!
                    let (data, _) = try await URLSession.shared.data(from: url)
                    let releases = try ShowRSSFeed.parse(data)
                    if environment["CUE_JOURNEY_DIRECT_EPISODE"] == "1" {
                        showRSS = ShowRSSSubscriptions(fixture: .init(id: UUID(), url: nil, releases: releases,
                            series: paged
                                ? [43: .init(imdb: "tt0000043", name: "Owned paged series", aliases: [])]
                                : [42: .init(imdb: "tt0000042", name: "Owned series", aliases: [])],
                            refreshed: Date()))
                    }
                    feedSources["cue-owned-2"] = ShowRSSEpisodeMatcher.candidates(releases, externalID: 42, videos: [
                        .init(id: "cue-owned-2:2:2", season: 2, episode: 2)
                    ])
                }
                if environment["CUE_JOURNEY_HOME_SHELF"] == "1" {
                    let titles = ["A long title for the first show in the collection", "Beacon", "Cedar",
                                  "Dune", "Elm", "Fern", "Glacier", "Harbor"]
                    let hash = "66848a1f4b3f287a33b10509f20da4a086a7910d"
                    let magnet = URL(string: "magnet:?xt=urn:btih:\(hash)")!
                    let shows = Dictionary(uniqueKeysWithValues: titles.enumerated().map { index, title in
                        (index, ShowRSSSubscriptions.Series(imdb: "tt000010\(index)", name: title, aliases: []))
                    })
                    let releases = titles.enumerated().map { index, title in
                        ShowRSSRelease(title: title + " 1x01", externalID: index, magnet: magnet, hash: hash, size: nil)
                    }
                    showRSS = ShowRSSSubscriptions(fixture: .init(id: UUID(), url: nil, releases: releases,
                        series: shows, refreshed: Date()))
                }
                owner = service
                try await service.start()
                try await installFixtureAddon(service, address: fixtureURL + "/manifest.json", id: "org.cue.journey")
                if environment["CUE_JOURNEY_PARTIAL_PROVIDER"] == "1" {
                    try await installFixtureAddon(service, address: fixtureURL + "/available/manifest.json", id: "org.cue.available")
                }
                model = StandaloneModel(service: service)
            } catch {
                try? await owner?.stop()
                failed = true
            }
        }
    }
    private func installFixtureAddon(_ service: NativeCoreService, address: String, id: String) async throws {
        try await service.loadAddon(address)
        var installRequested = false
        for _ in 0..<100 {
            try Task.checkCancellation()
            let snapshot = try await service.snapshot()
            if let state = snapshot.model, state.addon?.id == id, state.addon?.status == .ready {
                if state.addon?.installed == true { return }
                if !installRequested {
                    try await service.installAddon(expectedRevision: state.revision)
                    installRequested = true
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw NativeCoreService.Failure.requestTimeout
    }

}
#endif
