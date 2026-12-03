import Foundation

// MARK: - Profile

/// `GET profile/{id}` returns the profile together with a flag that says
/// whether the token belongs to it. Guest requests work for any id; the
/// private fields simply stay empty.
struct ProfileDetailResponse: Decodable, Sendable {
    var code: Int = 0
    var profile: ProfileDetail?
    var isMyProfile = false

    enum CodingKeys: String, CodingKey {
        case code, profile
        case isMyProfile = "is_my_profile"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        profile = try? c.decodeIfPresent(ProfileDetail.self, forKey: .profile)
        isMyProfile = c.decodeDefault(Bool.self, forKey: .isMyProfile, default: false)
    }
}

/// Decode-only: the profile is rendered, never re-encoded. `votes` and
/// `releases` are read from the payload but kept out of the stored shape, so
/// `Codable` synthesis would reject them.
struct ProfileDetail: Decodable, Sendable, Identifiable {
    var id: Int
    var login: String
    var avatar: String
    var status: String
    var ratingScore: Int
    var isVerified: Bool
    var isSponsor: Bool
    var isOnline: Bool
    var isPrivate: Bool
    var isCountsHidden: Bool
    var registerDate: Int

    var watchingCount: Int
    var planCount: Int
    var completedCount: Int
    var holdOnCount: Int
    var droppedCount: Int
    var favoriteCount: Int
    var collectionCount: Int
    var friendCount: Int
    var commentCount: Int
    var videoCount: Int
    var watchedEpisodeCount: Int
    var badgeCount: Int
    var watchedTime: Int
    var subscriptionCount: Int
    var friendStatus: Int?
    var watchDynamics: [WatchDynamicsEntry]

    var badge: ProfileBadge?
    var badgesPreview: [ProfileBadge]
    var friendsPreview: [ProfileFriend]
    var collectionsPreview: [ProfileCollection]
    var history: [AnimeRelease]
    var preferredGenres: [ProfilePreference]
    var preferredAudiences: [ProfilePreference]
    var preferredThemes: [ProfilePreference]

    var avatarURL: URL? { URL(string: avatar) }

    /// The five Anixart list states, in the order the official profile shows
    /// them: watching, planned, completed, postponed, dropped.
    var listCounts: [ProfileCount] {
        [
            ProfileCount(title: "Смотрю", value: watchingCount, status: 1),
            ProfileCount(title: "В планах", value: planCount, status: 2),
            ProfileCount(title: "Просмотрено", value: completedCount, status: 3),
            ProfileCount(title: "Отложено", value: holdOnCount, status: 4),
            ProfileCount(title: "Брошено", value: droppedCount, status: 5),
        ]
    }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar, status, badge, history, votes
        case ratingScore = "rating_score"
        case isVerified = "is_verified"
        case isSponsor = "is_sponsor"
        case isOnline = "is_online"
        case isPrivate = "is_private"
        case isCountsHidden = "is_counts_hidden"
        case registerDate = "register_date"
        case watchingCount = "watching_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
        case favoriteCount = "favorite_count"
        case collectionCount = "collection_count"
        case friendCount = "friend_count"
        case commentCount = "comment_count"
        case videoCount = "video_count"
        case watchedEpisodeCount = "watched_episode_count"
        case badgeCount = "badge_count"
        case watchedTime = "watched_time"
        case subscriptionCount = "subscription_count"
        case friendStatus = "friend_status"
        case watchDynamics = "watch_dynamics"
        case badgesPreview = "badges_preview"
        case friendsPreview = "friends_preview"
        case collectionsPreview = "collections_preview"
        case preferredGenres = "preferred_genres"
        case preferredAudiences = "preferred_audiences"
        case preferredThemes = "preferred_themes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
        status = c.decodeLossyString(forKey: .status)
        ratingScore = c.decodeLossyInt(forKey: .ratingScore)
        isVerified = c.decodeDefault(Bool.self, forKey: .isVerified, default: false)
        isSponsor = c.decodeDefault(Bool.self, forKey: .isSponsor, default: false)
        isOnline = c.decodeDefault(Bool.self, forKey: .isOnline, default: false)
        isPrivate = c.decodeDefault(Bool.self, forKey: .isPrivate, default: false)
        isCountsHidden = c.decodeDefault(Bool.self, forKey: .isCountsHidden, default: false)
        registerDate = c.decodeLossyInt(forKey: .registerDate)

        watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        planCount = c.decodeLossyInt(forKey: .planCount)
        completedCount = c.decodeLossyInt(forKey: .completedCount)
        holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        droppedCount = c.decodeLossyInt(forKey: .droppedCount)
        favoriteCount = c.decodeLossyInt(forKey: .favoriteCount)
        collectionCount = c.decodeLossyInt(forKey: .collectionCount)
        friendCount = c.decodeLossyInt(forKey: .friendCount)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        videoCount = c.decodeLossyInt(forKey: .videoCount)
        watchedEpisodeCount = c.decodeLossyInt(forKey: .watchedEpisodeCount)
        badgeCount = c.decodeLossyInt(forKey: .badgeCount)
        watchedTime = c.decodeLossyInt(forKey: .watchedTime)
        subscriptionCount = c.decodeLossyInt(forKey: .subscriptionCount)
        friendStatus = try? c.decodeIfPresent(Int.self, forKey: .friendStatus)
        watchDynamics = c.decodeLossyArray(WatchDynamicsEntry.self, forKey: .watchDynamics)

        badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
        badgesPreview = c.decodeLossyArray(ProfileBadge.self, forKey: .badgesPreview)
        friendsPreview = c.decodeLossyArray(ProfileFriend.self, forKey: .friendsPreview)
        collectionsPreview = c.decodeLossyArray(ProfileCollection.self, forKey: .collectionsPreview)
        history = c.decodeLossyArray(AnimeRelease.self, forKey: .history)
        preferredGenres = c.decodeLossyArray(ProfilePreference.self, forKey: .preferredGenres)
        preferredAudiences = c.decodeLossyArray(ProfilePreference.self, forKey: .preferredAudiences)
        preferredThemes = c.decodeLossyArray(ProfilePreference.self, forKey: .preferredThemes)
    }
}

struct ProfileBadge: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String
    var details: String
    var rarity: String?
    var image: String
    var imagePreview: String
    var imageSmall: String

    /// Badge artwork is stored in several sizes. The preview PNG decodes on
    /// every iOS version, while the large asset is often WebP.
    var artworkURL: URL? {
        for candidate in [imagePreview, imageSmall, image] where !candidate.isEmpty {
            if let url = URL(string: candidate) { return url }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, rarity
        case details = "description"
        case image = "image_url"
        case imagePreview = "image_preview_url"
        case imageSmall = "image_small_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
        details = c.decodeLossyString(forKey: .details)
        rarity = try? c.decodeIfPresent(String.self, forKey: .rarity)
        image = c.decodeLossyString(forKey: .image)
        imagePreview = c.decodeLossyString(forKey: .imagePreview)
        imageSmall = c.decodeLossyString(forKey: .imageSmall)
    }
}

struct ProfileFriend: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var login: String
    var avatar: String
    var friendCount: Int
    var isOnline: Bool
    var isVerified: Bool
    var isSponsor: Bool
    var friendStatus: Int?
    var badgeID: Int?
    var badgeName: String?
    var badgeURL: String?

    var avatarURL: URL? { URL(string: avatar) }
    var badgeImageURL: URL? { badgeURL.flatMap { $0.isEmpty ? nil : URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar
        case friendCount = "friend_count"
        case isOnline = "is_online"
        case isVerified = "is_verified"
        case isSponsor = "is_sponsor"
        case friendStatus = "friend_status"
        case badgeID = "badge_id"
        case badgeName = "badge_name"
        case badgeURL = "badge_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
        friendCount = c.decodeLossyInt(forKey: .friendCount)
        isOnline = c.decodeDefault(Bool.self, forKey: .isOnline, default: false)
        isVerified = c.decodeDefault(Bool.self, forKey: .isVerified, default: false)
        isSponsor = c.decodeDefault(Bool.self, forKey: .isSponsor, default: false)
        friendStatus = try? c.decodeIfPresent(Int.self, forKey: .friendStatus)
        badgeID = try? c.decodeIfPresent(Int.self, forKey: .badgeID)
        badgeName = try? c.decodeIfPresent(String.self, forKey: .badgeName)
        badgeURL = try? c.decodeIfPresent(String.self, forKey: .badgeURL)
    }
}

struct ProfileSnippet: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var login: String
    var avatar: String

    var avatarURL: URL? { URL(string: avatar) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
    }
}

struct ProfileCollection: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var title: String
    var details: String
    var image: String
    var releaseCount: Int
    var favoritesCount: Int
    var commentCount: Int
    var creator: ProfileSnippet?
    var releasesPreview: [AnimeRelease]

    var imageURL: URL? { URL(string: image) }

    enum CodingKeys: String, CodingKey {
        case id, title, image, creator, releases
        case details = "description"
        case releaseCount = "release_count"
        case favoritesCount = "favorites_count"
        case commentCount = "comment_count"
        case releasesPreview = "releases_preview"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        details = c.decodeLossyString(forKey: .details)
        image = c.decodeLossyString(forKey: .image)
        favoritesCount = c.decodeLossyInt(forKey: .favoritesCount)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        creator = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .creator)
        // `collections_preview` carries no `release_count` and may put bare
        // release ids into `releases`; only real objects survive the lossy
        // decode. A preview from either key is better than an empty card.
        let preview = c.decodeLossyArray(AnimeRelease.self, forKey: .releasesPreview)
        let full = c.decodeLossyArray(AnimeRelease.self, forKey: .releases)
        let chosen = preview.isEmpty ? full : preview
        releasesPreview = chosen
        releaseCount = max(c.decodeLossyInt(forKey: .releaseCount), chosen.count)
    }
}

struct ProfilePreference: Codable, Sendable, Identifiable, Hashable {
    var name: String
    var percentage: Int

    var id: String { name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.decodeLossyString(forKey: .name)
        percentage = c.decodeLossyInt(forKey: .percentage)
    }
}

/// One tile of the profile counters grid.
struct ProfileCount: Identifiable, Hashable {
    let title: String
    let value: Int
    let status: Int

    var id: String { title }
}

/// One day of `watch_dynamics` in `GET profile/{id}` (DOCS_API §18).
/// Entries arrive out of order; consumers sort by `timestamp`.
struct WatchDynamicsEntry: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var day: Int
    var count: Int
    var timestamp: Int

    var date: Date { Date(timeIntervalSince1970: TimeInterval(timestamp)) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        day = c.decodeLossyInt(forKey: .day)
        count = c.decodeLossyInt(forKey: .count)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
    }

    enum CodingKeys: String, CodingKey {
        case id, day, count, timestamp
    }
}

/// `GET /profile/{id}/badge/list` (DOCS_API §18): sections with their
/// badges, plus `recent` and `showcased` rails.
struct ProfileBadgeSectionsResponse: Decodable, Sendable {
    var code: Int = 0
    var sections: [ProfileBadgeSection] = []
    var recent: [ProfileBadge] = []
    var showcased: [ProfileBadge] = []
    var totalCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case code, sections, recent, showcased
        case totalCount = "total_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        sections = c.decodeLossyArray(ProfileBadgeSection.self, forKey: .sections)
        recent = c.decodeLossyArray(ProfileBadge.self, forKey: .recent)
        showcased = c.decodeLossyArray(ProfileBadge.self, forKey: .showcased)
        totalCount = c.decodeLossyInt(forKey: .totalCount)
    }
}

struct ProfileBadgeSection: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var title: String
    var count: Int
    var content: [ProfileBadge]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        count = c.decodeLossyInt(forKey: .count)
        content = c.decodeLossyArray(ProfileBadge.self, forKey: .content)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, count, content
    }
}

/// One item of `GET /video/profile/{id}/{page}` (DOCS_API §18). The guest
/// probe returned an empty page, so every field is decoded lossy and the
/// nested release/profile/category/hosting stay optional snippets.
struct ProfileVideo: Decodable, Sendable, Identifiable {
    var id: Int
    var title: String
    var image: String
    var url: String
    var playerURL: String
    var timestamp: Int
    var isFavorite: Bool
    var favoritesCount: Int
    var release: AnimeRelease?
    var categoryName: String

    var imageURL: URL? { URL(string: image) }
    var playableURL: URL? {
        for candidate in [playerURL, url] where !candidate.isEmpty {
            if let url = URL(string: candidate) { return url }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id, title, image, url, release, timestamp
        case playerURL = "player_url"
        case isFavorite = "is_favorite"
        case favoritesCount = "favorites_count"
        case category
    }

    private enum CategoryKeys: String, CodingKey {
        case name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        title = c.decodeLossyString(forKey: .title)
        image = c.decodeLossyString(forKey: .image)
        url = c.decodeLossyString(forKey: .url)
        playerURL = c.decodeLossyString(forKey: .playerURL)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
        isFavorite = c.decodeDefault(Bool.self, forKey: .isFavorite, default: false)
        favoritesCount = c.decodeLossyInt(forKey: .favoritesCount)
        release = try? c.decodeIfPresent(AnimeRelease.self, forKey: .release)
        if let category = try? c.nestedContainer(keyedBy: CategoryKeys.self, forKey: .category) {
            categoryName = category.decodeLossyString(forKey: .name)
        } else {
            categoryName = ""
        }
    }
}
