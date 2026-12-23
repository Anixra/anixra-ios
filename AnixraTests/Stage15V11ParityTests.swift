import Foundation
import Testing
@testable import Anixra

@Suite("Stage 15: Anixart v11 Final Release Parity (26121907)")
struct Stage15V11ParityTests {
    @Test("API identity targets Anixart v11.1 release build 26122006")
    func apiIdentity() {
        #expect(AnixartAPIClient.versionCode == 26122006)
        #expect(AnixartAPIClient.userAgent.contains("AnixartApp/11.1-26122006"))
    }

    @Test("FeedChannel decodes optional is_notifications_enabled with default true")
    func feedChannelNotificationsDecoding() throws {
        let offJSON = Data(#"{"id":10,"title":"Test","is_subscribed":true,"is_notifications_enabled":false}"#.utf8)
        let off = try JSONDecoder().decode(FeedChannel.self, from: offJSON)
        #expect(off.isNotificationsEnabled == false)
        #expect(off.notificationsEnabledOrDefault == false)

        let onJSON = Data(#"{"id":11,"title":"Test","is_notifications_enabled":true}"#.utf8)
        let on = try JSONDecoder().decode(FeedChannel.self, from: onJSON)
        #expect(on.isNotificationsEnabled == true)
        #expect(on.notificationsEnabledOrDefault == true)

        let legacyJSON = Data(#"{"id":12,"title":"Legacy"}"#.utf8)
        let legacy = try JSONDecoder().decode(FeedChannel.self, from: legacyJSON)
        #expect(legacy.isNotificationsEnabled == nil)
        #expect(legacy.notificationsEnabledOrDefault == true)
    }

    @Test("ChannelNotificationsResponse decodes flags and maps error codes")
    func channelNotificationsResponseDecoding() throws {
        let okJSON = Data(#"{"code":0,"is_notifications_enabled":true,"is_article_notifications_enabled":false}"#.utf8)
        let ok = try JSONDecoder().decode(ChannelNotificationsResponse.self, from: okJSON)
        #expect(ok.code == 0)
        #expect(ok.isNotificationsEnabled == true)
        #expect(ok.isArticleNotificationsEnabled == false)

        #expect(ChannelNotificationsResponse.errorMessage(for: 2).contains("не найден"))
        #expect(ChannelNotificationsResponse.errorMessage(for: 3).contains("подпишитесь"))
    }

    @Test("NotificationStackBuilder stacks consecutive episodes, articles, and comments properly")
    func notificationStacking() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        let ep1 = NotificationEntry(
            notificationID: 1,
            timestamp: t0.addingTimeInterval(30),
            isNew: true,
            kind: .episode,
            payload: .episode(releaseID: 100, releaseTitle: "Frieren", image: "", episodeName: "Ep 3", dubber: "AniLibria", source: "Kodik")
        )
        let ep2 = NotificationEntry(
            notificationID: 2,
            timestamp: t0.addingTimeInterval(20),
            isNew: false,
            kind: .episode,
            payload: .episode(releaseID: 100, releaseTitle: "Frieren", image: "", episodeName: "Ep 2", dubber: "anilibria", source: "Kodik")
        )
        let epOtherDub = NotificationEntry(
            notificationID: 3,
            timestamp: t0.addingTimeInterval(15),
            isNew: false,
            kind: .episode,
            payload: .episode(releaseID: 100, releaseTitle: "Frieren", image: "", episodeName: "Ep 2", dubber: "StudioBand", source: "Kodik")
        )
        let friend = NotificationEntry(
            notificationID: 4,
            timestamp: t0.addingTimeInterval(10),
            isNew: true,
            kind: .friend,
            payload: .friend(profileID: 9, login: "Alice", avatar: "", accepted: false)
        )
        let art1 = NotificationEntry(
            notificationID: 5,
            timestamp: t0.addingTimeInterval(8),
            isNew: true,
            kind: .article,
            payload: .article(id: 51, channelID: 77, channelTitle: "News", channelAvatar: nil, document: ArticlePayload())
        )
        let art2 = NotificationEntry(
            notificationID: 6,
            timestamp: t0.addingTimeInterval(7),
            isNew: true,
            kind: .article,
            payload: .article(id: 50, channelID: 77, channelTitle: "News", channelAvatar: nil, document: ArticlePayload())
        )
        let comment1 = NotificationEntry(
            notificationID: 7,
            timestamp: t0.addingTimeInterval(6),
            isNew: false,
            kind: .releaseComment,
            payload: .comment(profileID: 1, login: "Bob", avatar: "", message: "hi", isSpoiler: false, title: "T", target: .release(100))
        )
        let comment2 = NotificationEntry(
            notificationID: 8,
            timestamp: t0.addingTimeInterval(5),
            isNew: false,
            kind: .releaseComment,
            payload: .comment(profileID: 2, login: "Eve", avatar: "", message: "yo", isSpoiler: false, title: "T", target: .release(100))
        )
        let friend2 = NotificationEntry(
            notificationID: 9,
            timestamp: t0.addingTimeInterval(4),
            isNew: false,
            kind: .friend,
            payload: .friend(profileID: 10, login: "Mark", avatar: "", accepted: true)
        )

        let groups = NotificationStackBuilder.group([ep1, ep2, epOtherDub, friend, art1, art2, comment1, comment2, friend2])
        #expect(groups.count == 6)
        #expect(groups[0].entries.count == 2)
        #expect(NotificationStackBuilder.stackSummaryTitle(for: groups[0]) == "Ещё 1 сер.")
        #expect(groups[1].entries.count == 1)
        #expect(groups[2].entries.count == 1)
        #expect(groups[3].entries.count == 2)
        #expect(NotificationStackBuilder.stackSummaryTitle(for: groups[3]) == "Ещё 1 зап.")
        #expect(groups[4].entries.count == 2)
        #expect(NotificationStackBuilder.stackSummaryTitle(for: groups[4]) == "Ещё 1 отв.")
        #expect(groups[5].entries.count == 1)
    }
}
