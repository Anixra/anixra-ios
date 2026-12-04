import Foundation
import Testing
@testable import Anixra

@Suite("Stage 5 Profile 2.0 & Polish")
struct Stage5ProfileAndPolishTests {
    @Test("ProfileDetailResponse decodes is_my_profile, friend_status, and listCounts")
    func profileDetailDecoding() throws {
        let json = """
        {
          "code": 0,
          "is_my_profile": true,
          "profile": {
            "id": 777,
            "login": "anixra_tester",
            "avatar": "https://example.com/ava.jpg",
            "status": "Смотрю онгоинги",
            "rating_score": 150,
            "is_verified": true,
            "is_sponsor": false,
            "is_online": true,
            "is_private": false,
            "is_counts_hidden": false,
            "register_date": 1700000000,
            "watching_count": 4,
            "plan_count": 10,
            "completed_count": 55,
            "hold_on_count": 2,
            "dropped_count": 1,
            "favorite_count": 12,
            "collection_count": 3,
            "friend_count": 8,
            "comment_count": 21,
            "video_count": 2,
            "watched_episode_count": 420,
            "badge_count": 6,
            "watched_time": 10080,
            "subscription_count": 5,
            "friend_status": 1
          }
        }
        """
        let decoded = try JSONDecoder().decode(ProfileDetailResponse.self, from: Data(json.utf8))
        #expect(decoded.isMyProfile == true)
        #expect(decoded.profile?.login == "anixra_tester")
        #expect(decoded.profile?.friendStatus == 1)
        #expect(decoded.profile?.listCounts.map(\.value) == [4, 10, 55, 2, 1])
    }

    @Test("ProfilePreferenceResponse & ProfileSocialResponse decode and requests encode cleanly")
    func profilePreferenceAndSocialCoding() throws {
        let prefJSON = """
        {
          "code": 0,
          "avatar": "https://example.com/ava.jpg",
          "status": "Онгоинги",
          "privacy_stats": 1,
          "privacy_counts": 2,
          "privacy_social": 0,
          "privacy_friend_requests": 1,
          "is_incognito": true,
          "is_login_changed": false,
          "is_change_login_banned": false,
          "is_change_avatar_banned": false,
          "email_hint": "a***@mail.ru"
        }
        """
        let pref = try JSONDecoder().decode(ProfilePreferenceResponse.self, from: Data(prefJSON.utf8))
        #expect(pref.privacyStats == 1)
        #expect(pref.privacyCounts == 2)
        #expect(pref.privacyFriendRequests == 1)
        #expect(pref.isIncognito == true)
        #expect(pref.emailHint == "a***@mail.ru")

        let socialJSON = """
        {
          "code": 0,
          "vk_page": "durov",
          "tg_page": "anixra",
          "inst_page": "",
          "tt_page": "",
          "discord_page": "user#0001"
        }
        """
        let social = try JSONDecoder().decode(ProfileSocialResponse.self, from: Data(socialJSON.utf8))
        #expect(social.vkPage == "durov")
        #expect(social.tgPage == "anixra")
        #expect(social.discordPage == "user#0001")

        let socialReq = SocialPagesEditRequest(vkPage: "vk1", tgPage: "tg1", instPage: "", ttPage: "", discordPage: "")
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(socialReq)) as? [String: Any]
        #expect(encoded?["vkPage"] as? String == "vk1")
        #expect(encoded?["tgPage"] as? String == "tg1")
    }

    @Test("AppearancePreferences persists preset and custom hex accent colors")
    @MainActor
    func accentColorPersistence() {
        let suiteName = "anixra.test.accent.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppearancePreferences(defaults: defaults)
        #expect(prefs.selectedPreset == .indigo)

        prefs.setAccentPreset(.emerald)
        let reloadedPreset = AppearancePreferences(defaults: defaults)
        #expect(reloadedPreset.selectedPreset == .emerald)

        prefs.setCustomAccentColor(.red)
        let reloadedCustom = AppearancePreferences(defaults: defaults)
        #expect(reloadedCustom.selectedPreset == nil)
    }
}
