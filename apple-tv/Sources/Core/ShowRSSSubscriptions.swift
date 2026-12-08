import Foundation
import Observation

@MainActor @Observable
final class ShowRSSSubscriptions {
    nonisolated struct Series: Codable, Sendable {
        let imdb: String
        let name: String
        let aliases: [String]
        var poster: URL? = nil
    }

    nonisolated struct Feed: Codable, Identifiable, Sendable {
        let id: UUID
        var url: URL?
        var releases: [ShowRSSRelease]
        var series: [Int: Series]
        var refreshed: Date
    }

    nonisolated private struct Saved: Codable {
        let version: Int
        let feeds: [Feed]
    }

    nonisolated struct Recent: Identifiable {
        let series: Series
        let release: ShowRSSRelease
        let id: String
    }

    var recent: [Recent] { Array(feedEpisodes.prefix(24)) }
    var shows: [Recent] {
        var seen = Set<String>()
        return feedEpisodes.filter { seen.insert($0.series.imdb).inserted }.sorted {
            let comparison = $0.series.name.localizedStandardCompare($1.series.name)
            return comparison == .orderedSame ? $0.series.imdb < $1.series.imdb : comparison == .orderedAscending
        }
    }

    var feedEpisodes: [Recent] {
        let entries = feeds.flatMap { feed in
            feed.releases.compactMap { release -> Recent? in
                guard let id = release.externalID, let series = feed.series[id],
                      let episode = release.episode else { return nil }
                return Recent(series: series, release: release,
                    id: "\(series.imdb):\(episode.season):\(episode.number)")
            }
        }.sorted { ($0.release.published ?? .distantPast) > ($1.release.published ?? .distantPast) }
        var seen = Set<String>()
        return entries.filter { seen.insert($0.id).inserted }
    }

    func unresolved(_ feed: Feed) -> [ShowRSSRelease] {
        feed.releases.filter { release in
            release.episode == nil || release.externalID.flatMap { feed.series[$0] } == nil
        }
    }

    private(set) var feeds: [Feed] = []
    private(set) var busy = false
    private(set) var failed: Set<UUID> = []
    private(set) var storageUnavailable = false
    private let file: URL?
    private let fetch: ShowRSSFeed.Fetch
    private var attemptedPosterRefresh = false

    init(file: URL? = URL.applicationSupportDirectory.appending(path: "CueShowRSS-v1.json"),
         fetch: @escaping ShowRSSFeed.Fetch = ShowRSSFeed.fetch) {
        self.file = file
        self.fetch = fetch
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 8 * 1024 * 1024 else { throw ShowRSSFeed.Failure.invalidFeed }
            let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
            guard saved.version == 1, saved.feeds.count <= 12 else { throw ShowRSSFeed.Failure.invalidFeed }
            feeds = saved.feeds
        } catch { storageUnavailable = true }
    }

    #if DEBUG
    convenience init(fixture: Feed) {
        self.init(file: nil)
        feeds = [fixture]
    }
    #endif

    private func persist(_ list: [Feed]) throws {
        guard !storageUnavailable else { throw ShowRSSFeed.Failure.unavailable }
        if let file {
            let data = try JSONEncoder().encode(Saved(version: 1, feeds: list))
            guard data.count <= 8 * 1024 * 1024 else { throw ShowRSSFeed.Failure.invalidFeed }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        }
        feeds = list
    }

    func preview(_ url: URL) async throws -> Feed {
        try await Self.load(url, previous: nil, fetch: fetch)
    }

    func add(_ feed: Feed) throws {
        guard !busy, feeds.count < 12, let url = feed.url, ShowRSSFeed.accepts(url),
              !feeds.contains(where: { (try? address(for: $0)) == url }) else {
            throw ShowRSSFeed.Failure.invalidFeed
        }
        var saved = feed
        if ShowRSSFeed.isPersonal(url) {
            try ShowRSSFeedSecrets.store(url, for: feed.id)
            saved.url = nil
        }
        do { try persist(feeds + [saved]) }
        catch {
            if saved.url == nil { try? ShowRSSFeedSecrets.remove(feed.id) }
            throw error
        }
    }

    func remove(_ id: UUID) throws {
        guard let feed = feeds.first(where: { $0.id == id }) else { return }
        let privateURL = feed.url == nil ? try? address(for: feed) : nil
        if feed.url == nil { try ShowRSSFeedSecrets.remove(id) }
        do { try persist(feeds.filter { $0.id != id }) }
        catch {
            if let privateURL { try? ShowRSSFeedSecrets.store(privateURL, for: id) }
            throw error
        }
        failed.remove(id)
    }

    func refresh(dueOnly: Bool = false) async {
        guard !busy, !storageUnavailable else { return }
        busy = true
        defer { busy = false }
        let cutoff = Date().addingTimeInterval(-30 * 60)
        let backfill = file != nil && !attemptedPosterRefresh
        attemptedPosterRefresh = true
        for feed in feeds where !dueOnly || feed.refreshed < cutoff
            || (backfill && feed.series.values.contains { $0.poster == nil }) {
            do {
                var fresh = try await Self.load(address(for: feed), previous: feed, fetch: fetch)
                fresh.url = feed.url
                try Task.checkCancellation()
                guard feeds.contains(where: { $0.id == feed.id }) else { continue }
                try persist(feeds.map { $0.id == feed.id ? fresh : $0 })
                failed.remove(feed.id)
            } catch {
                if Task.isCancelled { return }
                if feeds.contains(where: { $0.id == feed.id }) { failed.insert(feed.id) }
            }
        }
    }

    func sources(for details: CoreSnapshot.Details, videoID: String) -> [ShowRSSRelease] {
        let videos = details.videos.compactMap { video -> ShowRSSEpisodeMatcher.Video? in
            guard let season = video.season, let episode = video.episode else { return nil }
            return .init(id: video.id, season: Int(season), episode: Int(episode))
        }
        guard details.kind == "series", details.status == .ready else { return [] }
        var seen = Set<String>()
        return feeds.flatMap { feed in
            feed.series.keys.sorted().flatMap { id -> [ShowRSSRelease] in
                guard feed.series[id]?.imdb == details.id else { return [] }
                return ShowRSSEpisodeMatcher.candidates(feed.releases, externalID: id, videos: videos)[videoID] ?? []
            }
        }.filter { seen.insert($0.hash).inserted }
    }

    private func address(for feed: Feed) throws -> URL {
        if let url = feed.url { return url }
        return try ShowRSSFeedSecrets.read(feed.id)
    }

    private nonisolated static func load(_ url: URL, previous: Feed?, fetch: ShowRSSFeed.Fetch) async throws -> Feed {
        let fresh = try await ShowRSSFeed.load(url, fetch: fetch)
        var series = previous?.series ?? [:]
        let candidates = Set(fresh.compactMap(\.externalID)).filter { $0 > 0 }.sorted()
        for id in candidates.prefix(24) where series[id]?.poster == nil {
            try Task.checkCancellation()
            do {
                let match = try await lookup(id, fetch: fetch)
                if let previous = series[id] {
                    guard previous.imdb == match.imdb else { continue }
                    var updated = previous
                    updated.poster = match.poster
                    series[id] = updated
                    continue
                }
                let names = fresh.filter { $0.externalID == id }.compactMap(\.showName)
                if !names.isEmpty && names.allSatisfy({ name in
                    ([match.name] + match.aliases).contains(where: { normalize($0) == normalize(name) })
                }) { series[id] = match }
            } catch {
                try Task.checkCancellation()
            }
        }
        var seen = Set<String>()
        let retained = (fresh + (previous?.releases ?? [])).filter {
            seen.insert("\($0.externalID ?? 0):\($0.hash):\($0.title)").inserted
        }.prefix(256)
        let active = Set(retained.compactMap(\.externalID))
        return Feed(id: previous?.id ?? UUID(), url: url, releases: Array(retained),
                    series: series.filter { active.contains($0.key) }, refreshed: Date())
    }

    private nonisolated static func normalize(_ name: String) -> String {
        name.replacingOccurrences(of: #"\s*\([0-9]{4}\)$"#, with: "", options: .regularExpression)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .filter { $0.isLetter || $0.isNumber }
    }

    private nonisolated static func lookup(_ id: Int, fetch: ShowRSSFeed.Fetch) async throws -> Series {
        struct Record: Decodable {
            struct IDs: Decodable { let imdb: String? }
            struct Artwork: Decodable { let medium: URL? }
            let image: Artwork?
            let id: Int
            let name: String
            let externals: IDs
        }
        struct Alias: Decodable { let name: String }
        let root = URL(string: "https://api.tvmaze.com/shows/\(id)")!
        let show = try JSONDecoder().decode(Record.self, from: await fetch(root, 128 * 1024))
        guard show.id == id, let imdb = show.externals.imdb,
              imdb.wholeMatch(of: /tt[0-9]{7,12}/) != nil else { throw ShowRSSFeed.Failure.invalidFeed }
        let aliases = try? JSONDecoder().decode([Alias].self, from: await fetch(root.appending(path: "akas"), 128 * 1024))
        return Series(imdb: imdb, name: String(show.name.prefix(200)),
                      aliases: (aliases ?? []).prefix(100).map { String($0.name.prefix(200)) }, poster: show.image?.medium)
    }
}
