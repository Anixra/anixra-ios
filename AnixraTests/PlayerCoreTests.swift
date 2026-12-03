import AVFoundation
import Foundation
import Testing
@testable import Anixra

// MARK: - Fixtures

private func playerRelease(_ id: Int) -> AnimeRelease {
    AnimeRelease(id: id, titleRu: "Релиз \(id)")
}

private func makeDubber(_ id: Int, name: String = "Озвучка") throws -> Dubber {
    try JSONDecoder().decode(Dubber.self, from: Data("""
    {"id": \(id), "name": "\(name)", "episodes_count": 12, "view_count": 100}
    """.utf8))
}

private func makeSource(_ id: Int, typeId: Int, name: String = "Источник") throws -> VideoSource {
    try JSONDecoder().decode(VideoSource.self, from: Data("""
    {"id": \(id), "type": {"id": \(typeId), "name": "Тип"}, "name": "\(name)", "episodes_count": 12}
    """.utf8))
}

private func makeEpisode(
    _ position: Int,
    sourceId: Int = 10,
    url: String = "https://kodikplayer.com/seria/1/hash/720p"
) throws -> Episode {
    try JSONDecoder().decode(Episode.self, from: Data("""
    {"release_id": 1, "source_id": \(sourceId), "position": \(position),
     "name": "Серия \(position)", "url": "\(url)", "iframe": true}
    """.utf8))
}

private func makeStream(_ quality: String, _ url: String) -> VideoStream {
    VideoStream(
        quality: quality,
        url: URL(string: url)!,
        headers: [:],
        kind: .hls
    )
}

private struct StubFailure: LocalizedError, Sendable {
    var message = "Тестовая ошибка сети"
    var errorDescription: String? { message }
}

// MARK: - API and extractor stubs

private struct StubPlaybackAPI: PlaybackAPI {
    var dubberList: [Dubber] = []
    var sourceList: [VideoSource] = []
    var episodeList: [Episode] = []
    var target: Episode? = nil
    var fail = false

    func episodeTypes(releaseId: Int) async throws -> [Dubber] {
        if fail { throw StubFailure() }
        return dubberList
    }

    func episodeSources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        if fail { throw StubFailure() }
        return sourceList
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        if fail { throw StubFailure() }
        return episodeList
    }

    func episodeTarget(releaseId: Int, sourceId: Int, position: Int) async throws -> Episode {
        if fail { throw StubFailure() }
        guard let target else { throw StubFailure() }
        return target
    }
}

private struct StubStreamResolver: StreamResolving {
    var streamList: [VideoStream] = []
    var failure: StubFailure? = nil

    func streams(for url: URL) async throws -> [VideoStream] {
        if let failure { throw failure }
        return streamList
    }
}

private struct PlayerStubResolver: PlaybackResolving {
    var dubberList: [Dubber] = []
    var sourceList: [VideoSource] = []
    var sourcesByDubber: [Int: [VideoSource]] = [:]
    var episodeList: [Episode] = []
    var streamsBySource: [Int: PlaybackStreamSet] = [:]
    var defaultStreams = PlaybackStreamSet(direct: [], webURL: nil, providerName: nil)
    var failure: StubFailure? = nil
    var sourceDelays: [Int: Int] = [:]

    func dubbers(releaseId: Int) async throws -> [Dubber] {
        if let failure { throw failure }
        return dubberList
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        // The delay ignores cancellation on purpose: a stale operation must be
        // rejected by the generation check, not only by task cancellation.
        if let delay = sourceDelays[typeId] {
            try? await Task.sleep(for: .milliseconds(delay))
        }
        if let failure { throw failure }
        return sourcesByDubber[typeId] ?? sourceList
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        if let failure { throw failure }
        return episodeList
    }

    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        if let failure { throw failure }
        return streamsBySource[source.id] ?? defaultStreams
    }
}

// MARK: - Engine stub

@MainActor
private final class StubEngine: PlaybackEngine {
    var avPlayer: AVPlayer? { nil }
    private(set) var snapshot = PlaybackSnapshot()

    var onSnapshot: ((PlaybackSnapshot) -> Void)?
    var onProgress: ((Double, Double) -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private(set) var preparations: [(source: PlaybackSource, resumeAt: Double)] = []
    var failingURLs: Set<String> = []
    var fixedDuration: Double = 1440

    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws {
        await Task.yield()
        preparations.append((source, resumeAt))
        if failingURLs.contains(source.url.absoluteString) {
            throw PlaybackEngineError.failed("stub failure")
        }
        snapshot = PlaybackSnapshot(
            currentTime: resumeAt,
            duration: fixedDuration,
            bufferedTime: 0,
            isPlaying: false,
            isBuffering: false
        )
        onSnapshot?(snapshot)
    }

    func play() {
        snapshot.isPlaying = true
        onSnapshot?(snapshot)
    }

    func pause() {
        snapshot.isPlaying = false
        onSnapshot?(snapshot)
    }

    func setRate(_ rate: Double) {}

    func seek(to seconds: Double) {
        snapshot.currentTime = seconds
        onSnapshot?(snapshot)
    }

    func seek(by seconds: Double) {
        snapshot.currentTime = max(0, snapshot.currentTime + seconds)
        onSnapshot?(snapshot)
    }

    func shutdown() {
        snapshot = PlaybackSnapshot()
    }

    func setCurrentTime(_ value: Double) {
        snapshot.currentTime = value
        onSnapshot?(snapshot)
    }

    func finish() {
        // AVPlayer reports `.paused` once the item reaches its end.
        snapshot.isPlaying = false
        onSnapshot?(snapshot)
        onEnded?()
    }
}

@MainActor
private func makeLibrary() -> LocalLibraryStore {
    let suite = UserDefaults(suiteName: "anixra.player.tests.\(UUID().uuidString)") ?? .standard
    return LocalLibraryStore(defaults: suite)
}

@MainActor
private func makePreferences() -> PlaybackPreferences {
    let suite = UserDefaults(suiteName: "anixra.player.prefs.\(UUID().uuidString)") ?? .standard
    return PlaybackPreferences(defaults: suite)
}

@MainActor
private func waitUntil(timeout: Double = 2, _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline {
        try? await Task.sleep(for: .milliseconds(20))
    }
}

// MARK: - Selection policy

@Suite("Player selection policy")
struct PlayerSelectionPolicyTests {
    @Test("Saved dubber and source win, otherwise the first item")
    func preferredIdentifiers() throws {
        let dubbers = [try makeDubber(10), try makeDubber(11)]
        let sources = [try makeSource(100, typeId: 10), try makeSource(110, typeId: 11)]

        #expect(PlaybackSelectionPolicy.dubber(in: dubbers, preferredID: 11)?.id == 11)
        #expect(PlaybackSelectionPolicy.dubber(in: dubbers, preferredID: 99)?.id == 10)
        #expect(PlaybackSelectionPolicy.dubber(in: dubbers, preferredID: nil)?.id == 10)
        #expect(PlaybackSelectionPolicy.dubber(in: [], preferredID: 10) == nil)

        #expect(PlaybackSelectionPolicy.source(in: sources, preferredID: 110)?.id == 110)
        #expect(PlaybackSelectionPolicy.source(in: sources, preferredID: nil)?.id == 100)
    }

    @Test("Episode matching is exact; first episode is the lowest position")
    func episodeChoice() throws {
        let episodes = [try makeEpisode(3), try makeEpisode(1), try makeEpisode(2)]
        #expect(PlaybackSelectionPolicy.episode(in: episodes, matching: 2)?.position == 2)
        #expect(PlaybackSelectionPolicy.episode(in: episodes, matching: 9) == nil)
        #expect(PlaybackSelectionPolicy.first(in: episodes)?.position == 1)
    }

    @Test("Quality preference falls back to the first stream")
    func streamChoice() {
        let streams = [makeStream("1080p", "https://cdn.test/1080.m3u8"), makeStream("720p", "https://cdn.test/720.m3u8")]
        #expect(PlaybackSelectionPolicy.stream(in: streams, preferredQuality: "720p")?.quality == "720p")
        #expect(PlaybackSelectionPolicy.stream(in: streams, preferredQuality: "480p")?.quality == "1080p")
        #expect(PlaybackSelectionPolicy.stream(in: [], preferredQuality: nil) == nil)
    }

    @Test("Next episode follows the sorted list and stops at the end")
    func nextEpisode() throws {
        let episodes = [try makeEpisode(1), try makeEpisode(3), try makeEpisode(2)]
        #expect(PlaybackSelectionPolicy.nextEpisode(after: episodes[0], in: episodes)?.position == 2)
        #expect(PlaybackSelectionPolicy.nextEpisode(after: episodes[1], in: episodes) == nil)
        #expect(PlaybackSelectionPolicy.nextEpisode(after: nil, in: episodes) == nil)
    }

    @Test("Previous episode follows the sorted list and stops at the start")
    func previousEpisode() throws {
        let episodes = [try makeEpisode(1), try makeEpisode(3), try makeEpisode(2)]
        #expect(PlaybackSelectionPolicy.previousEpisode(before: episodes[1], in: episodes)?.position == 2)
        #expect(PlaybackSelectionPolicy.previousEpisode(before: episodes[0], in: episodes) == nil)
        #expect(PlaybackSelectionPolicy.previousEpisode(before: nil, in: episodes) == nil)
    }
}

// MARK: - Timeline and formatting

@Suite("Player timeline")
struct PlayerTimelineTests {
    @Test("Fractions clamp and never divide by zero")
    func fractions() {
        #expect(PlayerTimelineMath.fraction(current: 30, duration: 120) == 0.25)
        #expect(PlayerTimelineMath.fraction(current: 0, duration: 0) == 0)
        #expect(PlayerTimelineMath.fraction(current: .nan, duration: 120) == 0)
        #expect(PlayerTimelineMath.fraction(current: 200, duration: 120) == 1)
        #expect(PlayerTimelineMath.fraction(current: -5, duration: 120) == 0)
        #expect(PlayerTimelineMath.bufferedFraction(buffered: 60, duration: 120) == 0.5)
        #expect(PlayerTimelineMath.bufferedFraction(buffered: 60, duration: 0) == 0)
    }

    @Test("Dragging maps a fraction back to seconds")
    func secondsAtFraction() {
        #expect(PlayerTimelineMath.seconds(at: 0.5, duration: 600) == 300)
        #expect(PlayerTimelineMath.seconds(at: 1.4, duration: 600) == 600)
        #expect(PlayerTimelineMath.seconds(at: -0.2, duration: 600) == 0)
        #expect(PlayerTimelineMath.seconds(at: 0.5, duration: 0) == 0)
        #expect(PlayerTimelineMath.seconds(at: .nan, duration: 600) == 0)
    }

    @Test("Time formatting handles hours and invalid values")
    func formatting() {
        #expect(PlayerTimeFormatter.string(from: 0) == "0:00")
        #expect(PlayerTimeFormatter.string(from: 65) == "1:05")
        #expect(PlayerTimeFormatter.string(from: 3661) == "1:01:01")
        #expect(PlayerTimeFormatter.string(from: .nan) == "0:00")
        #expect(PlayerTimeFormatter.string(from: .infinity) == "0:00")
        #expect(PlayerTimeFormatter.string(from: -10) == "0:00")
    }
}

// MARK: - Layout and episode titles

@Suite("Player layout")
struct PlayerLayoutTests {
    @Test("Portrait keeps a 16:9 video below the island and gives the rest to the info section")
    func portrait() {
        let metrics = PlayerLayoutMetrics(
            size: CGSize(width: 393, height: 852),
            safeAreaTop: 59,
            safeAreaLeft: 0,
            safeAreaRight: 0,
            safeAreaBottom: 34
        )
        #expect(!metrics.isLandscape)
        #expect(metrics.videoRect == CGRect(x: 0, y: 59, width: 393, height: 221.0625))
        #expect(metrics.videoGravity == .resizeAspect)
        #expect(metrics.infoRect.minY == metrics.videoRect.maxY)
        #expect(metrics.infoRect.height == 852 - metrics.videoRect.maxY)
        #expect(metrics.videoControlsInsets.top == 10)
        #expect(metrics.controlsInsets.top == 67)
        #expect(metrics.controlsInsets.bottom == 42)
        #expect(metrics.infoInsets.bottom == 46)
    }

    @Test("Landscape covers the whole screen; the normal mode fits the frame, full screen crops it")
    func landscape() {
        let metrics = PlayerLayoutMetrics(
            size: CGSize(width: 852, height: 393),
            safeAreaTop: 0,
            safeAreaLeft: 59,
            safeAreaRight: 59,
            safeAreaBottom: 21
        )
        #expect(metrics.isLandscape)
        #expect(metrics.safeRect == CGRect(x: 59, y: 0, width: 734, height: 372))
        // Edge to edge: the 21 pt the home indicator takes from the safe area
        // must not become a black strip at the bottom, and the picture must not
        // shift up to make room for it.
        #expect(metrics.videoRect == CGRect(x: 0, y: 0, width: 852, height: 393))
        #expect(metrics.infoRect == .zero)
        // The normal mode keeps the complete 16:9 frame, so the bars are only
        // on the sides and symmetric; the fill mode crops to every pixel.
        #expect(metrics.videoGravity == .resizeAspect)
        #expect(metrics.controlsInsets.leading == 79)
        #expect(metrics.controlsInsets.trailing == 79)
        #expect(metrics.controlsInsets.bottom == 29)

        let filled = PlayerLayoutMetrics(
            size: CGSize(width: 852, height: 393),
            safeAreaTop: 0,
            safeAreaLeft: 59,
            safeAreaRight: 59,
            safeAreaBottom: 21,
            fillsScreen: true
        )
        #expect(filled.videoRect == CGRect(x: 0, y: 0, width: 852, height: 393))
        #expect(filled.videoGravity == .resizeAspectFill)
        // Buttons never leave the safe area, even on an edge-to-edge video.
        #expect(filled.controlsInsets.leading == 79)
        #expect(filled.controlsInsets.trailing == 79)
    }

    @Test("A short portrait screen never gives the video more than half")
    func shortScreen() {
        let metrics = PlayerLayoutMetrics(
            size: CGSize(width: 320, height: 480),
            safeAreaTop: 20,
            safeAreaLeft: 0,
            safeAreaRight: 0,
            safeAreaBottom: 0
        )
        #expect(!metrics.isLandscape)
        #expect(metrics.videoRect == CGRect(x: 0, y: 20, width: 320, height: 180))
    }
}

@Suite("Episode titles")
struct PlayerEpisodeTitleTests {
    @Test("A provider-supplied episode marker is not duplicated")
    func prefix() {
        #expect(PlayerEpisodeTitle.subtitle(position: 3, name: "Серия 3") == "Серия 3")
        #expect(PlayerEpisodeTitle.subtitle(position: 3, name: "серия #3. Финал") == "Серия 3 · Финал")
        #expect(PlayerEpisodeTitle.subtitle(position: 12, name: "Episode 12") == "Серия 12")
        #expect(PlayerEpisodeTitle.subtitle(position: 2, name: "2 серия") == "Серия 2")
        #expect(PlayerEpisodeTitle.subtitle(position: 1, name: "1 серия · Финал") == "Серия 1 · Финал")
        #expect(PlayerEpisodeTitle.subtitle(position: 4, name: "4") == "Серия 4")
    }

    @Test("A real name is appended exactly once")
    func named() {
        #expect(PlayerEpisodeTitle.subtitle(position: 2, name: "Финал") == "Серия 2 · Финал")
        #expect(PlayerEpisodeTitle.subtitle(position: 2, name: "   ") == "Серия 2")
        #expect(PlayerEpisodeTitle.subtitle(position: 2, name: "Серия 1") == "Серия 2 · Серия 1")
    }

    @Test("Chips and grids use the compact streaming label")
    func compact() {
        #expect(PlayerEpisodeTitle.compact(position: 1) == "E-1")
        #expect(PlayerEpisodeTitle.compact(position: 12) == "E-12")
    }
}

@Suite("Russian plurals")
struct RussianPluralTests {
    @Test("Episode counts take the right noun form")
    func episodes() {
        #expect(RussianPlural.episodes(1) == "1 серия")
        #expect(RussianPlural.episodes(2) == "2 серии")
        #expect(RussianPlural.episodes(4) == "4 серии")
        #expect(RussianPlural.episodes(5) == "5 серий")
        #expect(RussianPlural.episodes(11) == "11 серий")
        #expect(RussianPlural.episodes(21) == "21 серия")
        #expect(RussianPlural.episodes(112) == "112 серий")
    }

    @Test("View counts take the right noun form")
    func views() {
        #expect(RussianPlural.views(1) == "1 просмотр")
        #expect(RussianPlural.views(3) == "3 просмотра")
        #expect(RussianPlural.views(12) == "12 просмотров")
        #expect(RussianPlural.views(0) == "0 просмотров")
    }
}

// MARK: - Preferences

@Suite("Playback preferences")
@MainActor
struct PlaybackPreferencesTests {
    @Test("Choices survive a reload and invalid rates fall back to 1x")
    func roundTrip() {
        let suite = "anixra.player.prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        let first = PlaybackPreferences(defaults: defaults)
        first.setPreferredDubber(11)
        first.setPreferredSource(110)
        first.setPreferredQuality("720p")
        first.setRate(1.5)
        first.setAutoPlayNext(false)
        first.setAutoPictureInPicture(true)
        first.setFillsScreen(true)

        let second = PlaybackPreferences(defaults: defaults)
        #expect(second.preferredDubberID == 11)
        #expect(second.preferredSourceID == 110)
        #expect(second.preferredQuality == "720p")
        #expect(second.rate == 1.5)
        #expect(second.autoPlayNext == false)
        #expect(second.autoPictureInPicture)
        #expect(second.fillsScreen)

        second.setRate(7)
        #expect(second.rate == 1)
    }
}

// MARK: - Resolver

@Suite("Playback resolver")
struct PlaybackResolverTests {
    @Test("A web-only provider is reported instead of being handed to AVPlayer")
    func webOnlyProvider() async throws {
        let episode = try makeEpisode(1, url: "https://video.sibnet.ru/shell.php?videoid=1")
        let api = StubPlaybackAPI(target: episode)
        let extractor = StubStreamResolver(streamList: [
            VideoStream(
                quality: "auto",
                url: URL(string: "https://video.sibnet.ru/shell.php?videoid=1")!,
                headers: [:],
                kind: .web
            ),
        ])
        let resolver = PlaybackResolver(api: api, extractor: extractor)
        let set = try await resolver.streams(
            releaseId: 1,
            source: try makeSource(10, typeId: 10),
            episode: episode
        )
        #expect(set.direct.isEmpty)
        #expect(set.providerName == "Sibnet")
        #expect(set.webURL?.host == "video.sibnet.ru")
    }

    @Test("Direct streams pass through and target URL wins over the stale list URL")
    func directStreams() async throws {
        let stale = try makeEpisode(1, url: "https://kodikplayer.com/stale/720p")
        let fresh = try makeEpisode(1, url: "https://kodikplayer.com/fresh/1080p")
        let api = StubPlaybackAPI(target: fresh)
        let extractor = StubStreamResolver(streamList: [
            makeStream("1080p", "https://cdn.test/1080.m3u8"),
        ])
        let resolver = PlaybackResolver(api: api, extractor: extractor)
        let set = try await resolver.streams(
            releaseId: 1,
            source: try makeSource(10, typeId: 10),
            episode: stale
        )
        #expect(set.direct.count == 1)
        #expect(set.webURL == nil)
        #expect(set.direct.first?.quality == "1080p")
    }

    @Test("Extractor failures propagate instead of being swallowed")
    func extractorFailure() async throws {
        let episode = try makeEpisode(1)
        let resolver = PlaybackResolver(
            api: StubPlaybackAPI(target: episode),
            extractor: StubStreamResolver(failure: StubFailure())
        )
        await #expect(throws: StubFailure.self) {
            _ = try await resolver.streams(
                releaseId: 1,
                source: try makeSource(10, typeId: 10),
                episode: episode
            )
        }
    }
}

// MARK: - View model

@Suite("Player view model")
@MainActor
struct PlayerViewModelTests {
    private func makeModel(
        resolver: PlayerStubResolver,
        engine: StubEngine,
        library: LocalLibraryStore,
        preferences: PlaybackPreferences
    ) -> PlayerViewModel {
        PlayerViewModel(
            release: playerRelease(1),
            resolver: resolver,
            library: library,
            preferences: preferences,
            engine: engine
        )
    }

    @Test("Initial load picks the saved dubber, the watched episode and plays")
    func initialSelection() async throws {
        let d10 = try makeDubber(10, name: "AniDUB")
        let d11 = try makeDubber(11, name: "Studio")
        let s10 = try makeSource(100, typeId: 10)
        let s11 = try makeSource(110, typeId: 11)
        let ep1 = try makeEpisode(1)
        let ep2 = try makeEpisode(2)
        let ep3 = try makeEpisode(3)

        let library = makeLibrary()
        library.saveProgress(release: playerRelease(1), episode: ep2, seconds: 300, duration: 1440)

        let preferences = makePreferences()
        preferences.setPreferredDubber(11)

        let resolver = PlayerStubResolver(
            dubberList: [d10, d11],
            sourcesByDubber: [10: [s10], 11: [s11]],
            episodeList: [ep3, ep1, ep2],
            streamsBySource: [
                110: PlaybackStreamSet(
                    direct: [makeStream("720p", "https://cdn.test/110-720.m3u8")],
                    webURL: nil,
                    providerName: nil
                ),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(resolver: resolver, engine: engine, library: library, preferences: preferences)

        await model.start(preferredEpisode: nil)

        #expect(model.phase == .ready)
        #expect(model.selectedDubber?.id == 11)
        #expect(model.selectedSource?.id == 110)
        #expect(model.selectedEpisode?.position == 2)
        #expect(model.selectedStream?.quality == "720p")
        #expect(model.isPlaying)
        #expect(engine.preparations.count == 1)
        #expect(engine.preparations.first?.resumeAt == 300)
        #expect(preferences.preferredDubberID == 11)
        #expect(preferences.preferredQuality == "720p")
    }

    @Test("No dubbers is a named failure, not a spinner")
    func emptyDubbers() async {
        let engine = StubEngine()
        let model = makeModel(
            resolver: PlayerStubResolver(),
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )
        await model.start(preferredEpisode: nil)
        #expect(model.phase == .failed("Для этого релиза нет доступных озвучек"))
        #expect(!model.isPlaying)
    }

    @Test("A network failure marks the loading step instead of leaving it spinning")
    func failedInitialList() async {
        let engine = StubEngine()
        let model = makeModel(
            resolver: PlayerStubResolver(failure: StubFailure()),
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )
        await model.start(preferredEpisode: nil)
        #expect(model.phase.failureMessage == "Тестовая ошибка сети")
        #expect(model.dubbersState.failureMessage != nil)
        #expect(model.sourcesState == .idle)
    }

    @Test("A failed switch restores the working stream and keeps the old choice")
    func failedSwitchKeepsPrevious() async throws {
        let d10 = try makeDubber(10)
        let d11 = try makeDubber(11)
        let s10 = try makeSource(100, typeId: 10)
        let s11 = try makeSource(110, typeId: 11)
        let ep1 = try makeEpisode(1)

        let resolver = PlayerStubResolver(
            dubberList: [d10, d11],
            sourcesByDubber: [10: [s10], 11: [s11]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(
                    direct: [makeStream("720p", "https://cdn.test/100-720.m3u8")],
                    webURL: nil,
                    providerName: nil
                ),
                110: PlaybackStreamSet(
                    direct: [makeStream("720p", "https://cdn.test/110-720.m3u8")],
                    webURL: nil,
                    providerName: nil
                ),
            ]
        )
        let engine = StubEngine()
        engine.failingURLs = ["https://cdn.test/110-720.m3u8"]
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        #expect(model.selectedDubber?.id == 10)
        engine.setCurrentTime(120)

        model.select(dubber: d11)
        await waitUntil { !model.isSwitching && model.notice != nil }

        #expect(model.selectedDubber?.id == 10)
        #expect(model.phase == .ready)
        #expect(model.notice != nil)
        // The old stream was put back after the failure.
        #expect(engine.preparations.last?.source.url.absoluteString == "https://cdn.test/100-720.m3u8")
    }

    @Test("Rapid switching settles on the last choice")
    func rapidSwitching() async throws {
        let d10 = try makeDubber(10)
        let d11 = try makeDubber(11)
        let d12 = try makeDubber(12)
        let s10 = try makeSource(100, typeId: 10)
        let s11 = try makeSource(110, typeId: 11)
        let s12 = try makeSource(120, typeId: 12)
        let ep1 = try makeEpisode(1)

        let resolver = PlayerStubResolver(
            dubberList: [d10, d11, d12],
            sourcesByDubber: [10: [s10], 11: [s11], 12: [s12]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
                110: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/110.m3u8")], webURL: nil, providerName: nil),
                120: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/120.m3u8")], webURL: nil, providerName: nil),
            ],
            sourceDelays: [11: 150]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        model.select(dubber: d11)
        model.select(dubber: d12)
        await waitUntil { model.selectedDubber?.id == 12 }

        #expect(model.selectedDubber?.id == 12)
        #expect(engine.preparations.last?.source.url.absoluteString == "https://cdn.test/120.m3u8")
    }

    @Test("Changing an episode saves the previous position first")
    func progressOnEpisodeSwitch() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)
        let ep2 = try makeEpisode(2, sourceId: 100)

        let library = makeLibrary()
        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1, ep2],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: library,
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        #expect(model.selectedEpisode?.position == 1)
        engine.setCurrentTime(100)

        model.select(episode: ep2)
        await waitUntil { model.selectedEpisode?.position == 2 }

        #expect(model.selectedEpisode?.position == 2)
        #expect(library.position(releaseId: 1, episode: 1) == 100)
        #expect(library.position(releaseId: 1, episode: 2) == 0)
    }

    @Test("End of an episode advances to the next one when autoplay is on")
    func autoplayNext() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)
        let ep2 = try makeEpisode(2, sourceId: 100)

        let preferences = makePreferences()
        preferences.setAutoPlayNext(true)
        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1, ep2],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: preferences
        )

        await model.start(preferredEpisode: nil)
        #expect(model.selectedEpisode?.position == 1)
        engine.finish()
        await waitUntil { model.selectedEpisode?.position == 2 }

        #expect(model.selectedEpisode?.position == 2)
        #expect(model.phase == .ready)
        // Autoplay means the next episode actually starts, not just loads.
        #expect(model.isPlaying)
    }

    @Test("Manual next starts the episode even after the player reported the end")
    func manualNextPlays() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)
        let ep2 = try makeEpisode(2, sourceId: 100)

        let preferences = makePreferences()
        preferences.setAutoPlayNext(false)
        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1, ep2],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: preferences
        )

        await model.start(preferredEpisode: nil)
        engine.finish()
        #expect(model.phase == .ended)
        #expect(!model.isPlaying)

        model.playNext()
        await waitUntil { model.selectedEpisode?.position == 2 }

        #expect(model.selectedEpisode?.position == 2)
        #expect(model.phase == .ready)
        #expect(model.isPlaying)
    }

    @Test("Manual previous returns to the earlier episode and starts it")
    func manualPreviousPlays() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)
        let ep2 = try makeEpisode(2, sourceId: 100)

        let preferences = makePreferences()
        preferences.setAutoPlayNext(false)
        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1, ep2],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: preferences
        )

        await model.start(preferredEpisode: 2)
        #expect(model.selectedEpisode?.position == 2)
        #expect(model.hasPreviousEpisode)
        #expect(!model.hasNextEpisode)

        model.playPrevious()
        await waitUntil { model.selectedEpisode?.position == 1 }

        #expect(model.selectedEpisode?.position == 1)
        #expect(model.phase == .ready)
        #expect(model.isPlaying)
        #expect(!model.hasPreviousEpisode)
    }

    @Test("A failed switch with no working fallback reports a failure")
    func failedSwitchWithoutFallback() async throws {
        let d10 = try makeDubber(10)
        let d11 = try makeDubber(11)
        let s10 = try makeSource(100, typeId: 10)
        let s11 = try makeSource(110, typeId: 11)
        let ep1 = try makeEpisode(1)

        let resolver = PlayerStubResolver(
            dubberList: [d10, d11],
            sourcesByDubber: [10: [s10], 11: [s11]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100-720.m3u8")], webURL: nil, providerName: nil),
                110: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/110-720.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        #expect(model.phase == .ready)
        engine.failingURLs = ["https://cdn.test/100-720.m3u8", "https://cdn.test/110-720.m3u8"]

        model.select(dubber: d11)
        await waitUntil { !model.isSwitching && model.notice != nil }

        #expect(model.notice != nil)
        #expect(model.phase.failureMessage != nil)
        #expect(model.selectedDubber?.id == 10)
    }

    @Test("Shutdown stores the last position")
    func shutdownSavesProgress() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)

        let library = makeLibrary()
        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: library,
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        engine.setCurrentTime(240)
        model.shutdown()

        #expect(library.position(releaseId: 1, episode: 1) == 240)
    }

    @Test("A double tap seeks without waking the controls")
    func gestureSeek() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)

        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [makeStream("720p", "https://cdn.test/100.m3u8")], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        model.toggleControls()
        #expect(!model.controlsVisible)

        engine.setCurrentTime(120)
        model.seekByGesture(seconds: 10)
        #expect(engine.snapshot.currentTime == 130)
        #expect(model.gestureFeedback?.kind == .seek(direction: .forward, seconds: 10))
        #expect(!model.controlsVisible)

        model.seekByGesture(seconds: -10)
        #expect(engine.snapshot.currentTime == 120)
        #expect(model.gestureFeedback?.kind == .seek(direction: .backward, seconds: 10))

        model.togglePlayPauseByGesture()
        #expect(!model.isPlaying)
        #expect(model.gestureFeedback?.kind == .playPause(isPlaying: false))
        #expect(!model.controlsVisible)
    }

    @Test("Skip follows the real opening and ending ranges and invents nothing")
    func skipRanges() async throws {
        let d10 = try makeDubber(10)
        let s10 = try makeSource(100, typeId: 10)
        let ep1 = try makeEpisode(1, sourceId: 100)
        let stream = VideoStream(
            quality: "720p",
            url: URL(string: "https://cdn.test/100.m3u8")!,
            headers: [:],
            kind: .hls,
            opening: StreamTimeRange(start: 10, stop: 100),
            ending: StreamTimeRange(start: 1300, stop: 1400)
        )

        let resolver = PlayerStubResolver(
            dubberList: [d10],
            sourcesByDubber: [10: [s10]],
            episodeList: [ep1],
            streamsBySource: [
                100: PlaybackStreamSet(direct: [stream], webURL: nil, providerName: nil),
            ]
        )
        let engine = StubEngine()
        let model = makeModel(
            resolver: resolver,
            engine: engine,
            library: makeLibrary(),
            preferences: makePreferences()
        )

        await model.start(preferredEpisode: nil)
        #expect(model.skipKind == nil)

        engine.setCurrentTime(20)
        #expect(model.skipKind == .opening)
        #expect(model.skipTarget == 100)
        model.skipCurrentMark()
        #expect(engine.snapshot.currentTime == 100)
        #expect(model.skipKind == nil)

        engine.setCurrentTime(1350)
        #expect(model.skipKind == .ending)
        #expect(model.skipTarget == 1400)
        model.skipCurrentMark()
        #expect(engine.snapshot.currentTime == 1400)
        #expect(model.skipKind == nil)
    }
}
