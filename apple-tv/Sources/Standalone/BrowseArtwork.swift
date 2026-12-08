import ImageIO
import SwiftUI

struct BrowseArtwork: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    let symbol: String

    @State private var artwork: CGImage?

    var body: some View {
        Group {
            if let artwork {
                Image(decorative: artwork, scale: 1).resizable().scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.indigo.gradient)
                    .overlay { Image(systemName: symbol).font(.largeTitle).foregroundStyle(.white.opacity(0.65)) }
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(.rect(cornerRadius: 16))
        .accessibilityHidden(true)
        .task(id: url) {
            artwork = nil
            guard let url else { return }
            let image = await BrowseArtworkLoader.shared.image(for: url)
            if !Task.isCancelled { artwork = image }
        }
    }
}

struct ShowCover: View {
    let title: String
    let poster: URL?
    var symbol = "tv"
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BrowseArtwork(url: poster, width: 202, height: 296, symbol: symbol)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                if let subtitle { Text(subtitle).font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 202, alignment: .leading)
    }
}

struct ResumeArtwork: View {
    let thumbnail: URL?
    let poster: URL?

    var body: some View {
        if let thumbnail {
            BrowseArtwork(url: thumbnail, width: 290, height: 163, symbol: "play.fill")
        } else {
            RoundedRectangle(cornerRadius: 16)
                .fill(.indigo.opacity(0.35).gradient)
                .frame(width: 290, height: 163)
                .overlay {
                    BrowseArtwork(url: poster, width: 96, height: 140, symbol: "play.fill")
                }
                .accessibilityHidden(true)
        }
    }
}

struct TitleHeader: View {
    let title: String
    let description: String?
    let backdrop: URL?
    @State private var showsFullSummary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                if let backdrop {
                    BrowseArtwork(url: backdrop, width: 1100, height: 360, symbol: "tv")
                    LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.largeTitle.bold())
                    if let description {
                        Text(description).lineLimit(showsFullSummary ? nil : 3)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("title-summary")
                    }
                }
                .padding(24)
            }
            if let description, description.count > 160 {
                Button(showsFullSummary ? "Show less" : "Read full summary") {
                    showsFullSummary.toggle()
                }
                .accessibilityIdentifier("title-summary-toggle")
                .padding(.leading, 24)
            }
        }
        .frame(maxWidth: 1100, alignment: .leading)
        .padding(.bottom, 16)
    }
}

struct EpisodeCard: View {
    let video: CoreSnapshot.Video
    let title: String
    let availability: String

    private var spokenLabel: String {
        var components: [String] = []
        if let season = video.season, let episode = video.episode {
            components.append("Season \(season), episode \(episode)")
        }
        components.append(video.title)
        if let overview = video.overview, !overview.isEmpty {
            components.append(overview)
        }
        components.append(availability)
        if video.watched == true { components.append("Watched") }
        return components.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BrowseArtwork(url: video.thumbnail, width: 320, height: 180, symbol: "play.fill")
            Text(title).font(.headline).lineLimit(2)
            if let overview = video.overview, !overview.isEmpty {
                Text(overview).font(.callout).lineLimit(3).foregroundStyle(.secondary)
            }
            Text(availability).font(.caption2).foregroundStyle(.secondary)
            if video.watched == true {
                Label("Watched", systemImage: "checkmark").font(.caption2)
            }
        }
        .frame(width: 320, alignment: .leading)
        .padding(12)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenLabel)
    }
}


private actor BrowseArtworkLoader {
    static let shared = BrowseArtworkLoader()
    private static let byteLimit = 4 * 1024 * 1024
    private let cache = NSCache<NSURL, Artwork>()
    private let session: URLSession
    private var active = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForResource = 15
        session = URLSession(configuration: config)
        cache.countLimit = 48
        cache.totalCostLimit = 32 * 1024 * 1024
    }

    func image(for url: URL) async -> CGImage? {
        guard Self.allows(url), !Task.isCancelled else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit.image }
        if active == 4 {
            await withCheckedContinuation { waiting.append($0) }
        } else {
            active += 1
        }
        defer {
            if waiting.isEmpty {
                active -= 1
            } else {
                waiting.removeFirst().resume()
            }
        }
        guard !Task.isCancelled else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit.image }
        guard let image = try? await download(url), !Task.isCancelled else { return nil }
        cache.setObject(Artwork(image), forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }

    private func download(_ url: URL) async throws -> CGImage? {
        let (bytes, response) = try await session.bytes(from: url, delegate: ArtworkRedirects())
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse,
              response.statusCode == 200,
              response.expectedContentLength <= Self.byteLimit,
              response.mimeType?.hasPrefix("image/") == true else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < Self.byteLimit else { return nil }
            data.append(byte)
        }
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(width), (1...8192).contains(height),
              width * height <= 24_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 1280
        ] as CFDictionary)
    }

    nonisolated static func allows(_ url: URL) -> Bool {
        url.absoluteString.utf8.count <= 2048 &&
            url.scheme?.lowercased() == "https" && url.host() != nil &&
            url.user() == nil && url.password() == nil && url.query() == nil &&
            url.fragment() == nil
    }

    private final class Artwork {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }
}

nonisolated private final class ArtworkRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url, BrowseArtworkLoader.allows(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
