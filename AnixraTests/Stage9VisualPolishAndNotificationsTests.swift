import Foundation
import Testing
@testable import Anixra

@Suite("Stage 9 visual polish, spoilers, animated profiles, toasts & notification delete")
struct Stage9VisualPolishAndNotificationsTests {
    @Test("AnixartHTMLFormatter detects HTML and markdown spoilers and masks/reveals cleanly")
    func spoilerFormatting() {
        let htmlSpoiler = "Внимание: <spoiler>ключевой поворот</spoiler> финала"
        #expect(AnixartHTMLFormatter.containsSpoiler(htmlSpoiler))
        #expect(AnixartHTMLFormatter.plainText(from: htmlSpoiler) == "Внимание: ключевой поворот финала")

        let tgSpoiler = "Текст <tg-spoiler>спойлер</tg-spoiler>"
        #expect(AnixartHTMLFormatter.containsSpoiler(tgSpoiler))

        let spanSpoiler = #"Текст <span class="spoiler">скрыто</span>"#
        #expect(AnixartHTMLFormatter.containsSpoiler(spanSpoiler))

        let pipeSpoiler = "Сюжет ||главный злодей|| раскрыт #аниме"
        #expect(AnixartHTMLFormatter.containsSpoiler(pipeSpoiler))

        let masked = AnixartHTMLFormatter.attributedString(from: pipeSpoiler, revealSpoilers: false)
        #expect(String(masked.characters) == "Сюжет главный злодей раскрыт #аниме")
        let revealed = AnixartHTMLFormatter.attributedString(from: pipeSpoiler, revealSpoilers: true)
        #expect(revealed.runs.contains { $0.link?.scheme == "anixra" })

        #expect(!AnixartHTMLFormatter.containsSpoiler("Обычный текст с | разделителем"))
    }

    @Test("NotificationKind deletePath matches Anixart 11 BETA 3 NotificationApi")
    func notificationDeletePaths() {
        #expect(NotificationKind.friend.deletePath(id: 42) == "notification/friend/delete/42")
        #expect(NotificationKind.episode.deletePath(id: 42) == "notification/episode/delete/42")
        #expect(NotificationKind.releaseComment.deletePath(id: 42) == "notification/releaseComment/delete/42")
        #expect(NotificationKind.collectionComment.deletePath(id: 42) == "notification/collectionComment/delete/42")
        #expect(NotificationKind.myCollection.deletePath(id: 42) == "notification/my/collection/comment/delete/42")
        #expect(NotificationKind.article.deletePath(id: 42) == "notification/article/delete/42")
        #expect(NotificationKind.articleComment.deletePath(id: 42) == "notification/articleComment/delete/42")
        #expect(NotificationKind.myArticle.deletePath(id: 42) == "notification/my/article/comment/delete/42")
        #expect(NotificationKind.relatedRelease.deletePath(id: 42) == "notification/related/release/delete/42")
    }

    @Test("NotificationsViewModel deletes individual entries and clears all inbox entries")
    @MainActor
    func notificationsDeleteAndClearAll() async throws {
        let entry1 = try JSONDecoder().decode(
            NotificationEntry.self,
            from: Data(#"{"type":"friend","id":101,"timestamp":1700000100,"is_new":true,"status":0,"by_profile":{"id":7,"login":"a","avatar":""}}"#.utf8)
        )
        let entry2 = try JSONDecoder().decode(
            NotificationEntry.self,
            from: Data(#"{"type":"friend","id":102,"timestamp":1700000200,"is_new":false,"status":1,"by_profile":{"id":8,"login":"b","avatar":""}}"#.utf8)
        )

        let api = Stage9MockNotificationsAPI(entries: [entry1, entry2])
        let model = NotificationsViewModel(api: api)
        await model.load()
        #expect(model.entries.count == 2)
        #expect(model.phase == .loaded)

        let deleteErr = await model.delete(entry2)
        #expect(deleteErr == nil)
        #expect(model.entries.map(\.notificationID) == [101])
        #expect(await api.deletedSingles == ["notification/friend/delete/102"])

        let clearErr = await model.clearAll()
        #expect(clearErr == nil)
        #expect(model.entries.isEmpty)
        #expect(model.phase == .empty)
        #expect(await api.clearedAllCount == 1)
    }

    @Test("Animated avatar/cover and channel badge decode cleanly while keeping legacy Profile JSON compatible")
    func animatedProfileAndChannelDecoding() throws {
        let legacyProfile = try JSONDecoder().decode(
            Profile.self,
            from: Data(#"{"id":1,"login":"nik","avatar":"https://example.com/a.jpg"}"#.utf8)
        )
        #expect(legacyProfile.id == 1)
        #expect(legacyProfile.avatarAnimation == nil)

        let animatedProfile = try JSONDecoder().decode(
            Profile.self,
            from: Data(#"{"id":2,"login":"nik","avatar":"https://example.com/a.gif","avatar_animation":"https://example.com/a.mp4"}"#.utf8)
        )
        #expect(animatedProfile.avatarAnimationURL?.absoluteString == "https://example.com/a.mp4")

        let channelJSON = """
        {
          "id": 9,
          "title": "Animated Channel",
          "avatar": "https://example.com/ca.jpg",
          "avatar_animation": "https://example.com/ca.mp4",
          "cover": "https://example.com/cc.jpg",
          "cover_animation": "https://example.com/cc.mp4",
          "channel_badge_name": "Star",
          "channel_badge_url": "https://example.com/badge.png"
        }
        """.data(using: .utf8)!
        let channel = try JSONDecoder().decode(FeedChannel.self, from: channelJSON)
        #expect(channel.avatarAnimationURL?.absoluteString == "https://example.com/ca.mp4")
        #expect(channel.coverAnimationURL?.absoluteString == "https://example.com/cc.mp4")
        #expect(channel.badgeImageURL?.absoluteString == "https://example.com/badge.png")
        #expect(channel.compact.avatarAnimationURL?.absoluteString == "https://example.com/ca.mp4")
        #expect(channel.compact.badgeImageURL?.absoluteString == "https://example.com/badge.png")
    }

    @Test("AnixraToastCenter manages capsule state and action invocation")
    @MainActor
    func toastCenterState() {
        let toast = AnixraToastCenter()
        var tapped = false

        toast.warning(
            "Нужен 2-й уровень",
            subtitle: "Откройте подробности",
            actionTitle: "Подробнее"
        ) {
            tapped = true
        }

        #expect(toast.current?.style == .warning)
        #expect(toast.current?.title == "Нужен 2-й уровень")
        #expect(toast.current?.actionTitle == "Подробнее")

        if let item = toast.current {
            toast.triggerAction(for: item)
        }
        #expect(tapped)
        #expect(toast.current == nil)

        toast.success("Готово")
        #expect(toast.current?.style == .success)
        toast.dismiss()
        #expect(toast.current == nil)
    }
}

private actor Stage9MockNotificationsAPI: NotificationsAPI {
    let entries: [NotificationEntry]
    private(set) var deletedSingles: [String] = []
    private(set) var clearedAllCount = 0

    init(entries: [NotificationEntry]) {
        self.entries = entries
    }

    func notifications(_ endpoint: NotificationEndpoint, page: Int) async throws -> NotificationPage {
        page == 0 ? NotificationPage(content: entries, totalCount: entries.count, totalPageCount: 1, currentPage: 0) : NotificationPage()
    }

    func notificationCount() async throws -> NotificationCountResponse {
        NotificationCountResponse(code: 0, count: entries.filter(\.isNew).count)
    }

    func markNotificationsRead() async throws -> APIResult {
        APIResult(code: 0)
    }

    func deleteAllNotifications() async throws -> APIResult {
        clearedAllCount += 1
        return APIResult(code: 0)
    }

    func deleteNotification(kind: NotificationKind, id: Int) async throws -> APIResult {
        deletedSingles.append(kind.deletePath(id: id))
        return APIResult(code: 0)
    }
}
