import Foundation
import Testing
@testable import Anixra

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private struct MockOfflineResolver: PlaybackResolving {
    let fallbackEpisodes: [Episode]

    func dubbers(releaseId: Int) async throws -> [Dubber] { [] }
    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] { [] }
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        fallbackEpisodes
    }
    func streams(releaseId: Int, source: VideoSource, episode: Episode) async throws -> PlaybackStreamSet {
        PlaybackStreamSet(direct: [])
    }
}

private func makeStubSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: config)
}

@Suite("Stage 18: Pre-1.0 Audit Fixes", .serialized)
struct Stage18AuditFixesTests {
    @Test("CachedPlaybackResolver falls back to base resolver when API episodes fails offline")
    @MainActor
    func cachedResolverFallsBackToBaseOnAPIError() async throws {
        StubURLProtocol.handler = { _ in
            throw URLError(.notConnectedToInternet)
        }
        let api = AnixartAPIClient(session: makeStubSession())
        let offlineEpisode = Episode(
            releaseId: 42,
            sourceId: 10,
            position: 1,
            name: "Серия 1",
            url: "https://example.com/1.m3u8"
        )
        let resolver = CachedPlaybackResolver(
            api: api,
            base: MockOfflineResolver(fallbackEpisodes: [offlineEpisode]),
            cache: EpisodeCatalogCache(),
            sortAscending: { true }
        )

        let result = try await resolver.episodes(releaseId: 42, typeId: 1, sourceId: 10)
        #expect(result.count == 1)
        #expect(result.first?.position == 1)
    }

    @Test("OfflineDownloadResolver selects exact, lower, fallback, or max HLS quality")
    func pickBestHLSStreamHonorsPreferredQuality() {
        let s360 = VideoStream(quality: "360p", url: URL(string: "https://a.test/360.m3u8")!, headers: [:], kind: .hls)
        let s720 = VideoStream(quality: "720p", url: URL(string: "https://a.test/720.m3u8")!, headers: [:], kind: .hls)
        let s1080 = VideoStream(quality: "1080p", url: URL(string: "https://a.test/1080.m3u8")!, headers: [:], kind: .hls)
        let mp4 = VideoStream(quality: "1080p", url: URL(string: "https://a.test/1080.mp4")!, headers: [:], kind: .mp4)
        let all = [s360, s720, s1080, mp4]

        #expect(OfflineDownloadResolver.pickBestHLSStream(from: all, preferredQuality: nil)?.height == 1080)
        #expect(OfflineDownloadResolver.pickBestHLSStream(from: all, preferredQuality: "720p")?.height == 720)
        #expect(OfflineDownloadResolver.pickBestHLSStream(from: all, preferredQuality: "480p")?.height == 360)
        #expect(OfflineDownloadResolver.pickBestHLSStream(from: [s720, s1080], preferredQuality: "360p")?.height == 720)
        #expect(OfflineDownloadResolver.pickBestHLSStream(from: [mp4], preferredQuality: "1080p") == nil)
    }

    @Test("WatchSyncQueue drops item on API code 401 and clears storage on clear()")
    func watchSyncQueueDropsOnAPI401AndClears() async {
        let key = "test.watchSyncQueue.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }

        StubURLProtocol.handler = { request in
            let url = request.url ?? URL(string: "https://api.anixsekai.com/")!
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"code":401}"#.utf8))
        }
        let api = AnixartAPIClient(session: makeStubSession(), token: "expired-token")
        let queue = WatchSyncQueue(api: api, storageKey: key)

        await queue.enqueue(kind: .watchEpisode, releaseID: 1, sourceID: 2, position: 3)
        await queue.flushIfNeeded()
        #expect(await queue.pendingCount() == 0)

        let noTokenAPI = AnixartAPIClient(session: makeStubSession(), token: nil)
        let offlineQueue = WatchSyncQueue(api: noTokenAPI, storageKey: key)
        await offlineQueue.enqueue(kind: .addHistory, releaseID: 10, sourceID: 20, position: 1)
        #expect(await offlineQueue.pendingCount() == 1)
        await offlineQueue.clear()
        #expect(await offlineQueue.pendingCount() == 0)
        #expect(UserDefaults.standard.data(forKey: key) == nil)
    }

    @Test("ErrorTracking scrubs Bearer tokens, authorization and cookie parameters")
    func errorTrackingScrubsSensitiveTokens() {
        let scrubbedText = ErrorTracking.scrubSensitiveText("Authorization: Bearer abc.def.ghi token=xyz123")
        #expect(!scrubbedText.contains("abc.def.ghi"))
        #expect(!scrubbedText.contains("xyz123"))
        #expect(scrubbedText.contains("Bearer REDACTED"))
        #expect(scrubbedText.contains("token=REDACTED"))

        let scrubbedURL = ErrorTracking.scrubSensitiveURL("https://example.com/api?authorization=secret1&cookie=sess2&page=1")
        #expect(!scrubbedURL.contains("secret1"))
        #expect(!scrubbedURL.contains("sess2"))
        #expect(scrubbedURL.contains("page=1"))
    }

    @Test("BackgroundRefreshManager buffers cold-launch notification tap until handler is attached")
    @MainActor
    func backgroundRefreshBuffersNotificationTap() {
        let manager = BackgroundRefreshManager()
        var opened = 0
        manager.recordNotificationTap()
        #expect(opened == 0)
        manager.onOpenNotifications = { opened += 1 }
        #expect(opened == 1)
        manager.recordNotificationTap()
        #expect(opened == 2)
    }
}
