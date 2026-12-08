import SwiftUI

struct StandaloneHome: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.resetFocus) private var resetFocus
    @Namespace private var contentFocus
    @State private var model: StandaloneModel
    @State private var showRSS: ShowRSSSubscriptions
    private let previewBrowsing: Bool
    private let searchProvider: String?
    private let feedSources: [String: [String: [ShowRSSRelease]]]
    private let makeSignIn: @MainActor () -> AccountSignInModel
    init(model: StandaloneModel = StandaloneModel(), feedSources: [String: [String: [ShowRSSRelease]]] = [:], showRSS: ShowRSSSubscriptions = ShowRSSSubscriptions(), makeSignIn: @escaping @MainActor () -> AccountSignInModel = { AccountSignInModel() }, previewBrowsing: Bool = false, searchProvider: String? = nil) {
        _model = State(initialValue: model)
        _showRSS = State(initialValue: showRSS)
        _signIn = State(initialValue: makeSignIn())
        self.previewBrowsing = previewBrowsing
        self.searchProvider = searchProvider
        self.makeSignIn = makeSignIn
        self.feedSources = feedSources
    }
    @State private var confirmSelectionReset = false
    @State private var screen = Screen.catalogs
    @State private var showAddons = false
    @State private var initialAddonTab = AddonManagerView.Tab.installed
    @State private var skippedSourceSetupSession: UInt64?
    @State private var sourceSetupReturn: Row = .setupFeed
    @State private var featuredShowID: String?
    @State private var episodeFilter: (title: String, all: Bool)?

    private func openAddons(at tab: AddonManagerView.Tab = .installed) {
        initialAddonTab = tab
        showAddons = true
    }

    private var needsSourceSetup: Bool {
        guard !previewBrowsing, let snapshot = model.snapshot, snapshot.session != skippedSourceSetupSession,
              let state = snapshot.model, state.authenticated, state.pendingEffects == 0,
              state.sync?.state != .reauthenticationRequired,
              let addons = state.installedAddons, addons.count == state.addonCount
        else { return false }
        return !addons.contains(where: \.streams) && showRSS.shows.isEmpty
    }

    private var sourceSetup: some View {
        VStack(spacing: 28) {
            Text("Add a source").font(.largeTitle.bold())
            Button("Add a showRSS feed") {
                sourceSetupReturn = .setupFeed
                openFeeds()
            }
            .focused($focusedRow, equals: .setupFeed)
            Button("Set up a Stremio stream add-on") {
                sourceSetupReturn = .setupAddon
                openAddons(at: .community)
            }
            .focused($focusedRow, equals: .setupAddon)
            Button("Browse anyway") { skippedSourceSetupSession = model.snapshot?.session }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .defaultFocus($focusedRow, sourceSetupReturn)
    }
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
    @State private var returningToEpisode: String?
    @State private var detailsOrigin = Screen.titles
    @State private var titlesOrigin = Screen.catalogs
    @State private var sourcesOrigin = Screen.details
    @State private var automaticSource: AutomaticSource?
    @State private var preparingSource = false
    @State private var attemptedAutomaticSource = false
    @State private var returnToDetailsAfterPlayback = false

    private struct AvailabilityKey: Hashable {
        let session: UInt64
        let addonSequence: UInt64?
        let kind: String
        let title: String
        let video: String
    }

    private enum CheckedAvailability {
        case found, empty, unsupported

        var label: String {
            switch self {
            case .found: "Source found"
            case .empty: "No sources found"
            case .unsupported: "Unsupported sources"
            }
        }
    }

    @State private var checkedAvailability: [AvailabilityKey: CheckedAvailability] = [:]

    private func availabilityKey(_ state: CoreSnapshot.Model, videoID: String) -> AvailabilityKey? {
        guard let session = model.snapshot?.session, let details = state.details else { return nil }
        return AvailabilityKey(session: session, addonSequence: state.addonSequence,
                               kind: details.kind, title: details.id, video: videoID)
    }

    private func episodeAvailability(_ state: CoreSnapshot.Model, videoID: String) -> CheckedAvailability? {
        if !matchingReleases(state, videoID: videoID).isEmpty { return .found }
        return availabilityKey(state, videoID: videoID).flatMap { checkedAvailability[$0] }
    }

    private func rememberAvailability(_ state: CoreSnapshot.Model, sources: CoreSnapshot.Sources) {
        guard !sources.loading, let key = availabilityKey(state, videoID: sources.videoId),
              let supported = sources.supportedTotal else { return }
        if checkedAvailability.count >= 128 && checkedAvailability[key] == nil {
            checkedAvailability.removeAll(keepingCapacity: true)
        }
        if supported > 0 { checkedAvailability[key] = .found }
        else if sources.status == .failed || sources.providerFailed == true { checkedAvailability.removeValue(forKey: key) }
        else { checkedAvailability[key] = sources.total == 0 ? .empty : .unsupported }
    }

    private struct SourceLoadKey: Equatable {
        let videoID: String
        let sourceCount: Int
        let feedCount: Int
    }

    private func matchingReleases(_ state: CoreSnapshot.Model, videoID: String) -> [ShowRSSRelease] {
        guard let details = state.details else { return [] }
        return feedSources[details.id]?[videoID] ?? showRSS.sources(for: details, videoID: videoID)
    }

    private var automaticPlaybackKey: SourceLoadKey? {
        guard scenePhase == .active, screen == .sources, let automaticSource, let state = model.snapshot?.model,
              let sources = state.sources, sources.videoId == automaticSource.videoID,
              state.revision != automaticSource.previousRevision, !sources.loading,
              state.details?.status == .ready else { return nil }
        return SourceLoadKey(videoID: sources.videoId, sourceCount: sources.items.count,
                             feedCount: matchingReleases(state, videoID: sources.videoId).count)
    }

    @State private var retryingSources: Task<Void, Never>?

    private func retrySources(_ state: CoreSnapshot.Model, sources: CoreSnapshot.Sources) {
        guard retryingSources == nil, !sources.loading,
              let details = state.details, let session = model.snapshot?.session else { return }
        let index = details.videos.firstIndex { $0.id == sources.videoId }
        guard index != nil || (details.kind == "movie" && details.videoTotal == 0 && details.id == sources.videoId)
        else { return }
        retryingSources = Task {
            defer { retryingSources = nil }
            let admitted = await model.perform(expectedRevision: state.revision) {
                try await $0.loadSources(videoIndex: index, expectedRevision: $1)
            }
            guard admitted, !Task.isCancelled, screen == .sources,
                  model.snapshot?.session == session, model.snapshot?.model?.details?.id == details.id else { return }
            attemptedAutomaticSource = false
            automaticSource = AutomaticSource(videoID: sources.videoId, previousRevision: state.revision)
        }
    }

    private struct AutomaticSource {
        let videoID: String
        let previousRevision: UInt64
    }

    private func openSources(for videoID: String, from revision: UInt64, autoplay: Bool = true) {
        attemptedAutomaticSource = false
        automaticSource = autoplay ? AutomaticSource(videoID: videoID, previousRevision: revision) : nil
        sourcesOrigin = .details
        screen = .sources
    }
    @State private var pendingEpisode: String?
    @State private var episodeTask: Task<Void, Never>?
    enum Screen: Hashable { case catalogs, search, settings, discover, titles, library, details, sources, feeds }
    enum Row: Hashable {
        case setupFeed, setupAddon, settingsSources, episodeFilter, moreSources, retrySources, search, searchKind(String), discover, show(String), recent(String), continuing(String), manageFeeds, feedSource(String, String), help, libraryHome, catalog(Int), title(String, String), video(String), movie(String), source(String, Int)
    }
    @FocusState private var focusedRow: Row?
    @State private var rememberedRows: [Screen: Row] = [:]
    private var backAction: (() -> Void)? {
        screen == .catalogs && pendingEpisode == nil ? nil : { goBack() }
    }
    private func goBack() {
        cancelSourceLookup()
        episodeTask?.cancel()
        retryingSources?.cancel()
        switch screen {
        case .sources:
            automaticSource = nil
            screen = sourcesOrigin
        case .feeds: screen = feedsOrigin
        case .details: episodeFilter = nil; screen = detailsOrigin
        case .titles: screen = titlesOrigin
        case .discover: screen = .search
        case .library:
            rememberedRows[.catalogs] = .libraryHome
            screen = .catalogs
        case .search, .settings: screen = .catalogs
        case .catalogs: break
        }
    }
    struct SelectedSource: Identifiable {
        let id = UUID()
        let request: CorePlaybackRequest
        var episode: ShowRSSEpisodeMatcher.Number?
        var title: String?
        var episodeLabel: String?
    }

    private func startEpisode(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64, chooseSource: Bool, resume: CoreSnapshot.SeriesResume? = nil, expectedVideoID: String? = nil, visibleVideoIndex: Int? = nil) {
        guard pendingEpisode == nil else { return }
        if screen == .catalogs {
            rememberedRows[.catalogs] = resume == nil ? .show(entry.series.imdb) : .continuing(entry.id)
        }
        pendingEpisode = entry.id
        episodeTask = Task {
            defer { pendingEpisode = nil; episodeTask = nil }
            guard let videoID = await model.selectFeedEpisode(entry, revision: revision, expectedVideoID: expectedVideoID ?? resume?.videoId, visibleVideoIndex: visibleVideoIndex),
                  let current = model.snapshot?.model?.revision,
                  !Task.isCancelled else { return }
            if !chooseSource {
                let request = await model.prepareFeed(entry.release, metaID: entry.series.imdb, videoID: videoID, revision: current)
                guard !Task.isCancelled else { return }
                if let request {
                    let episode = entry.release.episode.map {
                        ShowRSSEpisodeMatcher.Number(season: $0.season, episode: $0.number)
                    }
                    selectedSource = SelectedSource(request: .torrent(request), episode: episode,
                        title: entry.series.name, episodeLabel: episode.map { "Season \($0.season) · Episode \($0.episode)" })
                    return
                }
            }
            automaticSource = nil
            sourcesOrigin = screen
            screen = .sources
        }
    }
    private func playPreferredSource(state: CoreSnapshot.Model, sources: CoreSnapshot.Sources, releases: [ShowRSSRelease],
                                episodeLabel: String?) async {
        guard let automaticSource, automaticSource.videoID == sources.videoId,
              automaticSource.previousRevision != state.revision, !attemptedAutomaticSource, !preparingSource,
              !sources.loading, sources.offset == 0,
              model.snapshot?.model?.revision == state.revision else { return }
        let available = sources.items.filter { $0.kind != .unsupported }
        attemptedAutomaticSource = true
        let singleAddonSource = available.count == 1 &&
            (sources.supportedTotal.map { $0 == 1 } ?? (sources.items.count == sources.total))
        guard !releases.isEmpty || singleAddonSource else { return }

        preparingSource = true
        defer { preparingSource = false }
        let request: CorePlaybackRequest?
        if let release = releases.first, let details = state.details {
            request = await model.prepareFeed(release, metaID: details.id, videoID: sources.videoId, revision: state.revision).map(CorePlaybackRequest.torrent)
        } else if let source = available.first {
            switch source.kind {
            case .torrent: request = await model.prepare(index: source.index, expectedRevision: state.revision).map(CorePlaybackRequest.torrent)
            case .http: request = await model.prepareHTTPS(index: source.index, expectedRevision: state.revision).map(CorePlaybackRequest.https)
            case .unsupported: request = nil
            }
        } else { request = nil }
        if let request, !Task.isCancelled, scenePhase == .active, screen == .sources {
            returnToDetailsAfterPlayback = true
            selectedSource = SelectedSource(request: request, title: state.details?.name, episodeLabel: episodeLabel)
        }
    }

    private func openFeeds() {
        feedsOrigin = screen
        screen = .feeds
    }

    private func openFeedShow(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64) {
        rememberedRows[.catalogs] = .show(entry.series.imdb)
        Task {
            if await model.perform(expectedRevision: revision, { service, revision in
                guard let native = service as? NativeCoreService else { throw NativeCoreService.Failure.invalidRequest }
                try await native.loadFeedSeries(entry.series.imdb, expectedRevision: revision)
            }) {
                detailsOrigin = .catalogs
                screen = .details
            }
        }
    }

    private func featuredShow(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64) -> some View {
        HStack(spacing: 24) {
            BrowseArtwork(url: entry.series.poster, width: 90, height: 128, symbol: "tv")
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.series.name).font(.title2).lineLimit(1)
                Button("View episodes") { openFeedShow(entry, revision: revision) }
                    .accessibilityIdentifier("home-feature-episodes")
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.regularMaterial, in: .rect(cornerRadius: 20))
    }

    private func showRSSHome(_ state: CoreSnapshot.Model) -> some View {
        let recent = showRSS.recent
        let resumable = (state.continuingSeries ?? []).compactMap { progress in
            // Match the standard episode identity as a hint. Core verifies the
            // actual video ID again before this card can open a source.
            recent.first { $0.series.imdb == progress.metaId && $0.id == progress.videoId }
                .map { (entry: $0, progress: progress) }
        }
        let shows = showRSS.shows
        let feature = shows.first { $0.series.imdb == featuredShowID } ?? resumable.first?.entry ?? shows.first
        return VStack(alignment: .leading, spacing: 16) {
            if let feature {
                featuredShow(feature, revision: state.revision)
            }
            if !resumable.isEmpty {
                episodeShelf("Continue Watching") {
                    ForEach(resumable, id: \.entry.id) { item in
                        episodeCard(item.entry, revision: state.revision, resume: item.progress,
                                    thumbnail: state.details?.id == item.progress.metaId
                                        ? state.details?.videos.first { $0.id == item.progress.videoId }?.thumbnail : nil)
                    }
                }
            }
            episodeShelf("Your shows", trailingFocus: .manageFeeds) {
                ForEach(showRSS.shows) { entry in
                    Button {
                        openFeedShow(entry, revision: state.revision)
                    } label: {
                        ShowCover(title: entry.series.name, poster: entry.series.poster)
                    }
                    .buttonStyle(.card)
                    .accessibilityIdentifier("showrss-show-\(entry.series.imdb)")
                    .focused($focusedRow, equals: .show(entry.series.imdb))
                }
                Button {
                    rememberedRows[.catalogs] = .manageFeeds
                    openFeeds()
                } label: {
                    ShowCover(title: "Add a show", poster: nil, symbol: "plus")
                }
                .buttonStyle(.card)
                .accessibilityIdentifier("home-showrss-feeds")
                .focused($focusedRow, equals: .manageFeeds)
            }
            if let library = state.library, !library.items.isEmpty {
                episodeShelf("From your library") {
                    ForEach(Array(library.items.enumerated()), id: \.element.id) { index, title in
                        Button {
                            rememberedRows[.catalogs] = .title(title.kind, title.id)
                            Task {
                                if await model.perform(expectedRevision: state.revision, { try await $0.loadLibraryDetails(index: index, expectedRevision: $1) }) {
                                    detailsOrigin = .catalogs
                                    screen = .details
                                }
                            }
                        } label: {
                            ShowCover(title: title.name, poster: title.poster)
                        }
                        .buttonStyle(.card)
                        .focused($focusedRow, equals: .title(title.kind, title.id))
                    }
                }
            }
        }
    }

    private func episodeShelf<Cards: View>(_ title: String, trailingFocus: Row? = nil,
                                            @ViewBuilder cards: () -> Cards) -> some View {
        let content = cards()
        return VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.title2).padding(.leading, 24)
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    VStack(alignment: .trailing, spacing: 0) {
                        HStack(spacing: 28) { content }.padding(24)
                        Color.clear.frame(width: 1, height: 0).id("shelf-trailing-edge")
                    }
                }
                .onChange(of: focusedRow) { _, row in
                    guard let trailingFocus, row == trailingFocus else { return }
                    scroll.scrollTo("shelf-trailing-edge", anchor: .trailing)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
            }
        }
    }

    private func episodeCard(_ entry: ShowRSSSubscriptions.Recent, revision: UInt64,
                             resume: CoreSnapshot.SeriesResume? = nil, thumbnail: URL? = nil) -> some View {
        let row: Row = resume == nil ? .recent(entry.id) : .continuing(entry.id)
        return Button {
            startEpisode(entry, revision: revision, chooseSource: false, resume: resume)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                ResumeArtwork(thumbnail: thumbnail, poster: entry.series.poster)
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.series.name).font(.headline).lineLimit(2)
                    if let episode = entry.release.episode {
                        Text("Season \(episode.season) · Episode \(episode.number)").font(.caption)
                    }
                    if let resume, resume.duration > 0 {
                        if resume.duration > resume.time {
                            // Core playback positions and durations are in milliseconds.
                            let minutes = (resume.duration - resume.time - 1) / 60_000 + 1
                            Text("\(minutes) min left").font(.caption2).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(min(resume.time, resume.duration)), total: Double(resume.duration))
                            .accessibilityLabel("Watch progress")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }.frame(width: 290, alignment: .leading)
        }
        .buttonStyle(.card)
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

    private var signInScreen: some View {
        VStack(spacing: 30) {
            Text("Cue TV").font(.largeTitle.bold())
            if model.canResetAccountSelection {
                Button("Reset unreadable account selection") { confirmSelectionReset = true }
                    .accessibilityIdentifier("reset-account-selection")
            } else {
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
                }
                .disabled(preparingAccount)
            }
            if let accountError { Text(accountError).foregroundStyle(.orange) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var signOutButton: some View {
        Button(model.needsSignOutRetry ? "Retry sign-out" : "Log out from Stremio") {
            accountError = nil
            Task {
                do {
                    try await model.signOut()
                    screen = .catalogs
                    search = ""
                    restart = UUID()
                } catch { accountError = "Account cleanup could not finish. Please retry sign-out." }
            }
        }
        .tint(.red)
        .foregroundStyle(.red)
        .disabled(model.signingOut)
        .accessibilityIdentifier("stremio-logout")
    }

    private func catalogCovers(_ catalog: CoreSnapshot.Catalog, revision: UInt64, origin: Screen) -> some View {
        let feedSeries = Set(showRSS.shows.map(\.series.imdb))
        return episodeShelf("Browse titles") {
            ForEach(Array(catalog.items.enumerated()), id: \.element.id) { index, title in
                Button {
                    rememberedRows[origin] = .title(title.kind, title.id)
                    Task {
                        if await model.perform(expectedRevision: revision, { try await $0.loadDetails(index: index, expectedRevision: $1) }) {
                            detailsOrigin = origin
                            screen = .details
                        }
                    }
                } label: {
                    ShowCover(title: title.name, poster: title.poster,
                              subtitle: title.kind == "series" && feedSeries.contains(title.id) ? "In your feeds" : nil)
                }
                .buttonStyle(.card)
                .focused($focusedRow, equals: .title(title.kind, title.id))
                .prefersDefaultFocus(origin == .titles &&
                    (rememberedRows[origin] == .title(title.kind, title.id) ||
                     (rememberedRows[origin] == nil && index == 0)), in: contentFocus)
            }
        }
    }

    private func openHomeCatalog(_ state: CoreSnapshot.Model) async {
        guard state.authenticated, state.catalog == nil, state.library?.items.isEmpty != false,
              showRSS.feedEpisodes.isEmpty,
              let catalog = state.catalogs.first(where: { $0.kind == "series" }) ?? state.catalogs.first
        else { return }
        await model.perform(expectedRevision: state.revision) { try await $0.loadCatalog(index: catalog.index, expectedRevision: $1) }
    }

    private var searchQuery: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func homeSearch(_ state: CoreSnapshot.Model) -> some View {
        let searchable = searchProvider.map { provider in
            state.catalogs.filter { $0.searchable && $0.addonName == provider }
        } ?? state.searchCatalogs ?? state.catalogs.filter(\.searchable)
        let movies = searchable.first { $0.kind == "movie" }
        let shows = searchable.first { $0.kind == "series" }
        return VStack(alignment: .leading, spacing: 12) {
            TextField("Search shows and movies", text: $search)
                .accessibilityIdentifier("home-search")
                .focused($focusedRow, equals: .search)
                .autocorrectionDisabled()
                .frame(width: 440)
                .prefersDefaultFocus(rememberedRows[.catalogs] == nil, in: contentFocus)
            if !searchQuery.isEmpty {
                HStack {
                    if let shows { searchButton("Search TV shows", catalog: shows, revision: state.revision) }
                    if let movies { searchButton("Search movies", catalog: movies, revision: state.revision) }
                    if shows == nil, movies == nil, let other = searchable.first {
                        searchButton("Search titles", catalog: other, revision: state.revision)
                    }
                }
                if searchable.isEmpty {
                    Text("Your add-ons don’t provide searchable catalogs.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .focusSection()
    }

    private func searchButton(_ label: String, catalog: CoreSnapshot.CatalogChoice, revision: UInt64) -> some View {
        Button(label) {
            let query = searchQuery
            guard !query.isEmpty else { return }
            rememberedRows[.search] = .searchKind(catalog.kind)
            Task {
                if await model.perform(expectedRevision: revision, { try await $0.searchCatalog(index: catalog.index, query: query, expectedRevision: $1) }) {
                    titlesOrigin = .search
                    rememberedRows[.titles] = nil
                    screen = .titles
                }
            }
        }
        .focused($focusedRow, equals: .searchKind(catalog.kind))
        .prefersDefaultFocus(rememberedRows[.search] == .searchKind(catalog.kind), in: contentFocus)
    }

    private func browseCatalogs(_ state: CoreSnapshot.Model) -> some View {
        let visible = searchProvider.map { provider in
            state.catalogs.filter { $0.addonName == provider }
        } ?? state.catalogs
        let groups = Dictionary(grouping: visible, by: \.kind)
        return VStack(alignment: .leading, spacing: 24) {
            Text("Browse catalogs").font(.title2)
            ForEach(groups.keys.sorted(), id: \.self) { kind in
                let catalogs = groups[kind] ?? []
                let counts = Dictionary(grouping: catalogs, by: { $0.name.lowercased() })
                Text(kind == "series" ? "TV shows" : kind == "movie" ? "Movies" : kind.capitalized).font(.headline)
                ScrollView(.horizontal) {
                    HStack(spacing: 24) {
                        ForEach(catalogs, id: \.index) { catalog in
                            let duplicate = (counts[catalog.name.lowercased()]?.count ?? 0) > 1
                            let label = duplicate ? catalog.addonName.map { "\(catalog.name) · \($0)" } ?? catalog.name : catalog.name
                            Button(label) {
                                rememberedRows[.discover] = .catalog(catalog.index)
                                Task {
                                    if await model.perform(expectedRevision: state.revision, { try await $0.loadCatalog(index: catalog.index, expectedRevision: $1) }) {
                                        titlesOrigin = .discover
                                        rememberedRows[.titles] = nil
                                        screen = .titles
                                    }
                                }
                            }
                            .accessibilityIdentifier("browse-catalog-\(catalog.name)-\(kind)")
                            .focused($focusedRow, equals: .catalog(catalog.index))
                            .prefersDefaultFocus(
                                rememberedRows[.discover] == .catalog(catalog.index)
                                    || (rememberedRows[.discover] == nil && kind == groups.keys.min() && catalog.index == catalogs.first?.index),
                                in: contentFocus
                            )
                        }
                    }
                    .padding(24)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
            }
            if state.catalogChoicesOffset > 0 {
                Button("Previous catalogs") {
                    Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogChoices(offset: max(0, state.catalogChoicesOffset - 16), expectedRevision: $1) } }
                }
            }
            if state.catalogChoicesOffset + 16 < state.catalogTotal {
                Button("More catalogs") {
                    Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogChoices(offset: state.catalogChoicesOffset + 16, expectedRevision: $1) } }
                }
            }
        }
    }

    private func titleAction(_ state: CoreSnapshot.Model, video: CoreSnapshot.Video,
                             resume: CoreSnapshot.SeriesResume?) -> String {
        if resume != nil { return "Resume" }
        switch episodeAvailability(state, videoID: video.id) {
        case .found:
            guard let season = video.season, let episode = video.episode else { return "Play episode" }
            if season == 1 && episode == 1 { return "Play first episode" }
            return "Play S\(season) · E\(episode)"
        case nil:
            return "Check sources"
        case .empty, .unsupported:
            return "Retry sources"
        }
    }

    private func selectVideo(_ video: CoreSnapshot.Video, in details: CoreSnapshot.Details,
                             index: Int, revision: UInt64, autoplay: Bool = true) {
        returningToEpisode = nil
        rememberedRows[.details] = .video(video.id)
        if autoplay, let season = video.season, let episode = video.episode,
           let entry = showRSS.feedEpisodes.first(where: { $0.id == "\(details.id):\(season):\(episode)" }) {
            cancelSourceLookup()
            startEpisode(entry, revision: revision, chooseSource: false, expectedVideoID: video.id, visibleVideoIndex: index)
            return
        }
        lookupSources(videoID: video.id, index: index, revision: revision, autoplay: autoplay)
    }

    @State private var sourceLookup: Task<Void, Never>?

    private func lookupSources(videoID: String, index: Int?, revision: UInt64, autoplay: Bool = true) {
        sourceLookup?.cancel()
        sourceLookup = Task {
            guard !Task.isCancelled else { return }
            let admitted = await model.perform(expectedRevision: revision) {
                try await $0.loadSources(videoIndex: index, expectedRevision: $1)
            }
            guard !Task.isCancelled else { return }
            sourceLookup = nil
            guard admitted, screen == .details, scenePhase == .active else { return }
            openSources(for: videoID, from: revision, autoplay: autoplay)
        }
    }

    private func cancelSourceLookup() {
        sourceLookup?.cancel()
        sourceLookup = nil
    }

    private var browsingScreen: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 24) {
                Text("Cue TV").font(.headline)
                Button("Home") { screen = .catalogs }
                Button("Search") { screen = .search }
                Button("My library") {
                    guard let state = model.snapshot?.model else { return }
                    Task {
                        if await model.perform(expectedRevision: state.revision, { try await $0.showLibrary(offset: state.library?.offset ?? 0, expectedRevision: $1) }) {
                            screen = .library
                        }
                    }
                }
                .focused($focusedRow, equals: .libraryHome)
                Button("Settings") { screen = .settings }
            }.focusSection()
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
                ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch screen {
                        case .catalogs:
                            if state.library?.items.isEmpty != false, showRSS.feedEpisodes.isEmpty,
                               let catalog = state.catalog, catalog.status == .ready, !catalog.items.isEmpty {
                                catalogCovers(catalog, revision: state.revision, origin: .catalogs)
                            }
                            showRSSHome(state)
                                .task(id: state.catalogs.first?.index) { await openHomeCatalog(state) }
                        case .search:
                            homeSearch(state)
                            Button("Browse catalogs") {
                                rememberedRows[.search] = .discover
                                screen = .discover
                            }
                            .focused($focusedRow, equals: .discover)
                        case .settings:
                            Button("Add-ons & sources") { openAddons() }
                                .accessibilityIdentifier("manage-addons")
                                .focused($focusedRow, equals: .settingsSources)
                                .prefersDefaultFocus(true, in: contentFocus)
                            Button("Help") { showHelp = true }
                                .accessibilityIdentifier("standalone-help")
                                .focused($focusedRow, equals: .help)
                            if model.canSignOut {
                                signOutButton.padding(.top, 420)
                            }
                        case .discover:
                            browseCatalogs(state)
                        case .feeds:
                            Text("showRSS feeds").font(.title2)
                            ShowRSSFeedManager(store: showRSS) {
                                if feedsOrigin == .sources { screen = .sources }
                                else {
                                    rememberedRows[.catalogs] = showRSS.recent.first.map { .show($0.series.imdb) }
                                    screen = .catalogs
                                }
                            }
                        case .titles:
                            if let catalog = state.catalog {
                                catalogCovers(catalog, revision: state.revision, origin: .titles)
                                    .task(id: catalog.items.first?.id) {
                                        guard let first = catalog.items.first else { return }
                                        await Task.yield()
                                        focusedRow = rememberedRows[.titles] ?? .title(first.kind, first.id)
                                    }
                                if catalog.status == .loading { ProgressView() }
                                if catalog.status == .failed {
                                    Text("Titles could not be loaded. Try again.").foregroundStyle(.orange)
                                    Button("Retry titles") {
                                        Task { await model.perform(expectedRevision: state.revision) { try await $0.showCatalogItems(offset: catalog.offset, expectedRevision: $1) } }
                                    }
                                }
                                if catalog.status == .ready, catalog.items.isEmpty, !catalog.hasMore {
                                    Text(titlesOrigin == .search ? "No titles found. Try a different search." : "This catalog has no titles.")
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
                                    }
                                    .focused($focusedRow, equals: .title(title.kind, title.id))
                                    .prefersDefaultFocus(index == 0 && rememberedRows[.library] == nil, in: contentFocus)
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
                                TitleHeader(title: details.name ?? "Title", description: details.description, backdrop: details.background)
                                    .id(details.id)
                                if details.status == .loading { ProgressView() }
                                if pendingEpisode != nil { ProgressView("Opening episode…") }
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

                                let episodeRows = Array(details.videos.enumerated())
                                let matchingRows = episodeRows.filter {
                                    !matchingReleases(state, videoID: $0.element.id).isEmpty
                                }
                                let filterChoice = episodeFilter.flatMap { $0.title == details.id ? $0.all : nil }
                                let titleHasFeed = details.kind == "series" && showRSS.shows.contains { $0.series.imdb == details.id }
                                let showAll = filterChoice ?? (!titleHasFeed && matchingRows.isEmpty)
                                let visibleRows = showAll ? episodeRows : matchingRows
                                if details.status == .ready, details.kind == "series",
                                   let first = episodeRows.first {
                                    let available = episodeRows.filter {
                                        episodeAvailability(state, videoID: $0.element.id) == .found
                                    }
                                    let resume = state.continuingSeries?.first { progress in
                                        progress.metaId == details.id && available.contains { $0.element.id == progress.videoId }
                                    }
                                    let target = available.first { $0.element.id == resume?.videoId } ?? available.first ?? first
                                    HStack(spacing: 24) {
                                        Button(titleAction(state, video: target.element, resume: resume)) {
                                            selectVideo(target.element, in: details, index: target.offset, revision: state.revision)
                                        }
                                        .accessibilityIdentifier("title-primary-play")
                                        Button("Episodes") {
                                            let remembered = visibleRows.first { rememberedRows[.details] == .video($0.element.id) }
                                            if let episode = remembered ?? visibleRows.first {
                                                focusedRow = .video(episode.element.id)
                                            }
                                        }
                                        .disabled(!showAll && matchingRows.isEmpty)
                                        .accessibilityIdentifier("title-episodes")
                                    }
                                    .focusSection()
                                }
                                if !details.seasons.isEmpty {
                                    ScrollView(.horizontal) {
                                        HStack {
                                            Button("All seasons") { Task { await model.perform(expectedRevision: state.revision) { try await $0.selectDetailsSeason(nil, expectedRevision: $1) } } }
                                                .disabled(details.selectedSeason == nil)
                                            ForEach(details.seasons, id: \.self) { season in
                                                Button(season == 0 ? "Specials" : "Season \(season)") { Task { await model.perform(expectedRevision: state.revision) { try await $0.selectDetailsSeason(season, expectedRevision: $1) } } }
                                                    .disabled(details.selectedSeason == season)
                                            }
                                        }.padding(.vertical, 20).padding(.horizontal, 32)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .focusSection()
                                }
                                if details.kind == "series", titleHasFeed || !matchingRows.isEmpty || filterChoice != nil {
                                    Button(showAll ? "Episodes with sources" : "All episodes") {
                                        episodeFilter = (details.id, !showAll)
                                    }
                                    .accessibilityIdentifier("episode-source-filter")
                                    .focused($focusedRow, equals: .episodeFilter)
                                }
                                if !showAll && matchingRows.isEmpty {
                                    if details.videoOffset > 0 || details.videoOffset + details.videos.count < details.videoTotal {
                                        Text("No matched episodes on this page. Try another page or show all episodes.")
                                    } else {
                                        Text("No matched episodes here. Try another season or show all episodes.")
                                    }
                                }
                                VStack(alignment: .leading, spacing: 18) {
                                    if !details.videos.isEmpty {
                                        episodeShelf("Episodes") {
                                            ForEach(visibleRows, id: \.element.id) { index, video in
                                                let title = video.season.flatMap { season in
                                                    video.episode.map { "S\(season) · E\($0) · \(video.title)" }
                                                } ?? video.title
                                                Button {
                                                    selectVideo(video, in: details, index: index, revision: state.revision)
                                                } label: {
                                                    EpisodeCard(video: video, title: title, availability: episodeAvailability(state, videoID: video.id)?.label ?? "Check sources")
                                                }
                                                .buttonStyle(.card)
                                                .accessibilityIdentifier("episode-\(video.id)")
                                                .focused($focusedRow, equals: .video(video.id))
                                                .prefersDefaultFocus(
                                                    (rememberedRows[.details] ?? matchingRows.first.map { .video($0.element.id) })
                                                        == .video(video.id),
                                                    in: contentFocus
                                                )
                                                .contextMenu {
                                                    Button("Choose Source") {
                                                        selectVideo(video, in: details, index: index, revision: state.revision, autoplay: false)
                                                    }
                                                    if let watched = video.watched, details.kind == "series" {
                                                        Button(watched ? "Mark as unwatched" : "Mark as watched") {
                                                            Task {
                                                                await model.perform(expectedRevision: state.revision) {
                                                                    try await $0.setDetailsWatched(!watched, videoID: video.id, expectedRevision: $1)
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        .id("detail-episodes")
                                    }
                                    if details.kind == "movie", details.status == .ready, details.videoTotal == 0 {
                                        let action = switch episodeAvailability(state, videoID: details.id) {
                                        case .found: "Play"
                                        case nil: "Check sources"
                                        case .empty, .unsupported: "Retry sources"
                                        }
                                        Button(action) {
                                            rememberedRows[.details] = .movie(details.id)
                                            lookupSources(videoID: details.id, index: nil, revision: state.revision)
                                        }
                                        .accessibilityIdentifier("film-primary-play")
                                        .focused($focusedRow, equals: .movie(details.id))
                                        .prefersDefaultFocus(true, in: contentFocus)
                                        .task(id: details.id) {
                                            await Task.yield()
                                            focusedRow = .movie(details.id)
                                        }
                                    }
                                    if details.videoOffset > 0 { Button("Previous episodes") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showDetailsVideos(offset: max(0, details.videoOffset - 24), expectedRevision: $1) } } } }
                                    if details.videoOffset + details.videos.count < details.videoTotal { Button("More episodes") { Task { await model.perform(expectedRevision: state.revision) { try await $0.showDetailsVideos(offset: details.videoOffset + details.videos.count, expectedRevision: $1) } } } }
                                }.frame(maxWidth: .infinity, alignment: .leading).focusSection()
                                .onChange(of: matchingRows.map(\.element.id), initial: true) { _, matches in
                                    if filterChoice == nil && !matches.isEmpty {
                                        episodeFilter = (details.id, false)
                                    }
                                }
                                .onChange(of: visibleRows.map(\.element.id)) { _, visible in
                                    if let row = rememberedRows[.details],
                                       visible.contains(where: { row == .video($0) }) {
                                        focusedRow = row
                                    } else if let first = visible.first {
                                        focusedRow = .video(first)
                                    } else if !showAll {
                                        focusedRow = .episodeFilter
                                    }
                                }
                            }
                        case .sources:
                            if let sources = state.sources {
                                let video = state.details?.videos.first { $0.id == sources.videoId }
                                let episodeLabel = video?.season.flatMap { season in
                                    video?.episode.map { "Season \(season) · Episode \($0)" }
                                }
                                if sources.loading { ProgressView("Finding sources…") }
                                let releases = matchingReleases(state, videoID: sources.videoId)
                                Text(state.details?.name ?? "Sources").font(.title2)
                                if let episodeLabel { Text(episodeLabel).foregroundStyle(.secondary) }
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
                                if sources.offset > 0 || sources.offset + sources.items.count < sources.total {
                                    HStack(spacing: 24) {
                                        if sources.offset > 0 {
                                            Button("Previous sources") {
                                                Task {
                                                    await model.perform(expectedRevision: state.revision) {
                                                        try await $0.showSources(offset: max(0, sources.offset - 24), expectedRevision: $1)
                                                    }
                                                }
                                            }
                                        }
                                        if sources.offset + sources.items.count < sources.total {
                                            let needsNextPage = releases.isEmpty && sources.items.allSatisfy { $0.kind == .unsupported }
                                            Button("More sources") {
                                                Task {
                                                    await model.perform(expectedRevision: state.revision) {
                                                        try await $0.showSources(offset: sources.offset + sources.items.count, expectedRevision: $1)
                                                    }
                                                }
                                            }
                                            .focused($focusedRow, equals: .moreSources)
                                            .prefersDefaultFocus(needsNextPage, in: contentFocus)
                                        }
                                    }
                                    .focusSection()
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
                                let fullyChecked = sources.offset == 0 && sources.items.count == sources.total
                                let hasNoSupportedSources = sources.supportedTotal.map { $0 == 0 }
                                    ?? (fullyChecked && sources.items.allSatisfy { $0.kind == .unsupported })
                                if !sources.loading, hasNoSupportedSources, releases.isEmpty {
                                    if sources.status == .failed || sources.providerFailed == true { Text("Sources unavailable") }
                                    else if sources.total == 0 { Text("No sources found") }
                                    else { Text("These sources use unsupported formats") }
                                    Button("Retry sources") { retrySources(state, sources: sources) }
                                        .disabled(retryingSources != nil)
                                        .focused($focusedRow, equals: .retrySources)
                                        .prefersDefaultFocus(true, in: contentFocus)
                                        .accessibilityIdentifier("retry-episode-sources")
                                        .task(id: sources.videoId) {
                                            await Task.yield()
                                            guard !Task.isCancelled, screen == .sources else { return }
                                            focusedRow = .retrySources
                                        }
                                    Button("Add showRSS feed") { openFeeds() }
                                    Button("Add sources") { openAddons() }.accessibilityIdentifier("add-sources")
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 48)
                    .padding(.vertical, 28)
                }
                .task(id: returningToEpisode) {
                    guard let id = returningToEpisode, screen == .details else { return }
                    scroll.scrollTo("detail-episodes", anchor: .bottom)
                    await Task.yield()
                    guard !Task.isCancelled, screen == .details else { return }
                    focusedRow = .video(id)
                }
                }.focusScope(contentFocus)
                if screen != .catalogs { Button("Back", action: goBack) }
            } else if model.error != nil {
                Button("Retry Stremio") { screen = .catalogs; restart = UUID() }
            } else { ProgressView("Starting Stremio…") }
            if model.snapshot?.model == nil && model.canSignOut {
                Spacer()
                signOutButton
            }
        }.padding(60)
    }

    var body: some View {
        Group {
            if needsSourceSetup && screen == .catalogs { sourceSetup }
            else if model.canSignOut || previewBrowsing { browsingScreen }
            else { signInScreen }
        }
        .fullScreenCover(isPresented: $showHelp, onDismiss: { focusedRow = .help }) {
            StandaloneHelpView { showHelp = false }
        }
        .task(id: screen) {
            if screen != .catalogs { episodeTask?.cancel() }
            await Task.yield()
            switch screen {
            case .catalogs where needsSourceSetup: focusedRow = sourceSetupReturn
            case .library:
                focusedRow = rememberedRows[.library] ?? model.snapshot?.model?.library?.items.first.map {
                    .title($0.kind, $0.id)
                }
            case .settings: focusedRow = .settingsSources
            default: focusedRow = rememberedRows[screen]
            }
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
        .onDisappear {
            cancelSourceLookup()
            episodeTask?.cancel()
            retryingSources?.cancel()
        }
        .onChange(of: model.snapshot?.session) { _, _ in
            checkedAvailability.removeAll()
            cancelSourceLookup()
            retryingSources?.cancel()
        }
        .onChange(of: screen) { previous, next in
            if previous == .sources, next != .sources, selectedSource == nil { model.cancelPendingSources() }
            if next != .details { cancelSourceLookup() }
            if next != .sources { retryingSources?.cancel() }
        }
        .onChange(of: model.snapshot?.model?.addonSequence) { _, _ in checkedAvailability.removeAll() }
        .onChange(of: model.snapshot?.model?.sync?.reauthSequence) { _, _ in checkedAvailability.removeAll() }
        .task(id: screen == .sources ? model.snapshot?.model?.revision : nil) {
            guard screen == .sources, let state = model.snapshot?.model, let sources = state.sources else { return }
            rememberAvailability(state, sources: sources)
        }
        .task(id: automaticPlaybackKey) {
            guard automaticPlaybackKey != nil, let state = model.snapshot?.model, let sources = state.sources else { return }
            let video = state.details?.videos.first { $0.id == sources.videoId }
            let episodeLabel = video?.season.flatMap { season in
                video?.episode.map { "Season \(season) · Episode \($0)" }
            }
            await playPreferredSource(state: state, sources: sources,
                                      releases: matchingReleases(state, videoID: sources.videoId), episodeLabel: episodeLabel)
        }
        .onChange(of: model.canSignOut) { _, signedIn in
            if !signedIn {
                skippedSourceSetupSession = nil
                sourceSetupReturn = .setupFeed
            }
        }
        .task(id: focusedRow) {
            guard screen == .catalogs else { return }
            let showID: String?
            switch focusedRow {
            case let .show(id): showID = id
            case let .continuing(id): showID = showRSS.recent.first { $0.id == id }?.series.imdb
            default: showID = nil
            }
            guard let showID else { return }
            do { try await Task.sleep(for: .milliseconds(150)) }
            catch { return }
            guard !Task.isCancelled, screen == .catalogs else { return }
            featuredShowID = showID
        }
        .task(id: restart) { await model.run() }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.retrySync() }
            else if scenePhase == .background {
                if screen == .sources, selectedSource == nil {
                    automaticSource = nil
                    if model.snapshot?.model?.sources?.loading == true { goBack() }
                }
                episodeTask?.cancel()
                retryingSources?.cancel()
            }
        }
        .fullScreenCover(isPresented: $showAddons, onDismiss: {
            if screen == .catalogs && needsSourceSetup { focusedRow = sourceSetupReturn }
            if screen == .sources { focusedRow = .retrySources }
        }) {
            AddonManagerView(home: model, showRSS: showRSS, initialTab: initialAddonTab)
        }
        .fullScreenCover(item: $refreshAccount) { refresh in
            AccountReauthenticationView(model: refresh, onClose: { refreshAccount = nil })
        }
        .fullScreenCover(isPresented: $showSignIn) {
            AccountSignInView(model: signIn, home: model,
                onClose: { showSignIn = false; screen = .catalogs; restart = UUID() },
                onSuccess: { showSignIn = false; screen = .catalogs; restart = UUID() })
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await showRSS.refresh(dueOnly: true) }
            else {
                cancelSourceLookup()
                retryingSources?.cancel()
            }
        }
        .fullScreenCover(item: $selectedSource, onDismiss: {
            if returnToDetailsAfterPlayback, screen == .sources { goBack() }
            returnToDetailsAfterPlayback = false
            let destination = screen
            if destination == .details, case let .video(id) = rememberedRows[.details] {
                returningToEpisode = id
                return
            }
            Task {
                await Task.yield()
                guard screen == destination, let row = rememberedRows[destination] else { return }
                resetFocus(in: contentFocus)
                focusedRow = row
            }
        }) { source in
            SourcePlaybackView(request: source.request, title: source.title, episodeLabel: source.episodeLabel,
                               episode: source.episode,
                               acquireAccounting: { await model.accounting(for: source.request) },
                               discoverSubtitles: model.subtitleDiscovery(for: source.request))
        }
    }
}
