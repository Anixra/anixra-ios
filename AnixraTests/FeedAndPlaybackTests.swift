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

private func decodeFixture<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    try JSONDecoder().decode(T.self, from: fixtureJSON(name))
}

private func makeRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

private func makeDubberJSON(id: Int, name: String) -> Data {
    Data("""
    {"id": \(id), "name": "\(name)", "episodes_count": 12, "view_count": 100}
    """.utf8)
}

private func makeSourceJSON(id: Int, typeId: Int, name: String) -> Data {
    Data("""
    {"id": \(id), "type": {"id": \(typeId), "name": "Тип"}, "name": "\(name)", "episodes_count": 12}
    """.utf8)
}

private func makeEpisodeJSON(url: String, position: Int = 1, sourceId: Int = 10) -> Data {
    Data("""
    {"release_id": 20817, "source_id": \(sourceId), "position": \(position),
     "name": "Серия \(position)", "url": "\(url)", "iframe": true}
    """.utf8)
}

private func decodeEpisode(url: String, position: Int = 1) throws -> Episode {
    try JSONDecoder().decode(Episode.self, from: makeEpisodeJSON(url: url, position: position))
}

private enum StubError: LocalizedError, Sendable {
    case failed

    var errorDescription: String? { "Тестовая ошибка сети" }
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

// MARK: - Playback stubs

private struct StubPlaybackAPI: PlaybackAPI {
    private var dubberList: [Dubber] = []
    private var sourceList: [VideoSource] = []
    private var episodeList: [Episode] = []
    private var targetEpisode: Episode?
    /// 0 = dubbers, 1 = sources, 2 = episodes, 3 = target
    private var failStage: Int?

    init(
        dubbers: [Dubber] = [],
        sources: [VideoSource] = [],
        episodes: [Episode] = [],
        target: Episode? = nil,
        failStage: Int? = nil
    ) {
        self.dubberList = dubbers
        self.sourceList = sources
        self.episodeList = episodes
        self.targetEpisode = target
        self.failStage = failStage
    }

    func episodeTypes(releaseId: Int) async throws -> [Dubber] {
        if failStage == 0 { throw StubError.failed }
        return dubberList
    }

    func episodeSources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        if failStage == 1 { throw StubError.failed }
        return sourceList
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        if failStage == 2 { throw StubError.failed }
        return episodeList
    }

    func episodeTarget(releaseId: Int, sourceId: Int, position: Int) async throws -> Episode {
        if failStage == 3 { throw StubError.failed }
        guard let targetEpisode else { throw StubError.failed }
        return targetEpisode
    }
}

private struct StubResolver: StreamResolving {
    private var streamList: [VideoStream] = []
    private var failure: StubError?

    init(streams: [VideoStream] = [], error: StubError? = nil) {
        self.streamList = streams
        self.failure = error
    }

    func streams(for url: URL) async throws -> [VideoStream] {
        if let failure { throw failure }
        return streamList
    }
}

@MainActor
private func makeLibrary() -> LocalLibraryStore {
    let suite = UserDefaults(suiteName: "anixra.tests.\(UUID().uuidString)") ?? .standard
    return LocalLibraryStore(defaults: suite)
}

@MainActor
private final class PlaybackBox {
    var item: PlaybackItem?
}

@Suite("Playback selection")
@MainActor
struct PlaybackSelectionTests {
    private func makeModel(
        api: StubPlaybackAPI,
        resolver: StubResolver = StubResolver()
    ) -> PlaybackSelectionViewModel {
        PlaybackSelectionViewModel(
            release: makeRelease(20817),
            api: api,
            library: makeLibrary(),
            resolver: resolver
        )
    }

    private func playAndCapture(
        _ episode: Episode,
        model: PlaybackSelectionViewModel
    ) async -> PlaybackItem? {
        let box = PlaybackBox()
        await model.play(episode) { box.item = $0 }
        return box.item
    }

    @Test("Dubber, source and episode chain loads stage by stage")
    func fullChain() async throws {
        let dubber = try JSONDecoder().decode(Dubber.self, from: makeDubberJSON(id: 10, name: "AniDUB"))
        let source = try JSONDecoder().decode(
            VideoSource.self,
            from: makeSourceJSON(id: 10, typeId: 10, name: "Kodik")
        )
        let episode = try decodeEpisode(url: "https://kodikplayer.com/seria/1/hash/720p")
        let api = StubPlaybackAPI(dubbers: [dubber], sources: [source], episodes: [episode], target: episode)
        let stream = VideoStream(
            quality: "720p",
            url: URL(string: "https://cdn.example.test/720.m3u8")!,
            headers: ["Referer": "https://kodikplayer.com/"],
            kind: .hls
        )
        let model = makeModel(api: api, resolver: StubResolver(streams: [stream]))

        await model.start()
        #expect(model.dubbersPhase == .loaded)
        #expect(model.dubbers.count == 1)
        #expect(model.stage == .dubbers)

        await model.select(dubber)
        #expect(model.stage == .sources)
        #expect(model.sourcesPhase == .loaded)
        #expect(model.sources.count == 1)

        await model.select(source)
        #expect(model.stage == .episodes)
        #expect(model.episodesPhase == .loaded)
        #expect(model.episodes.count == 1)

        let played = await playAndCapture(episode, model: model)
        #expect(played?.streams.count == 1)
        #expect(played?.episode.position == 1)
        #expect(played?.release.id == 20817)
        #expect(model.resolutionError == nil)
        #expect(!model.isResolving)
    }

    @Test("Empty dubber list ends in an explicit empty state")
    func emptyDubbers() async {
        let model = makeModel(api: StubPlaybackAPI())
        await model.start()
        #expect(model.dubbersPhase == .empty)
        #expect(model.dubbers.isEmpty)
    }

    @Test("Network error on dubbers is retryable, not a spinner")
    func dubbersFailure() async {
        let model = makeModel(api: StubPlaybackAPI(failStage: 0))
        await model.start()
        #expect(model.dubbersPhase == .failed("Тестовая ошибка сети"))
        #expect(!model.isResolving)
    }

    @Test("Network error on sources and episodes is surfaced")
    func stageFailures() async throws {
        let dubber = try JSONDecoder().decode(Dubber.self, from: makeDubberJSON(id: 10, name: "AniDUB"))
        let source = try JSONDecoder().decode(
            VideoSource.self,
            from: makeSourceJSON(id: 10, typeId: 10, name: "Kodik")
        )

        let sourcesModel = makeModel(api: StubPlaybackAPI(dubbers: [dubber], failStage: 1))
        await sourcesModel.start()
        await sourcesModel.select(dubber)
        #expect(sourcesModel.sourcesPhase == .failed("Тестовая ошибка сети"))

        let episodesModel = makeModel(api: StubPlaybackAPI(
            dubbers: [dubber], sources: [source], failStage: 2
        ))
        await episodesModel.start()
        await episodesModel.select(dubber)
        await episodesModel.select(source)
        #expect(episodesModel.episodesPhase == .failed("Тестовая ошибка сети"))
    }

    @Test("Target failure ends resolution with a retryable error")
    func targetFailure() async throws {
        let dubber = try JSONDecoder().decode(Dubber.self, from: makeDubberJSON(id: 10, name: "AniDUB"))
        let source = try JSONDecoder().decode(
            VideoSource.self,
            from: makeSourceJSON(id: 10, typeId: 10, name: "Kodik")
        )
        let episode = try decodeEpisode(url: "https://kodikplayer.com/seria/1/hash/720p")
        let model = makeModel(api: StubPlaybackAPI(
            dubbers: [dubber], sources: [source], episodes: [episode], failStage: 3
        ))
        await model.start()
        await model.select(dubber)
        await model.select(source)

        let played = await playAndCapture(episode, model: model)
        #expect(played == nil)
        #expect(model.resolutionError == "Тестовая ошибка сети")
        #expect(!model.isResolving)
        #expect(model.lastEpisode?.position == 1)
    }

    @Test("Extractor failure does not leave a loading state")
    func extractorFailure() async throws {
        let dubber = try JSONDecoder().decode(Dubber.self, from: makeDubberJSON(id: 10, name: "AniDUB"))
        let source = try JSONDecoder().decode(
            VideoSource.self,
            from: makeSourceJSON(id: 10, typeId: 10, name: "Kodik")
        )
        let episode = try decodeEpisode(url: "https://kodikplayer.com/seria/1/hash/720p")
        let model = makeModel(
            api: StubPlaybackAPI(dubbers: [dubber], sources: [source], episodes: [episode], target: episode),
            resolver: StubResolver(error: .failed)
        )
        await model.start()
        await model.select(dubber)
        await model.select(source)

        let played = await playAndCapture(episode, model: model)
        #expect(played == nil)
        #expect(model.resolutionError == "Тестовая ошибка сети")
        #expect(model.externalURL == nil)
    }

    @Test("Web-only source opens the browser fallback instead of AVPlayer")
    func webFallback() async throws {
        let dubber = try JSONDecoder().decode(Dubber.self, from: makeDubberJSON(id: 10, name: "AniDUB"))
        let source = try JSONDecoder().decode(
            VideoSource.self,
            from: makeSourceJSON(id: 10, typeId: 10, name: "Kodik")
        )
        let webURL = "https://video.sibnet.ru/shell.php?videoid=123"
        let episode = try decodeEpisode(url: webURL)
        let webStream = VideoStream(
            quality: "auto",
            url: URL(string: webURL)!,
            headers: [:],
            kind: .web
        )
        let model = makeModel(
            api: StubPlaybackAPI(dubbers: [dubber], sources: [source], episodes: [episode], target: episode),
            resolver: StubResolver(streams: [webStream])
        )
        await model.start()
        await model.select(dubber)
        await model.select(source)

        let played = await playAndCapture(episode, model: model)
        #expect(played == nil)
        #expect(model.externalURL?.host == "video.sibnet.ru")
        #expect(model.unsupportedProvider == "Sibnet")
        #expect(model.resolutionError == nil)

        model.clearExternalURL()
        #expect(model.externalURL == nil)
        #expect(model.unsupportedProvider == nil)
    }

    @Test("Unknown provider names are not treated as direct streams")
    func providerDetection() {
        #expect(VideoProvider.displayName(for: URL(string: "https://video.sibnet.ru/x")!) == "Sibnet")
        #expect(VideoProvider.displayName(for: URL(string: "https://vk.com/video1")!) == "VK")
        #expect(VideoProvider.displayName(for: URL(string: "https://rutube.ru/video/1")!) == "RuTube")
        #expect(VideoProvider.displayName(for: URL(string: "https://kodikplayer.com/x")!) == nil)
        #expect(VideoProvider.isKnownWebOnly(URL(string: "https://ok.ru/video/1")!))
        #expect(!VideoProvider.isKnownWebOnly(URL(string: "https://cdn.example.test/x.m3u8")!))
    }
}

// MARK: - Player state

@Suite("Player state machine")
struct PlayerStateMachineTests {
    @Test("Ready, playing, stalled and failure transitions")
    func transitions() {
        var machine = PlayerStateMachine()
        #expect(machine.phase == .preparing)

        machine.apply(.itemReady)
        #expect(machine.phase == .ready)

        machine.apply(.playbackPlaying)
        #expect(machine.phase == .playing)

        machine.apply(.playbackWaiting)
        #expect(machine.phase == .stalled)

        machine.apply(.playbackPlaying)
        #expect(machine.phase == .playing)

        machine.apply(.itemFailed("HTTP 403"))
        #expect(machine.phase == .failed("HTTP 403"))
    }

    @Test("A late playing callback cannot hide a failure")
    func failureIsSticky() {
        var machine = PlayerStateMachine()
        machine.apply(.itemFailed("manifest 404"))
        machine.apply(.playbackPlaying)
        machine.apply(.itemReady)
        machine.apply(.playbackPaused)
        #expect(machine.phase == .failed("manifest 404"))

        machine.reset()
        #expect(machine.phase == .preparing)
        machine.apply(.itemReady)
        #expect(machine.phase == .ready)
    }

    @Test("Waiting while preparing does not flash a stall badge")
    func waitingBeforeReady() {
        var machine = PlayerStateMachine()
        machine.apply(.playbackWaiting)
        #expect(machine.phase == .preparing)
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
