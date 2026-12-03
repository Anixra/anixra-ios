import Foundation
import Observation
import SwiftUI

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let release: AnimeRelease
    let preferredEpisode: Int?
}

/// Owns the active playback session outside the presented view, so Picture in
/// Picture can keep playing while the full-screen player is dismissed and can
/// restore the interface when the system asks for it.
@Observable
@MainActor
final class PlaybackCoordinator {
    var presentedRequest: PlaybackRequest?
    private(set) var viewModel: PlayerViewModel?

    let pictureInPicture = PictureInPictureManager()
    let preferences: PlaybackPreferences

    private let api: AnixartAPIClient
    private let library: LocalLibraryStore
    private let session: SessionStore
    private let offline: (any OfflineLibraryReading)?

    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var currentRequest: PlaybackRequest?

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
        pictureInPicture.onRestoreInterface = { [weak self] in self?.restoreInterface() }
        pictureInPicture.onStopped = { [weak self] in self?.pictureInPictureStopped() }
    }

    /// Opens the player immediately; preparation happens inside it.
    func present(release: AnimeRelease, preferredEpisode: Int? = nil) {
        presentedRequest = PlaybackRequest(release: release, preferredEpisode: preferredEpisode)
    }

    func open(_ request: PlaybackRequest) {
        currentRequest = request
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
            resolver: makeResolver(),
            library: library,
            preferences: preferences,
            initialPanel: panel,
            hidesControlsInitially: hidesControls,
            keepsControlsVisible: keepsControls
        )
        model.onRequestClose = { [weak self] in self?.closePlayer() }
        model.onEpisodeStarted = { [weak self] release, episode in
            self?.markRemoteHistory(release: release, episode: episode)
        }
        model.onAutoPictureInPictureChanged = { [weak self] value in
            self?.pictureInPicture.setCanStartAutomatically(value)
        }
        pictureInPicture.setCanStartAutomatically(preferences.autoPictureInPicture)
        viewModel = model
        startTask = Task { @MainActor in
            await model.start(preferredEpisode: request.preferredEpisode)
        }
    }

    func closePlayer() {
        presentedRequest = nil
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
        let api = self.api
        Task {
            try? await api.addHistory(releaseId: release.id, sourceId: episode.sourceId, position: episode.position)
            try? await api.watchEpisode(releaseId: release.id, sourceId: episode.sourceId, position: episode.position)
        }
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
