import Foundation

/// `GET discover/hub` — the only Discover endpoint that answers a guest.
/// It bundles every section of the screen in one response, so the tab opens
/// with one request. Recommendations are filled only for a signed-in token.
struct DiscoverHub: Codable, Sendable {
    var code: Int = 0
    var interesting: [DiscoverInteresting] = []
    var recommendations: [AnimeRelease] = []
    var watching: [AnimeRelease] = []
    var discussing: [AnimeRelease] = []
    var collections: [DiscoverCollection] = []
    var comments: [ReleaseComment] = []
    var recommendationsPage = 0
    var collectionsPage = 0
    var collectionsPageCount = 0

    enum CodingKeys: String, CodingKey {
        case code, interesting, recommendations, watching, discussing, collections, comments
        case recommendationsPage = "recommendations_page"
        case collectionsPage = "collections_page"
        case collectionsPageCount = "collections_page_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        interesting = c.decodeDefault([DiscoverInteresting].self, forKey: .interesting, default: [])
        recommendations = c.decodeDefault([AnimeRelease].self, forKey: .recommendations, default: [])
        watching = c.decodeDefault([AnimeRelease].self, forKey: .watching, default: [])
        discussing = c.decodeDefault([AnimeRelease].self, forKey: .discussing, default: [])
        collections = c.decodeDefault([DiscoverCollection].self, forKey: .collections, default: [])
        comments = c.decodeDefault([ReleaseComment].self, forKey: .comments, default: [])
        recommendationsPage = c.decodeLossyInt(forKey: .recommendationsPage)
        collectionsPage = c.decodeLossyInt(forKey: .collectionsPage)
        collectionsPageCount = c.decodeLossyInt(forKey: .collectionsPageCount)
    }
}

/// A banner card. `type == 1` carries a release id in `action`; the other
/// types are editorial banners without a screen we can open yet.
struct DiscoverInteresting: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var title: String
    var details: String
    var image: String
    var action: String
    var type: Int
    var isHidden: Bool

    var imageURL: URL? { URL(string: image) }
    var releaseID: Int? { type == 1 ? Int(action) : nil }

    enum CodingKeys: String, CodingKey {
        case id, title, image, action, type
        case details = "description"
        case isHidden = "is_hidden"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        image = c.decodeLossyString(forKey: .image)
        action = c.decodeLossyString(forKey: .action)
        type = c.decodeLossyInt(forKey: .type)
        isHidden = c.decodeDefault(Bool.self, forKey: .isHidden, default: false)
    }
}

struct DiscoverCollection: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var title: String
    var details: String
    var image: String
    var releaseCount: Int
    var favoritesCount: Int
    var commentCount: Int
    var isPrivate: Bool
    var creator: ProfileSnippet?
    var releasesPreview: [AnimeRelease]

    var imageURL: URL? { URL(string: image) }

    enum CodingKeys: String, CodingKey {
        case id, title, image, creator
        case details = "description"
        case releaseCount = "release_count"
        case favoritesCount = "favorites_count"
        case commentCount = "comment_count"
        case isPrivate = "is_private"
        case releasesPreview = "releases_preview"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        image = c.decodeLossyString(forKey: .image)
        releaseCount = c.decodeLossyInt(forKey: .releaseCount)
        favoritesCount = c.decodeLossyInt(forKey: .favoritesCount)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        isPrivate = c.decodeDefault(Bool.self, forKey: .isPrivate, default: false)
        creator = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .creator)
        releasesPreview = c.decodeDefault([AnimeRelease].self, forKey: .releasesPreview, default: [])
    }
}

/// A recent comment from the hub. The nested release is enough to open the
/// title it was written under.
struct ReleaseComment: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var message: String
    var timestamp: Int
    var profile: ProfileSnippet?
    var release: AnimeRelease?

    enum CodingKeys: String, CodingKey {
        case id, message, timestamp, profile, release
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        message = c.decodeLossyString(forKey: .message)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
        profile = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .profile)
        release = try? c.decodeIfPresent(AnimeRelease.self, forKey: .release)
    }
}
