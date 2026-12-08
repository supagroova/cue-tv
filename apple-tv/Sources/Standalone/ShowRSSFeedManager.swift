import SwiftUI

struct ShowRSSFeedManager: View {
    let store: ShowRSSSubscriptions
    @State private var address = ""
    @State private var candidate: ShowRSSSubscriptions.Feed?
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
                Button("Preview feed") { preview() }.disabled(address.isEmpty || operation != nil)
                if let candidate {
                    Text("\(candidate.releases.count) releases · \(candidate.series.count) matched shows")
                    ForEach(Array(candidate.series.keys.sorted().prefix(12)), id: \.self) { id in
                        if let series = candidate.series[id] { Text(series.name) }
                    }
                    Button("Add feed") {
                        do {
                            try store.add(candidate)
                            self.candidate = nil
                            address = ""
                            message = "Feed added."
                        } catch { message = "Could not save this feed. Check for duplicates or remove an old feed." }
                    }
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
        .onChange(of: address) { candidate = nil; operation?.cancel(); message = nil }
        .onDisappear { operation?.cancel() }
    }

    private func preview() {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            message = "Enter a showRSS feed URL."
            return
        }
        message = nil
        candidate = nil
        run {
            do {
                let result = try await store.preview(url)
                try Task.checkCancellation()
                candidate = result
            } catch {
                if !Task.isCancelled { message = "Could not load this feed. Check the URL and retry." }
            }
        }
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
