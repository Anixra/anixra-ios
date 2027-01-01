import Foundation
import Testing
@testable import Anixra

private func makeEntry(
    id: Int,
    timestamp: TimeInterval,
    isNew: Bool = true,
    kind: NotificationKind,
    payload: NotificationEntry.Payload
) -> NotificationEntry {
    NotificationEntry(
        notificationID: id,
        timestamp: Date(timeIntervalSince1970: timestamp),
        isNew: isNew,
        kind: kind,
        payload: payload
    )
}

@Suite("Stage 25: Rich Local Notifications & Direct Routing")
struct Stage25RichNotificationsTests {
    @Test("Formats episode, related release, comment, friend, and article notifications")
    func formatsAllPayloadKinds() {
        let ep = makeEntry(
            id: 1,
            timestamp: 1_798_000_000,
            kind: .episode,
            payload: .episode(
                releaseID: 20815,
                releaseTitle: "Семь рыцарей королевства Марронье",
                image: "https://example.com/poster.jpg",
                episodeName: "12 серия",
                dubber: "AniLiberty",
                source: "Kodik"
            )
        )
        let epDesc = BackgroundNotificationFormatter.format(ep)
        #expect(epDesc.title == "Семь рыцарей королевства Марронье")
        #expect(epDesc.subtitle == "12 серия · AniLiberty")
        #expect(epDesc.body == "Вышла новая серия · Kodik")
        #expect(epDesc.imageURL?.absoluteString == "https://example.com/poster.jpg")
        #expect(epDesc.threadIdentifier == "anixra.episodes")
        #expect(epDesc.route == .release(20815))

        let related = makeEntry(
            id: 2,
            timestamp: 1_798_000_001,
            kind: .relatedRelease,
            payload: .relatedRelease(
                releaseID: 999,
                title: "Второй сезон",
                image: "https://example.com/rel.jpg"
            )
        )
        let relDesc = BackgroundNotificationFormatter.format(related)
        #expect(relDesc.title == "Новый связанный релиз")
        #expect(relDesc.subtitle == nil)
        #expect(relDesc.body == "Второй сезон")
        #expect(relDesc.route == .release(999))

        let comment = makeEntry(
            id: 3,
            timestamp: 1_798_000_002,
            kind: .releaseComment,
            payload: .comment(
                profileID: 42,
                login: "Nyx",
                avatar: "https://example.com/ava.png",
                message: "Классная серия!",
                isSpoiler: false,
                title: "Подземелье вкусностей",
                target: .release(1234)
            )
        )
        let commentDesc = BackgroundNotificationFormatter.format(comment)
        #expect(commentDesc.title == "Ответ от Nyx")
        #expect(commentDesc.subtitle == "Подземелье вкусностей")
        #expect(commentDesc.body == "Классная серия!")
        #expect(commentDesc.route == .comments(1234))

        let spoiler = makeEntry(
            id: 4,
            timestamp: 1_798_000_003,
            kind: .myCollection,
            payload: .comment(
                profileID: 42,
                login: "Nyx",
                avatar: "",
                message: "Секрет финала",
                isSpoiler: true,
                title: "Любимые",
                target: .collection(55)
            )
        )
        let spoilerDesc = BackgroundNotificationFormatter.format(spoiler)
        #expect(spoilerDesc.title == "Комментарий к коллекции · Nyx")
        #expect(spoilerDesc.body == "Сообщение скрыто под спойлером")
        #expect(spoilerDesc.imageURL == nil)
        #expect(spoilerDesc.route == .collection(55))

        let myArticleComment = makeEntry(
            id: 5,
            timestamp: 1_798_000_004,
            kind: .myArticle,
            payload: .comment(
                profileID: 42,
                login: "Nyx",
                avatar: "",
                message: "   ",
                isSpoiler: false,
                title: "",
                target: .article(NotificationArticleCompact())
            )
        )
        let myArtDesc = BackgroundNotificationFormatter.format(myArticleComment)
        #expect(myArtDesc.title == "Комментарий к записи · Nyx")
        #expect(myArtDesc.subtitle == nil)
        #expect(myArtDesc.body == "Новый комментарий")
        #expect(myArtDesc.route == .notifications)

        let friendReq = makeEntry(
            id: 6,
            timestamp: 1_798_000_005,
            kind: .friend,
            payload: .friend(profileID: 77, login: "Kai", avatar: "https://example.com/k.jpg", accepted: false)
        )
        let friendReqDesc = BackgroundNotificationFormatter.format(friendReq)
        #expect(friendReqDesc.title == "Новая заявка в друзья")
        #expect(friendReqDesc.body == "Kai хочет добавить вас в друзья")
        #expect(friendReqDesc.route == .profile(77))

        let friendAcc = makeEntry(
            id: 7,
            timestamp: 1_798_000_006,
            kind: .friend,
            payload: .friend(profileID: 77, login: "Kai", avatar: "", accepted: true)
        )
        let friendAccDesc = BackgroundNotificationFormatter.format(friendAcc)
        #expect(friendAccDesc.title == "Заявка принята")
        #expect(friendAccDesc.body == "Kai принял(а) вашу заявку в друзья")

        var doc = ArticlePayload()
        doc.blocks = [ArticleBlock(id: "b1", type: "paragraph", presentation: .paragraph(text: "Большой анонс!"))]
        let articleWithText = makeEntry(
            id: 8,
            timestamp: 1_798_000_007,
            kind: .article,
            payload: .article(id: 321, channelID: 10, channelTitle: "Anixra News", channelAvatar: "https://example.com/ch.png", document: doc)
        )
        let artTextDesc = BackgroundNotificationFormatter.format(articleWithText)
        #expect(artTextDesc.title == "Anixra News")
        #expect(artTextDesc.body == "Большой анонс!")
        #expect(artTextDesc.route == .article(321))

        let emptyArticle = makeEntry(
            id: 9,
            timestamp: 1_798_000_008,
            kind: .article,
            payload: .article(id: 0, channelID: 10, channelTitle: "", channelAvatar: nil, document: ArticlePayload())
        )
        let emptyArtDesc = BackgroundNotificationFormatter.format(emptyArticle)
        #expect(emptyArtDesc.title == "Новая запись")
        #expect(emptyArtDesc.body == "Новая запись в канале")
        #expect(emptyArtDesc.route == .notifications)
    }

    @Test("BackgroundNotificationState decodes legacy JSON, deduplicates, limits, and resets on zero")
    func stateDeduplicationAndMigration() throws {
        let legacyJSON = #"{"lastNotifiedUnreadCount":4,"lastCheckedAt":1700000000}"#
        var state = try JSONDecoder().decode(BackgroundNotificationState.self, from: Data(legacyJSON.utf8))
        #expect(state.lastNotifiedUnreadCount == 4)
        #expect(state.lastDeliveredIDs.isEmpty)

        let entries = (1...7).map { idx in
            makeEntry(
                id: idx,
                timestamp: TimeInterval(1_798_000_000 + idx),
                isNew: idx != 2,
                kind: .episode,
                payload: .episode(releaseID: idx, releaseTitle: "T\(idx)", image: "", episodeName: "\(idx)", dubber: "", source: "")
            )
        }

        let firstBatch = state.selectNewEntries(from: entries, limit: 5)
        #expect(firstBatch.map(\.notificationID) == [7, 6, 5, 4, 3])
        #expect(state.lastDeliveredIDs.count == 6)

        let secondBatch = state.selectNewEntries(from: entries, limit: 5)
        #expect(secondBatch.isEmpty)

        #expect(state.evaluate(unreadCount: 0) == nil)
        #expect(state.lastDeliveredIDs.isEmpty)

        let afterReset = state.selectNewEntries(from: entries, limit: 2)
        #expect(afterReset.map(\.notificationID) == [7, 6])
    }

    @Test("BackgroundRefreshManager round-trips notification routes via userInfo")
    func routeUserInfoRoundTrip() {
        let routes: [AppRoute] = [
            .release(101),
            .comments(202),
            .collection(303),
            .article(404),
            .profile(505),
            .profile(nil),
            .notifications,
        ]
        for route in routes {
            let info = BackgroundRefreshManager.userInfo(for: route)
            #expect(BackgroundRefreshManager.parseRoute(from: info) == route)
        }
        #expect(BackgroundRefreshManager.parseRoute(from: [:]) == nil)
        #expect(BackgroundRefreshManager.parseRoute(from: ["route": "unknown"]) == nil)
    }
}
