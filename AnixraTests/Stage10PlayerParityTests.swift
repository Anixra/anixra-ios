import AVFoundation
import Foundation
import Testing
@testable import Anixra

@Suite("Stage 10 Android Player Parity: Extractors, Persistence, Cache & Watch Sync")
struct Stage10PlayerParityTests {
    // MARK: - Stage A: Extractors & ConfigToggles

    @Test("ConfigToggles decodes both camelCase and snake_case keys and updates ExtractorConfigStore")
    func configTogglesRuntimeUpdate() throws {
        let json = """
        {
          "kodik_video_links_url": "https://mirror-kodik.example/api/video-links",
          "iframe_embed_url": "https://embed.example/frame?url=",
          "sibnet_user_agent": "CustomSibnetUA/2.0",
          "sibnet_rand_user_agent": true,
          "torlook_url": "https://torlook.example/"
        }
        """.data(using: .utf8)!
        let toggles = try JSONDecoder().decode(ConfigToggles.self, from: json)
        #expect(toggles.kodikVideoLinksUrl == "https://mirror-kodik.example/api/video-links")
        #expect(toggles.iframeEmbedUrl == "https://embed.example/frame?url=")
        #expect(toggles.sibnetRandUserAgent == true)

        let store = ExtractorConfigStore()
        store.update(from: toggles)
        let snap = store.snapshot()
        #expect(snap.kodikVideoLinksURL == "https://mirror-kodik.example/api/video-links")
        #expect(snap.iframeEmbedURL == "https://embed.example/frame?url=")
        #expect(snap.sibnetUserAgent == "CustomSibnetUA/2.0")

        let url = KodikExtractor.resolverURL(
            for: URL(string: "https://kodik.info/seria/123/hash/720p?d=1")!,
            endpoint: snap.kodikVideoLinksURL
        )
        #expect(url?.host == "mirror-kodik.example")
    }

    @Test("VKVideoExtractor extracts identity across video_ext, standard video/clip, and z query formats")
    func vkVideoIdentityAndMobileAPI() throws {
        let embed = URL(string: "https://vk.com/video_ext.php?oid=-12345&id=67890&hash=abcdef12")!
        let id1 = VKVideoExtractor.extractVideoIdentity(from: embed)
        #expect(id1?.ownerID == "-12345")
        #expect(id1?.videoID == "67890")
        #expect(id1?.accessKey == "abcdef12")

        let direct = URL(string: "https://vkvideo.ru/video-99_112233_deadbeef")!
        let id2 = VKVideoExtractor.extractVideoIdentity(from: direct)
        #expect(id2?.ownerID == "-99")
        #expect(id2?.videoID == "112233")
        #expect(id2?.accessKey == "deadbeef")

        let clip = URL(string: "https://vk.com/clips?z=clip42_777")!
        let id3 = VKVideoExtractor.extractVideoIdentity(from: clip)
        #expect(id3?.ownerID == "42")
        #expect(id3?.videoID == "777")
        #expect(id3?.accessKey == nil)

        let apiJSON = """
        {
          "response": {
            "items": [{
              "files": {
                "mp4_1080": "https://vkcdn.test/1080.mp4",
                "mp4_720": "https://vkcdn.test/720.mp4",
                "mp4_360": "https://vkcdn.test/360.mp4",
                "hls": "https://vkcdn.test/master.m3u8"
              }
            }]
          }
        }
        """.data(using: .utf8)!
        let streams = try VKVideoExtractor.parseMobileAPI(data: apiJSON, originalURL: direct)
        #expect(streams.map(\.quality) == ["1080p", "720p", "360p"])
        #expect(streams.allSatisfy { $0.kind == .mp4 })

        let hlsOnlyJSON = """
        {"response":{"items":[{"files":{"hls":"https://vkcdn.test/master.m3u8"}}]}}
        """.data(using: .utf8)!
        let hlsStreams = try VKVideoExtractor.parseMobileAPI(data: hlsOnlyJSON, originalURL: direct)
        #expect(hlsStreams.map(\.quality) == ["Auto"])
        #expect(hlsStreams[0].kind == .hls)
    }

    @Test("SibnetExtractor.cleanCDNURL resolves protocol-relative locations and strips :443")
    func sibnetCDNURLClean() {
        let base = URL(string: "https://video.sibnet.ru/v/abc/1.mp4")!
        let resolved = SibnetExtractor.cleanCDNURL("//dv99.sibnet.ru:443/22/33/44.mp4", relativeTo: base)
        #expect(resolved?.absoluteString == "https://dv99.sibnet.ru/22/33/44.mp4")
    }

    @Test("AniLibertyExtractor HTML fallback extracts legacy episode streams")
    func anilibriaHTMLFallback() throws {
        let html = """
        {"id":"s2","file":"[1080p]https:\\/\\/cdn.libria.test\\/s2_1080.m3u8,[720p]https:\\/\\/cdn.libria.test\\/s2_720.m3u8"}
        """
        let original = URL(string: "https://anixart.libria.fun/?id=99&ep=2")!
        let streams = try AniLibertyExtractor.parseHTMLFallback(html, episode: 2, originalURL: original)
        #expect(streams.map(\.quality) == ["1080p", "720p"])
        #expect(streams[0].url.absoluteString == "https://cdn.libria.test/s2_1080.m3u8")
    }

    @Test("MyviExtractor decodes CreatePlayer stream URL")
    func myviParse() throws {
        let html = #"CreatePlayer("v=https%3A%2F%2Ffs.myvi.top%2Fvideo.mp4\u0026tp=1");"#
        let original = URL(string: "https://www.myvi.top/embed/xyz")!
        let streams = try MyviExtractor.parse(html: html, originalURL: original)
        #expect(streams.count == 1)
        #expect(streams[0].kind == .mp4)
        #expect(streams[0].url.absoluteString == "https://fs.myvi.top/video.mp4")
    }

    // MARK: - Stage B & C: Persistence, Cache & Watch Sync

    @Test("PlaybackPreferences persists unlocked third-party bypass, skip flag, sort order, and LastWatchedSelection")
    @MainActor
    func preferencesPersistenceParity() {
        let suiteName = "Stage10Prefs.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PlaybackPreferences(defaults: defaults)
        #expect(!prefs.skipStreamingPlatforms)
        #expect(prefs.episodeSortAscending)
        #expect(!prefs.isThirdPartyUnlocked(for: 20817))

        prefs.setSkipStreamingPlatforms(true)
        prefs.setEpisodeSortAscending(false)
        prefs.markThirdPartyUnlocked(for: 20817)
        prefs.saveLastSelection(
            LastWatchedSelection(
                dubberID: 365,
                dubberName: "AniLiberty",
                sourceID: 412,
                sourceName: "Kodik",
                episodePosition: 7,
                episodeName: "7 серия",
                updatedAt: Date()
            ),
            for: 20817
        )

        let reloaded = PlaybackPreferences(defaults: defaults)
        #expect(reloaded.skipStreamingPlatforms)
        #expect(!reloaded.episodeSortAscending)
        #expect(reloaded.isThirdPartyUnlocked(for: 20817))
        #expect(reloaded.lastSelection(for: 20817)?.dubberName == "AniLiberty")
        #expect(reloaded.lastSelection(for: 20817)?.episodePosition == 7)
    }

    @Test("PlaybackSelectionPolicy ranks server-pinned dubbers ahead of unpinned dubbers")
    func pinnedDubberOrdering() throws {
        let regular = try JSONDecoder().decode(
            Dubber.self,
            from: Data(#"{"id":1,"name":"Popular","episodes_count":24,"view_count":500,"pinned":false}"#.utf8)
        )
        let pinned = try JSONDecoder().decode(
            Dubber.self,
            from: Data(#"{"id":2,"name":"Pinned Studio","episodes_count":12,"view_count":100,"pinned":true}"#.utf8)
        )
        let ordered = PlaybackSelectionPolicy.orderedDubbers([regular, pinned], preferredID: nil)
        #expect(ordered.map(\.id) == [2, 1])
    }

    @Test("EpisodeCatalogCache serves cached entries until invalidated")
    @MainActor
    func episodeCacheLifecycle() throws {
        let cache = EpisodeCatalogCache()
        let dubber = try JSONDecoder().decode(
            Dubber.self,
            from: Data(#"{"id":10,"name":"FumoDub","episodes_count":12,"view_count":1}"#.utf8)
        )
        cache.storeDubbers([dubber], for: 500)
        #expect(cache.dubbers(for: 500)?.map(\.id) == [10])
        cache.invalidate(releaseID: 500)
        #expect(cache.dubbers(for: 500) == nil)
    }

    @Test("PlayerViewModel uses preloaded context without refetching and does not overwrite preferred source on fallback")
    @MainActor
    func preloadedHandoffAndNonDestructiveFallback() async throws {
        let suiteName = "Stage10VM.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let release = AnimeRelease(id: 901, titleRu: "Тест")
        let dubber = try JSONDecoder().decode(
            Dubber.self,
            from: Data(#"{"id":10,"name":"AniLiberty","episodes_count":1,"view_count":10}"#.utf8)
        )
        let preferredSource = try JSONDecoder().decode(
            VideoSource.self,
            from: Data(#"{"id":100,"type":{"id":10,"name":"AniLiberty"},"name":"VK","episodes_count":1}"#.utf8)
        )
        let workingSource = try JSONDecoder().decode(
            VideoSource.self,
            from: Data(#"{"id":101,"type":{"id":10,"name":"AniLiberty"},"name":"Kodik","episodes_count":1}"#.utf8)
        )
        let episode = Episode(releaseId: 901, sourceId: 100, position: 1, name: "1 серия", url: "https://example.com/1")
        let workingEp = Episode(releaseId: 901, sourceId: 101, position: 1, name: "1 серия", url: "https://example.com/2")

        let resolver = Stage10StubResolver(
            dubbersList: [dubber],
            sourcesList: [workingSource, preferredSource],
            episodesBySource: [100: [episode], 101: [workingEp]],
            failingSourceID: 100
        )

        let prefs = PlaybackPreferences(defaults: defaults)
        prefs.setPreferredDubber(10, for: 901)
        prefs.setPreferredSource(100, for: 901)
        let library = LocalLibraryStore(defaults: defaults)

        let vm = PlayerViewModel(
            release: release,
            resolver: resolver,
            library: library,
            preferences: prefs,
            engine: Stage10StubEngine()
        )
        let preloaded = PreloadedPlaybackContext(
            dubbers: [dubber],
            selectedDubber: dubber,
            sources: [workingSource, preferredSource],
            selectedSource: workingSource,
            episodes: [workingEp]
        )
        await vm.start(preferredEpisode: 1, preloaded: preloaded)

        // When preloaded matches a working source, 0 list fetches run.
        #expect(await resolver.dubbersCalls == 0)
        #expect(vm.selectedSource?.id == 101)
        #expect(prefs.lastSelection(for: 901)?.sourceID == 101)

        // Now test fallback preserving user's preferred source ID (100):
        let vmFallback = PlayerViewModel(
            release: release,
            resolver: resolver,
            library: library,
            preferences: prefs,
            engine: Stage10StubEngine()
        )
        prefs.setPreferredSource(100, for: 901)
        await vmFallback.start(preferredEpisode: 1, preloaded: nil)
        #expect(vmFallback.selectedSource?.id == 101)
        #expect(prefs.preferredSourceID(for: 901) == 100)
    }
}

private actor Stage10StubResolver: PlaybackResolving {
    let dubbersList: [Dubber]
    let sourcesList: [VideoSource]
    let episodesBySource: [Int: [Episode]]
    let failingSourceID: Int?
    private(set) var dubbersCalls = 0

    init(
        dubbersList: [Dubber],
        sourcesList: [VideoSource],
        episodesBySource: [Int: [Episode]],
        failingSourceID: Int?
    ) {
        self.dubbersList = dubbersList
        self.sourcesList = sourcesList
        self.episodesBySource = episodesBySource
        self.failingSourceID = failingSourceID
    }

    func dubbers(releaseId: Int) async throws -> [Dubber] {
        dubbersCalls += 1
        return dubbersList
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        sourcesList
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        episodesBySource[sourceId] ?? []
    }

    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        if source.id == failingSourceID {
            throw ExtractorError.noStreams
        }
        let stream = VideoStream(
            quality: "1080p",
            url: URL(string: "https://cdn.example/video.m3u8")!,
            headers: [:],
            kind: .hls
        )
        return PlaybackStreamSet(direct: [stream], webURL: nil, providerName: nil)
    }
}

@MainActor
private final class Stage10StubEngine: PlaybackEngine {
    var avPlayer: AVPlayer? { nil }
    var snapshot = PlaybackSnapshot(currentTime: 0, duration: 100, bufferedTime: 100, isPlaying: true, isBuffering: false)
    var onSnapshot: ((PlaybackSnapshot) -> Void)?
    var onProgress: ((Double, Double) -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((String) -> Void)?

    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws {}
    func play() {}
    func pause() {}
    func setRate(_ rate: Double) {}
    func seek(to seconds: Double) { snapshot.currentTime = seconds }
    func seek(by seconds: Double) { snapshot.currentTime += seconds }
    func shutdown() {}
}
