import Foundation
import Testing
@testable import Anixra

@Suite("Stage 12: Remaining Android 11 BETA 3 Parity")
struct Stage12ParityTests {

    @Test("ProfilePreferenceResponse decodes episode_channel_widgets_hidden and defaults to false")
    func profilePreferenceWidgetsHidden() throws {
        let hiddenJSON = """
        {"code": 0, "episode_channel_widgets_hidden": true}
        """.data(using: .utf8)!
        let decodedHidden = try JSONDecoder().decode(ProfilePreferenceResponse.self, from: hiddenJSON)
        #expect(decodedHidden.episodeChannelWidgetsHidden == true)

        let defaultJSON = """
        {"code": 0}
        """.data(using: .utf8)!
        let decodedDefault = try JSONDecoder().decode(ProfilePreferenceResponse.self, from: defaultJSON)
        #expect(decodedDefault.episodeChannelWidgetsHidden == false)
    }

    @Test("ReleaseVideoAppealRequest encodes camelCase keys and ReleaseVideoAppealResponse maps codes 2..10")
    func videoAppealEncodingAndErrorMapping() throws {
        let request = ReleaseVideoAppealRequest(
            releaseId: 1234,
            title: "Официальный трейлер",
            categoryId: 2,
            url: "https://youtube.com/watch?v=dQw4w9WgXcQ"
        )
        let data = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["releaseId"] as? Int == 1234)
        #expect(object["title"] as? String == "Официальный трейлер")
        #expect(object["categoryId"] as? Int == 2)
        #expect(object["url"] as? String == "https://youtube.com/watch?v=dQw4w9WgXcQ")

        let messages = (2...10).map { ReleaseVideoAppealResponse.errorMessage(for: $0) }
        #expect(Set(messages).count == 9)
        for msg in messages {
            #expect(!msg.isEmpty)
        }
    }

    @Test("ReleaseVideoCategoriesResponse decodes category list")
    func videoCategoriesDecoding() throws {
        let json = """
        {
          "code": 0,
          "categories": [
            {"id": 1, "name": "Трейлеры"},
            {"id": 2, "name": "Опенинги"}
          ]
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(ReleaseVideoCategoriesResponse.self, from: json)
        #expect(decoded.categories.count == 2)
        #expect(decoded.categories[0].name == "Трейлеры")
        #expect(decoded.categories[1].id == 2)
    }

    @Test("EpisodeReportRequest encodes entity_id object with snake_case flags matching APK")
    func episodeReportRequestEncoding() throws {
        let payload = EpisodeReportPayload(
            releaseId: 500,
            sourceId: 2,
            position: 7,
            name: "Серия 7",
            url: "https://kodik.example/ep7",
            iframe: true,
            isFiller: false,
            isWatched: true
        )
        let request = EpisodeReportRequest(entityId: payload, message: "Нет звука", reason: 3)
        let data = try JSONEncoder().encode(request)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["message"] as? String == "Нет звука")
        #expect(root["reason"] as? Int == 3)
        let entity = try #require(root["entity_id"] as? [String: Any])
        #expect(entity["releaseId"] as? Int == 500)
        #expect(entity["sourceId"] as? Int == 2)
        #expect(entity["position"] as? Int == 7)
        #expect(entity["is_filler"] as? Bool == false)
        #expect(entity["is_watched"] as? Bool == true)
    }

    @Test("BookmarksExportRequest encodes camelCase bookmarksExportProfileLists and response maps codes 2..3")
    func bookmarksExportContract() throws {
        let request = BookmarksExportRequest(bookmarksExportProfileLists: [1, 2, 3])
        let data = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["bookmarksExportProfileLists"] as? [Int] == [1, 2, 3])

        let json = """
        {"code": 2, "releases": []}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(BookmarksExportResponse.self, from: json)
        #expect(decoded.code == 2)
        #expect(decoded.releases.isEmpty)
        #expect(BookmarksExportResponse.errorMessage(for: 2) != BookmarksExportResponse.errorMessage(for: 3))
    }

    @Test("ProfileEnforcementItem decodes account and content enforcements and computes appeal eligibility")
    func profileEnforcementDecoding() throws {
        let banJSON = """
        {
          "id": 99,
          "type": "profile_ban",
          "reason": "Нарушение правил",
          "creation_timestamp": 1730000000,
          "expiration_timestamp": 1735000000,
          "appeal_type": "MESSAGE",
          "appeal_status": "NOT_SUBMITTED",
          "is_revoked": false
        }
        """.data(using: .utf8)!
        let ban = try JSONDecoder().decode(ProfileEnforcementItem.self, from: banJSON)
        #expect(ban.localizedTypeTitle == "Блокировка аккаунта")
        #expect(ban.localizedAppealStatus == "Не подана")
        #expect(ban.expirationTimestamp == 1735000000)
        #expect(ban.canSubmitMessageAppeal == true)

        let revokedJSON = """
        {
          "id": 100,
          "type": "article_comment_edit",
          "reason": "Спам",
          "creation_timestamp": 1730000000,
          "appeal_type": "MESSAGE",
          "appeal_status": "ACCEPTED",
          "appeal_process_message": "Ограничение снято",
          "is_revoked": true
        }
        """.data(using: .utf8)!
        let revoked = try JSONDecoder().decode(ProfileEnforcementItem.self, from: revokedJSON)
        #expect(revoked.localizedTypeTitle == "Комментарий к записи")
        #expect(revoked.localizedAppealStatus == "Принята")
        #expect(revoked.appealProcessMessage == "Ограничение снято")
        #expect(revoked.canSubmitMessageAppeal == false)
    }
}
