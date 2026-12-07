import Foundation
import Observation

@MainActor @Observable
final class ShowRSSSubscriptions {
    nonisolated struct Series: Codable, Sendable {
        let imdb: String
        let name: String
        let aliases: [String]
    }

    nonisolated struct Feed: Codable, Identifiable, Sendable {
        let id: UUID
        let url: URL
        var releases: [ShowRSSRelease]
        var series: [Int: Series]
        var refreshed: Date
    }

    nonisolated private struct Saved: Codable {
        let version: Int
        let feeds: [Feed]
    }

    private(set) var feeds: [Feed] = []
    private(set) var busy = false
    private(set) var failed: Set<UUID> = []
    private(set) var storageUnavailable = false
    private let file: URL?

    init(file: URL? = URL.applicationSupportDirectory.appending(path: "CueShowRSS-v1.json")) {
        self.file = file
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 8 * 1024 * 1024 else { throw ShowRSSFeed.Failure.invalidFeed }
            let saved = try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
            guard saved.version == 1, saved.feeds.count <= 12 else { throw ShowRSSFeed.Failure.invalidFeed }
            feeds = saved.feeds
        } catch { storageUnavailable = true }
    }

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
        try await Self.load(url, previous: nil)
    }

    func add(_ feed: Feed) throws {
        guard !busy, feeds.count < 12, !feeds.contains(where: { $0.url == feed.url }) else {
            throw ShowRSSFeed.Failure.invalidFeed
        }
        try persist(feeds + [feed])
    }

    func remove(_ id: UUID) throws {
        try persist(feeds.filter { $0.id != id })
        failed.remove(id)
    }

    func refresh(dueOnly: Bool = false) async {
        guard !busy, !storageUnavailable else { return }
        busy = true
        defer { busy = false }
        let cutoff = Date().addingTimeInterval(-30 * 60)
        for feed in feeds where !dueOnly || feed.refreshed < cutoff {
            do {
                let fresh = try await Self.load(feed.url, previous: feed)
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

    private nonisolated static func load(_ url: URL, previous: Feed?) async throws -> Feed {
        let fresh = try await ShowRSSFeed.loadPublic(url)
        var series = previous?.series ?? [:]
        let candidates = Set(fresh.compactMap(\.externalID)).filter { $0 > 0 }.sorted()
        for id in candidates.prefix(24) where series[id] == nil {
            try Task.checkCancellation()
            do {
                let match = try await lookup(id)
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

    private nonisolated static func lookup(_ id: Int) async throws -> Series {
        struct Record: Decodable {
            struct IDs: Decodable { let imdb: String? }
            let id: Int
            let name: String
            let externals: IDs
        }
        struct Alias: Decodable { let name: String }
        let root = URL(string: "https://api.tvmaze.com/shows/\(id)")!
        let show = try JSONDecoder().decode(Record.self, from: await ShowRSSFeed.fetch(root, limit: 128 * 1024))
        guard show.id == id, let imdb = show.externals.imdb,
              imdb.wholeMatch(of: /tt[0-9]{7,12}/) != nil else { throw ShowRSSFeed.Failure.invalidFeed }
        let aliases = try? JSONDecoder().decode([Alias].self, from: await ShowRSSFeed.fetch(root.appending(path: "akas"), limit: 128 * 1024))
        return Series(imdb: imdb, name: String(show.name.prefix(200)),
                      aliases: (aliases ?? []).prefix(100).map { String($0.name.prefix(200)) })
    }
}
