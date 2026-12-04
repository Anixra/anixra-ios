import Foundation
import Testing
@testable import Anixra

@Suite("Community feed (stage 6)")
struct CommunityTests {
    @Test("feed/latest is only the newest article id, not a list")
    func latestArticleResponse() throws {
        let response = try JSONDecoder().decode(
            LatestArticleResponse.self,
            from: Data(#"{"code":0,"articleId":7}"#.utf8)
        )
        #expect(response.code == 0)
        #expect(response.articleId == 7)

        let guest = try JSONDecoder().decode(
            LatestArticleResponse.self,
            from: Data(#"{"code":401}"#.utf8)
        )
        #expect(guest.code == 401)
        #expect(guest.articleId == nil)
    }

    @Test("Typed blocks decode in order with exact data shapes")
    func typedBlocks() throws {
        let json = """
        {
          "code": 0, "total_count": 1, "total_page_count": 1, "current_page": 0,
          "content": [
            {
              "id": 42, "creation_date": 1700000000, "last_update_date": 1700000001,
              "comment_count": 3, "repost_count": 1, "vote_count": 9, "vote": 1,
              "is_pinned": true,
              "channel": { "id": 5, "title": "Канал", "avatar": "https://example.com/c.jpg" },
              "author": { "id": 7, "login": "mikan", "avatar": "https://example.com/a.jpg" },
              "payload": {
                "version": "2.29.0", "time": 1700000000000, "block_count": 8,
                "blocks": [
                  { "id": "h1", "type": "header", "name": "header", "data": { "text": "Заголовок", "text_length": 9, "level": 2 } },
                  { "id": "p1", "type": "paragraph", "name": "paragraph", "data": { "text": "Первый абзац.", "text_length": 13 } },
                  { "id": "q1", "type": "quote", "name": "quote", "data": { "text": "Цитата", "caption": "Автор", "alignment": "left", "text_length": 6, "caption_length": 5 } },
                  { "id": "l1", "type": "list", "name": "list", "data": { "style": "ordered", "items": ["Раз", "Два"], "item_count": 2 } },
                  { "id": "m1", "type": "media", "name": "media", "data": { "items": [{ "id": "i1", "url": "https://example.com/i.jpg", "hash": "h", "width": 800, "height": 600 }], "item_count": 1 } },
                  { "id": "e1", "type": "embed", "name": "embed", "data": { "url": "https://example.com/page", "hash": "h", "embed": null, "width": 1200, "height": 630, "image": "https://example.com/p.jpg", "title": "Ссылка", "service": "link", "site_name": "Example", "description": "Описание" } },
                  { "id": "d1", "type": "delimiter", "name": "delimiter", "data": {} },
                  { "id": "p2", "type": "paragraph", "name": "paragraph", "data": { "text": "Второй абзац.", "text_length": 13 } }
                ]
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let page = try JSONDecoder().decode(Page<CommunityArticle>.self, from: json)
        let article = try #require(page.content.first)
        #expect(article.id == 42)
        #expect(article.channel?.title == "Канал")
        #expect(article.author?.login == "mikan")
        #expect(article.isPinned)
        #expect(article.document.blocks.count == 8)
        #expect(article.document.blocks.map(\.id) == ["h1", "p1", "q1", "l1", "m1", "e1", "d1", "p2"])
        if case .heading(let text, let level) = article.document.blocks[0].presentation {
            #expect(text == "Заголовок")
            #expect(level == 2)
        } else { Issue.record("block 0 is not a heading") }
        if case .media(let items) = article.document.blocks[4].presentation {
            #expect(items.count == 1)
            #expect(items[0].aspectRatio == 800.0 / 600.0)
        } else { Issue.record("block 4 is not media") }
        if case .embed(let embed) = article.document.blocks[5].presentation {
            #expect(embed.title == "Ссылка")
            #expect(embed.linkURL?.absoluteString == "https://example.com/page")
        } else { Issue.record("block 5 is not an embed") }
        #expect(article.text.contains("Заголовок"))
        #expect(article.text.contains("Первый абзац."))
        #expect(article.text.contains("Второй абзац."))
    }

    @Test("Unknown and malformed blocks stay as unsupported and do not break the article")
    func unsupportedBlocks() throws {
        let json = """
        { "id": 1, "payload": { "version": "1", "blocks": [
          { "id": "u1", "type": "poll", "name": "poll", "data": { "question": "?" } },
          { "id": "p1", "type": "paragraph", "name": "paragraph", "data": { "text": "Живой текст", "text_length": 11 } }
        ] } }
        """.data(using: .utf8)!
        let article = try JSONDecoder().decode(CommunityArticle.self, from: json)
        #expect(article.document.blocks.count == 2)
        if case .unsupported(let type) = article.document.blocks[0].presentation {
            #expect(type == "poll")
        } else { Issue.record("unknown block was not kept as unsupported") }
        #expect(article.text == "Живой текст")
    }

    @Test("Contract fixture shape: empty payload object and id-only channel decode")
    func contractFixtureShape() throws {
        let json = """
        { "@id": 7, "id": 7, "channel": { "id": 7 }, "payload": {}, "creation_date": 7 }
        """.data(using: .utf8)!
        let article = try JSONDecoder().decode(CommunityArticle.self, from: json)
        #expect(article.id == 7)
        #expect(article.channel?.id == 7)
        #expect(article.document.blocks.isEmpty)
        #expect(article.text.isEmpty)
    }

    @Test("Channel and subscriptions page decode")
    func channelDecode() throws {
        let channelJSON = """
        { "code": 0, "suggestion_count": 2, "channel": { "id": 5, "title": "Канал", "description": "Описание", "subscriber_count": 12, "article_count": 3, "is_subscribed": true, "is_blog": false } }
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(ChannelResponse.self, from: channelJSON)
        #expect(response.channel?.title == "Канал")
        #expect(response.channel?.subscriberCount == 12)
        #expect(response.channel?.isSubscribed == true)
        #expect(response.suggestionCount == 2)
    }
}

private actor StubFeedAPI: FeedAPI {
    enum StubError: Error { case boom }
    var latestPages: [Int: Page<CommunityArticle>] = [:]
    var minePages: [Int: Page<CommunityArticle>] = [:]
    var error: Error?
    private(set) var latestRequests: [Int] = []
    private(set) var mineRequests: [Int] = []

    func setPages(latest: [Int: Page<CommunityArticle>] = [:], mine: [Int: Page<CommunityArticle>] = [:]) {
        latestPages = latest
        minePages = mine
    }

    func setError(_ error: Error?) {
        self.error = error
    }

    func latestArticle() async throws -> LatestArticleResponse {
        LatestArticleResponse(code: 0, articleId: nil)
    }
    func latestArticles(page: Int) async throws -> Page<CommunityArticle> {
        latestRequests.append(page)
        if let error { throw error }
        return latestPages[page] ?? Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }
    func feedArticles(page: Int, channelId: Int?, date: Int) async throws -> Page<CommunityArticle> {
        mineRequests.append(page)
        if let error { throw error }
        return minePages[page] ?? Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }
    func channel(id: Int) async throws -> ChannelResponse { ChannelResponse(code: 0, channel: nil, suggestionCount: 0) }
    func channelSubscriptions(page: Int) async throws -> Page<FeedChannel> { Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page) }
    func channelArticles(channelId: Int, page: Int) async throws -> Page<CommunityArticle> { Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page) }
}

private func makeArticle(_ id: Int) throws -> CommunityArticle {
    try JSONDecoder().decode(CommunityArticle.self, from: Data("{\"id\":\(id),\"payload\":{}}".utf8))
}

@Suite("Community view model (stage 6)")
@MainActor
struct CommunityViewModelTests {
    @Test("Fresh feed paginates, deduplicates and stops on a page with no new ids")
    func pagination() async throws {
        let stub = StubFeedAPI()
        await stub.setPages(
            latest: [
                0: Page(content: [try makeArticle(1), try makeArticle(2)], totalCount: 3, totalPageCount: 0, currentPage: 0),
                1: Page(content: [try makeArticle(2), try makeArticle(3)], totalCount: 3, totalPageCount: 0, currentPage: 1),
                2: Page(content: [try makeArticle(3)], totalCount: 3, totalPageCount: 0, currentPage: 2)
            ]
        )
        let model = CommunityViewModel(api: stub)
        await model.load()
        #expect(model.articles.map(\.id) == [1, 2])
        #expect(model.phase == .loaded)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.articles.map(\.id) == [1, 2, 3])
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.articles.map(\.id) == [1, 2, 3])
        #expect(!model.hasMore)
        let requests = await stub.latestRequests
        #expect(requests == [0, 1, 2])
    }

    @Test("Domain 401 is sign-in, never an empty feed")
    func unauthorized() async {
        let stub = StubFeedAPI()
        await stub.setError(AnixartError.api(code: 401))
        let model = CommunityViewModel(api: stub)
        await model.load()
        #expect(model.phase == .needsSignIn)
        #expect(model.articles.isEmpty)
    }

    @Test("Mine and fresh keep separate snapshots")
    func separateTabs() async throws {
        let stub = StubFeedAPI()
        await stub.setPages(
            latest: [0: Page(content: [try makeArticle(10)], totalCount: 1, totalPageCount: 0, currentPage: 0)],
            mine: [0: Page(content: [try makeArticle(20)], totalCount: 1, totalPageCount: 0, currentPage: 0)]
        )
        let model = CommunityViewModel(api: stub)
        await model.load()
        #expect(model.articles.map(\.id) == [10])
        model.tab = .mine
        await model.load()
        #expect(model.articles.map(\.id) == [20])
        model.tab = .fresh
        #expect(model.articles.map(\.id) == [10])
    }
}
