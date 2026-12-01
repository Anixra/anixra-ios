import Foundation

enum BookmarkStatus: Int, CaseIterable, Identifiable, Codable, Sendable {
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

struct BookmarkRecord: Codable, Sendable, Identifiable {
    var id: Int { release.id }
    var release: AnimeRelease
    var status: BookmarkStatus
    var updatedAt: Date
}

struct WatchRecord: Codable, Sendable, Identifiable {
    var id: String { "\(release.id)/\(episode.sourceId)/\(episode.position)" }
    var release: AnimeRelease
    var episode: Episode
    var position: Double
    var duration: Double
    var updatedAt: Date
}

@Observable
@MainActor
final class LocalLibraryStore {
    private(set) var bookmarks: [BookmarkRecord] = []
    private(set) var history: [WatchRecord] = []
    private var positions: [String: Double] = [:]

    private let defaults: UserDefaults
    private let bookmarksKey = "local.bookmarks.v1"
    private let historyKey = "local.history.v1"
    private let positionsKey = "local.positions.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: bookmarksKey) {
            bookmarks = (try? JSONDecoder().decode([BookmarkRecord].self, from: data)) ?? []
        }
        if let data = defaults.data(forKey: historyKey) {
            history = (try? JSONDecoder().decode([WatchRecord].self, from: data)) ?? []
        }
        positions = (defaults.dictionary(forKey: positionsKey) as? [String: Double]) ?? [:]
        sort()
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

    func position(releaseId: Int, sourceId: Int, episode: Int) -> Double {
        positions["\(releaseId)/\(sourceId)/\(episode)"] ?? 0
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
        let key = "\(release.id)/\(episode.sourceId)/\(episode.position)"
        positions[key] = max(0, seconds)
        history.removeAll { $0.id == "\(release.id)/\(episode.sourceId)/\(episode.position)" }
        history.append(WatchRecord(
            release: release,
            episode: episode,
            position: max(0, seconds),
            duration: max(0, duration),
            updatedAt: Date()
        ))
        sort()
        if history.count > 200 { history = Array(history.prefix(200)) }
        defaults.set(positions, forKey: positionsKey)
        persistHistory()
    }

    func clearHistory() {
        history = []
        positions = [:]
        defaults.removeObject(forKey: positionsKey)
        persistHistory()
    }

    private func sort() {
        bookmarks.sort { $0.updatedAt > $1.updatedAt }
        history.sort { $0.updatedAt > $1.updatedAt }
    }

    private func persistBookmarks() {
        defaults.set(try? JSONEncoder().encode(bookmarks), forKey: bookmarksKey)
    }

    private func persistHistory() {
        defaults.set(try? JSONEncoder().encode(history), forKey: historyKey)
    }
}
