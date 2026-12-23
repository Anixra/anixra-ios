import Foundation
import SwiftUI

// MARK: - Profile 3.0 Roles, Badges, Comments & Showcase Models

struct ProfileRoleBadge: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String
    var color: String

    enum CodingKeys: String, CodingKey { case id, name, color }

    init(id: Int, name: String, color: String = "") {
        self.id = id
        self.name = name
        self.color = color
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
        color = c.decodeLossyString(forKey: .color)
    }

    var tintColor: Color {
        Color.anixraHex(color) ?? .accentColor
    }
}

struct ProfileRoleMember: Decodable, Sendable, Identifiable {
    var id: Int
    var profile: ProfileFriend?

    enum CodingKeys: String, CodingKey { case id, profile }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        if let nested = try? c.decodeIfPresent(ProfileFriend.self, forKey: .profile) {
            profile = nested
        } else if let flat = try? ProfileFriend(from: decoder), flat.id > 0 {
            profile = flat
            if id == 0 { id = flat.id }
        }
    }
}

struct ProfileBadgeAward: Codable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String
    var details: String
    var trigger: String? = nil
    var releaseId: Int?
    var releaseTitle: String? = nil
    var releaseImage: String? = nil
    var episodeName: String? = nil
    var profileListStatus: Int? = nil
    var imageUrl: String
    var isUnique: Bool
    var timestamp: Int

    var artworkURL: URL? {
        if !imageUrl.isEmpty, let url = URL(string: imageUrl) { return url }
        if let releaseImage, !releaseImage.isEmpty, let url = URL(string: releaseImage) { return url }
        return nil
    }

    var displayTitle: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch trigger?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "CLAIM_CODE": return "Получен по коду или ссылке"
        case "MANUAL": return "Выдан командой Anixart"
        case "EPISODE_WATCHED": return "Просмотр серии"
        case "PROFILE_LIST_ADD", "LIST_ADD", "LIST": return "Добавление в список"
        default: return ""
        }
    }

    var displaySubtitle: String? {
        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let upper = trigger?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if upper == "EPISODE_WATCHED" {
            let parts = [releaseTitle, episodeName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !parts.isEmpty {
                return "Просмотр: " + parts.joined(separator: " — ")
            }
        }
        if let statusID = profileListStatus, let status = BookmarkStatus(rawValue: statusID) {
            if let releaseTitle, !releaseTitle.isEmpty {
                return "\(releaseTitle) · в списке «\(status.title)»"
            }
            return "В списке «\(status.title)»"
        }
        if let releaseTitle, !releaseTitle.isEmpty {
            return releaseTitle
        }
        return nil
    }

    var hasVisibleContent: Bool {
        !displayTitle.isEmpty || displaySubtitle != nil || releaseId != nil
    }

    enum CodingKeys: String, CodingKey {
        case id, name, timestamp, trigger
        case details = "description"
        case releaseId = "release_id"
        case releaseTitle = "release_title"
        case releaseImage = "release_image"
        case episodeName = "episode_name"
        case profileListStatus = "profile_list_status"
        case imageUrl = "image_url"
        case isUnique = "is_unique"
    }

    init(
        id: Int = 0,
        name: String = "",
        details: String = "",
        trigger: String? = nil,
        releaseId: Int? = nil,
        releaseTitle: String? = nil,
        releaseImage: String? = nil,
        episodeName: String? = nil,
        profileListStatus: Int? = nil,
        imageUrl: String = "",
        isUnique: Bool = false,
        timestamp: Int = 0
    ) {
        self.id = id
        self.name = name
        self.details = details
        self.trigger = trigger
        self.releaseId = releaseId
        self.releaseTitle = releaseTitle
        self.releaseImage = releaseImage
        self.episodeName = episodeName
        self.profileListStatus = profileListStatus
        self.imageUrl = imageUrl
        self.isUnique = isUnique
        self.timestamp = timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
        details = c.decodeLossyString(forKey: .details)
        trigger = try? c.decodeIfPresent(String.self, forKey: .trigger)
        let rid = try? c.decodeIfPresent(Int.self, forKey: .releaseId)
        releaseId = (rid ?? 0) > 0 ? rid : nil
        releaseTitle = try? c.decodeIfPresent(String.self, forKey: .releaseTitle)
        releaseImage = try? c.decodeIfPresent(String.self, forKey: .releaseImage)
        episodeName = try? c.decodeIfPresent(String.self, forKey: .episodeName)
        profileListStatus = try? c.decodeIfPresent(Int.self, forKey: .profileListStatus)
        imageUrl = c.decodeLossyString(forKey: .imageUrl)
        isUnique = c.decodeDefault(Bool.self, forKey: .isUnique, default: false)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
    }
}

/// Polymorphic comment preview returned in `Profile.comments_preview`
/// (supports release, collection, and article comments).
struct ProfilePolymorphicComment: Decodable, Sendable, Identifiable {
    enum TargetKind: String, Sendable {
        case release
        case collection
        case article
    }

    var id: Int
    var message: String
    var timestamp: Int
    var likesCount: Int
    var voteCount: Int
    var isSpoiler: Bool
    var isEdited: Bool
    var isDeleted: Bool
    var profile: ProfileSnippet?
    var release: AnimeRelease?
    var collection: ProfileCollection?
    var article: CommunityArticle?
    var kind: TargetKind

    var score: Int { likesCount != 0 ? likesCount : voteCount }

    var targetTitle: String {
        if let release, !release.title.isEmpty { return release.title }
        if let collection, !collection.title.isEmpty { return collection.title }
        if let article {
            if let ch = article.channel?.title, !ch.isEmpty { return ch }
            if !article.text.isEmpty { return article.text }
            return "Запись #\(article.id)"
        }
        return kind == .article ? "Запись" : (kind == .collection ? "Коллекция" : "Релиз")
    }

    var targetRoute: AppRoute? {
        if let release, release.id > 0 { return .release(release.id) }
        if let collection, collection.id > 0 { return .collection(collection.id) }
        if let article, article.id > 0 { return .article(article.id) }
        return nil
    }

    var kindLabel: String {
        switch kind {
        case .release: "Релиз"
        case .collection: "Коллекция"
        case .article: "Запись"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, message, timestamp, profile, release, collection, article, type, commentType
        case likesCount = "likes_count"
        case voteCount = "vote_count"
        case isSpoiler = "is_spoiler"
        case isEdited = "is_edited"
        case isDeleted = "is_deleted"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        message = c.decodeLossyString(forKey: .message)
        timestamp = c.decodeLossyInt(forKey: .timestamp)
        likesCount = c.decodeLossyInt(forKey: .likesCount)
        voteCount = c.decodeLossyInt(forKey: .voteCount)
        isSpoiler = c.decodeDefault(Bool.self, forKey: .isSpoiler, default: false)
        isEdited = c.decodeDefault(Bool.self, forKey: .isEdited, default: false)
        isDeleted = c.decodeDefault(Bool.self, forKey: .isDeleted, default: false)
        profile = try? c.decodeIfPresent(ProfileSnippet.self, forKey: .profile)
        release = try? c.decodeIfPresent(AnimeRelease.self, forKey: .release)
        collection = try? c.decodeIfPresent(ProfileCollection.self, forKey: .collection)
        article = try? c.decodeIfPresent(CommunityArticle.self, forKey: .article)
        let rawType = (try? c.decodeIfPresent(String.self, forKey: .commentType))
            ?? (try? c.decodeIfPresent(String.self, forKey: .type))
            ?? ""
        if rawType.lowercased().contains("collection") || collection != nil {
            kind = .collection
        } else if rawType.lowercased().contains("article") || article != nil {
            kind = .article
        } else {
            kind = .release
        }
    }
}

/// Official Profile 3.0 Showcase sections (`pinned_section_id: 0..5`).
enum ProfileShowcaseSection: Int, CaseIterable, Identifiable, Sendable {
    case statistics = 0
    case votes = 1
    case collections = 2
    case comments = 3
    case videos = 4
    case badges = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .statistics: "Статистика"
        case .votes: "Оценки"
        case .collections: "Коллекции"
        case .comments: "Комментарии"
        case .videos: "Видео"
        case .badges: "Значки"
        }
    }

    var systemImage: String {
        switch self {
        case .statistics: "chart.bar.fill"
        case .votes: "star.fill"
        case .collections: "square.stack.3d.up.fill"
        case .comments: "text.bubble.fill"
        case .videos: "play.rectangle.fill"
        case .badges: "rosette"
        }
    }

    /// Mirrors APK `ProfileShowcaseModelGroup`: filters by privacy flags and
    /// places the user's `pinned_section_id` chip first.
    static func orderedVisible(
        pinnedSectionID: Int,
        isStatsHidden: Bool,
        isCountsHidden: Bool,
        isOwnProfile: Bool
    ) -> [ProfileShowcaseSection] {
        var visible = allCases.filter { section in
            if isOwnProfile { return true }
            switch section {
            case .statistics, .votes:
                return !isStatsHidden
            case .collections, .comments, .videos:
                return !isCountsHidden
            case .badges:
                return true
            }
        }
        if let pinned = ProfileShowcaseSection(rawValue: pinnedSectionID),
           let idx = visible.firstIndex(of: pinned), idx > 0 {
            visible.remove(at: idx)
            visible.insert(pinned, at: 0)
        }
        return visible
    }
}

/// Exact APK `ProfileFriendsState` direction math for `friend_status`:
/// - `2` -> `.friend`
/// - `0` (`PENDING_FIRST_SECOND`) -> lower ID sent to higher ID
/// - `1` (`PENDING_SECOND_FIRST`) -> higher ID sent to lower ID
enum ProfileFriendRelation: Equatable, Sendable {
    case none
    case incomingRequest
    case outgoingRequest
    case friend

    static func resolve(friendStatus: Int?, myID: Int?, targetID: Int) -> ProfileFriendRelation {
        guard let status = friendStatus else { return .none }
        if status == 2 { return .friend }
        guard let myID else { return .none }
        if (status == 1 && myID < targetID) || (status == 0 && myID >= targetID) {
            return .incomingRequest
        }
        if (status == 0 && myID < targetID) || (status == 1 && myID >= targetID) {
            return .outgoingRequest
        }
        return .none
    }
}

struct ProfileAvailableTheme: Decodable, Sendable, Identifiable, Hashable {
    var id: Int
    var name: String

    enum CodingKeys: String, CodingKey { case id, name }

    init(id: Int, name: String) {
        self.id = id
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decodeLossyInt(forKey: .id)
        name = c.decodeLossyString(forKey: .name)
    }
}

struct ProfileBadgeResponse: Decodable, Sendable {
    var code: Int = 0
    var badge: ProfileBadge?

    enum CodingKeys: String, CodingKey { case code, badge }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
    }
}

struct ProfileBadgeShowcaseResponse: Decodable, Sendable {
    var code: Int = 0

    var errorMessage: String? {
        switch code {
        case 0: nil
        case 2: "Значок недоступен"
        case 3: "На витрине можно закрепить не более 3 значков"
        default: "Не удалось обновить витрину (код \(code))"
        }
    }
}

struct AchievementPreviewResponse: Decodable, Sendable {
    struct Achievement: Decodable, Sendable {
        var id: Int = 0
        var name: String = ""
        var details: String = ""
        var imageUrl: String = ""
        var badge: ProfileBadge?

        var artworkURL: URL? { imageUrl.isEmpty ? badge?.artworkURL : URL(string: imageUrl) }

        enum CodingKeys: String, CodingKey {
            case id, name, badge
            case details = "description"
            case imageUrl = "image_url"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.decodeLossyInt(forKey: .id)
            name = c.decodeLossyString(forKey: .name)
            details = c.decodeLossyString(forKey: .details)
            imageUrl = c.decodeLossyString(forKey: .imageUrl)
            badge = try? c.decodeIfPresent(ProfileBadge.self, forKey: .badge)
        }
    }

    var code: Int = 0
    var achievement: Achievement?

    enum CodingKeys: String, CodingKey { case code, achievement }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        achievement = try? c.decodeIfPresent(Achievement.self, forKey: .achievement)
    }
}

struct AchievementClaimResponse: Decodable, Sendable {
    var code: Int = 0

    var errorMessage: String? {
        switch code {
        case 0: nil
        case 2: "Этот значок уже получен"
        case 3: "Код не найден или недействителен"
        case 4: "Профиль не найден"
        case 5: "Достигнут лимит активаций этого кода"
        case 6: "Значок для этого кода изменился — проверьте ещё раз"
        default: "Не удалось активировать код (код \(code))"
        }
    }
}

struct SendFriendRequestResponse: Decodable, Sendable {
    var code: Int = 0
    var friendStatus: Int?

    enum CodingKeys: String, CodingKey {
        case code
        case friendStatus = "friend_status"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        friendStatus = try? c.decodeIfPresent(Int.self, forKey: .friendStatus)
    }

    var errorMessage: String? {
        switch code {
        case 0, 2, 3: nil
        case 4: "Пользователь в вашем чёрном списке"
        case 5: "Вы заблокированы этим пользователем"
        case 6: "Достигнут лимит друзей"
        case 7: "У пользователя достигнут лимит друзей"
        case 8: "Пользователь отключил заявки в друзья"
        case 9: "Достигнут лимит отправленных заявок"
        default: "Не удалось отправить заявку (код \(code))"
        }
    }
}

extension Color {
    /// Parses `#RRGGBB` or `#AARRGGBB` hex strings returned by Profile roles & themes.
    static func anixraHex(_ raw: String?) -> Color? {
        guard let raw else { return nil }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6 || cleaned.count == 8, let value = UInt64(cleaned, radix: 16) else {
            return nil
        }
        if cleaned.count == 8 {
            let a = Double((value >> 24) & 0xFF) / 255.0
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b, opacity: a)
        } else {
            let r = Double((value >> 16) & 0xFF) / 255.0
            let g = Double((value >> 8) & 0xFF) / 255.0
            let b = Double(value & 0xFF) / 255.0
            return Color(red: r, green: g, blue: b)
        }
    }
}
