import Foundation

// MARK: - Custom Collections (CollectionMyApi / CollectionApi)

struct CollectionCreateEditRequest: Encodable, Sendable {
    var title: String
    var description: String
    var isPrivate: Bool
    var releases: [Int]

    enum CodingKeys: String, CodingKey {
        case title, description, releases
        case isPrivate = "is_private"
    }
}

struct CollectionCreateEditResponse: Decodable, Sendable {
    var code: Int = 0
    var collection: ProfileCollection?

    enum CodingKeys: String, CodingKey { case code, collection }

    init(code: Int = 0, collection: ProfileCollection? = nil) {
        self.code = code
        self.collection = collection
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        collection = try? c.decodeIfPresent(ProfileCollection.self, forKey: .collection)
    }
}

struct CollectionHubResponse: Decodable, Sendable {
    var code: Int = 0
    var weekly: [ProfileCollection] = []
    var my: [ProfileCollection] = []
    var myCount: Int = 0
    var recommended: [ProfileCollection] = []

    enum CodingKeys: String, CodingKey {
        case code, weekly, my, recommended
        case myCount = "my_count"
    }

    init(
        code: Int = 0,
        weekly: [ProfileCollection] = [],
        my: [ProfileCollection] = [],
        myCount: Int = 0,
        recommended: [ProfileCollection] = []
    ) {
        self.code = code
        self.weekly = weekly
        self.my = my
        self.myCount = myCount
        self.recommended = recommended
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        weekly = c.decodeDefault([ProfileCollection].self, forKey: .weekly, default: [])
        my = c.decodeDefault([ProfileCollection].self, forKey: .my, default: [])
        myCount = c.decodeLossyInt(forKey: .myCount)
        recommended = c.decodeDefault([ProfileCollection].self, forKey: .recommended, default: [])
    }
}

// MARK: - Reports (ReportApi)

struct ReleaseReportReason: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String

    enum CodingKeys: String, CodingKey { case id, name }

    init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
    }
}

// MARK: - Notification Preferences (NotificationPreferenceApi)

enum NotificationPreferenceToggle: String, CaseIterable, Sendable, Identifiable {
    case episode
    case firstEpisode = "episode/first"
    case relatedRelease = "related/release"
    case reportProcess = "report/process"
    case comment
    case myCollectionComment = "my/collection/comment"
    case article
    case myArticleComment = "my/article/comment"

    var id: String { rawValue }

    var path: String {
        "profile/preference/notification/\(rawValue)/edit"
    }
}

struct NotificationPreferencesResponse: Decodable, Sendable, Equatable {
    var code: Int = 0
    var isEpisodeNotificationsEnabled: Bool = true
    var isFirstEpisodeNotificationEnabled: Bool = true
    var isRelatedReleaseNotificationsEnabled: Bool = true
    var isReportProcessNotificationsEnabled: Bool = true
    var isCommentNotificationsEnabled: Bool = true
    var isMyCollectionCommentNotificationsEnabled: Bool = true
    var isArticleNotificationsEnabled: Bool = true
    var isMyArticleCommentNotificationsEnabled: Bool = true
    var isReleaseTypeNotificationsEnabled: Bool = false

    enum CodingKeys: String, CodingKey {
        case code
        case isEpisodeNotificationsEnabled = "is_episode_notifications_enabled"
        case isFirstEpisodeNotificationEnabled = "is_first_episode_notification_enabled"
        case isRelatedReleaseNotificationsEnabled = "is_related_release_notifications_enabled"
        case isReportProcessNotificationsEnabled = "is_report_process_notifications_enabled"
        case isCommentNotificationsEnabled = "is_comment_notifications_enabled"
        case isMyCollectionCommentNotificationsEnabled = "is_my_collection_comment_notifications_enabled"
        case isArticleNotificationsEnabled = "is_article_notifications_enabled"
        case isMyArticleCommentNotificationsEnabled = "is_my_article_comment_notifications_enabled"
        case isReleaseTypeNotificationsEnabled = "is_release_type_notifications_enabled"
    }

    init(
        code: Int = 0,
        isEpisodeNotificationsEnabled: Bool = true,
        isFirstEpisodeNotificationEnabled: Bool = true,
        isRelatedReleaseNotificationsEnabled: Bool = true,
        isReportProcessNotificationsEnabled: Bool = true,
        isCommentNotificationsEnabled: Bool = true,
        isMyCollectionCommentNotificationsEnabled: Bool = true,
        isArticleNotificationsEnabled: Bool = true,
        isMyArticleCommentNotificationsEnabled: Bool = true,
        isReleaseTypeNotificationsEnabled: Bool = false
    ) {
        self.code = code
        self.isEpisodeNotificationsEnabled = isEpisodeNotificationsEnabled
        self.isFirstEpisodeNotificationEnabled = isFirstEpisodeNotificationEnabled
        self.isRelatedReleaseNotificationsEnabled = isRelatedReleaseNotificationsEnabled
        self.isReportProcessNotificationsEnabled = isReportProcessNotificationsEnabled
        self.isCommentNotificationsEnabled = isCommentNotificationsEnabled
        self.isMyCollectionCommentNotificationsEnabled = isMyCollectionCommentNotificationsEnabled
        self.isArticleNotificationsEnabled = isArticleNotificationsEnabled
        self.isMyArticleCommentNotificationsEnabled = isMyArticleCommentNotificationsEnabled
        self.isReleaseTypeNotificationsEnabled = isReleaseTypeNotificationsEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        isEpisodeNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isEpisodeNotificationsEnabled, default: true)
        isFirstEpisodeNotificationEnabled = c.decodeDefault(Bool.self, forKey: .isFirstEpisodeNotificationEnabled, default: true)
        isRelatedReleaseNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isRelatedReleaseNotificationsEnabled, default: true)
        isReportProcessNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isReportProcessNotificationsEnabled, default: true)
        isCommentNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isCommentNotificationsEnabled, default: true)
        isMyCollectionCommentNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isMyCollectionCommentNotificationsEnabled, default: true)
        isArticleNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isArticleNotificationsEnabled, default: true)
        isMyArticleCommentNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isMyArticleCommentNotificationsEnabled, default: true)
        isReleaseTypeNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isReleaseTypeNotificationsEnabled, default: false)
    }
}

// MARK: - Account Health & Login History (ProfileHealthApi / ProfileApi)

struct ProfileHealthStatusResponse: Decodable, Sendable, Equatable {
    var code: Int = 0
    var lastBanTimestamp: Int = 0
    var lastBanExpires: Int = 0
    var banCount: Int = 0
    var banFor3MonthCount: Int = 0
    var blogSuspensionExpires: Int = 0
    var blogMuteExpires: Int = 0

    enum CodingKeys: String, CodingKey {
        case code
        case lastBanTimestamp = "last_ban_timestamp"
        case lastBanExpires = "last_ban_expires"
        case banCount = "ban_count"
        case banFor3MonthCount = "ban_for_3_month_count"
        case blogSuspensionExpires = "blog_suspension_expires"
        case blogMuteExpires = "blog_mute_expires"
    }

    init(
        code: Int = 0,
        lastBanTimestamp: Int = 0,
        lastBanExpires: Int = 0,
        banCount: Int = 0,
        banFor3MonthCount: Int = 0,
        blogSuspensionExpires: Int = 0,
        blogMuteExpires: Int = 0
    ) {
        self.code = code
        self.lastBanTimestamp = lastBanTimestamp
        self.lastBanExpires = lastBanExpires
        self.banCount = banCount
        self.banFor3MonthCount = banFor3MonthCount
        self.blogSuspensionExpires = blogSuspensionExpires
        self.blogMuteExpires = blogMuteExpires
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        lastBanTimestamp = c.decodeLossyInt(forKey: .lastBanTimestamp)
        lastBanExpires = c.decodeLossyInt(forKey: .lastBanExpires)
        banCount = c.decodeLossyInt(forKey: .banCount)
        banFor3MonthCount = c.decodeLossyInt(forKey: .banFor3MonthCount)
        blogSuspensionExpires = c.decodeLossyInt(forKey: .blogSuspensionExpires)
        blogMuteExpires = c.decodeLossyInt(forKey: .blogMuteExpires)
    }
}

struct ProfileLoginHistoryItem: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var newLogin: String
    var timestamp: Int

    enum CodingKeys: String, CodingKey {
        case id
        case newLogin = "new_login"
        case newLoginCamel = "newLogin"
        case login
        case timestamp
    }

    init(id: Int = 0, newLogin: String = "", timestamp: Int = 0) {
        self.id = id
        self.newLogin = newLogin
        self.timestamp = timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        let snake = c.decodeLossyString(forKey: .newLogin)
        let camel = c.decodeLossyString(forKey: .newLoginCamel)
        let fallback = c.decodeLossyString(forKey: .login)
        newLogin = !snake.isEmpty ? snake : (!camel.isEmpty ? camel : fallback)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
    }
}
