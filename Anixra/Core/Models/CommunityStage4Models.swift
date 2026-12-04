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
