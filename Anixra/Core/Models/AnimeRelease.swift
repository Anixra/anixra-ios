import Foundation

struct ReleaseCategory: Codable, Sendable, Hashable {
    var id: Int = 0
    var name: String = ""

    init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        if let value = try? decoder.singleValueContainer().decode(Int.self) {
            id = value
            name = ""
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.decodeLossyInt(forKey: .id)
        name = container.decodeLossyString(forKey: .name)
    }
}

struct ReleaseStatus: Codable, Sendable, Hashable {
    var id: Int = 0
    var name: String = ""
}

struct RelatedInfo: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var name: String = ""
    var nameRu: String = ""
    var description: String?
    var image: String = ""
    var images: [String]?
    var releaseCount: Int = 0
    var coverAnimation: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description, image, images
        case nameRu = "name_ru"
        case releaseCount = "release_count"
        case coverAnimation = "cover_animation"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.decodeLossyInt(forKey: .id)
        name = container.decodeLossyString(forKey: .name)
        nameRu = container.decodeLossyString(forKey: .nameRu)
        description = try? container.decodeIfPresent(String.self, forKey: .description)
        image = container.decodeLossyString(forKey: .image)
        images = try? container.decodeIfPresent([String].self, forKey: .images)
        releaseCount = container.decodeLossyInt(forKey: .releaseCount)
        coverAnimation = try? container.decodeIfPresent(String.self, forKey: .coverAnimation)
    }
}

struct AnimeRelease: Codable, Sendable, Hashable, Identifiable {
    var id: Int
    var poster: String?
    var image: String
    var titleRu: String
    var titleOriginal: String
    var titleAlt: String?
    var year: String?
    var country: String?
    var genres: String?
    var studio: String?
    var source: String?
    var author: String?
    var director: String?
    var description: String
    var note: String?
    var category: ReleaseCategory?
    var status: ReleaseStatus?
    var statusId: Int
    var season: Int
    var broadcast: Int
    var duration: Int
    var rating: Double
    var grade: Double
    var voteCount: Int
    var favoritesCount: Int
    var watchingCount: Int
    var vote1Count: Int
    var vote2Count: Int
    var vote3Count: Int
    var vote4Count: Int
    var vote5Count: Int
    var yourVote: Int?
    var commentCount: Int
    var planCount: Int
    var completedCount: Int
    var holdOnCount: Int
    var droppedCount: Int
    var episodesTotal: Int?
    var episodesReleased: Int?
    var releaseDate: String?
    var screenshots: [String] = []
    var screenshotImages: [String]
    var screenshotAnimations: [String]
    var related: RelatedInfo?
    var relatedReleases: [AnimeRelease]
    var recommendedReleases: [AnimeRelease]
    var previewComments: [ReleaseComment]
    var isFavorite: Bool
    var isPlayDisabled: Bool
    var isViewBlocked: Bool
    var isAdult: Bool
    var isDeleted: Bool
    var profileListStatus: Int?

    var title: String { titleRu.isEmpty ? titleOriginal : titleRu }
    var imageURL: URL? { URL(string: image) }
    var genreList: [String] {
        (genres ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    enum CodingKeys: String, CodingKey {
        case id, poster, image, country, genres, studio, source, author, director, description, note, category, status, season, broadcast, duration, rating, grade, related
        case titleRu = "title_ru"
        case titleOriginal = "title_original"
        case titleAlt = "title_alt"
        case year, statusId = "status_id"
        case voteCount = "vote_count"
        case favoritesCount = "favorites_count"
        case watchingCount = "watching_count"
        case vote1Count = "vote_1_count"
        case vote2Count = "vote_2_count"
        case vote3Count = "vote_3_count"
        case vote4Count = "vote_4_count"
        case vote5Count = "vote_5_count"
        case yourVote = "your_vote"
        case commentCount = "comment_count"
        case planCount = "plan_count"
        case completedCount = "completed_count"
        case holdOnCount = "hold_on_count"
        case droppedCount = "dropped_count"
        case episodesTotal = "episodes_total"
        case episodesReleased = "episodes_released"
        case releaseDate = "release_date"
        case screenshotImages = "screenshot_images"
        case screenshotAnimations = "screenshot_animations"
        case screenshots
        case relatedReleases = "related_releases"
        case recommendedReleases = "recommended_releases"
        case previewComments = "comments"
        case isFavorite = "is_favorite"
        case isPlayDisabled = "is_play_disabled"
        case isViewBlocked = "is_view_blocked"
        case isAdult = "is_adult"
        case isDeleted = "is_deleted"
        case profileListStatus = "profile_list_status"
    }

    init(id: Int, titleRu: String, titleOriginal: String = "", image: String = "") {
        self.id = id
        self.titleRu = titleRu
        self.titleOriginal = titleOriginal
        self.image = image
        poster = nil
        titleAlt = nil
        year = nil
        country = nil
        genres = nil
        studio = nil
        source = nil
        author = nil
        director = nil
        description = ""
        note = nil
        category = nil
        status = nil
        statusId = 0
        season = 0
        broadcast = 0
        duration = 0
        rating = 0
        grade = 0
        voteCount = 0
        favoritesCount = 0
        watchingCount = 0
        vote1Count = 0
        vote2Count = 0
        vote3Count = 0
        vote4Count = 0
        vote5Count = 0
        yourVote = nil
        commentCount = 0
        planCount = 0
        completedCount = 0
        holdOnCount = 0
        droppedCount = 0
        episodesTotal = nil
        episodesReleased = nil
        releaseDate = nil
        screenshotImages = []
        screenshotAnimations = []
        screenshots = []
        related = nil
        relatedReleases = []
        recommendedReleases = []
        previewComments = []
        isFavorite = false
        isPlayDisabled = false
        isViewBlocked = false
        isAdult = false
        isDeleted = false
        profileListStatus = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        poster = try? c.decodeIfPresent(String.self, forKey: .poster)
        image = c.decodeLossyString(forKey: .image)
        titleRu = c.decodeLossyString(forKey: .titleRu)
        titleOriginal = c.decodeLossyString(forKey: .titleOriginal)
        titleAlt = try? c.decodeIfPresent(String.self, forKey: .titleAlt)
        if let year = try? c.decodeIfPresent(String.self, forKey: .year) {
            self.year = year
        } else if let year = try? c.decodeIfPresent(Int.self, forKey: .year) {
            self.year = String(year)
        } else {
            year = nil
        }
        country = try? c.decodeIfPresent(String.self, forKey: .country)
        genres = try? c.decodeIfPresent(String.self, forKey: .genres)
        studio = try? c.decodeIfPresent(String.self, forKey: .studio)
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        author = try? c.decodeIfPresent(String.self, forKey: .author)
        director = try? c.decodeIfPresent(String.self, forKey: .director)
        description = c.decodeLossyString(forKey: .description)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
        category = try? c.decodeIfPresent(ReleaseCategory.self, forKey: .category)
        status = try? c.decodeIfPresent(ReleaseStatus.self, forKey: .status)
        statusId = c.decodeLossyInt(forKey: .statusId)
        season = c.decodeLossyInt(forKey: .season)
        broadcast = c.decodeLossyInt(forKey: .broadcast)
        duration = c.decodeLossyInt(forKey: .duration)
        rating = c.decodeLossyDouble(forKey: .rating)
        grade = c.decodeLossyDouble(forKey: .grade)
        voteCount = c.decodeLossyInt(forKey: .voteCount)
        favoritesCount = c.decodeLossyInt(forKey: .favoritesCount)
        watchingCount = c.decodeLossyInt(forKey: .watchingCount)
        vote1Count = c.decodeLossyInt(forKey: .vote1Count)
        vote2Count = c.decodeLossyInt(forKey: .vote2Count)
        vote3Count = c.decodeLossyInt(forKey: .vote3Count)
        vote4Count = c.decodeLossyInt(forKey: .vote4Count)
        vote5Count = c.decodeLossyInt(forKey: .vote5Count)
        yourVote = try? c.decodeIfPresent(Int.self, forKey: .yourVote)
        commentCount = c.decodeLossyInt(forKey: .commentCount)
        planCount = c.decodeLossyInt(forKey: .planCount)
        completedCount = c.decodeLossyInt(forKey: .completedCount)
        holdOnCount = c.decodeLossyInt(forKey: .holdOnCount)
        droppedCount = c.decodeLossyInt(forKey: .droppedCount)
        episodesTotal = try? c.decodeIfPresent(Int.self, forKey: .episodesTotal)
        episodesReleased = try? c.decodeIfPresent(Int.self, forKey: .episodesReleased)
        releaseDate = try? c.decodeIfPresent(String.self, forKey: .releaseDate)
        screenshotImages = c.decodeDefault([String].self, forKey: .screenshotImages, default: [])
        screenshotAnimations = c.decodeDefault([String].self, forKey: .screenshotAnimations, default: [])
        screenshots = c.decodeDefault([String].self, forKey: .screenshots, default: [])
        related = try? c.decodeIfPresent(RelatedInfo.self, forKey: .related)
        relatedReleases = c.decodeDefault([AnimeRelease].self, forKey: .relatedReleases, default: [])
        recommendedReleases = c.decodeDefault([AnimeRelease].self, forKey: .recommendedReleases, default: [])
        previewComments = c.decodeLossyArray(ReleaseComment.self, forKey: .previewComments)
        isFavorite = c.decodeDefault(Bool.self, forKey: .isFavorite, default: false)
        isPlayDisabled = c.decodeDefault(Bool.self, forKey: .isPlayDisabled, default: false)
        isViewBlocked = c.decodeDefault(Bool.self, forKey: .isViewBlocked, default: false)
        isAdult = c.decodeDefault(Bool.self, forKey: .isAdult, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        profileListStatus = try? c.decodeIfPresent(Int.self, forKey: .profileListStatus)
    }
}

struct ReleaseResponse: Codable, Sendable {
    var code: Int
    var release: AnimeRelease?
}

struct Page<Response: Decodable & Sendable>: Decodable, Sendable {
    var code: Int = 0
    var content: [Response]
    var totalCount: Int = 0
    var totalPageCount: Int = 0
    var currentPage: Int = 0

    enum CodingKeys: String, CodingKey {
        case code, content
        case totalCount = "total_count"
        case totalPageCount = "total_page_count"
        case currentPage = "current_page"
    }

    init(
        code: Int = 0,
        content: [Response],
        totalCount: Int = 0,
        totalPageCount: Int = 0,
        currentPage: Int = 0
    ) {
        self.code = code
        self.content = content
        self.totalCount = totalCount
        self.totalPageCount = totalPageCount
        self.currentPage = currentPage
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        content = (try? c.decodeIfPresent([Response].self, forKey: .content)) ?? []
        totalCount = c.decodeLossyInt(forKey: .totalCount)
        totalPageCount = c.decodeLossyInt(forKey: .totalPageCount)
        currentPage = c.decodeLossyInt(forKey: .currentPage)
    }
}

struct SearchResponse: Codable, Sendable {
    var code: Int
    var related: RelatedInfo?
    var releases: [AnimeRelease]
}

struct ScheduleResponse: Codable, Sendable {
    var code: Int
    var monday: [AnimeRelease]
    var tuesday: [AnimeRelease]
    var wednesday: [AnimeRelease]
    var thursday: [AnimeRelease]
    var friday: [AnimeRelease]
    var saturday: [AnimeRelease]
    var sunday: [AnimeRelease]

    func releases(for weekday: Int) -> [AnimeRelease] {
        switch weekday {
        case 1: sunday
        case 2: monday
        case 3: tuesday
        case 4: wednesday
        case 5: thursday
        case 6: friday
        default: saturday
        }
    }
}
