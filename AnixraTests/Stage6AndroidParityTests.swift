import Foundation
import XCTest
@testable import Anixra

final class Stage6AndroidParityTests: XCTestCase {
    func testCollectionHubAndCreateRequestContracts() throws {
        let request = CollectionCreateEditRequest(
            title: "Лучшие опенинг-треки",
            description: "Сборник релизов",
            isPrivate: true,
            releases: [20927, 15432]
        )
        let encoded = try JSONEncoder().encode(request)
        let dict = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(dict["title"] as? String, "Лучшие опенинг-треки")
        XCTAssertEqual(dict["description"] as? String, "Сборник релизов")
        XCTAssertEqual(dict["is_private"] as? Bool, true)
        XCTAssertEqual(dict["releases"] as? [Int], [20927, 15432])

        let hubJSON = Data("""
        {
          "code": 0,
          "my_count": 3,
          "weekly": [{"id": 10, "title": "Топ весны", "release_count": 12}],
          "my": [{"id": 20, "title": "Своя", "release_count": 5}],
          "recommended": []
        }
        """.utf8)
        let hub = try JSONDecoder().decode(CollectionHubResponse.self, from: hubJSON)
        XCTAssertEqual(hub.myCount, 3)
        XCTAssertEqual(hub.weekly.first?.id, 10)
        XCTAssertEqual(hub.my.first?.title, "Своя")
        XCTAssertTrue(hub.recommended.isEmpty)
    }

    func testNotificationPreferencesDecodingAndPaths() throws {
        let json = Data("""
        {
          "code": 0,
          "is_episode_notifications_enabled": false,
          "is_first_episode_notification_enabled": true,
          "is_related_release_notifications_enabled": false,
          "is_report_process_notifications_enabled": true,
          "is_comment_notifications_enabled": false,
          "is_my_collection_comment_notifications_enabled": true,
          "is_article_notifications_enabled": true,
          "is_my_article_comment_notifications_enabled": false,
          "is_release_type_notifications_enabled": true
        }
        """.utf8)
        let prefs = try JSONDecoder().decode(NotificationPreferencesResponse.self, from: json)
        XCTAssertFalse(prefs.isEpisodeNotificationsEnabled)
        XCTAssertTrue(prefs.isFirstEpisodeNotificationEnabled)
        XCTAssertFalse(prefs.isRelatedReleaseNotificationsEnabled)
        XCTAssertFalse(prefs.isCommentNotificationsEnabled)
        XCTAssertTrue(prefs.isArticleNotificationsEnabled)
        XCTAssertFalse(prefs.isMyArticleCommentNotificationsEnabled)

        XCTAssertEqual(NotificationPreferenceToggle.episode.path, "profile/preference/notification/episode/edit")
        XCTAssertEqual(NotificationPreferenceToggle.firstEpisode.path, "profile/preference/notification/episode/first/edit")
        XCTAssertEqual(NotificationPreferenceToggle.myArticleComment.path, "profile/preference/notification/my/article/comment/edit")
    }

    func testProfileHealthAndLoginHistoryDecoding() throws {
        let healthJSON = Data("""
        {
          "code": 0,
          "last_ban_timestamp": 1700000000,
          "last_ban_expires": 1700500000,
          "ban_count": 2,
          "ban_for_3_month_count": 1,
          "blog_suspension_expires": 0,
          "blog_mute_expires": 1700100000
        }
        """.utf8)
        let health = try JSONDecoder().decode(ProfileHealthStatusResponse.self, from: healthJSON)
        XCTAssertEqual(health.banCount, 2)
        XCTAssertEqual(health.banFor3MonthCount, 1)
        XCTAssertEqual(health.lastBanExpires, 1700500000)
        XCTAssertEqual(health.blogMuteExpires, 1700100000)

        let loginSnake = Data("""
        {"id": 1, "new_login": "Kuroha", "timestamp": 1710000000}
        """.utf8)
        let item1 = try JSONDecoder().decode(ProfileLoginHistoryItem.self, from: loginSnake)
        XCTAssertEqual(item1.newLogin, "Kuroha")

        let loginCamel = Data("""
        {"id": 2, "newLogin": "Shiro", "timestamp": 1710000100}
        """.utf8)
        let item2 = try JSONDecoder().decode(ProfileLoginHistoryItem.self, from: loginCamel)
        XCTAssertEqual(item2.newLogin, "Shiro")
    }

    func testHashtagLinksInFormatterPreserveExplicitLinks() {
        let input = "Смотрим <a href=\"https://anixart.tv\">сайт</a> и #ВесеннийСезон #2026"
        let attr = AnixartHTMLFormatter.attributedString(from: input)

        var foundSiteLink = false
        var foundTagLinks: [String] = []
        for run in attr.runs {
            if let link = run.link {
                if link.scheme == "https" {
                    foundSiteLink = true
                } else if link.scheme == "anixra", link.host == "hashtag" {
                    foundTagLinks.append(link.lastPathComponent)
                }
            }
        }
        XCTAssertTrue(foundSiteLink)
        XCTAssertEqual(foundTagLinks, ["ВесеннийСезон", "2026"])
    }

    @MainActor
    func testHomeCustomTabTitleAndPlaybackPreferencesPersistence() {
        let suiteName = "Stage6Tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let home = HomePreferences(defaults: defaults)
        XCTAssertEqual(home.resolvedCustomTitle, HomeSection.custom.title)
        home.setCustomTabTitle("  Онгоинги  ")
        XCTAssertEqual(home.resolvedCustomTitle, "Онгоинги")
        let reloadedHome = HomePreferences(defaults: defaults)
        XCTAssertEqual(reloadedHome.resolvedCustomTitle, "Онгоинги")
        reloadedHome.reset()
        XCTAssertEqual(reloadedHome.resolvedCustomTitle, HomeSection.custom.title)

        let playback = PlaybackPreferences(defaults: defaults)
        XCTAssertEqual(playback.openingSkipSeconds, 85)
        XCTAssertFalse(playback.wifiOnlyDownloads)
        playback.setOpeningSkipSeconds(90)
        playback.setWifiOnlyDownloads(true)
        let reloadedPlayback = PlaybackPreferences(defaults: defaults)
        XCTAssertEqual(reloadedPlayback.openingSkipSeconds, 90)
        XCTAssertTrue(reloadedPlayback.wifiOnlyDownloads)
    }
}
