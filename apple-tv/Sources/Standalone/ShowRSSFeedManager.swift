import SwiftUI

struct ShowRSSFeedManager: View {
    let store: ShowRSSSubscriptions
    var onAdded: () -> Void = {}
    @State private var address = ""
    @State private var preview: ShowRSSSubscriptions.Feed?
    @State private var previewing = false
    @State private var retry = UUID()
    @FocusState private var addFocused: Bool
    @State private var operation: Task<Void, Never>?
    @State private var showingUnresolved: UUID?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let message { Text(message).accessibilityIdentifier("showrss-status") }
            if store.storageUnavailable { Text("Saved feeds could not be opened.") }
            else {
                SecureField("Public or personal showRSS feed URL", text: $address).autocorrectionDisabled()
                    .accessibilityIdentifier("showrss-feed-url")
                    .onSubmit { retry = UUID() }
                if let preview, preview.url == feedURL {
                    Text("\(preview.releases.count) releases · \(preview.series.count) matched shows")
                    ForEach(preview.series.values.map(\.name).sorted().prefix(4), id: \.self) { Text($0) }
                    Button("Add feed") { addFeed(preview) }
                        .accessibilityIdentifier("showrss-add-feed")
                        .focused($addFocused)
                        .disabled(store.busy)
                } else if previewing {
                    ProgressView("Checking feed…")
                } else if feedURL != nil, message != nil {
                    Button("Retry feed") { retry = UUID() }
                }
                if !store.feeds.isEmpty {
                    Button("Refresh feeds") { run { await store.refresh() } }.disabled(store.busy || operation != nil)
                }
                if store.busy || operation != nil { ProgressView() }
                ForEach(store.feeds) { feed in
                    VStack(alignment: .leading) {
                        Text(feed.series.values.map(\.name).sorted().prefix(3).joined(separator: ", ").nilIfEmpty ?? "showRSS feed")
                        Text("\(feed.releases.count) releases · Updated \(feed.refreshed.formatted())").font(.caption)
                        if store.failed.contains(feed.id) { Text("Refresh failed. Showing saved releases.").font(.caption) }
                        let unresolved = store.unresolved(feed)
                        if !unresolved.isEmpty {
                            Button("\(unresolved.count) releases need an episode match") {
                                showingUnresolved = showingUnresolved == feed.id ? nil : feed.id
                            }
                            if showingUnresolved == feed.id {
                                ForEach(Array(unresolved.prefix(12).enumerated()), id: \.offset) { _, release in
                                    Text(release.title).font(.caption)
                                }
                            }
                        }
                        Button("Remove feed", role: .destructive) {
                            do { try store.remove(feed.id) } catch { message = "Could not remove this feed." }
                        }
                    }
                }
            }
        }
        .task(id: PreviewKey(address: address, retry: retry)) { await checkFeed() }
        .onDisappear { operation?.cancel() }
    }

    private struct PreviewKey: Hashable { let address: String; let retry: UUID }

    private var feedURL: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              ShowRSSFeed.accepts(url) else { return nil }
        return url
    }

    private func checkFeed() async {
        preview = nil
        previewing = false
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        message = nil
        guard let url = feedURL else {
            message = "Enter a public or personal showRSS feed URL."
            return
        }
        previewing = true
        do {
            try await Task.sleep(for: .milliseconds(500))
            let result = try await store.preview(url)
            try Task.checkCancellation()
            preview = result
            previewing = false
            await Task.yield()
            if !Task.isCancelled { addFocused = true }
        } catch {
            if !Task.isCancelled {
                message = "Could not load this feed. Check the URL and retry."
                previewing = false
            }
        }
    }

    private func addFeed(_ feed: ShowRSSSubscriptions.Feed) {
        do {
            try store.add(feed)
            address = ""
            if store.recent.isEmpty { message = "Feed added. There are no matched episodes yet." }
            else { onAdded() }
        } catch { message = "Could not save this feed. Check for duplicates or remove an old feed." }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        guard operation == nil else { return }
        operation = Task {
            await work()
            operation = nil
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
