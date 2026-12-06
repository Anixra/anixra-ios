import Foundation

struct ArticleResponse: Decodable, Sendable {
    var code: Int = 0
    var article: CommunityArticle?

    enum CodingKeys: String, CodingKey { case code, article }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        article = try? c.decodeIfPresent(CommunityArticle.self, forKey: .article)
    }
}

struct ArticlesSearchRequest: Encodable, Sendable {
    var channelId: Int = 0
    var query: String

    enum CodingKeys: String, CodingKey {
        case channelId = "channel_id"
        case query
    }
}

struct ChannelsSearchRequest: Encodable, Sendable {
    var query: String?
    var permission: Int?
    var isBlog: Bool?
    var isSubscribed: Bool?

    enum CodingKeys: String, CodingKey {
        case query, permission
        case isBlog = "is_blog"
        case isSubscribed = "is_subscribed"
    }
}

struct FeedSearchResponse: Decodable, Sendable {
    var code: Int = 0
    var tags: Page<String>?
    var channels: Page<FeedChannel>?
    var blogs: Page<FeedChannel>?
    var articles: Page<CommunityArticle>?

    enum CodingKeys: String, CodingKey {
        case code, tags, channels, blogs, articles
    }

    init(
        code: Int = 0,
        tags: Page<String>? = nil,
        channels: Page<FeedChannel>? = nil,
        blogs: Page<FeedChannel>? = nil,
        articles: Page<CommunityArticle>? = nil
    ) {
        self.code = code
        self.tags = tags
        self.channels = channels
        self.blogs = blogs
        self.articles = articles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        tags = try? c.decodeIfPresent(Page<String>.self, forKey: .tags)
        channels = try? c.decodeIfPresent(Page<FeedChannel>.self, forKey: .channels)
        blogs = try? c.decodeIfPresent(Page<FeedChannel>.self, forKey: .blogs)
        articles = try? c.decodeIfPresent(Page<CommunityArticle>.self, forKey: .articles)
    }
}

// MARK: - Feed Date Filter & Media Layout

/// Mirrors APK `FeedFilterDateModel` (`feed_dates.xml`) for `GET feed/all/{page}?date=`.
enum FeedDateFilter: Int, CaseIterable, Identifiable, Sendable {
    case latest = 0
    case day = 1
    case week = 2
    case month = 3
    case year = 4
    case allTime = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .latest: "Последнее"
        case .day: "24 часа"
        case .week: "Неделя"
        case .month: "Месяц"
        case .year: "Год"
        case .allTime: "Всё время"
        }
    }

    var isPopularPeriod: Bool { self != .latest }
}

/// Mirrors APK `ArticleMediaLayout.Variant` choosing the optimal photo collage
/// geometry from item count and image aspect ratios.
enum ArticleMediaGridVariant: Equatable, Sendable {
    case single
    case twoStacked
    case twoRow
    case threeBigTop
    case threeBigLeft

    static func resolve(aspectRatios: [Double]) -> ArticleMediaGridVariant? {
        guard !aspectRatios.isEmpty else { return nil }
        if aspectRatios.count == 1 { return .single }
        if aspectRatios.count == 2 {
            return (aspectRatios[0] < 1.2 || aspectRatios[1] < 1.2) ? .twoRow : .twoStacked
        }
        return aspectRatios[0] >= 1.2 ? .threeBigTop : .threeBigLeft
    }
}

// MARK: - Article Composer / Editor DTOs

/// Encodable Editor.js `ArticlePayload` matching APK `ArticlePayload.java` &
/// `EditorPayloadMapper.java` (`version: "2.26.5"`, `block_count`, typed blocks).
struct ArticlePayloadDTO: Encodable, Sendable {
    var time: Int
    var version: String
    var blockCount: Int
    var blocks: [ArticleBlockDTO]

    enum CodingKeys: String, CodingKey {
        case time, version, blocks
        case blockCount = "block_count"
    }

    init(blocks: [ArticleBlockDTO], time: Int = Int(Date().timeIntervalSince1970 * 1000)) {
        self.time = time
        self.version = "2.26.5"
        self.blockCount = blocks.count
        self.blocks = blocks
    }
}

struct ArticleBlockDTO: Encodable, Sendable {
    var id: String
    var type: String
    var name: String
    var data: ArticleBlockDataDTO

    static func generateID() -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-")
        return String((0..<10).map { _ in chars.randomElement()! })
    }

    static func paragraph(_ htmlText: String, id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(id: id, type: "paragraph", name: "paragraph", data: .paragraph(text: htmlText, textLength: htmlText.count))
    }

    static func header(_ text: String, level: Int = 3, id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(id: id, type: "header", name: "header", data: .header(text: text, level: level, textLength: text.count))
    }

    static func quote(text: String, caption: String?, alignment: String = "left", id: String = generateID()) -> ArticleBlockDTO {
        let cleanCaption = caption?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalCaption = (cleanCaption?.isEmpty == false) ? cleanCaption : nil
        return ArticleBlockDTO(
            id: id,
            type: "quote",
            name: "quote",
            data: .quote(
                text: text,
                caption: finalCaption,
                alignment: alignment,
                textLength: text.count,
                captionLength: finalCaption?.count
            )
        )
    }

    static func list(ordered: Bool, items: [String], id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(
            id: id,
            type: "list",
            name: "list",
            data: .list(style: ordered ? "ordered" : "unordered", items: items, itemCount: items.count)
        )
    }

    static func media(items: [ArticleMediaItem], id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(id: id, type: "media", name: "media", data: .media(items: items, itemCount: items.count))
    }

    static func embed(_ embed: ArticleEmbed, id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(id: id, type: "embed", name: "embed", data: .embed(embed))
    }

    static func delimiter(id: String = generateID()) -> ArticleBlockDTO {
        ArticleBlockDTO(id: id, type: "delimiter", name: "delimiter", data: .delimiter)
    }
}

enum ArticleBlockDataDTO: Encodable, Sendable {
    case paragraph(text: String, textLength: Int)
    case header(text: String, level: Int, textLength: Int)
    case quote(text: String, caption: String?, alignment: String, textLength: Int, captionLength: Int?)
    case list(style: String, items: [String], itemCount: Int)
    case media(items: [ArticleMediaItem], itemCount: Int)
    case embed(ArticleEmbed)
    case delimiter

    private enum CodingKeys: String, CodingKey {
        case text, level, caption, alignment, style, items
        case textLength = "text_length"
        case captionLength = "caption_length"
        case itemCount = "item_count"
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case .paragraph(let text, let textLength):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(text, forKey: .text)
            try c.encode(textLength, forKey: .textLength)
        case .header(let text, let level, let textLength):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(text, forKey: .text)
            try c.encode(level, forKey: .level)
            try c.encode(textLength, forKey: .textLength)
        case .quote(let text, let caption, let alignment, let textLength, let captionLength):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(text, forKey: .text)
            try c.encodeIfPresent(caption, forKey: .caption)
            try c.encode(alignment, forKey: .alignment)
            try c.encode(textLength, forKey: .textLength)
            try c.encodeIfPresent(captionLength, forKey: .captionLength)
        case .list(let style, let items, let itemCount):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(style, forKey: .style)
            try c.encode(items, forKey: .items)
            try c.encode(itemCount, forKey: .itemCount)
        case .media(let items, let itemCount):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(items, forKey: .items)
            try c.encode(itemCount, forKey: .itemCount)
        case .embed(let embed):
            try embed.encode(to: encoder)
        case .delimiter:
            var c = encoder.container(keyedBy: CodingKeys.self)
            _ = c
        }
    }
}

struct ArticleCreateEditRequest: Encodable, Sendable {
    var repostArticleId: Int?
    var payload: ArticlePayloadDTO
    var isSigned: Bool

    enum CodingKeys: String, CodingKey {
        case payload
        case repostArticleId = "repost_article_id"
        case isSigned = "is_signed"
    }
}

struct ArticleSuggestionCreateEditRequest: Encodable, Sendable {
    var payload: ArticlePayloadDTO
}

struct ArticleSuggestionsFilterRequest: Encodable, Sendable {
    var channelId: Int
    enum CodingKeys: String, CodingKey { case channelId = "channel_id" }
}

struct ArticleCreateEditResponse: Decodable, Sendable {
    var code: Int = 0
    var article: CommunityArticle?

    enum CodingKeys: String, CodingKey { case code, article }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        article = try? c.decodeIfPresent(CommunityArticle.self, forKey: .article)
    }

    var errorMessage: String? {
        switch code {
        case 0: nil
        case 2: "Неверное содержимое репоста"
        case 3: "Некорректное содержимое записи"
        case 4: "Слишком много или некорректные хэштеги"
        case 5: "Создание и редактирование записей временно недоступно"
        case 6: "Достигнут дневной лимит публикаций"
        case 7: "Канал не найден"
        case 8: "У вас нет прав публиковать в этот канал"
        case 9: "Создатель канала заблокирован"
        case 10: "Канал заблокирован"
        case 11: "Запись не найдена"
        case 12: "Запись удалена"
        case 13: "Для публикации записей необходимо улучшить профиль (создать блог)"
        default: "Не удалось сохранить запись (код \(code))"
        }
    }
}

// MARK: - Channel Management DTOs

struct ChannelsFilterRequest: Encodable, Sendable {
    var permission: Int?
    var isBlog: Bool?
    var isSubscribed: Bool?
    var sort: Int?

    enum CodingKeys: String, CodingKey {
        case permission, sort
        case isBlog = "is_blog"
        case isSubscribed = "is_subscribed"
    }
}

struct ChannelCreateEditRequest: Encodable, Sendable {
    var title: String
    var description: String
    var isCommentingEnabled: Bool
    var isArticleSuggestionEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case title, description
        case isCommentingEnabled = "is_commenting_enabled"
        case isArticleSuggestionEnabled = "is_article_suggestion_enabled"
    }
}

struct ChannelCreateEditResponse: Decodable, Sendable {
    var code: Int = 0
    var channel: FeedChannel?

    enum CodingKeys: String, CodingKey { case code, channel }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        channel = try? c.decodeIfPresent(FeedChannel.self, forKey: .channel)
    }

    var errorMessage: String? {
        switch code {
        case 0: nil
        case 2: "Некорректное название канала"
        case 3: "Некорректное описание канала"
        case 4: "Достигнут лимит созданных каналов"
        case 5: "Канал не найден"
        case 6: "Нет прав на управление этим каналом"
        case 7: "Ваш аккаунт ограничен для создания каналов"
        default: "Не удалось сохранить канал (код \(code))"
        }
    }
}

struct BlogCreateResponse: Decodable, Sendable {
    var code: Int = 0
    var channel: FeedChannel?

    enum CodingKeys: String, CodingKey { case code, channel }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        channel = try? c.decodeIfPresent(FeedChannel.self, forKey: .channel)
    }
}

struct ChannelUploadCoverAvatarResponse: Decodable, Sendable {
    var code: Int = 0
    var url: String?

    enum CodingKeys: String, CodingKey { case code, url }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        url = try? c.decodeIfPresent(String.self, forKey: .url)
    }
}

struct EditorAvailableResponse: Decodable, Sendable {
    var code: Int = 0
    var mediaUploadToken: String?

    enum CodingKeys: String, CodingKey {
        case code
        case mediaUploadToken = "media_upload_token"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        mediaUploadToken = try? c.decodeIfPresent(String.self, forKey: .mediaUploadToken)
    }
}

struct EditorChannelsResponse: Decodable, Sendable {
    var code: Int = 0
    var channels: [FeedChannel] = []

    enum CodingKeys: String, CodingKey { case code, channels }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        channels = c.decodeLossyArray(FeedChannel.self, forKey: .channels)
    }
}

struct ContentUploadResponse: Decodable, Sendable {
    struct UploadedFile: Decodable, Sendable {
        var id: String = ""
        var hash: String = ""
        var url: String = ""
        var width: Int = 0
        var height: Int = 0
    }
    var success: Int = 0
    var file: UploadedFile?
}

struct SubscriptionCountResponse: Decodable, Sendable {
    var code: Int = 0
    var subscriptionCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case code
        case subscriptionCount = "subscription_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        subscriptionCount = c.decodeLossyInt(forKey: .subscriptionCount)
    }
}

struct ChannelProfile: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var login: String
    var avatar: String
    var channelId: Int
    var permission: Int
    var isBlocked: Bool
    var blockReason: String?
    var blockExpireDate: Int?
    var isPermBlocked: Bool

    var avatarURL: URL? { URL(string: avatar) }

    var roleTitle: String {
        switch permission {
        case 2: "Создатель"
        case 1: "Администратор"
        default: "Участник"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar, permission
        case channelId = "channel_id"
        case isBlocked = "is_blocked"
        case blockReason = "block_reason"
        case blockExpireDate = "block_expire_date"
        case isPermBlocked = "is_perm_blocked"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
        channelId = c.decodeLossyInt(forKey: .channelId)
        permission = c.decodeLossyInt(forKey: .permission)
        isBlocked = c.decodeDefault(Bool.self, forKey: .isBlocked, default: false)
        blockReason = try? c.decodeIfPresent(String.self, forKey: .blockReason)
        blockExpireDate = try? c.decodeIfPresent(Int.self, forKey: .blockExpireDate)
        isPermBlocked = c.decodeDefault(Bool.self, forKey: .isPermBlocked, default: false)
    }
}

struct ChannelPermissionsFilterRequest: Encodable, Sendable {
    var permission: Int
}

struct ChannelPermissionManageRequest: Encodable, Sendable {
    var targetProfileId: Int
    var permission: Int?

    enum CodingKeys: String, CodingKey {
        case permission
        case targetProfileId = "target_profile_id"
    }
}

struct ChannelBlockManageRequest: Encodable, Sendable {
    var targetProfileId: Int
    var isBlocked: Bool
    var reason: String?
    var expireDate: Int?
    var isReasonShowingEnabled: Bool
    var isPermBlocked: Bool

    enum CodingKeys: String, CodingKey {
        case reason
        case targetProfileId = "target_profile_id"
        case isBlocked = "is_blocked"
        case expireDate = "expire_date"
        case isReasonShowingEnabled = "is_reason_showing_enabled"
        case isPermBlocked = "is_perm_blocked"
    }
}

/// Persists per-channel last-seen article timestamps so the coral unread dot
/// in «Моя лента» clears once the user taps a subscribed channel (matching APK `ChannelLastSeenDao`).
@MainActor
final class ChannelLastSeenStore {
    static let shared = ChannelLastSeenStore()
    private let defaults: UserDefaults
    private let key = "community.channelLastSeen.v1"
    private var timestamps: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.timestamps = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    func hasUnread(for channel: FeedChannel, now: Int = Int(Date().timeIntervalSince1970)) -> Bool {
        guard channel.lastArticleDate > 0 else { return false }
        let seen = timestamps[String(channel.id)] ?? 0
        let within48Hours = (now - channel.lastArticleDate) < 172_800
        return channel.lastArticleDate > seen && within48Hours
    }

    func markSeen(channelID: Int, lastArticleDate: Int, now: Int = Int(Date().timeIntervalSince1970)) {
        let effective = max(lastArticleDate, now)
        timestamps[String(channelID)] = effective
        defaults.set(timestamps, forKey: key)
    }
}

/// Decodes `GET {editorUrl}/embed/{service}?url=...` returned by `ContentServerClient`.
struct ContentEmbedResponse: Decodable, Sendable {
    var success: Int = 0
    var hash: String = ""
    var siteName: String = ""
    var title: String = ""
    var description: String = ""
    var image: String = ""
    var embed: String = ""
    var width: Int = 0
    var height: Int = 0

    enum CodingKeys: String, CodingKey {
        case success, hash, title, description, image, embed, width, height
        case siteName = "site_name"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        success = c.decodeLossyInt(forKey: .success)
        hash = c.decodeLossyString(forKey: .hash)
        siteName = c.decodeLossyString(forKey: .siteName)
        title = c.decodeLossyString(forKey: .title)
        description = c.decodeLossyString(forKey: .description)
        image = c.decodeLossyString(forKey: .image)
        embed = c.decodeLossyString(forKey: .embed)
        width = c.decodeLossyInt(forKey: .width)
        height = c.decodeLossyInt(forKey: .height)
    }
}
