import SwiftUI
import VLCKit

struct SourcePlaybackView: View {
    private struct DiscoveryKey: Hashable { let generation: UUID?; let ready: Bool }
    let request: CorePlaybackRequest
    var resumeAutomatically = false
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
    @State private var seekRequest: UUID?
    @State private var seekTarget = 0
    @State private var hasPlayed = false
    @State private var accounting: PlaybackAccountingOwner?
    @State private var accountingError: String?
    @State private var resumePending = false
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
            if let url = model.playbackURL, accountingError == nil, !resumePending,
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
                if let time = owner.initialProgress?.time, time > 0 {
                    if resumeAutomatically { await beginPlayback(from: Int(min(time, UInt64(Int32.max)))) }
                    else { resumePending = true }
                    return
                }
            }
            await beginPlayback(from: 0)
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

    private var statusPanel: some View {
        VStack(spacing: 24) {
            if let accountingError {
                Text(accountingError).accessibilityIdentifier("source-accounting-error")
                Button("Retry saving and close") { stopAndClose() }
            } else if resumePending {
                Text("Continue watching?").font(.title)
                Button("Resume from \((accounting?.initialProgress?.time ?? 0) / 1000)s") {
                    Task { await beginPlayback(from: Int(min(accounting?.initialProgress?.time ?? 0, UInt64(Int32.max)))) }
                }.accessibilityIdentifier("source-resume")
                Button("Start from beginning") { Task { await beginPlayback(from: 0) } }
                    .accessibilityIdentifier("source-restart")
            } else if case .failed(let failure) = model.coordinator.state {
                Text(failure.message).accessibilityIdentifier("source-playback-error")
                Button("Retry source") {
                    let position = milliseconds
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
            } else { ProgressView("Preparing video…") }
            HStack {
                Spacer()
                Button("Close") { stopAndClose() }.focused($closeFocused)
                Spacer()
            }.focusSection()
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
    private func player(_ url: URL) -> some View {
        ZStack(alignment: .bottom) {
            VLCPlaybackSurface(controller: controller, url: url, audioIndex: audio, subtitleIndex: subtitle,
                paused: paused, seekRequest: seekRequest, seekMilliseconds: seekTarget, externalSubtitleURL: subtitles.url, externalSubtitleID: subtitles.selectionID) { [token = model.generation] snapshot in
                guard let token, token == model.generation, !closing else { return }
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
                milliseconds = snapshot.milliseconds
                durationMilliseconds = snapshot.durationMilliseconds
                audioCount = snapshot.audioTracks; subtitleCount = snapshot.subtitleTracks
                if snapshot.state == .error { controller.stop(); model.coordinator.receive(.failed(.decoder), generation: token) }
                else if snapshot.state == .stopped, hasPlayed { stopAndClose() }
                else if snapshot.state == .paused { model.coordinator.receive(.paused, generation: token) }
                else if snapshot.state == .playing, snapshot.milliseconds > 0 {
                    if model.coordinator.state == .seeking, abs(snapshot.milliseconds - seekTarget) > 1000 { return }
                    hasPlayed = true
                    model.coordinator.receive(.playing, generation: token)
                    model.coordinator.reportProgress(milliseconds: snapshot.milliseconds, generation: token)
                }
            }.id(url).frame(maxWidth: .infinity, maxHeight: .infinity)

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
                VStack(spacing: 18) {
                    if overlay == .transport {
                        HStack {
                            Text("\(milliseconds / 1000)s").monospacedDigit().accessibilityIdentifier("source-playback-time")
                                .accessibilityValue(durationMilliseconds > 0 ? "Duration: \(durationMilliseconds / 1000) seconds" : "Duration unknown")
                            ProgressView(value: Double(max(0, min(milliseconds, durationMilliseconds))),
                                         total: Double(max(1, durationMilliseconds)))
                            Text(durationMilliseconds > 0 ? "\(durationMilliseconds / 1000)s" : "—").monospacedDigit()
                        }
                        HStack {
                            Button("Back 10 seconds") { seek(to: max(0, milliseconds - 10000)) }
                            Button(paused ? "Resume" : "Pause") { paused.toggle() }.focused($playerFocus, equals: .transport)
                            Button("Forward 10 seconds") { seek(to: min(durationMilliseconds > 0 ? durationMilliseconds - 1 : Int(Int32.max), milliseconds + 10000)) }
                            Button("Audio & Subtitles") { overlay = .settings; playerFocus = .settings }
                            if model.diagnostics != nil {
                                Button("Playback details") { overlay = .diagnostics; playerFocus = .diagnostics }
                            }
                            Button("Hide controls", action: hideControls)
                        }
                    } else if overlay == .settings {
                        Text("Audio & Subtitles").font(.title2)
                        HStack {
                            Button("Done", action: showTransport).focused($playerFocus, equals: .settings)
                            if audioCount > 1 { Button("Next audio track") { audio = (audio + 1) % audioCount } }
                            if subtitleCount > 0 { Button("Next embedded subtitle") { subtitles.disable(); subtitle = subtitle + 1 >= subtitleCount ? -1 : subtitle + 1 } }
                        }
                        if !subtitleChoices.isEmpty || subtitleCount > 0 {
                            ScrollView(.horizontal) {
                                HStack {
                                    Button("Subtitles off") { subtitles.disable(); subtitle = -1 }
                                    ForEach(Array(subtitleChoices.enumerated()), id: \.offset) { _, track in
                                        Button(track.label ?? track.language) { subtitle = -1; Task { await subtitles.choose(track) } }
                                    }
                                }.padding(16)
                            }
                        }
                        if subtitles.loading { Text("Loading subtitles…") }
                        if let error = subtitles.error ?? subtitles.discoveryError { Text(error) }
                    } else {
                        if let diagnostic = model.diagnostics {
                            VStack(spacing: 4) {
                                Text("Engine: \(diagnostic.engineState.rawValue) · Peers: \(diagnostic.livePeers.map(String.init) ?? "Unknown") · Download: \(diagnostic.downloadBytesPerSecond.map { "\($0 / 1024) KiB/s" } ?? "Unknown")")
                                Text("Verified: \(diagnostic.verifiedBytes / 1024) / \(diagnostic.totalBytes / 1024) KiB · Cache allocated: \(diagnostic.cacheAllocatedBytes.map { "\($0 / 1024) KiB" } ?? "Unknown")")
                                Text("Decoder buffer readiness: \(bufferingProgress.map { "\(Int($0 * 100))%" } ?? "Unknown")")
                            }.font(.caption).monospacedDigit().accessibilityElement(children: .combine)
                                .accessibilityIdentifier("source-diagnostics")
                        }

                        Button("Done", action: showTransport).focused($playerFocus, equals: .diagnostics)
                    }
                }
                .padding(32)
                .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 28))
                .padding(.horizontal, 72).padding(.bottom, 50)
            }
        }
        .ignoresSafeArea()
        .onMoveCommand { _ in if overlay == .hidden { showTransport() } }
        .defaultFocus($playerFocus, .video)
        .onAppear { playerFocus = .video }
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
        resumePending = false
        hideControls()
        seekTarget = position
        seekRequest = position > 0 ? UUID() : nil
        await model.start(request, episode: episode)
    }
    private func accountingFailed() {
        controller.stop()
        accountingError = "Playback progress could not be saved. Retry saving before closing."
        Task { await model.stop() }
    }
    private func reset() {
        controller.stop(); paused = false; audio = 0; subtitle = -1
        milliseconds = 0; durationMilliseconds = 0; hasPlayed = false; seekRequest = nil; bufferingProgress = nil
    }
    private func seek(to target: Int) {
        guard let token = model.generation else { return }
        seekTarget = target; seekRequest = UUID()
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
