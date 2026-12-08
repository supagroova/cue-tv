import SwiftUI

struct StandaloneHome: View {
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var contentFocus
    @State private var model: StandaloneModel
    @State private var showRSS: ShowRSSSubscriptions
    private let feedSources: [String: [String: [ShowRSSRelease]]]
    private let makeSignIn: @MainActor () -> AccountSignInModel
    init(model: StandaloneModel = StandaloneModel(), feedSources: [String: [String: [ShowRSSRelease]]] = [:], showRSS: ShowRSSSubscriptions = ShowRSSSubscriptions(), makeSignIn: @escaping @MainActor () -> AccountSignInModel = { AccountSignInModel() }) {
        _model = State(initialValue: model)
        _showRSS = State(initialValue: showRSS)
        _signIn = State(initialValue: makeSignIn())
        self.makeSignIn = makeSignIn
        self.feedSources = feedSources
    }
    @State private var confirmSelectionReset = false
    @State private var screen = Screen.catalogs
    @State private var showAddons = false
    @State private var feedsOrigin = Screen.catalogs
    @State private var search = ""
    @State private var restart = UUID()
    @State private var signIn: AccountSignInModel
    @State private var showSignIn = false
    @State private var showHelp = false
    @State private var refreshAccount: AccountReauthenticationModel?
    @State private var preparingAccount = false
    @State private var accountError: String?
    @State private var selectedSource: SelectedSource?
    @State private var detailsOrigin = Screen.titles
    @State private var sourcesOrigin = Screen.details
    @State private var automaticSource: AutomaticSource?
    @State private var preparingSource = false
    @State private var attemptedAutomaticSource = false
    @State private var returnToDetailsAfterPlayback = false

    private struct SourceLoadKey: Equatable {
        let videoID: String
        let loading: Bool
        let current: Bool
    }

    private func sourceLookupIsCurrent(_ revision: UInt64) -> Bool {
        automaticSource.map { $0.previousRevision != revision } ?? false
    }

    private struct AutomaticSource {
        let videoID: String
        let previousRevision: UInt64
    }

    private func openSources(for videoID: String, from revision: UInt64) {
        attemptedAutomaticSource = false
        automaticSource = AutomaticSource(videoID: videoID, previousRevision: revision)
        sourcesOrigin = .details
        screen = .sources
    }
    @State private var pendingEpisode: String?
    @State private var episodeTask: Task<Void, Never>?
    enum Screen: Hashable { case catalogs, titles, library, details, sources, feeds }
    enum Row: Hashable {
        case recent(String), continuing(String), manageFeeds, feedSource(String, String), help, libraryHome, catalog(Int), title(String, String), video(String), movie(String), source(String, Int)
    }
    @FocusState private var focusedRow: Row?
    @State private var rememberedRows: [Screen: Row] = [:]
    private var backAction: (() -> Void)? {
        screen == .catalogs && pendingEpisode == nil ? nil : { goBack() }
    }
    private func goBack() {
        episodeTask?.cancel()
        switch screen {
        case .sources:
            automaticSource = nil
            screen = sourcesOrigin
        case .feeds: screen = feedsOrigin
        case .details: screen = detailsOrigin
        case .titles, .library: screen = .catalogs
        case .catalogs: break
        }
    }
    struct SelectedSource: Identifiable {
        let id = UUID()
        let request: CorePlaybackRequest
        var resumeAutomatically = false
        var episode: ShowRSSEpisodeMatcher.Number?
        var title: String?
        var episodeLabel: String?
    }

    private func startEpisode(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64, chooseSource: Bool, resume: CoreSnapshot.SeriesResume? = nil) {
        guard pendingEpisode == nil else { return }
        rememberedRows[.catalogs] = resume == nil ? .recent(entry.id) : .continuing(entry.id)
        pendingEpisode = entry.id
        episodeTask = Task {
            defer { pendingEpisode = nil; episodeTask = nil }
            guard let videoID = await model.selectFeedEpisode(entry, revision: revision, expectedVideoID: resume?.videoId),
                  let current = model.snapshot?.model?.revision,
                  !Task.isCancelled else { return }
            if !chooseSource {
                let request = await model.prepareFeed(entry.release, metaID: entry.series.imdb, videoID: videoID, revision: current)
                guard !Task.isCancelled else { return }
                if let request {
                    let episode = entry.release.episode.map {
                        ShowRSSEpisodeMatcher.Number(season: $0.season, episode: $0.number)
                    }
                    selectedSource = SelectedSource(request: .torrent(request), resumeAutomatically: true, episode: episode,
                        title: entry.series.name, episodeLabel: episode.map { "Season \($0.season) · Episode \($0.episode)" })
                    return
                }
            }
            automaticSource = nil
            sourcesOrigin = screen
            screen = .sources
        }
    }
    private func playOnlySource(state: CoreSnapshot.Model, sources: CoreSnapshot.Sources, releases: [ShowRSSRelease],
                                episodeLabel: String?) async {
        guard let automaticSource, automaticSource.videoID == sources.videoId,
              automaticSource.previousRevision != state.revision, !attemptedAutomaticSource, !preparingSource,
              !sources.loading, sources.offset == 0,
              sources.items.count == sources.total,
              model.snapshot?.model?.revision == state.revision else { return }
        let available = sources.items.filter { $0.kind != .unsupported }
        attemptedAutomaticSource = true
        guard available.count + releases.count == 1 else { return }

        preparingSource = true
        defer { preparingSource = false }
        let request: CorePlaybackRequest?
        if let source = available.first {
            switch source.kind {
            case .torrent: request = await model.prepare(index: source.index, expectedRevision: state.revision).map(CorePlaybackRequest.torrent)
            case .http: request = await model.prepareHTTPS(index: source.index, expectedRevision: state.revision).map(CorePlaybackRequest.https)
            case .unsupported: request = nil
            }
        } else if let release = releases.first, let details = state.details {
            request = await model.prepareFeed(release, metaID: details.id, videoID: sources.videoId, revision: state.revision).map(CorePlaybackRequest.torrent)
        } else { request = nil }
        if let request, !Task.isCancelled, screen == .sources {
            returnToDetailsAfterPlayback = true
            selectedSource = SelectedSource(request: request, title: state.details?.name, episodeLabel: episodeLabel)
        }
    }

    private func openFeeds() {
        feedsOrigin = screen
        screen = .feeds
    }

    private func showRSSHome(_ state: CoreSnapshot.Model) -> some View {
        let recent = showRSS.recent
        let resumable = (state.continuingSeries ?? []).compactMap { progress in
            // Match the standard episode identity as a hint. Core verifies the
            // actual video ID again before this card can open a source.
            recent.first { $0.series.imdb == progress.metaId && $0.id == progress.videoId }
                .map { (entry: $0, progress: progress) }
        }
        return VStack(alignment: .leading, spacing: 16) {
            if !resumable.isEmpty {
                episodeShelf("Continue Watching") {
                    ForEach(resumable, id: \.entry.id) { item in
                        episodeCard(item.entry, revision: state.revision, resume: item.progress)
                    }
                }
            }
            if !recent.isEmpty {
                episodeShelf("Recently released") {
                    ForEach(recent) { episodeCard($0, revision: state.revision) }
                }
                if pendingEpisode != nil { ProgressView("Opening episode…") }
            }
            Button(showRSS.feeds.isEmpty ? "Add showRSS feed" : "Manage showRSS feeds") {
                rememberedRows[.catalogs] = .manageFeeds
                openFeeds()
            }
            .accessibilityIdentifier("home-showrss-feeds")
            .focused($focusedRow, equals: .manageFeeds)
        }
    }

    private func episodeShelf<Cards: View>(_ title: String, @ViewBuilder cards: () -> Cards) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title2)
            ScrollView(.horizontal) {
                HStack(spacing: 28, content: cards).padding(24)
            }.focusSection()
        }
    }

    private func episodeCard(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64,
                             resume: CoreSnapshot.SeriesResume? = nil) -> some View {
        let row: Row = resume == nil ? .recent(entry.id) : .continuing(entry.id)
        return Button {
            startEpisode(entry, revision: revision, chooseSource: false, resume: resume)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "play.fill").font(.caption)
                Text(entry.series.name).font(.headline).lineLimit(2)
                if let episode = entry.release.episode {
                    Text("Season \(episode.season) · Episode \(episode.number)").font(.caption)
                }
                if let resume {
                    ProgressView(value: Double(resume.time), total: Double(resume.duration)).accessibilityLabel("Watched")
                }
            }.frame(width: 290, height: 126, alignment: .leading)
        }
        .accessibilityIdentifier("showrss-\(resume == nil ? "episode" : "resume")-\(entry.id)")
        .focused($focusedRow, equals: row)
        .prefersDefaultFocus(rememberedRows[.catalogs] == row, in: contentFocus)
        .contextMenu {
            Button("Choose Source") {
                startEpisode(entry, revision: revision, chooseSource: true, resume: resume)
            }
            Button("All Episodes") {
                rememberedRows[.catalogs] = row
                Task {
                    if await model.perform(expectedRevision: revision, { service, revision in
                        guard let native = service as? NativeCoreService else { throw NativeCoreService.Failure.invalidRequest }
                        try await native.loadFeedSeries(entry.series.imdb, expectedRevision: revision)
                    }) { detailsOrigin = .catalogs; screen = .details }
                }
            }.disabled(pendingEpisode != nil)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Cue TV").font(.largeTitle)
            Text(model.snapshot?.model?.authenticated == true ? "Stremio · Account" : "Stremio · Guest").foregroundStyle(.secondary)
            if model.canResetAccountSelection {
                Button("Reset unreadable account selection") { confirmSelectionReset = true }
                    .accessibilityIdentifier("reset-account-selection")
            } else if model.canSignOut {
                HStack {
                    Button(model.needsSignOutRetry ? "Retry sign-out" : "Sign out of Stremio") {
                        accountError = nil
                        Task {
                            do {
                                try await model.signOut()
                                screen = .catalogs
                                search = ""
                                restart = UUID()
                            } catch { accountError = "Account cleanup could not finish. Please retry sign-out." }
                        }
                    }.disabled(model.signingOut)
                    Spacer()
                }.focusSection()
            } else {
                HStack {
                    Button("Sign in to Stremio") {
                        preparingAccount = true
                        accountError = nil
                        Task {
                            defer { preparingAccount = false }
                            guard await signIn.cancel() else { accountError = signIn.error; return }
                            do {
                                try await model.replace(with: nil)
                                signIn = makeSignIn()
                                showSignIn = true
                            } catch { accountError = "The current session could not stop. Please try again." }
                        }
                    }.disabled(preparingAccount)
                    Spacer()
                }.focusSection()
            }
            if let accountError { Text(accountError).foregroundStyle(.orange) }
            if let error = model.error { Text(error).foregroundStyle(.orange) }
            if let state = model.snapshot?.model {
                if let sync = state.sync {
                    switch sync.state {
                    case .idle: EmptyView()
                    case .syncing:
                        Text("Syncing \(sync.pendingTitles) pending titles…").foregroundStyle(.secondary)
                    case .waiting:
                        HStack {
                            Text("\(sync.pendingTitles) titles are waiting to sync.").foregroundStyle(.orange)
                            Button("Retry sync") { Task { await model.retrySync() } }
                                .disabled(model.retryingSync || model.signingOut)
                        }.focusSection()
                    case .reauthenticationRequired:
                        Text(sync.reauthenticating == true ? "Signing in to Stremio…" : "Stremio rejected this account session. Sync is paused; pending changes are retained.")
                            .foregroundStyle(.orange)
                        Button("Sign in again") {
                            if let session = model.snapshot?.session {
                                refreshAccount = AccountReauthenticationModel(home: model, session: session)
                            }
                        }.disabled(sync.reauthenticating == true || model.signingOut)
                    }
                }
                if let error = state.error, state.sync == nil || !error.hasPrefix("account_sync_") {
                    Text("The request could not be completed. Please retry.").foregroundStyle(.orange)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch screen {
                        case .catalogs:
                            showRSSHome(state)
                            Button("My library") {
                                rememberedRows[.catalogs] = .libraryHome
                                Task { if await model.perform(expectedRevision: state.revision, { try await $0.showLibrary(offset: state.library?.offset ?? 0, expectedRevision: $1) }) { screen = .library } }
                            }.focused($focusedRow, equals: .libraryHome)
                            TextField("Search titles in a catalog", text: $search).autocorrectionDisabled()
                            ForEach(state.catalogs, id: \.index) { catalog in
                                Button("\(catalog.name) · \(catalog.kind)") {
                                    rememberedRows[.catalogs] = .catalog(catalog.index)
                                    let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
                                    Task {
                                        let admitted = await model.perform(expectedRevision: state.revision) { service, revision in
                                            if query.isEmpty { try await service.loadCatalog(index: catalog.index, expectedRevision: revision) }
                                            else { try await service.searchCatalog(index: catalog.index, query: query, expectedRevision: revision) }
                                        }
                                        if admitted { screen = .titles }
                                    }
                                }.focused($focusedRow, equals: .catalog(catalog.index))
                                .disabled(!search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !catalog.searchable)
                            }
                            if state.catalogChoicesOffset > 0 { Button("Previous catalogs") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogChoices(offset: max(0, state.catalogChoicesOffset - 16), expectedRevision: $1) } } } }
                            if state.catalogChoicesOffset + 16 < state.catalogTotal { Button("More catalogs") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogChoices(offset: state.catalogChoicesOffset + 16, expectedRevision: $1) } } } }
                            Button("Add-ons & sources") { showAddons = true }.accessibilityIdentifier("manage-addons")
                        case .feeds:
                            Text("showRSS feeds").font(.title2)
                            ShowRSSFeedManager(store: showRSS) {
                                rememberedRows[.catalogs] = showRSS.recent.first.map { .recent($0.id) }
                                screen = .catalogs
                            }
                        case .titles:
                            if let catalog = state.catalog {
                                ForEach(Array(catalog.items.enumerated()), id: \.element.id) { index, title in
                                    Button(title.name) { rememberedRows[.titles] = .title(title.kind, title.id); Task { if await model.perform(expectedRevision: state.revision, { try await $0.loadDetails(index: index, expectedRevision: $1) }) { detailsOrigin = .titles; screen = .details } } }
                                    .focused($focusedRow, equals: .title(title.kind, title.id))
                                }
                                if catalog.status == .loading { ProgressView() }
                                if catalog.status == .failed {
                                    Text("Titles could not be loaded. Try again.").foregroundStyle(.orange)
                                    Button("Retry titles") {
                                        Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogItems(offset: catalog.offset, expectedRevision: $1) } }
                                    }
                                }
                                if catalog.status == .ready, catalog.items.isEmpty, !catalog.hasMore {
                                    Text("No titles found. Go back to change your search or choose another catalog.")
                                }
                                if catalog.offset > 0 { Button("Previous titles") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogItems(offset: max(0, catalog.offset - 24), expectedRevision: $1) } } } }
                                if catalog.hasMore { Button("More titles") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogItems(offset: catalog.offset + catalog.items.count, expectedRevision: $1) } } } }
                            }
                        case .library:
                            Text("My library").font(.title)
                            if let library = state.library {
                                ForEach(Array(library.items.enumerated()), id: \.element.id) { index, title in
                                    Button(title.name) {
                                        rememberedRows[.library] = .title(title.kind, title.id)
                                        Task { if await model.perform(expectedRevision: state.revision, { try await $0.loadLibraryDetails(index: index, expectedRevision: $1) }) { detailsOrigin = .library; screen = .details } }
                                    }.focused($focusedRow, equals: .title(title.kind, title.id))
                                }
                                if library.total == 0 { Text("Your library is empty. Add a title from its details.") }
                                if library.offset > 0 {
                                    Button("Previous saved titles") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showLibrary(offset: max(0, library.offset - 24), expectedRevision: $1) } } }
                                }
                                if library.offset + library.items.count < library.total {
                                    Button("More saved titles") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showLibrary(offset: library.offset + library.items.count, expectedRevision: $1) } } }
                                }
                            }
                        case .details:
                            if let details = state.details {
                                Text(details.name ?? "Title").font(.title)
                                if let description = details.description { Text(description) }
                                if details.status == .loading { ProgressView() }
                                if details.status == .ready, let member = state.detailsInLibrary {
                                    LibraryMembershipControl(member: member) { desired in
                                        await model.perform(expectedRevision: state.revision) { service, revision in
                                            try await service.setDetailsLibrary(desired, expectedRevision: revision)
                                        }
                                    }.id(details.kind + "\n" + details.id)
                                }

                                if details.status == .ready, let watched = details.watched {
                                    WatchedStateControl(watched: watched) { desired in
                                        await model.perform(expectedRevision: state.revision) { service, revision in
                                            try await service.setDetailsWatched(desired, videoID: nil, expectedRevision: revision)
                                        }
                                    }.id("watched\n" + details.kind + "\n" + details.id)
                                }

                                if !details.seasons.isEmpty {
                                    ScrollView(.horizontal) {
                                        HStack {
                                            Button("All episodes") { Task { await model.perform(expectedRevision: state.revision) { try await $0.selectDetailsSeason(nil, expectedRevision: $1) } } }
                                                .disabled(details.selectedSeason == nil)
                                            ForEach(details.seasons, id: \.self) { season in
                                                Button(season == 0 ? "Specials" : "Season \(season)") { Task { await model.perform(expectedRevision: state.revision) { try await $0.selectDetailsSeason(season, expectedRevision: $1) } } }
                                                    .disabled(details.selectedSeason == season)
                                            }
                                        }.padding(.vertical, 20).padding(.horizontal, 32)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 18) {
                                    ForEach(Array(details.videos.enumerated()), id: \.element.id) { index, video in
                                        HStack(spacing: 24) {
                                            Button(video.season.flatMap { season in video.episode.map { "S\(season) · E\($0) · \(video.title)" } } ?? video.title) { rememberedRows[.details] = .video(video.id); Task { if await model.perform(expectedRevision: state.revision, { try await $0.loadSources(videoIndex: index, expectedRevision: $1) }) { openSources(for: video.id, from: state.revision) } } }
                                            .focused($focusedRow, equals: .video(video.id))
                                            if details.kind == "series", let watched = video.watched {
                                                WatchedStateControl(watched: watched, subject: video.season.flatMap { season in video.episode.map { "S\(season) E\($0)" } } ?? video.title) { desired in
                                                    await model.perform(expectedRevision: state.revision) { service, revision in
                                                        try await service.setDetailsWatched(desired, videoID: video.id, expectedRevision: revision)
                                                    }
                                                }.id(details.kind + "\n" + details.id + "\n" + video.id)
                                            }
                                        }
                                    }
                                    if details.kind == "movie", details.status == .ready, details.videoTotal == 0 { Button("Choose source") { rememberedRows[.details] = .movie(details.id); Task { if await model.perform(expectedRevision: state.revision, { try await $0.loadSources(videoIndex: nil, expectedRevision: $1) }) { openSources(for: details.id, from: state.revision) } } }.focused($focusedRow, equals: .movie(details.id)) }
                                    if details.videoOffset > 0 { Button("Previous episodes") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showDetailsVideos(offset: max(0, details.videoOffset - 24), expectedRevision: $1) } } } }
                                    if details.videoOffset + details.videos.count < details.videoTotal { Button("More episodes") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showDetailsVideos(offset: details.videoOffset + details.videos.count, expectedRevision: $1) } } } }
                                }.frame(maxWidth: .infinity, alignment: .leading).focusSection()
                                .onChange(of: details.selectedSeason) { _, _ in
                                    // The selected season button becomes disabled. Keep the next
                                    // remote movement in the episode column, not the watched controls.
                                    if let first = details.videos.first { focusedRow = .video(first.id) }
                                }
                            }
                        case .sources:
                            if let sources = state.sources {
                                let video = state.details?.videos.first { $0.id == sources.videoId }
                                let episodeLabel = video?.season.flatMap { season in
                                    video?.episode.map { "Season \(season) · Episode \($0)" }
                                }
                                if sources.loading { ProgressView("Finding sources…") }
                                let releases = state.details.map { details in
                                    feedSources[details.id]?[sources.videoId] ?? showRSS.sources(for: details, videoID: sources.videoId)
                                } ?? []
                                Color.clear.frame(height: 0).accessibilityHidden(true)
                                    .task(id: SourceLoadKey(videoID: sources.videoId, loading: sources.loading,
                                        current: sourceLookupIsCurrent(state.revision))) {
                                        await playOnlySource(state: state, sources: sources, releases: releases, episodeLabel: episodeLabel)
                                    }
                                if !releases.isEmpty, let details = state.details {
                                    Text("showRSS").font(.headline)
                                    ForEach(releases, id: \.hash) { release in
                                        Button(release.title) {
                                            rememberedRows[.sources] = .feedSource(sources.videoId, release.hash)
                                            Task {
                                                if let request = await model.prepareFeed(release, metaID: details.id, videoID: sources.videoId, revision: state.revision) {
                                                    selectedSource = SelectedSource(request: .torrent(request), title: state.details?.name, episodeLabel: episodeLabel)
                                                }
                                            }
                                        }.disabled(preparingSource).focused($focusedRow, equals: .feedSource(sources.videoId, release.hash))
                                    }
                                }
                                ForEach(sources.groups) { group in
                                    Text(group.name).font(.headline)
                                    ForEach(group.items, id: \.index) { source in
                                        Button(source.name ?? "Source \(source.index + 1)") {
                                            rememberedRows[.sources] = .source(sources.videoId, source.index)
                                            Task {
                                                switch source.kind {
                                                case .torrent:
                                                    if let request = await model.prepare(index: source.index, expectedRevision: state.revision) { selectedSource = SelectedSource(request: .torrent(request), title: state.details?.name, episodeLabel: episodeLabel) }
                                                case .http:
                                                    if let request = await model.prepareHTTPS(index: source.index, expectedRevision: state.revision) { selectedSource = SelectedSource(request: .https(request), title: state.details?.name, episodeLabel: episodeLabel) }
                                                case .unsupported: break
                                                }
                                            }
                                        }.focused($focusedRow, equals: .source(sources.videoId, source.index))
                                        .disabled(preparingSource || source.kind == .unsupported)
                                        Text("\(source.transportName) · \(source.sizeLabel)").font(.caption).foregroundStyle(.secondary)
                                        if let description = source.description, !description.isEmpty { Text(description).font(.caption) }
                                        if source.kind == .unsupported { Text("This source format is not supported yet.").font(.caption) }
                                    }
                                }
                                if sources.status == .ready, sources.items.isEmpty, releases.isEmpty {
                                    Text("No sources found for this title. Add a stream add-on or refresh your account’s add-ons.")
                                        .fixedSize(horizontal: false, vertical: true)
                                    Button("Add showRSS feed") { openFeeds() }
                                    Button("Add sources") { showAddons = true }.accessibilityIdentifier("add-sources")
                                }
                                if sources.offset > 0 { Button("Previous sources") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showSources(offset: max(0, sources.offset - 24), expectedRevision: $1) } } } }
                                if sources.offset + sources.items.count < sources.total { Button("More sources") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showSources(offset: sources.offset + sources.items.count, expectedRevision: $1) } } } }
                            }
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.vertical, 28)
                }.focusScope(contentFocus)
                if screen != .catalogs { Button("Back", action: goBack) }
            } else if model.error != nil {
                Button("Retry Stremio") { screen = .catalogs; restart = UUID() }
            } else { ProgressView("Starting Stremio…") }
            if screen == .catalogs {
                Button("Help") { showHelp = true }
                    .accessibilityIdentifier("standalone-help")
                    .focused($focusedRow, equals: .help)
            }
        }.padding(60)
        .fullScreenCover(isPresented: $showHelp, onDismiss: { focusedRow = .help }) {
            StandaloneHelpView { showHelp = false }
        }
        .task(id: screen) {
            if screen != .catalogs { episodeTask?.cancel() }
            await Task.yield()
            focusedRow = rememberedRows[screen]
        }
        .confirmationDialog("Reset account selection?", isPresented: $confirmSelectionReset, titleVisibility: .visible) {
            Button("Reset selection", role: .destructive) {
                Task {
                    do {
                        try await model.resetInvalidAccountSelection()
                        accountError = nil
                        screen = .catalogs
                        restart = UUID()
                    } catch { accountError = "Account selection could not be reset. Please retry Stremio." }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This clears the unreadable sign-in selection so you can continue as a guest or sign in again. Existing encrypted account data stays on this Apple TV; unsynced changes are not restored by signing in again.")
        }
        .onExitCommand(perform: backAction)
        .onDisappear { episodeTask?.cancel() }
        .task(id: restart) { await model.run() }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.retrySync() }
            else if scenePhase == .background { episodeTask?.cancel() }
        }
        .fullScreenCover(isPresented: $showAddons) {
            AddonManagerView(home: model, showRSS: showRSS, onClose: { fromFeeds in
                showAddons = false
                if !fromFeeds && screen == .sources { screen = sourcesOrigin }
            })
        }
        .fullScreenCover(item: $refreshAccount) { refresh in
            AccountReauthenticationView(model: refresh, onClose: { refreshAccount = nil })
        }
        .fullScreenCover(isPresented: $showSignIn) {
            AccountSignInView(model: signIn, home: model,
                onClose: { showSignIn = false; screen = .catalogs; restart = UUID() },
                onSuccess: { showSignIn = false; screen = .catalogs; restart = UUID() })
        }
        .task(id: scenePhase) { if scenePhase == .active { await showRSS.refresh(dueOnly: true) } }
        .fullScreenCover(item: $selectedSource, onDismiss: {
            if returnToDetailsAfterPlayback, screen == .sources { goBack() }
            returnToDetailsAfterPlayback = false
            focusedRow = rememberedRows[screen]
        }) { source in
            SourcePlaybackView(request: source.request, title: source.title, episodeLabel: source.episodeLabel,
                               resumeAutomatically: source.resumeAutomatically, episode: source.episode,
                               acquireAccounting: { await model.accounting(for: source.request) },
                               discoverSubtitles: model.subtitleDiscovery(for: source.request))
        }
    }
}
