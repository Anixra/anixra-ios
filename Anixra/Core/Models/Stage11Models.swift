import Foundation

// MARK: - Episode Watched Sync (GET /episode/watched)

struct EpisodeWatchedResponse: Decodable, Sendable, Equatable {
    struct WatchedSource: Decodable, Sendable, Hashable {
        var releaseId: Int
        var sourceId: Int
        var positions: [Int]

        enum CodingKeys: String, CodingKey {
            case releaseId = "release_id"
            case sourceId = "source_id"
            case positions
        }

        init(releaseId: Int = 0, sourceId: Int = 0, positions: [Int] = []) {
            self.releaseId = releaseId
            self.sourceId = sourceId
            self.positions = positions
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            releaseId = c.decodeLossyInt(forKey: .releaseId)
            sourceId = c.decodeLossyInt(forKey: .sourceId)
            positions = c.decodeLossyArray(Int.self, forKey: .positions)
        }
    }

    var code: Int = 0
    var sources: [WatchedSource] = []

    enum CodingKeys: String, CodingKey { case code, sources }

    init(code: Int = 0, sources: [WatchedSource] = []) {
        self.code = code
        self.sources = sources
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        sources = c.decodeLossyArray(WatchedSource.self, forKey: .sources)
    }
}

// MARK: - Episode Update History (GET /episode/updates/{releaseId}/{page})

struct EpisodeUpdateItem: Decodable, Sendable, Identifiable, Hashable {
    var lastEpisodeUpdateDate: Int
    var lastEpisodeUpdateName: String
    var lastEpisodeSourceUpdateId: Int
    var lastEpisodeSourceUpdateName: String
    var lastEpisodeTypeUpdateId: Int
    var lastEpisodeTypeUpdateName: String

    var id: String {
        "\(lastEpisodeUpdateDate)-\(lastEpisodeSourceUpdateId)-\(lastEpisodeTypeUpdateId)-\(lastEpisodeUpdateName)"
    }

    enum CodingKeys: String, CodingKey {
        case lastEpisodeUpdateDate = "last_episode_update_date"
        case lastEpisodeUpdateName = "last_episode_update_name"
        case lastEpisodeSourceUpdateId = "last_episode_source_update_id"
        case lastEpisodeSourceUpdateName = "last_episode_source_update_name"
        case lastEpisodeTypeUpdateId = "last_episode_type_update_id"
        case lastEpisodeTypeUpdateNameCamel = "lastEpisodeTypeUpdateName"
        case lastEpisodeTypeUpdateNameSnake = "last_episode_type_update_name"
    }

    init(
        lastEpisodeUpdateDate: Int = 0,
        lastEpisodeUpdateName: String = "",
        lastEpisodeSourceUpdateId: Int = 0,
        lastEpisodeSourceUpdateName: String = "",
        lastEpisodeTypeUpdateId: Int = 0,
        lastEpisodeTypeUpdateName: String = ""
    ) {
        self.lastEpisodeUpdateDate = lastEpisodeUpdateDate
        self.lastEpisodeUpdateName = lastEpisodeUpdateName
        self.lastEpisodeSourceUpdateId = lastEpisodeSourceUpdateId
        self.lastEpisodeSourceUpdateName = lastEpisodeSourceUpdateName
        self.lastEpisodeTypeUpdateId = lastEpisodeTypeUpdateId
        self.lastEpisodeTypeUpdateName = lastEpisodeTypeUpdateName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastEpisodeUpdateDate = c.decodeLossyInt(forKey: .lastEpisodeUpdateDate)
        lastEpisodeUpdateName = c.decodeLossyString(forKey: .lastEpisodeUpdateName)
        lastEpisodeSourceUpdateId = c.decodeLossyInt(forKey: .lastEpisodeSourceUpdateId)
        lastEpisodeSourceUpdateName = c.decodeLossyString(forKey: .lastEpisodeSourceUpdateName)
        lastEpisodeTypeUpdateId = c.decodeLossyInt(forKey: .lastEpisodeTypeUpdateId)
        // APK EpisodeUpdate.java:35 uses camelCase `@JsonProperty("lastEpisodeTypeUpdateName")`.
        let camel = c.decodeLossyString(forKey: .lastEpisodeTypeUpdateNameCamel)
        let snake = c.decodeLossyString(forKey: .lastEpisodeTypeUpdateNameSnake)
        lastEpisodeTypeUpdateName = !camel.isEmpty ? camel : snake
    }
}

// MARK: - Voiceover Studio Channel Widget (GET /type/{typeId}/channel)

struct TypeChannelResponse: Decodable, Sendable, Hashable {
    var code: Int = 0
    var channel: FeedChannelCompact?
    var articles: [CommunityArticle] = []
    var isHiddenByUser: Bool = false
    var areWidgetsHiddenGlobally: Bool = false
    var isWidgetEligible: Bool = false

    var shouldDisplayWidget: Bool {
        channel != nil && isWidgetEligible && !isHiddenByUser && !areWidgetsHiddenGlobally
    }

    enum CodingKeys: String, CodingKey {
        case code, channel, articles
        case isHiddenByUser = "is_hidden_by_user"
        case areWidgetsHiddenGlobally = "are_widgets_hidden_globally"
        case isWidgetEligible = "is_widget_eligible"
    }

    init(
        code: Int = 0,
        channel: FeedChannelCompact? = nil,
        articles: [CommunityArticle] = [],
        isHiddenByUser: Bool = false,
        areWidgetsHiddenGlobally: Bool = false,
        isWidgetEligible: Bool = false
    ) {
        self.code = code
        self.channel = channel
        self.articles = articles
        self.isHiddenByUser = isHiddenByUser
        self.areWidgetsHiddenGlobally = areWidgetsHiddenGlobally
        self.isWidgetEligible = isWidgetEligible
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        channel = try? c.decodeIfPresent(FeedChannelCompact.self, forKey: .channel)
        articles = c.decodeLossyArray(CommunityArticle.self, forKey: .articles)
        isHiddenByUser = c.decodeDefault(Bool.self, forKey: .isHiddenByUser, default: false)
        areWidgetsHiddenGlobally = c.decodeDefault(Bool.self, forKey: .areWidgetsHiddenGlobally, default: false)
        isWidgetEligible = c.decodeDefault(Bool.self, forKey: .isWidgetEligible, default: false)
    }
}
