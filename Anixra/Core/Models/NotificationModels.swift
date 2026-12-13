import Foundation

/// One page of notifications. `Page` decodes its content strictly, but a single
/// notification with an unknown `type` or a payload the contract does not cover
/// must not wipe out the whole inbox, so the content is decoded element by
/// element (DOCS_API §19).
struct NotificationPage: Decodable, Sendable {
    var code: Int = 0
    var content: [NotificationEntry]
    var totalCount: Int = 0
    var totalPageCount: Int = 0
    var currentPage: Int = 0

    enum CodingKeys: String, CodingKey {
        case code, content
        case totalCount = "total_count"
        case totalPageCount = "total_page_count"
        case currentPage = "current_page"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        content = c.decodeLossyArray(NotificationEntry.self, forKey: .content)
        totalCount = c.decodeLossyInt(forKey: .totalCount)
        totalPageCount = c.decodeLossyInt(forKey: .totalPageCount)
        currentPage = c.decodeLossyInt(forKey: .currentPage)
    }

    init(
        content: [NotificationEntry] = [],
        totalCount: Int = 0,
        totalPageCount: Int = 0,
        currentPage: Int = 0
    ) {
        self.content = content
        self.totalCount = totalCount
        self.totalPageCount = totalPageCount
        self.currentPage = currentPage
    }
}

/// `GET notification/count` — the number of unread notifications.
struct NotificationCountResponse: Decodable, Sendable {
    var code: Int = 0
    var count: Int = 0

    init(code: Int = 0, count: Int = 0) {
        self.code = code
        self.count = count
    }

    enum CodingKeys: String, CodingKey { case code, count }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        count = c.decodeLossyInt(forKey: .count)
    }
}

/// The nine notification kinds of `ProfileNotificationType` (DOCS_API §19).
enum NotificationKind: String, Sendable, Hashable, CaseIterable {
    case friend
    case episode
    case releaseComment
    case collectionComment
    case myCollection
    case article
    case articleComment
    case myArticle
    case relatedRelease

    /// Exact delete GET endpoint verified against `NotificationApi.java` (lines 42–67).
    func deletePath(id: Int) -> String {
        switch self {
        case .friend: "notification/friend/delete/\(id)"
        case .episode: "notification/episode/delete/\(id)"
        case .releaseComment: "notification/releaseComment/delete/\(id)"
        case .collectionComment: "notification/collectionComment/delete/\(id)"
        case .myCollection: "notification/my/collection/comment/delete/\(id)"
        case .article: "notification/article/delete/\(id)"
        case .articleComment: "notification/articleComment/delete/\(id)"
        case .myArticle: "notification/my/article/comment/delete/\(id)"
        case .relatedRelease: "notification/related/release/delete/\(id)"
        }
    }
}

/// The endpoints of §19. `all` is the polymorphic feed; the rest are the
/// filtered tabs of the official app, and the comments tab merges three of
/// them (`releaseComments`, `collectionComments`, `articleComments`).
enum NotificationEndpoint: String, Sendable, Hashable, CaseIterable {
    case all
    case episodes
    case relatedReleases
    case articles
    case friends
    case releaseComments
    case collectionComments
    case articleComments

    /// Path segment between `notification/` and the page number.
    /// Matches Anixart 11 BETA 3 `NotificationApi.java`.
    var path: String {
        switch self {
        case .relatedReleases: "related/release"
        case .articleComments: "article/comments"
        default: rawValue
        }
    }
}

/// The filter of the inbox screen. Titles are the official app's menu labels.
enum NotificationFilter: String, Sendable, Hashable, CaseIterable, Identifiable {
    case all
    case episodes
    case releases
    case articles
    case friends
    case comments

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Все уведомления"
        case .episodes: "Только эпизоды"
        case .releases: "Только релизы"
        case .articles: "Только записи"
        case .friends: "Только дружба"
        case .comments: "Только ответы"
        }
    }

    var endpoints: [NotificationEndpoint] {
        switch self {
        case .all: [.all]
        case .episodes: [.episodes]
        case .releases: [.relatedReleases]
        case .articles: [.articles]
        case .friends: [.friends]
        case .comments: [.releaseComments, .collectionComments, .articleComments]
        }
    }
}

/// Where a comment notification leads.
enum NotificationCommentTarget: Sendable, Hashable {
    case release(Int)
    case collection(Int)
    case article(NotificationArticleCompact)
}

/// One row of the inbox, decoded from the polymorphic `all` feed and from the
/// per-type feeds. Payloads are the compact objects of DOCS_API §19; a value
/// the contract does not describe (an unknown `type`) is skipped by the page.
struct NotificationEntry: Decodable, Sendable, Hashable, Identifiable {
    enum Payload: Sendable, Hashable {
        /// `by_profile` is the one who sent the request or accepted it.
        case friend(profileID: Int, login: String, avatar: String, accepted: Bool)
        case episode(
            releaseID: Int,
            releaseTitle: String,
            image: String,
            episodeName: String,
            dubber: String,
            source: String
        )
        case relatedRelease(releaseID: Int, title: String, image: String)
        case article(
            id: Int,
            channelID: Int,
            channelTitle: String,
            channelAvatar: String?,
            document: ArticlePayload
        )
        case comment(
            profileID: Int,
            login: String,
            avatar: String,
            message: String,
            isSpoiler: Bool,
            title: String,
            target: NotificationCommentTarget?
        )
    }

    let notificationID: Int
    let timestamp: Date
    var isNew: Bool
    let kind: NotificationKind
    let payload: Payload

    /// Two tables can hand out the same numeric id (a friend notification and
    /// an episode notification are different rows), so identity is kind + id.
    var id: String { "\(kind.rawValue)-\(notificationID)" }

    var isUnread: Bool { isNew }

    enum CodingKeys: String, CodingKey {
        case type, id, timestamp, status, episode, article, release, collection
        case isNew = "is_new"
        case isPushed = "is_pushed"
        case profile, comment, parentComment = "parent_comment"
        case byProfile = "by_profile"
        case collectionComment = "collection_comment"
        case articleComment = "article_comment"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawType = c.decodeLossyString(forKey: .type)
        let resolvedKind: NotificationKind?
        if rawType.isEmpty {
            if c.contains(.episode) {
                resolvedKind = .episode
            } else if c.contains(.release) {
                resolvedKind = .relatedRelease
            } else if c.contains(.article) {
                resolvedKind = .article
            } else if c.contains(.collectionComment) {
                resolvedKind = .myCollection
            } else if c.contains(.articleComment) {
                resolvedKind = .myArticle
            } else if let preview = try? c.decodeIfPresent(NotificationCommentCompact.self, forKey: .comment) {
                if preview.collection != nil {
                    resolvedKind = .collectionComment
                } else if preview.article != nil {
                    resolvedKind = .articleComment
                } else {
                    resolvedKind = .releaseComment
                }
            } else if c.contains(.byProfile) || c.contains(.status) {
                resolvedKind = .friend
            } else {
                resolvedKind = nil
            }
        } else {
            resolvedKind = NotificationKind(rawValue: rawType)
        }
        guard let kind = resolvedKind else {
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: c,
                debugDescription: "Unknown notification type \(rawType)"
            )
        }
        self.kind = kind
        notificationID = c.decodeLossyInt(forKey: .id)
        timestamp = Date(timeIntervalSince1970: TimeInterval(c.decodeLossyInt(forKey: .timestamp)))
        isNew = c.decodeDefault(Bool.self, forKey: .isNew, default: false)

        switch kind {
        case .friend:
            let by = (try? c.decodeIfPresent(NotificationProfileSlim.self, forKey: .byProfile))
                ?? (try? c.decodeIfPresent(NotificationProfileSlim.self, forKey: .profile))
            guard let by else { throw Self.missing(.byProfile) }
            payload = .friend(
                profileID: by.id,
                login: by.login,
                avatar: by.avatar,
                accepted: c.decodeLossyString(forKey: .status) == "ACCEPT"
            )

        case .episode:
            guard let episode = try? c.decodeIfPresent(NotificationEpisodeCompact.self, forKey: .episode) else {
                throw Self.missing(.episode)
            }
            payload = .episode(
                releaseID: episode.release.id,
                releaseTitle: episode.release.title,
                image: episode.release.image,
                episodeName: episode.name,
                dubber: episode.source.type.name,
                source: episode.source.name
            )

        case .relatedRelease:
            guard let release = try? c.decodeIfPresent(NotificationReleaseCompact.self, forKey: .release) else {
                throw Self.missing(.release)
            }
            payload = .relatedRelease(releaseID: release.id, title: release.title, image: release.image)

        case .article:
            guard let article = try? c.decodeIfPresent(NotificationArticleCompact.self, forKey: .article) else {
                throw Self.missing(.article)
            }
            payload = .article(
                id: article.id,
                channelID: article.channel.id,
                channelTitle: article.channel.title,
                channelAvatar: article.channel.avatar,
                document: article.payload
            )

        case .releaseComment, .collectionComment, .articleComment, .myCollection, .myArticle:
            let key: CodingKeys = switch kind {
            case .myCollection: .collectionComment
            case .myArticle: .articleComment
            default: .comment
            }
            guard let comment = try? c.decodeIfPresent(NotificationCommentCompact.self, forKey: key) else {
                throw Self.missing(key)
            }
            let target: NotificationCommentTarget?
            switch kind {
            case .releaseComment:
                target = comment.release.map { NotificationCommentTarget.release($0.id) }
                    ?? Self.idTarget(comment.embeddableID, NotificationCommentTarget.release)
            case .collectionComment, .myCollection:
                target = comment.collection.map { NotificationCommentTarget.collection($0.id) }
                    ?? Self.idTarget(comment.embeddableID, NotificationCommentTarget.collection)
            case .articleComment, .myArticle:
                target = comment.article.map { NotificationCommentTarget.article($0) }
            default:
                target = nil
            }
            payload = .comment(
                profileID: comment.profile.id,
                login: comment.profile.login,
                avatar: comment.profile.avatar,
                message: comment.message,
                isSpoiler: comment.isSpoiler,
                title: comment.embeddableTitle,
                target: target
            )
        }
    }

    private static func missing(_ key: CodingKeys) -> DecodingError {
        DecodingError.keyNotFound(key, DecodingError.Context(
            codingPath: [],
            debugDescription: "Notification payload \(key.stringValue) is absent"
        ))
    }

    private static func idTarget(_ id: Int, _ make: (Int) -> NotificationCommentTarget) -> NotificationCommentTarget? {
        id > 0 ? make(id) : nil
    }

    init(
        notificationID: Int,
        timestamp: Date,
        isNew: Bool = false,
        kind: NotificationKind,
        payload: Payload
    ) {
        self.notificationID = notificationID
        self.timestamp = timestamp
        self.isNew = isNew
        self.kind = kind
        self.payload = payload
    }
}

/// `ProfileSlim` of a notification.
struct NotificationProfileSlim: Decodable, Sendable, Hashable {
    var id: Int = 0
    var login: String = ""
    var avatar: String = ""

    enum CodingKeys: String, CodingKey { case id, login, avatar }

    init() {}

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(Int.self) {
            id = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
    }
}

/// `ReleaseCompact` of a notification. `relatedRelease` may carry either the
/// object or a bare id (`EntityReference`), so both forms decode.
struct NotificationReleaseCompact: Decodable, Sendable, Hashable, Identifiable {
    var id: Int = 0
    var title: String = ""
    var image: String = ""

    enum CodingKeys: String, CodingKey {
        case id, image
        case title = "title_ru"
    }

    init() {}

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(Int.self) {
            id = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        image = c.decodeLossyString(forKey: .image)
    }
}

struct NotificationEpisodeCompact: Decodable, Sendable, Hashable {
    var name: String = ""
    var release = NotificationReleaseCompact()
    var source = NotificationSourceCompact()

    enum CodingKeys: String, CodingKey { case name, release, source }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.decodeLossyString(forKey: .name)
        release = (try? c.decodeIfPresent(NotificationReleaseCompact.self, forKey: .release)) ?? NotificationReleaseCompact()
        source = (try? c.decodeIfPresent(NotificationSourceCompact.self, forKey: .source)) ?? NotificationSourceCompact()
    }
}

struct NotificationSourceCompact: Decodable, Sendable, Hashable {
    var name: String = ""
    var type = NotificationDubberCompact()

    enum CodingKeys: String, CodingKey { case name, type }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.decodeLossyString(forKey: .name)
        type = (try? c.decodeIfPresent(NotificationDubberCompact.self, forKey: .type)) ?? NotificationDubberCompact()
    }
}

struct NotificationDubberCompact: Decodable, Sendable, Hashable {
    var name: String = ""

    enum CodingKeys: String, CodingKey { case name }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.decodeLossyString(forKey: .name)
    }
}

struct NotificationCollectionCompact: Decodable, Sendable, Hashable, Identifiable {
    var id: Int = 0
    var title: String = ""

    enum CodingKeys: String, CodingKey { case id, title }

    init() {}

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(Int.self) {
            id = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
    }
}

/// `ArticleCompact` of a notification: enough to open the article sheet.
struct NotificationArticleCompact: Decodable, Sendable, Hashable, Identifiable {
    var id: Int = 0
    var channel = NotificationChannelCompact()
    var payload = ArticlePayload()

    enum CodingKeys: String, CodingKey { case id, channel, payload }

    init() {}

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(Int.self) {
            id = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        channel = (try? c.decodeIfPresent(NotificationChannelCompact.self, forKey: .channel)) ?? NotificationChannelCompact()
        payload = (try? c.decodeIfPresent(ArticlePayload.self, forKey: .payload)) ?? ArticlePayload()
    }
}

struct NotificationChannelCompact: Decodable, Sendable, Hashable {
    var id: Int = 0
    var title: String = ""
    var avatar: String?

    enum CodingKeys: String, CodingKey { case id, title, avatar }

    init() {}

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let value = try? single.decode(Int.self) {
            id = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
    }
}

/// `ReleaseCommentCompact` / `CollectionCommentCompact` /
/// `ArticleCommentCompact` in one shape. `embeddableId` keeps its camelCase
/// name on the wire; the collection and article objects are optional because
/// each endpoint fills in its own.
struct NotificationCommentCompact: Decodable, Sendable, Hashable {
    var id: Int = 0
    var message: String = ""
    var isSpoiler: Bool = false
    var profile = NotificationProfileSlim()
    var embeddableID: Int = 0
    var embeddableTitle: String = ""
    var release: NotificationReleaseCompact?
    var collection: NotificationCollectionCompact?
    var article: NotificationArticleCompact?

    enum CodingKeys: String, CodingKey {
        case id, message, profile, release, collection, article
        case isSpoiler = "is_spoiler"
        case embeddableID = "embeddableId"
        case embeddableTitle = "embeddableTitle"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        message = c.decodeLossyString(forKey: .message)
        isSpoiler = c.decodeDefault(Bool.self, forKey: .isSpoiler, default: false)
        profile = (try? c.decodeIfPresent(NotificationProfileSlim.self, forKey: .profile)) ?? NotificationProfileSlim()
        embeddableID = c.decodeLossyInt(forKey: .embeddableID)
        embeddableTitle = c.decodeLossyString(forKey: .embeddableTitle)
        release = try? c.decodeIfPresent(NotificationReleaseCompact.self, forKey: .release)
        collection = try? c.decodeIfPresent(NotificationCollectionCompact.self, forKey: .collection)
        article = try? c.decodeIfPresent(NotificationArticleCompact.self, forKey: .article)
    }
}
