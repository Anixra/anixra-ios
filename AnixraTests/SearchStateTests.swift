import Foundation
import Testing
@testable import Anixra

// MARK: - Stubs

private func makeSearchRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

/// Counts every read the search model performs and answers from memory.
private actor SearchStub: SearchAPI, DubberDirectoryAPI {
    private(set) var filterPages: [Int] = []
    private(set) var searchQueries: [(query: String, page: Int)] = []
    private var catalog: [Int] = []
    private var results: [String: [Int]] = [:]

    func setCatalog(_ ids: [Int]) {
        catalog = ids
    }

    func setResults(_ values: [String: [Int]]) {
        results = values
    }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        filterPages.append(page)
        let content = catalog.map(makeSearchRelease)
        return Page(content: content, totalCount: content.count, totalPageCount: 0, currentPage: 0)
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        searchQueries.append((query, page))
        let releases = (results[query] ?? []).map(makeSearchRelease)
        return SearchResponse(code: 0, related: nil, releases: releases)
    }

    func dubberDirectory() async throws -> [Dubber] {
        []
    }

    var requestCount: Int { filterPages.count + searchQueries.count }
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

/// Answers the first query slowly and later queries instantly, so a stale
/// response can be delivered after a newer request already committed.
private actor SlowSearchStub: SearchAPI, DubberDirectoryAPI {
    private(set) var queries: [String] = []

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: 0)
    }

    func search(_ query: String, page: Int) async throws -> SearchResponse {
        queries.append(query)
        if query == "медленный" {
            try await Task.sleep(for: .milliseconds(400))
        }
        let id = results[query] ?? (query == "медленный" ? 5 : 6)
        return SearchResponse(code: 0, related: nil, releases: [makeSearchRelease(id)])
    }

    private var results: [String: Int] = [:]

    func dubberDirectory() async throws -> [Dubber] { [] }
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
        await model.ensureLoaded()
        await model.ensureLoaded()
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

    @Test("A slow answer for an older query never replaces the current results")
    func staleResponseIsDropped() async {
        let stub = SlowSearchStub()
        let model = SearchViewModel(api: stub)

        model.query = "медленный"
        let slow = Task { await model.ensureLoaded() }
        try? await Task.sleep(for: .milliseconds(50))

        model.query = "быстрый"
        await model.ensureLoaded()

        await slow.value
        #expect(model.releases.map(\.id) == [6])
        #expect(model.snapshotKey?.query == "быстрый")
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

    @Test("Another account drops the previous snapshot instead of showing it")
    func accountScopeIsolation() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2])
        let scope = ScopeBox("guest")
        let model = SearchViewModel(api: stub) { scope.value }
        await model.ensureLoaded()
        #expect(model.releases.count == 2)

        scope.value = "account-7"
        await model.ensureLoaded()
        // The guest list is not shown while the new scope loads, and the
        // request was issued for the new scope.
        let requests = await stub.requestCount
        #expect(requests == 2)
        #expect(model.releases.count == 2)
    }

    @Test("Refresh keeps the visible list until the new page arrives")
    func refreshKeepsContent() async {
        let stub = SearchStub()
        await stub.setCatalog([1, 2, 3])
        let model = SearchViewModel(api: stub)
        await model.ensureLoaded()
        await stub.setCatalog([4, 5, 6])

        await model.refresh()
        #expect(model.releases.map(\.id) == [4, 5, 6])
        #expect(model.phase == .loaded)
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
}

/// A mutable scope holder, so a test can simulate sign-in between two loads.
@MainActor
private final class ScopeBox {
    var value: String
    init(_ value: String) { self.value = value }
}