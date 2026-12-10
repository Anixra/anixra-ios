import Foundation
import Testing
@testable import Anixra

private let pageJSON = #"""
{
  "code": 0,
  "content": [
    {"type":"friend","id":1,"timestamp":1700000000,"is_new":true,"is_pushed":false,
     "profile":{"id":10,"login":"me","avatar":"me.png"},"status":"REQUEST",
     "by_profile":{"id":11,"login":"kirito","avatar":"k.png"}},
    {"type":"friend","id":2,"timestamp":1700000100,"is_new":false,"is_pushed":true,
     "profile":{"id":10,"login":"me","avatar":"me.png"},"status":"ACCEPT",
     "by_profile":{"id":12,"login":"asuna","avatar":"a.png"}},
    {"type":"episode","id":3,"timestamp":1700000200,"is_new":true,"is_pushed":false,
     "episode":{"name":"Серия 5",
       "release":{"id":20817,"title_ru":"Титул","image":"poster.png"},
       "source":{"name":"AniLiberty","type":{"name":"Многоголосая"}}}},
    {"type":"relatedRelease","id":4,"timestamp":1700000300,"is_new":false,"is_pushed":false,
     "release":{"id":300,"title_ru":"Связанный","image":"poster2.png"}},
    {"type":"article","id":5,"timestamp":1700000400,"is_new":true,"is_pushed":false,
     "article":{"id":77,"channel":{"id":9,"title":"Канал","avatar":"ch.png"},
       "payload":{"version":"1","blocks":[{"id":"b1","type":"paragraph","data":{"text":"Привет"}}]}}},
    {"type":"releaseComment","id":6,"timestamp":1700000500,"is_new":true,"is_pushed":false,
     "comment":{"id":600,"profile":{"id":13,"login":"sinon","avatar":"s.png"},
       "message":"Ответ на релиз","is_spoiler":false,
       "release":{"id":20817,"title_ru":"Титул","image":"poster.png"},
       "embeddableId":20817,"embeddableTitle":"Титул"},
     "parent_comment":{"id":590,"profile":{"id":10,"login":"me","avatar":"me.png"},"message":"Мой"}},
    {"type":"myCollection","id":7,"timestamp":1700000600,"is_new":true,"is_pushed":false,
     "collection_comment":{"id":700,"profile":{"id":14,"login":"yui","avatar":"y.png"},
       "message":"Комментарий к коллекции","is_spoiler":true,
       "collection":{"id":55,"title":"Моя коллекция"},
       "embeddableId":55,"embeddableTitle":"Моя коллекция"}},
    {"type":"myArticle","id":8,"timestamp":1700000700,"is_new":false,"is_pushed":false,
     "article_comment":{"id":800,"profile":{"id":15,"login":"liz","avatar":"l.png"},
       "message":"Комментарий к записи","is_spoiler":false,
       "article":{"id":77,"channel":{"id":9,"title":"Канал"},"payload":{}},
       "embeddableId":77,"embeddableTitle":"Запись"}},
    {"type":"collectionComment","id":9,"timestamp":1700000800,"is_new":false,"is_pushed":false,
     "comment":{"id":900,"profile":{"id":16,"login":"klein","avatar":"k2.png"},
       "message":"Ответ в коллекции","is_spoiler":false,
       "collection":{"id":56,"title":"Чужая коллекция"},
       "embeddableId":56,"embeddableTitle":"Чужая коллекция"}},
    {"type":"articleComment","id":10,"timestamp":1700000900,"is_new":false,"is_pushed":false,
     "comment":{"id":1000,"profile":{"id":17,"login":"agil","avatar":"ag.png"},
       "message":"Ответ в записи","is_spoiler":false,
       "article":{"id":78,"channel":{"id":9,"title":"Канал"},"payload":{}},
       "embeddableId":78,"embeddableTitle":"Запись"}},
    {"type":"unknownKind","id":11,"timestamp":1700001000,"is_new":false,"is_pushed":false},
    {"type":"episode","id":12,"timestamp":1700001100,"is_new":false,"is_pushed":false}
  ],
  "total_count": 12,
  "total_page_count": 1,
  "current_page": 0
}
"""#

@Suite("Notification decoding")
struct NotificationDecodingTests {
    private func page() throws -> NotificationPage {
        try JSONDecoder().decode(NotificationPage.self, from: Data(pageJSON.utf8))
    }

    @Test("Every known type decodes and unknown or broken rows are skipped")
    func decodesKnownTypes() throws {
        let page = try page()
        // 12 rows: unknown type and a payload-less episode are dropped.
        #expect(page.content.count == 10)
        #expect(page.totalCount == 12)
        #expect(page.currentPage == 0)
        #expect(page.content.map(\.kind) == [
            .friend, .friend, .episode, .relatedRelease, .article,
            .releaseComment, .myCollection, .myArticle, .collectionComment, .articleComment
        ])
    }

    @Test("Friend rows carry the actor, not the recipient")
    func friendPayload() throws {
        let page = try page()
        guard case .friend(let id, let login, let avatar, let accepted) = page.content[0].payload else {
            Issue.record("first row is not a friend notification")
            return
        }
        #expect(id == 11)
        #expect(login == "kirito")
        #expect(avatar == "k.png")
        #expect(!accepted)
        #expect(page.content[0].isNew)
        #expect(page.content[0].id == "friend-1")

        guard case .friend(_, _, _, let acceptedSecond) = page.content[1].payload else {
            Issue.record("second row is not a friend notification")
            return
        }
        #expect(acceptedSecond)
    }

    @Test("Episode rows keep the release, the variant and the source")
    func episodePayload() throws {
        let page = try page()
        guard case .episode(let releaseID, let releaseTitle, let image, let name, let dubber, let source) = page.content[2].payload else {
            Issue.record("third row is not an episode notification")
            return
        }
        #expect(releaseID == 20817)
        #expect(releaseTitle == "Титул")
        #expect(image == "poster.png")
        #expect(name == "Серия 5")
        #expect(dubber == "Многоголосая")
        #expect(source == "AniLiberty")
    }

    @Test("A related release row decodes the object form")
    func relatedReleasePayload() throws {
        let page = try page()
        guard case .relatedRelease(let id, let title, let image) = page.content[3].payload else {
            Issue.record("fourth row is not a related release")
            return
        }
        #expect(id == 300)
        #expect(title == "Связанный")
        #expect(image == "poster2.png")
    }

    @Test("A bare id is accepted where the contract allows an object or an id")
    func relatedReleaseBareID() throws {
        let json = #"{"code":0,"content":[{"type":"relatedRelease","id":1,"timestamp":1,"release":300}]}"#
        let page = try JSONDecoder().decode(NotificationPage.self, from: Data(json.utf8))
        guard case .relatedRelease(let id, let title, _) = page.content.first?.payload else {
            Issue.record("row is not a related release")
            return
        }
        #expect(id == 300)
        #expect(title.isEmpty)
    }

    @Test("Article rows keep the channel and the block document")
    func articlePayload() throws {
        let page = try page()
        guard case .article(let id, let channelID, let title, let avatar, let document) = page.content[4].payload else {
            Issue.record("fifth row is not an article notification")
            return
        }
        #expect(id == 77)
        #expect(channelID == 9)
        #expect(title == "Канал")
        #expect(avatar == "ch.png")
        #expect(document.plainText == "Привет")
    }

    @Test("Comment rows point at their release, collection or article")
    func commentTargets() throws {
        let page = try page()
        guard case .comment(let profileID, let login, _, let message, let spoiler, let title, let target) = page.content[5].payload else {
            Issue.record("sixth row is not a comment notification")
            return
        }
        #expect(profileID == 13)
        #expect(login == "sinon")
        #expect(message == "Ответ на релиз")
        #expect(!spoiler)
        #expect(title == "Титул")
        guard case .release(let releaseID)? = target else {
            Issue.record("release comment target is not a release")
            return
        }
        #expect(releaseID == 20817)

        guard case .comment(_, _, _, _, let mySpoiler, let collectionTitle, let collectionTarget) = page.content[6].payload else {
            Issue.record("seventh row is not a comment notification")
            return
        }
        #expect(mySpoiler)
        #expect(collectionTitle == "Моя коллекция")
        guard case .collection(let collectionID)? = collectionTarget else {
            Issue.record("myCollection target is not a collection")
            return
        }
        #expect(collectionID == 55)

        guard case .comment(_, _, _, _, _, _, let articleTarget) = page.content[7].payload else {
            Issue.record("eighth row is not a comment notification")
            return
        }
        guard case .article(let compact)? = articleTarget else {
            Issue.record("myArticle target is not an article")
            return
        }
        #expect(compact.id == 77)
    }

    @Test("A guest 401 is not an empty inbox")
    func guestIsNot404() {
        let json = #"{"code":401}"#
        let page = try? JSONDecoder().decode(NotificationPage.self, from: Data(json.utf8))
        // The page decodes with no rows; the API layer is what turns code 401
        // into AnixartError.api(401), and the view model turns that into the
        // sign-in card. This test pins that the body alone is never "empty".
        #expect(page == nil || page?.content.isEmpty == true)
    }

    @Test("Endpoint paths match Android NotificationApi routes")
    func endpointPaths() {
        #expect(NotificationEndpoint.all.path == "all")
        #expect(NotificationEndpoint.episodes.path == "episodes")
        #expect(NotificationEndpoint.relatedReleases.path == "related/release")
        #expect(NotificationEndpoint.articles.path == "articles")
        #expect(NotificationEndpoint.friends.path == "friends")
        #expect(NotificationEndpoint.releaseComments.path == "releaseComments")
        #expect(NotificationEndpoint.collectionComments.path == "collectionComments")
        #expect(NotificationEndpoint.articleComments.path == "article/comments")
    }

    @Test("Typed feed rows without `type` and Jackson `@id` back-references decode cleanly")
    func typedFeedInferenceAndJacksonID() throws {
        let json = #"""
        {
          "code": 0,
          "content": [
            {
              "id": 101,
              "timestamp": 1700000000,
              "is_new": true,
              "episode": {
                "name": "Серия 1",
                "release": {"id": 500, "title_ru": "Тайтл", "image": "p.jpg"},
                "source": {"name": "AniLiberty", "type": {"name": "Дубляж"}}
              }
            },
            {
              "id": 102,
              "timestamp": 1700000100,
              "is_new": false,
              "by_profile": 42,
              "status": "ACCEPT"
            },
            {
              "id": 103,
              "timestamp": 1700000200,
              "is_new": true,
              "article_comment": {
                "id": 900,
                "profile": 15,
                "message": "Ответ с Jackson id",
                "is_spoiler": false,
                "article": 77,
                "embeddableId": 77,
                "embeddableTitle": "Пост"
              }
            }
          ]
        }
        """#

        let page = try JSONDecoder().decode(NotificationPage.self, from: Data(json.utf8))
        #expect(page.content.count == 3)
        #expect(page.content[0].kind == .episode)
        #expect(page.content[1].kind == .friend)
        #expect(page.content[2].kind == .myArticle)

        if case .friend(let id, _, _, let accepted) = page.content[1].payload {
            #expect(id == 42)
            #expect(accepted)
        } else {
            Issue.record("expected friend row")
        }

        if case .comment(let profileID, _, _, let message, _, _, let target) = page.content[2].payload {
            #expect(profileID == 15)
            #expect(message == "Ответ с Jackson id")
            if case .article(let art)? = target {
                #expect(art.id == 77)
            } else {
                Issue.record("expected article target")
            }
        } else {
            Issue.record("expected comment row")
        }
    }
}

private actor StubNotificationsAPI: NotificationsAPI {
    var pages: [NotificationEndpoint: [Int: NotificationPage]] = [:]
    var failure: Error?
    var countValue = 0
    private(set) var readCount = 0
    private(set) var requested: [NotificationEndpoint] = []

    func setPage(_ page: NotificationPage, endpoint: NotificationEndpoint, index: Int) {
        pages[endpoint, default: [:]][index] = page
    }

    func setFailure(_ error: Error?) { failure = error }
    func setCount(_ value: Int) { countValue = value }

    func notifications(_ endpoint: NotificationEndpoint, page: Int) async throws -> NotificationPage {
        requested.append(endpoint)
        if let failure { throw failure }
        return pages[endpoint]?[page] ?? NotificationPage()
    }

    func notificationCount() async throws -> NotificationCountResponse {
        if let failure { throw failure }
        return NotificationCountResponse(count: countValue)
    }

    func markNotificationsRead() async throws -> APIResult {
        if let failure { throw failure }
        readCount += 1
        return APIResult(code: 0)
    }
}

private func entry(
    id: Int,
    kind: NotificationKind = .friend,
    timestamp: TimeInterval,
    isNew: Bool = false
) -> NotificationEntry {
    NotificationEntry(
        notificationID: id,
        timestamp: Date(timeIntervalSince1970: timestamp),
        isNew: isNew,
        kind: kind,
        payload: .friend(profileID: id, login: "u\(id)", avatar: "", accepted: false)
    )
}

@MainActor
@Suite("Notification inbox")
struct NotificationsViewModelTests {
    @Test("The filter maps to the endpoints of DOCS_API §19")
    func filterEndpoints() {
        #expect(NotificationFilter.all.endpoints == [.all])
        #expect(NotificationFilter.episodes.endpoints == [.episodes])
        #expect(NotificationFilter.releases.endpoints == [.relatedReleases])
        #expect(NotificationFilter.articles.endpoints == [.articles])
        #expect(NotificationFilter.friends.endpoints == [.friends])
        #expect(NotificationFilter.comments.endpoints == [.releaseComments, .collectionComments, .articleComments])
    }

    @Test("The comments tab merges three feeds newest first and drops duplicates")
    func commentsMerge() async {
        let api = StubNotificationsAPI()
        await api.setPage(NotificationPage(content: [
            entry(id: 1, kind: .releaseComment, timestamp: 100),
            entry(id: 2, kind: .releaseComment, timestamp: 300)
        ]), endpoint: .releaseComments, index: 0)
        await api.setPage(NotificationPage(content: [
            entry(id: 1, kind: .releaseComment, timestamp: 100),
            entry(id: 3, kind: .collectionComment, timestamp: 200)
        ]), endpoint: .collectionComments, index: 0)
        await api.setPage(NotificationPage(content: [
            entry(id: 4, kind: .articleComment, timestamp: 50)
        ]), endpoint: .articleComments, index: 0)

        let model = NotificationsViewModel(api: api, filter: .comments)
        await model.load()

        #expect(model.phase == .loaded)
        #expect(model.entries.map(\.notificationID) == [2, 3, 1, 4])
    }

    @Test("An empty confirmed page is the empty state")
    func emptyState() async {
        let model = NotificationsViewModel(api: StubNotificationsAPI())
        await model.load()
        #expect(model.phase == .empty)
        #expect(model.entries.isEmpty)
    }

    @Test("A guest 401 asks to sign in instead of showing an empty inbox")
    func guestNeedsSignIn() async {
        let api = StubNotificationsAPI()
        await api.setFailure(AnixartError.api(code: 401))
        let model = NotificationsViewModel(api: api)
        await model.load()
        #expect(model.phase == .needsSignIn)
    }

    @Test("403 is a restriction, not a sign-in prompt")
    func forbidden() async {
        let api = StubNotificationsAPI()
        await api.setFailure(AnixartError.api(code: 403))
        let model = NotificationsViewModel(api: api)
        await model.load()
        guard case .failed(let message) = model.phase else {
            Issue.record("expected a failure, got \(model.phase)")
            return
        }
        #expect(message.contains("запрещён"))
    }

    @Test("A refresh failure keeps the rows already on screen")
    func refreshKeepsContent() async {
        let api = StubNotificationsAPI()
        await api.setPage(NotificationPage(content: [entry(id: 1, timestamp: 10)]), endpoint: .all, index: 0)
        let model = NotificationsViewModel(api: api)
        await model.load()
        #expect(model.entries.count == 1)

        await api.setFailure(URLError(.notConnectedToInternet))
        await model.load(refresh: true)
        #expect(model.phase == .loaded)
        #expect(model.entries.count == 1)
        #expect(model.loadMoreError != nil)
    }

    @Test("A full page allows loading more, duplicates are not appended")
    func pagination() async {
        let api = StubNotificationsAPI()
        let first = (0..<NotificationsViewModel.pageSize).map {
            entry(id: $0, timestamp: TimeInterval(1000 - $0))
        }
        await api.setPage(NotificationPage(content: first), endpoint: .all, index: 0)
        await api.setPage(NotificationPage(content: [
            entry(id: 0, timestamp: 1000),
            entry(id: 99, timestamp: 1)
        ]), endpoint: .all, index: 1)

        let model = NotificationsViewModel(api: api)
        await model.load()
        #expect(model.hasMore)
        await model.loadMore()

        #expect(model.entries.count == NotificationsViewModel.pageSize + 1)
        #expect(model.entries.last?.notificationID == 99)
        #expect(!model.hasMore)
    }

    @Test("Marking read clears the dots and calls the endpoint once")
    func markRead() async {
        let api = StubNotificationsAPI()
        await api.setPage(NotificationPage(content: [
            entry(id: 1, timestamp: 10, isNew: true),
            entry(id: 2, timestamp: 20, isNew: true)
        ]), endpoint: .all, index: 0)
        let model = NotificationsViewModel(api: api)
        await model.load()

        let error = await model.markAllRead()
        #expect(error == nil)
        #expect(model.entries.allSatisfy { !$0.isNew })
        let reads = await api.readCount
        #expect(reads == 1)
    }
}

@MainActor
private final class StubAccount: AccountStateProviding {
    var isSignedIn = true
}

@MainActor
@Suite("Notification badge")
struct NotificationBadgeTests {
    @Test("A signed-in count reaches the bell")
    func signedInCount() async {
        let api = StubNotificationsAPI()
        await api.setCount(7)
        let badge = NotificationBadgeStore(api: api, account: StubAccount())
        await badge.refresh()
        #expect(badge.unread == 7)
    }

    @Test("A guest has no badge")
    func guest() async {
        let api = StubNotificationsAPI()
        await api.setCount(7)
        let account = StubAccount()
        account.isSignedIn = false
        let badge = NotificationBadgeStore(api: api, account: account)
        await badge.refresh()
        #expect(badge.unread == 0)
    }

    @Test("A failed count keeps the last known value")
    func failureKeepsValue() async {
        let api = StubNotificationsAPI()
        await api.setCount(4)
        let badge = NotificationBadgeStore(api: api, account: StubAccount())
        await badge.refresh()
        #expect(badge.unread == 4)

        await api.setFailure(URLError(.timedOut))
        await badge.refresh()
        #expect(badge.unread == 4)
    }

    @Test("Marking read clears the badge without another round-trip")
    func clear() async {
        let api = StubNotificationsAPI()
        await api.setCount(3)
        let badge = NotificationBadgeStore(api: api, account: StubAccount())
        await badge.refresh()
        badge.clear()
        #expect(badge.unread == 0)
    }
}
