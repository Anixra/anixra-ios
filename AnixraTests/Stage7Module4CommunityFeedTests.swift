import Foundation
import Testing
@testable import Anixra

@Suite("Stage 7 Module 4: Community feed, editor & channels")
struct Stage7Module4CommunityFeedTests {

    @Test("ArticleMediaGridVariant mirrors all 5 APK ArticleMediaLayout variants")
    func mediaGridVariants() {
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: []) == nil)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [1.5]) == .single)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [1.6, 1.4]) == .twoStacked)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [0.8, 1.5]) == .twoRow)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [1.5, 0.75]) == .twoRow)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [1.6, 1.0, 1.0, 1.0]) == .threeBigTop)
        #expect(ArticleMediaGridVariant.resolve(aspectRatios: [0.75, 1.5, 1.5]) == .threeBigLeft)
    }

    @Test("CommunityArticle decodes nested repost, signed flag, popular comment and Jackson channel back-ref")
    func articleExtendedDecoding() throws {
        let json = """
        {
          "id": 9001,
          "creation_date": 1700001000,
          "comment_count": 14,
          "repost_count": 3,
          "vote_count": 42,
          "vote": 2,
          "is_signed": true,
          "is_pinned": false,
          "contains_repost_article": true,
          "channel": {
            "id": 55,
            "title": "Аниме Клуб",
            "is_verified": true,
            "is_commenting_enabled": false,
            "is_article_suggestion_enabled": true,
            "permission": 1
          },
          "author": { "id": 77, "login": "hikari", "avatar": "https://example.com/u.jpg" },
          "payload": {
            "version": "2.26.5",
            "block_count": 1,
            "blocks": [
              { "id": "p1", "type": "paragraph", "data": { "text": "Смотрите какой арт!", "text_length": 18 } }
            ]
          },
          "repost_article": {
            "id": 8888,
            "channel": 55,
            "creation_date": 1700000000,
            "payload": {
              "version": "2.26.5",
              "block_count": 1,
              "blocks": [
                { "id": "rp1", "type": "paragraph", "data": { "text": "Оригинальный пост", "text_length": 17 } }
              ]
            }
          },
          "popular_comment": {
            "id": 301,
            "message": "Топ арт!",
            "timestamp": 1700001500,
            "likes_count": 19,
            "is_spoiler": false,
            "profile": { "id": 12, "login": "ren", "avatar": "" }
          }
        }
        """.data(using: .utf8)!

        let article = try JSONDecoder().decode(CommunityArticle.self, from: json)
        #expect(article.id == 9001)
        #expect(article.isSigned)
        #expect(article.channel?.isVerified == true)
        #expect(article.channel?.isCommentingEnabled == false)
        #expect(article.channel?.isArticleSuggestionEnabled == true)
        #expect(article.channel?.isAdministratorOrHigher == true)
        #expect(article.repostArticle?.id == 8888)
        #expect(article.repostArticle?.channel?.id == 55)
        #expect(article.repostArticle?.text == "Оригинальный пост")
        #expect(article.popularComment?.id == 301)
        #expect(article.popularComment?.message == "Топ арт!")
    }

    @Test("Preview slice caps blocks and places expand button above trailing media")
    func previewSliceAndExpandPosition() throws {
        let longText = String(repeating: "Аниме ", count: 80)
        let json = """
        {
          "id": 500,
          "payload": {
            "version": "2.26.5",
            "block_count": 5,
            "blocks": [
              { "id": "h1", "type": "header", "data": { "text": "Новость дня", "level": 2, "text_length": 11 } },
              { "id": "p1", "type": "paragraph", "data": { "text": "\(longText)", "text_length": \(longText.count) } },
              { "id": "p2", "type": "paragraph", "data": { "text": "Третий блок", "text_length": 11 } },
              { "id": "m1", "type": "media", "data": { "items": [{ "id": "img1", "url": "https://example.com/1.jpg", "width": 1600, "height": 900 }] } },
              { "id": "p3", "type": "paragraph", "data": { "text": "Финал", "text_length": 5 } }
            ]
          }
        }
        """.data(using: .utf8)!

        let article = try JSONDecoder().decode(CommunityArticle.self, from: json)
        let slice = article.previewSlice()
        #expect(slice.isExpandable)
        #expect(slice.blocks.count == 3)
        #expect(slice.blocks.map(\.type) == ["header", "paragraph", "media"])
        // "Показать ещё" must sit immediately before the trailing media block (index 2).
        #expect(article.calculateExpandPosition(in: slice.blocks) == 2)
    }

    @Test("ArticleCreateEditRequest encodes all 7 Editor.js block DTOs with exact wire keys")
    func editorRequestEncoding() throws {
        let blocks: [ArticleBlockDTO] = [
            .header("Обзор", level: 2, id: "b1"),
            .paragraph("<b>Привет</b> #аниме", id: "b2"),
            .quote(text: "Цитата", caption: "Герой", alignment: "center", id: "b3"),
            .list(ordered: true, items: ["Один", "Два"], id: "b4"),
            .media(items: [ArticleMediaItem(id: "m1", hash: "abc", url: "https://cdn.example/1.jpg", width: 1200, height: 800)], id: "b5"),
            .embed(ArticleEmbed(hash: "eh", url: "https://youtu.be/abc", title: "OP", service: "youtube", siteName: "YouTube"), id: "b6"),
            .delimiter(id: "b7")
        ]
        let request = ArticleCreateEditRequest(
            repostArticleId: 123,
            payload: ArticlePayloadDTO(blocks: blocks, time: 1700000000000),
            isSigned: true
        )
        let data = try JSONEncoder().encode(request)
        let obj = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(obj["repost_article_id"] as? Int == 123)
        #expect(obj["is_signed"] as? Bool == true)

        let payload = try #require(obj["payload"] as? [String: Any])
        #expect(payload["version"] as? String == "2.26.5")
        #expect(payload["block_count"] as? Int == 7)
        let encodedBlocks = try #require(payload["blocks"] as? [[String: Any]])
        #expect(encodedBlocks.count == 7)
        #expect(encodedBlocks.map { $0["type"] as? String } == ["header", "paragraph", "quote", "list", "media", "embed", "delimiter"])

        let listData = try #require(encodedBlocks[3]["data"] as? [String: Any])
        #expect(listData["style"] as? String == "ordered")
        #expect(listData["item_count"] as? Int == 2)
    }

    @Test("FeedDateFilter maps exact APK date codes 0..5")
    func feedDateFilterMapping() {
        #expect(FeedDateFilter.latest.rawValue == 0)
        #expect(!FeedDateFilter.latest.isPopularPeriod)
        #expect(FeedDateFilter.day.rawValue == 1)
        #expect(FeedDateFilter.day.isPopularPeriod)
        #expect(FeedDateFilter.week.rawValue == 2)
        #expect(FeedDateFilter.month.rawValue == 3)
        #expect(FeedDateFilter.year.rawValue == 4)
        #expect(FeedDateFilter.allTime.rawValue == 5)
    }

    @Test("ChannelLastSeenStore computes 48-hour unread coral dot and clears on markSeen")
    @MainActor
    func channelUnreadDotStore() {
        let suiteName = "Stage7Module4UnreadTest-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ChannelLastSeenStore(defaults: defaults)
        let now = 1_750_000_000
        let freshChannel = FeedChannel(id: 10, title: "News", lastArticleDate: now - 3600)
        let staleChannel = FeedChannel(id: 11, title: "Old", lastArticleDate: now - 200_000)

        #expect(store.hasUnread(for: freshChannel, now: now))
        #expect(!store.hasUnread(for: staleChannel, now: now))

        store.markSeen(channelID: 10, lastArticleDate: freshChannel.lastArticleDate, now: now)
        #expect(!store.hasUnread(for: freshChannel, now: now))

        let newerPost = FeedChannel(id: 10, title: "News", lastArticleDate: now + 3600)
        #expect(store.hasUnread(for: newerPost, now: now + 3700))
    }

    @Test("FeedChannel roles and create/edit error code 13 decode cleanly")
    func channelRolesAndErrorCodes() throws {
        let channelJSON = """
        {
          "id": 77,
          "title": "Мой канал",
          "permission": 2,
          "is_blog": false,
          "is_verified": true,
          "is_commenting_enabled": true,
          "is_article_suggestion_enabled": true,
          "last_article_date": 1700000100,
          "subscriber_count": 400
        }
        """.data(using: .utf8)!
        let channel = try JSONDecoder().decode(FeedChannel.self, from: channelJSON)
        #expect(channel.isCreator)
        #expect(channel.isAdministratorOrHigher)
        #expect(channel.roleTitle == "Создатель")
        #expect(channel.lastArticleDate == 1700000100)

        let errorResp = try JSONDecoder().decode(
            ArticleCreateEditResponse.self,
            from: Data(#"{"code":13}"#.utf8)
        )
        #expect(errorResp.errorMessage?.contains("улучшить профиль") == true)
    }

    @Test("AnimeRelease decodes official History fields (last_view_episode_name, type, timestamp)")
    func releaseHistoryFieldsDecode() throws {
        let json = """
        {
          "id": 20817,
          "title_ru": "Фрирен",
          "last_view_episode_name": "12 серия",
          "last_view_episode_type_name": "AniLiberty",
          "last_view_timestamp": 1750001234,
          "last_view_episode": { "position": 12, "name": "12 серия", "url": "" }
        }
        """.data(using: .utf8)!
        let release = try JSONDecoder().decode(AnimeRelease.self, from: json)
        #expect(release.lastViewEpisodeName == "12 серия")
        #expect(release.lastViewEpisodeTypeName == "AniLiberty")
        #expect(release.lastViewTimestamp == 1750001234)
        #expect(release.lastViewEpisode?.position == 12)
    }
}
