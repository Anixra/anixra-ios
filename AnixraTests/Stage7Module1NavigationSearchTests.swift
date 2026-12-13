import Foundation
import Testing
@testable import Anixra

@Suite("Stage 7 Module 1 — Link Router, Universal Search & AppRouter")
struct Stage7Module1NavigationSearchTests {
    @Test("AnixartLinkRouter routes official Anixart domains and custom schemes internally")
    func linkRouterInternalDestinations() throws {
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://anixart.tv/release/20927")))
                == .route(.release(20927))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://mirror.anixart-app.com/collection/366143")))
                == .route(.collection(366143))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://beta.anixart.tv/profile/1599555")))
                == .route(.profile(1599555))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://anixart.app/channel/42")))
                == .route(.channel(42))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://anixartapp.com/article/777")))
                == .route(.article(777))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "https://anixart.tv/filter")))
                == .catalogFilter
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "anixart://release?id=20817")))
                == .route(.release(20817))
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "anixra://tab/community")))
                == .tab(.community)
        )
        #expect(
            AnixartLinkRouter.resolve(try #require(URL(string: "anixra://hashtag/%D0%B0%D0%BD%D0%B8%D0%BC%D0%B5")))
                == .hashtag("аниме")
        )
    }

    @Test("AnixartLinkRouter flags non-Anixart HTTP(S) URLs as external for confirmation")
    func linkRouterExternalAndUnsafe() throws {
        let external = try #require(URL(string: "https://shikimori.one/animes/52991"))
        #expect(AnixartLinkRouter.resolve(external) == .external(external))

        let anixartRootPage = try #require(URL(string: "https://anixart.tv/rules"))
        #expect(AnixartLinkRouter.resolve(anixartRootPage) == .external(anixartRootPage))

        let unsafe = try #require(URL(string: "javascript:void(0)"))
        #expect(AnixartLinkRouter.resolve(unsafe) == .ignore)
    }

    @Test("FeedSearchResponse decodes tags, channels, blogs, and articles; SearchRequest encodes camelCase searchBy")
    func feedSearchContract() throws {
        let req = SearchRequest(query: "#аниме", searchBy: 1)
        let reqJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(req)) as? [String: Any]
        #expect(reqJSON?["query"] as? String == "#аниме")
        #expect(reqJSON?["searchBy"] as? Int == 1)

        let raw = Data("""
        {
          "code": 0,
          "tags": { "content": ["аниме", "весна"], "total_count": 2, "total_page_count": 1, "current_page": 0 },
          "channels": { "content": [{"id": 10, "title": "Новости"}], "total_count": 1, "total_page_count": 1, "current_page": 0 },
          "blogs": { "content": [{"id": 11, "title": "Блог", "is_blog": true}], "total_count": 1, "total_page_count": 1, "current_page": 0 },
          "articles": { "content": [{"id": 99, "channel": {"id": 10, "title": "Новости"}, "payload": {}}], "total_count": 1, "total_page_count": 1, "current_page": 0 }
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(FeedSearchResponse.self, from: raw)
        #expect(decoded.code == 0)
        #expect(decoded.tags?.content == ["аниме", "весна"])
        #expect(decoded.channels?.content.first?.id == 10)
        #expect(decoded.blogs?.content.first?.id == 11)
        #expect(decoded.articles?.content.first?.id == 99)
    }

    @Test("AppRouter maintains independent per-tab paths and defaults searchScope to .all")
    @MainActor
    func routerStacksAndSearchScope() {
        let router = AppRouter()
        #expect(router.searchScope == .all)
        router.tab = .home
        router.push(.release(20927))
        router.push(.release(20927)) // deduplicates immediate identical top push
        #expect(router.paths[.home] == [.release(20927)])

        router.push(.channel(42), on: .community)
        #expect(router.tab == .community)
        #expect(router.paths[.community] == [.channel(42)])
        #expect(router.paths[.home] == [.release(20927)])

        router.popToRoot(for: .community)
        #expect(router.paths[.community] == [])
    }

    @Test("AppRouter deduplicates consecutive identical routes while preserving deeper non-adjacent revisits")
    @MainActor
    func routerDeduplicatesConsecutiveRoutesAndSupportsSettingsRoutes() {
        let router = AppRouter()
        router.homePath = [.release(10), .release(10), .profile(1), .release(10), .profile(2)]
        #expect(router.homePath == [.release(10), .profile(1), .release(10), .profile(2)])

        let subroute = AppRoute.settingsSubroute(.notifications)
        let picker = AppRoute.settingsPicker(.playbackRate)
        #expect(subroute.keepsTabBarVisible == true)
        #expect(picker.keepsTabBarVisible == true)
        #expect(AppRoute.article(1).keepsTabBarVisible == false)
        #expect(AppRoute.comments(1).keepsTabBarVisible == false)

        router.push(subroute, on: .home)
        router.push(picker, on: .home)
        router.push(picker, on: .home)
        #expect(router.homePath.suffix(2) == [subroute, picker])
    }

    @Test("popOne steps back one route at a time and never touches other tabs")
    @MainActor
    func popOneStepsBack() {
        let router = AppRouter()
        router.push(.release(1), on: .discover)
        router.push(.profile(2), on: .discover)
        router.push(.release(3), on: .home)
        #expect(router.popOne(for: .discover))
        #expect(router.discoverPath == [.release(1)])
        #expect(router.popOne(for: .discover))
        #expect(router.discoverPath.isEmpty)
        #expect(!router.popOne(for: .discover))
        #expect(router.homePath == [.release(3)])
    }
}
