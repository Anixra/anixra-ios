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

struct EpisodeUpdate: Codable, Sendable, Hashable {
    var date: Int = 0
    var episodeName: String = ""
    var sourceId: Int = 0
    var sourceName: String = ""
    var typeId: Int = 0
    var typeName: String = ""

    enum CodingKeys: String, CodingKey {
        case date = "last_episode_update_date"
        case episodeName = "last_episode_update_name"
        case sourceId = "last_episode_source_update_id"
        case sourceName = "last_episode_source_update_name"
        case typeId = "last_episode_type_update_id"
        case typeNameCamel = "lastEpisodeTypeUpdateName"
        case typeNameSnake = "last_episode_type_update_name"
    }

    init(
        date: Int = 0,
        episodeName: String = "",
        sourceId: Int = 0,
        sourceName: String = "",
        typeId: Int = 0,
        typeName: String = ""
    ) {
        self.date = date
        self.episodeName = episodeName
        self.sourceId = sourceId
        self.sourceName = sourceName
        self.typeId = typeId
        self.typeName = typeName
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.decodeLossyInt(forKey: .date)
        episodeName = c.decodeLossyString(forKey: .episodeName)
        sourceId = c.decodeLossyInt(forKey: .sourceId)
        sourceName = c.decodeLossyString(forKey: .sourceName)
        typeId = c.decodeLossyInt(forKey: .typeId)
        let camel = c.decodeLossyString(forKey: .typeNameCamel)
        typeName = camel.isEmpty ? c.decodeLossyString(forKey: .typeNameSnake) : camel
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encode(episodeName, forKey: .episodeName)
        try c.encode(sourceId, forKey: .sourceId)
        try c.encode(sourceName, forKey: .sourceName)
        try c.encode(typeId, forKey: .typeId)
        try c.encode(typeName, forKey: .typeNameCamel)
    }

    /// Compact summary matching Android's bottom Watch bar: `"10 серия · AniLiberty (Kodik)"`.
    var summaryLine: String? {
        let ep = episodeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let dub = typeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let src = sourceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let right: String
        if !dub.isEmpty && !src.isEmpty {
            right = "\(dub) (\(src))"
        } else {
            right = dub.isEmpty ? src : dub
        }
        let parts = [ep, right].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func isRecent(relativeTo now: Date = Date()) -> Bool {
        guard date > 0 else { return false }
        let seconds = abs(now.timeIntervalSince1970 - Double(date))
        return seconds <= 14 * 86_400
    }

    func matchesDubber(_ dubber: Dubber, now: Date = Date()) -> Bool {
        typeId > 0 && typeId == dubber.id && isRecent(relativeTo: now)
    }

    func matchesSource(_ source: VideoSource, now: Date = Date()) -> Bool {
        sourceId > 0 && sourceId == source.id && isRecent(relativeTo: now)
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
    var noteBackgroundColorLight: String? = nil
    var noteTextColorLight: String? = nil
    var noteBackgroundColorDark: String? = nil
    var noteTextColorDark: String? = nil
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
    var ageRating: Int = 0
    var relatedCount: Int = 0
    var collectionCount: Int = 0
    var isThirdPartyPlatformsDisabled: Bool = false
    var canTorlookSearch: Bool = false
    var restrictionNote: String? = nil
    var episodeLastUpdate: EpisodeUpdate? = nil
    var lastViewEpisode: Episode? = nil
    var lastViewEpisodeName: String? = nil
    var lastViewEpisodeTypeName: String? = nil
    var lastViewTimestamp: Int = 0

    var title: String { titleRu.isEmpty ? titleOriginal : titleRu }
    var imageURL: URL? { URL(string: image) }
    var genreList: [String] {
        (genres ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// Mirrors Android's `ReleaseWatchAccess` 5-state watch routing table.
    enum WatchAccess: Sendable, Equatable {
        case announcement
        case blocked
        case disabled
        case officialPlatformsOnly
        case available
    }

    var watchAccess: WatchAccess {
        if status?.id == 3 || statusId == 3 {
            return .announcement
        }
        if isViewBlocked {
            return .blocked
        }
        if isPlayDisabled {
            return .disabled
        }
        if isThirdPartyPlatformsDisabled {
            return .officialPlatformsOnly
        }
        return .available
    }

    var ageRatingLabel: String? {
        switch ageRating {
        case 1: "0+"
        case 2: "6+"
        case 3: "12+"
        case 4: "16+"
        case 5: "18+"
        default: isAdult ? "18+" : nil
        }
    }

    var seasonName: String? {
        switch season {
        case 1: "Зима"
        case 2: "Весна"
        case 3: "Лето"
        case 4: "Осень"
        default: nil
        }
    }

    var seasonAndYearLabel: String? {
        let trimmedYear = year?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch (seasonName, trimmedYear.isEmpty ? nil : trimmedYear) {
        case let (s?, y?): return "\(s) \(y)"
        case let (s?, nil): return s
        case let (nil, y?): return y
        case (nil, nil): return nil
        }
    }

    var countryWithFlag: String? {
        guard let raw = country?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        let flag: String
        if lower.contains("япон") || lower.contains("japan") {
            flag = "🇯🇵 "
        } else if lower.contains("кита") || lower.contains("china") {
            flag = "🇨🇳 "
        } else if lower.contains("коре") || lower.contains("korea") {
            flag = "🇰🇷 "
        } else if lower.contains("сша") || lower.contains("usa") || lower.contains("америк") {
            flag = "🇺🇸 "
        } else if lower.contains("росси") || lower.contains("russia") {
            flag = "🇷🇺 "
        } else if lower.contains("франц") || lower.contains("france") {
            flag = "🇫🇷 "
        } else {
            flag = ""
        }
        return "\(flag)\(raw)"
    }

    enum CodingKeys: String, CodingKey {
        case id, poster, image, country, genres, studio, source, author, director, description, note, category, status, season, broadcast, duration, rating, grade, related
        case titleRu = "title_ru"
        case titleOriginal = "title_original"
        case titleAlt = "title_alt"
        case noteBackgroundColorLight = "note_background_color_light"
        case noteTextColorLight = "note_text_color_light"
        case noteBackgroundColorDark = "note_background_color_dark"
        case noteTextColorDark = "note_text_color_dark"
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
        case myVote = "my_vote"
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
        case ageRating = "age_rating"
        case relatedCount = "related_count"
        case collectionCount = "collection_count"
        case isThirdPartyPlatformsDisabled = "is_third_party_platforms_disabled"
        case canTorlookSearch = "can_torlook_search"
        case restrictionNote = "restriction_note"
        case episodeLastUpdate = "episode_last_update"
        case lastViewEpisode = "last_view_episode"
        case lastViewEpisodeName = "last_view_episode_name"
        case lastViewEpisodeTypeName = "last_view_episode_type_name"
        case lastViewTimestamp = "last_view_timestamp"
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
        noteBackgroundColorLight = try? c.decodeIfPresent(String.self, forKey: .noteBackgroundColorLight)
        noteTextColorLight = try? c.decodeIfPresent(String.self, forKey: .noteTextColorLight)
        noteBackgroundColorDark = try? c.decodeIfPresent(String.self, forKey: .noteBackgroundColorDark)
        noteTextColorDark = try? c.decodeIfPresent(String.self, forKey: .noteTextColorDark)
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
        let myVote = try? c.decodeIfPresent(Int.self, forKey: .myVote)
        let legacyVote = try? c.decodeIfPresent(Int.self, forKey: .yourVote)
        let resolvedVote = myVote ?? legacyVote
        yourVote = (resolvedVote ?? 0) > 0 ? resolvedVote : nil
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
        ageRating = c.decodeLossyInt(forKey: .ageRating)
        relatedCount = c.decodeLossyInt(forKey: .relatedCount)
        collectionCount = c.decodeLossyInt(forKey: .collectionCount)
        isThirdPartyPlatformsDisabled = c.decodeDefault(Bool.self, forKey: .isThirdPartyPlatformsDisabled, default: false)
        canTorlookSearch = c.decodeDefault(Bool.self, forKey: .canTorlookSearch, default: false)
        restrictionNote = try? c.decodeIfPresent(String.self, forKey: .restrictionNote)
        episodeLastUpdate = try? c.decodeIfPresent(EpisodeUpdate.self, forKey: .episodeLastUpdate)
        lastViewEpisode = try? c.decodeIfPresent(Episode.self, forKey: .lastViewEpisode)
        lastViewEpisodeName = try? c.decodeIfPresent(String.self, forKey: .lastViewEpisodeName)
        lastViewEpisodeTypeName = try? c.decodeIfPresent(String.self, forKey: .lastViewEpisodeTypeName)
        lastViewTimestamp = c.decodeLossyInt(forKey: .lastViewTimestamp)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(poster, forKey: .poster)
        try c.encode(image, forKey: .image)
        try c.encode(titleRu, forKey: .titleRu)
        try c.encode(titleOriginal, forKey: .titleOriginal)
        try c.encodeIfPresent(titleAlt, forKey: .titleAlt)
        try c.encodeIfPresent(year, forKey: .year)
        try c.encodeIfPresent(country, forKey: .country)
        try c.encodeIfPresent(genres, forKey: .genres)
        try c.encodeIfPresent(studio, forKey: .studio)
        try c.encodeIfPresent(source, forKey: .source)
        try c.encodeIfPresent(author, forKey: .author)
        try c.encodeIfPresent(director, forKey: .director)
        try c.encode(description, forKey: .description)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(noteBackgroundColorLight, forKey: .noteBackgroundColorLight)
        try c.encodeIfPresent(noteTextColorLight, forKey: .noteTextColorLight)
        try c.encodeIfPresent(noteBackgroundColorDark, forKey: .noteBackgroundColorDark)
        try c.encodeIfPresent(noteTextColorDark, forKey: .noteTextColorDark)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encode(statusId, forKey: .statusId)
        try c.encode(season, forKey: .season)
        try c.encode(broadcast, forKey: .broadcast)
        try c.encode(duration, forKey: .duration)
        try c.encode(rating, forKey: .rating)
        try c.encode(grade, forKey: .grade)
        try c.encode(voteCount, forKey: .voteCount)
        try c.encode(favoritesCount, forKey: .favoritesCount)
        try c.encode(watchingCount, forKey: .watchingCount)
        try c.encode(vote1Count, forKey: .vote1Count)
        try c.encode(vote2Count, forKey: .vote2Count)
        try c.encode(vote3Count, forKey: .vote3Count)
        try c.encode(vote4Count, forKey: .vote4Count)
        try c.encode(vote5Count, forKey: .vote5Count)
        try c.encodeIfPresent(yourVote, forKey: .myVote)
        try c.encode(commentCount, forKey: .commentCount)
        try c.encode(planCount, forKey: .planCount)
        try c.encode(completedCount, forKey: .completedCount)
        try c.encode(holdOnCount, forKey: .holdOnCount)
        try c.encode(droppedCount, forKey: .droppedCount)
        try c.encodeIfPresent(episodesTotal, forKey: .episodesTotal)
        try c.encodeIfPresent(episodesReleased, forKey: .episodesReleased)
        try c.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try c.encode(screenshots, forKey: .screenshots)
        try c.encode(screenshotImages, forKey: .screenshotImages)
        try c.encode(screenshotAnimations, forKey: .screenshotAnimations)
        try c.encodeIfPresent(related, forKey: .related)
        try c.encode(relatedReleases, forKey: .relatedReleases)
        try c.encode(recommendedReleases, forKey: .recommendedReleases)
        try c.encode(previewComments, forKey: .previewComments)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encode(isPlayDisabled, forKey: .isPlayDisabled)
        try c.encode(isViewBlocked, forKey: .isViewBlocked)
        try c.encode(isAdult, forKey: .isAdult)
        try c.encode(isDeleted, forKey: .isDeleted)
        try c.encodeIfPresent(profileListStatus, forKey: .profileListStatus)
        try c.encode(ageRating, forKey: .ageRating)
        try c.encode(relatedCount, forKey: .relatedCount)
        try c.encode(collectionCount, forKey: .collectionCount)
        try c.encode(isThirdPartyPlatformsDisabled, forKey: .isThirdPartyPlatformsDisabled)
        try c.encode(canTorlookSearch, forKey: .canTorlookSearch)
        try c.encodeIfPresent(restrictionNote, forKey: .restrictionNote)
        try c.encodeIfPresent(episodeLastUpdate, forKey: .episodeLastUpdate)
        try c.encodeIfPresent(lastViewEpisode, forKey: .lastViewEpisode)
        try c.encodeIfPresent(lastViewEpisodeName, forKey: .lastViewEpisodeName)
        try c.encodeIfPresent(lastViewEpisodeTypeName, forKey: .lastViewEpisodeTypeName)
        try c.encode(lastViewTimestamp, forKey: .lastViewTimestamp)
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
