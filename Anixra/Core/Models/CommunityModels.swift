import Foundation

/// `GET feed/latest` — NOT a feed list. In AnixDart and AnixartJS it decodes
/// as `LatestArticleResponse {code, articleId}`: the id of the newest article
/// only. The lists live in `feed/latest/all/{page}` and `feed/all/{page}`
/// (see `AnixartAPIClient.latestArticles` / `feedArticles`).
struct LatestArticleResponse: Decodable, Sendable {
    var code: Int = 0
    var articleId: Int?

    init(code: Int = 0, articleId: Int? = nil) {
        self.code = code
        self.articleId = articleId
    }

    enum CodingKeys: String, CodingKey {
        case code
        case articleId = "articleId"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        articleId = try? c.decodeIfPresent(Int.self, forKey: .articleId)
    }
}

/// One post of the social feed (AnixDart `Article`). The body is a versioned
/// block document (`payload`); `text` stays as the plain-text projection of
/// that document so existing cards keep working, while `document` carries the
/// typed blocks for the real renderer.
struct CommunityArticle: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var channel: FeedChannelCompact?
    var author: ProfileSnippet?
    var creationDate: Int
    var lastUpdateDate: Int
    var commentCount: Int
    var repostCount: Int
    var voteCount: Int
    var vote: Int
    var isPinned: Bool
    var isMuted: Bool
    var isDeleted: Bool
    var document: ArticlePayload

    /// Plain text of the whole document, in block order. Media and delimiter
    /// blocks contribute nothing; an embed contributes its title/description.
    var text: String { document.plainText }

    /// Preview image URLs extracted from media and embed blocks for feed cards.
    var previewImages: [URL] {
        var urls: [URL] = []
        for block in document.blocks {
            switch block.presentation {
            case .media(let items):
                urls.append(contentsOf: items.compactMap(\.imageURL))
            case .embed(let embed):
                if let url = embed.imageURL { urls.append(url) }
            default:
                break
            }
        }
        return urls
    }

    enum CodingKeys: String, CodingKey {
        case id, channel, author, payload, vote
        case creationDate = "creation_date"
        case lastUpdateDate = "last_update_date"
        case commentCount = "comment_count"
        case repostCount = "repost_count"
        case voteCount = "vote_count"
        case isPinned = "is_pinned"
        case isMuted = "is_muted"
        case isDeleted = "is_deleted"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        channel = try? c.decodeIfPresent(FeedChannelCompact.self, forKey: .channel)
        author = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .author)
        creationDate = c.decodeLossyInt(forKey: .creationDate)
        lastUpdateDate = c.decodeLossyInt(forKey: .lastUpdateDate)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        repostCount = c.decodeLossyInt(forKey: .repostCount)
        voteCount = c.decodeLossyInt(forKey: .voteCount)
        vote = c.decodeLossyInt(forKey: .vote)
        isPinned = c.decodeDefault(Bool.self, forKey: .isPinned, default: false)
        isMuted = c.decodeDefault(Bool.self, forKey: .isMuted, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        document = (try? c.decodeIfPresent(ArticlePayload.self, forKey: .payload)) ?? ArticlePayload()
    }
}

extension CommunityArticle {
    /// A row built from a compact article — a notification carries the channel
    /// and the same block document, which is all the article sheet reads. Counts
    /// and flags are not part of `ArticleCompact` and stay at zero here; the
    /// sheet does not show them.
    init(id: Int, channel: FeedChannelCompact?, document: ArticlePayload, creationDate: Int = 0) {
        self.id = id
        self.channel = channel
        self.author = nil
        self.creationDate = creationDate
        self.lastUpdateDate = creationDate
        self.commentCount = 0
        self.repostCount = 0
        self.voteCount = 0
        self.vote = 0
        self.isPinned = false
        self.isMuted = false
        self.isDeleted = false
        self.document = document
    }
}

extension FeedChannelCompact {
    init(
        id: Int,
        title: String,
        details: String = "",
        cover: String? = nil,
        avatar: String? = nil,
        isBlog: Bool = false,
        permission: Int = 0
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.cover = cover
        self.avatar = avatar
        self.isBlog = isBlog
        self.permission = permission
    }
}

/// The versioned block document of an article (AnixDart `ArticlePayload`).
/// A payload that arrives as `{}` (contract fixtures) decodes to an empty
/// document instead of failing the whole article.
struct ArticlePayload: Decodable, Sendable, Hashable {
    var version: String = ""
    var time: Int = 0
    var blockCount: Int = 0
    var isCollapseAvailable: Bool = false
    var isExpandAvailable: Bool = false
    var blocks: [ArticleBlock] = []

    var plainText: String {
        blocks.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    enum CodingKeys: String, CodingKey {
        case version, time, blocks
        case blockCount = "block_count"
        case isCollapseAvailable = "is_collapse_available"
        case isExpandAvailable = "is_expand_available"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.decodeLossyString(forKey: .version)
        time = c.decodeLossyInt(forKey: .time)
        blockCount = c.decodeLossyInt(forKey: .blockCount)
        isCollapseAvailable = c.decodeDefault(Bool.self, forKey: .isCollapseAvailable, default: false)
        isExpandAvailable = c.decodeDefault(Bool.self, forKey: .isExpandAvailable, default: false)
        blocks = c.decodeLossyArray(ArticleBlock.self, forKey: .blocks)
    }
}

/// Presentation form of one block, exactly the mapping `06_SOCIAL_PROFILE.md`
/// prescribes. An unknown or malformed block stays visible as `.unsupported`
/// instead of breaking the article (AnixDart throws; the client must not).
enum ArticleBlockPresentation: Sendable, Hashable {
    case heading(text: String, level: Int)
    case paragraph(String)
    case quote(text: String, caption: String, alignment: String)
    case list(style: String, items: [String])
    case media([ArticleMediaItem])
    case embed(ArticleEmbed)
    case delimiter
    case unsupported(type: String)
}

/// One `{id, type, name, data}` block of the payload. Order and id are kept.
struct ArticleBlock: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var type: String
    var presentation: ArticleBlockPresentation

    var plainText: String {
        switch presentation {
        case .heading(let text, _): AnixartHTMLFormatter.plainText(from: text)
        case .paragraph(let text): AnixartHTMLFormatter.plainText(from: text)
        case .quote(let text, _, _): AnixartHTMLFormatter.plainText(from: text)
        case .list(_, let items): items.map { AnixartHTMLFormatter.plainText(from: $0) }.joined(separator: "\n")
        case .embed(let embed): embed.title.isEmpty ? embed.description : embed.title
        case .media, .delimiter, .unsupported: ""
        }
    }

    private struct TextData: Decodable {
        var text: String = ""
        var level: Int = 2
        enum CodingKeys: String, CodingKey { case text, level }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = c.decodeLossyString(forKey: .text)
            level = c.decodeLossyInt(forKey: .level, default: 2)
        }
    }

    private struct QuoteData: Decodable {
        var text: String = ""
        var caption: String = ""
        var alignment: String = "left"
        enum CodingKeys: String, CodingKey { case text, caption, alignment }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = c.decodeLossyString(forKey: .text)
            caption = c.decodeLossyString(forKey: .caption)
            alignment = c.decodeLossyString(forKey: .alignment, default: "left")
        }
    }

    private struct ListData: Decodable {
        var style: String = "unordered"
        var items: [String] = []
        enum CodingKeys: String, CodingKey { case style, items }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            style = c.decodeLossyString(forKey: .style, default: "unordered")
            items = c.decodeLossyArray(String.self, forKey: .items)
        }
    }

    private struct MediaData: Decodable {
        var items: [ArticleMediaItem] = []
        enum CodingKeys: String, CodingKey { case items }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = c.decodeLossyArray(ArticleMediaItem.self, forKey: .items)
        }
    }

    enum CodingKeys: String, CodingKey { case id, type, data }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyString(forKey: .id)
        type = c.decodeLossyString(forKey: .type)
        switch type {
        case "header":
            let data = try? c.decodeIfPresent(TextData.self, forKey: .data)
            presentation = .heading(text: data?.text ?? "", level: data?.level ?? 2)
        case "paragraph":
            let data = try? c.decodeIfPresent(TextData.self, forKey: .data)
            presentation = .paragraph(data?.text ?? "")
        case "quote":
            let data = try? c.decodeIfPresent(QuoteData.self, forKey: .data)
            presentation = .quote(text: data?.text ?? "", caption: data?.caption ?? "", alignment: data?.alignment ?? "left")
        case "list":
            let data = try? c.decodeIfPresent(ListData.self, forKey: .data)
            presentation = .list(style: data?.style ?? "unordered", items: data?.items ?? [])
        case "media":
            let data = try? c.decodeIfPresent(MediaData.self, forKey: .data)
            presentation = .media(data?.items ?? [])
        case "embed":
            if let embed = try? c.decodeIfPresent(ArticleEmbed.self, forKey: .data) {
                presentation = .embed(embed)
            } else {
                presentation = .unsupported(type: type)
            }
        case "delimiter":
            presentation = .delimiter
        default:
            presentation = .unsupported(type: type)
        }
    }
}

/// One uploaded image of a media block (AnixDart `ArticleImageItem`).
struct ArticleMediaItem: Decodable, Sendable, Hashable, Identifiable {
    var id: String
    var url: String
    var width: Int
    var height: Int

    var imageURL: URL? { URL(string: url) }
    /// Width/height for SwiftUI `aspectRatio(_:contentMode:)`, clamped so
    /// extreme panoramic or tall images stay readable in the article stream.
    var aspectRatio: Double {
        guard width > 0, height > 0 else { return 16.0 / 9.0 }
        let ratio = Double(width) / Double(height)
        return min(max(ratio, 0.6), 2.2)
    }

    enum CodingKeys: String, CodingKey { case id, url, width, height }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyString(forKey: .id)
        url = c.decodeLossyString(forKey: .url)
        width = c.decodeLossyInt(forKey: .width)
        height = c.decodeLossyInt(forKey: .height)
    }
}

/// Link/video preview of an embed block (AnixDart `ArticleEmbedBlock`).
/// `embed` is the provider's embed payload and may be null for plain links;
/// it is never executed — the view offers the `url` as an explicit link.
struct ArticleEmbed: Decodable, Sendable, Hashable {
    var url: String = ""
    var embed: String = ""
    var image: String = ""
    var title: String = ""
    var service: String = ""
    var siteName: String = ""
    var description: String = ""
    var width: Int = 0
    var height: Int = 0

    var linkURL: URL? {
        guard let url = URL(string: url), url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
    var imageURL: URL? { URL(string: image) }

    enum CodingKeys: String, CodingKey {
        case url, embed, image, title, service, description, width, height
        case siteName = "site_name"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        url = c.decodeLossyString(forKey: .url)
        embed = c.decodeLossyString(forKey: .embed)
        image = c.decodeLossyString(forKey: .image)
        title = c.decodeLossyString(forKey: .title)
        service = c.decodeLossyString(forKey: .service)
        siteName = c.decodeLossyString(forKey: .siteName)
        description = c.decodeLossyString(forKey: .description)
        width = c.decodeLossyInt(forKey: .width)
        height = c.decodeLossyInt(forKey: .height)
    }
}

/// The compact channel form articles carry (AnixDart `ChannelCompact`).
/// Feed fixtures send only `{id}`, so every other field defaults.
struct FeedChannelCompact: Decodable, Sendable, Hashable, Identifiable {
    var id: Int
    var title: String = ""
    var details: String = ""
    var cover: String?
    var avatar: String?
    var isBlog: Bool = false
    var permission: Int = 0

    var avatarURL: URL? { avatar.flatMap { URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case id, title, cover, avatar, permission
        case details = "description"
        case isBlog = "is_blog"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        cover = try? c.decodeIfPresent(String.self, forKey: .cover)
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
        isBlog = c.decodeDefault(Bool.self, forKey: .isBlog, default: false)
        permission = c.decodeLossyInt(forKey: .permission)
    }
}

/// A full channel (AnixDart `Channel`): subscriptions list, channel page.
struct FeedChannel: Decodable, Sendable, Hashable, Identifiable {
    var id: Int
    var title: String = ""
    var details: String = ""
    var cover: String?
    var avatar: String?
    var permission: Int = 0
    var articleCount: Int = 0
    var subscriberCount: Int = 0
    var creationDate: Int = 0
    var isBlog: Bool = false
    var isVerified: Bool = false
    var isDeleted: Bool = false
    var isSubscribed: Bool = false
    var isMuted: Bool = false
    var isBlocked: Bool = false
    var isCreator: Bool = false
    var blogProfileId: Int?

    var avatarURL: URL? { avatar.flatMap { URL(string: $0) } }
    var coverURL: URL? { cover.flatMap { URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case id, title, cover, avatar, permission
        case details = "description"
        case articleCount = "article_count"
        case subscriberCount = "subscriber_count"
        case creationDate = "creation_date"
        case isBlog = "is_blog"
        case isVerified = "is_verified"
        case isDeleted = "is_deleted"
        case isSubscribed = "is_subscribed"
        case isMuted = "is_muted"
        case isBlocked = "is_blocked"
        case isCreator = "is_creator"
        case blogProfileId = "blog_profile_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        cover = try? c.decodeIfPresent(String.self, forKey: .cover)
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
        permission = c.decodeLossyInt(forKey: .permission)
        articleCount = c.decodeLossyInt(forKey: .articleCount)
        subscriberCount = c.decodeLossyInt(forKey: .subscriberCount)
        creationDate = c.decodeLossyInt(forKey: .creationDate)
        isBlog = c.decodeDefault(Bool.self, forKey: .isBlog, default: false)
        isVerified = c.decodeDefault(Bool.self, forKey: .isVerified, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        isSubscribed = c.decodeDefault(Bool.self, forKey: .isSubscribed, default: false)
        isMuted = c.decodeDefault(Bool.self, forKey: .isMuted, default: false)
        isBlocked = c.decodeDefault(Bool.self, forKey: .isBlocked, default: false)
        isCreator = c.decodeDefault(Bool.self, forKey: .isCreator, default: false)
        blogProfileId = try? c.decodeIfPresent(Int.self, forKey: .blogProfileId)
    }
}

/// `GET channel/{id}` -> `{code, channel, suggestion_count}`.
struct ChannelResponse: Decodable, Sendable {
    var code: Int = 0
    var channel: FeedChannel?
    var suggestionCount: Int = 0

    init(code: Int = 0, channel: FeedChannel? = nil, suggestionCount: Int = 0) {
        self.code = code
        self.channel = channel
        self.suggestionCount = suggestionCount
    }

    enum CodingKeys: String, CodingKey {
        case code, channel
        case suggestionCount = "suggestion_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        channel = try? c.decodeIfPresent(FeedChannel.self, forKey: .channel)
        suggestionCount = c.decodeLossyInt(forKey: .suggestionCount)
    }
}
