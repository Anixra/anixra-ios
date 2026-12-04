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
}
