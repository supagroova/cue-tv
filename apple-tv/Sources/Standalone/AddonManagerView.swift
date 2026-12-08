import SwiftUI
import CoreImage.CIFilterBuiltins

struct AddonManagerView: View {
    @Bindable var home: StandaloneModel
    var showRSS: ShowRSSSubscriptions? = nil
    @Environment(\.dismiss) private var dismiss
    enum Tab: String, CaseIterable { case feeds = "showRSS"; case installed = "Installed", official = "Official", community = "Community", custom = "Manifest URL" }
    @State private var tab: Tab

    init(home: StandaloneModel, showRSS: ShowRSSSubscriptions? = nil,
         initialTab: Tab = .installed) {
        self.home = home
        self.showRSS = showRSS
        _tab = State(initialValue: initialTab)
    }
    @State private var query = ""
    @State private var manifest = ""
    @State private var entries: [AddonDirectory.Entry] = []
    @State private var loading = false
    @State private var loadError: String?
    @State private var reload = UUID()
    @State private var page = 0
    @State private var selection: AddonDirectory.Entry?
    @State private var showingPreview = false
    @State private var previewURLValue: String?
    @State private var previewSequence: UInt64?
    @State private var operation: Task<Void, Never>?
    @State private var busy = false
    @State private var message: String?
    @State private var configure = false
    @State private var expandedInstalled: Int?
    private var state: CoreSnapshot.Model? { home.snapshot?.model }
    private var unavailable: Bool { busy || (state?.pendingEffects ?? 0) > 0 }
    private var matches: [AddonDirectory.Entry] {
        entries.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.description.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Add-ons & sources").font(.largeTitle)
            if !showingPreview {
                HStack {
                    ForEach(Tab.allCases.filter { $0 != .feeds || showRSS != nil }, id: \.self) { choice in
                        Button(choice.rawValue) { tab = choice; page = 0; message = nil }
                            .disabled(tab == choice || busy)
                            .accessibilityIdentifier("addon-tab-\(choice.rawValue)")
                    }
                }.focusSection()
            }
            if busy { ProgressView("Updating add-ons…") }
            if let message { Text(message).accessibilityIdentifier("addon-operation-message").fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if showingPreview { preview }
                    else {
                        switch tab {
                        case .feeds: if let showRSS { ShowRSSFeedManager(store: showRSS) }
                        case .installed: installed
                        case .official, .community: directory
                        case .custom:
                            Text("Paste an add-on’s configured manifest URL. Preview it before installing.")
                                .fixedSize(horizontal: false, vertical: true)
                            TextField("https://…/manifest.json", text: $manifest).autocorrectionDisabled()
                                .accessibilityIdentifier("addon-manifest-url")
                            Button("Preview add-on") { previewURL(manifest.trimmingCharacters(in: .whitespacesAndNewlines), entry: nil) }
                                .disabled(unavailable || manifest.isEmpty)
                        }
                    }
                }.padding(.horizontal, 48).padding(.vertical, 28)
            }
            Button(isUninstalledPreview ? "Back to add-ons" : "Done", action: close)
                .accessibilityIdentifier("addon-manager-back")
        }
        .padding(60).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.ignoresSafeArea())
        .onExitCommand(perform: close)
        .task(id: "\(tab.rawValue)-\(reload)") {
            guard tab == .official || tab == .community else { return }
            entries = []; loading = true; loadError = nil
            do {
                let result = try await AddonDirectory().load(tab == .official ? .official : .community)
                guard !Task.isCancelled else { return }
                entries = result; loading = false
            } catch {
                guard !Task.isCancelled else { return }
                loading = false; loadError = "The add-on catalogue could not load. Check your connection and retry."
            }
        }
        .onChange(of: query) { page = 0 }
        .onDisappear { operation?.cancel() }
    }

    private var installed: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Installed: \(state?.addonCount ?? 0)").font(.title2).accessibilityIdentifier("installed-addon-count")
            Text("Stream add-ons find playable sources. Catalogue add-ons help you find titles.").fixedSize(horizontal: false, vertical: true)
            Button("Refresh add-ons") { run(.refresh) }.disabled(unavailable || state?.authenticated != true)
                .accessibilityIdentifier("refresh-addons")
            if state?.authenticated != true { Text("Sign in to refresh add-ons from your Stremio account.").font(.caption) }
            if state?.installedAddons?.isEmpty == true { Text("No add-ons installed. Browse Official or Community to get started.") }
            ForEach(state?.installedAddons ?? [], id: \.index) { addon in
                VStack(alignment: .leading) {
                    Button(addon.name) { expandedInstalled = expandedInstalled == addon.index ? nil : addon.index }
                    if expandedInstalled == addon.index {
                        Text("v\(addon.version) · \(addon.capabilities.isEmpty ? "Other resources" : addon.capabilities)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let state, state.addonCount > (state.installedAddons?.count ?? 0) {
                Text("Showing the first 256 installed add-ons.").font(.caption)
            }
        }
    }
    private var directory: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(tab == .official ? "Stremio’s official catalogue" : "Community add-ons are maintained by their authors.").font(.title2)
            TextField("Search add-ons", text: $query).autocorrectionDisabled().accessibilityIdentifier("addon-search")
            if loading { ProgressView("Loading catalogue…") }
            if let loadError { Text(loadError); Button("Retry catalogue") { reload = UUID() } }
            if !loading && loadError == nil {
                Text("\(matches.count) add-ons").font(.caption)
                if matches.isEmpty { Text("No matching add-ons.") }
                ForEach(Array(matches.dropFirst(page * 12).prefix(12))) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        Button(entry.name) { previewURL(entry.manifestURL.absoluteString, entry: entry) }.disabled(unavailable)
                        Text(entry.streams ? "Provides streams" : "Catalogue, subtitles or other resources").font(.caption)
                        if entry.configurationRequired { Text("Web configuration required").font(.caption).foregroundStyle(.orange) }
                    }
                }
                HStack {
                    if page > 0 { Button("Previous add-ons") { page -= 1 } }
                    if (page + 1) * 12 < matches.count { Button("More add-ons") { page += 1 } }
                }
            }
        }
    }
    private var preview: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(selection?.name ?? "Add-on preview").font(.title)
            if let selection { Text(selection.description).fixedSize(horizontal: false, vertical: true) }
            if let sequence = previewSequence, state?.addonSequence == sequence, let addon = state?.addon, addon.status == .ready {
                Text("Manifest: \(addon.name ?? "Add-on")")
                if addon.installed { Text("Installed").accessibilityIdentifier("addon-installed") }
                else if addon.configurationRequired != true && selection?.configurationRequired != true {
                    Button("Install add-on") { run(.install) }.disabled(unavailable).accessibilityIdentifier("install-addon")
                }
                if addon.configurationRequired == true || selection?.configurationRequired == true {
                    Text("This add-on needs configuration on its website before it can be installed.").fixedSize(horizontal: false, vertical: true)
                }
            }
            if !busy, previewSequence == nil, let url = previewURLValue {
                Button("Retry preview") { run(.preview(url)) }
            }
            if let url = selection?.configurationURL {
                Button(configure ? "Hide configuration code" : "Configure on phone") { configure.toggle() }
                if configure {
                    Text("Scan to configure. Install to the same Stremio account, then use Refresh add-ons here. You can also paste the resulting manifest URL.").fixedSize(horizontal: false, vertical: true)
                    if let image = qrCode(url) { Image(uiImage: image).interpolation(.none).resizable().frame(width: 240, height: 240).padding(16).background(Color.white) }
                }
            }
        }
    }
    private var isUninstalledPreview: Bool {
        showingPreview && state?.addon?.installed != true
    }

    private func close() {
        if isUninstalledPreview {
            showingPreview = false
            configure = false
            message = nil
            previewSequence = nil
        } else {
            dismiss()
        }
    }

    private enum Action: Sendable { case refresh, preview(String), install }
    private func previewURL(_ url: String, entry: AddonDirectory.Entry?) {
        previewURLValue = url
        selection = entry; showingPreview = true; configure = false; previewSequence = nil
        run(.preview(url))
    }
    private func run(_ action: Action) {
        guard !busy else { return }
        busy = true; message = nil
        let receipt = AddonOperationReceipt()
        operation = Task {
            let succeeded = await home.perform { service, revision in
                let initial = try await service.snapshot()
                let priorError = initial.error
                let previousSequence = initial.model?.addonSequence ?? 0
                switch action {
                case .refresh: try await service.refreshAddons(expectedRevision: revision)
                case .preview(let url): try await service.loadAddon(url)
                case .install: try await service.installAddon(expectedRevision: revision)
                }
                let deadline = ContinuousClock.now.advanced(by: .seconds(30))
                while true {
                    try Task.checkCancellation()
                    let snapshot = try await service.snapshot()
                    guard snapshot.status != .stopped else { throw NativeCoreService.Failure.stopped }
                    if let error = snapshot.error, error != priorError { throw NativeCoreService.Failure.requestFailed(error) }
                    if let model = snapshot.model, (model.addonSequence ?? 0) > previousSequence, model.pendingEffects == 0 {
                        if let error = model.error { throw NativeCoreService.Failure.requestFailed(error) }
                        if case .preview = action, model.addon?.status != .ready { throw NativeCoreService.Failure.invalidRequest }
                        await receipt.complete(model.addonSequence)
                        return
                    }
                    guard ContinuousClock.now < deadline else { throw NativeCoreService.Failure.requestTimeout }
                    try await Task.sleep(for: .milliseconds(50))
                }
            }
            guard !Task.isCancelled else { return }
            busy = false; operation = nil
            if succeeded {
                switch action {
                case .preview: previewSequence = await receipt.sequence
                case .refresh: message = "Add-ons refreshed from your Stremio account."
                case .install: previewSequence = await receipt.sequence; message = "Add-on installed. Return to the title and choose a source again."
                }
            } else { message = "The add-on request could not finish. Check your connection and retry." }
        }
    }
    private func qrCode(_ url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator(); filter.message = Data(url.absoluteString.utf8); filter.correctionLevel = "M"
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// Carries the exact admitted operation receipt across the Sendable Core action.
private actor AddonOperationReceipt {
    private(set) var sequence: UInt64?
    func complete(_ value: UInt64?) { sequence = value }
}
