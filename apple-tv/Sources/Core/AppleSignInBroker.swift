import Foundation
import Security

nonisolated struct AppleSignInCredentials: Codable, Sendable {
    let token: String
    let sub: String
    let email: String
    let name: String
    var valid: Bool {
        !token.isEmpty && !sub.isEmpty && [(token, 16384), (sub, 512), (email, 512), (name, 1024)].allSatisfy {
            $0.0.utf8.count <= $0.1 && !$0.0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        }
    }
}

/// Mirrors Stremio Web's Apple broker flow. State and credentials never enter logs or disk.
nonisolated final class AppleSignInBroker: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    enum Failure: Error { case unavailable, invalidResponse, expired }
    let state: String
    var loginURL: URL { URL(string: "https://www.strem.io/login-apple/" + state)! }
    override init() {
        var bytes = [UInt8](repeating: 0, count: 16)
        // UUID is a safe fallback if the system random provider is unavailable.
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess {
            state = bytes.map { String(format: "%02x", $0) }.joined()
        } else { state = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
        super.init()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    static func decode(_ data: Data) throws -> AppleSignInCredentials? {
        guard data.count <= 32768 else { throw Failure.invalidResponse }
        struct User: Decodable { let token: String; let sub: String; let email: String; let name: String? }
        struct Response: Decodable { let user: User? }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let user = response.user else { return nil }
        let credentials = AppleSignInCredentials(token: user.token, sub: user.sub, email: user.email, name: user.name ?? "")
        guard credentials.valid else { throw Failure.invalidResponse }
        return credentials
    }
    func credentials() async throws -> AppleSignInCredentials {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(180))
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await Task.sleep(for: .seconds(2))
            do {
                let (stream, response) = try await session.bytes(from: URL(string: "https://www.strem.io/login-apple-get-acc/" + state)!)
                guard let response = response as? HTTPURLResponse, response.statusCode == 200 else { continue }
                var data = Data()
                for try await byte in stream {
                    guard data.count < 32768 else { throw Failure.invalidResponse }
                    data.append(byte)
                }
                if let credentials = try Self.decode(data) {
                    try Task.checkCancellation()
                    return credentials
                }
            } catch is CancellationError { throw CancellationError() }
            catch let failure as Failure { throw failure }
            catch {
                try Task.checkCancellation()
                // The broker returns no user until the browser login completes.
            }
        }
        throw Failure.expired
    }
}
