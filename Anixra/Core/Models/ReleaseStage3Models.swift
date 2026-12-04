import Foundation

struct ReleaseStreamingPlatform: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String
    var icon: String?
    var url: String

    var iconURL: URL? { icon.flatMap(URL.init(string:)) }
    var targetURL: URL? { URL(string: url) }

    enum CodingKeys: String, CodingKey {
        case id, name, icon, url
    }

    init(id: Int = 0, name: String = "", icon: String? = nil, url: String = "") {
        self.id = id
        self.name = name
        self.icon = icon
        self.url = url
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
        icon = try? c.decodeIfPresent(String.self, forKey: .icon)
        url = c.decodeLossyString(forKey: .url)
    }
}

struct ReleaseVideosResponse: Decodable, Sendable {
    var code: Int = 0
    var streamingPlatforms: [ReleaseStreamingPlatform] = []
    var lastVideos: [ProfileVideo] = []

    enum CodingKeys: String, CodingKey {
        case code
        case streamingPlatforms = "streaming_platforms"
        case lastVideos = "last_videos"
    }

    init(code: Int = 0, streamingPlatforms: [ReleaseStreamingPlatform] = [], lastVideos: [ProfileVideo] = []) {
        self.code = code
        self.streamingPlatforms = streamingPlatforms
        self.lastVideos = lastVideos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        streamingPlatforms = c.decodeDefault([ReleaseStreamingPlatform].self, forKey: .streamingPlatforms, default: [])
        lastVideos = c.decodeDefault([ProfileVideo].self, forKey: .lastVideos, default: [])
    }
}

/// Jackson serializes `CommentAddRequest` getters without `@JsonProperty`,
/// so keys are camelCase (`parentCommentId`, `replyToProfileId`, `message`, `spoiler`).
struct CommentAddRequest: Encodable, Sendable {
    var parentCommentId: Int?
    var replyToProfileId: Int?
    var message: String
    var spoiler: Bool
}

struct CommentEditRequest: Encodable, Sendable {
    var message: String
    var spoiler: Bool
}

struct CommentAddResponse: Decodable, Sendable {
    var code: Int = 0
    var comment: ReleaseComment?

    enum CodingKeys: String, CodingKey { case code, comment }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        comment = try? c.decodeIfPresent(ReleaseComment.self, forKey: .comment)
    }
}

struct ReleaseCommentReportRequest: Encodable, Sendable {
    var entityId: Int
    var message: String
    var reason: Int

    enum CodingKeys: String, CodingKey {
        case entityId = "entity_id"
        case message, reason
    }
}
