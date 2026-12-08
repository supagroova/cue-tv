import Foundation
import XCTest
@testable import SittingRoomTV

nonisolated final class ShowRSSFeedTests: XCTestCase {
    func testMatchesExactVideoAndKeepsAlternatives() throws {
        let first = String(repeating: "a", count: 40)
        let second = String(repeating: "b", count: 40)
        let entries = [first, first, second].map { hash in
            """
            <item><title>Fixture 3x08 1080p</title><show:external_id>50415</show:external_id>
            <enclosure url="magnet:?xt=urn:btih:\(hash)&amp;dn=Fixture" length="0"/></item>
            """
        }.joined()
        let feed = Data("<rss version=\"2.0\" xmlns:show=\"https://showrss.info\"><channel>\(entries)</channel></rss>".utf8)
        let releases = try ShowRSSFeed.parse(feed)
        XCTAssertEqual(releases.count, 3)
        XCTAssertNil(releases.first?.size)
        let video = ShowRSSEpisodeMatcher.Video(id: "fixture:canonical", season: 3, episode: 8)
        for _ in 0..<2 {
            let result = ShowRSSEpisodeMatcher.candidates(releases, externalID: 50415, videos: [video])
            XCTAssertEqual(result[video.id]?.map(\.hash), [first, second])
        }
        XCTAssertTrue(ShowRSSEpisodeMatcher.candidates(releases, externalID: 50415, videos: [video, video]).isEmpty)
    }

    @MainActor func testSubscriptionPersistsAndMatchesOnlyCurrentSeriesThenRemoves() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "feeds.json")
        let feedURL = try XCTUnwrap(URL(string: "https://showrss.info/show/42.rss"))
        let hash = String(repeating: "a", count: 40)
        let release = ShowRSSRelease(title: "Fixture 2x03", externalID: 42,
            magnet: try XCTUnwrap(URL(string: "magnet:?xt=urn:btih:\(hash)")), hash: hash, size: nil)
        let feed = ShowRSSSubscriptions.Feed(id: UUID(), url: feedURL, releases: [release],
            series: [42: .init(imdb: "tt0000042", name: "Fixture", aliases: [])], refreshed: Date())
        try ShowRSSSubscriptions(file: file).add(feed)
        let reopened = ShowRSSSubscriptions(file: file)
        let video = CoreSnapshot.Video(id: "fixture:canonical", title: "Test", season: 2, episode: 3, watched: false)
        func details(_ id: String) -> CoreSnapshot.Details {
            .init(watched: nil, status: .ready, id: id, kind: "series", name: nil, description: nil,
                  videos: [video], videoTotal: 1, videoOffset: 0, seasons: [2], selectedSeason: nil)
        }
        XCTAssertEqual(reopened.sources(for: details("tt0000042"), videoID: video.id).map(\.hash), [hash])
        XCTAssertTrue(reopened.sources(for: details("tt0000043"), videoID: video.id).isEmpty)
        XCTAssertThrowsError(try reopened.add(feed))
        try reopened.remove(feed.id)
        XCTAssertTrue(ShowRSSSubscriptions(file: file).feeds.isEmpty)
    }

    @MainActor func testPersonalURLStaysInKeychainAndRecentIgnoresUnmatchedItems() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = directory.appending(path: "feeds.json")
        let id = UUID()
        defer {
            try? ShowRSSFeedSecrets.remove(id)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = try XCTUnwrap(URL(string: "https://showrss.info/user/999999999.rss?magnets=true&namespaces=true&quality=fhd"))
        XCTAssertTrue(ShowRSSFeed.accepts(url))
        XCTAssertFalse(ShowRSSFeed.accepts(try XCTUnwrap(URL(string: "https://showrss.example/user/999999999.rss"))))
        let hash = String(repeating: "b", count: 40)
        let xml = """
        <rss version="2.0" xmlns:tv="https://showrss.info"><channel>
          <item><title>Fixture 1x02</title><link>magnet:?xt=urn:btih:\(hash)</link><tv:external_id>42</tv:external_id>
          <pubDate>Mon, 7 Dec 2026 10:00:00 +0000</pubDate></item>
          <item><title>Other 2026-12-07</title><link>magnet:?xt=urn:btih:\(hash)</link><tv:external_id>43</tv:external_id></item>
        </channel></rss>
        """
        let releases = try ShowRSSFeed.parse(Data(xml.utf8))
        XCTAssertEqual(releases.count, 2)
        XCTAssertNotNil(releases.first?.published)
        let feed = ShowRSSSubscriptions.Feed(id: id, url: url, releases: releases,
            series: [42: .init(imdb: "tt0000042", name: "Fixture", aliases: [])], refreshed: Date())
        try ShowRSSSubscriptions(file: file).add(feed)
        let stored = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(stored.contains("999999999"))
        XCTAssertFalse(stored.contains("quality=fhd"))
        let reopened = ShowRSSSubscriptions(file: file)
        XCTAssertEqual(try ShowRSSFeedSecrets.read(id), url)
        XCTAssertEqual(reopened.recent.map(\.series.imdb), ["tt0000042"])
        XCTAssertEqual(reopened.unresolved(try XCTUnwrap(reopened.feeds.first)).map(\.title), ["Other 2026-12-07"])
        try reopened.remove(id)
        XCTAssertThrowsError(try ShowRSSFeedSecrets.read(id))
    }

    func testSelectsOnlyUnambiguousTorrentVideo() {
        let episode = ShowRSSEpisodeMatcher.Number(season: 2, episode: 3)
        func file(_ index: Int, _ path: String, padding: Bool = false) -> TorrentMetadataSnapshot.File {
            .init(index: index, path: path, bytes: 42, padding: padding)
        }
        let exact = file(7, "Show/Show.S02E03-episode03.mkv")
        let wrong = file(6, "Show/Show.S02E04.mp4")
        let other = file(2, "Show/video.mp4")
        let sample = file(9, "Show/Sample/Show.S02E03.mp4")
        let padding = file(8, "Show/Show.S02E03.mp4", padding: true)
        XCTAssertEqual(ShowRSSEpisodeMatcher.playbackFile(in: [other, sample, padding], episode: nil), 2)
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [other, wrong], episode: nil))
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [sample, padding], episode: nil))
        XCTAssertEqual(ShowRSSEpisodeMatcher.playbackFile(in: [wrong, exact, sample, padding], episode: episode), 7)
        XCTAssertEqual(ShowRSSEpisodeMatcher.playbackFile(in: [other, sample], episode: episode), 2)
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [wrong], episode: episode))
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [wrong, other], episode: episode))
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [exact, file(3, "Show.2x03.mp4")], episode: episode))
        XCTAssertNil(ShowRSSEpisodeMatcher.playbackFile(in: [file(1, "Show.S02E03E04.mp4")], episode: episode))
    }

    func testRejectsMalformedXMLAndDTD() {
        for xml in ["<rss version=\"2.0\"><channel>", "<!DOCTYPE rss><rss version=\"2.0\"><channel/></rss>"] {
            XCTAssertThrowsError(try ShowRSSFeed.parse(Data(xml.utf8)))
        }
    }
}
