import Foundation

// MARK: - Release Video Categories & Appeals (ReleaseVideoApi / ReleaseVideoAppealApi)

struct ReleaseVideoCategory: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String

    enum CodingKeys: String, CodingKey { case id, name }

    init(id: Int = 0, name: String = "") {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
    }
}

struct ReleaseVideoCategoriesResponse: Decodable, Sendable, Equatable {
    var code: Int = 0
    var categories: [ReleaseVideoCategory] = []

    enum CodingKeys: String, CodingKey { case code, categories }

    init(code: Int = 0, categories: [ReleaseVideoCategory] = []) {
        self.code = code
        self.categories = categories
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        categories = c.decodeLossyArray(ReleaseVideoCategory.self, forKey: .categories)
    }
}

/// Jackson serializes `ReleaseVideoAppealRequest` getters without `@JsonProperty`,
/// so keys are camelCase (`releaseId`, `title`, `categoryId`, `url`).
struct ReleaseVideoAppealRequest: Encodable, Sendable, Equatable {
    var releaseId: Int
    var title: String
    var categoryId: Int
    var url: String
}

struct ReleaseVideoAppealResponse: Decodable, Sendable, Equatable {
    var code: Int = 0

    enum CodingKeys: String, CodingKey { case code }

    init(code: Int = 0) {
        self.code = code
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
    }

    static func errorMessage(for code: Int) -> String {
        switch code {
        case 2: "Некорректный релиз."
        case 3: "Некорректное название видео."
        case 4: "Выберите категорию видео."
        case 5: "Укажите корректную ссылку на видео (YouTube и др.)."
        case 6: "Заявка с этим видео уже отправлена."
        case 7: "Слишком много заявок. Попробуйте позже."
        case 8: "Вы не являетесь автором этой заявки."
        case 9: "Заявка не найдена."
        case 10: "Подача видео временно отключена."
        default: "Не удалось отправить заявку (код \(code))."
        }
    }
}

// MARK: - Episode Report (ReportApi: POST report/episode)

struct EpisodeReportPayload: Encodable, Sendable, Equatable {
    var releaseId: Int
    var sourceId: Int
    var position: Int
    var name: String
    var url: String
    var iframe: Bool
    var isFiller: Bool
    var isWatched: Bool

    enum CodingKeys: String, CodingKey {
        case releaseId
        case sourceId
        case position
        case name
        case url
        case iframe
        case isFiller = "is_filler"
        case isWatched = "is_watched"
    }
}

struct EpisodeReportRequest: Encodable, Sendable, Equatable {
    var entityId: EpisodeReportPayload
    var message: String
    var reason: Int

    enum CodingKeys: String, CodingKey {
        case entityId = "entity_id"
        case message
        case reason
    }
}

// MARK: - Server Bookmarks Export (ExportApi: POST export/bookmarks)

/// Jackson serializes `BookmarksExportRequest` getter without `@JsonProperty`,
/// so the key is camelCase `bookmarksExportProfileLists`.
struct BookmarksExportRequest: Encodable, Sendable, Equatable {
    var bookmarksExportProfileLists: [Int]
}

struct BookmarksExportResponse: Decodable, Sendable {
    var code: Int = 0
    var releases: [AnimeRelease] = []

    enum CodingKeys: String, CodingKey { case code, releases }

    init(code: Int = 0, releases: [AnimeRelease] = []) {
        self.code = code
        self.releases = releases
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        releases = c.decodeLossyArray(AnimeRelease.self, forKey: .releases)
    }

    static func errorMessage(for code: Int) -> String {
        switch code {
        case 2: "Выберите хотя бы один список для экспорта."
        case 3: "Некорректные параметры экспорта."
        default: "Не удалось экспортировать закладки (код \(code))."
        }
    }
}

// MARK: - Account Health Enforcements & Appeals (ProfileHealthApi)

struct ProfileEnforcementItem: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var type: String
    var reason: String
    var creationTimestamp: Int
    var expirationTimestamp: Int?
    var appealType: String
    var appealStatus: String
    var appealProcessMessage: String?
    var appealSubmitTimestamp: Int?
    var appealExpiresTimestamp: Int?
    var appealProcessTimestamp: Int?
    var revocationTimestamp: Int?
    var isRevoked: Bool

    var canSubmitMessageAppeal: Bool {
        appealType.uppercased() == "MESSAGE"
            && appealStatus.uppercased() == "NOT_SUBMITTED"
            && !isRevoked
    }

    var localizedTypeTitle: String {
        switch type {
        case "profile_ban": "Блокировка аккаунта"
        case "channel_suspension": "Ограничение блога"
        case "channel_mute": "Мут в блоге"
        case "collection_edit": "Правка коллекции"
        case "article_edit": "Правка записи"
        case "release_comment_edit": "Комментарий к релизу"
        case "collection_comment_edit": "Комментарий к коллекции"
        case "article_comment_edit": "Комментарий к записи"
        default: "Ограничение"
        }
    }

    var localizedAppealStatus: String {
        switch appealStatus.uppercased() {
        case "NOT_SUBMITTED": "Не подана"
        case "SUBMITTED": "На рассмотрении"
        case "ACCEPTED": "Принята"
        case "REJECTED": "Отклонена"
        default: "Недоступна"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, type, reason
        case creationTimestamp = "creation_timestamp"
        case expirationTimestamp = "expiration_timestamp"
        case appealType = "appeal_type"
        case appealStatus = "appeal_status"
        case appealProcessMessage = "appeal_process_message"
        case appealSubmitTimestamp = "appeal_submit_timestamp"
        case appealExpiresTimestamp = "appeal_expires_timestamp"
        case appealProcessTimestamp = "appeal_process_timestamp"
        case revocationTimestamp = "revocation_timestamp"
        case isRevoked = "is_revoked"
    }

    init(
        id: Int = 0,
        type: String = "",
        reason: String = "",
        creationTimestamp: Int = 0,
        expirationTimestamp: Int? = nil,
        appealType: String = "NOT_AVAILABLE",
        appealStatus: String = "NOT_SUBMITTED",
        appealProcessMessage: String? = nil,
        appealSubmitTimestamp: Int? = nil,
        appealExpiresTimestamp: Int? = nil,
        appealProcessTimestamp: Int? = nil,
        revocationTimestamp: Int? = nil,
        isRevoked: Bool = false
    ) {
        self.id = id
        self.type = type
        self.reason = reason
        self.creationTimestamp = creationTimestamp
        self.expirationTimestamp = expirationTimestamp
        self.appealType = appealType
        self.appealStatus = appealStatus
        self.appealProcessMessage = appealProcessMessage
        self.appealSubmitTimestamp = appealSubmitTimestamp
        self.appealExpiresTimestamp = appealExpiresTimestamp
        self.appealProcessTimestamp = appealProcessTimestamp
        self.revocationTimestamp = revocationTimestamp
        self.isRevoked = isRevoked
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        type = c.decodeLossyString(forKey: .type)
        reason = c.decodeLossyString(forKey: .reason)
        creationTimestamp = c.decodeLossyInt(forKey: .creationTimestamp)
        expirationTimestamp = try? c.decodeIfPresent(Int.self, forKey: .expirationTimestamp)
        appealType = c.decodeLossyString(forKey: .appealType)
        appealStatus = c.decodeLossyString(forKey: .appealStatus)
        appealProcessMessage = try? c.decodeIfPresent(String.self, forKey: .appealProcessMessage)
        appealSubmitTimestamp = try? c.decodeIfPresent(Int.self, forKey: .appealSubmitTimestamp)
        appealExpiresTimestamp = try? c.decodeIfPresent(Int.self, forKey: .appealExpiresTimestamp)
        appealProcessTimestamp = try? c.decodeIfPresent(Int.self, forKey: .appealProcessTimestamp)
        revocationTimestamp = try? c.decodeIfPresent(Int.self, forKey: .revocationTimestamp)
        isRevoked = c.decodeDefault(Bool.self, forKey: .isRevoked, default: false)
    }
}

struct ProfileEnforcementDetailResponse: Decodable, Sendable {
    var code: Int = 0
    var enforcement: ProfileEnforcementItem?

    enum CodingKeys: String, CodingKey { case code, enforcement }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        enforcement = try? c.decodeIfPresent(ProfileEnforcementItem.self, forKey: .enforcement)
    }
}

struct ProfileEnforcementAppealRequest: Encodable, Sendable, Equatable {
    var message: String
}
