import Foundation

/// What one episode resolves to: direct streams AVPlayer can play, or the URL
/// of a provider that only offers an embedded web player.
struct PlaybackStreamSet: Sendable {
    var direct: [VideoStream]
    var webURL: URL?
    var providerName: String?
    var isIframe: Bool = true
}

enum PlayerLoadError: LocalizedError, Sendable {
    case noDubbers
    case noSources
    case noEpisodes
    case noStreams
    case webOnly(provider: String, url: URL?, isIframe: Bool = true)
    case episodeUnavailable(position: Int, dubber: String)

    var errorDescription: String? {
        switch self {
        case .noDubbers:
            "Для этого релиза нет доступных озвучек"
        case .noSources:
            "У этой озвучки нет видеоисточников"
        case .noEpisodes:
            "Источник пока не отдал ни одной серии"
        case .noStreams:
            "Для этой серии нет доступных потоков"
        case .webOnly(let provider, _, _):
            "\(provider) отдаёт только веб-плеер."
        case .episodeUnavailable(let position, let dubber):
            "У озвучки «\(dubber)» нет серии \(position). Выберите другую озвучку или серию."
        }
    }
}

protocol PlaybackResolving: Sendable {
    func dubbers(releaseId: Int) async throws -> [Dubber]
    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource]
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode]
    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet
}

/// Reuses the existing API client and extractor resolver. Every network step
/// has a hard deadline, so a silent server can never leave the player spinning.
struct PlaybackResolver: PlaybackResolving {
    static let requestTimeout: Double = 30

    private let api: any PlaybackAPI
    private let extractor: any StreamResolving

    init(api: any PlaybackAPI, extractor: any StreamResolving = VideoExtractorResolver()) {
        self.api = api
        self.extractor = extractor
    }

    func dubbers(releaseId: Int) async throws -> [Dubber] {
        let api = self.api
        return try await withTimeout(seconds: Self.requestTimeout) {
            try await api.episodeTypes(releaseId: releaseId)
        }
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        let api = self.api
        return try await withTimeout(seconds: Self.requestTimeout) {
            try await api.episodeSources(releaseId: releaseId, typeId: typeId)
        }
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        let api = self.api
        return try await withTimeout(seconds: Self.requestTimeout) {
            try await api.episodes(releaseId: releaseId, typeId: typeId, sourceId: sourceId)
        }
    }

    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        let api = self.api
        let extractor = self.extractor
        // Always ask for a fresh signed target: the URL in the episode list expires.
        let target = try await withTimeout(seconds: Self.requestTimeout) {
            try await api.episodeTarget(
                releaseId: releaseId,
                sourceId: source.id,
                position: episode.position
            )
        }
        let raw = target.url.isEmpty ? episode.url : target.url
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw ExtractorError.invalidLink
        }

        let isIframe = target.url.isEmpty ? episode.iframe : target.iframe
        let resolved = try await withTimeout(seconds: Self.requestTimeout) {
            try await extractor.streams(for: url)
        }
        let direct = resolved.filter { $0.kind != .web }
        if direct.isEmpty {
            return PlaybackStreamSet(
                direct: [],
                webURL: url,
                providerName: VideoProvider.displayName(for: url) ?? "Этот источник",
                isIframe: isIframe
            )
        }
        return PlaybackStreamSet(direct: direct, webURL: nil, providerName: nil, isIframe: isIframe)
    }
}

/// Pure selection rules, so auto-selection is testable without networking.
enum PlaybackSelectionPolicy {
    /// Returns `true` when the dubber is a subtitle track (by server `is_sub`
    /// flag or common subtitle naming such as «Субтитры», «Сабы», «Sub»).
    static func isSubtitle(_ dubber: Dubber) -> Bool {
        if dubber.isSub { return true }
        let lower = dubber.name.lowercased()
        if lower.contains("субтитр") || lower.contains("сабы") { return true }
        let tokens = lower
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return tokens.contains("sub")
            || tokens.contains("subs")
            || tokens.contains("subtitle")
            || tokens.contains("subtitles")
            || tokens.contains("суб")
    }

    static func dubber(in dubbers: [Dubber], preferredID: Int?) -> Dubber? {
        orderedDubbers(dubbers, preferredID: preferredID).first
    }

    /// Orders dubbers for auto-selection and display:
    /// 1. Explicitly preferred dubber (when present for a watched title).
    /// 2. Server-pinned dubber (`pinned == true`).
    /// 3. Voiceovers ALWAYS ahead of subtitles, even when subtitles have more episodes.
    /// 4. Highest `episodesCount` first, then `viewCount`, preserving server order on ties.
    static func orderedDubbers(_ dubbers: [Dubber], preferredID: Int?) -> [Dubber] {
        guard !dubbers.isEmpty else { return [] }
        let scored = dubbers.enumerated().sorted { lhs, rhs in
            let lPreferred = preferredID != nil && lhs.element.id == preferredID
            let rPreferred = preferredID != nil && rhs.element.id == preferredID
            if lPreferred != rPreferred { return lPreferred }

            if lhs.element.pinned != rhs.element.pinned {
                return lhs.element.pinned
            }

            let lSub = isSubtitle(lhs.element)
            let rSub = isSubtitle(rhs.element)
            if lSub != rSub { return !lSub }

            if lhs.element.episodesCount != rhs.element.episodesCount {
                return lhs.element.episodesCount > rhs.element.episodesCount
            }
            if lhs.element.viewCount != rhs.element.viewCount {
                return lhs.element.viewCount > rhs.element.viewCount
            }
            return lhs.offset < rhs.offset
        }
        return scored.map(\.element)
    }

    /// Splits dubbers into two visually distinct groups — voiceovers and
    /// subtitles — each sorted by episode count descending.
    static func partitionedDubbers(_ dubbers: [Dubber]) -> (voiceovers: [Dubber], subtitles: [Dubber]) {
        let ordered = orderedDubbers(dubbers, preferredID: nil)
        var voiceovers: [Dubber] = []
        var subtitles: [Dubber] = []
        for item in ordered {
            if isSubtitle(item) {
                subtitles.append(item)
            } else {
                voiceovers.append(item)
            }
        }
        return (voiceovers, subtitles)
    }

    /// Selects the preferred source when present; otherwise picks the player
    /// with the most episodes (breaking ties with Kodik -> Liberty/AniLibria -> Sibnet -> VK).
    static func source(in sources: [VideoSource], preferredID: Int?) -> VideoSource? {
        orderedSources(sources, preferredID: preferredID).first
    }

    static func orderedSources(_ sources: [VideoSource], preferredID: Int?) -> [VideoSource] {
        guard !sources.isEmpty else { return [] }
        let scored = sources.enumerated().sorted { lhs, rhs in
            let lPreferred = preferredID != nil && lhs.element.id == preferredID
            let rPreferred = preferredID != nil && rhs.element.id == preferredID
            if lPreferred != rPreferred { return lPreferred }

            if lhs.element.episodesCount != rhs.element.episodesCount {
                return lhs.element.episodesCount > rhs.element.episodesCount
            }
            let lRank = sourceProviderTieBreaker(lhs.element)
            let rRank = sourceProviderTieBreaker(rhs.element)
            if lRank != rRank { return lRank < rRank }
            return lhs.offset < rhs.offset
        }
        return scored.map(\.element)
    }

    private static func sourceProviderTieBreaker(_ source: VideoSource) -> Int {
        let name = source.name.lowercased()
        if name.contains("kodik") { return 0 }
        if name.contains("liberty") || name.contains("anilibria") || name.contains("libria") { return 1 }
        if name.contains("sibnet") { return 2 }
        if name.contains("vk") { return 3 }
        return 4
    }

    static func episode(in episodes: [Episode], matching position: Int?) -> Episode? {
        guard let position else { return nil }
        return episodes.first { $0.position == position }
    }

    static func first(in episodes: [Episode]) -> Episode? {
        episodes.min { $0.position < $1.position }
    }

    static func stream(in streams: [VideoStream], preferredQuality: String?) -> VideoStream? {
        if let preferredQuality, let match = streams.first(where: { $0.quality == preferredQuality }) {
            return match
        }
        return streams.first
    }

    static func nextEpisode(after episode: Episode?, in episodes: [Episode]) -> Episode? {
        guard let episode else { return nil }
        let ordered = episodes.sorted { $0.position < $1.position }
        guard let index = ordered.firstIndex(where: { $0.position == episode.position }),
              index + 1 < ordered.count else { return nil }
        return ordered[index + 1]
    }

    static func previousEpisode(before episode: Episode?, in episodes: [Episode]) -> Episode? {
        guard let episode else { return nil }
        let ordered = episodes.sorted { $0.position < $1.position }
        guard let index = ordered.firstIndex(where: { $0.position == episode.position }),
              index > 0 else { return nil }
        return ordered[index - 1]
    }
}
