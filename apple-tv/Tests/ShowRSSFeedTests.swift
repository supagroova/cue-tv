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

    func testRejectsMalformedXMLAndDTD() {
        for xml in ["<rss version=\"2.0\"><channel>", "<!DOCTYPE rss><rss version=\"2.0\"><channel/></rss>"] {
            XCTAssertThrowsError(try ShowRSSFeed.parse(Data(xml.utf8)))
        }
    }
}
