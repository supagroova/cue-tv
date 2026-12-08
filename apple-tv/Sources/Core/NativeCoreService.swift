import Foundation
import CueCore

nonisolated struct CoreSnapshot: Decodable, Sendable {
    enum Status: String, Decodable, Sendable { case starting, ready, stopped }
    struct Addon: Decodable, Sendable {
        enum Status: String, Decodable, Sendable { case loading, ready, failed }
        let status: Status
        let installed: Bool
        let configurationRequired: Bool?
        let id: String?
        let name: String?
    }
    struct InstalledAddon: Decodable, Sendable {
        let index: Int; let name: String; let version: String
        let streams: Bool; let catalogs: Bool; let subtitles: Bool
        var capabilities: String {
            [streams ? "Streams" : nil, catalogs ? "Catalogues" : nil, subtitles ? "Subtitles" : nil].compactMap { $0 }.joined(separator: " · ")
        }
    }
    struct CatalogChoice: Decodable, Sendable { let searchable: Bool; let index: Int; let name: String; let kind: String; var addonName: String? = nil }
    struct CatalogItem: Decodable, Sendable { let id: String; let name: String; let kind: String; var poster: URL? = nil }
    struct Library: Decodable, Sendable { let items: [CatalogItem]; let offset: Int; let total: Int }
    struct Catalog: Decodable, Sendable { let status: Addon.Status; let items: [CatalogItem]; let hasMore: Bool; let offset: Int }
    struct SeriesResume: Decodable, Sendable {
        let metaId: String
        let videoId: String
        let time: UInt64
        let duration: UInt64
    }
    struct Video: Decodable, Sendable { let id: String; let title: String; let season: UInt32?; let episode: UInt32?; let watched: Bool?; var thumbnail: URL? = nil; var overview: String? = nil }
    struct Details: Decodable, Sendable { let watched: Bool?; let status: Addon.Status; let id: String; let kind: String; let name: String?; let description: String?; let videos: [Video]; let videoTotal: Int; let videoOffset: Int; let seasons: [UInt32]; let selectedSeason: UInt32?; var background: URL? = nil }
    struct Source: Decodable, Sendable {
        enum Kind: String, Decodable, Sendable { case torrent, http, unsupported }
        let addonIndex: Int?; let addonName: String?
        let index: Int; let kind: Kind; let name: String?; let description: String?; let sizeBytes: UInt64?
    }
    struct Sources: Decodable, Sendable { let status: Addon.Status; let loading: Bool; let videoId: String; let items: [Source]; let offset: Int; let total: Int; var supportedTotal: Int? = nil; var providerFailed: Bool? = nil }
    struct Sync: Decodable, Sendable {
        enum State: String, Decodable, Sendable {
            case idle, syncing, waiting
            case reauthenticationRequired = "reauthentication_required"
        }
        let pendingTitles: Int
        let reauthenticating: Bool?
        let reauthSequence: UInt64?
        let state: State
    }
    struct Model: Decodable, Sendable {
        let sync: Sync?
        let authenticated: Bool
        let revision: UInt64
        let sourceGeneration: UInt64?
        let stopped: Bool
        let interfaceLanguage: String
        let catalogs: [CatalogChoice]
        var searchCatalogs: [CatalogChoice]? = nil
        let catalogChoicesOffset: Int
        let catalogTotal: Int
        let sources: Sources?
        let details: Details?
        let detailsInLibrary: Bool?
        let library: Library?
        let continuingSeries: [SeriesResume]?
        let catalog: Catalog?
        let installedAddons: [InstalledAddon]?
        let addonSequence: UInt64?
        let addonCount: Int
        let addon: Addon?
        let pendingEffects: Int
        let error: String?
    }
    let version: Int
    let session: UInt64
    let status: Status
    let model: Model?
    let error: String?
}

nonisolated struct CoreSubtitle: Decodable, Sendable {
    let id: String
    let language: String
    let label: String?
    let url: String
}

nonisolated struct CoreSubtitleDiscovery: Decodable, Sendable {
    let tracks: [CoreSubtitle]
    let failedProviders: Int
}

nonisolated struct CoreTorrentRequest: Decodable, Sendable {
    var playbackToken: UInt64 = 0
    var subtitles: [CoreSubtitle] = []
    let metaId: String
    let videoId: String
    let kind: String
    let magnet: String
    let fileIndex: UInt16?
    let fileMustInclude: [String]
}

nonisolated struct CoreHTTPSRequest: Decodable, Sendable {
    var playbackToken: UInt64 = 0
    var subtitles: [CoreSubtitle] = []
    let metaId: String
    let videoId: String
    let kind: String
    let url: String
}

extension CoreTorrentRequest {
    nonisolated enum CodingKeys: String, CodingKey { case playbackToken, subtitles, metaId, videoId, kind, magnet, fileIndex, fileMustInclude }
    nonisolated init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        playbackToken = try values.decode(UInt64.self, forKey: .playbackToken)
        subtitles = try values.decodeIfPresent([CoreSubtitle].self, forKey: .subtitles) ?? []
        metaId = try values.decode(String.self, forKey: .metaId)
        videoId = try values.decode(String.self, forKey: .videoId)
        kind = try values.decode(String.self, forKey: .kind)
        magnet = try values.decode(String.self, forKey: .magnet)
        fileIndex = try values.decodeIfPresent(UInt16.self, forKey: .fileIndex)
        fileMustInclude = try values.decode([String].self, forKey: .fileMustInclude)
    }
}
extension CoreHTTPSRequest {
    nonisolated enum CodingKeys: String, CodingKey { case playbackToken, subtitles, metaId, videoId, kind, url }
    nonisolated init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        playbackToken = try values.decode(UInt64.self, forKey: .playbackToken)
        subtitles = try values.decodeIfPresent([CoreSubtitle].self, forKey: .subtitles) ?? []
        metaId = try values.decode(String.self, forKey: .metaId)
        videoId = try values.decode(String.self, forKey: .videoId)
        kind = try values.decode(String.self, forKey: .kind)
        url = try values.decode(String.self, forKey: .url)
    }
}

nonisolated private struct CoreSourceReply<Request: Decodable & Sendable>: Decodable, Sendable {
    let version: Int
    let session: UInt64
    let ticket: UInt64
    let request: Request?
    let error: String?
}

nonisolated enum CorePlaybackAction: UInt8, Sendable {
    case start = 0, seek, played, pause, unpause, checkpoint, close, retire
    var returnsProgress: Bool { [.seek, .played, .pause, .unpause].contains(self) }
}
nonisolated struct CorePlaybackProgress: Decodable, Sendable {
    let time: UInt64
    let duration: UInt64
    let timeWatched: UInt64
    let watched: Bool
}

nonisolated protocol CoreService: Sendable {
    func playback(token: UInt64, action: CorePlaybackAction, time: UInt64, duration: UInt64) async throws -> CorePlaybackProgress?
    func startPlayback(token: UInt64) async throws
    func checkpointPlayback(token: UInt64) async throws
    func closePlayback(token: UInt64) async throws
    func start() async throws
    func accountIdentity() async throws -> String?
    func login(email: String, password: String) async throws
    func reauthenticate(email: String, password: String) async throws -> UInt64
    func cancelReauthentication(sequence: UInt64) async throws
    func retrySync() async throws
    func logout() async throws
    func snapshot() async throws -> CoreSnapshot
    func setInterfaceLanguage(_ language: String) async throws
    func loadAddon(_ manifestURL: String) async throws
    func refreshAddons(expectedRevision: UInt64) async throws
    func installAddon(expectedRevision: UInt64) async throws
    func selectDetailsSeason(_ season: UInt32?, expectedRevision: UInt64) async throws
    func showDetailsVideos(offset: Int, expectedRevision: UInt64) async throws
    func loadSources(videoIndex: Int?, expectedRevision: UInt64) async throws
    func cancelSources(generation: UInt64) async throws
    func showSources(offset: Int, expectedRevision: UInt64) async throws
    func setDetailsLibrary(_ member: Bool, expectedRevision: UInt64) async throws
    func setDetailsWatched(_ watched: Bool, videoID: String?, expectedRevision: UInt64) async throws
    func showLibrary(offset: Int, expectedRevision: UInt64) async throws
    func loadLibraryDetails(index: Int, expectedRevision: UInt64) async throws
    func loadDetails(index: Int, expectedRevision: UInt64) async throws
    func loadCatalog(index: Int, expectedRevision: UInt64) async throws
    func searchCatalog(index: Int, query: String, expectedRevision: UInt64) async throws
    func showCatalogChoices(offset: Int, expectedRevision: UInt64) async throws
    func showCatalogItems(offset: Int, expectedRevision: UInt64) async throws
    func discoverSubtitles(metaId: String, videoId: String, kind: String) async throws -> CoreSubtitleDiscovery
    func prepareTorrent(index: Int, expectedRevision: UInt64) async throws -> CoreTorrentRequest
    func prepareHTTPS(index: Int, expectedRevision: UInt64) async throws -> CoreHTTPSRequest
    func stop() async throws
}

/// Serializes native admission off the UI actor; snapshots exclude account secrets.
actor NativeCoreService: CoreService {
    enum Failure: Error, Equatable { case unavailable, stopped, invalidRequest, busy, malformedSnapshot, shutdownTimeout, requestTimeout
        case requestFailed(String), refreshCleanupRequired(UInt64) }
    private let persistence: CorePersistenceConfiguration?
    enum Startup: Sendable {
        case guest, newAccount, restoreAccount(String)
        #if DEBUG && targetEnvironment(simulator)
        case fixtureAccount(UInt16)
        #endif
        var allowsLogin: Bool {
            switch self {
            case .newAccount: true
            #if DEBUG && targetEnvironment(simulator)
            case .fixtureAccount: true
            #endif
            default: false
            }
        }
    }
    private let startup: Startup
    private var refreshAdmissionInProgress = false
    /// Account restoration requires an identity from protected app storage.
    /// A missing/mismatched account fails rather than falling back to guest.
    init(persistence: CorePersistenceConfiguration? = nil, startup: Startup = .guest) {
        self.persistence = persistence
        self.startup = startup
    }
    nonisolated static func guest() async throws -> NativeCoreService {
        let configuration = try await CoreStorage.shared.prepare()
        return NativeCoreService(persistence: configuration)
    }
    nonisolated static func selected(selection: CoreAccountSelection = .shared, accountRoot: URL? = nil) async throws -> NativeCoreService {
        guard let account = try await selection.load() else { return try await guest() }
        let configuration = try await CoreStorage.account(id: account.namespace, root: accountRoot).prepareExistingAccount()
        return NativeCoreService(persistence: configuration, startup: .restoreAccount(account.userID))
    }
    private var retiringAccount = false
    private var handle: UInt64?
    private var retirement: Task<Void, any Error>?

    func start() throws {
        guard !retiringAccount else { throw Failure.stopped }
        guard retirement == nil else { throw Failure.busy }
        guard handle == nil else { return }
        if startup.allowsLogin, persistence == nil { throw Failure.invalidRequest }
        if case .restoreAccount(let expectedUser) = startup {
            guard persistence != nil, !expectedUser.isEmpty, expectedUser.utf8.count <= 512,
                  !expectedUser.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else { throw Failure.invalidRequest }
        }
        guard cue_core_abi_version() == 1 else { throw Failure.unavailable }
        let created: UInt64
        if let persistence {
            let path = Data(persistence.directory.path.utf8)
            created = path.withUnsafeBytes { pathBytes in
                persistence.key.withUnsafeBytes { keyBytes in
                    #if DEBUG && targetEnvironment(simulator)
                    if case .fixtureAccount(let port) = startup {
                        return cue_core_create_account_fixture(pathBytes.bindMemory(to: UInt8.self).baseAddress, pathBytes.count,
                            keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count, port)
                    }
                    #endif
                    if case .newAccount = startup {
                        return cue_core_create_account(pathBytes.bindMemory(to: UInt8.self).baseAddress, pathBytes.count,
                            keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count)
                    }
                    if case .restoreAccount(let expectedUser) = startup {
                        return Data(expectedUser.utf8).withUnsafeBytes { userBytes in
                            cue_core_restore_account(pathBytes.bindMemory(to: UInt8.self).baseAddress, pathBytes.count,
                                keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count,
                                userBytes.bindMemory(to: UInt8.self).baseAddress, userBytes.count)
                        }
                    }
                    return cue_core_create_persistent(pathBytes.bindMemory(to: UInt8.self).baseAddress, pathBytes.count,
                                               keyBytes.bindMemory(to: UInt8.self).baseAddress, keyBytes.count)
                }
            }
        } else { created = cue_core_create() }
        guard created != 0 else { throw Failure.unavailable }
        handle = created
    }

    /// Private account-selection input. Never present this value in diagnostics.
    func accountIdentity() throws -> String? {
        guard let handle, retirement == nil else { throw Failure.stopped }
        var bytes = [UInt8](repeating: 0, count: 512)
        let size = bytes.withUnsafeMutableBufferPointer { cue_core_account_identity(handle, $0.baseAddress, $0.count) }
        if size == 0 { return nil }
        guard size > 0 else { throw Failure.stopped }
        guard size <= bytes.count, let identity = String(bytes: bytes.prefix(size), encoding: .utf8),
              !identity.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { throw Failure.malformedSnapshot }
        return identity
    }

    /// Returns after queue admission; callers observe authenticated state/error separately.
    func login(email: String, password: String) throws {
        guard startup.allowsLogin else { throw Failure.invalidRequest }
        try admitCredentials(email: email, password: password, refresh: false)
    }

    func login(apple: AppleSignInCredentials) throws {
        guard startup.allowsLogin, apple.valid else { throw Failure.invalidRequest }
        guard let handle, retirement == nil else { throw Failure.stopped }
        let data = try JSONEncoder().encode(apple)
        let result = data.withUnsafeBytes { bytes in
            cue_core_login_apple(handle, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        switch result {
        case 0: return
        case -2: throw Failure.invalidRequest
        case -3: throw Failure.busy
        default: throw Failure.stopped
        }
    }

    /// Wait for native admission identity, not authentication completion. One caller
    /// owns admission at a time; cancellation targets only the expected next attempt.
    func reauthenticate(email: String, password: String) async throws -> UInt64 {
        try Task.checkCancellation()
        if case .guest = startup { throw Failure.invalidRequest }
        guard !refreshAdmissionInProgress else { throw Failure.busy }
        let initial = try snapshot()
        guard initial.model?.authenticated == true, let sync = initial.model?.sync,
              sync.state == .reauthenticationRequired, sync.reauthenticating != true,
              let previous = sync.reauthSequence, previous < UInt64.max else { throw Failure.invalidRequest }
        let expected = previous + 1
        refreshAdmissionInProgress = true
        defer { refreshAdmissionInProgress = false }
        try admitCredentials(email: email, password: password, refresh: true)
        do {
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while true {
                try Task.checkCancellation()
                let state = try snapshot()
                guard state.session == initial.session, state.status != .stopped,
                      state.model?.authenticated == true else { throw Failure.stopped }
                if let sequence = state.model?.sync?.reauthSequence, sequence > previous {
                    guard sequence == expected else { throw Failure.requestFailed("reauthentication_replaced") }
                    return sequence
                }
                guard ContinuousClock.now < deadline else { throw Failure.requestTimeout }
                try await Task.sleep(for: .milliseconds(20))
            }
        } catch {
            let original = error
            let cancellation = Task { try await self.cancelReauthentication(sequence: expected) }
            do { try await cancellation.value }
            catch { throw Failure.refreshCleanupRequired(expected) }
            throw original
        }
    }

    func cancelReauthentication(sequence: UInt64) async throws {
        guard sequence > 0 else { throw Failure.invalidRequest }
        // A released session has no remaining refresh work. Failed or in-flight
        // retirement retains its handle and must still report cleanup failure.
        guard handle != nil else { return }
        try dispatch(["version": 1, "action": "cancel_reauthentication", "sequence": sequence])
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while true {
            let state = try snapshot()
            guard state.status != .stopped, let handle else { throw Failure.stopped }
            if cue_core_reauthentication_cancelled(handle) == sequence { return }
            guard ContinuousClock.now < deadline else { throw Failure.requestTimeout }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func admitCredentials(email: String, password: String, refresh: Bool) throws {
        guard let handle, retirement == nil else { throw Failure.stopped }
        let emailBytes = Data(email.utf8)
        let passwordBytes = Data(password.utf8)
        let result = emailBytes.withUnsafeBytes { email in
            passwordBytes.withUnsafeBytes { password in
                if refresh {
                    return cue_core_reauthenticate(handle, email.bindMemory(to: UInt8.self).baseAddress, email.count,
                                                   password.bindMemory(to: UInt8.self).baseAddress, password.count)
                }
                return cue_core_login(handle, email.bindMemory(to: UInt8.self).baseAddress, email.count,
                                      password.bindMemory(to: UInt8.self).baseAddress, password.count)
            }
        }
        switch result {
        case 0: return
        case -2: throw Failure.invalidRequest
        case -3: throw Failure.busy
        default: throw Failure.stopped
        }
    }

    /// Queue admission only; sync state and command rejection arrive in snapshots.
    func retrySync() throws { try dispatch(["version": 1, "action": "retry_sync"]) }
    func logout() throws { try dispatch(["version": 1, "action": "logout"]) }

    func snapshot() throws -> CoreSnapshot {
        guard let handle, retirement == nil else { throw Failure.stopped }
        var bytes = [UInt8](repeating: 0, count: 256 * 1024)
        let length = bytes.withUnsafeMutableBufferPointer { cue_core_snapshot(handle, $0.baseAddress, $0.count) }
        guard length > 0, length <= bytes.count else { throw Failure.malformedSnapshot }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let value = try? decoder.decode(CoreSnapshot.self, from: Data(bytes.prefix(length))),
              value.version == 1, value.session == handle else { throw Failure.malformedSnapshot }
        return value
    }

    func setInterfaceLanguage(_ language: String) throws {
        try dispatch(["version": 1, "action": "set_language", "language": language])
    }

    func loadAddon(_ manifestURL: String) throws {
        try dispatch(["version": 1, "action": "load_addon", "url": manifestURL])
    }

    func refreshAddons(expectedRevision: UInt64) throws {
        try dispatch(["version": 1, "action": "refresh_addons", "revision": expectedRevision])
    }

    func installAddon(expectedRevision: UInt64) throws {
        try dispatch(["version": 1, "action": "install_addon", "revision": expectedRevision])
    }

    func selectDetailsSeason(_ season: UInt32?, expectedRevision: UInt64) throws {
        try dispatch(["version": 1, "action": "details_season", "season": season.map { $0 as Any } ?? NSNull(), "revision": expectedRevision])
    }

    func showDetailsVideos(offset: Int, expectedRevision: UInt64) throws {
        guard offset >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "details_videos", "offset": offset, "revision": expectedRevision])
    }

    func loadSources(videoIndex: Int?, expectedRevision: UInt64) throws {
        if let videoIndex, !(0..<24).contains(videoIndex) { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "load_sources", "index": videoIndex.map { $0 as Any } ?? NSNull(), "revision": expectedRevision])
    }

    func cancelSources(generation: UInt64) throws {
        try dispatch(["version": 1, "action": "cancel_sources", "generation": generation])
    }

    func showSources(offset: Int, expectedRevision: UInt64) throws {
        guard offset >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "source_window", "offset": offset, "revision": expectedRevision])
    }

    func loadFeedSeries(_ id: String, expectedRevision: UInt64) throws {
        try dispatch(["action": "load_feed_series", "version": 1, "id": id, "revision": expectedRevision])
    }
    func loadDetails(index: Int, expectedRevision: UInt64) throws {
        guard index >= 0 && index < 24 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "load_details", "index": index, "revision": expectedRevision])
    }

    func loadCatalog(index: Int, expectedRevision: UInt64) throws {
        guard index >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "load_catalog", "index": index, "revision": expectedRevision])
    }

    func searchCatalog(index: Int, query: String, expectedRevision: UInt64) throws {
        guard index >= 0, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              query.utf8.count <= 256 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "load_catalog", "index": index, "query": query, "revision": expectedRevision])
    }

    func showCatalogChoices(offset: Int, expectedRevision: UInt64) throws {
        guard offset >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "catalog_choices", "offset": offset, "revision": expectedRevision])
    }

    func showCatalogItems(offset: Int, expectedRevision: UInt64) throws {
        guard offset >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "catalog_items", "offset": offset, "revision": expectedRevision])
    }

    func showLibrary(offset: Int, expectedRevision: UInt64) throws {
        guard offset >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "library_window", "offset": offset, "revision": expectedRevision])
    }
    func loadLibraryDetails(index: Int, expectedRevision: UInt64) throws {
        guard index >= 0 else { throw Failure.invalidRequest }
        try dispatch(["version": 1, "action": "library_details", "index": index, "revision": expectedRevision])
    }
    private struct PlaybackReceipt: Decodable, Sendable {
        let token: UInt64
        let action: UInt8
        let progress: CorePlaybackProgress?
    }
    func playback(token: UInt64, action: CorePlaybackAction, time: UInt64 = 0, duration: UInt64 = 0) async throws -> CorePlaybackProgress? {
        try Task.checkCancellation()
        guard token > 0, time <= UInt64(Int64.max), duration <= UInt64(Int64.max),
              action == .seek || action == .played || (time == 0 && duration == 0) else { throw Failure.invalidRequest }
        guard let handle, retirement == nil else { throw Failure.stopped }
        var ticket = cue_core_request_playback(handle, token, action.rawValue, time, duration)
        let admissionDeadline = ContinuousClock.now.advanced(by: .seconds(5))
        // A zero ticket admits nothing. Subtitle discovery may own this slot;
        // wait cancellably rather than treating contention as a failed save.
        // Never replay after a nonzero ticket, including timeout/unknown outcome.
        while ticket == 0 {
            guard ContinuousClock.now < admissionDeadline else { throw Failure.busy }
            try await Task.sleep(for: .milliseconds(20))
            try Task.checkCancellation()
            guard self.handle == handle, retirement == nil else { throw Failure.stopped }
            ticket = cue_core_request_playback(handle, token, action.rawValue, time, duration)
        }
        let receipt: PlaybackReceipt = try await readPrivateReply(handle: handle, ticket: ticket)
        guard receipt.token == token, receipt.action == action.rawValue,
              (receipt.progress != nil) == action.returnsProgress else { throw Failure.malformedSnapshot }
        return receipt.progress
    }
    func startPlayback(token: UInt64) async throws { _ = try await playback(token: token, action: .start) }
    func checkpointPlayback(token: UInt64) async throws { _ = try await playback(token: token, action: .checkpoint) }
    func closePlayback(token: UInt64) async throws { _ = try await playback(token: token, action: .close) }

    private struct WatchedReceipt: Decodable, Sendable { let watched: Bool; let videoId: String? }
    func setDetailsWatched(_ watched: Bool, videoID: String?, expectedRevision: UInt64) async throws {
        try Task.checkCancellation()
        guard let handle, retirement == nil else { throw Failure.stopped }
        if let videoID {
            guard !videoID.isEmpty, videoID.utf8.count <= 512,
                  videoID.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.invalidRequest }
        }
        let bytes = Array((videoID ?? "").utf8)
        let ticket = bytes.withUnsafeBufferPointer {
            cue_core_request_watched(handle, $0.baseAddress, $0.count, watched ? 1 : 0, expectedRevision)
        }
        let receipt: WatchedReceipt = try await readPrivateReply(handle: handle, ticket: ticket)
        guard receipt.watched == watched, receipt.videoId == videoID else { throw Failure.malformedSnapshot }
    }
    private struct LibraryReceipt: Decodable, Sendable { let member: Bool }
    func setDetailsLibrary(_ member: Bool, expectedRevision: UInt64) async throws {
        try Task.checkCancellation()
        guard let handle, retirement == nil else { throw Failure.stopped }
        let ticket = cue_core_request_library(handle, member ? 1 : 0, expectedRevision)
        let receipt: LibraryReceipt = try await readPrivateReply(handle: handle, ticket: ticket)
        guard receipt.member == member else { throw Failure.malformedSnapshot }
    }
    func prepareTorrent(index: Int, expectedRevision: UInt64) async throws -> CoreTorrentRequest {
        try await prepareSource(index: index, expectedRevision: expectedRevision, https: false)
    }
    func prepareFeedTorrent(_ release: ShowRSSRelease, metaID: String, videoID: String, expectedRevision: UInt64, sourceGeneration: UInt64) async throws -> CoreTorrentRequest {
        try Task.checkCancellation()
        guard let handle, retirement == nil else { throw Failure.stopped }
        let data = try JSONSerialization.data(withJSONObject: [
            "version": 1, "revision": expectedRevision, "meta_id": metaID,
            "video_id": videoID, "source_generation": sourceGeneration, "magnet": release.magnet.absoluteString
        ])
        let ticket = data.withUnsafeBytes { cue_core_request_feed_torrent(handle, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        return try await readPrivateReply(handle: handle, ticket: ticket)
    }
    func prepareHTTPS(index: Int, expectedRevision: UInt64) async throws -> CoreHTTPSRequest {
        try await prepareSource(index: index, expectedRevision: expectedRevision, https: true)
    }
    func discoverSubtitles(metaId: String, videoId: String, kind: String) async throws -> CoreSubtitleDiscovery {
        try Task.checkCancellation()
        guard [metaId, videoId, kind].allSatisfy({ !$0.isEmpty && $0.utf8.count <= 2048 && $0.rangeOfCharacter(from: .controlCharacters) == nil }), kind.utf8.count <= 64 else { throw Failure.invalidRequest }
        guard let handle, retirement == nil else { throw Failure.stopped }
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "meta_id": metaId, "video_id": videoId, "kind": kind])
        let ticket = data.withUnsafeBytes { cue_core_request_subtitles(handle, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        return try await readPrivateReply(handle: handle, ticket: ticket)
    }
    private func prepareSource<Request: Decodable & Sendable>(index: Int, expectedRevision: UInt64, https: Bool) async throws -> Request {
        try Task.checkCancellation()
        guard index >= 0 else { throw Failure.invalidRequest }
        guard let handle, retirement == nil else { throw Failure.stopped }
        let ticket = https ? cue_core_request_https(handle, index, expectedRevision) : cue_core_request_torrent(handle, index, expectedRevision)
        return try await readPrivateReply(handle: handle, ticket: ticket)
    }
    private func readPrivateReply<Request: Decodable & Sendable>(handle: UInt64, ticket: UInt64) async throws -> Request {
        guard ticket != 0 else { throw Failure.busy }
        defer { _ = cue_core_discard_torrent(handle, ticket) }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var bytes = [UInt8](repeating: 0, count: 256 * 1024)
        while true {
            try Task.checkCancellation()
            guard self.handle == handle, retirement == nil else { throw Failure.stopped }
            let length = bytes.withUnsafeMutableBufferPointer { cue_core_take_torrent(handle, ticket, $0.baseAddress, $0.count) }
            guard length >= 0 else { throw Failure.unavailable }
            if length > 0 {
                guard length <= bytes.count else { throw Failure.malformedSnapshot }
                let decoder = JSONDecoder()
                decoder.keyDecodingStrategy = .convertFromSnakeCase
                let reply = try decoder.decode(CoreSourceReply<Request>.self, from: Data(bytes.prefix(length)))
                guard reply.version == 1, reply.session == handle, reply.ticket == ticket else { throw Failure.malformedSnapshot }
                if let error = reply.error { throw Failure.requestFailed(error) }
                guard let request = reply.request else { throw Failure.malformedSnapshot }
                return request
            }
            guard ContinuousClock.now < deadline else { throw Failure.requestTimeout }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func dispatch(_ command: [String: Any]) throws {
        guard let handle, retirement == nil else { throw Failure.stopped }
        let bytes = try JSONSerialization.data(withJSONObject: command)
        let result = bytes.withUnsafeBytes { cue_core_dispatch(handle, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        switch result {
        case 0: return
        case -2: throw Failure.invalidRequest
        case -3: throw Failure.busy
        default: throw Failure.stopped
        }
    }

    /// Permanently retires this owner before deleting its dedicated account storage.
    /// Failed shutdown retains the owner and storage so cleanup can be retried.
    func discardAccountStorage(_ storage: CoreStorage) async throws {
        guard let persistence else { throw Failure.invalidRequest }
        if case .guest = startup { throw Failure.invalidRequest }
        retiringAccount = true
        try await stop()
        try await storage.removeAccount(expectedDirectory: persistence.directory)
    }

    func stop() async throws {
        guard let handle else { return }
        let task: Task<Void, any Error>
        if let retirement { task = retirement }
        else {
            task = Task.detached { try await Self.retire(handle) }
            retirement = task
        }
        do {
            try await task.value
            // Actor reentrancy: a second stop may resume after a new start.
            if self.handle == handle { self.handle = nil; retirement = nil }
        } catch {
            if self.handle == handle { retirement = nil }
            throw error
        }
    }

    private nonisolated static func retire(_ handle: UInt64) async throws {
        _ = cue_core_stop(handle)
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while cue_core_stop_status(handle) == 0 {
            guard ContinuousClock.now < deadline else { throw Failure.shutdownTimeout }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard cue_core_release(handle) == 1 else { throw Failure.unavailable }
    }

    deinit {
        if let handle, retirement == nil {
            Task.detached { try? await Self.retire(handle) }
        }
    }
}


nonisolated struct CoreSourceGroup: Identifiable, Sendable {
    let id: Int?
    let name: String
    var items: [CoreSnapshot.Source]
}
extension CoreSnapshot.Sources {
    nonisolated var groups: [CoreSourceGroup] {
        var groups: [CoreSourceGroup] = []
        for item in items {
            if let index = groups.firstIndex(where: { $0.id == item.addonIndex }) {
                groups[index].items.append(item)
            } else {
                let name = item.addonName.flatMap { $0.isEmpty ? nil : $0 } ?? "Unknown add-on"
                groups.append(CoreSourceGroup(id: item.addonIndex, name: name, items: [item]))
            }
        }
        return groups
    }
}


extension CoreSnapshot.Source {
    nonisolated var transportName: String {
        switch kind { case .torrent: "Torrent"; case .http: "HTTPS"; case .unsupported: "Unsupported" }
    }
    nonisolated var sizeLabel: String {
        guard let sizeBytes, let bytes = Int64(exactly: sizeBytes) else { return "Size unknown" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
