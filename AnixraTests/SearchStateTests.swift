import Foundation
import Testing
@testable import Anixra

// MARK: - Stubs

private func makeSearchRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

/// Counts every read the search model performs and answers from memory.
private actor SearchStub: SearchAPI, DubberDirectoryAPI {
    struct Failure: Error, LocalizedError {
        var errorDescription: String? { "Тестовая ошибка сети" }
    }

    private(set) var filterRequests: [(filter: FilterRequest, page: Int)] = []
    private(set) var searchQueries: [(query: String, page: Int)] = []
    private var catalog: [Int] = []
    private var pages: [Int: [Int]] = [:]
    private var results: [String: [Int]] = [:]
    private var searchPages: [String: [Int: [Int]]] = [:]
    private var failNext = false

    func setCatalog(_ ids: [Int]) {
        catalog = ids
        pages = [:]
    }

    func setFilterPages(_ values: [Int: [Int]]) {
        pages = values
        catalog = []
    }

    func setResults(_ values: [String: [Int]]) {
        results = values
        searchPages = [:]
    }

    func setSearchPages(_ values: [String: [Int: [Int]]]) {
        searchPages = values
        results = [:]
    }

    func failNextRequest() {
        failNext = true
    }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        filterRequests.append((filter, page))
        if failNext {
            failNext = false
            throw Failure()
        }
        let content = (pages[page] ?? catalog).map(makeSearchRelease)
        return Page(content: content, totalCount: content.count, totalPageCount: 0, currentPage: page)
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        searchQueries.append((query, page))
        if failNext {
            failNext = false
            throw Failure()
        }
        let releases = (searchPages[query]?[page] ?? (results[query] ?? [])).map(makeSearchRelease)
        return SearchResponse(code: 0, related: nil, releases: releases)
    }

    func dubberDirectory() async throws -> [Dubber] {
        []
    }

    var requestCount: Int { filterRequests.count + searchQueries.count }
}

private actor FailingSearchStub: SearchAPI, DubberDirectoryAPI {
    private(set) var attempts = 0

    struct Failure: Error, LocalizedError {
        var errorDescription: String? { "Тестовая ошибка сети" }
    }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        attempts += 1
        throw Failure()
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        attempts += 1
        throw Failure()
    }

    func dubberDirectory() async throws -> [Dubber] { [] }
}

/// Holds the named reads until a test opens their gate. Arrival is signalled
/// after the call reaches the gate, so tests never race a sleep.
private actor GatedSearchStub: SearchAPI, DubberDirectoryAPI {
    private let pages: [String: [Int: [Int]]]
    private let gated: Set<String>
    private(set) var searchRequests: [(query: String, page: Int)] = []
    private var arrived: Set<String> = []
    private var opened: Set<String> = []
    private var arrivalWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var gateWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    init(pages: [String: [Int: [Int]]], gated: Set<String> = []) {
        self.pages = pages
        self.gated = gated
    }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        searchRequests.append((query, page))
        let key = Self.key(query, page)
        if gated.contains(key) {
            arrived.insert(key)
            if let waiters = arrivalWaiters.removeValue(forKey: key) {
                for waiter in waiters { waiter.resume() }
            }
            await wait(at: key)
        }
        let releases = (pages[query]?[page] ?? []).map(makeSearchRelease)
        return SearchResponse(code: 0, related: nil, releases: releases)
    }

    func dubberDirectory() async throws -> [Dubber] { [] }

    /// Returns once `search(query:page:)` has reached its gate.
    func waitUntilSuspended(query: String, page: Int) async {
        let key = Self.key(query, page)
        guard !arrived.contains(key) else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            arrivalWaiters[key, default: []].append(continuation)
        }
    }

    func release(query: String, page: Int) {
        let key = Self.key(query, page)
        opened.insert(key)
        if let waiters = gateWaiters.removeValue(forKey: key) {
            for waiter in waiters { waiter.resume() }
        }
    }

    private func wait(at key: String) async {
        guard !opened.contains(key) else { return }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            gateWaiters[key, default: []].append(continuation)
        }
    }

    private static func key(_ query: String, _ page: Int) -> String {
        "\(query)#\(page)"
    }
}

// MARK: - Filter fingerprint

@Suite("Search key")
@MainActor
struct SearchKeyTests {
    @Test("The same filter produces the same fingerprint regardless of array order")
    func fingerprintIsOrderIndependent() {
        var first = FilterRequest()
        first.genres = ["драма", "комедия"]
        first.types = [93, 10]
        var second = FilterRequest()
        second.genres = ["комедия", "драма"]
        second.types = [10, 93]
        // The arrays differ in order, so the request that goes on the wire does
        // too; only the cache key is order-independent.
        #expect(first.canonicalFingerprint == second.canonicalFingerprint)
    }

    @Test("Different filters produce different fingerprints")
    func fingerprintTracksFields() {
        var first = FilterRequest()
        first.statusId = 2
        var second = FilterRequest()
        second.statusId = 1
        #expect(first.canonicalFingerprint != second.canonicalFingerprint)

        var third = FilterRequest()
        third.isGenresExcludeModeEnabled = true
        #expect(FilterRequest().canonicalFingerprint != third.canonicalFingerprint)
    }

    @Test("Whitespace-only query changes collapse to one key, case does not")
    func keyNormalisation() async {
        let model = SearchViewModel(api: SearchStub())
        model.query = "  frieren   "
        let first = model.requestKey
        model.query = "frieren"
        #expect(model.requestKey == first)
        model.query = "Frieren"
        #expect(model.requestKey != first)
    }
}

// MARK: - Loading policy

@Suite("Search loading")
@MainActor
struct SearchLoadingTests {
    @Test("A second entry with the same key issues no request and keeps the list")
    func reentryIsFree() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2, 3])
        let model = SearchViewModel(api: stub)
        model.query = ""
        await model.ensureLoaded()
        #expect(model.releases.count == 3)
        let firstLoads = await stub.requestCount
        #expect(firstLoads == 1)

        // Tab re-entry, keyboard focus, return from a release: same key.
        for _ in 0..<10 {
            await model.ensureLoaded()
        }
        let loads = await stub.requestCount
        #expect(loads == 1)
        #expect(model.releases.count == 3)
        #expect(model.phase == .loaded)
    }

    @Test("Returning to a previous query restores its cached results")
    func cacheRoundTrip() async {
        let stub = SearchStub()
        await stub.setResults(["фрирен": [10, 11], "ванпис": [20]])
        let model = SearchViewModel(api: stub)

        model.query = "фрирен"
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [10, 11])

        model.query = "ванпис"
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [20])

        model.query = "фрирен"
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [10, 11])
        // Only the two first loads reached the network.
        let calls = await stub.searchQueries.count
        #expect(calls == 2)
    }

    @Test("A failure with no content is a failed state, not an empty list")
    func failureIsNamed() async {
        let stub = FailingSearchStub()
        let model = SearchViewModel(api: stub)
        await model.ensureLoaded()
        #expect(model.phase == .failed("Тестовая ошибка сети"))
        #expect(model.releases.isEmpty)
        let attempts = await stub.attempts
        #expect(attempts == 1)
    }

    @Test("Refresh failure keeps the visible list and reports the error")
    func refreshFailureKeepsContent() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2, 3])
        let model = SearchViewModel(api: stub)
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [1, 2, 3])

        await stub.failNextRequest()
        await model.refresh()

        #expect(model.releases.map(\.id) == [1, 2, 3])
        #expect(model.phase == .loaded)
        #expect(model.errorMessage == "Тестовая ошибка сети")
        #expect(!model.isRefreshing)
        let requests = await stub.requestCount
        #expect(requests == 2)
    }

    @Test("Accounts never share or restore each other's cached lists")
    func accountCacheIsolation() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2])
        let scope = ScopeBox("guest")
        let model = SearchViewModel(api: stub) { scope.value }

        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [1, 2])
        #expect(model.snapshotKey?.accountScope == "guest")

        scope.value = "account-7"
        await stub.setCatalog([7, 8])
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [7, 8])
        #expect(model.snapshotKey?.accountScope == "account-7")

        // Returning to the guest scope must not restore the pre-sign-in list.
        scope.value = "guest"
        await stub.setCatalog([9, 10])
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [9, 10])
        #expect(model.snapshotKey?.accountScope == "guest")

        let requests = await stub.requestCount
        #expect(requests == 3)
    }
}

// MARK: - Stale responses

@Suite("Search races")
@MainActor
struct SearchRaceTests {
    @Test("A gated older query never replaces the current results")
    func staleResponseIsDropped() async {
        let stub = GatedSearchStub(
            pages: ["медленный": [0: [5]], "быстрый": [0: [6]]],
            gated: ["медленный#0"]
        )
        let model = SearchViewModel(api: stub)

        model.query = "медленный"
        let slow = Task { await model.ensureLoaded() }
        await stub.waitUntilSuspended(query: "медленный", page: 0)

        model.query = "быстрый"
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [6])

        await stub.release(query: "медленный", page: 0)
        await slow.value
        #expect(model.releases.map(\.id) == [6])
        #expect(model.snapshotKey?.query == "быстрый")
    }

    @Test("A stale append cannot clear the next generation's append flag")
    func staleAppendKeepsNewAppendFlag() async {
        let firstPage = Array(100..<120)
        let firstAppend = Array(120..<125)
        let secondPage = Array(200..<220)
        let secondAppend = Array(220..<225)
        let stub = GatedSearchStub(
            pages: [
                "первый": [0: firstPage, 1: firstAppend],
                "второй": [0: secondPage, 1: secondAppend],
            ],
            gated: ["первый#1", "второй#1"]
        )
        let model = SearchViewModel(api: stub)

        model.query = "первый"
        await model.ensureLoaded()
        model.query = "второй"
        await model.ensureLoaded()
        // Restore the first query from cache so its append can start.
        model.query = "первый"
        await model.ensureLoaded()

        let stale = Task { await model.loadMore() }
        await stub.waitUntilSuspended(query: "первый", page: 1)

        // Another cached query restore advances the generation and ends the
        // previous append as far as the model is concerned.
        model.query = "второй"
        await model.ensureLoaded()

        let current = Task { await model.loadMore() }
        await stub.waitUntilSuspended(query: "второй", page: 1)
        #expect(model.isLoadingMore)

        await stub.release(query: "первый", page: 1)
        await stale.value
        // The old completion must not append, commit a page, or clear the
        // newer append's loading flag.
        #expect(model.isLoadingMore)
        #expect(model.releases.map(\.id) == secondPage)
        #expect(model.snapshotKey?.query == "второй")

        await stub.release(query: "второй", page: 1)
        await current.value
        #expect(!model.isLoadingMore)
        #expect(model.releases.map(\.id) == secondPage + secondAppend)
        let requests = await stub.searchRequests
        #expect(requests.map(\.page) == [0, 0, 1, 1])
    }
}

// MARK: - Pagination and anchors

@Suite("Search pages")
@MainActor
struct SearchPageTests {
    @Test("Pages are deduplicated within and across pages while the cursor advances")
    func pagesDeduplicateAndAdvanceCursor() async {
        let stub = SearchStub()
        await stub.setFilterPages([
            0: Array(1...23) + [1, 2],   // 25 rows, two duplicates inside the page
            1: Array(20...44),           // 25 rows, four ids repeat page 0
            2: Array(45...49),           // short final page
        ])
        let model = SearchViewModel(api: stub)
        model.query = ""

        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == Array(1...23))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        await model.loadMore()
        #expect(model.releases.map(\.id) == Array(1...44))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        await model.loadMore()
        #expect(model.releases.map(\.id) == Array(1...49))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        let requests = await stub.filterRequests
        #expect(requests.map(\.page) == [0, 1, 2])
    }

    @Test("Text pages are deduplicated within and across pages")
    func textPagesDeduplicate() async {
        let stub = SearchStub()
        await stub.setSearchPages([
            "запрос": [
                0: Array(1...19) + [1],       // 20 rows, one duplicate inside the page
                1: Array(19...38) + [20],     // 21 rows, 19 ids repeat page 0
                2: [39, 40],                  // short final page
            ],
        ])
        let model = SearchViewModel(api: stub)
        model.query = "запрос"

        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == Array(1...19))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        await model.loadMore()
        #expect(model.releases.map(\.id) == Array(1...38))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        await model.loadMore()
        #expect(model.releases.map(\.id) == Array(1...40))
        #expect(Set(model.releases.map(\.id)).count == model.releases.count)

        let requests = await stub.searchQueries
        #expect(requests.map(\.page) == [0, 1, 2])
    }

    @Test("The anchor survives a cached query round trip")
    func anchorCacheRoundTrip() async {
        let stub = SearchStub()
        await stub.setCatalog([10, 11, 12])
        await stub.setResults(["другой": [20]])
        let model = SearchViewModel(api: stub)

        model.query = ""
        await model.ensureLoaded()
        model.setAnchor(11)
        #expect(model.anchor == 11)

        model.query = "другой"
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [20])
        #expect(model.anchor == nil)

        model.query = ""
        await model.ensureLoaded()
        #expect(model.releases.map(\.id) == [10, 11, 12])
        #expect(model.anchor == 11)

        // The round trip reused both first pages instead of refetching.
        let filters = await stub.filterRequests.count
        let searches = await stub.searchQueries.count
        #expect(filters == 1)
        #expect(searches == 1)
    }
}

// MARK: - Applied filter

@Suite("Filters draft")
@MainActor
struct FiltersDraftTests {
    @Test("Applying a filter commits it exactly once")
    func applyCommits() {
        let model = SearchViewModel(api: SearchStub())
        var draft = FilterRequest()
        draft.statusId = 2
        let before = model.requestKey
        model.applyFilter(draft)
        #expect(model.filter.statusId == 2)
        #expect(model.requestKey != before)
    }

    @Test("Applying the same filter is a no-op")
    func applyIdempotent() {
        let model = SearchViewModel(api: SearchStub())
        let original = model.requestKey
        model.applyFilter(FilterRequest())
        #expect(model.requestKey == original)
        #expect(model.filter == FilterRequest())
    }

    @Test("Apply and search clears the query and performs one filtered read")
    func applyAndSearchClearsQueryAndSendsOneRequest() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2, 3])
        let model = SearchViewModel(api: stub)
        model.query = "старый запрос"

        var filter = FilterRequest()
        filter.statusId = 2
        filter.genres = ["драма", "комедия"]
        filter.types = [1, 3]
        filter.sort = 1
        await model.applyAndSearch(filter)

        #expect(model.query.isEmpty)
        #expect(model.filter == filter)
        #expect(model.releases.map(\.id) == [1, 2, 3])

        let requests = await stub.filterRequests
        #expect(requests.count == 1)
        #expect(requests.first?.filter == filter)
        #expect(requests.first?.page == 0)
        let searches = await stub.searchQueries.count
        #expect(searches == 0)
        let total = await stub.requestCount
        #expect(total == 1)
    }
}

/// A mutable scope holder, so a test can simulate sign-in between two loads.
@MainActor
private final class ScopeBox {
    var value: String
    init(_ value: String) { self.value = value }
}
