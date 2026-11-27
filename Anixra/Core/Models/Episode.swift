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
        type = try c.decode(Dubber.self, forKey: .type)
        name = c.decodeLossyString(forKey: .name)
        episodesCount = c.decodeLossyInt(forKey: .episodesCount)
        quality = c.decodeLossyInt(forKey: .quality)
        isDownloadDisabled = try? c.decodeIfPresent(Bool.self, forKey: .isDownloadDisabled)
        downloadSpeedLimit = try? c.decodeIfPresent(Int.self, forKey: .downloadSpeedLimit)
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
}
struct SourcesResponse: Codable, Sendable { var code: Int; var sources: [VideoSource] }
struct EpisodesResponse: Codable, Sendable { var code: Int; var episodes: [Episode] }
struct EpisodeTargetResponse: Codable, Sendable { var code: Int; var episode: Episode? }
struct DubberListResponse: Codable, Sendable { var code: Int; var types: [Dubber] }
