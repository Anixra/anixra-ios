import Foundation

/// Wraps any `PlaybackResolving` with `EpisodeCatalogCache` and the user's
/// preferred episode sort direction so `ReleaseEpisodesSheet` and
/// `PlayerViewModel` share cached dubbers, sources, and episodes without
/// repeating API round-trips.
struct CachedPlaybackResolver: PlaybackResolving {
    private let api: AnixartAPIClient?
    private let base: any PlaybackResolving
    private let cache: EpisodeCatalogCache
    private let sortAscending: @MainActor @Sendable () -> Bool

    init(
        api: AnixartAPIClient? = nil,
        base: any PlaybackResolving,
        cache: EpisodeCatalogCache,
        sortAscending: @escaping @MainActor @Sendable () -> Bool = { true }
    ) {
        self.api = api
        self.base = base
        self.cache = cache
        self.sortAscending = sortAscending
    }

    func dubbers(releaseId: Int) async throws -> [Dubber] {
        if let cached = await cache.dubbers(for: releaseId) {
            return cached
        }
        let loaded = try await base.dubbers(releaseId: releaseId)
        await cache.storeDubbers(loaded, for: releaseId)
        return loaded
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        if let cached = await cache.sources(releaseID: releaseId, typeID: typeId) {
            return cached
        }
        let loaded = try await base.sources(releaseId: releaseId, typeId: typeId)
        await cache.storeSources(loaded, releaseID: releaseId, typeID: typeId)
        return loaded
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        let asc = await sortAscending()
        if let cached = await cache.episodes(
            releaseID: releaseId,
            typeID: typeId,
            sourceID: sourceId,
            sortAscending: asc
        ) {
            return cached
        }
        let loaded: [Episode]
        if let api {
            do {
                loaded = try await withTimeout(seconds: PlaybackResolver.requestTimeout) {
                    try await api.episodes(
                        releaseId: releaseId,
                        typeId: typeId,
                        sourceId: sourceId,
                        sort: asc ? 1 : 2
                    )
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                // Fall back to `base` (OfflineAwarePlaybackResolver) so downloaded
                // episodes stay playable when offline or when the API fails.
                loaded = try await base.episodes(releaseId: releaseId, typeId: typeId, sourceId: sourceId)
            }
        } else {
            loaded = try await base.episodes(releaseId: releaseId, typeId: typeId, sourceId: sourceId)
        }
        await cache.storeEpisodes(
            loaded,
            releaseID: releaseId,
            typeID: typeId,
            sourceID: sourceId,
            sortAscending: asc
        )
        return loaded
    }

    func streams(
        releaseId: Int,
        source: VideoSource,
        episode: Episode
    ) async throws -> PlaybackStreamSet {
        try await base.streams(releaseId: releaseId, source: source, episode: episode)
    }
}
