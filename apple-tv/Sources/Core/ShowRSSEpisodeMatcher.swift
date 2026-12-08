import Foundation

nonisolated enum ShowRSSEpisodeMatcher {
    struct Number: Equatable, Sendable {
        let season: Int
        let episode: Int
    }

    /// The caller supplies the complete file window. Ambiguity stays in the picker.
    static func playbackFile(in files: [TorrentMetadataSnapshot.File], episode: Number?) -> Int? {
        let videos = files.filter { file in
            guard !file.padding, file.bytes > 0 else { return false }
            let path = file.path.lowercased()
            let ext = (path as NSString).pathExtension
            return ["mp4", "m4v", "mkv", "mov", "webm", "avi", "ts"].contains(ext)
                && !path.contains(/(?:^|[^a-z0-9])(?:samples?|extras?|trailers?|bonus)(?:$|[^a-z0-9])/)
        }
        guard let episode else { return videos.count == 1 ? videos.first?.index : nil }
        let labelled = videos.map { file in
            let name = (file.path as NSString).lastPathComponent.lowercased()
            let tokens = name.matches(of: /(?:s([0-9]{1,3})e|([0-9]{1,3})x)([0-9]{1,4})/)
            let hasRange = name.contains(/(?:s[0-9]{1,3}e|[0-9]{1,3}x)[0-9]{1,4}(?:e[0-9]|[-+](?:e?[0-9]))/)
            let exact = !hasRange && tokens.count == 1 && tokens.first.map {
                Int($0.1 ?? $0.2 ?? "") == episode.season && Int($0.3) == episode.episode
            } == true
            return (file, exact, tokens.isEmpty)
        }
        let exact = labelled.filter { $0.1 }
        if exact.count == 1 { return exact[0].0.index }
        if labelled.count == 1, labelled[0].2 { return labelled[0].0.index }
        return nil
    }

    struct Video: Sendable {
        let id: String
        let season: Int
        let episode: Int
    }

    static func candidates(_ releases: [ShowRSSRelease], externalID: Int, videos: [Video]) -> [String: [ShowRSSRelease]] {
        var candidates: [String: [ShowRSSRelease]] = [:]
        var identities: [String: Set<String>] = [:]
        for release in releases where release.externalID == externalID {
            guard let hint = release.episode else { continue }
            let matches = videos.filter { $0.season == hint.season && $0.episode == hint.number }
            guard matches.count == 1, let video = matches.first else { continue }
            let inserted = identities[release.hash, default: []].insert(video.id).inserted
            if inserted { candidates[video.id, default: []].append(release) }
        }
        return candidates.mapValues { releases in releases.filter { identities[$0.hash]?.count == 1 } }
            .filter { !$0.value.isEmpty }
    }
}
