nonisolated enum ShowRSSEpisodeMatcher {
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
