import SwiftUI

struct BrowseArtwork: View {
    let url: URL?
    let width: CGFloat
    let height: CGFloat
    let symbol: String

    private var imageURL: URL? {
        guard let url, url.absoluteString.utf8.count <= 2048,
              url.scheme?.lowercased() == "https", url.host() != nil,
              url.user() == nil, url.password() == nil, url.query() == nil,
              url.fragment() == nil else { return nil }
        return url
    }

    var body: some View {
        AsyncImage(url: imageURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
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

struct EpisodeCard: View {
    let video: CoreSnapshot.Video
    let title: String
    let availability: String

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
    }
}
