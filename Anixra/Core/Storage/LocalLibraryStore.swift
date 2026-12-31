import Foundation

enum BookmarkStatus: Int, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case watching = 1
    case planned = 2
    case completed = 3
    case postponed = 4
    case dropped = 5

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .watching: "Смотрю"
        case .planned: "В планах"
        case .completed: "Просмотрено"
        case .postponed: "Отложено"
        case .dropped: "Брошено"
        }
    }
}

enum LibraryListSection: String, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case favorites
    case watching
    case planned
    case completed
    case postponed
    case dropped

    static let defaultOrder: [LibraryListSection] = [
        .favorites, .watching, .planned, .completed, .postponed, .dropped,
    ]

    var id: String { rawValue }

    var bookmarkStatus: BookmarkStatus? {
        switch self {
        case .favorites: nil
        case .watching: .watching
        case .planned: .planned
        case .completed: .completed
        case .postponed: .postponed
        case .dropped: .dropped
        }
    }

    var title: String {
        if let bookmarkStatus { return bookmarkStatus.title }
        return "Избранное"
    }

    static func normalized(_ raw: [LibraryListSection]) -> [LibraryListSection] {
        var seen = Set<LibraryListSection>()
        var result: [LibraryListSection] = []
        for item in raw where seen.insert(item).inserted {
            result.append(item)
        }
        for fallback in defaultOrder where seen.insert(fallback).inserted {
            result.append(fallback)
        }
        return result
    }
}

struct BookmarkRecord: Codable, Sendable, Identifiable, Equatable {
    var id: Int { release.id }
    var release: AnimeRelease
    var status: BookmarkStatus
    var updatedAt: Date
}

struct EpisodeProgressKey: Codable, Hashable, Sendable {
    let releaseID: Int
    let episodePosition: Int
}

struct WatchRecord: Codable, Sendable, Identifiable {
    var key: EpisodeProgressKey {
        EpisodeProgressKey(releaseID: release.id, episodePosition: episode.position)
    }
    var id: String { "\(release.id)/\(episode.position)" }
    var release: AnimeRelease
    var episode: Episode
    var position: Double
    var duration: Double
    var updatedAt: Date

    var isCompleted: Bool {
        duration > 0 && position.isFinite && duration.isFinite && position / duration >= 0.9
    }
    var progressFraction: Double? {
        guard duration > 0, duration.isFinite, position.isFinite else { return nil }
        return min(1, max(0, position / duration))
    }
}

/// What the library occupies in `UserDefaults`, measured from the payloads the
/// store writes. Plain values, so the numbers can be tested without SwiftUI.
struct LibraryFootprint: Equatable, Sendable {
    var bookmarksCount = 0
    var historyCount = 0
    var bookmarksBytes = 0
    var historyBytes = 0

    var totalBytes: Int { bookmarksBytes + historyBytes }
}

@Observable
@MainActor
final class LocalLibraryStore {
    private(set) var bookmarks: [BookmarkRecord] = []
    private(set) var history: [WatchRecord] = []
    private(set) var hiddenContinueReleaseIDs: Set<Int> = []
    private(set) var listSections: [LibraryListSection] = LibraryListSection.defaultOrder
    private var positions: [String: Double] = [:]

    private let defaults: UserDefaults
    private let bookmarksKey = "local.bookmarks.v1"
    private let historyKey = "local.history.v1"
    private let positionsKey = "local.positions.v1"
    private let hiddenContinueKey = "local.continue.hidden.v1"
    private let listSectionsKey = "local.listSections.v1"
    @ObservationIgnored private var historyPersistTask: Task<Void, Never>?
    @ObservationIgnored private var lastHistoryPersistAt: Date = .distantPast

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: bookmarksKey) {
            bookmarks = (try? JSONDecoder().decode([BookmarkRecord].self, from: data)) ?? []
        }
        if let data = defaults.data(forKey: historyKey) {
            history = (try? JSONDecoder().decode([WatchRecord].self, from: data)) ?? []
        }
        if let rawStrings = defaults.stringArray(forKey: listSectionsKey) {
            let parsed = rawStrings.compactMap(LibraryListSection.init(rawValue:))
            listSections = LibraryListSection.normalized(parsed)
        } else {
            listSections = LibraryListSection.defaultOrder
        }
        positions = (defaults.dictionary(forKey: positionsKey) as? [String: Double]) ?? [:]
        hiddenContinueReleaseIDs = Set(defaults.array(forKey: hiddenContinueKey) as? [Int] ?? [])
        migrateCanonicalHistory()
        sort()
    }

    func moveListSections(fromOffsets: IndexSet, toOffset: Int) {
        var updated = listSections
        let moving = fromOffsets.map { updated[$0] }
        for index in fromOffsets.sorted(by: >) {
            updated.remove(at: index)
        }
        let adjustedDestination = toOffset - fromOffsets.filter { $0 < toOffset }.count
        let bounded = min(max(0, adjustedDestination), updated.count)
        updated.insert(contentsOf: moving, at: bounded)
        listSections = LibraryListSection.normalized(updated)
        defaults.set(listSections.map(\.rawValue), forKey: listSectionsKey)
    }

    func resetListSectionsOrder() {
        listSections = LibraryListSection.defaultOrder
        defaults.removeObject(forKey: listSectionsKey)
    }

    /// v1 history/positions were keyed by source: the same episode watched
    /// from two sources produced two records. Group by the canonical
    /// (release, episode) key, keep the most recently updated valid record
    /// (not the largest seconds — the user may have rewound), back the raw
    /// v1 payloads up before any rewrite and leave the originals untouched
    /// if nothing needs merging. Idempotent: a second run finds no duplicates.
    private func migrateCanonicalHistory() {
        var byKey: [EpisodeProgressKey: WatchRecord] = [:]
        var order: [EpisodeProgressKey] = []
        for record in history {
            let cleaned = WatchRecord(
                release: record.release,
                episode: record.episode,
                position: record.position.isFinite ? max(0, record.position) : 0,
                duration: record.duration.isFinite ? max(0, record.duration) : 0,
                updatedAt: record.updatedAt
            )
            if let existing = byKey[cleaned.key] {
                if cleaned.updatedAt > existing.updatedAt { byKey[cleaned.key] = cleaned }
            } else {
                byKey[cleaned.key] = cleaned
                order.append(cleaned.key)
            }
        }
        let merged = order.compactMap { byKey[$0] }
        var canonicalPositions: [String: Double] = [:]
        for (key, value) in positions where value.isFinite {
            let parts = key.split(separator: "/")
            if parts.count == 3 {
                canonicalPositions["\(parts[0])/\(parts[2])"] = max(0, value)
            } else {
                canonicalPositions[key] = max(0, value)
            }
        }
        for record in merged {
            canonicalPositions["\(record.release.id)/\(record.episode.position)"] = record.position
        }
        guard merged.count != history.count || canonicalPositions != positions else { return }
        if defaults.data(forKey: "local.history.v1.backup") == nil,
           let data = defaults.data(forKey: historyKey) {
            defaults.set(data, forKey: "local.history.v1.backup")
        }
        if defaults.object(forKey: "local.positions.v1.backup") == nil {
            defaults.set(positions, forKey: "local.positions.v1.backup")
        }
        history = merged
        positions = canonicalPositions
        defaults.set(positions, forKey: positionsKey)
        persistHistory()
    }

    func status(for releaseId: Int) -> BookmarkStatus? {
        bookmarks.first(where: { $0.release.id == releaseId })?.status
    }

    func setBookmark(_ release: AnimeRelease, status: BookmarkStatus?) {
        bookmarks.removeAll { $0.release.id == release.id }
        if let status {
            bookmarks.append(BookmarkRecord(release: release, status: status, updatedAt: Date()))
        }
        sort()
        persistBookmarks()
    }

    func mergeRemote(_ releases: [AnimeRelease], status: BookmarkStatus) {
        for release in releases {
            guard !bookmarks.contains(where: { $0.release.id == release.id }) else { continue }
            bookmarks.append(BookmarkRecord(release: release, status: status, updatedAt: .distantPast))
        }
        sort()
        persistBookmarks()
    }

    /// Authoritative multi-device sync across all 5 bookmark lists:
    /// - updates existing records whose status changed remotely,
    /// - removes previously server-synced records (`.distantPast`) that were deleted remotely,
    /// - preserves locally created/modified records not yet present on the server,
    /// - adds new remote entries.
    func syncRemoteSnapshots(_ snapshots: [BookmarkStatus: [AnimeRelease]]) {
        var remoteByID: [Int: (release: AnimeRelease, status: BookmarkStatus)] = [:]
        for status in BookmarkStatus.allCases {
            for release in snapshots[status] ?? [] {
                remoteByID[release.id] = (release, status)
            }
        }

        var updated: [BookmarkRecord] = []
        updated.reserveCapacity(max(bookmarks.count, remoteByID.count))
        for record in bookmarks {
            if let remote = remoteByID.removeValue(forKey: record.release.id) {
                let timestamp = (record.status == remote.status) ? record.updatedAt : .distantPast
                updated.append(BookmarkRecord(
                    release: remote.release,
                    status: remote.status,
                    updatedAt: timestamp
                ))
            } else if record.updatedAt != .distantPast {
                // Keep offline/local changes that have not synced yet.
                updated.append(record)
            }
        }
        for (_, entry) in remoteByID {
            updated.append(BookmarkRecord(
                release: entry.release,
                status: entry.status,
                updatedAt: .distantPast
            ))
        }
        bookmarks = updated
        sort()
        persistBookmarks()
    }

    /// Merges server watch history (`GET history/0` or `release.lastViewEpisode`)
    /// into local `history` without discarding local playback seconds or deleting
    /// local records absent from page 0. Returns the number of changed entries.
    @discardableResult
    func syncRemoteHistory(_ releases: [AnimeRelease]) -> Int {
        var changes = 0
        var hiddenChanged = false

        for (index, release) in releases.enumerated() {
            guard var episode = release.lastViewEpisode else { continue }
            if episode.releaseId == 0 {
                episode.releaseId = release.id
            }
            if episode.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let fallbackName = release.lastViewEpisodeName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !fallbackName.isEmpty {
                episode.name = fallbackName
            }

            let remoteDate: Date
            if release.lastViewTimestamp > 0 {
                let seconds = release.lastViewTimestamp > 1_000_000_000_000
                    ? Double(release.lastViewTimestamp) / 1000.0
                    : Double(release.lastViewTimestamp)
                remoteDate = Date(timeIntervalSince1970: seconds)
            } else {
                remoteDate = Date(timeIntervalSince1970: Double(max(1, 1_000 - index)))
            }

            let key = EpisodeProgressKey(releaseID: release.id, episodePosition: episode.position)
            if let existingIndex = history.firstIndex(where: { $0.key == key }) {
                let existing = history[existingIndex]
                var mergedEpisode = episode
                mergedEpisode.isWatched = existing.episode.isWatched || episode.isWatched
                let mergedDate = max(existing.updatedAt, remoteDate)
                if existing.release != release
                    || existing.episode != mergedEpisode
                    || existing.updatedAt != mergedDate {
                    history[existingIndex] = WatchRecord(
                        release: release,
                        episode: mergedEpisode,
                        position: existing.position,
                        duration: existing.duration,
                        updatedAt: mergedDate
                    )
                    changes += 1
                }
                continue
            }

            let canonicalPosition = positions["\(release.id)/\(episode.position)"] ?? 0
            if let existingLatest = history
                .filter({ $0.release.id == release.id })
                .max(by: { $0.updatedAt < $1.updatedAt }) {
                guard remoteDate > existingLatest.updatedAt else { continue }
                if hiddenContinueReleaseIDs.remove(release.id) != nil {
                    hiddenChanged = true
                }
                history.append(WatchRecord(
                    release: release,
                    episode: episode,
                    position: canonicalPosition,
                    duration: 0,
                    updatedAt: remoteDate
                ))
                changes += 1
            } else {
                history.append(WatchRecord(
                    release: release,
                    episode: episode,
                    position: canonicalPosition,
                    duration: 0,
                    updatedAt: remoteDate
                ))
                changes += 1
            }
        }

        if hiddenChanged {
            defaults.set(Array(hiddenContinueReleaseIDs), forKey: hiddenContinueKey)
        }
        if changes > 0 {
            sort()
            persistHistory()
        }
        return changes
    }

    func position(releaseId: Int, sourceId: Int, episode: Int) -> Double {
        if let canonical = positions["\(releaseId)/\(episode)"] { return canonical }
        return positions["\(releaseId)/\(sourceId)/\(episode)"] ?? 0
    }

    /// Progress follows the episode, not the source: switching dubber or source
    /// must not lose the position already reached in this episode.
    func position(releaseId: Int, episode: Int) -> Double {
        if let exact = history.first(where: {
            $0.release.id == releaseId && $0.episode.position == episode
        }) {
            return exact.position
        }
        return 0
    }

    func saveProgress(release: AnimeRelease, episode: Episode, seconds: Double, duration: Double) {
        if hiddenContinueReleaseIDs.remove(release.id) != nil {
            defaults.set(Array(hiddenContinueReleaseIDs), forKey: hiddenContinueKey)
        }
        let safeSeconds = seconds.isFinite ? max(0, seconds) : 0
        let safeDuration = duration.isFinite ? max(0, duration) : 0
        positions["\(release.id)/\(episode.position)"] = safeSeconds
        // Canonical progress is per episode, not per source/dubber: switching
        // source must update the same record instead of creating a duplicate.
        // The server transport key (sourceId/position) stays inside `episode`.
        let key = EpisodeProgressKey(releaseID: release.id, episodePosition: episode.position)
        history.removeAll { $0.key == key }
        history.append(WatchRecord(
            release: release,
            episode: episode,
            position: safeSeconds,
            duration: safeDuration,
            updatedAt: Date()
        ))
        sort()
        defaults.set(positions, forKey: positionsKey)
        persistHistoryDebounced()
    }

    /// One entry per release for the Home continue rail: the most recently
    /// updated record of each release, newest first (`history` is already
    /// sorted by `updatedAt`). A completed episode is kept as the release's
    /// entry — whether a next episode exists is a server fact the store
    /// cannot invent, so the rail never fabricates one.
    var resumeEntries: [WatchRecord] {
        var seen: Set<Int> = []
        return history.filter { record in
            guard seen.insert(record.release.id).inserted else { return false }
            guard !hiddenContinueReleaseIDs.contains(record.release.id) else { return false }
            return !record.release.isDeleted && !record.release.isViewBlocked && !record.release.isPlayDisabled
        }
    }

    /// One row per release for the library history list: the most recently
    /// updated episode of each release. Unlike `resumeEntries` this keeps
    /// releases hidden from the Home rail — hiding is not deleting.
    var latestHistoryByRelease: [WatchRecord] {
        var seen: Set<Int> = []
        return history.filter { seen.insert($0.release.id).inserted }
    }

    /// Hides a release from the Home continue rail only. Progress and the
    /// history record stay intact; watching the release again unhides it.
    func hideFromContinue(releaseID: Int) {
        guard hiddenContinueReleaseIDs.insert(releaseID).inserted else { return }
        defaults.set(Array(hiddenContinueReleaseIDs), forKey: hiddenContinueKey)
    }

    func removeFromHistory(releaseID: Int) {
        history.removeAll { $0.release.id == releaseID }
        positions = positions.filter { key, _ in
            Int(key.split(separator: "/").first ?? "") != releaseID
        }
        defaults.set(positions, forKey: positionsKey)
        persistHistory()
    }

    func removeEpisodeProgress(releaseID: Int, episodePosition: Int) {
        let key = EpisodeProgressKey(releaseID: releaseID, episodePosition: episodePosition)
        history.removeAll { $0.key == key }
        positions.removeValue(forKey: "\(releaseID)/\(episodePosition)")
        defaults.set(positions, forKey: positionsKey)
        persistHistory()
    }

    func clearHistory() {
        history = []
        positions = [:]
        defaults.removeObject(forKey: positionsKey)
        persistHistory()
    }

    func clearBookmarks() {
        bookmarks = []
        persistBookmarks()
    }

    /// Merges a backup into the local list without losing anything the device
    /// already has: an unknown release is added, an existing one is replaced
    /// only by a strictly newer copy. A tie keeps the local record, so
    /// re-importing the same file changes nothing.
    @discardableResult
    func importBookmarks(_ incoming: [BookmarkRecord]) -> BookmarkImportResult {
        var result = BookmarkImportResult()
        for record in incoming {
            if let index = bookmarks.firstIndex(where: { $0.release.id == record.release.id }) {
                guard record.updatedAt > bookmarks[index].updatedAt else { continue }
                bookmarks[index] = record
                result.updated += 1
            } else {
                bookmarks.append(record)
                result.added += 1
            }
        }
        guard result.total > 0 else { return result }
        sort()
        persistBookmarks()
        return result
    }

    /// The bytes the store actually writes, measured from the encoded payloads
    /// instead of guessed from a row count. Settings shows these numbers and
    /// the clear buttons free exactly them.
    func footprint() -> LibraryFootprint {
        LibraryFootprint(
            bookmarksCount: bookmarks.count,
            historyCount: history.count,
            bookmarksBytes: bookmarks.isEmpty
                ? 0
                : (try? JSONEncoder().encode(bookmarks))?.count ?? 0,
            // Progress lives in a separate payload; the row promises the whole
            // history, so both count. An empty history stores nothing.
            historyBytes: history.isEmpty
                ? 0
                : ((try? JSONEncoder().encode(history))?.count ?? 0)
                    + ((try? JSONEncoder().encode(positions))?.count ?? 0)
        )
    }

    private func sort() {
        bookmarks.sort { $0.updatedAt > $1.updatedAt }
        history.sort { $0.updatedAt > $1.updatedAt }
    }

    private func persistBookmarks() {
        defaults.set(try? JSONEncoder().encode(bookmarks), forKey: bookmarksKey)
    }

    private func persistHistory() {
        historyPersistTask?.cancel()
        lastHistoryPersistAt = Date()
        defaults.set(try? JSONEncoder().encode(history), forKey: historyKey)
    }

    /// Throttles `UserDefaults` JSON encoding on playback progress ticks for
    /// `.standard`, while keeping synchronous persistence for isolated test suites.
    private func persistHistoryDebounced() {
        guard defaults === UserDefaults.standard else {
            persistHistory()
            return
        }
        let now = Date()
        if now.timeIntervalSince(lastHistoryPersistAt) >= 1.5 {
            lastHistoryPersistAt = now
            let snapshot = history
            historyPersistTask?.cancel()
            historyPersistTask = Task {
                let data = await Task.detached(priority: .utility) {
                    try? JSONEncoder().encode(snapshot)
                }.value
                guard !Task.isCancelled, let data else { return }
                defaults.set(data, forKey: historyKey)
            }
            return
        }
        historyPersistTask?.cancel()
        let snapshot = history
        historyPersistTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            let data = await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(snapshot)
            }.value
            guard !Task.isCancelled, let data else { return }
            lastHistoryPersistAt = Date()
            defaults.set(data, forKey: historyKey)
        }
    }
}
