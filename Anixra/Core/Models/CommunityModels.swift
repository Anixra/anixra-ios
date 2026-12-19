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

/// Value-type box for recursive `CommunityArticle.repostArticle`.
final class IndirectBox<Value: Sendable & Hashable>: @unchecked Sendable, Hashable {
    let value: Value
    init(_ value: Value) { self.value = value }
    static func == (lhs: IndirectBox<Value>, rhs: IndirectBox<Value>) -> Bool { lhs.value == rhs.value }
    func hash(into hasher: inout Hasher) { hasher.combine(value) }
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
    var isSigned: Bool
    var isPinned: Bool
    var isMuted: Bool
    var isDeleted: Bool
    var containsRepostArticle: Bool
    var hasDeleteEnforcement: Bool
    var document: ArticlePayload
    var popularComment: ReleaseComment?
    private var repostBox: IndirectBox<CommunityArticle>?

    var repostArticle: CommunityArticle? {
        get { repostBox?.value }
        set { repostBox = newValue.map(IndirectBox.init) }
    }

    /// Plain text of the whole document, in block order. Media and delimiter
    /// blocks contribute nothing; an embed contributes its title/description.
    var text: String { document.plainText }

    /// Matches APK `Article.isExpandAvailable`: true when the feed preview
    /// truncated text/blocks or omitted a nested repost.
    var isExpandAvailable: Bool {
        (containsRepostArticle && repostArticle == nil) || document.isExpandAvailable
    }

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

    /// All media items across the article (preserving dimensions for layout).
    var allMediaItems: [ArticleMediaItem] {
        var result: [ArticleMediaItem] = []
        for block in document.blocks {
            if case .media(let items) = block.presentation {
                result.append(contentsOf: items)
            }
        }
        return result
    }

    /// Mirrors APK `Article.calculateExpandPosition`: places "Показать ещё"
    /// immediately before any trailing media/embed blocks.
    func calculateExpandPosition(in blocks: [ArticleBlock]) -> Int {
        var index = blocks.count
        while index > 0 {
            let previous = blocks[index - 1]
            switch previous.presentation {
            case .media, .embed:
                index -= 1
            default:
                return index
            }
        }
        return index
    }

    /// Builds a preview slice matching APK `Preview.create`: up to 2 top/middle
    /// text blocks + the first media/embed block, with a flag indicating
    /// whether content was truncated ("Показать ещё").
    func previewSlice() -> (blocks: [ArticleBlock], isExpandable: Bool) {
        let previewDoc = document.createPreview(containsRepostArticle: repostArticle != nil || containsRepostArticle)
        let expandable = isExpandAvailable || previewDoc.isExpandAvailable
        return (previewDoc.blocks, expandable)
    }

    enum CodingKeys: String, CodingKey {
        case id, channel, author, payload, vote
        case creationDate = "creation_date"
        case lastUpdateDate = "last_update_date"
        case commentCount = "comment_count"
        case repostCount = "repost_count"
        case voteCount = "vote_count"
        case isSigned = "is_signed"
        case isPinned = "is_pinned"
        case isMuted = "is_muted"
        case isDeleted = "is_deleted"
        case containsRepostArticle = "contains_repost_article"
        case hasDeleteEnforcement = "has_delete_enforcement"
        case repostArticle = "repost_article"
        case popularComment = "popular_comment"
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
        isSigned = c.decodeDefault(Bool.self, forKey: .isSigned, default: false)
        isPinned = c.decodeDefault(Bool.self, forKey: .isPinned, default: false)
        isMuted = c.decodeDefault(Bool.self, forKey: .isMuted, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        containsRepostArticle = c.decodeDefault(Bool.self, forKey: .containsRepostArticle, default: false)
        hasDeleteEnforcement = c.decodeDefault(Bool.self, forKey: .hasDeleteEnforcement, default: false)
        document = (try? c.decodeIfPresent(ArticlePayload.self, forKey: .payload)) ?? ArticlePayload()
        popularComment = try? c.decodeIfPresent(ReleaseComment.self, forKey: .popularComment)
        if let nested = try? c.decodeIfPresent(CommunityArticle.self, forKey: .repostArticle) {
            repostBox = IndirectBox(nested)
        } else {
            repostBox = nil
        }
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
        self.isSigned = false
        self.isPinned = false
        self.isMuted = false
        self.isDeleted = false
        self.containsRepostArticle = false
        self.hasDeleteEnforcement = false
        self.document = document
        self.popularComment = nil
        self.repostBox = nil
    }
}

extension FeedChannelCompact {
    init(
        id: Int,
        title: String,
        details: String = "",
        cover: String? = nil,
        avatar: String? = nil,
        coverAnimation: String? = nil,
        avatarAnimation: String? = nil,
        isBlog: Bool = false,
        permission: Int = 0,
        isVerified: Bool = false,
        isCommentingEnabled: Bool = true,
        isArticleSuggestionEnabled: Bool = false,
        blogProfileId: Int? = nil,
        badgeName: String? = nil,
        badgeUrl: String? = nil
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.cover = cover
        self.avatar = avatar
        self.coverAnimation = coverAnimation
        self.avatarAnimation = avatarAnimation
        self.isBlog = isBlog
        self.permission = permission
        self.isVerified = isVerified
        self.isCommentingEnabled = isCommentingEnabled
        self.isArticleSuggestionEnabled = isArticleSuggestionEnabled
        self.blogProfileId = blogProfileId
        self.badgeName = badgeName
        self.badgeUrl = badgeUrl
    }
}

/// The versioned block document of an article (AnixDart `ArticlePayload`).
/// A payload that arrives as `{}` (contract fixtures) decodes to an empty
/// document instead of failing the whole article.
struct ArticlePayload: Decodable, Sendable, Hashable {
    var version: String = "2.26.5"
    var time: Int = 0
    var blockCount: Int = 0
    var isCollapseAvailable: Bool = false
    var isExpandAvailable: Bool = false
    var blocks: [ArticleBlock] = []

    var plainText: String {
        blocks.map(\.plainText).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Mirrors APK `Preview.create(blocks)`: selects up to 2 top/middle text
    /// blocks (`header`, `paragraph`, `quote`, `list`) plus the first `media`
    /// or `embed` block, truncating long paragraphs/headers/quotes to 350 chars.
    func createPreview(containsRepostArticle: Bool) -> ArticlePayload {
        guard !blocks.isEmpty else { return self }
        let topTypes: Set<String> = ["header", "paragraph"]
        let middleTypes: Set<String> = ["header", "paragraph", "quote", "list"]
        let bottomTypes: Set<String> = ["media", "embed"]

        var result: [ArticleBlock] = []
        var level = 0
        var truncatedAny = false

        for block in blocks where result.count < 3 {
            let (previewBlock, wasTruncated) = block.truncatedForPreview()
            if result.count < 2 {
                if level == 0, topTypes.contains(block.type) {
                    result.append(previewBlock)
                    if wasTruncated { truncatedAny = true }
                    level = 1
                } else if level <= 1, middleTypes.contains(block.type) {
                    result.append(previewBlock)
                    if wasTruncated { truncatedAny = true }
                    level = 2
                }
            }
            if bottomTypes.contains(block.type) {
                result.append(previewBlock)
                if wasTruncated { truncatedAny = true }
                break
            }
        }

        if result.isEmpty && !containsRepostArticle {
            result = Array(blocks.prefix(3))
        }

        var copy = self
        copy.blocks = result
        let total = max(blockCount, blocks.count)
        copy.isExpandAvailable = isExpandAvailable || truncatedAny || result.count < total
        copy.isCollapseAvailable = !copy.isExpandAvailable
        return copy
    }

    enum CodingKeys: String, CodingKey {
        case version, time, blocks
        case blockCount = "block_count"
        case isCollapseAvailable = "is_collapse_available"
        case isExpandAvailable = "is_expand_available"
    }

    init() {}

    init(version: String = "2.26.5", time: Int = 0, blockCount: Int = 0, blocks: [ArticleBlock] = []) {
        self.version = version
        self.time = time
        self.blockCount = blockCount > 0 ? blockCount : blocks.count
        self.blocks = blocks
        self.isExpandAvailable = blocks.count < self.blockCount || blocks.contains(where: \.isTruncatedByServer)
        self.isCollapseAvailable = !self.isExpandAvailable
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.decodeLossyString(forKey: .version, default: "2.26.5")
        time = c.decodeLossyInt(forKey: .time)
        blockCount = c.decodeLossyInt(forKey: .blockCount)
        blocks = c.decodeLossyArray(ArticleBlock.self, forKey: .blocks)
        let explicitExpand = try? c.decodeIfPresent(Bool.self, forKey: .isExpandAvailable)
        let computedExpand = (blockCount > 0 && blocks.count < blockCount)
            || blocks.contains(where: \.isTruncatedByServer)
        isExpandAvailable = explicitExpand ?? computedExpand
        isCollapseAvailable = c.decodeDefault(Bool.self, forKey: .isCollapseAvailable, default: !isExpandAvailable)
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
    var isTruncatedByServer: Bool = false

    init(id: String, type: String, presentation: ArticleBlockPresentation, isTruncatedByServer: Bool = false) {
        self.id = id
        self.type = type
        self.presentation = presentation
        self.isTruncatedByServer = isTruncatedByServer
    }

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

    func truncatedForPreview() -> (ArticleBlock, Bool) {
        let maxText = 350
        switch presentation {
        case .paragraph(let text):
            let plain = AnixartHTMLFormatter.plainText(from: text)
            if plain.count > maxText {
                let clipped = String(plain.prefix(maxText)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                return (ArticleBlock(id: id, type: type, presentation: .paragraph(clipped), isTruncatedByServer: true), true)
            }
            return (self, isTruncatedByServer)
        case .heading(let text, let level):
            let plain = AnixartHTMLFormatter.plainText(from: text)
            if plain.count > maxText {
                let clipped = String(plain.prefix(maxText)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                return (ArticleBlock(id: id, type: type, presentation: .heading(text: clipped, level: level), isTruncatedByServer: true), true)
            }
            return (self, isTruncatedByServer)
        case .quote(let text, let caption, let alignment):
            let plain = AnixartHTMLFormatter.plainText(from: text)
            if plain.count > maxText {
                let clipped = String(plain.prefix(maxText)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                return (ArticleBlock(id: id, type: type, presentation: .quote(text: clipped, caption: caption, alignment: alignment), isTruncatedByServer: true), true)
            }
            return (self, isTruncatedByServer)
        case .list(let style, let items):
            if items.count > 3 {
                let trimmed = Array(items.prefix(2)) + ["…"]
                return (ArticleBlock(id: id, type: type, presentation: .list(style: style, items: trimmed), isTruncatedByServer: true), true)
            }
            return (self, isTruncatedByServer)
        default:
            return (self, isTruncatedByServer)
        }
    }

    private struct TextData: Decodable {
        var text: String = ""
        var level: Int = 2
        var textLength: Int = 0
        enum CodingKeys: String, CodingKey {
            case text, level
            case textLength = "text_length"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = c.decodeLossyString(forKey: .text)
            level = c.decodeLossyInt(forKey: .level, default: 2)
            textLength = c.decodeLossyInt(forKey: .textLength, default: text.count)
        }
    }

    private struct QuoteData: Decodable {
        var text: String = ""
        var caption: String = ""
        var alignment: String = "left"
        var textLength: Int = 0
        var captionLength: Int = 0
        enum CodingKeys: String, CodingKey {
            case text, caption, alignment
            case textLength = "text_length"
            case captionLength = "caption_length"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            text = c.decodeLossyString(forKey: .text)
            caption = c.decodeLossyString(forKey: .caption)
            alignment = c.decodeLossyString(forKey: .alignment, default: "left")
            textLength = c.decodeLossyInt(forKey: .textLength, default: text.count)
            captionLength = c.decodeLossyInt(forKey: .captionLength, default: caption.count)
        }
    }

    private struct ListData: Decodable {
        var style: String = "unordered"
        var items: [String] = []
        var itemCount: Int = 0
        enum CodingKeys: String, CodingKey {
            case style, items
            case itemCount = "item_count"
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            style = c.decodeLossyString(forKey: .style, default: "unordered")
            items = c.decodeLossyArray(String.self, forKey: .items)
            itemCount = c.decodeLossyInt(forKey: .itemCount, default: items.count)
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
            let text = data?.text ?? ""
            presentation = .heading(text: text, level: data?.level ?? 2)
            isTruncatedByServer = (data?.textLength ?? 0) > text.count
        case "paragraph":
            let data = try? c.decodeIfPresent(TextData.self, forKey: .data)
            let text = data?.text ?? ""
            presentation = .paragraph(text)
            isTruncatedByServer = (data?.textLength ?? 0) > text.count
        case "quote":
            let data = try? c.decodeIfPresent(QuoteData.self, forKey: .data)
            let text = data?.text ?? ""
            let caption = data?.caption ?? ""
            presentation = .quote(text: text, caption: caption, alignment: data?.alignment ?? "left")
            isTruncatedByServer = (data?.textLength ?? 0) > text.count || (data?.captionLength ?? 0) > caption.count
        case "list":
            let data = try? c.decodeIfPresent(ListData.self, forKey: .data)
            let items = data?.items ?? []
            presentation = .list(style: data?.style ?? "unordered", items: items)
            isTruncatedByServer = (data?.itemCount ?? 0) > items.count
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
struct ArticleMediaItem: Codable, Sendable, Hashable, Identifiable {
    var id: String
    var hash: String
    var url: String
    var width: Int
    var height: Int

    var imageURL: URL? { URL(string: url) }
    /// Raw width/height ratio used by APK `ArticleMediaLayout` (`>= 1.2` = landscape).
    var rawAspectRatio: Double {
        guard width > 0, height > 0 else { return 16.0 / 9.0 }
        return Double(width) / Double(height)
    }
    /// Width/height for SwiftUI `aspectRatio(_:contentMode:)`, clamped so
    /// extreme panoramic or tall images stay readable in the article stream.
    var aspectRatio: Double {
        guard width > 0, height > 0 else { return 16.0 / 9.0 }
        let ratio = Double(width) / Double(height)
        return min(max(ratio, 0.6), 2.2)
    }

    enum CodingKeys: String, CodingKey { case id, hash, url, width, height }

    init(id: String, hash: String = "", url: String, width: Int, height: Int) {
        self.id = id
        self.hash = hash
        self.url = url
        self.width = width
        self.height = height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyString(forKey: .id)
        hash = c.decodeLossyString(forKey: .hash)
        url = c.decodeLossyString(forKey: .url)
        width = c.decodeLossyInt(forKey: .width)
        height = c.decodeLossyInt(forKey: .height)
    }
}

/// Link/video preview of an embed block (AnixDart `ArticleEmbedBlock`).
/// `embed` is the provider's embed payload and may be null for plain links;
/// it is never executed — the view offers the `url` as an explicit link.
struct ArticleEmbed: Codable, Sendable, Hashable {
    var hash: String = ""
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
        case hash, url, embed, image, title, service, description, width, height
        case siteName = "site_name"
    }

    init(
        hash: String = "",
        url: String = "",
        embed: String = "",
        image: String = "",
        title: String = "",
        service: String = "",
        siteName: String = "",
        description: String = "",
        width: Int = 0,
        height: Int = 0
    ) {
        self.hash = hash
        self.url = url
        self.embed = embed
        self.image = image
        self.title = title
        self.service = service
        self.siteName = siteName
        self.description = description
        self.width = width
        self.height = height
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = c.decodeLossyString(forKey: .hash)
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
    var coverAnimation: String?
    var avatarAnimation: String?
    var isBlog: Bool = false
    var permission: Int = 0
    var isVerified: Bool = false
    var isCommentingEnabled: Bool = true
    var isArticleSuggestionEnabled: Bool = false
    var blogProfileId: Int?
    var badgeName: String?
    var badgeUrl: String?

    var avatarURL: URL? { avatar.flatMap { URL(string: $0) } }
    var avatarAnimationURL: URL? { avatarAnimation.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var coverAnimationURL: URL? { coverAnimation.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var badgeImageURL: URL? { badgeUrl.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var isAdministratorOrHigher: Bool { permission >= 1 }
    var isCreator: Bool { permission == 2 }

    enum CodingKeys: String, CodingKey {
        case id, title, cover, avatar, permission
        case details = "description"
        case coverAnimation = "cover_animation"
        case avatarAnimation = "avatar_animation"
        case isBlog = "is_blog"
        case isVerified = "is_verified"
        case isCommentingEnabled = "is_commenting_enabled"
        case isArticleSuggestionEnabled = "is_article_suggestion_enabled"
        case blogProfileId = "blog_profile_id"
        case badgeName = "badge_name"
        case badgeUrl = "badge_url"
        case channelBadgeName = "channel_badge_name"
        case channelBadgeUrl = "channel_badge_url"
    }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let refID = try? single.decode(Int.self) {
            id = refID
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        cover = try? c.decodeIfPresent(String.self, forKey: .cover)
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
        coverAnimation = try? c.decodeIfPresent(String.self, forKey: .coverAnimation)
        avatarAnimation = try? c.decodeIfPresent(String.self, forKey: .avatarAnimation)
        isBlog = c.decodeDefault(Bool.self, forKey: .isBlog, default: false)
        permission = c.decodeLossyInt(forKey: .permission)
        isVerified = c.decodeDefault(Bool.self, forKey: .isVerified, default: false)
        isCommentingEnabled = c.decodeDefault(Bool.self, forKey: .isCommentingEnabled, default: true)
        isArticleSuggestionEnabled = c.decodeDefault(Bool.self, forKey: .isArticleSuggestionEnabled, default: false)
        blogProfileId = try? c.decodeIfPresent(Int.self, forKey: .blogProfileId)
        badgeName = (try? c.decodeIfPresent(String.self, forKey: .channelBadgeName))
            ?? (try? c.decodeIfPresent(String.self, forKey: .badgeName))
        badgeUrl = (try? c.decodeIfPresent(String.self, forKey: .channelBadgeUrl))
            ?? (try? c.decodeIfPresent(String.self, forKey: .badgeUrl))
    }
}

/// A full channel (AnixDart `Channel`): subscriptions list, channel page.
struct FeedChannel: Decodable, Sendable, Hashable, Identifiable {
    var id: Int
    var title: String = ""
    var details: String = ""
    var cover: String?
    var avatar: String?
    var coverAnimation: String?
    var avatarAnimation: String?
    var permission: Int = 0
    var articleCount: Int = 0
    var subscriberCount: Int = 0
    var creationDate: Int = 0
    var lastArticleDate: Int = 0
    var recentArticleCount: Int = 0
    var isBlog: Bool = false
    var isVerified: Bool = false
    var isCommentingEnabled: Bool = true
    var isArticleSuggestionEnabled: Bool = false
    var isDeleted: Bool = false
    var isSubscribed: Bool = false
    var isMuted: Bool = false
    var isNotificationsEnabled: Bool? = nil
    var isBlocked: Bool = false
    var isPermBlocked: Bool = false
    var blockReason: String?
    var blockExpireDate: Int?
    var isCreator: Bool = false
    var blogProfileId: Int?
    var badgeName: String?
    var badgeUrl: String?

    var avatarURL: URL? { avatar.flatMap { URL(string: $0) } }
    var avatarAnimationURL: URL? { avatarAnimation.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var coverURL: URL? { cover.flatMap { URL(string: $0) } }
    var coverAnimationURL: URL? { coverAnimation.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var badgeImageURL: URL? { badgeUrl.flatMap { $0.isEmpty ? nil : URL(string: $0) } }
    var isAdministratorOrHigher: Bool { permission >= 1 || isCreator }
    var notificationsEnabledOrDefault: Bool { isNotificationsEnabled ?? true }
    var blogOrChannelId: Int { (isBlog ? blogProfileId : nil) ?? id }
    var roleTitle: String {
        if isBlog { return "Личный блог" }
        if isCreator || permission == 2 { return "Создатель" }
        if permission == 1 { return "Администратор" }
        return "Подписчик"
    }

    var compact: FeedChannelCompact {
        FeedChannelCompact(
            id: id,
            title: title,
            details: details,
            cover: cover,
            avatar: avatar,
            coverAnimation: coverAnimation,
            avatarAnimation: avatarAnimation,
            isBlog: isBlog,
            permission: permission,
            isVerified: isVerified,
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled,
            blogProfileId: blogProfileId,
            badgeName: badgeName,
            badgeUrl: badgeUrl
        )
    }

    enum CodingKeys: String, CodingKey {
        case id, title, cover, avatar, permission
        case details = "description"
        case coverAnimation = "cover_animation"
        case avatarAnimation = "avatar_animation"
        case articleCount = "article_count"
        case subscriberCount = "subscriber_count"
        case creationDate = "creation_date"
        case lastArticleDate = "last_article_date"
        case recentArticleCount = "recent_article_count"
        case isBlog = "is_blog"
        case isVerified = "is_verified"
        case isCommentingEnabled = "is_commenting_enabled"
        case isArticleSuggestionEnabled = "is_article_suggestion_enabled"
        case isDeleted = "is_deleted"
        case isSubscribed = "is_subscribed"
        case isMuted = "is_muted"
        case isNotificationsEnabled = "is_notifications_enabled"
        case isBlocked = "is_blocked"
        case isPermBlocked = "is_perm_blocked"
        case blockReason = "block_reason"
        case blockExpireDate = "block_expire_date"
        case isCreator = "is_creator"
        case blogProfileId = "blog_profile_id"
        case badgeName = "channel_badge_name"
        case badgeUrl = "channel_badge_url"
    }

    init(
        id: Int,
        title: String = "",
        details: String = "",
        cover: String? = nil,
        avatar: String? = nil,
        coverAnimation: String? = nil,
        avatarAnimation: String? = nil,
        permission: Int = 0,
        articleCount: Int = 0,
        subscriberCount: Int = 0,
        creationDate: Int = 0,
        lastArticleDate: Int = 0,
        recentArticleCount: Int = 0,
        isBlog: Bool = false,
        isVerified: Bool = false,
        isCommentingEnabled: Bool = true,
        isArticleSuggestionEnabled: Bool = false,
        isDeleted: Bool = false,
        isSubscribed: Bool = false,
        isMuted: Bool = false,
        isNotificationsEnabled: Bool? = nil,
        isBlocked: Bool = false,
        isPermBlocked: Bool = false,
        blockReason: String? = nil,
        blockExpireDate: Int? = nil,
        isCreator: Bool = false,
        blogProfileId: Int? = nil,
        badgeName: String? = nil,
        badgeUrl: String? = nil
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.cover = cover
        self.avatar = avatar
        self.coverAnimation = coverAnimation
        self.avatarAnimation = avatarAnimation
        self.permission = permission
        self.articleCount = articleCount
        self.subscriberCount = subscriberCount
        self.creationDate = creationDate
        self.lastArticleDate = lastArticleDate
        self.recentArticleCount = recentArticleCount
        self.isBlog = isBlog
        self.isVerified = isVerified
        self.isCommentingEnabled = isCommentingEnabled
        self.isArticleSuggestionEnabled = isArticleSuggestionEnabled
        self.isDeleted = isDeleted
        self.isSubscribed = isSubscribed
        self.isMuted = isMuted
        self.isNotificationsEnabled = isNotificationsEnabled
        self.isBlocked = isBlocked
        self.isPermBlocked = isPermBlocked
        self.blockReason = blockReason
        self.blockExpireDate = blockExpireDate
        self.isCreator = isCreator || permission == 2
        self.blogProfileId = blogProfileId
        self.badgeName = badgeName
        self.badgeUrl = badgeUrl
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        cover = try? c.decodeIfPresent(String.self, forKey: .cover)
        avatar = try? c.decodeIfPresent(String.self, forKey: .avatar)
        coverAnimation = try? c.decodeIfPresent(String.self, forKey: .coverAnimation)
        avatarAnimation = try? c.decodeIfPresent(String.self, forKey: .avatarAnimation)
        permission = c.decodeLossyInt(forKey: .permission)
        articleCount = c.decodeLossyInt(forKey: .articleCount)
        subscriberCount = c.decodeLossyInt(forKey: .subscriberCount)
        creationDate = c.decodeLossyInt(forKey: .creationDate)
        lastArticleDate = c.decodeLossyInt(forKey: .lastArticleDate)
        recentArticleCount = c.decodeLossyInt(forKey: .recentArticleCount)
        isBlog = c.decodeDefault(Bool.self, forKey: .isBlog, default: false)
        isVerified = c.decodeDefault(Bool.self, forKey: .isVerified, default: false)
        isCommentingEnabled = c.decodeDefault(Bool.self, forKey: .isCommentingEnabled, default: true)
        isArticleSuggestionEnabled = c.decodeDefault(Bool.self, forKey: .isArticleSuggestionEnabled, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        isSubscribed = c.decodeDefault(Bool.self, forKey: .isSubscribed, default: false)
        isMuted = c.decodeDefault(Bool.self, forKey: .isMuted, default: false)
        isNotificationsEnabled = try? c.decodeIfPresent(Bool.self, forKey: .isNotificationsEnabled)
        isBlocked = c.decodeDefault(Bool.self, forKey: .isBlocked, default: false)
        isPermBlocked = c.decodeDefault(Bool.self, forKey: .isPermBlocked, default: false)
        blockReason = try? c.decodeIfPresent(String.self, forKey: .blockReason)
        blockExpireDate = try? c.decodeIfPresent(Int.self, forKey: .blockExpireDate)
        let explicitCreator = c.decodeDefault(Bool.self, forKey: .isCreator, default: false)
        isCreator = explicitCreator || permission == 2
        blogProfileId = try? c.decodeIfPresent(Int.self, forKey: .blogProfileId)
        badgeName = try? c.decodeIfPresent(String.self, forKey: .badgeName)
        badgeUrl = try? c.decodeIfPresent(String.self, forKey: .badgeUrl)
    }
}

/// `POST channel/notifications/disable/{id}` and `.../enable/{id}` (Anixart 11).
struct ChannelNotificationsResponse: Decodable, Sendable {
    static let channelNotFoundCode = 2
    static let subscriptionNotExistsCode = 3

    var code: Int = 0
    var isNotificationsEnabled: Bool = false
    var isArticleNotificationsEnabled: Bool = false

    enum CodingKeys: String, CodingKey {
        case code
        case isNotificationsEnabled = "is_notifications_enabled"
        case isArticleNotificationsEnabled = "is_article_notifications_enabled"
    }

    init(
        code: Int = 0,
        isNotificationsEnabled: Bool = false,
        isArticleNotificationsEnabled: Bool = false
    ) {
        self.code = code
        self.isNotificationsEnabled = isNotificationsEnabled
        self.isArticleNotificationsEnabled = isArticleNotificationsEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        isNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isNotificationsEnabled, default: false)
        isArticleNotificationsEnabled = c.decodeDefault(Bool.self, forKey: .isArticleNotificationsEnabled, default: false)
    }

    static func errorMessage(for code: Int) -> String {
        switch code {
        case channelNotFoundCode:
            "Канал или блог не найден."
        case subscriptionNotExistsCode:
            "Сначала подпишитесь на канал, чтобы управлять его уведомлениями."
        default:
            "Не удалось изменить настройки уведомлений (код \(code))."
        }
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
