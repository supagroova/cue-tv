import SwiftUI
import VLCKit

struct SourcePlaybackView: View {
    private struct DiscoveryKey: Hashable { let generation: UUID?; let ready: Bool }
    let request: CorePlaybackRequest
    var title: String? = nil
    var episodeLabel: String? = nil
    var episode: ShowRSSEpisodeMatcher.Number? = nil
    var acquireAccounting: (@MainActor () async -> PlaybackAccountingOwner?)? = nil
    var discoverSubtitles: (@MainActor () async throws -> CoreSubtitleDiscovery)? = nil
    private var subtitleChoices: [CoreSubtitle] {
        var seen = Set<String>()
        return Array((request.subtitles + subtitles.discovered).filter { seen.insert($0.language + "\n" + $0.url).inserted }.prefix(32))
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = SourcePlaybackModel()
    @State private var controller = VLCPlaybackController()
    @State private var subtitles = PlaybackSubtitlesModel()
    @State private var paused = false
    @State private var audio = 0
    @State private var subtitle = -1
    @State private var audioCount = 0
    @State private var subtitleCount = 0
    @State private var milliseconds = 0
    @State private var durationMilliseconds = 0
    @State private var bufferingProgress: Float?
    @State private var lastDecoderAdvance: ContinuousClock.Instant?
    @State private var lastDisplayedPictures: UInt64?
    @State private var waitingForVideo = true
    @State private var pendingSeek: PlaybackReposition?
    @State private var hasPlayed = false
    @State private var accounting: PlaybackAccountingOwner?
    @State private var accountingError: String?
    @State private var closing = false
    @FocusState private var closeFocused: Bool
    @FocusState private var focusedFile: Int?

    private struct VideoFocusStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View { configuration.label }
    }

    private enum Overlay: Equatable { case hidden, transport, settings, diagnostics }
    private enum PlayerFocus: Hashable { case video, transport, settings, diagnostics }
    @State private var overlay = Overlay.hidden
    @FocusState private var playerFocus: PlayerFocus?

    private var canShowPlayer: Bool {
        if case .failed = model.coordinator.state { return false }
        return true
    }

    var body: some View {
        Group {
            if let url = model.playbackURL, accountingError == nil,
               canShowPlayer {
                player(url)
            } else {
                statusPanel
            }
        }
        .background(Color.black.ignoresSafeArea())
        .onExitCommand {
            switch overlay {
            case .settings, .diagnostics: showTransport()
            case .transport: hideControls()
            case .hidden: stopAndClose()
            }
        }
        .onPlayPauseCommand {
            guard model.playbackURL != nil, accountingError == nil else { return }
            paused.toggle()
            showTransport()
        }
        .task {
            model.stopDecoder = { [controller] in controller.stop() }
            closeFocused = true
            if let acquireAccounting {
                guard let owner = await acquireAccounting() else {
                    accountingError = "Playback progress could not be opened. Close and select the source again."
                    return
                }
                accounting = owner
                guard !closing, !Task.isCancelled else { _ = await owner.close(); return }
                guard await owner.start() else {
                    if !closing { accountingError = "Playback progress could not be read. Close and retry." }
                    return
                }
                guard !closing, !Task.isCancelled else { _ = await owner.close(); return }
            }
            let savedPosition = accounting?.initialProgress?.time ?? 0
            await beginPlayback(from: Int(min(savedPosition, UInt64(Int32.max))))
        }
        .task(id: DiscoveryKey(generation: model.generation, ready: model.playbackURL != nil)) {
            guard model.playbackURL != nil, let discoverSubtitles else { return }
            await subtitles.discover(using: discoverSubtitles)
        }
        .onChange(of: model.coordinator.state) { previous, state in
            if case .failed = state { controller.stop() }
            if state == .choosingFile {
                focusedFile = model.files?.files?.first(where: { !$0.padding && $0.bytes > 0 })?.index
            }
            if previous == .choosingFile && state == .buffering { closeFocused = true }
        }
        .onChange(of: accounting?.failed) { _, failed in if failed == true { accountingFailed() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { stopAndClose() } }
        .onDisappear { closing = true; controller.stop(); Task { await model.stop(); await subtitles.stop(); _ = await accounting?.close() } }
    }

    private var isPreparingVideo: Bool {
        guard accountingError == nil else { return false }
        switch model.coordinator.state {
        case .failed, .choosingFile, .stopping: return false
        default: return !closing
        }
    }

    private func bufferingStatus(_ message: String) -> some View {
        Text(message)
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 34)
            .padding(.vertical, 16)
            .background(.black, in: Capsule())
            .accessibilityIdentifier("source-buffering")
    }

    private func updateBuffering(for snapshot: VLCPlaybackSnapshot) {
        if snapshot.durationMilliseconds > 0, snapshot.milliseconds >= snapshot.durationMilliseconds,
           model.coordinator.state != .seeking {
            waitingForVideo = false
            return
        }
        let now = ContinuousClock.now
        // VLC's clock can keep running briefly even when it stops drawing video.
        let advanced: Bool
        if let pictures = snapshot.displayedPictures, pictures > 0 {
            advanced = pictures != lastDisplayedPictures
            lastDisplayedPictures = pictures
        } else {
            advanced = lastDisplayedPictures == nil && snapshot.state == .playing
                && snapshot.milliseconds >= 0 && snapshot.milliseconds != milliseconds
                && (snapshot.milliseconds > 0 || lastDecoderAdvance != nil)
        }
        if advanced {
            lastDecoderAdvance = now
            waitingForVideo = false
        } else if let lastDecoderAdvance {
            if paused || snapshot.state == .paused {
                self.lastDecoderAdvance = now
                waitingForVideo = false
            } else {
                waitingForVideo = lastDecoderAdvance.duration(to: now) >= .milliseconds(1500)
            }
        }
    }

    private var statusPanel: some View {
        VStack(spacing: 24) {
            if let accountingError {
                Text(accountingError).accessibilityIdentifier("source-accounting-error")
                Button("Retry saving and close") { stopAndClose() }
            } else if case .failed(let failure) = model.coordinator.state {
                Text(failure.message).accessibilityIdentifier("source-playback-error")
                Button("Retry source") {
                    let position = pendingSeek?.target ?? milliseconds
                    reset()
                    Task {
                        guard await subtitles.stop() else { return }
                        subtitles = PlaybackSubtitlesModel()
                        await beginPlayback(from: position)
                    }
                }
            } else if model.coordinator.state == .choosingFile, let files = model.files {
                Text("Choose a video file").font(.title)
                ScrollView {
                    VStack {
                        ForEach(files.files ?? [], id: \.index) { file in
                            Button { Task { await model.select(fileIndex: file.index) } } label: {
                                Text(file.path).lineLimit(2)
                            }.disabled(file.padding || file.bytes == 0).focused($focusedFile, equals: file.index)
                        }
                        HStack {
                            if let offset = files.offset, offset > 0 { Button("Previous files") { Task { await model.showFiles(offset: max(0, offset - 24)) } } }
                            if let offset = files.offset, let total = files.total, offset + 24 < total { Button("More files") { Task { await model.showFiles(offset: offset + 24) } } }
                        }
                    }
                }.focusSection()
            } else if isPreparingVideo { bufferingStatus("Preparing video…") }
            HStack {
                Spacer()
                Button("Close") { stopAndClose() }.focused($closeFocused)
                Spacer()
            }.focusSection()
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if isPreparingVideo { PlaybackTestPattern().ignoresSafeArea() }
            else { Color.black }
        }
    }
    private func player(_ url: URL) -> some View {
        ZStack(alignment: .bottom) {
            VLCPlaybackSurface(controller: controller, url: url, audioIndex: audio, subtitleIndex: subtitle,
                paused: paused, seekRequest: pendingSeek?.id, seekMilliseconds: pendingSeek?.target ?? 0, externalSubtitleURL: subtitles.url, externalSubtitleID: subtitles.selectionID) { [token = model.generation] snapshot in
                guard let token, token == model.generation, !closing else { return }
                if snapshot.state == .error {
                    controller.stop()
                    model.coordinator.receive(.failed(.decoder), generation: token)
                    return
                }
                if snapshot.state == .stopped, hasPlayed { stopAndClose(); return }
                if let pendingSeek {
                    guard snapshot.state == .playing || snapshot.state == .paused,
                          pendingSeek.hasArrived(at: snapshot.milliseconds, duration: snapshot.durationMilliseconds,
                                                 acknowledgedBy: snapshot.reposition) else { return }
                    self.pendingSeek = nil
                }
                if let accounting {
                    accounting.activateDecoder(token)
                    let state: PlaybackAccountingOwner.State = snapshot.state == .playing ? .playing : snapshot.state == .paused ? .paused : .other
                    guard accounting.sample(time: snapshot.milliseconds, duration: snapshot.durationMilliseconds,
                                            state: state, decoder: token, reposition: snapshot.reposition) else {
                        accountingFailed(); return
                    }
                }
                if let rejected = snapshot.failedSubtitleSelection { subtitles.decoderFailed(selectionID: rejected) }
                bufferingProgress = snapshot.bufferingProgress
                updateBuffering(for: snapshot)
                milliseconds = snapshot.milliseconds
                durationMilliseconds = snapshot.durationMilliseconds
                audioCount = snapshot.audioTracks; subtitleCount = snapshot.subtitleTracks
                if snapshot.state == .paused { model.coordinator.receive(.paused, generation: token) }
                else if snapshot.state == .playing, snapshot.milliseconds > 0 {
                    hasPlayed = true
                    model.coordinator.receive(.playing, generation: token)
                    model.coordinator.reportProgress(milliseconds: snapshot.milliseconds, generation: token)
                }
            }.id(url).frame(maxWidth: .infinity, maxHeight: .infinity)

            if waitingForVideo {
                ZStack {
                    PlaybackTestPattern()
                    bufferingStatus(lastDecoderAdvance == nil ? "Preparing video…" : "Buffering video…")
                }
                .allowsHitTesting(false)
            }

            if overlay == .hidden {
                Button(action: showTransport) {
                    Rectangle().fill(.black.opacity(0.01))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                    .buttonStyle(VideoFocusStyle())
                    .focusEffectDisabled()
                    .focused($playerFocus, equals: .video)
                    .accessibilityLabel("Show playback controls")
                    .accessibilityIdentifier("source-show-controls")

            } else {
                playbackOverlay
            }
        }
        .ignoresSafeArea()
        .onMoveCommand { _ in if overlay == .hidden { showTransport() } }
        .defaultFocus($playerFocus, .video)
        .onAppear { playerFocus = .video }
    }

    private var playbackOverlay: some View {
        VStack(alignment: .trailing, spacing: 20) {
            switch overlay {
            case .settings: trackPanel
            case .diagnostics: detailsPanel
            case .transport, .hidden: EmptyView()
            }
            HStack(alignment: .bottom, spacing: 28) {
                if let title {
                    VStack(alignment: .leading, spacing: 4) {
                        if let episodeLabel { Text(episodeLabel).font(.caption).foregroundStyle(.secondary) }
                        Text(title).font(.title2.weight(.semibold)).lineLimit(1)
                            .accessibilityIdentifier("source-playback-title")
                    }
                }
                Spacer()
                HStack(spacing: 14) {
                    transportButton("Back 10 seconds", icon: "gobackward.10") {
                        seek(to: max(0, milliseconds - 10000))
                    }
                    transportButton(paused ? "Resume" : "Pause", icon: paused ? "play.fill" : "pause.fill") {
                        paused.toggle()
                    }.focused($playerFocus, equals: .transport)
                    transportButton("Forward 10 seconds", icon: "goforward.10") {
                        seek(to: min(durationMilliseconds > 0 ? durationMilliseconds - 1 : Int(Int32.max), milliseconds + 10000))
                    }
                    transportButton("Audio & Subtitles", icon: "captions.bubble") {
                        overlay = .settings
                        playerFocus = .settings
                    }
                    if model.diagnostics != nil {
                        transportButton("Playback details", icon: "info.circle") {
                            overlay = .diagnostics
                            playerFocus = .diagnostics
                        }
                    }
                    transportButton("Start from beginning", icon: "backward.end.fill") {
                        seek(to: 0)
                    }
                }
            }
            .disabled(overlay != .transport)
            VStack(spacing: 10) {
                ProgressView(value: Double(max(0, min(milliseconds, durationMilliseconds))),
                             total: Double(max(1, durationMilliseconds)))
                    .tint(.white).accessibilityHidden(true)
                HStack {
                    Text(Self.clockText(milliseconds))
                        .accessibilityIdentifier("source-playback-time")
                        .accessibilityValue(durationMilliseconds > 0 ? "Duration: \(durationMilliseconds / 1000) seconds" : "Duration unknown")
                    Spacer()
                    Text(durationMilliseconds > 0 ? "−" + Self.clockText(durationMilliseconds - milliseconds) : "—")
                        .accessibilityLabel(durationMilliseconds > 0
                            ? "\(max(0, durationMilliseconds - milliseconds) / 1000) seconds remaining" : "Duration unknown")
                }.font(.caption).monospacedDigit()
            }
        }
        .padding(.horizontal, 92).padding(.bottom, 54)
        .background(alignment: .bottom) {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.94), location: 0),
                .init(color: .black.opacity(0.6), location: 0.6),
                .init(color: .clear, location: 1)
            ], startPoint: .bottom, endPoint: .top)
                .frame(height: 285)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func transportButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .frame(width: 44, height: 38)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(title)
    }

    private var trackPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Audio & Subtitles").font(.headline)
                Spacer(minLength: 8)
                transportButton("Done", icon: "xmark", action: showTransport)
                    .focused($playerFocus, equals: .settings)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if audioCount > 1 {
                        Text("Audio").font(.caption).foregroundStyle(.secondary)
                        ForEach(0..<audioCount, id: \.self) { index in
                            trackButton("Audio track \(index + 1)", selected: audio == index) { audio = index }
                        }
                    }
                    Text("Subtitles").font(.caption).foregroundStyle(.secondary)
                    trackButton("Subtitles off", selected: subtitle < 0 && subtitles.selectionID == nil) { subtitles.disable(); subtitle = -1 }
                    ForEach(0..<subtitleCount, id: \.self) { index in
                        trackButton("Embedded subtitle \(index + 1)", selected: subtitle == index) {
                            subtitles.disable(); subtitle = index
                        }
                    }
                    ForEach(Array(subtitleChoices.enumerated()), id: \.offset) { _, track in
                        trackButton(track.label ?? track.language, selected: subtitles.isSelected(track)) {
                            subtitle = -1
                            Task { await subtitles.choose(track) }
                        }
                    }
                }.padding(16)
            }.frame(maxHeight: 295)
            if subtitles.loading { Text("Loading subtitles…").font(.caption) }
            if let error = subtitles.error ?? subtitles.discoveryError { Text(error).font(.caption) }
        }
        .padding(22)
        .frame(width: 500)
        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 24))
        .focusSection()
    }

    private func trackButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.caption).lineLimit(2)
                Spacer()
                if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var detailsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Playback details").font(.headline)
                Spacer(minLength: 12)
                transportButton("Done", icon: "xmark", action: showTransport)
                    .focused($playerFocus, equals: .diagnostics)
            }
            if let diagnostic = model.diagnostics {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Engine: \(diagnostic.engineState.rawValue) · Peers: \(diagnostic.livePeers.map(String.init) ?? "Unknown") · Download: \(diagnostic.downloadBytesPerSecond.map { "\($0 / 1024) KiB/s" } ?? "Unknown")")
                    Text("Verified: \(diagnostic.verifiedBytes / 1024) / \(diagnostic.totalBytes / 1024) KiB · Cache allocated: \(diagnostic.cacheAllocatedBytes.map { "\($0 / 1024) KiB" } ?? "Unknown")")
                    Text("Decoder buffer readiness: \(bufferingProgress.map { "\(Int($0 * 100))%" } ?? "Unknown")")
                }.font(.caption).monospacedDigit().accessibilityElement(children: .combine)
                    .accessibilityIdentifier("source-diagnostics")
            }
        }
        .padding(24)
        .frame(width: 720)
        .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 24))
    }

    private static func clockText(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds / 1000)
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func showTransport() {
        overlay = .transport
        playerFocus = .transport
    }

    private func hideControls() {
        overlay = .hidden
        playerFocus = .video
    }

    private func beginPlayback(from position: Int) async {
        guard !closing else { return }
        hideControls()
        lastDecoderAdvance = nil
        lastDisplayedPictures = nil
        waitingForVideo = true
        pendingSeek = position > 0 ? PlaybackReposition(id: UUID(), target: position) : nil
        await model.start(request, episode: episode)
    }
    private func accountingFailed() {
        controller.stop()
        accountingError = "Playback progress could not be saved. Retry saving before closing."
        Task { await model.stop() }
    }
    private func reset() {
        controller.stop(); paused = false; audio = 0; subtitle = -1
        milliseconds = 0; durationMilliseconds = 0; hasPlayed = false; pendingSeek = nil; bufferingProgress = nil
    }
    private func seek(to target: Int) {
        guard let token = model.generation else { return }
        pendingSeek = PlaybackReposition(id: UUID(), target: target)
        model.coordinator.receive(.seeking, generation: token)
    }
    private func stopAndClose() {
        guard !closing else { return }
        closing = true
        controller.stop()
        Task {
            await model.stop()
            let subtitlesStopped = await subtitles.stop()
            let saved = await accounting?.close() ?? true
            guard saved, subtitlesStopped else {
                closing = false
                accountingError = "Playback cleanup or progress save failed. Retry before closing."
                return
            }
            dismiss()
        }
    }
}
