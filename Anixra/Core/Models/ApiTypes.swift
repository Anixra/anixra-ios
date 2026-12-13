import Foundation

struct APIResult: Codable, Sendable { var code: Int }

struct ConfigToggles: Codable, Sendable {
    var kodikVideoLinksUrl: String?
    var apiUrl: String?
    var apiAltUrl: String?
}

struct ConfigUrls: Codable, Sendable {
    var apiUrls: [String]
    var shouldUseMirrorUrls: Bool
    var googleAuthAvailable: Bool
    var telegramAuthAvailable: Bool
    var yandexAuthAvailable: Bool
    var vkAuthAvailable: Bool
    var consentRequired: Bool

    enum CodingKeys: String, CodingKey {
        case apiUrls = "api_urls"
        case shouldUseMirrorUrls = "should_use_mirror_urls"
        case googleAuthAvailable = "google_auth_available"
        case telegramAuthAvailable = "telegram_auth_available"
        case yandexAuthAvailable = "yandex_auth_available"
        case vkAuthAvailable = "vk_auth_available"
        case consentRequired = "consent_required"
    }
}

struct Profile: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var login: String
    var avatar: String
    var avatarAnimation: String?
    var status: String?

    var avatarURL: URL? { URL(string: avatar) }
    var avatarAnimationURL: URL? { avatarAnimation.flatMap { $0.isEmpty ? nil : URL(string: $0) } }

    enum CodingKeys: String, CodingKey {
        case id, login, avatar, status
        case avatarAnimation = "avatar_animation"
    }

    init(id: Int, login: String, avatar: String, avatarAnimation: String? = nil, status: String?) {
        self.id = id
        self.login = login
        self.avatar = avatar
        self.avatarAnimation = avatarAnimation
        self.status = status
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        login = c.decodeLossyString(forKey: .login)
        avatar = c.decodeLossyString(forKey: .avatar)
        avatarAnimation = try? c.decodeIfPresent(String.self, forKey: .avatarAnimation)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
    }
}

struct ProfileToken: Codable, Sendable {
    var id: Int
    var token: String
}

struct SignInResponse: Codable, Sendable {
    var code: Int
    var profile: Profile?
    var profileToken: ProfileToken?
}

struct QrAuthResponse: Codable, Sendable {
    var code: Int
    var key: String?
    var secret: String?
    var pin: String?
    var expiresIn: Int?
    var pollInterval: Int?
    var status: Int?
    var profile: Profile?
    var profileToken: ProfileToken?
    var attemptsLeft: Int?

    enum CodingKeys: String, CodingKey {
        case code, key, secret, pin, status, profile, profileToken
        case expiresIn = "expires_in"
        case pollInterval = "poll_interval"
        case attemptsLeft = "attempts_left"
    }
}

struct FilterRequest: Codable, Sendable, Hashable {
    var country: String?
    var categoryId: Int?
    var genres: [String] = []
    var genresMode: Int?
    var isGenresExcludeModeEnabled = false
    var profileListExclusions: [Int] = []
    var types: [Int] = []
    var studio: String?
    var source: String?
    var startYear: Int?
    var endYear: Int?
    var season: Int?
    var episodesFrom: Int?
    var episodesTo: Int?
    var episodeDurationFrom: Int?
    var episodeDurationTo: Int?
    var statusId: Int?
    var ageRatings: [Int] = []
    var sort: Int = 0

    init() {}

    enum CodingKeys: String, CodingKey {
        case country, genres, studio, source, season, sort
        case categoryId = "category_id"
        case genresMode = "genres_mode"
        case isGenresExcludeModeEnabled = "is_genres_exclude_mode_enabled"
        case profileListExclusions = "profile_list_exclusions"
        case types, startYear = "start_year", endYear = "end_year"
        case episodesFrom = "episodes_from", episodesTo = "episodes_to"
        case episodeDurationFrom = "episode_duration_from"
        case episodeDurationTo = "episode_duration_to"
        case statusId = "status_id"
        case ageRatings = "age_ratings"
    }
}

struct SearchRequest: Codable, Sendable {
    var query: String
    var searchBy: Int = 0

    enum CodingKeys: String, CodingKey { case query, searchBy }
}

extension FilterRequest {
    var hasValidYearRange: Bool {
        guard let startYear, let endYear else { return true }
        return startYear <= endYear
    }

    /// A stable, order-independent fingerprint used as a snapshot cache key.
    /// `hashValue` is seeded per process, so it must never be persisted or
    /// compared across launches; this string can be.
    var canonicalFingerprint: String {
        func ints(_ values: [Int]) -> String {
            values.sorted().map(String.init).joined(separator: "|")
        }
        func opt(_ value: Int?) -> String { value.map(String.init) ?? "" }
        func fields(_ values: [String]) -> String {
            values.map { "\($0.utf8.count):\($0)" }.joined()
        }
        func text(_ value: String?) -> String {
            value.map { "some:\($0)" } ?? "nil"
        }
        return fields([
            text(country),
            opt(categoryId),
            fields(genres.sorted()),
            opt(genresMode),
            isGenresExcludeModeEnabled ? "1" : "0",
            ints(profileListExclusions),
            ints(types),
            text(studio),
            text(source),
            opt(startYear),
            opt(endYear),
            opt(season),
            opt(episodesFrom),
            opt(episodesTo),
            opt(episodeDurationFrom),
            opt(episodeDurationTo),
            opt(statusId),
            ints(ageRatings),
            String(sort),
        ])
    }
}
