import Foundation

nonisolated struct ShowRSSRelease: Codable, Sendable {
    let title: String
    let externalID: Int?
    let magnet: URL
    let hash: String
    let size: UInt64?
    var showName: String? = nil
    var published: Date? = nil

    var episode: (season: Int, number: Int)? {
        let matches = title.matches(of: /\b([0-9]{1,3})[xX]([0-9]{1,4})\b/)
        guard matches.count == 1, let match = matches.first,
              !title.contains(/\b[0-9]{1,3}[xX][0-9]{1,4}(?:[-+]|[xX][0-9])/),
              let season = Int(match.1), let episode = Int(match.2) else { return nil }
        return (season, episode)
    }
}

nonisolated enum ShowRSSFeed {
    enum Failure: Error { case invalidFeed, invalidURL, unavailable }
    static let limit = 2 * 1024 * 1024

    static func parse(_ data: Data) throws -> [ShowRSSRelease] {
        guard data.count <= limit, let xml = String(data: data, encoding: .utf8),
              !xml.contains("\u{0}"), !xml.contains("<!DOCTYPE") else { throw Failure.invalidFeed }
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), reader.validRoot, reader.hasChannel else { throw Failure.invalidFeed }
        return reader.releases
    }

    static func isPersonal(_ url: URL) -> Bool {
        url.path.wholeMatch(of: /\/user\/[0-9]+\.rss/) != nil
    }

    static func accepts(_ url: URL) -> Bool {
        url.absoluteString.utf8.count <= 4096 &&
            url.scheme == "https" && url.host == "showrss.info" && url.port == nil &&
            url.user == nil && url.password == nil && url.fragment == nil &&
            (isPersonal(url) || url.path.wholeMatch(of: /\/show\/[0-9]+\.rss/) != nil)
    }

    typealias Fetch = @Sendable (URL, Int) async throws -> Data

    static func load(_ url: URL, fetch: Fetch) async throws -> [ShowRSSRelease] {
        guard accepts(url) else { throw Failure.invalidURL }
        return try await parse(fetch(url, limit))
    }

    static func fetch(_ url: URL, limit: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.invalidFeed }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }

    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var path: [String] = []
        var validRoot = false
        var hasChannel = false
        var count = 0
        var releases: [ShowRSSRelease] = []
        var fields: [String: String] = [:]
        var key: String?
        var value = ""
        var enclosure: String?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI uri: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            path.append(name)
            if path.count == 1 { validRoot = name == "rss" && attributes["version"] == "2.0" }
            if path == ["rss", "channel"] { hasChannel = true }
            if path.count > 32 { parser.abortParsing() }
            if path == ["rss", "channel", "item"] {
                count += 1
                if count > 1024 { parser.abortParsing() }
                fields = [:]; enclosure = nil
            }
            guard path.count == 4, path.dropLast() == ["rss", "channel", "item"] else { return }
            if name == "enclosure", uri?.isEmpty != false {
                enclosure = attributes["url"]
                fields["length"] = attributes["length"]
            }
            if (uri?.isEmpty != false && ["title", "link", "pubDate"].contains(name)) ||
                (uri == "https://showrss.info" && ["external_id", "info_hash", "show_name"].contains(name)) {
                key = name; value = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if path.count == 4, key != nil {
                value += string
                if value.utf8.count > 16384 { parser.abortParsing() }
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if path.count == 4, let key {
                fields[key] = value.trimmingCharacters(in: .whitespacesAndNewlines)
                self.key = nil
            }
            if path == ["rss", "channel", "item"], let release = finishItem() { releases.append(release) }
            path.removeLast()
        }

        private static func publicationDate(_ value: String) -> Date? {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            return formatter.date(from: value)
        }

        private func finishItem() -> ShowRSSRelease? {
            guard let title = fields["title"], !title.isEmpty,
                  let raw = enclosure ?? fields["link"], raw.utf8.count <= 16384,
                  let parts = URLComponents(string: raw), parts.scheme == "magnet",
                  parts.host == nil, parts.path.isEmpty, parts.fragment == nil,
                  let url = parts.url, let query = parts.queryItems else { return nil }
            let exact = query.filter { $0.name == "xt" }
            guard exact.count == 1, let topic = exact.first?.value, topic.hasPrefix("urn:btih:") else { return nil }
            let hash = topic.dropFirst(9).lowercased()
            guard hash.wholeMatch(of: /[a-f0-9]{40}/) != nil,
                  fields["info_hash"].map({ $0.lowercased() == hash }) != false else { return nil }
            let trackers = query.filter { $0.name == "tr" }
            guard trackers.count <= 32, query.allSatisfy({ ["xt", "dn", "tr"].contains($0.name) }),
                  trackers.allSatisfy({ item in
                      guard let address = item.value, address.utf8.count <= 2048,
                            let tracker = URLComponents(string: address), let scheme = tracker.scheme else { return false }
                      return ["http", "https", "udp"].contains(scheme) && tracker.host != nil &&
                          tracker.user == nil && tracker.password == nil && tracker.fragment == nil
                  }) else { return nil }
            let size = fields["length"].flatMap(UInt64.init)
            return ShowRSSRelease(title: String(title.prefix(512)), externalID: fields["external_id"].flatMap(Int.init),
                                  magnet: url, hash: hash, size: size == 0 ? nil : size,
                                  showName: fields["show_name"].map { String($0.prefix(200)) },
                                  published: fields["pubDate"].flatMap(Self.publicationDate))
        }
    }
}
