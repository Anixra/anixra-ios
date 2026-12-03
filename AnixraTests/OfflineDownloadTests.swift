import Foundation
import Testing
@testable import Anixra

private func tempDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("anixra-downloads-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeRecord(
    releaseId: Int = 1,
    sourceId: Int = 2,
    position: Int = 3,
    state: OfflineDownloadState = .completed,
    fileName: String? = "1-2-3.movpkg",
    dubberID: Int = 7
) -> OfflineDownloadRecord {
    OfflineDownloadRecord(
        key: OfflineEpisodeKey(releaseId: releaseId, sourceId: sourceId, position: position),
        releaseTitle: "Титул",
        releaseImage: "https://s.anixmirai.com/posters/x.jpg",
        episodeName: "Серия 3",
        dubberID: dubberID,
        dubberName: "Многоголосая",
        sourceName: "Kodik",
        kind: .hls,
        state: state,
        progress: state == .completed ? 1 : 0,
        bytes: state == .completed ? 1024 : 0,
        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
        fileName: fileName,
        error: nil
    )
}

@Suite("Downloads index")
struct OfflineDownloadIndexTests {
    @Test("The index survives a save and a load")
    func roundTrip() throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = OfflineDownloadIndex(directory: directory)
        let records = [makeRecord(), makeRecord(position: 4, state: .failed, fileName: nil)]

        try index.save(records)
        let loaded = index.load()

        #expect(loaded.count == 2)
        #expect(loaded[0].key.position == 3)
        #expect(loaded[0].state == .completed)
        #expect(loaded[1].state == .failed)
        #expect(loaded[1].fileName == nil)
    }

    @Test("A missing file turns a completed row into a failed one")
    func reconcileMissingFile() {
        let records = [makeRecord(state: .completed)]
        let reconciled = OfflineDownloadIndex.reconciled(records) { _ in false }

        #expect(reconciled[0].state == .failed)
        #expect(reconciled[0].bytes == 0)
        #expect(reconciled[0].fileName == nil)
        #expect(reconciled[0].error != nil)
    }

    @Test("A completed row with its file stays completed")
    func reconcilePresentFile() {
        let records = [makeRecord(state: .completed)]
        let reconciled = OfflineDownloadIndex.reconciled(records) { _ in true }
        #expect(reconciled == records)
    }

    @Test("Nothing is still downloading after a cold start")
    func reconcileInterrupted() {
        let records = [makeRecord(state: .downloading, fileName: nil)]
        let reconciled = OfflineDownloadIndex.reconciled(records) { _ in true }
        #expect(reconciled[0].state == .failed)
        #expect(reconciled[0].error != nil)
    }

    @Test("Progress is clamped into 0…1")
    func clamp() {
        #expect(OfflineDownloadRecord.clamped(-1) == 0)
        #expect(OfflineDownloadRecord.clamped(0.42) == 0.42)
        #expect(OfflineDownloadRecord.clamped(1.7) == 1)
        #expect(OfflineDownloadRecord.clamped(.nan) == 0)
    }
}

private struct StubDownloadResolver: OfflineDownloadResolving {
    var failure: OfflineDownloadError?

    func downloadableStream(releaseId: Int, sourceId: Int, position: Int) async throws -> VideoStream {
        if let failure { throw failure }
        return VideoStream(
            quality: "720p",
            url: URL(string: "https://kodik.example/720.m3u8")!,
            headers: ["Referer": "https://kodik.example/"],
            kind: .hls,
            opening: nil,
            ending: nil
        )
    }
}

@MainActor
private final class StubTransport: OfflineDownloadTransport {
    var onProgress: ((OfflineEpisodeKey, Double) -> Void)?
    var onFinish: ((OfflineEpisodeKey, URL) -> Void)?
    var onFailure: ((OfflineEpisodeKey, String) -> Void)?

    private(set) var started: [(key: OfflineEpisodeKey, url: URL, title: String)] = []
    private(set) var cancelled: [OfflineEpisodeKey] = []

    func start(key: OfflineEpisodeKey, url: URL, headers: [String: String], title: String) {
        started.append((key, url, title))
    }

    func cancel(key: OfflineEpisodeKey) {
        cancelled.append(key)
    }
}

private func makeRelease() -> AnimeRelease {
    AnimeRelease(id: 20817, titleRu: "Титул", image: "https://s.anixmirai.com/posters/x.jpg")
}

private func makeDubber() -> Dubber {
    Dubber(id: 7, name: "Многоголосая")
}

private func makeSource() -> VideoSource {
    VideoSource(id: 2, type: makeDubber(), name: "Kodik")
}

private func makeEpisode(position: Int = 3) -> Episode {
    Episode(releaseId: 20817, sourceId: 2, position: position, name: "Серия \(position)")
}

/// Runs the real completion path: a `.movpkg` folder is handed to the manager
/// exactly like AVAssetDownloadTask hands it over, and the manager moves it
/// into the downloads directory.
@MainActor
private func completeDownload(
    _ manager: OfflineDownloadManager,
    _ transport: StubTransport,
    key: OfflineEpisodeKey,
    bytes: Int = 512
) throws {
    let incoming = FileManager.default.temporaryDirectory
        .appendingPathComponent("incoming-\(UUID().uuidString).movpkg", isDirectory: true)
    try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
    try Data(repeating: 0, count: bytes).write(to: incoming.appendingPathComponent("seg0.ts"))
    transport.onFinish?(key, incoming)
}

@MainActor
@Suite("Download queue")
struct OfflineDownloadManagerTests {
    @Test("An accepted episode starts downloading with the resolved stream")
    func enqueueStarts() async {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )

        let message = await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )

        #expect(message == nil)
        #expect(manager.records.count == 1)
        #expect(manager.records[0].state == .downloading)
        #expect(transport.started.count == 1)
        #expect(transport.started[0].url.absoluteString == "https://kodik.example/720.m3u8")
        #expect(transport.started[0].title == "Серия 3")
    }

    @Test("A restricted account gets the server's reason and no row")
    func restrictedAccount() async {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(failure: .restrictedAccount),
            directory: directory,
            transport: StubTransport()
        )

        let message = await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )

        #expect(message != nil)
        #expect(message?.contains("аккаунт") == true)
        #expect(manager.records.isEmpty)
        #expect(manager.lastError != nil)
    }

    @Test("A source that only serves MP4 is reported, not silently skipped")
    func progressiveOnly() async {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(failure: .progressiveNotSupported),
            directory: directory,
            transport: StubTransport()
        )

        let message = await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )

        #expect(message?.contains("MP4") == true)
        #expect(manager.records.isEmpty)
    }

    @Test("Finishing moves the package, records its size and clears the queue")
    func finish() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)

        transport.onProgress?(key, 0.5)
        #expect(manager.records[0].progress == 0.5)
        try completeDownload(manager, transport, key: key)

        let record = try #require(manager.record(for: key))
        #expect(record.state == .completed)
        #expect(record.progress == 1)
        #expect(record.bytes == 512)
        #expect(record.fileName == "20817-2-3.movpkg")
        #expect(manager.localURL(for: key) != nil)
    }

    @Test("A transport failure marks the row failed and keeps the reason")
    func transportFailure() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)

        transport.onFailure?(key, "Сеть пропала")
        #expect(manager.records[0].state == .failed)
        #expect(manager.records[0].error == "Сеть пропала")

        manager.retry(key)
        #expect(manager.records[0].state == .downloading)
        #expect(manager.records[0].error == nil)
    }

    @Test("Deleting removes the file and the row")
    func delete() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)
        try completeDownload(manager, transport, key: key)
        let file = directory.appendingPathComponent("\(key.id).movpkg")
        #expect(FileManager.default.fileExists(atPath: file.path))

        manager.delete(key)

        #expect(manager.records.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("The queue starts the next episode after the first finishes")
    func sequentialQueue() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode(position: 3)
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode(position: 4)
        )

        #expect(transport.started.count == 1)
        #expect(manager.records.first { $0.key.position == 4 }?.state == .queued)

        let key = try #require(manager.records.first { $0.key.position == 3 }?.key)
        try completeDownload(manager, transport, key: key)

        #expect(transport.started.count == 2)
        #expect(manager.records.first { $0.key.position == 4 }?.state == .downloading)
    }
}

@MainActor
@Suite("Offline playback")
struct OfflinePlaybackTests {
    @Test("Downloaded episodes rebuild the player's dubber, source and episode lists")
    func synthesizedLists() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)
        try completeDownload(manager, transport, key: key)

        #expect(manager.dubbers(releaseId: 20817).map(\.id) == [7])
        #expect(manager.sources(releaseId: 20817, typeId: 7).map(\.id) == [2])
        #expect(manager.episodes(releaseId: 20817, typeId: 7, sourceId: 2).map(\.position) == [3])
        let stream = manager.stream(releaseId: 20817, sourceId: 2, position: 3)
        #expect(stream?.quality == "Офлайн")
        #expect(stream?.url.isFileURL == true)
    }

    @Test("A local file wins even when the network resolver would answer")
    func localStreamWins() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)
        try completeDownload(manager, transport, key: key)

        let resolver = OfflineAwarePlaybackResolver(base: FailingPlaybackResolver(), offline: manager)
        let set = try await resolver.streams(
            releaseId: 20817,
            source: makeSource(),
            episode: makeEpisode()
        )

        #expect(set.direct.count == 1)
        #expect(set.direct[0].url.isFileURL)
        #expect(set.webURL == nil)
    }

    @Test("Without a downloaded copy the network resolver is used")
    func fallsBackToNetwork() async {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: StubTransport()
        )

        let resolver = OfflineAwarePlaybackResolver(base: FailingPlaybackResolver(), offline: manager)
        do {
            _ = try await resolver.streams(
                releaseId: 20817,
                source: makeSource(),
                episode: makeEpisode()
            )
            Issue.record("expected the network failure to surface")
        } catch is URLError {
            // Expected: nothing is downloaded, so the real resolver decides.
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test("A downloaded release answers the whole list offline")
    func listsFallBackOffline() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transport = StubTransport()
        let manager = OfflineDownloadManager(
            resolver: StubDownloadResolver(),
            directory: directory,
            transport: transport
        )
        await manager.enqueue(
            release: makeRelease(),
            dubber: makeDubber(),
            source: makeSource(),
            episode: makeEpisode()
        )
        let key = try #require(manager.records.first?.key)
        try completeDownload(manager, transport, key: key)

        let resolver = OfflineAwarePlaybackResolver(base: FailingPlaybackResolver(), offline: manager)
        let dubbers = try await resolver.dubbers(releaseId: 20817)
        #expect(dubbers.map(\.name) == ["Многоголосая"])
        let sources = try await resolver.sources(releaseId: 20817, typeId: 7)
        #expect(sources.map(\.name) == ["Kodik"])
    }
}

/// Every network call fails, the way a phone does in a tunnel.
private struct FailingPlaybackResolver: PlaybackResolving {
    func dubbers(releaseId: Int) async throws -> [Dubber] {
        throw URLError(.notConnectedToInternet)
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        throw URLError(.notConnectedToInternet)
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        throw URLError(.notConnectedToInternet)
    }

    func streams(
        releaseId: Int,
        source: VideoSource,
        episode: Episode
    ) async throws -> PlaybackStreamSet {
        throw URLError(.notConnectedToInternet)
    }
}
