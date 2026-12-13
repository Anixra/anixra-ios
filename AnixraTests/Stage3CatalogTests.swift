import Foundation
import Testing
@testable import Anixra

private func stage3Release(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз " + String(id))
}

private actor Stage3Catalog: CatalogAPI {
    private(set) var filters: [FilterRequest] = []
    private let pages: [Int: [Int]]

    init(pages: [Int: [Int]]) { self.pages = pages }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        filters.append(filter)
        let content = (pages[page] ?? []).map(stage3Release)
        return Page(content: content, totalCount: content.count, totalPageCount: 0, currentPage: page)
    }

    func schedule() async throws -> ScheduleResponse {
        ScheduleResponse(code: 0, monday: [], tuesday: [], wednesday: [], thursday: [], friday: [], saturday: [], sunday: [])
    }
}

private actor Stage3Collections: CollectionAPI {
    private(set) var releasePages: [Int] = []
    private let pages: [Int: [Int]]
    private let totalCount: Int

    init(pages: [Int: [Int]], totalCount: Int) {
        self.pages = pages
        self.totalCount = totalCount
    }

    func collection(id: Int) async throws -> CollectionDetailResponse {
        let object: [String: Any] = [
            "code": 0,
            "collection": [
                "id": id, "title": "Тестовая коллекция", "description": "",
                "image": "", "release_count": totalCount, "favorites_count": 0,
                "comment_count": 0, "is_private": false, "is_deleted": false,
                "is_favorite": false, "releases_preview": []
            ],
            "watching_count": 0, "plan_count": 0, "completed_count": 0,
            "hold_on_count": 0, "dropped_count": 0
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(CollectionDetailResponse.self, from: data)
    }

    func collectionReleases(id: Int, page: Int) async throws -> Page<AnimeRelease> {
        releasePages.append(page)
        let content = (pages[page] ?? []).map(stage3Release)
        return Page(content: content, totalCount: totalCount, totalPageCount: 0, currentPage: page)
    }

    func randomRelease() async throws -> AnimeRelease { stage3Release(17231) }
}

private actor Stage3Search: SearchAPI, DubberDirectoryAPI {
    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        SearchResponse(code: 0, related: nil, releases: [])
    }

    func dubberDirectory() async throws -> [Dubber] { [] }
}

@Suite("Stage 3 home sections")
@MainActor
struct Stage3HomeTests {
    @Test("Anime and donghua are country filters, movies and OVA are categories")
    func sectionMapping() {
        let anime = HomeViewModel.filter(for: .anime)
        #expect(anime.country == "Япония")
        #expect(anime.categoryId == nil)
        #expect(anime.statusId == nil)
        let donghua = HomeViewModel.filter(for: .donghua)
        #expect(donghua.country == "Китай")
        #expect(donghua.categoryId == nil)
        #expect(HomeViewModel.filter(for: .movies).categoryId == 2)
        #expect(HomeViewModel.filter(for: .ova).categoryId == 3)
        #expect(HomeViewModel.filter(for: .movies).country == nil)
    }

    @Test("Custom tab sends its saved filter, not a default one")
    func customTabUsesSavedFilter() async {
        var saved = FilterRequest()
        saved.statusId = 2
        saved.country = "Китай"
        saved.genres = ["драма"]
        let catalog = Stage3Catalog(pages: [0: [1, 2, 3]])
        let model = HomeViewModel(api: catalog, initialSection: .custom, customFilter: saved)
        await model.ensureLoaded()
        #expect(model.releases(for: .custom).map { $0.id } == [1, 2, 3])
        let sent = await catalog.filters
        #expect(sent.count == 1)
        #expect(sent.first == saved)
    }

    @Test("Unconfigured custom tab is an empty state with zero requests")
    func customTabUnconfigured() async {
        let catalog = Stage3Catalog(pages: [0: [1]])
        let model = HomeViewModel(api: catalog, initialSection: .custom)
        await model.ensureLoaded()
        #expect(model.phase(for: .custom) == .empty)
        #expect(model.releases(for: .custom).isEmpty)
        let sent = await catalog.filters
        #expect(sent.isEmpty)
    }

    @Test("Changing the custom filter invalidates its cached feed")
    func customFilterChangeResetsFeed() async {
        let catalog = Stage3Catalog(pages: [0: [1, 2]])
        var first = FilterRequest()
        first.statusId = 2
        let model = HomeViewModel(api: catalog, initialSection: .custom, customFilter: first)
        await model.ensureLoaded()
        #expect(model.phase(for: .custom) == .loaded)
        var second = FilterRequest()
        second.statusId = 1
        model.setCustomFilter(second)
        #expect(model.phase(for: .custom) == .idle)
        #expect(model.customFilter == second)
    }
}

@Suite("Stage 3 home preferences")
@MainActor
struct Stage3PreferencesTests {
    @Test("Default section and custom filter survive a restart, reset clears both")
    func persistenceAndReset() {
        let suite = "AnixraTests.Stage3Home"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let preferences = HomePreferences(defaults: defaults)
        #expect(preferences.defaultSection == .latest)
        #expect(!preferences.isCustomConfigured)
        var filter = FilterRequest()
        filter.country = "Япония"
        filter.ageRatings = [4, 5]
        preferences.setDefaultSection(.ongoing)
        preferences.setCustomFilter(filter)
        let restored = HomePreferences(defaults: defaults)
        #expect(restored.defaultSection == .ongoing)
        #expect(restored.customFilter == filter)
        restored.reset()
        #expect(restored.defaultSection == .latest)
        #expect(restored.customFilter == nil)
        defaults.removePersistentDomain(forName: suite)
    }
}

@Suite("Stage 3 collections")
@MainActor
struct Stage3CollectionTests {
    @Test("Has-more stops on a short page, on no new ids and at the total")
    func hasMoreRules() {
        #expect(CollectionDetailViewModel.hasMore(received: 25, added: 25, loaded: 25, totalCount: 100))
        #expect(!CollectionDetailViewModel.hasMore(received: 5, added: 5, loaded: 30, totalCount: 30))
        #expect(!CollectionDetailViewModel.hasMore(received: 25, added: 0, loaded: 25, totalCount: 100))
        #expect(!CollectionDetailViewModel.hasMore(received: 25, added: 25, loaded: 100, totalCount: 100))
    }

    @Test("A collection loads past its preview: two pages, no duplicates")
    func loadsAllPages() async {
        let page0 = Array(0..<25)
        let page1 = Array(20..<30)
        let stub = Stage3Collections(pages: [0: page0, 1: page1], totalCount: 30)
        let model = CollectionDetailViewModel(api: stub, collectionID: 366143)
        await model.load()
        #expect(model.detail?.releaseCount == 30)
        #expect(model.releases.count == 25)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.releases.map { $0.id } == Array(0..<30))
        #expect(!model.hasMore)
        let requested = await stub.releasePages
        #expect(requested == [0, 1])

        // `.task` re-fires on navigation pop: a plain load must keep everything.
        await model.load()
        #expect(model.releases.count == 30)
        #expect(model.phase == .loaded)
        #expect(await stub.releasePages == [0, 1])
    }
}

@Suite("Stage 3 filters")
@MainActor
struct Stage3FilterTests {
    @Test("Active count covers the extended fields")
    func activeCountExtended() {
        let model = SearchViewModel(api: Stage3Search())
        #expect(model.activeFilterCount == 0)
        var filter = FilterRequest()
        filter.country = "Япония"
        filter.ageRatings = [1, 5]
        filter.profileListExclusions = [1, 3]
        filter.episodesFrom = 12
        model.filter = filter
        #expect(model.activeFilterCount == 6)
    }

    @Test("Extended fields change the canonical fingerprint and round-trip in JSON")
    func fingerprintAndCoding() throws {
        var extended = FilterRequest()
        extended.country = "Китай"
        extended.genresMode = 1
        extended.ageRatings = [5]
        extended.profileListExclusions = [3]
        extended.episodeDurationTo = 24
        #expect(extended.canonicalFingerprint != FilterRequest().canonicalFingerprint)
        let data = try JSONEncoder().encode(extended)
        let decoded = try JSONDecoder().decode(FilterRequest.self, from: data)
        #expect(decoded == extended)
    }
}
