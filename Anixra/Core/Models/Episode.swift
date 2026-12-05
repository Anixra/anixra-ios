import Foundation

struct Dubber: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var name: String
    var icon: String?
    var workers: String?
    var isSub: Bool
    var channelId: Int?
    var episodesCount: Int
    var viewCount: Int
    var pinned: Bool
    var quality: Int

    enum CodingKeys: String, CodingKey {
        case id, name, icon, workers, pinned, quality
        case isSub = "is_sub"
        case channelId = "channel_id"
        case episodesCount = "episodes_count"
        case viewCount = "view_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
        icon = try? c.decodeIfPresent(String.self, forKey: .icon)
        workers = try? c.decodeIfPresent(String.self, forKey: .workers)
        isSub = c.decodeDefault(Bool.self, forKey: .isSub, default: false)
        channelId = try? c.decodeIfPresent(Int.self, forKey: .channelId)
        episodesCount = c.decodeLossyInt(forKey: .episodesCount)
        viewCount = c.decodeLossyInt(forKey: .viewCount)
        pinned = c.decodeDefault(Bool.self, forKey: .pinned, default: false)
        quality = c.decodeLossyInt(forKey: .quality)
    }

    /// Rebuilds a dubber from the downloads index: an offline episode must open
    /// in the same player without asking the network who voiced it.
    init(
        id: Int,
        name: String,
        icon: String? = nil,
        workers: String? = nil,
        isSub: Bool = false,
        channelId: Int? = nil,
        episodesCount: Int = 0,
        viewCount: Int = 0,
        pinned: Bool = false,
        quality: Int = 0
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.workers = workers
        self.isSub = isSub
        self.channelId = channelId
        self.episodesCount = episodesCount
        self.viewCount = viewCount
        self.pinned = pinned
        self.quality = quality
    }
}

struct VideoSource: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var type: Dubber
    var name: String
    var episodesCount: Int
    var quality: Int
    var isDownloadDisabled: Bool?
    var downloadSpeedLimit: Int?

    enum CodingKeys: String, CodingKey {
        case id, type, name, quality
        case episodesCount = "episodes_count"
        case isDownloadDisabled = "is_download_disabled"
        case downloadSpeedLimit = "download_speed_limit"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        if let decodedDubber = try? c.decode(Dubber.self, forKey: .type) {
            type = decodedDubber
        } else if let refID = try? c.decode(Int.self, forKey: .type) {
            // Jackson @JsonIdentityInfo serializes repeated Dubber references as an integer `@id`.
            type = Dubber(id: refID, name: "")
        } else {
            type = Dubber(id: 0, name: "")
        }
        name = c.decodeLossyString(forKey: .name)
        episodesCount = c.decodeLossyInt(forKey: .episodesCount)
        quality = c.decodeLossyInt(forKey: .quality)
        isDownloadDisabled = try? c.decodeIfPresent(Bool.self, forKey: .isDownloadDisabled)
        downloadSpeedLimit = try? c.decodeIfPresent(Int.self, forKey: .downloadSpeedLimit)
    }

    init(
        id: Int,
        type: Dubber,
        name: String,
        episodesCount: Int = 0,
        quality: Int = 0,
        isDownloadDisabled: Bool? = nil,
        downloadSpeedLimit: Int? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.episodesCount = episodesCount
        self.quality = quality
        self.isDownloadDisabled = isDownloadDisabled
        self.downloadSpeedLimit = downloadSpeedLimit
    }
}

struct Episode: Codable, Sendable, Hashable, Identifiable {
    var id: String { "\(releaseId)/\(sourceId)/\(position)" }
    var releaseId: Int
    var sourceId: Int
    var position: Int
    var name: String
    var url: String
    var iframe: Bool
    var addedDate: Int
    var quality: Int
    var playbackPosition: Int?
    var isFiller: Bool
    var isWatched: Bool

    enum CodingKeys: String, CodingKey {
        case releaseId, sourceId, position, name, url, iframe, addedDate, quality
        case snakeReleaseId = "release_id"
        case snakeSourceId = "source_id"
        case snakeAddedDate = "added_date"
        case playbackPosition = "playback_position"
        case isFiller = "is_filler"
        case isWatched = "is_watched"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let camelRelease = c.decodeLossyInt(forKey: .releaseId, default: -1)
        releaseId = camelRelease >= 0 ? camelRelease : c.decodeLossyInt(forKey: .snakeReleaseId)
        let camelSource = c.decodeLossyInt(forKey: .sourceId, default: -1)
        sourceId = camelSource >= 0 ? camelSource : c.decodeLossyInt(forKey: .snakeSourceId)
        position = c.decodeLossyInt(forKey: .position)
        name = c.decodeLossyString(forKey: .name)
        url = c.decodeLossyString(forKey: .url)
        iframe = c.decodeDefault(Bool.self, forKey: .iframe, default: true)
        let camelDate = c.decodeLossyInt(forKey: .addedDate, default: -1)
        addedDate = camelDate >= 0 ? camelDate : c.decodeLossyInt(forKey: .snakeAddedDate)
        quality = c.decodeLossyInt(forKey: .quality)
        playbackPosition = try? c.decodeIfPresent(Int.self, forKey: .playbackPosition)
        isFiller = c.decodeDefault(Bool.self, forKey: .isFiller, default: false)
        isWatched = c.decodeDefault(Bool.self, forKey: .isWatched, default: false)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(releaseId, forKey: .snakeReleaseId)
        try c.encode(sourceId, forKey: .snakeSourceId)
        try c.encode(position, forKey: .position)
        try c.encode(name, forKey: .name)
        try c.encode(url, forKey: .url)
        try c.encode(iframe, forKey: .iframe)
        try c.encode(addedDate, forKey: .snakeAddedDate)
        try c.encode(quality, forKey: .quality)
        try c.encodeIfPresent(playbackPosition, forKey: .playbackPosition)
        try c.encode(isFiller, forKey: .isFiller)
        try c.encode(isWatched, forKey: .isWatched)
    }

    init(
        releaseId: Int,
        sourceId: Int,
        position: Int,
        name: String,
        url: String = "",
        iframe: Bool = false,
        addedDate: Int = 0,
        quality: Int = 0,
        playbackPosition: Int? = nil,
        isFiller: Bool = false,
        isWatched: Bool = false
    ) {
        self.releaseId = releaseId
        self.sourceId = sourceId
        self.position = position
        self.name = name
        self.url = url
        self.iframe = iframe
        self.addedDate = addedDate
        self.quality = quality
        self.playbackPosition = playbackPosition
        self.isFiller = isFiller
        self.isWatched = isWatched
    }
}
struct SourcesResponse: Codable, Sendable {
    var code: Int
    var sources: [VideoSource]

    enum CodingKeys: String, CodingKey { case code, sources }

    init(code: Int = 0, sources: [VideoSource] = []) {
        self.code = code
        self.sources = sources
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        var decoded = c.decodeLossyArray(VideoSource.self, forKey: .sources)
        // Hydrate Jackson `@JsonIdentityInfo` integer back-references with the first full Dubber.
        if let canonicalDubber = decoded.first(where: { !$0.type.name.isEmpty })?.type {
            for idx in decoded.indices where decoded[idx].type.name.isEmpty {
                decoded[idx].type = canonicalDubber
            }
        }
        sources = decoded
    }
}
struct EpisodesResponse: Codable, Sendable { var code: Int; var episodes: [Episode] }
/// `GET episode/target/{release}/{source}/{position}`. With `?download=true`
/// the same path answers the download variant: `download_speed_limit` appears
/// and the code carries the verdict — 2 means the account may not download,
/// 3 means the provider may not be downloaded (APK `EpisodeTargetResponse`).
struct EpisodeTargetResponse: Codable, Sendable {
    static let downloadRestrictedCode = 2
    static let downloadSourceRestrictedCode = 3

    var code: Int
    var episode: Episode?
    var downloadSpeedLimit: Int64

    enum CodingKeys: String, CodingKey {
        case code, episode
        case downloadSpeedLimit = "download_speed_limit"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        episode = try? c.decodeIfPresent(Episode.self, forKey: .episode)
        downloadSpeedLimit = (try? c.decodeIfPresent(Int64.self, forKey: .downloadSpeedLimit)) ?? 0
    }

    init(code: Int = 0, episode: Episode? = nil, downloadSpeedLimit: Int64 = 0) {
        self.code = code
        self.episode = episode
        self.downloadSpeedLimit = downloadSpeedLimit
    }
}
struct DubberListResponse: Codable, Sendable { var code: Int; var types: [Dubber] }
