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

    var qualityBadge: String? { Episode.qualityBadgeLabel(for: quality) }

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

    var qualityBadge: String? { Episode.qualityBadgeLabel(for: quality) }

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
    var segments: [String: EpisodeSegment]? = nil

    var qualityBadge: String? { Self.qualityBadgeLabel(for: quality) }

    /// Matches APK 11.3 `QualityBadge.java`: 1 = 1080p, 2 = 2K, 3 = 4K.
    nonisolated static func qualityBadgeLabel(for quality: Int) -> String? {
        switch quality {
        case 1: "1080p"
        case 2: "2K"
        case 3: "4K"
        default: nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case releaseId, sourceId, position, name, url, iframe, addedDate, quality
        case snakeReleaseId = "release_id"
        case snakeSourceId = "source_id"
        case snakeAddedDate = "added_date"
        case playbackPosition = "playback_position"
        case isFiller = "is_filler"
        case isWatched = "is_watched"
        case segments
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
        segments = try? c.decodeIfPresent([String: EpisodeSegment].self, forKey: .segments)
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
        try c.encodeIfPresent(segments, forKey: .segments)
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
        isWatched: Bool = false,
        segments: [String: EpisodeSegment]? = nil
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
        self.segments = segments
    }
}

/// Episode timecode segment from Anixart 11.3 (`Episode.segments`).
struct EpisodeSegment: Codable, Sendable, Hashable {
    var start: Int
    var end: Int
    var title: String?
    var isSkippable: Bool
    var color: String?
    var autoSkip: String?

    enum CodingKeys: String, CodingKey {
        case start, end, title, color
        case isSkippable = "is_skippable"
        case autoSkip = "auto_skip"
    }

    init(
        start: Int = 0,
        end: Int = 0,
        title: String? = nil,
        isSkippable: Bool = true,
        color: String? = nil,
        autoSkip: String? = nil
    ) {
        self.start = start
        self.end = end
        self.title = title
        self.isSkippable = isSkippable
        self.color = color
        self.autoSkip = autoSkip
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.decodeLossyInt(forKey: .start)
        end = c.decodeLossyInt(forKey: .end)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        isSkippable = c.decodeDefault(Bool.self, forKey: .isSkippable, default: true)
        color = try? c.decodeIfPresent(String.self, forKey: .color)
        autoSkip = try? c.decodeIfPresent(String.self, forKey: .autoSkip)
    }
}

/// Sprite-sheet storyboard metadata from `GET episode/storyboard/{releaseId}/{sourceId}/{position}`.
struct EpisodeStoryboard: Codable, Sendable, Hashable {
    static let indexPlaceholder = "{index}"

    var url: String
    var firstIndex: Int
    var indexDigits: Int
    var intervalMs: Int
    var columns: Int
    var rows: Int

    enum CodingKeys: String, CodingKey {
        case url, columns, rows
        case firstIndex = "first_index"
        case indexDigits = "index_digits"
        case intervalMs = "interval_ms"
    }

    init(
        url: String = "",
        firstIndex: Int = 0,
        indexDigits: Int = 0,
        intervalMs: Int = 0,
        columns: Int = 0,
        rows: Int = 0
    ) {
        self.url = url
        self.firstIndex = firstIndex
        self.indexDigits = indexDigits
        self.intervalMs = intervalMs
        self.columns = columns
        self.rows = rows
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.decodeLossyString(forKey: .url)
        firstIndex = c.decodeLossyInt(forKey: .firstIndex)
        indexDigits = c.decodeLossyInt(forKey: .indexDigits)
        intervalMs = c.decodeLossyInt(forKey: .intervalMs)
        columns = c.decodeLossyInt(forKey: .columns)
        rows = c.decodeLossyInt(forKey: .rows)
    }

    var hasFrames: Bool {
        url.contains(Self.indexPlaceholder)
            && indexDigits >= 0
            && intervalMs > 0
            && columns > 0
            && rows > 0
    }

    var framesPerSheet: Int {
        max(1, columns * rows)
    }

    func lastFrame(durationMs: Int) -> Int {
        guard durationMs > 0, intervalMs > 0 else { return Int.max }
        return max(0, (durationMs - intervalMs / 2) / intervalMs)
    }

    func frameAt(positionMs: Int, durationMs: Int) -> Int {
        guard intervalMs > 0 else { return 0 }
        let raw = max(0, positionMs) / intervalMs
        return min(raw, lastFrame(durationMs: durationMs))
    }

    func sheetURL(number: Int) -> URL? {
        guard hasFrames else { return nil }
        let rawIndex = String(firstIndex + number)
        let padded = rawIndex.count < indexDigits
            ? String(repeating: "0", count: indexDigits - rawIndex.count) + rawIndex
            : rawIndex
        let resolved = url.replacingOccurrences(of: Self.indexPlaceholder, with: padded)
        return URL(string: resolved)
    }

    func cropRect(forFrame frame: Int, sheetSize: CGSize) -> CGRect {
        guard columns > 0, rows > 0, sheetSize.width > 0, sheetSize.height > 0 else {
            return CGRect(origin: .zero, size: sheetSize)
        }
        let inSheet = max(0, frame) % framesPerSheet
        let cellW = sheetSize.width / CGFloat(columns)
        let cellH = sheetSize.height / CGFloat(rows)
        let col = inSheet % columns
        let row = inSheet / columns
        let x = CGFloat(col) * cellW + 1
        let y = CGFloat(row) * cellH + 1
        let w = max(1, cellW - 2)
        let h = max(1, cellH - 2)
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

struct EpisodeStoryboardResponse: Decodable, Sendable {
    var code: Int
    var storyboard: EpisodeStoryboard?

    enum CodingKeys: String, CodingKey { case code, storyboard }

    init(code: Int = 0, storyboard: EpisodeStoryboard? = nil) {
        self.code = code
        self.storyboard = storyboard
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        storyboard = try? c.decodeIfPresent(EpisodeStoryboard.self, forKey: .storyboard)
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
