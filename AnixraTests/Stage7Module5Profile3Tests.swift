import Foundation
import Testing
@testable import Anixra

@Suite("Stage 7 Module 5: Profile 3.0 parity")
struct Stage7Module5Profile3Tests {

    @Test("ProfileDetail decodes Profile 3.0 roles, theme, pinned section, previews and privacy flags")
    func profile3DetailDecoding() throws {
        let json = """
        {
          "code": 0,
          "is_my_profile": false,
          "profile": {
            "id": 777,
            "login": "anix_hero",
            "avatar": "https://s.anixmirai.com/avatars/777.jpg",
            "avatar_animation": "https://s.anixmirai.com/avatars/777.webp",
            "status": "Смотрю онгоинги",
            "privilege_level": 3,
            "rating_score": 4,
            "last_activity_time": 1733500000,
            "register_date": 1600000000,
            "is_online": false,
            "is_verified": true,
            "is_sponsor": true,
            "is_stats_hidden": true,
            "is_counts_hidden": false,
            "is_social_hidden": false,
            "is_friend_requests_disallowed": true,
            "is_incognito": false,
            "is_banned": true,
            "is_perm_banned": false,
            "ban_expires": 1734000000,
            "ban_reason": "Флуд в комментариях",
            "is_blocked": false,
            "is_me_blocked": false,
            "is_deleted": false,
            "is_deletion_requested": true,
            "deletion_delete_at": 1735000000,
            "pinned_section_id": 5,
            "theme_enabled": true,
            "theme_gradient_start_color": "#7C3AED",
            "theme_gradient_end_color": "#EC4899",
            "theme_background_url": "https://s.anixmirai.com/themes/sakura.png",
            "theme_background_alpha": 0.45,
            "roles": [
              { "id": 1, "name": "Модератор", "color": "#FF6B00" },
              { "id": 2, "name": "Переводчик", "color": "#22C55E" }
            ],
            "badge": {
              "id": 99,
              "name": "Первопроходец",
              "type": 1,
              "image_url": "https://s.anixmirai.com/badges/99.png",
              "timestamp": 1700000000,
              "is_showcased": true,
              "award": {
                "id": 12,
                "name": "Тайное достижение",
                "description": "Выдано за особый вклад",
                "release_id": 12345,
                "image_url": "https://s.anixmirai.com/awards/12.png",
                "is_unique": true,
                "timestamp": 1700000000
              }
            },
            "comments_preview": [
              {
                "id": 501,
                "message": "Отличная серия!",
                "timestamp": 1733400000,
                "likes_count": 7,
                "release": { "id": 1001, "title_ru": "Фрирен" }
              },
              {
                "id": 502,
                "message": "Топ коллекция",
                "timestamp": 1733400100,
                "vote_count": 3,
                "collection": { "id": 2002, "title": "Шедевры осени" }
              },
              {
                "id": 503,
                "message": "Согласен с автором",
                "timestamp": 1733400200,
                "vote_count": 5,
                "article": { "id": 3003, "channel": { "id": 44, "title": "Блог" } }
              }
            ],
            "votes": [
              { "id": 888, "title_ru": "Стальной алхимик", "your_vote": 5 }
            ],
            "release_videos_preview": [
              { "id": 701, "title": "Опенинг 1", "image": "https://s.anixmirai.com/v/701.jpg", "url": "https://youtu.be/abc" }
            ]
          }
        }
        """

        let response = try JSONDecoder().decode(ProfileDetailResponse.self, from: Data(json.utf8))
        let profile = try #require(response.profile)
        #expect(response.isMyProfile == false)
        #expect(profile.id == 777)
        #expect(profile.avatarAnimation == "https://s.anixmirai.com/avatars/777.webp")
        #expect(profile.privilegeLevel == 3)
        #expect(profile.ratingScore == 4)
        #expect(profile.lastActivityTime == 1733500000)
        #expect(profile.isStatsHidden == true)
        #expect(profile.isFriendRequestsDisallowed == true)
        #expect(profile.isBanned == true)
        #expect(profile.banReason == "Флуд в комментариях")
        #expect(profile.isDeletionRequested == true)
        #expect(profile.deletionDeleteAt == 1735000000)
        #expect(profile.pinnedSectionId == 5)
        #expect(profile.themeEnabled == true)
        #expect(profile.themeGradientStartColor == "#7C3AED")
        #expect(profile.themeGradientEndColor == "#EC4899")
        #expect(profile.themeBackgroundAlpha == 0.45)

        #expect(profile.roles.count == 2)
        #expect(profile.roles[0].name == "Модератор")
        #expect(profile.roles[0].color == "#FF6B00")

        let badge = try #require(profile.badge)
        #expect(badge.id == 99)
        #expect(badge.isShowcased == true)
        #expect(badge.award?.releaseId == 12345)
        #expect(badge.award?.isUnique == true)

        #expect(profile.commentsPreview.count == 3)
        #expect(profile.commentsPreview[0].kind == .release)
        #expect(profile.commentsPreview[0].targetRoute == .release(1001))
        #expect(profile.commentsPreview[0].score == 7)
        #expect(profile.commentsPreview[1].kind == .collection)
        #expect(profile.commentsPreview[1].targetRoute == .collection(2002))
        #expect(profile.commentsPreview[2].kind == .article)
        #expect(profile.commentsPreview[2].targetRoute == .article(3003))

        #expect(profile.votesPreview.count == 1)
        #expect(profile.votesPreview[0].yourVote == 5)
        #expect(profile.videosPreview.count == 1)
    }

    @Test("ProfileDetail supports legacy flat badge_id/badge_name/badge_url fallback")
    func legacyFlatBadgeFallback() throws {
        let json = """
        {
          "id": 10,
          "login": "legacy_user",
          "badge_id": 42,
          "badge_name": "Ветеран",
          "badge_type": 2,
          "badge_url": "https://s.anixmirai.com/badges/42.png"
        }
        """
        let profile = try JSONDecoder().decode(ProfileDetail.self, from: Data(json.utf8))
        let badge = try #require(profile.badge)
        #expect(badge.id == 42)
        #expect(badge.name == "Ветеран")
        #expect(badge.type == 2)
        #expect(badge.artworkURL?.absoluteString == "https://s.anixmirai.com/badges/42.png")
    }

    @Test("ProfileShowcaseSection respects privacy flags and pins chosen section first")
    func showcaseOrderingAndPrivacy() {
        let ownPinnedBadges = ProfileShowcaseSection.orderedVisible(
            pinnedSectionID: 5,
            isStatsHidden: true,
            isCountsHidden: true,
            isOwnProfile: true
        )
        #expect(ownPinnedBadges.first == .badges)
        #expect(ownPinnedBadges.count == 6)

        let hiddenStatsOther = ProfileShowcaseSection.orderedVisible(
            pinnedSectionID: 3,
            isStatsHidden: true,
            isCountsHidden: false,
            isOwnProfile: false
        )
        #expect(hiddenStatsOther.first == .comments)
        #expect(!hiddenStatsOther.contains(.statistics))
        #expect(!hiddenStatsOther.contains(.votes))
        #expect(hiddenStatsOther.contains(.collections))
        #expect(hiddenStatsOther.contains(.badges))

        let hiddenAllOther = ProfileShowcaseSection.orderedVisible(
            pinnedSectionID: 0,
            isStatsHidden: true,
            isCountsHidden: true,
            isOwnProfile: false
        )
        #expect(hiddenAllOther == [.badges])
    }

    @Test("ProfileFriendRelation matches exact APK direction math for friend_status 0/1/2")
    func friendDirectionMath() {
        #expect(ProfileFriendRelation.resolve(friendStatus: nil, myID: 10, targetID: 20) == .none)
        #expect(ProfileFriendRelation.resolve(friendStatus: 2, myID: 10, targetID: 20) == .friend)
        #expect(ProfileFriendRelation.resolve(friendStatus: 2, myID: 30, targetID: 20) == .friend)

        // status 0 = lower ID sent to higher ID
        #expect(ProfileFriendRelation.resolve(friendStatus: 0, myID: 10, targetID: 20) == .outgoingRequest)
        #expect(ProfileFriendRelation.resolve(friendStatus: 0, myID: 30, targetID: 20) == .incomingRequest)

        // status 1 = higher ID sent to lower ID
        #expect(ProfileFriendRelation.resolve(friendStatus: 1, myID: 10, targetID: 20) == .incomingRequest)
        #expect(ProfileFriendRelation.resolve(friendStatus: 1, myID: 30, targetID: 20) == .outgoingRequest)
    }

    @Test("ProfilePreferenceResponse decodes themes, pinned section and channelId")
    func profilePreferenceThemesDecoding() throws {
        let json = """
        {
          "code": 0,
          "avatar": "https://s.anixmirai.com/a.jpg",
          "status": "ok",
          "channel_id": 505,
          "selected_theme_id": 2,
          "pinned_section_id": 1,
          "available_themes": [
            { "id": 0, "name": "По умолчанию" },
            { "id": 2, "name": "Неон" }
          ]
        }
        """
        let prefs = try JSONDecoder().decode(ProfilePreferenceResponse.self, from: Data(json.utf8))
        #expect(prefs.channelId == 505)
        #expect(prefs.selectedThemeId == 2)
        #expect(prefs.pinnedSectionId == 1)
        #expect(prefs.availableThemes.count == 2)
        #expect(prefs.availableThemes[1].name == "Неон")
    }

    @Test("Profile 3.0 mutation responses map APK error codes to Russian user messages")
    func mutationErrorCodeMessages() throws {
        let maxShowcase = try JSONDecoder().decode(ProfileBadgeShowcaseResponse.self, from: Data(#"{"code": 3}"#.utf8))
        #expect(maxShowcase.errorMessage?.contains("3") == true)

        let claimLimit = try JSONDecoder().decode(AchievementClaimResponse.self, from: Data(#"{"code": 5}"#.utf8))
        #expect(claimLimit.errorMessage != nil)
        let claimOk = try JSONDecoder().decode(AchievementClaimResponse.self, from: Data(#"{"code": 0}"#.utf8))
        #expect(claimOk.errorMessage == nil)

        let friendDisallowed = try JSONDecoder().decode(SendFriendRequestResponse.self, from: Data(#"{"code": 8}"#.utf8))
        #expect(friendDisallowed.errorMessage?.contains("отключил") == true)
        let friendOk = try JSONDecoder().decode(SendFriendRequestResponse.self, from: Data(#"{"code": 2, "friend_status": 2}"#.utf8))
        #expect(friendOk.errorMessage == nil)
        #expect(friendOk.friendStatus == 2)
    }

    @Test("ProfileRoleMember decodes both nested wrapper and flat profile payloads")
    func roleMemberDualDecoding() throws {
        let nestedJSON = #"{"id": 1, "profile": {"id": 99, "login": "alpha", "friend_count": 12}}"#
        let nested = try JSONDecoder().decode(ProfileRoleMember.self, from: Data(nestedJSON.utf8))
        #expect(nested.profile?.id == 99)
        #expect(nested.profile?.login == "alpha")

        let flatJSON = #"{"id": 88, "login": "beta", "friend_count": 5}"#
        let flat = try JSONDecoder().decode(ProfileRoleMember.self, from: Data(flatJSON.utf8))
        #expect(flat.profile?.id == 88)
        #expect(flat.profile?.login == "beta")
    }
}
