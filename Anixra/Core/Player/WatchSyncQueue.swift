import Foundation

enum WatchSyncOperationKind: String, Codable, Sendable {
    case addHistory
    case watchEpisode
    case unwatchEpisode
    case watchAll
    case unwatchAll
}

struct WatchSyncOperation: Codable, Sendable, Equatable, Identifiable {
    var id: UUID = UUID()
    var kind: WatchSyncOperationKind
    var releaseID: Int
    var sourceID: Int
    var position: Int
    var attempts: Int = 0
}

/// Persistent retry queue for watch marks and playback history, matching
/// Android's `WatchSync` offline sync queue (exponential backoff 15s -> 60s;
/// drops items cleanly on 401/403).
actor WatchSyncQueue {
    private let api: AnixartAPIClient
    private let storageKey: String
    private var operations: [WatchSyncOperation] = []
    private var isFlushing = false
    private var retryTask: Task<Void, Never>?

    init(api: AnixartAPIClient, storageKey: String = "playback.watchSyncQueue.v1") {
        self.api = api
        self.storageKey = storageKey
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([WatchSyncOperation].self, from: data) {
            self.operations = decoded
        }
    }

    func pendingCount() -> Int {
        operations.count
    }

    func clear() {
        retryTask?.cancel()
        retryTask = nil
        operations.removeAll()
        persist()
    }

    func enqueue(
        kind: WatchSyncOperationKind,
        releaseID: Int,
        sourceID: Int,
        position: Int = 0
    ) {
        // Supersede older opposite watch/unwatch marks on the same target.
        operations.removeAll { existing in
            existing.releaseID == releaseID
                && existing.sourceID == sourceID
                && existing.position == position
                && Self.conflicts(existing.kind, kind)
        }
        operations.append(WatchSyncOperation(
            kind: kind,
            releaseID: releaseID,
            sourceID: sourceID,
            position: position
        ))
        persist()
        Task { await flushIfNeeded() }
    }

    func flushIfNeeded() async {
        guard !isFlushing, !operations.isEmpty else { return }
        // Set `isFlushing` before the first suspension point (`await api.hasToken()`)
        // so concurrent callers cannot both enter the drain loop (actor reentrancy).
        isFlushing = true
        defer { isFlushing = false }
        guard await api.hasToken() else { return }

        while let op = operations.first {
            do {
                try await perform(op)
                removeOperation(id: op.id)
            } catch is CancellationError {
                return
            } catch let error as AnixartError {
                switch error {
                case .httpStatus(401), .httpStatus(403), .api(code: 401), .api(code: 403):
                    // Auth revoked/forbidden — drop entry instead of spinning forever.
                    removeOperation(id: op.id)
                    continue
                default:
                    scheduleBackoffRetry(forID: op.id)
                    return
                }
            } catch {
                scheduleBackoffRetry(forID: op.id)
                return
            }
        }
    }

    private func removeOperation(id: UUID) {
        if let index = operations.firstIndex(where: { $0.id == id }) {
            operations.remove(at: index)
            persist()
        }
    }

    private func scheduleBackoffRetry(forID id: UUID) {
        guard let index = operations.firstIndex(where: { $0.id == id }) else { return }
        operations[index].attempts += 1
        let attempts = operations[index].attempts
        if attempts >= 4 {
            operations.remove(at: index)
            persist()
            return
        }
        persist()
        let delaySeconds = attempts == 1 ? 15 : 60
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delaySeconds))
            guard !Task.isCancelled else { return }
            await self?.flushIfNeeded()
        }
    }

    private func perform(_ op: WatchSyncOperation) async throws {
        switch op.kind {
        case .addHistory:
            _ = try await api.addHistory(releaseId: op.releaseID, sourceId: op.sourceID, position: op.position)
        case .watchEpisode:
            _ = try await api.watchEpisode(releaseId: op.releaseID, sourceId: op.sourceID, position: op.position)
        case .unwatchEpisode:
            _ = try await api.unwatchEpisode(releaseId: op.releaseID, sourceId: op.sourceID, position: op.position)
        case .watchAll:
            _ = try await api.watchAllEpisodes(releaseId: op.releaseID, sourceId: op.sourceID)
        case .unwatchAll:
            _ = try await api.unwatchAllEpisodes(releaseId: op.releaseID, sourceId: op.sourceID)
        }
    }

    private func persist() {
        if operations.isEmpty {
            UserDefaults.standard.removeObject(forKey: storageKey)
        } else if let encoded = try? JSONEncoder().encode(operations) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    private static func conflicts(_ a: WatchSyncOperationKind, _ b: WatchSyncOperationKind) -> Bool {
        if a == b { return true }
        switch (a, b) {
        case (.watchEpisode, .unwatchEpisode), (.unwatchEpisode, .watchEpisode),
             (.watchAll, .unwatchAll), (.unwatchAll, .watchAll):
            return true
        default:
            return false
        }
    }
}
