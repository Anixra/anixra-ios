import Foundation
import Testing
@testable import Anixra

private func stage11TempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("anixra-stage11-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private final class RecordingBatchResolver: OfflineDownloadResolving, @unchecked Sendable {
    var failAtPosition: [Int: OfflineDownloadError] = [:]
    private(set) var requestedPositions: [Int] = []

    func downloadableStream(releaseId: Int, sourceId: Int, position: Int) async throws -> VideoStream {
        requestedPositions.append(position)
        if let err = failAtPosition[position] {
            throw err
        }
        return VideoStream(
            quality: "720p",
            url: URL(string: "https://kodik.example/\(position).m3u8")!,
            headers: ["Referer": "https://kodik.example/"],
            kind: .hls,
            opening: nil,
            ending: nil
        )
    }
}

@MainActor
private final class BatchStubTransport: OfflineDownloadTransport {
    var onProgress: ((OfflineEpisodeKey, Double) -> Void)?
    var onFinish: ((OfflineEpisodeKey, URL) -> Void)?
    var onFailure: ((OfflineEpisodeKey, String) -> Void)?
    private(set) var startedKeys: [OfflineEpisodeKey] = []

    func start(key: OfflineEpisodeKey, url: URL, headers: [String: String], title: String) {
        startedKeys.append(key)
    }

    func cancel(key: OfflineEpisodeKey) {}
}

@Suite("Stage 11: Collections, Downloads 2.0, Studio Widget & Updates")
struct Stage11CollectionsAndDownloadsTests {

    // MARK: - Collections Validation & Error Codes

    @Test("CollectionValidation enforces APK title (10..60), description (<=5000), and release count (1..100)")
    func collectionValidationBoundaries() {
        #expect(CollectionValidation.validate(title: "Короткое", description: "", releaseCount: 1) != nil)
        #expect(CollectionValidation.validate(title: "   123456789   ", description: "", releaseCount: 1) != nil)
        #expect(CollectionValidation.validate(title: String(repeating: "а", count: 10), description: "", releaseCount: 1) == nil)
        #expect(CollectionValidation.validate(title: String(repeating: "а", count: 60), description: "", releaseCount: 100) == nil)
        #expect(CollectionValidation.validate(title: String(repeating: "а", count: 61), description: "", releaseCount: 1) != nil)
        #expect(CollectionValidation.validate(title: "Название коллекций", description: String(repeating: "б", count: 5000), releaseCount: 1) == nil)
        #expect(CollectionValidation.validate(title: "Название коллекций", description: String(repeating: "б", count: 5001), releaseCount: 1) != nil)
        #expect(CollectionValidation.validate(title: "Название коллекций", description: "", releaseCount: 0) != nil)
        #expect(CollectionValidation.validate(title: "Название коллекций", description: "", releaseCount: 101) != nil)
    }

    @Test("CollectionCreateEditRequest encodes snake_case is_private matching CollectionCreateEditRequest.java")
    func collectionRequestEncoding() throws {
        let request = CollectionCreateEditRequest(
            title: "Любимые тайтлы осени",
            description: "Описание",
            isPrivate: true,
            releases: [101, 202]
        )
        let data = try JSONEncoder().encode(request)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["title"] as? String == "Любимые тайтлы осени")
        #expect(object["description"] as? String == "Описание")
        #expect(object["is_private"] as? Bool == true)
        #expect(object["releases"] as? [Int] == [101, 202])
    }

    @Test("CollectionCreateEditResponse maps APK codes 2..9 to distinct localized messages")
    func collectionResponseErrorMapping() throws {
        let json = """
        {"code": 4, "collection": null}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(CollectionCreateEditResponse.self, from: json)
        #expect(decoded.code == 4)
        #expect(decoded.collection == nil)

        let messages = (2...9).map { CollectionCreateEditResponse.errorMessage(for: $0) }
        #expect(Set(messages).count == 8)
        for msg in messages {
            #expect(!msg.isEmpty)
        }
    }

    @Test("CollectionEditImageResponse decodes uploaded cover URL")
    func collectionEditImageDecoding() throws {
        let json = """
        {"code": 0, "url": "https://s.anixmirai.com/collections/cover.jpg"}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(CollectionEditImageResponse.self, from: json)
        #expect(decoded.code == 0)
        #expect(decoded.url == "https://s.anixmirai.com/collections/cover.jpg")
    }

    // MARK: - Episode Updates & TypeChannel Widget

    @Test("EpisodeUpdateItem decodes APK camelCase lastEpisodeTypeUpdateName and snake_case fallback")
    func episodeUpdateDecoding() throws {
        let apkJSON = """
        {
          "last_episode_update_date": 1734000000,
          "last_episode_update_name": "Серия 12",
          "last_episode_source_update_id": 2,
          "last_episode_source_update_name": "Kodik",
          "last_episode_type_update_id": 7,
          "lastEpisodeTypeUpdateName": "AniLiberty"
        }
        """.data(using: .utf8)!
        let item1 = try JSONDecoder().decode(EpisodeUpdateItem.self, from: apkJSON)
        #expect(item1.lastEpisodeUpdateName == "Серия 12")
        #expect(item1.lastEpisodeSourceUpdateName == "Kodik")
        #expect(item1.lastEpisodeTypeUpdateName == "AniLiberty")

        let snakeJSON = """
        {
          "last_episode_update_date": 1734000100,
          "last_episode_update_name": "Серия 13",
          "last_episode_source_update_id": 2,
          "last_episode_source_update_name": "Liberty",
          "last_episode_type_update_id": 8,
          "last_episode_type_update_name": "AniDUB"
        }
        """.data(using: .utf8)!
        let item2 = try JSONDecoder().decode(EpisodeUpdateItem.self, from: snakeJSON)
        #expect(item2.lastEpisodeTypeUpdateName == "AniDUB")
    }

    @Test("TypeChannelResponse decodes eligibility flags and respects shouldDisplayWidget")
    func typeChannelWidgetDecoding() throws {
        let visibleJSON = """
        {
          "code": 0,
          "channel": {"id": 55, "title": "AniLiberty", "is_verified": true},
          "articles": [],
          "is_hidden_by_user": false,
          "are_widgets_hidden_globally": false,
          "is_widget_eligible": true
        }
        """.data(using: .utf8)!
        let visible = try JSONDecoder().decode(TypeChannelResponse.self, from: visibleJSON)
        #expect(visible.channel?.id == 55)
        #expect(visible.channel?.title == "AniLiberty")
        #expect(visible.shouldDisplayWidget == true)

        var hidden = visible
        hidden.isHiddenByUser = true
        #expect(hidden.shouldDisplayWidget == false)

        var globallyHidden = visible
        globallyHidden.areWidgetsHiddenGlobally = true
        #expect(globallyHidden.shouldDisplayWidget == false)
    }

    // MARK: - Offline Downloads 2.0 (Watched Sync & Batch Enqueue)

    @Test("EpisodeWatchedResponse decodes and OfflineDownloadManager syncs watched keys cleanly")
    @MainActor
    func watchedResponseAndManagerSync() throws {
        let dir = stage11TempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let resolver = RecordingBatchResolver()
        let transport = BatchStubTransport()
        let manager = OfflineDownloadManager(resolver: resolver, directory: dir, transport: transport)

        let json = """
        {
          "code": 0,
          "sources": [
            {"release_id": 100, "source_id": 2, "positions": [1, 2, 5]}
          ]
        }
        """.data(using: .utf8)!
        let response = try JSONDecoder().decode(EpisodeWatchedResponse.self, from: json)
        manager.applyWatchedResponse(response)

        #expect(manager.isServerWatched(OfflineEpisodeKey(releaseId: 100, sourceId: 2, position: 1)))
        #expect(manager.isServerWatched(OfflineEpisodeKey(releaseId: 100, sourceId: 2, position: 5)))
        #expect(!manager.isServerWatched(OfflineEpisodeKey(releaseId: 100, sourceId: 2, position: 3)))
    }

    @Test("enqueueBatch enqueues in ascending order, skips existing, and aborts early on restrictedAccount")
    @MainActor
    func enqueueBatchBehavior() async {
        let dir = stage11TempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let resolver = RecordingBatchResolver()
        let transport = BatchStubTransport()
        let manager = OfflineDownloadManager(resolver: resolver, directory: dir, transport: transport)

        let release = AnimeRelease(id: 200, titleRu: "Тест", image: "https://s.anixmirai.com/posters/x.jpg")
        let dubber = Dubber(id: 7, name: "AniLiberty")
        let source = VideoSource(id: 3, type: dubber, name: "Liberty")
        let episodes = [
            Episode(releaseId: 200, sourceId: 3, position: 3, name: "Серия 3"),
            Episode(releaseId: 200, sourceId: 3, position: 1, name: "Серия 1"),
            Episode(releaseId: 200, sourceId: 3, position: 2, name: "Серия 2")
        ]

        let first = await manager.enqueueBatch(release: release, dubber: dubber, source: source, episodes: episodes)
        #expect(first.enqueued == 3)
        #expect(first.skippedExisting == 0)
        #expect(resolver.requestedPositions == [1, 2, 3])
        #expect(manager.records.count == 3)

        // Second call skips all 3 already queued/downloading records.
        let second = await manager.enqueueBatch(release: release, dubber: dubber, source: source, episodes: episodes)
        #expect(second.enqueued == 0)
        #expect(second.skippedExisting == 3)
        #expect(resolver.requestedPositions == [1, 2, 3])

        // Fatal error on new episodes stops the batch immediately instead of hammering the server.
        resolver.failAtPosition[10] = .restrictedAccount
        let moreEpisodes = [
            Episode(releaseId: 200, sourceId: 3, position: 10, name: "Серия 10"),
            Episode(releaseId: 200, sourceId: 3, position: 11, name: "Серия 11")
        ]
        let third = await manager.enqueueBatch(release: release, dubber: dubber, source: source, episodes: moreEpisodes)
        #expect(third.enqueued == 0)
        #expect(third.failed == 1)
        #expect(third.firstError != nil)
        #expect(resolver.requestedPositions == [1, 2, 3, 10])
    }
}
