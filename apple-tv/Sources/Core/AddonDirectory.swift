import Foundation

/// Public discovery only. Installation and account state stay in Stremio Core.
nonisolated final class AddonDirectory: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    enum Catalog: String, CaseIterable, Sendable { case official, community }
    enum Failure: Error { case invalidResponse, unavailable }
    struct Entry: Identifiable, Sendable {
        let id: String
        let name: String
        let description: String
        let manifestURL: URL
        let streams: Bool
        let configurationRequired: Bool
        let configurable: Bool
        var configurationURL: URL? {
            guard configurable else { return nil }
            return manifestURL.deletingLastPathComponent().appendingPathComponent("configure")
        }
    }
    static func decode(_ data: Data) throws -> [Entry] {
        guard data.count <= 2_097_152,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let addons = object["addons"] as? [[String: Any]], addons.count <= 1024 else { throw Failure.invalidResponse }
        var seen = Set<String>()
        return addons.compactMap { addon in
            guard let raw = addon["transportUrl"] as? String, raw.utf8.count <= 2048,
                  let url = URL(string: raw), url.scheme == "https", url.host != nil,
                  url.user == nil, url.password == nil, url.fragment == nil,
                  url.path.hasSuffix("/manifest.json"),
                  let manifest = addon["manifest"] as? [String: Any],
                  let name = manifest["name"] as? String, !name.isEmpty,
                  seen.insert(url.absoluteString).inserted else { return nil }
            let hints = manifest["behaviorHints"] as? [String: Any] ?? [:]
            let required = hints["configurationRequired"] as? Bool ?? false
            let resources = manifest["resources"] as? [Any] ?? []
            return Entry(id: url.absoluteString, name: String(name.prefix(128)),
                         description: String((manifest["description"] as? String ?? "").prefix(1000)),
                         manifestURL: url, streams: resources.contains { ($0 as? String ?? ($0 as? [String: Any])?["name"] as? String) == "stream" },
                         configurationRequired: required, configurable: required || (hints["configurable"] as? Bool ?? false))
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func load(_ catalog: Catalog) async throws -> [Entry] {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let url = URL(string: "https://v3-cinemeta.strem.io/addon_catalog/all/\(catalog.rawValue).json")!
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 2_097_152 else { throw Failure.invalidResponse }
            data.append(byte)
        }
        try Task.checkCancellation()
        return try Self.decode(data)
    }
}
