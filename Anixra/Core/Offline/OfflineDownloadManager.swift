import Foundation
import Observation

/// Offline episodes: the queue (one active download at a time), the on-disk
/// index and the state the downloads screen renders.
///
/// It also answers the offline half of playback: a downloaded release opens in
/// the same player with no API call at all.
@Observable
@MainActor
final class OfflineDownloadManager: OfflineLibraryReading {
    struct BatchEnqueueResult: Sendable, Equatable {
        var enqueued: Int = 0
        var skippedExisting: Int = 0
        var failed: Int = 0
        var firstError: String?
    }

    private(set) var records: [OfflineDownloadRecord] = []
    private(set) var serverWatchedKeys: Set<OfflineEpisodeKey> = []
    /// The last reason a download could not start, for an alert. Set only by
    /// an explicit user action, never by a background refresh.
    private(set) var lastError: String?

    private let directory: URL
    private let index: OfflineDownloadIndex
    private let resolver: any OfflineDownloadResolving
    private let transport: any OfflineDownloadTransport

    @ObservationIgnored private var activeKey: OfflineEpisodeKey?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    /// Streams resolved while enqueueing, so the first download does not ask
    /// the server twice for the same episode.
    @ObservationIgnored private var preparedStreams: [String: VideoStream] = [:]

    init(
        resolver: any OfflineDownloadResolving,
        directory: URL? = nil,
        transport: (any OfflineDownloadTransport)? = nil
    ) {
        self.resolver = resolver
        self.transport = transport ?? AssetDownloadTransport()
        let base = directory ?? Self.defaultDirectory()
        self.directory = base
        self.index = OfflineDownloadIndex(directory: base)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.transport.onProgress = { [weak self] key, value in self?.progress(key, value: value) }
        self.transport.onFinish = { [weak self] key, location in self?.finish(key: key, location: location) }
        self.transport.onFailure = { [weak self] key, message in self?.transportFailed(key: key, message: message) }
        restore()
    }

    // MARK: - Queries

    func record(for key: OfflineEpisodeKey) -> OfflineDownloadRecord? {
        records.first { $0.key == key }
    }

    var totalBytes: Int64 {
        records.reduce(0) { $0 + $1.bytes }
    }

    var completedCount: Int {
        records.filter { $0.state == .completed }.count
    }

    func localURL(for key: OfflineEpisodeKey) -> URL? {
        guard let record = record(for: key),
              record.state == .completed,
              let fileName = record.fileName else { return nil }
        let url = directory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func clearError() {
        lastError = nil
    }

    func isServerWatched(_ key: OfflineEpisodeKey) -> Bool {
        serverWatchedKeys.contains(key)
    }

    func applyWatchedResponse(_ response: EpisodeWatchedResponse) {
        var updated: Set<OfflineEpisodeKey> = []
        for source in response.sources {
            for position in source.positions {
                updated.insert(OfflineEpisodeKey(
                    releaseId: source.releaseId,
                    sourceId: source.sourceId,
                    position: position
                ))
            }
        }
        serverWatchedKeys = updated
        persistWatched()
    }

    func syncWatchedPositions(using api: AnixartAPIClient) async {
        let releaseIDs = Array(Set(records.map(\.key.releaseId)))
        guard !releaseIDs.isEmpty else {
            serverWatchedKeys = []
            persistWatched()
            return
        }
        guard let response = try? await api.watchedEpisodes(releaseIDs: releaseIDs) else { return }
        applyWatchedResponse(response)
    }

    // MARK: - Enqueue

    /// Resolves the stream and adds the episode to the queue. Returns the
    /// message to show when the server or the provider refused, nil when the
    /// download was accepted.
    @discardableResult
    func enqueue(
        release: AnimeRelease,
        dubber: Dubber,
        source: VideoSource,
        episode: Episode
    ) async -> String? {
        let key = OfflineEpisodeKey(
            releaseId: release.id,
            sourceId: source.id,
            position: episode.position
        )
        if let existing = record(for: key) {
            switch existing.state {
            case .queued, .downloading, .completed:
                return nil
            case .failed:
                removeRecord(key)
            }
        }

        do {
            let stream = try await resolver.downloadableStream(
                releaseId: key.releaseId,
                sourceId: key.sourceId,
                position: key.position
            )
            let record = OfflineDownloadRecord(
                key: key,
                releaseTitle: release.title,
                releaseImage: release.image,
                episodeName: episode.name,
                dubberID: dubber.id,
                dubberName: dubber.name,
                sourceName: source.name,
                kind: stream.kind,
                state: .queued,
                progress: 0,
                bytes: 0,
                createdAt: Date(),
                fileName: nil,
                error: nil
            )
            records.append(record)
            preparedStreams[key.id] = stream
            persist()
            pump()
            return nil
        } catch {
            let message = Self.message(for: error)
            lastError = message
            return message
        }
    }

    func enqueueBatch(
        release: AnimeRelease,
        dubber: Dubber,
        source: VideoSource,
        episodes: [Episode]
    ) async -> BatchEnqueueResult {
        var result = BatchEnqueueResult()
        let ordered = episodes.sorted { $0.position < $1.position }
        for episode in ordered {
            let key = OfflineEpisodeKey(
                releaseId: release.id,
                sourceId: source.id,
                position: episode.position
            )
            if let existing = record(for: key) {
                switch existing.state {
                case .queued, .downloading, .completed:
                    result.skippedExisting += 1
                    continue
                case .failed:
                    removeRecord(key)
                }
            }
            do {
                let stream = try await resolver.downloadableStream(
                    releaseId: key.releaseId,
                    sourceId: key.sourceId,
                    position: key.position
                )
                let record = OfflineDownloadRecord(
                    key: key,
                    releaseTitle: release.title,
                    releaseImage: release.image,
                    episodeName: episode.name,
                    dubberID: dubber.id,
                    dubberName: dubber.name,
                    sourceName: source.name,
                    kind: stream.kind,
                    state: .queued,
                    progress: 0,
                    bytes: 0,
                    createdAt: Date(),
                    fileName: nil,
                    error: nil
                )
                records.append(record)
                preparedStreams[key.id] = stream
                result.enqueued += 1
            } catch {
                result.failed += 1
                let msg = Self.message(for: error)
                if result.firstError == nil {
                    result.firstError = msg
                }
                if Self.shouldAbortBatch(on: error) {
                    break
                }
            }
        }
        if result.enqueued > 0 {
            persist()
            pump()
        } else if let firstError = result.firstError, result.failed > 0 {
            lastError = firstError
        }
        return result
    }

    private static func shouldAbortBatch(on error: Error) -> Bool {
        if let err = error as? OfflineDownloadError {
            switch err {
            case .restrictedAccount, .restrictedSource, .needsSignIn:
                return true
            case .unavailable, .progressiveNotSupported, .noStreams:
                return false
            }
        }
        if let err = error as? AnixartError {
            switch err {
            case .api(401), .api(403), .httpStatus(401), .httpStatus(403):
                return true
            default:
                return false
            }
        }
        return false
    }

    func retry(_ key: OfflineEpisodeKey) {
        guard let record = record(for: key), record.state == .failed else { return }
        update(key) {
            $0.state = .queued
            $0.progress = 0
            $0.error = nil
        }
        persist()
        pump()
    }

    func cancel(_ key: OfflineEpisodeKey) {
        transport.cancel(key: key)
        if activeKey == key {
            startTask?.cancel()
            startTask = nil
            activeKey = nil
        }
        update(key) {
            $0.state = .failed
            $0.progress = 0
            $0.error = "Загрузка отменена."
        }
        persist()
        pump()
    }

    func delete(_ key: OfflineEpisodeKey) {
        transport.cancel(key: key)
        if activeKey == key {
            startTask?.cancel()
            startTask = nil
            activeKey = nil
        }
        if let fileName = record(for: key)?.fileName {
            let url = directory.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: url)
        }
        removeRecord(key)
        persist()
        pump()
    }

    // MARK: - Queue

    private func pump() {
        guard activeKey == nil, startTask == nil else { return }
        guard let next = records.first(where: { $0.state == .queued }) else { return }
        let key = next.key

        if let stream = preparedStreams.removeValue(forKey: key.id) {
            beginDownload(key: key, stream: stream)
            return
        }

        activeKey = key
        update(key) {
            $0.state = .downloading
            $0.progress = 0
            $0.error = nil
        }
        let resolver = self.resolver
        startTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.activeKey == key {
                    self.startTask = nil
                }
            }
            do {
                let stream = try await resolver.downloadableStream(
                    releaseId: key.releaseId,
                    sourceId: key.sourceId,
                    position: key.position
                )
                guard !Task.isCancelled, let self, self.activeKey == key else { return }
                self.startTask = nil
                self.beginDownload(key: key, stream: stream)
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.activeKey == key else { return }
                self.startTask = nil
                self.fail(key, message: Self.message(for: error))
                self.activeKey = nil
                self.pump()
            }
        }
    }

    private func beginDownload(key: OfflineEpisodeKey, stream: VideoStream) {
        activeKey = key
        update(key) {
            $0.state = .downloading
            $0.progress = 0
            $0.error = nil
        }
        persist()
        let title = record(for: key)?.episodeName ?? "Серия \(key.position)"
        transport.start(key: key, url: stream.url, headers: stream.headers, title: title)
    }

    private func progress(_ key: OfflineEpisodeKey, value: Double) {
        guard activeKey == key else { return }
        update(key) {
            $0.progress = OfflineDownloadRecord.clamped(value)
        }
    }

    private func finish(key: OfflineEpisodeKey, location: URL) {
        let fileName = "\(key.id).movpkg"
        let destination = directory.appendingPathComponent(fileName)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            let size = Self.size(of: destination)
            update(key) {
                $0.state = .completed
                $0.progress = 1
                $0.bytes = size
                $0.fileName = fileName
                $0.error = nil
            }
        } catch {
            fail(key, message: "Не удалось сохранить загрузку: \(error.localizedDescription)")
        }
        persist()
        activeKey = nil
        pump()
    }

    private func transportFailed(key: OfflineEpisodeKey, message: String) {
        fail(key, message: message)
        if activeKey == key {
            activeKey = nil
        }
        pump()
    }

    // MARK: - Offline playback

    func dubbers(releaseId: Int) -> [Dubber] {
        var seen: Set<Int> = []
        let downloaded = completed(releaseId: releaseId)
        return downloaded.compactMap { record in
            guard seen.insert(record.dubberID).inserted else { return nil }
            let count = downloaded.filter { $0.dubberID == record.dubberID }.count
            return Dubber(id: record.dubberID, name: record.dubberName, episodesCount: count)
        }
    }

    func sources(releaseId: Int, typeId: Int) -> [VideoSource] {
        var seen: Set<Int> = []
        let downloaded = completed(releaseId: releaseId)
        return downloaded.compactMap { record in
            guard record.dubberID == typeId, seen.insert(record.key.sourceId).inserted else { return nil }
            let count = downloaded.filter { $0.key.sourceId == record.key.sourceId }.count
            return VideoSource(
                id: record.key.sourceId,
                type: Dubber(id: record.dubberID, name: record.dubberName),
                name: record.sourceName,
                episodesCount: count
            )
        }
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) -> [Episode] {
        completed(releaseId: releaseId)
            .filter { $0.key.sourceId == sourceId && $0.dubberID == typeId }
            .sorted { $0.key.position < $1.key.position }
            .map {
                Episode(
                    releaseId: releaseId,
                    sourceId: sourceId,
                    position: $0.key.position,
                    name: $0.episodeName
                )
            }
    }

    func stream(releaseId: Int, sourceId: Int, position: Int) -> VideoStream? {
        let key = OfflineEpisodeKey(releaseId: releaseId, sourceId: sourceId, position: position)
        guard let url = localURL(for: key), let record = record(for: key) else { return nil }
        return VideoStream(
            quality: "Офлайн",
            url: url,
            headers: [:],
            kind: record.kind,
            opening: nil,
            ending: nil
        )
    }

    private func completed(releaseId: Int) -> [OfflineDownloadRecord] {
        records.filter { $0.key.releaseId == releaseId && $0.state == .completed }
    }

    // MARK: - Persistence

    private func restore() {
        let saved = index.load()
        let reconciled = OfflineDownloadIndex.reconciled(saved) { [directory] name in
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
        }
        records = reconciled
        if reconciled != saved {
            persist()
        }
        restoreWatched()
    }

    private func persist() {
        try? index.save(records)
    }

    private var watchedURL: URL {
        directory.appendingPathComponent("watched.json")
    }

    private func restoreWatched() {
        guard let data = try? Data(contentsOf: watchedURL),
              let decoded = try? JSONDecoder().decode([OfflineEpisodeKey].self, from: data) else { return }
        serverWatchedKeys = Set(decoded)
    }

    private func persistWatched() {
        guard let data = try? JSONEncoder().encode(Array(serverWatchedKeys)) else { return }
        try? data.write(to: watchedURL, options: [.atomic])
    }

    private func update(_ key: OfflineEpisodeKey, _ body: (inout OfflineDownloadRecord) -> Void) {
        guard let position = records.firstIndex(where: { $0.key == key }) else { return }
        body(&records[position])
    }

    private func removeRecord(_ key: OfflineEpisodeKey) {
        records.removeAll { $0.key == key }
        preparedStreams.removeValue(forKey: key.id)
    }

    private func fail(_ key: OfflineEpisodeKey, message: String) {
        update(key) {
            $0.state = .failed
            $0.progress = 0
            $0.error = message
        }
        persist()
    }

    // MARK: - Helpers

    private static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("AnixraDownloads", isDirectory: true)
    }

    private static func size(of url: URL) -> Int64 {
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }
        guard isDirectory.boolValue else {
            let attributes = try? manager.attributesOfItem(atPath: url.path)
            return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
        guard let enumerator = manager.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let item as URL in enumerator {
            let values = try? item.resourceValues(forKeys: [.fileSizeKey])
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }

    private static func message(for error: Error) -> String {
        if let error = error as? OfflineDownloadError {
            return error.errorDescription ?? "Загрузка недоступна."
        }
        if let error = error as? AnixartError, case .api(401) = error {
            return OfflineDownloadError.needsSignIn.errorDescription ?? "Нужен вход."
        }
        return descriptiveMessage(for: error)
    }
}
