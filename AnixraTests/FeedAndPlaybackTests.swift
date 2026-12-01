import Foundation
import Testing
@testable import Anixra

// MARK: - Helpers

private func fixtureJSON(_ name: String) throws -> Data {
    let testFile = URL(fileURLWithPath: #filePath)
    let url = testFile.deletingLastPathComponent()
        .appendingPathComponent("Fixtures")
        .appendingPathComponent("\(name).json")
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw NSError(domain: "AnixraTests", code: 2, userInfo: [
            NSLocalizedDescriptionKey: "Missing fixture \(name) at \(url.path)",
        ])
    }
    return try Data(contentsOf: url)
}

private func makeRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

// MARK: - Catalog stubs

private actor StubCatalog: CatalogAPI {
    private let pages: [Int: [Int: [AnimeRelease]]]
    private let delayMilliseconds: Int
    private(set) var requests: [(status: Int, page: Int)] = []

    init(pages: [Int: [Int: [AnimeRelease]]], delayMilliseconds: Int = 0) {
        self.pages = pages
        self.delayMilliseconds = delayMilliseconds
    }

    func filter(_ filter: FilterRequest, page: Int) async throws -> Page<AnimeRelease> {
        let key = filter.statusId ?? -1
        requests.append((key, page))
        if delayMilliseconds > 0 {
            try await Task.sleep(for: .milliseconds(delayMilliseconds))
        }
        let content = pages[key]?[page] ?? []
        return Page(
            content: content,
            totalCount: content.count,
            totalPageCount: 0,
            currentPage: 0
        )
    }

    func schedule() async throws -> ScheduleResponse {
        ScheduleResponse(
            code: 0,
            monday: [], tuesday: [], wednesday: [], thursday: [],
            friday: [], saturday: [], sunday: []
        )
    }

    func requestCount(status: Int, page: Int) -> Int {
        requests.filter { $0.status == status && $0.page == page }.count
    }
}

// MARK: - Catalog tests

@Suite("Catalog feed")
@MainActor
struct CatalogFeedTests {
    @Test("Status chips map to filter status_id, latest keeps sort 0")
    func statusMapping() {
        #expect(HomeViewModel.filter(for: .latest).statusId == nil)
        #expect(HomeViewModel.filter(for: .latest).sort == 0)
        #expect(HomeViewModel.filter(for: .ongoing).statusId == 2)
        #expect(HomeViewModel.filter(for: .announced).statusId == 3)
        #expect(HomeViewModel.filter(for: .completed).statusId == 1)
        // A status is never a category id.
        #expect(HomeViewModel.filter(for: .ongoing).categoryId == nil)
    }

    @Test("Live catalog quirk: page counters stay 0 but more pages exist")
    func paginationStopRules() {
        // Full page with the server's bogus totals: keep going.
        #expect(HomeViewModel.hasMore(
            received: 25, added: 25, nextPage: 1,
            totalPageCount: 0, totalCount: 25
        ))
        // Short page is the authoritative end.
        #expect(!HomeViewModel.hasMore(
            received: 10, added: 10, nextPage: 2,
            totalPageCount: 0, totalCount: 25
        ))
        // Empty page ends the feed.
        #expect(!HomeViewModel.hasMore(
            received: 0, added: 0, nextPage: 3,
            totalPageCount: 0, totalCount: 25
        ))
        // A page that adds nothing new ends the feed even when full.
        #expect(!HomeViewModel.hasMore(
            received: 25, added: 0, nextPage: 2,
            totalPageCount: 0, totalCount: 50
        ))
        // When the server reports real page counts, they are honoured.
        #expect(HomeViewModel.hasMore(
            received: 25, added: 25, nextPage: 1,
            totalPageCount: 4, totalCount: 90
        ))
        #expect(!HomeViewModel.hasMore(
            received: 25, added: 25, nextPage: 4,
            totalPageCount: 4, totalCount: 90
        ))
    }

    @Test("Merge keeps server order and drops duplicates")
    func uniqueMerge() {
        let input = [makeRelease(3), makeRelease(1), makeRelease(3), makeRelease(2), makeRelease(1)]
        let unique = HomeViewModel.unique(input)
        #expect(unique.map(\.id) == [3, 1, 2])
    }

    @Test("First page loads, next page appends without duplicates")
    func paginationAppends() async {
        let page0 = (0..<25).map(makeRelease)
        let page1 = (20..<45).map(makeRelease) // 5 overlap with page 0
        let page2 = (45..<55).map(makeRelease) // short final page
        let catalog = StubCatalog(pages: [-1: [0: page0, 1: page1, 2: page2]])
        let model = HomeViewModel(api: catalog)

        await model.ensureLoaded()
        #expect(model.releases(for: .latest).count == 25)
        #expect(model.phase(for: .latest) == .loaded)
        #expect(model.hasMore(for: .latest))
        let firstPageRequests = await catalog.requestCount(status: -1, page: 0)
        #expect(firstPageRequests == 1)

        await model.loadMore()
        #expect(model.releases(for: .latest).count == 45)
        #expect(Set(model.releases(for: .latest).map(\.id)).count == 45)
        #expect(model.releases(for: .latest).map(\.id) == Array(0..<45))
        #expect(model.hasMore(for: .latest))

        await model.loadMore()
        #expect(model.releases(for: .latest).count == 55)
        #expect(!model.hasMore(for: .latest))

        // No endless requests once the feed is finished.
        await model.loadMore()
        #expect(model.releases(for: .latest).count == 55)
        let beyondEnd = await catalog.requestCount(status: -1, page: 3)
        #expect(beyondEnd == 0)
        // Pages are zero-based and sequential.
        let requestedPages = await catalog.requests.map(\.page)
        #expect(requestedPages == [0, 1, 2])
    }

    @Test("Sub-feeds keep separate state and do not mix")
    func sectionsStaySeparate() async {
        let latest = (1000..<1025).map(makeRelease)
        let ongoing = (2000..<2025).map(makeRelease)
        let catalog = StubCatalog(pages: [
            -1: [0: latest],
            2: [0: ongoing],
        ])
        let model = HomeViewModel(api: catalog, initialSection: .latest)

        await model.ensureLoaded()
        #expect(model.releases(for: .latest).map(\.id) == Array(1000..<1025))

        model.section = .ongoing
        await model.ensureLoaded()
        #expect(model.releases(for: .ongoing).map(\.id) == Array(2000..<2025))
        #expect(model.releases(for: .latest).map(\.id) == Array(1000..<1025))

        // Returning to a visited feed reuses its cache instead of refetching.
        model.section = .latest
        await model.ensureLoaded()
        let latestRequests = await catalog.requestCount(status: -1, page: 0)
        let ongoingRequests = await catalog.requestCount(status: 2, page: 0)
        #expect(latestRequests == 1)
        #expect(ongoingRequests == 1)
    }

    @Test("Refresh resets to page 0 and drops old pages")
    func refreshResetsPagination() async {
        let page0 = (0..<25).map(makeRelease)
        let page1 = (25..<50).map(makeRelease)
        let catalog = StubCatalog(pages: [-1: [0: page0, 1: page1]])
        let model = HomeViewModel(api: catalog)

        await model.ensureLoaded()
        await model.loadMore()
        #expect(model.releases(for: .latest).count == 50)

        await model.refresh()
        #expect(model.releases(for: .latest).count == 25)
        #expect(model.releases(for: .latest).map(\.id) == Array(0..<25))
        #expect(model.hasMore(for: .latest))
        let refreshRequests = await catalog.requestCount(status: -1, page: 0)
        #expect(refreshRequests == 2)
    }

    @Test("Concurrent loadMore calls issue a single request")
    func concurrentLoadMoreProtection() async {
        let page0 = (0..<25).map(makeRelease)
        let page1 = (25..<50).map(makeRelease)
        let catalog = StubCatalog(pages: [-1: [0: page0, 1: page1]], delayMilliseconds: 60)
        let model = HomeViewModel(api: catalog)

        await model.ensureLoaded()
        // Two child tasks race on the same MainActor model. The second must see
        // `isLoadingMore` already set and skip, so only one page-1 request runs.
        let first = Task { await model.loadMore() }
        let second = Task { await model.loadMore() }
        _ = await (first.value, second.value)

        let pageOneRequests = await catalog.requestCount(status: -1, page: 1)
        #expect(pageOneRequests == 1)
        #expect(model.releases(for: .latest).count == 50)
    }

    @Test("Initial empty response ends in an explicit empty state")
    func initialFailureAndRetry() async {
        let empty = StubCatalog(pages: [:], delayMilliseconds: 0)
        let model = HomeViewModel(api: empty)
        await model.ensureLoaded()
        // An empty body is a valid empty feed, not a failure.
        #expect(model.phase(for: .latest) == .empty)
    }
}

// MARK: - Timeout

@Suite("Async timeout")
struct AsyncTimeoutTests {
    @Test("An operation past its deadline throws TimeoutError")
    func deadline() async {
        var timedOut = false
        do {
            _ = try await withTimeout(seconds: 0.05) {
                try await Task.sleep(for: .seconds(5))
                return 1
            }
        } catch is TimeoutError {
            timedOut = true
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(timedOut)
    }

    @Test("A fast operation returns its value")
    func success() async throws {
        let value = try await withTimeout(seconds: 5) { 42 }
        #expect(value == 42)
    }
}
