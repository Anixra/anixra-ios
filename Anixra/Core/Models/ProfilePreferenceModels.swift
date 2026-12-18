import Foundation

struct ProfilePreferenceResponse: Decodable, Sendable {
    var code: Int = 0
    var avatar: String = ""
    var status: String = ""
    var privacyStats: Int = 0
    var privacyCounts: Int = 0
    var privacySocial: Int = 0
    var privacyFriendRequests: Int = 0
    var isIncognito: Bool = false
    var episodeChannelWidgetsHidden: Bool = false
    var isLoginChanged: Bool = false
    var isChangeLoginBanned: Bool = false
    var isChangeAvatarBanned: Bool = false
    var emailHint: String?
    var channelId: Int?
    var selectedThemeId: Int?
    var pinnedSectionId: Int = 0
    var availableThemes: [ProfileAvailableTheme] = []

    enum CodingKeys: String, CodingKey {
        case code, avatar, status
        case privacyStats = "privacy_stats"
        case privacyCounts = "privacy_counts"
        case privacySocial = "privacy_social"
        case privacyFriendRequests = "privacy_friend_requests"
        case isIncognito = "is_incognito"
        case episodeChannelWidgetsHidden = "episode_channel_widgets_hidden"
        case isLoginChanged = "is_login_changed"
        case isChangeLoginBanned = "is_change_login_banned"
        case isChangeAvatarBanned = "is_change_avatar_banned"
        case emailHint = "email_hint"
        case channelId = "channel_id"
        case selectedThemeId = "selected_theme_id"
        case pinnedSectionId = "pinned_section_id"
        case availableThemes = "available_themes"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        avatar = c.decodeLossyString(forKey: .avatar)
        status = c.decodeLossyString(forKey: .status)
        privacyStats = c.decodeLossyInt(forKey: .privacyStats)
        privacyCounts = c.decodeLossyInt(forKey: .privacyCounts)
        privacySocial = c.decodeLossyInt(forKey: .privacySocial)
        privacyFriendRequests = c.decodeLossyInt(forKey: .privacyFriendRequests)
        isIncognito = c.decodeDefault(Bool.self, forKey: .isIncognito, default: false)
        episodeChannelWidgetsHidden = c.decodeDefault(Bool.self, forKey: .episodeChannelWidgetsHidden, default: false)
        isLoginChanged = c.decodeDefault(Bool.self, forKey: .isLoginChanged, default: false)
        isChangeLoginBanned = c.decodeDefault(Bool.self, forKey: .isChangeLoginBanned, default: false)
        isChangeAvatarBanned = c.decodeDefault(Bool.self, forKey: .isChangeAvatarBanned, default: false)
        emailHint = try? c.decodeIfPresent(String.self, forKey: .emailHint)
        channelId = try? c.decodeIfPresent(Int.self, forKey: .channelId)
        selectedThemeId = try? c.decodeIfPresent(Int.self, forKey: .selectedThemeId)
        pinnedSectionId = c.decodeLossyInt(forKey: .pinnedSectionId)
        availableThemes = c.decodeLossyArray(ProfileAvailableTheme.self, forKey: .availableThemes)
    }
}

struct ProfileSocialResponse: Decodable, Sendable {
    var code: Int = 0
    var vkPage: String = ""
    var tgPage: String = ""
    var instPage: String = ""
    var ttPage: String = ""
    var discordPage: String = ""

    enum CodingKeys: String, CodingKey {
        case code
        case vkPage = "vk_page"
        case tgPage = "tg_page"
        case instPage = "inst_page"
        case ttPage = "tt_page"
        case discordPage = "discord_page"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.decodeLossyInt(forKey: .code)
        vkPage = c.decodeLossyString(forKey: .vkPage)
        tgPage = c.decodeLossyString(forKey: .tgPage)
        instPage = c.decodeLossyString(forKey: .instPage)
        ttPage = c.decodeLossyString(forKey: .ttPage)
        discordPage = c.decodeLossyString(forKey: .discordPage)
    }
}

struct SocialPagesEditRequest: Encodable, Sendable {
    var vkPage: String
    var tgPage: String
    var instPage: String
    var ttPage: String
    var discordPage: String
}

struct PrivacyEditRequest: Encodable, Sendable {
    var permission: Int
}

enum ProfilePrivacyScope: Int, CaseIterable, Identifiable, Sendable {
    case everyone = 0
    case friendsOnly = 1
    case onlyMe = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .everyone: "Все пользователи"
        case .friendsOnly: "Только друзья"
        case .onlyMe: "Только я"
        }
    }
}

enum FriendRequestsPrivacyScope: Int, CaseIterable, Identifiable, Sendable {
    case everyone = 0
    case nobody = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .everyone: "Все пользователи"
        case .nobody: "Никто"
        }
    }
}
