import Foundation

/// What playback needs from the downloads index. The manager is the only live
/// implementation; tests can hand a plain snapshot.
@MainActor
protocol OfflineLibraryReading: AnyObject, Sendable {
    func dubbers(releaseId: Int) -> [Dubber]
    func sources(releaseId: Int, typeId: Int) -> [VideoSource]
    func episodes(releaseId: Int, typeId: Int, sourceId: Int) -> [Episode]
    func stream(releaseId: Int, sourceId: Int, position: Int) -> VideoStream?
}

/// Wraps the network resolver so a downloaded episode plays from disk.
///
/// Online behaviour is unchanged: the full dubber, source and episode lists
/// come from the API. Only when a list fails does playback fall back to what is
/// on disk, and a downloaded episode always plays its local file — the signed
/// remote URL would expire and would cost bandwidth the user already paid for.
struct OfflineAwarePlaybackResolver: PlaybackResolving {
    private let base: any PlaybackResolving
    private let offline: any OfflineLibraryReading

    init(base: any PlaybackResolving, offline: any OfflineLibraryReading) {
        self.base = base
        self.offline = offline
    }

    func dubbers(releaseId: Int) async throws -> [Dubber] {
        do {
            return try await base.dubbers(releaseId: releaseId)
        } catch {
            let local = await offline.dubbers(releaseId: releaseId)
            if local.isEmpty { throw error }
            return local
        }
    }

    func sources(releaseId: Int, typeId: Int) async throws -> [VideoSource] {
        do {
            return try await base.sources(releaseId: releaseId, typeId: typeId)
        } catch {
            let local = await offline.sources(releaseId: releaseId, typeId: typeId)
            if local.isEmpty { throw error }
            return local
        }
    }

    func episodes(releaseId: Int, typeId: Int, sourceId: Int) async throws -> [Episode] {
        do {
            return try await base.episodes(releaseId: releaseId, typeId: typeId, sourceId: sourceId)
        } catch {
            let local = await offline.episodes(
                releaseId: releaseId,
                typeId: typeId,
                sourceId: sourceId
            )
            if local.isEmpty { throw error }
            return local
        }
    }

    func streams(
        releaseId: Int,
        source: VideoSource,
        episode: Episode
    ) async throws -> PlaybackStreamSet {
        if let local = await offline.stream(
            releaseId: releaseId,
            sourceId: source.id,
            position: episode.position
        ) {
            return PlaybackStreamSet(direct: [local], webURL: nil, providerName: nil)
        }
        return try await base.streams(releaseId: releaseId, source: source, episode: episode)
    }
}
