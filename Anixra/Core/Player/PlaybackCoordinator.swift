import Foundation
import MediaPlayer
import Observation
import SwiftUI

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let release: AnimeRelease
    let preferredEpisode: Int?
    var preloaded: PreloadedPlaybackContext? = nil
}

/// Owns the active playback session outside the presented view, so Picture in
/// Picture can keep playing while the full-screen player is dismissed and can
/// restore the interface when the system asks for it.
@Observable
@MainActor
final class PlaybackCoordinator {
    var presentedRequest: PlaybackRequest?
    var externalPlatformsRelease: AnimeRelease?
    var usesSystemPlayer: Bool = false
    private(set) var viewModel: PlayerViewModel?

    let pictureInPicture = PictureInPictureManager()
    let preferences: PlaybackPreferences
    let episodeCache = EpisodeCatalogCache()
    let watchSync: WatchSyncQueue

    private let api: AnixartAPIClient
    private let library: LocalLibraryStore
    private let session: SessionStore
    private let offline: (any OfflineLibraryReading)?

    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var currentRequest: PlaybackRequest?
    @ObservationIgnored private var remoteTargets: [Any] = []

    init(
        api: AnixartAPIClient,
        library: LocalLibraryStore,
        session: SessionStore,
        preferences: PlaybackPreferences,
        offline: (any OfflineLibraryReading)? = nil
    ) {
        self.api = api
        self.library = library
        self.session = session
        self.preferences = preferences
        self.offline = offline
        self.watchSync = WatchSyncQueue(api: api)
        pictureInPicture.onRestoreInterface = { [weak self] in self?.restoreInterface() }
        pictureInPicture.onStopped = { [weak self] in self?.pictureInPictureStopped() }
        Task { await watchSync.flushIfNeeded() }
    }

    /// Opens the player immediately; preparation happens inside it.
    func present(
        release: AnimeRelease,
        preferredEpisode: Int? = nil,
        preloaded: PreloadedPlaybackContext? = nil
    ) {
        presentedRequest = PlaybackRequest(
            release: release,
            preferredEpisode: preferredEpisode,
            preloaded: preloaded
        )
    }

    func open(_ request: PlaybackRequest) {
        currentRequest = request
        usesSystemPlayer = preferences.playerEngine == .system
        if let viewModel, viewModel.release.id == request.release.id, viewModel.isSessionActive {
            // A live session (PiP keeps it alive after the cover closes) must
            // honour the episode the user just asked for instead of silently
            // returning and showing the old one.
            if let position = request.preferredEpisode,
               viewModel.selectedEpisode?.position != position,
               let episode = viewModel.episodes.first(where: { $0.position == position }) {
                viewModel.select(episode: episode)
            }
            return
        }

        teardown()
        let environment = ProcessInfo.processInfo.environment
        let panel = environment["ANIXRA_PLAYER_PANEL"].flatMap(PlayerPanel.init(rawValue:))
        let hidesControls = environment["ANIXRA_PLAYER_HIDE_CONTROLS"] == "1"
        let keepsControls = environment["ANIXRA_PLAYER_KEEP_CONTROLS"] == "1"

        let model = PlayerViewModel(
            release: request.release,
            resolver: makeEpisodesResolver(),
            library: library,
            preferences: preferences,
            api: api,
            initialPanel: panel,
            hidesControlsInitially: hidesControls,
            keepsControlsVisible: keepsControls
        )
        model.onRequestClose = { [weak self] in self?.closePlayer() }
        model.onOpenExternalPlatforms = { [weak self] in
            guard let self else { return }
            let target = request.release
            self.closePlayer { [weak self] in
                self?.externalPlatformsRelease = target
            }
        }
        model.onEpisodeStarted = { [weak self] release, episode in
            self?.markRemoteHistory(release: release, episode: episode)
        }
        model.onEpisodeWatched = { [weak self] release, episode in
            self?.markRemoteWatched(release: release, episode: episode)
        }
        model.onSnapshotUpdated = { [weak self] snapshot, release, episode in
            self?.updateNowPlayingInfo(snapshot: snapshot, release: release, episode: episode)
        }
        model.onAutoPictureInPictureChanged = { [weak self] value in
            self?.pictureInPicture.setCanStartAutomatically(value)
        }
        pictureInPicture.setCanStartAutomatically(preferences.autoPictureInPicture)
        installRemoteCommands()
        viewModel = model
        startTask = Task { @MainActor in
            await model.start(preferredEpisode: request.preferredEpisode, preloaded: request.preloaded)
        }
    }

    func closePlayer(onDismissed: (@MainActor () -> Void)? = nil) {
        let wasLandscape = OrientationController.shared.isLandscape
        OrientationController.shared.exitPlayer()
        if wasLandscape || onDismissed != nil {
            Task { @MainActor [weak self] in
                if wasLandscape {
                    // Wait until the scene finishes rotating back to portrait under
                    // the black player cover so the portrait-only app never lays out
                    // at landscape width during dismissal.
                    for _ in 0..<12 {
                        try? await Task.sleep(for: .milliseconds(40))
                        if !OrientationController.shared.isLandscape { break }
                    }
                }
                self?.presentedRequest = nil
                if let onDismissed {
                    // Give UIKit a beat to finish dismissing the fullScreenCover
                    // before presenting a follow-up sheet on top.
                    try? await Task.sleep(for: .milliseconds(120))
                    onDismissed()
                }
            }
        } else {
            presentedRequest = nil
        }
    }

    /// Shared resolver for both `ReleaseEpisodesSheet` and `PlayerViewModel`,
    /// backed by `episodeCache` and `OfflineAwarePlaybackResolver`.
    func makeEpisodesResolver() -> any PlaybackResolving {
        let networkOrOffline = makeResolver()
        return CachedPlaybackResolver(
            api: api,
            base: networkOrOffline,
            cache: episodeCache,
            sortAscending: { [weak preferences] in preferences?.episodeSortAscending ?? true }
        )
    }

    /// The live resolver: the API and extractor, plus the downloads index when
    /// the app has one, so a downloaded episode plays from disk.
    private func makeResolver() -> any PlaybackResolving {
        let base = PlaybackResolver(api: api)
        guard let offline else { return base }
        return OfflineAwarePlaybackResolver(base: base, offline: offline)
    }

    func playerViewDidDisappear() {
        OrientationController.shared.exitPlayer()
        if pictureInPicture.isActive { return }
        teardown()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        if phase == .active {
            Task { await watchSync.flushIfNeeded() }
            return
        }
        guard phase == .background else { return }
        // The five-second ticks are throttled on disk; leaving the app is a
        // forced save so a suspended or killed session loses nothing.
        viewModel?.saveProgressNow()
        guard preferences.autoPictureInPicture,
              viewModel?.snapshot.isPlaying == true else { return }
        pictureInPicture.start()
    }

    func teardown() {
        startTask?.cancel()
        startTask = nil
        clearRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        viewModel?.shutdown()
        viewModel = nil
        pictureInPicture.reset()
    }

    // MARK: - Settings

    /// Settings writes the same store the player reads. Speed is the one value
    /// that belongs to a live session (a PiP session can stay alive while the
    /// user is in Settings), so it is forwarded to the running `AVPlayer`
    /// instead of waiting for the next open. Everything else is a plain
    /// default: the player reads it when a session starts.
    func setRate(_ value: Double) {
        if let viewModel {
            viewModel.setRate(value)
        } else {
            preferences.setRate(value)
        }
    }

    func setAutoPlayNext(_ value: Bool) {
        preferences.setAutoPlayNext(value)
    }

    private func markRemoteHistory(release: AnimeRelease, episode: Episode) {
        guard session.isSignedIn else { return }
        let sync = watchSync
        Task {
            await sync.enqueue(
                kind: .addHistory,
                releaseID: release.id,
                sourceID: episode.sourceId,
                position: episode.position
            )
        }
    }

    private func markRemoteWatched(release: AnimeRelease, episode: Episode) {
        let cache = episodeCache
        cache.markEpisodeWatched(
            releaseID: release.id,
            sourceID: episode.sourceId,
            position: episode.position,
            isWatched: true
        )
        guard session.isSignedIn else { return }
        let sync = watchSync
        Task {
            await sync.enqueue(
                kind: .watchEpisode,
                releaseID: release.id,
                sourceID: episode.sourceId,
                position: episode.position
            )
        }
    }

    // MARK: - System Media Controls (Now Playing + Remote Command Center)

    private func updateNowPlayingInfo(snapshot: PlaybackSnapshot, release: AnimeRelease, episode: Episode?) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: release.title,
            MPMediaItemPropertyPlaybackDuration: snapshot.duration.isFinite ? snapshot.duration : 0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: snapshot.currentTime.isFinite ? snapshot.currentTime : 0,
            MPNowPlayingInfoPropertyPlaybackRate: snapshot.isPlaying ? preferences.rate : 0.0,
        ]
        if let episode {
            info[MPMediaItemPropertyArtist] = PlayerEpisodeTitle.subtitle(position: episode.position, name: episode.name)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func installRemoteCommands() {
        clearRemoteCommands()
        let center = MPRemoteCommandCenter.shared()
        let step = TimeInterval(preferences.seekStepSeconds)

        center.skipForwardCommand.preferredIntervals = [NSNumber(value: step)]
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: step)]

        remoteTargets = [
            center.playCommand.addTarget { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.viewModel?.manager.play()
                }
                return .success
            },
            center.pauseCommand.addTarget { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.viewModel?.manager.pause()
                    self?.viewModel?.saveProgressNow()
                }
                return .success
            },
            center.togglePlayPauseCommand.addTarget { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.viewModel?.togglePlayPause()
                }
                return .success
            },
            center.nextTrackCommand.addTarget { [weak self] _ in
                Task { @MainActor [weak self] in
                    if let next = self?.viewModel?.nextEpisode {
                        self?.viewModel?.select(episode: next)
                    }
                }
                return .success
            },
            center.previousTrackCommand.addTarget { [weak self] _ in
                Task { @MainActor [weak self] in
                    if let prev = self?.viewModel?.previousEpisode {
                        self?.viewModel?.select(episode: prev)
                    }
                }
                return .success
            },
            center.skipForwardCommand.addTarget { [weak self] event in
                let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? step
                Task { @MainActor [weak self] in
                    self?.viewModel?.seek(by: interval)
                }
                return .success
            },
            center.skipBackwardCommand.addTarget { [weak self] event in
                let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? step
                Task { @MainActor [weak self] in
                    self?.viewModel?.seek(by: -interval)
                }
                return .success
            },
            center.changePlaybackPositionCommand.addTarget { [weak self] event in
                guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
                let target = posEvent.positionTime
                Task { @MainActor [weak self] in
                    self?.viewModel?.manager.seek(to: target)
                }
                return .success
            },
        ]
    }

    private func clearRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.removeTarget(nil)
        remoteTargets.removeAll()
    }

    private func restoreInterface() {
        guard let currentRequest else { return }
        if presentedRequest == nil {
            presentedRequest = currentRequest
        }
    }

    private func pictureInPictureStopped() {
        // PiP ended while the full-screen player was gone: stop the session.
        if presentedRequest == nil {
            teardown()
        }
    }
}
