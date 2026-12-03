import AVFoundation
import Foundation
import Testing
@testable import Anixra

@Suite("Stage 2 Player 2.0 & Native Extractors")
struct Stage2PlayerAndExtractorsTests {
    // MARK: - Native Extractors

    @Test("SibnetExtractor parses relative MP4 src and attaches Referer")
    func sibnetParse() throws {
        let html = """
        <script>player.src([{src: "/v/abc123/42.mp4", type: "video/mp4"}]);</script>
        """
        let original = URL(string: "https://video.sibnet.ru/shell.php?videoid=42")!
        let streams = try SibnetExtractor.parse(html: html, originalURL: original)
        #expect(streams.count == 1)
        #expect(streams[0].kind == .mp4)
        #expect(streams[0].url.absoluteString == "https://video.sibnet.ru/v/abc123/42.mp4")
        #expect(streams[0].headers["Referer"] == original.absoluteString)
    }

    @Test("RuTubeExtractor extracts IDs and parses master M3U8 variants")
    func rutubeParse() throws {
        let priv = RuTubeExtractor.extractVideoID(from: "https://rutube.ru/video/private/0123456789abcdef0123456789abcdef/?p=secret")
        #expect(priv?.0 == "0123456789abcdef0123456789abcdef")
        #expect(priv?.1 == "secret")

        let embed = RuTubeExtractor.extractVideoID(from: "https://rutube.ru/play/embed/abcdef0123456789abcdef0123456789ab")
        #expect(embed?.0 == "abcdef0123456789abcdef0123456789ab")
        #expect(embed?.1 == nil)

        let optionsJSON = """
        {"video_balancer":{"m3u8":"https://cdn.rutube.ru/master.m3u8"}}
        """
        let masterURL = try RuTubeExtractor.extractMasterM3U8URL(from: Data(optionsJSON.utf8))
        #expect(masterURL.absoluteString == "https://cdn.rutube.ru/master.m3u8")

        let m3u8 = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=1500000,RESOLUTION=1280x720
        720.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=3500000,RESOLUTION=1920x1080
        1080.m3u8
        """
        let streams = try RuTubeExtractor.parseM3U8(m3u8, fallbackURL: masterURL)
        #expect(streams.map(\.quality) == ["1080p", "720p"])
        #expect(streams[0].url.absoluteString == "https://cdn.rutube.ru/1080.m3u8")
    }

    @Test("OKExtractor parses escaped data-options qualities")
    func okParse() throws {
        let html = """
        <div data-options="{&quot;provider&quot;:&quot;UPLOADED_ODKL&quot;,&quot;is_live&quot;:false,&quot;videos&quot;:[{&quot;name&quot;:&quot;sd&quot;,&quot;url&quot;:&quot;https://ok.ru/v?t=1\\u0026q=480&quot;},{&quot;name&quot;:&quot;full&quot;,&quot;url&quot;:&quot;https://ok.ru/v?t=1\\u0026q=1080&quot;}]}"></div>
        """
        let original = URL(string: "https://ok.ru/videoembed/123")!
        let streams = try OKExtractor.parse(html: html, originalURL: original)
        #expect(streams.map(\.quality) == ["1080p", "480p"])
        #expect(streams[0].url.absoluteString == "https://ok.ru/v?t=1&q=1080")
    }

    @Test("MailRuExtractor parses meta JSON and attaches Cookie")
    func mailRuParse() throws {
        let json = """
        {"videos":[{"key":"720p","url":"//cdn.mail.ru/720.mp4"},{"key":"1080p","url":"//cdn.mail.ru/1080.mp4"}]}
        """
        let original = URL(string: "https://my.mail.ru/video/embed/999")!
        let streams = try MailRuExtractor.parse(data: Data(json.utf8), cookie: "video_key=xyz", originalURL: original)
        #expect(streams.map(\.quality) == ["1080p", "720p"])
        #expect(streams[0].url.absoluteString == "https://cdn.mail.ru/1080.mp4")
        #expect(streams[0].headers["Cookie"] == "video_key=xyz")
    }

    @Test("SovetRomanticaExtractor parses M3U8 resolutions")
    func sovetRomanticaParse() throws {
        let master = URL(string: "https://cdn.sovetromantica.com/anime/1/master.m3u8")!
        let original = URL(string: "https://sovetromantica.com/embed/1")!
        let m3u8 = """
        #EXTM3U
        #EXT-X-STREAM-INF:RESOLUTION=854x480
        480/index.m3u8
        #EXT-X-STREAM-INF:RESOLUTION=1920x1080
        1080/index.m3u8
        """
        let streams = try SovetRomanticaExtractor.parseM3U8(m3u8, masterURL: master, originalURL: original)
        #expect(streams.map(\.quality) == ["1080p", "480p"])
        #expect(streams[0].url.absoluteString == "https://cdn.sovetromantica.com/anime/1/1080/index.m3u8")
    }

    @Test("StudioMirExtractor picks TV episode HLS qualities")
    func studioMirParse() throws {
        let json = """
        [{"players":{"tsm":[
          {"episode":2,"type":"TR","hls":{"720":"https://mir.club/tr720.m3u8"}},
          {"episode":2,"type":"TV","hls":{"1080":"https://mir.club/tv1080.m3u8","720":"https://mir.club/tv720.m3u8"}}
        ]}}]
        """
        let original = URL(string: "https://studiomir.club/player?ani=10&ep=2")!
        let streams = try StudioMirExtractor.parse(data: Data(json.utf8), episode: 2, originalURL: original)
        #expect(streams.map(\.quality) == ["1080p", "720p"])
    }

    // MARK: - Player 2.0 Preferences & Plural

    @Test("RussianPlural formats seconds accurately")
    func secondsPlural() {
        #expect(RussianPlural.seconds(1) == "1 секунда")
        #expect(RussianPlural.seconds(2) == "2 секунды")
        #expect(RussianPlural.seconds(5) == "5 секунд")
        #expect(RussianPlural.seconds(10) == "10 секунд")
        #expect(RussianPlural.seconds(21) == "21 секунда")
    }

    @Test("PlaybackPreferences clamps and persists seekStepSeconds")
    @MainActor
    func seekStepPreferences() {
        let suiteName = "Stage2Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PlaybackPreferences(defaults: defaults)
        #expect(prefs.seekStepSeconds == 10)
        prefs.setSeekStepSeconds(15)
        #expect(prefs.seekStepSeconds == 15)
        prefs.setSeekStepSeconds(999)
        #expect(prefs.seekStepSeconds == 10)

        let reloaded = PlaybackPreferences(defaults: defaults)
        #expect(reloaded.seekStepSeconds == 10)
    }

    // MARK: - PlayerViewModel Logic

    @Test("PlayerViewModel accumulates rapid double-tap seeks, handles speed boost, and marks watched at 85%")
    @MainActor
    func playerViewModelStage2() async throws {
        let suiteName = "Stage2VM.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let release = AnimeRelease(id: 77, titleRu: "Тест")
        let dubber = try JSONDecoder().decode(Dubber.self, from: Data(#"{"id":1,"name":"AniLibria","episodes_count":2,"view_count":10}"#.utf8))
        let source = try JSONDecoder().decode(VideoSource.self, from: Data(#"{"id":10,"type":{"id":1,"name":"AniLibria"},"name":"HLS","episodes_count":2}"#.utf8))
        let ep1 = Episode(releaseId: 77, sourceId: 10, position: 1, name: "1 серия", url: "https://example.com/1.m3u8")
        let ep2 = Episode(releaseId: 77, sourceId: 10, position: 2, name: "2 серия", url: "https://example.com/2.m3u8")
        let stream = VideoStream(quality: "1080p", url: URL(string: "https://example.com/1.m3u8")!, headers: [:], kind: .hls)

        let resolver = Stage2StubResolver(dubbers: [dubber], sources: [source], episodes: [ep1, ep2], stream: stream)
        let engine = Stage2StubEngine()
        let prefs = PlaybackPreferences(defaults: defaults)
        prefs.setRate(1.25)
        let library = LocalLibraryStore(defaults: defaults)

        let vm = PlayerViewModel(release: release, resolver: resolver, library: library, preferences: prefs, engine: engine)
        var watchedCount = 0
        vm.onEpisodeWatched = { _, _ in watchedCount += 1 }

        await vm.start(preferredEpisode: 1)
        #expect(watchedCount == 0)

        // Rapid double-tap accumulation
        vm.seekByGesture(seconds: 15)
        vm.seekByGesture(seconds: 15)
        #expect(vm.gestureFeedback?.kind == .seek(direction: .forward, seconds: 30))

        // Speed boost restores previous rate (1.25x)
        vm.setSpeedBoost(true)
        #expect(engine.rates.last == 2.0)
        vm.setSpeedBoost(false)
        #expect(engine.rates.last == 1.25)

        // 85% watched threshold
        engine.onProgress?(100, 200)
        #expect(watchedCount == 0)
        engine.onProgress?(170, 200)
        #expect(watchedCount == 1)
        engine.onProgress?(190, 200)
        #expect(watchedCount == 1)

        // Sleep timer endOfEpisode prevents auto-advancing to ep2
        vm.setSleepTimer(.endOfEpisode)
        engine.onEnded?()
        #expect(vm.selectedEpisode?.position == 1)
        #expect(vm.sleepTimer == .off)
    }
}

private struct Stage2StubResolver: PlaybackResolving {
    let dubbers: [Dubber]
    let sources: [VideoSource]
    let episodes: [Episode]
    let stream: VideoStream

    func dubbers(releaseId: Int) async throws -> [Dubber] { dubbers }
    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] { sources }
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] { episodes }
    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        PlaybackStreamSet(direct: [stream], webURL: nil, providerName: nil)
    }
}

@MainActor
private final class Stage2StubEngine: PlaybackEngine {
    var avPlayer: AVPlayer? { nil }
    var snapshot = PlaybackSnapshot(currentTime: 0, duration: 200, bufferedTime: 200, isPlaying: true, isBuffering: false)
    var onSnapshot: ((PlaybackSnapshot) -> Void)?
    var onProgress: ((Double, Double) -> Void)?
    var onEnded: (() -> Void)?
    var onFailure: ((String) -> Void)?
    var rates: [Double] = []

    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws {}
    func play() {}
    func pause() {}
    func setRate(_ rate: Double) { rates.append(rate) }
    func seek(to seconds: Double) { snapshot.currentTime = seconds }
    func seek(by seconds: Double) { snapshot.currentTime += seconds }
    func shutdown() {}
}
