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
