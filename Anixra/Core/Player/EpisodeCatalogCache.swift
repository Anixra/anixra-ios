import Foundation

/// Hand-off bundle passed from `ReleaseEpisodesSheet` to `PlayerViewModel` so
/// pressing an episode does not repeat the `dubbers -> sources -> episodes` API chain.
struct PreloadedPlaybackContext: Sendable {
    var dubbers: [Dubber]
    var selectedDubber: Dubber
    var sources: [VideoSource]
    var selectedSource: VideoSource
    var episodes: [Episode]
}

/// Short-lived in-memory cache of `dubbers`, `sources`, and `episodes` keyed by release.
/// Eliminates repetitive network lookups when reopening the episode sheet for the
/// same release while keeping fresh signed `episode/target` resolution per play.
@MainActor
final class EpisodeCatalogCache {
    private struct TimedValue<Value> {
        let value: Value
        let storedAt: Date
    }

    private let ttl: TimeInterval
    private let maxEntries: Int

    private var dubbersByRelease: [Int: TimedValue<[Dubber]>] = [:]
    private var sourcesByKey: [String: TimedValue<[VideoSource]>] = [:]
    private var episodesByKey: [String: TimedValue<[Episode]>] = [:]

    init(ttl: TimeInterval = 180, maxEntries: Int = 20) {
        self.ttl = ttl
        self.maxEntries = maxEntries
    }

    func dubbers(for releaseID: Int) -> [Dubber]? {
        guard let entry = dubbersByRelease[releaseID] else { return nil }
        guard Date().timeIntervalSince(entry.storedAt) < ttl else {
            dubbersByRelease.removeValue(forKey: releaseID)
            return nil
        }
        return entry.value
    }

    func storeDubbers(_ value: [Dubber], for releaseID: Int) {
        if dubbersByRelease.count >= maxEntries, dubbersByRelease[releaseID] == nil {
            if let oldestKey = dubbersByRelease.min(by: { $0.value.storedAt < $1.value.storedAt })?.key {
                dubbersByRelease.removeValue(forKey: oldestKey)
            }
        }
        dubbersByRelease[releaseID] = TimedValue(value: value, storedAt: Date())
    }

    func sources(releaseID: Int, typeID: Int) -> [VideoSource]? {
        let key = "\(releaseID):\(typeID)"
        guard let entry = sourcesByKey[key] else { return nil }
        guard Date().timeIntervalSince(entry.storedAt) < ttl else {
            sourcesByKey.removeValue(forKey: key)
            return nil
        }
        return entry.value
    }

    func storeSources(_ value: [VideoSource], releaseID: Int, typeID: Int) {
        let key = "\(releaseID):\(typeID)"
        if sourcesByKey.count >= maxEntries * 2, sourcesByKey[key] == nil {
            if let oldestKey = sourcesByKey.min(by: { $0.value.storedAt < $1.value.storedAt })?.key {
                sourcesByKey.removeValue(forKey: oldestKey)
            }
        }
        sourcesByKey[key] = TimedValue(value: value, storedAt: Date())
    }

    func episodes(releaseID: Int, typeID: Int, sourceID: Int, sortAscending: Bool) -> [Episode]? {
        let key = "\(releaseID):\(typeID):\(sourceID):\(sortAscending ? 1 : 2)"
        guard let entry = episodesByKey[key] else { return nil }
        guard Date().timeIntervalSince(entry.storedAt) < ttl else {
            episodesByKey.removeValue(forKey: key)
            return nil
        }
        return entry.value
    }

    func storeEpisodes(_ value: [Episode], releaseID: Int, typeID: Int, sourceID: Int, sortAscending: Bool) {
        let key = "\(releaseID):\(typeID):\(sourceID):\(sortAscending ? 1 : 2)"
        if episodesByKey.count >= maxEntries * 2, episodesByKey[key] == nil {
            if let oldestKey = episodesByKey.min(by: { $0.value.storedAt < $1.value.storedAt })?.key {
                episodesByKey.removeValue(forKey: oldestKey)
            }
        }
        episodesByKey[key] = TimedValue(value: value, storedAt: Date())
    }

    func markEpisodeWatched(releaseID: Int, sourceID: Int, position: Int, isWatched: Bool) {
        let prefix = "\(releaseID):"
        for (key, entry) in episodesByKey where key.hasPrefix(prefix) {
            var updated = entry.value
            var changed = false
            for idx in updated.indices where updated[idx].sourceId == sourceID && updated[idx].position == position {
                updated[idx].isWatched = isWatched
                changed = true
            }
            if changed {
                episodesByKey[key] = TimedValue(value: updated, storedAt: entry.storedAt)
            }
        }
    }

    func markAllWatched(releaseID: Int, sourceID: Int, isWatched: Bool) {
        let prefix = "\(releaseID):"
        for (key, entry) in episodesByKey where key.hasPrefix(prefix) {
            var updated = entry.value
            var changed = false
            for idx in updated.indices where updated[idx].sourceId == sourceID {
                updated[idx].isWatched = isWatched
                changed = true
            }
            if changed {
                episodesByKey[key] = TimedValue(value: updated, storedAt: entry.storedAt)
            }
        }
    }

    func invalidate(releaseID: Int) {
        dubbersByRelease.removeValue(forKey: releaseID)
        let prefix = "\(releaseID):"
        sourcesByKey = sourcesByKey.filter { !$0.key.hasPrefix(prefix) }
        episodesByKey = episodesByKey.filter { !$0.key.hasPrefix(prefix) }
    }
}
