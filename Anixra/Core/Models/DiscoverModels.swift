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
        interesting = c.decodeLossyArray(DiscoverInteresting.self, forKey: .interesting)
        recommendations = c.decodeLossyArray(AnimeRelease.self, forKey: .recommendations)
        watching = c.decodeLossyArray(AnimeRelease.self, forKey: .watching)
        discussing = c.decodeLossyArray(AnimeRelease.self, forKey: .discussing)
        collections = c.decodeLossyArray(DiscoverCollection.self, forKey: .collections)
        comments = c.decodeLossyArray(ReleaseComment.self, forKey: .comments)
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
    var imageAnimation: String? = nil
    var action: String
    var type: Int
    var isHidden: Bool

    var imageURL: URL? { URL(string: image) }
    var animationURL: URL? {
        guard let imageAnimation, !imageAnimation.isEmpty else { return nil }
        return URL(string: imageAnimation)
    }
    var releaseID: Int? { type == 1 ? Int(action) : nil }

    enum CodingKeys: String, CodingKey {
        case id, title, image, action, type
        case details = "description"
        case imageAnimation = "image_animation"
        case isHidden = "is_hidden"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        image = c.decodeLossyString(forKey: .image)
        imageAnimation = try? c.decodeIfPresent(String.self, forKey: .imageAnimation)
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
        releasesPreview = c.decodeLossyArray(AnimeRelease.self, forKey: .releasesPreview)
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
    var vote: Int = 0
    var voteCount: Int = 0
    var likesCount: Int = 0
    var replyCount: Int = 0
    var parentCommentId: Int?
    var postedAtEpisode: Int?
    var isSpoiler: Bool = false
    var isEdited: Bool = false
    var isDeleted: Bool = false
    var isReply: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, message, timestamp, profile, release, vote
        case voteCount = "vote_count"
        case likesCount = "likes_count"
        case replyCount = "reply_count"
        case parentCommentId = "parent_comment_id"
        case postedAtEpisode = "posted_at_episode"
        case isSpoiler = "is_spoiler"
        case isEdited = "is_edited"
        case isDeleted = "is_deleted"
        case isReply = "is_reply"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        message = c.decodeLossyString(forKey: .message)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
        profile = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .profile)
        release = try? c.decodeIfPresent(AnimeRelease.self, forKey: .release)
        vote = c.decodeLossyInt(forKey: .vote)
        voteCount = c.decodeLossyInt(forKey: .voteCount)
        likesCount = c.decodeLossyInt(forKey: .likesCount)
        replyCount = c.decodeLossyInt(forKey: .replyCount)
        parentCommentId = try? c.decodeIfPresent(Int.self, forKey: .parentCommentId)
        postedAtEpisode = try? c.decodeIfPresent(Int.self, forKey: .postedAtEpisode)
        isSpoiler = c.decodeDefault(Bool.self, forKey: .isSpoiler, default: false)
        isEdited = c.decodeDefault(Bool.self, forKey: .isEdited, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        isReply = c.decodeDefault(Bool.self, forKey: .isReply, default: false)
    }
}

/// `GET /collection/{id}` — verified live 03.12.2026 on 366143: `code=0`,
/// `release_count=100`, `releases=[]`, preview of 3. The detail carries
/// metadata only; the full list comes from `collectionReleases`.
struct CollectionDetailResponse: Decodable, Sendable {
    var code: Int = 0
    var collection: CollectionDetail?
    var watchingCount = 0
    var planCount = 0
    var completedCount = 0
    var holdOnCount = 0
    var droppedCount = 0

    enum CodingKeys: String, CodingKey {
        case code, collection
        case watchingCount = "watching_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        collection = try? c.decodeIfPresent(CollectionDetail.self, forKey: .collection)
        watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        planCount = c.decodeLossyInt(forKey: .planCount)
        completedCount = c.decodeLossyInt(forKey: .completedCount)
        holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        droppedCount = c.decodeLossyInt(forKey: .droppedCount)
    }
}

/// Metadata of one collection. `releases` in the detail payload is empty;
/// `releasesPreview` is at most a preview — never the full list.
struct CollectionDetail: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var title: String
    var details: String
    var image: String
    var releaseCount: Int
    var favoritesCount: Int
    var commentCount: Int
    var isPrivate: Bool
    var isDeleted: Bool
    var isFavorite: Bool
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
        case isDeleted = "is_deleted"
        case isFavorite = "is_favorite"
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
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        isFavorite = c.decodeDefault(Bool.self, forKey: .isFavorite, default: false)
        creator = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .creator)
        releasesPreview = c.decodeLossyArray(AnimeRelease.self, forKey: .releasesPreview)
    }
}
