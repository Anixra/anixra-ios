import AVFoundation
import Foundation
import Observation
import UIKit

struct WebFallback: Equatable, Sendable {
    var url: URL?
    var provider: String
    var isIframe: Bool = true
}

private struct PlaybackConfiguration {
    var dubber: Dubber
    var source: VideoSource
    var episodes: [Episode]
    var episode: Episode
    var streams: [VideoStream]
    var stream: VideoStream
}

/// Coordinates the player: auto-selection, transactional switching, panels,
/// controls visibility, history. It never touches SwiftUI and never performs a
/// network request from a view.
@Observable
@MainActor
final class PlayerViewModel {
    let release: AnimeRelease
    let preferences: PlaybackPreferences
    let manager: any PlaybackEngine

    private(set) var phase: PlayerPhase = .idle
    private(set) var dubbers: [Dubber] = []
    private(set) var sources: [VideoSource] = []
    private(set) var episodes: [Episode] = []
    private(set) var dubbersState: LoadState = .idle
    private(set) var sourcesState: LoadState = .idle
    private(set) var episodesState: LoadState = .idle
    private(set) var selectedDubber: Dubber?
    private(set) var selectedSource: VideoSource?
    private(set) var selectedEpisode: Episode?
    private(set) var selectedStream: VideoStream?
    private(set) var streams: [VideoStream] = []
    private(set) var webFallback: WebFallback?
    private(set) var activeWebPlayer: WebFallback?
    private(set) var snapshot = PlaybackSnapshot()
    private(set) var isSwitching = false
    private(set) var notice: String?
    private(set) var gestureFeedback: PlayerGestureFeedback?

    var activePanel: PlayerPanel?
    private(set) var controlsVisible = true
    private(set) var controlsLocked = false
    private(set) var isScrubbing = false
    private(set) var scrubTime: Double = 0
    private(set) var sleepTimer: SleepTimerOption = .off
    private(set) var sleepRemainingSeconds: Int?
    private(set) var isSpeedBoostActive = false
    private(set) var currentVolume: Double = 1.0

    var onRequestClose: (() -> Void)?
    var onOpenExternalPlatforms: (() -> Void)?
    var onEpisodeStarted: ((AnimeRelease, Episode) -> Void)?
    var onEpisodeWatched: ((AnimeRelease, Episode) -> Void)?
    var onSnapshotUpdated: ((PlaybackSnapshot, AnimeRelease, Episode?) -> Void)?
    var onAutoPictureInPictureChanged: ((Bool) -> Void)?

    private let api: AnixartAPIClient?
    private let resolver: any PlaybackResolving
    private let library: LocalLibraryStore
    private let hidesControlsInitially: Bool
    private let keepsControlsVisible: Bool
    let storyboardLoader = StoryboardFrameLoader()

    @ObservationIgnored private var loadingTask: Task<Void, Never>?
    @ObservationIgnored private var hideControlsTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var gestureFeedbackTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTimerTask: Task<Void, Never>?
    @ObservationIgnored private var gestureFeedbackToken = 0
    @ObservationIgnored private var watchedSentEpisodes: Set<Int> = []
    @ObservationIgnored private var autoSkippedSegmentIDs: Set<String> = []
    @ObservationIgnored private var rateBeforeBoost: Double?
    @ObservationIgnored private var operationID = UUID()
    @ObservationIgnored private var pendingPanel: PlayerPanel?
    @ObservationIgnored private var pendingEpisode: Int?
    @ObservationIgnored private var didStart = false
    @ObservationIgnored private var isShutDown = false
    /// History is written while the video plays, but not on every five-second
    /// tick: each write re-encodes the whole library on the main actor. The
    /// forced saves (pause, seek, episode change, background, close) keep the
    /// record exact where it matters.
    @ObservationIgnored private var lastProgressSave = Date.distantPast
    private static let progressSaveInterval: TimeInterval = 15

    init(
        release: AnimeRelease,
        resolver: any PlaybackResolving,
        library: LocalLibraryStore,
        preferences: PlaybackPreferences,
        api: AnixartAPIClient? = nil,
        engine: (any PlaybackEngine)? = nil,
        initialPanel: PlayerPanel? = nil,
        hidesControlsInitially: Bool = false,
        keepsControlsVisible: Bool = false
    ) {
        self.release = release
        self.resolver = resolver
        self.library = library
        self.preferences = preferences
        self.api = api
        self.manager = engine ?? PlayerManager()
        self.pendingPanel = initialPanel
        self.hidesControlsInitially = hidesControlsInitially
        self.keepsControlsVisible = keepsControlsVisible
        installEngineCallbacks()
    }

    // MARK: - Derived state

    var avPlayer: AVPlayer? { manager.avPlayer }
    var currentTime: Double { snapshot.currentTime }
    var duration: Double { snapshot.duration }
    var bufferedTime: Double { snapshot.bufferedTime }
    var isPlaying: Bool { snapshot.isPlaying }
    var isBuffering: Bool { snapshot.isBuffering }
    var isSessionActive: Bool { !isShutDown }
    var rate: Double { preferences.rate }

    var episodeSubtitle: String? {
        guard let episode = selectedEpisode else { return nil }
        return PlayerEpisodeTitle.subtitle(position: episode.position, name: episode.name)
    }

    var nextEpisode: Episode? {
        PlaybackSelectionPolicy.nextEpisode(after: selectedEpisode, in: episodes)
    }

    var hasNextEpisode: Bool { nextEpisode != nil }

    var previousEpisode: Episode? {
        PlaybackSelectionPolicy.previousEpisode(before: selectedEpisode, in: episodes)
    }

    var hasPreviousEpisode: Bool { previousEpisode != nil }

    var hasMarkedSegments: Bool {
        !timelineSegments.isEmpty
    }

    var timelineSegments: [ResolvedPlayerSegment] {
        PlayerSegmentPolicy.resolveSegments(
            episodeSegments: selectedEpisode?.segments,
            streamOpening: selectedStream?.opening,
            streamEnding: selectedStream?.ending,
            duration: snapshot.duration
        )
    }

    var activeSegment: ResolvedPlayerSegment? {
        PlayerSegmentPolicy.activeSkippableSegment(in: timelineSegments, at: snapshot.currentTime)
    }

    var effectiveRewindSeconds: Int {
        PlayerSegmentPolicy.autoRewindSeconds(
            currentTime: snapshot.currentTime,
            duration: snapshot.duration,
            country: release.country,
            customSeconds: preferences.customOpeningSkipSeconds
        )
    }

    var openingSkipTarget: Double? {
        guard let seg = activeSegment, !seg.isEnding else { return nil }
        return seg.end
    }

    var endingSkipTarget: Double? {
        guard let seg = activeSegment, seg.isEnding else { return nil }
        return seg.end
    }

    var skipKind: PlayerSkipKind? {
        guard let seg = activeSegment else { return nil }
        return seg.isEnding ? .ending : .opening
    }

    var skipButtonTitle: String {
        activeSegment?.title ?? skipKind?.title ?? "Пропустить"
    }

    var skipTarget: Double? {
        activeSegment?.end
    }

    var displayedTime: Double {
        isScrubbing ? scrubTime : snapshot.currentTime
    }

    // MARK: - Startup

    func start(preferredEpisode: Int?, preloaded: PreloadedPlaybackContext? = nil) async {
        guard !didStart else { return }
        didStart = true
        pendingEpisode = preferredEpisode
        await loadInitial(preferredEpisode: preferredEpisode, preloaded: preloaded)
        if let panel = pendingPanel {
            pendingPanel = nil
            activePanel = panel
            controlsVisible = true
            hideControlsTask?.cancel()
        }
    }

    private func loadInitial(preferredEpisode: Int?, preloaded: PreloadedPlaybackContext? = nil) async {
        let releaseID = release.id
        do {
            let dubberList: [Dubber]
            if let preloaded, !preloaded.dubbers.isEmpty {
                dubberList = preloaded.dubbers
            } else {
                phase = .loadingDubbers
                dubbersState = .loading
                dubberList = try await resolver.dubbers(releaseId: releaseID)
            }
            try Task.checkCancellation()
            let hasWatchedRelease = library.history.contains { $0.release.id == releaseID }
                || release.lastViewEpisode != nil
            let savedDubberID = preloaded?.selectedDubber.id
                ?? preferences.resolvedPreferredDubberID(
                    for: releaseID,
                    hasWatched: hasWatchedRelease
                )
            let savedSourceID = preloaded?.selectedSource.id
                ?? preferences.resolvedPreferredSourceID(
                    for: releaseID,
                    hasWatched: hasWatchedRelease
                )
            dubbers = PlaybackSelectionPolicy.orderedDubbers(dubberList, preferredID: nil)
            dubbersState = dubbers.isEmpty ? .empty : .loaded
            let candidateDubbers = PlaybackSelectionPolicy.orderedDubbers(
                dubberList,
                preferredID: savedDubberID
            )
            guard let primaryDubber = candidateDubbers.first else {
                throw PlayerLoadError.noDubbers
            }

            // Fast path: when launched from ReleaseEpisodesSheet, try the exact
            // preloaded (dubber, source, episode) immediately with zero list refetches.
            if let preloaded {
                selectedDubber = preloaded.selectedDubber
                sources = PlaybackSelectionPolicy.orderedSources(preloaded.sources, preferredID: nil)
                sourcesState = sources.isEmpty ? .empty : .loaded
                selectedSource = preloaded.selectedSource
                episodes = preloaded.episodes
                episodesState = preloaded.episodes.isEmpty ? .empty : .loaded

                let target = preferredEpisode ?? lastWatchedPosition()
                if let episode = PlaybackSelectionPolicy.episode(in: preloaded.episodes, matching: target)
                    ?? PlaybackSelectionPolicy.first(in: preloaded.episodes) {
                    do {
                        let config = try await resolve(
                            dubber: preloaded.selectedDubber,
                            source: preloaded.selectedSource,
                            episodes: preloaded.episodes,
                            episode: episode
                        )
                        try Task.checkCancellation()
                        try await apply(config, resumeAt: nil, shouldPlay: true, persistSelection: true)
                        return
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch let loadError as PlayerLoadError where isWebOnlyError(loadError) {
                        selectedEpisode = episode
                        throw loadError
                    } catch {
                        // Chosen source failed stream resolution; fall back without
                        // overwriting user's saved selection.
                    }
                }
            }

            var lastError: Error = PlayerLoadError.noSources
            var firstFailedSourceName: String?
            var firstFailedDubberName: String?

            // Multi-stage fallback: try primary dubber's ordered sources (most episodes first,
            // Kodik tie-breaker), then up to 2 fallback dubbers if the initial dubber has no playable stream.
            for (dubberIdx, dubber) in candidateDubbers.prefix(3).enumerated() {
                selectedDubber = dubber
                phase = .loadingSources
                sourcesState = .loading
                let sourceList: [VideoSource]
                do {
                    sourceList = try await resolver.sources(releaseId: releaseID, typeId: dubber.id)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    lastError = error
                    if dubberIdx == 0 { firstFailedDubberName = dubber.name }
                    continue
                }
                try Task.checkCancellation()
                let sortedSources = PlaybackSelectionPolicy.orderedSources(sourceList, preferredID: nil)
                sources = sortedSources
                sourcesState = sortedSources.isEmpty ? .empty : .loaded

                let candidateSources = PlaybackSelectionPolicy.orderedSources(
                    sourceList,
                    preferredID: dubberIdx == 0 ? savedSourceID : nil
                )
                guard !candidateSources.isEmpty else {
                    lastError = PlayerLoadError.noSources
                    if dubberIdx == 0 { firstFailedDubberName = dubber.name }
                    continue
                }

                for (sourceIdx, source) in candidateSources.enumerated() {
                    selectedSource = source
                    phase = .loadingEpisodes
                    episodesState = .loading
                    do {
                        let episodeList = try await resolver.episodes(
                            releaseId: releaseID,
                            typeId: dubber.id,
                            sourceId: source.id
                        )
                        try Task.checkCancellation()
                        episodes = episodeList
                        episodesState = episodeList.isEmpty ? .empty : .loaded

                        let target = preferredEpisode ?? lastWatchedPosition()
                        guard let episode = PlaybackSelectionPolicy.episode(in: episodeList, matching: target)
                                ?? PlaybackSelectionPolicy.first(in: episodeList) else {
                            throw PlayerLoadError.noEpisodes
                        }

                        let config = try await resolve(
                            dubber: dubber,
                            source: source,
                            episodes: episodeList,
                            episode: episode
                        )
                        try Task.checkCancellation()
                        let usedFallback = (dubberIdx > 0 || sourceIdx > 0) && (savedDubberID != nil || savedSourceID != nil)
                        try await apply(
                            config,
                            resumeAt: nil,
                            shouldPlay: true,
                            persistSelection: !usedFallback
                        )

                        if dubberIdx > 0, let failedDub = firstFailedDubberName {
                            notice = "Озвучка «\(failedDub)» недоступна — переключено на «\(dubber.name)»"
                            scheduleNoticeDismiss()
                        } else if sourceIdx > 0, let failedSrc = firstFailedSourceName {
                            notice = "Плеер \(failedSrc) недоступен — переключено на \(source.name)"
                            scheduleNoticeDismiss()
                        }
                        return
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        lastError = error
                        if dubberIdx == 0 && sourceIdx == 0 {
                            firstFailedSourceName = source.name
                        }
                    }
                }
                if dubberIdx == 0 {
                    firstFailedDubberName = dubber.name
                }
            }

            // All candidates failed: keep primary dubber/sources visible if available, then present error.
            if selectedDubber == nil {
                selectedDubber = primaryDubber
            }
            throw lastError
        } catch is CancellationError {
            return
        } catch {
            markCurrentListFailed(error)
            present(error)
        }
    }

    private func isWebOnlyError(_ error: PlayerLoadError) -> Bool {
        if case .webOnly = error { return true }
        return false
    }

    private func markCurrentListFailed(_ error: Error) {
        let message = descriptiveMessage(for: error)
        switch phase {
        case .loadingDubbers:
            dubbersState = .failed(message)
        case .loadingSources:
            sourcesState = .failed(message)
        case .loadingEpisodes:
            episodesState = .failed(message)
        case .idle, .resolvingStream, .preparing, .ready, .failed, .ended:
            break
        }
    }

    // MARK: - Switching (transactional)

    func select(dubber: Dubber) {
        activePanel = nil
        guard dubber.id != selectedDubber?.id else { return }
        let id = beginOperation()
        let targetPosition = selectedEpisode?.position
        let shouldPlay = snapshot.isPlaying
        loadingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let sourceList = try await self.resolver.sources(releaseId: self.release.id, typeId: dubber.id)
                try Task.checkCancellation()
                guard self.operationID == id else { return }
                let orderedSources = PlaybackSelectionPolicy.orderedSources(
                    sourceList,
                    preferredID: self.preferences.preferredSourceID(for: self.release.id)
                )
                guard !orderedSources.isEmpty else {
                    throw PlayerLoadError.noSources
                }

                var lastError: Error = PlayerLoadError.noSources
                var applied = false
                for source in orderedSources {
                    do {
                        let episodeList = try await self.resolver.episodes(
                            releaseId: self.release.id,
                            typeId: dubber.id,
                            sourceId: source.id
                        )
                        try Task.checkCancellation()
                        guard self.operationID == id else { return }
                        guard let episode = PlaybackSelectionPolicy.episode(in: episodeList, matching: targetPosition)
                                ?? (targetPosition == nil ? PlaybackSelectionPolicy.first(in: episodeList) : nil) else {
                            throw PlayerLoadError.episodeUnavailable(
                                position: targetPosition ?? 0,
                                dubber: dubber.name
                            )
                        }
                        let config = try await self.resolve(
                            dubber: dubber,
                            source: source,
                            episodes: episodeList,
                            episode: episode
                        )
                        guard self.operationID == id else { return }
                        try await self.apply(
                            config,
                            resumeAt: self.resumePosition(for: episode, preserving: true),
                            shouldPlay: shouldPlay
                        )
                        guard self.operationID == id else { return }
                        self.sources = PlaybackSelectionPolicy.orderedSources(sourceList, preferredID: nil)
                        self.sourcesState = self.sources.isEmpty ? .empty : .loaded
                        self.endOperation(id)
                        applied = true
                        break
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        lastError = error
                    }
                }
                if !applied {
                    throw lastError
                }
            } catch is CancellationError {
            } catch {
                self.failOperation(id, error: error)
            }
        }
    }

    func select(source: VideoSource) {
        activePanel = nil
        guard let dubber = selectedDubber, source.id != selectedSource?.id else { return }
        let id = beginOperation()
        let targetPosition = selectedEpisode?.position
        let shouldPlay = snapshot.isPlaying
        loadingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let episodeList = try await self.resolver.episodes(
                    releaseId: self.release.id,
                    typeId: dubber.id,
                    sourceId: source.id
                )
                try Task.checkCancellation()
                guard self.operationID == id else { return }
                guard let episode = PlaybackSelectionPolicy.episode(in: episodeList, matching: targetPosition) else {
                    throw PlayerLoadError.episodeUnavailable(
                        position: targetPosition ?? 0,
                        dubber: dubber.name
                    )
                }
                let config = try await self.resolve(
                    dubber: dubber,
                    source: source,
                    episodes: episodeList,
                    episode: episode
                )
                guard self.operationID == id else { return }
                try await self.apply(
                    config,
                    resumeAt: self.resumePosition(for: episode, preserving: true),
                    shouldPlay: shouldPlay
                )
                guard self.operationID == id else { return }
                self.endOperation(id)
            } catch is CancellationError {
            } catch {
                self.failOperation(id, error: error)
            }
        }
    }

    func select(episode: Episode) {
        select(episode: episode, autoplay: false)
    }

    /// `autoplay` starts the new episode even though the finished or paused
    /// player reports `isPlaying == false`.
    private func select(episode: Episode, autoplay: Bool) {
        activePanel = nil
        guard episode.id != selectedEpisode?.id else { return }
        guard let dubber = selectedDubber, let source = selectedSource else { return }
        saveProgressNow()
        let id = beginOperation()
        let shouldPlay = autoplay || snapshot.isPlaying
        loadingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let config = try await self.resolve(
                    dubber: dubber,
                    source: source,
                    episodes: self.episodes,
                    episode: episode
                )
                guard self.operationID == id else { return }
                try await self.apply(
                    config,
                    resumeAt: self.initialResumePosition(for: episode),
                    shouldPlay: shouldPlay
                )
                guard self.operationID == id else { return }
                self.endOperation(id)
            } catch is CancellationError {
            } catch {
                self.failOperation(id, error: error)
            }
        }
    }

    func select(stream: VideoStream) {
        activePanel = nil
        guard stream.id != selectedStream?.id,
              let dubber = selectedDubber,
              let source = selectedSource,
              let episode = selectedEpisode else { return }
        let id = beginOperation()
        let position = snapshot.currentTime
        let shouldPlay = snapshot.isPlaying
        let config = PlaybackConfiguration(
            dubber: dubber,
            source: source,
            episodes: episodes,
            episode: episode,
            streams: streams,
            stream: stream
        )
        loadingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.apply(config, resumeAt: position, shouldPlay: shouldPlay)
                guard self.operationID == id else { return }
                self.endOperation(id)
            } catch is CancellationError {
            } catch {
                self.failOperation(id, error: error)
            }
        }
    }

    func retry() {
        guard let dubber = selectedDubber, let source = selectedSource, let episode = selectedEpisode else {
            loadingTask?.cancel()
            let preferred = pendingEpisode
            loadingTask = Task { @MainActor [weak self] in
                await self?.loadInitial(preferredEpisode: preferred)
            }
            return
        }
        let id = beginOperation()
        let shouldPlay = true
        loadingTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let config = try await self.resolve(
                    dubber: dubber,
                    source: source,
                    episodes: self.episodes,
                    episode: episode
                )
                guard self.operationID == id else { return }
                try await self.apply(
                    config,
                    resumeAt: self.initialResumePosition(for: episode),
                    shouldPlay: shouldPlay
                )
                guard self.operationID == id else { return }
                self.endOperation(id)
            } catch is CancellationError {
            } catch {
                self.failOperation(id, error: error)
            }
        }
    }

    func playNext() {
        guard let next = nextEpisode else { return }
        AnixraHaptics.playerAction()
        select(episode: next, autoplay: true)
    }

    func playPrevious() {
        guard let previous = previousEpisode else { return }
        AnixraHaptics.playerAction()
        select(episode: previous, autoplay: true)
    }

    func replay() {
        manager.seek(to: 0)
        manager.play()
        phase = .ready
        registerInteraction()
    }

    // MARK: - Resolution and preparation

    private func resolve(
        dubber: Dubber,
        source: VideoSource,
        episodes: [Episode],
        episode: Episode
    ) async throws -> PlaybackConfiguration {
        phase = .resolvingStream
        let set = try await resolver.streams(releaseId: release.id, source: source, episode: episode)
        try Task.checkCancellation()
        guard !set.direct.isEmpty else {
            throw PlayerLoadError.webOnly(
                provider: set.providerName ?? "Источник",
                url: set.webURL,
                isIframe: set.isIframe
            )
        }
        guard let stream = PlaybackSelectionPolicy.stream(
            in: set.direct,
            preferredQuality: preferences.preferredQuality
        ) else {
            throw PlayerLoadError.noStreams
        }
        return PlaybackConfiguration(
            dubber: dubber,
            source: source,
            episodes: episodes,
            episode: episode,
            streams: set.direct,
            stream: stream
        )
    }

    private func apply(
        _ config: PlaybackConfiguration,
        resumeAt: Double?,
        shouldPlay: Bool,
        persistSelection: Bool = true
    ) async throws {
        let previous = currentConfiguration
        // The position belongs to the old item; after a failed prepare the
        // snapshot may already point at the broken one.
        let previousTime = snapshot.currentTime
        let resume = resumeAt ?? initialResumePosition(for: config.episode)
        phase = .preparing
        do {
            try await prepare(config, resumeAt: resume)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // A superseded or closing session must not resurrect playback.
            if Task.isCancelled { throw CancellationError() }
            let failure = error
            let changedItem = previous.map {
                $0.episode.id != config.episode.id || $0.stream.id != config.stream.id
            } ?? false
            if let previous, changedItem {
                let restoreAt = previousTime.isFinite && previousTime > 1
                    ? previousTime
                    : library.position(releaseId: release.id, episode: previous.episode.position)
                do {
                    try await prepare(previous, resumeAt: restoreAt)
                    if Task.isCancelled { throw CancellationError() }
                    if shouldPlay { manager.play() }
                    phase = .ready
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Both the new and the old stream are unusable: say so
                    // instead of claiming the old one still plays.
                    phase = .failed(descriptiveMessage(for: failure))
                }
            } else {
                // There is no working item to return to: the player now holds
                // the broken one, so "ready" would be a lie.
                phase = .failed(descriptiveMessage(for: failure))
            }
            throw failure
        }
        try Task.checkCancellation()
        commit(config, shouldPlay: shouldPlay, persistSelection: persistSelection)
    }

    private func prepare(_ config: PlaybackConfiguration, resumeAt: Double) async throws {
        let name = PlayerEpisodeTitle.subtitle(
            position: config.episode.position,
            name: config.episode.name
        )
        try await manager.prepare(
            PlaybackSource(
                url: config.stream.url,
                headers: config.stream.headers,
                title: release.title,
                subtitle: name
            ),
            resumeAt: resumeAt
        )
    }

    private func commit(
        _ config: PlaybackConfiguration,
        shouldPlay: Bool,
        persistSelection: Bool = true
    ) {
        selectedDubber = config.dubber
        selectedSource = config.source
        episodes = config.episodes
        episodesState = config.episodes.isEmpty ? .empty : .loaded
        selectedEpisode = config.episode
        streams = config.streams
        selectedStream = config.stream
        autoSkippedSegmentIDs.removeAll()
        if let api {
            storyboardLoader.loadMetadata(
                api: api,
                releaseId: release.id,
                sourceId: config.source.id,
                position: config.episode.position
            )
        } else {
            storyboardLoader.reset()
        }

        if persistSelection {
            preferences.setPreferredDubber(config.dubber.id, for: release.id)
            preferences.setPreferredSource(config.source.id, for: release.id)
        }
        preferences.saveLastSelection(
            LastWatchedSelection(
                dubberID: config.dubber.id,
                dubberName: config.dubber.name,
                sourceID: config.source.id,
                sourceName: config.source.name,
                episodePosition: config.episode.position,
                episodeName: config.episode.name,
                updatedAt: Date()
            ),
            for: release.id
        )
        preferences.setPreferredQuality(config.stream.quality)

        manager.setRate(preferences.rate)
        if shouldPlay {
            manager.play()
        } else {
            manager.pause()
        }

        phase = .ready
        webFallback = nil
        notice = nil
        onEpisodeStarted?(release, config.episode)

        if hidesControlsInitially {
            controlsVisible = false
        } else {
            controlsVisible = true
            scheduleControlsHide()
        }
    }

    private var currentConfiguration: PlaybackConfiguration? {
        guard let dubber = selectedDubber,
              let source = selectedSource,
              let episode = selectedEpisode,
              let stream = selectedStream,
              !streams.isEmpty else { return nil }
        return PlaybackConfiguration(
            dubber: dubber,
            source: source,
            episodes: episodes,
            episode: episode,
            streams: streams,
            stream: stream
        )
    }

    private func initialResumePosition(for episode: Episode) -> Double {
        if let record = historyRecord(for: episode) {
            if record.isCompleted { return 0 }
            return record.position
        }
        return library.position(releaseId: release.id, episode: episode.position)
    }

    private func resumePosition(for episode: Episode, preserving: Bool) -> Double {
        if preserving,
           selectedEpisode?.position == episode.position,
           snapshot.currentTime.isFinite,
           snapshot.currentTime > 1 {
            return snapshot.currentTime
        }
        return initialResumePosition(for: episode)
    }

    private func lastWatchedPosition() -> Int? {
        if let local = library.history.first(where: { $0.release.id == release.id })?.episode.position {
            return local
        }
        return release.lastViewEpisode?.position
    }

    private func present(_ error: Error) {
        if let loadError = error as? PlayerLoadError,
           case .webOnly(let provider, let url, let isIframe) = loadError {
            let fallback = WebFallback(url: url, provider: provider, isIframe: isIframe)
            webFallback = fallback
            if url != nil {
                activeWebPlayer = fallback
                return
            }
        }
        phase = .failed(descriptiveMessage(for: error))
    }

    func openInWebPlayer() {
        if let fallback = webFallback, fallback.url != nil {
            activeWebPlayer = fallback
            return
        }
        if let ep = selectedEpisode, let url = URL(string: ep.url) {
            let provider = selectedSource?.name ?? VideoProvider.displayName(for: url) ?? "Веб-плеер"
            let fallback = WebFallback(url: url, provider: provider, isIframe: ep.iframe)
            webFallback = fallback
            activeWebPlayer = fallback
        }
    }

    func closeWebPlayer() {
        activeWebPlayer = nil
        if phase == .resolvingStream {
            if let message = webFallback.map({ "\($0.provider) отдаёт только веб-плеер." }) {
                phase = .failed(message)
            } else {
                phase = .failed("Воспроизведение в веб-плеере остановлено")
            }
        }
    }

    private func beginOperation() -> UUID {
        loadingTask?.cancel()
        let id = UUID()
        operationID = id
        isSwitching = true
        return id
    }

    private func endOperation(_ id: UUID) {
        guard operationID == id else { return }
        isSwitching = false
    }

    private func failOperation(_ id: UUID, error: Error) {
        guard operationID == id else { return }
        isSwitching = false
        if selectedEpisode == nil {
            present(error)
        } else {
            notice = descriptiveMessage(for: error)
            // A failed restore already left an honest failure in place; never
            // overwrite it with "ready".
            if phase.failureMessage == nil {
                phase = selectedStream != nil ? .ready : .failed(descriptiveMessage(for: error))
            }
            scheduleNoticeDismiss()
        }
    }

    // MARK: - Transport

    func togglePlayPause() {
        if snapshot.isPlaying {
            manager.pause()
            saveProgressNow()
        } else {
            manager.play()
        }
        registerInteraction()
    }

    /// The double tap is its own transport: it seeks and confirms itself with
    /// a short overlay, but it never wakes the controls the way a single tap
    /// does.
    func seekByGesture(seconds: Double) {
        guard seconds != 0 else { return }
        manager.seek(by: seconds)
        saveProgressNow()
        let direction: PlayerSeekDirection = seconds < 0 ? .backward : .forward
        let accumulated: Double
        if let current = gestureFeedback,
           case .seek(let currentDirection, let currentSeconds) = current.kind,
           currentDirection == direction {
            accumulated = currentSeconds + abs(seconds)
        } else {
            accumulated = abs(seconds)
        }
        presentGestureFeedback(.seek(direction: direction, seconds: accumulated))
        // Never wakes hidden controls; if they are already open, keep them up
        // for the usual three seconds instead of hiding them mid-gesture.
        if controlsVisible { scheduleControlsHide() }
    }

    func setSpeedBoost(_ active: Bool) {
        if active && !preferences.longPressSpeedBoostEnabled { return }
        guard isSpeedBoostActive != active else { return }
        isSpeedBoostActive = active
        if active {
            rateBeforeBoost = preferences.rate
            manager.setRate(2.0)
            gestureFeedbackTask?.cancel()
            gestureFeedbackToken &+= 1
            gestureFeedback = PlayerGestureFeedback(kind: .speedBoost(2.0), token: gestureFeedbackToken)
        } else {
            let restore = rateBeforeBoost ?? preferences.rate
            rateBeforeBoost = nil
            manager.setRate(restore)
            if case .speedBoost = gestureFeedback?.kind {
                gestureFeedback = nil
            }
        }
    }

    func adjustVolumeByGesture(_ level: Double) {
        let clamped = min(max(level, 0), 1)
        currentVolume = clamped
        (manager as? PlayerManager)?.setVolume(Float(clamped))
        presentGestureFeedback(.volume(clamped))
        if controlsVisible { scheduleControlsHide() }
    }

    func showBrightnessGestureFeedback(_ level: Double) {
        let clamped = min(max(level, 0), 1)
        presentGestureFeedback(.brightness(clamped))
        if controlsVisible { scheduleControlsHide() }
    }

    func toggleDoubleTapSeek() {
        let next = !preferences.doubleTapSeekEnabled
        AnixraHaptics.chipToggle(isSelected: next)
        preferences.setDoubleTapSeekEnabled(next)
    }

    func toggleLongPressSpeedBoost() {
        let next = !preferences.longPressSpeedBoostEnabled
        AnixraHaptics.chipToggle(isSelected: next)
        preferences.setLongPressSpeedBoostEnabled(next)
        if !next && isSpeedBoostActive {
            setSpeedBoost(false)
        }
    }

    func togglePinchToFill() {
        let next = !preferences.pinchToFillEnabled
        AnixraHaptics.chipToggle(isSelected: next)
        preferences.setPinchToFillEnabled(next)
    }

    func toggleBrightnessVolumeGestures() {
        let next = !preferences.brightnessVolumeGesturesEnabled
        AnixraHaptics.chipToggle(isSelected: next)
        preferences.setBrightnessVolumeGesturesEnabled(next)
    }

    func toggleShowAirPlayButton() {
        let next = !preferences.showAirPlayButton
        AnixraHaptics.chipToggle(isSelected: next)
        preferences.setShowAirPlayButton(next)
    }

    func setSeekStepSeconds(_ seconds: Int) {
        preferences.setSeekStepSeconds(seconds)
    }

    func setOpeningSkipSeconds(_ seconds: Int) {
        preferences.setOpeningSkipSeconds(seconds)
    }

    func setOpeningSkipAutoMode(_ value: Bool) {
        preferences.setOpeningSkipAutoMode(value)
    }

    func setAutoSkipMarkedSegments(_ value: Bool) {
        preferences.setAutoSkipMarkedSegments(value)
    }

    func skipOpening() {
        seek(by: Double(effectiveRewindSeconds))
    }

    var subtitleTracks: [SubtitleTrack] { manager.subtitleTracks }
    var selectedSubtitleID: String? { manager.selectedSubtitleID }

    func selectSubtitle(id: String?) {
        manager.selectSubtitle(id: id)
    }

    func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimer = option
        guard let totalSeconds = option.durationSeconds else {
            sleepRemainingSeconds = nil
            return
        }
        sleepRemainingSeconds = totalSeconds
        sleepTimerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !self.isShutDown {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, !self.isShutDown else { return }
                guard let current = self.sleepRemainingSeconds else { return }
                if current <= 1 {
                    self.sleepRemainingSeconds = nil
                    self.sleepTimer = .off
                    self.manager.pause()
                    self.saveProgressNow()
                    self.notice = "Таймер сна: воспроизведение приостановлено"
                    return
                }
                self.sleepRemainingSeconds = current - 1
            }
        }
    }

    /// Center double tap. Like the seek gesture, it leaves the controls as
    /// they were.
    func togglePlayPauseByGesture() {
        AnixraHaptics.playerAction()
        let willPlay = !snapshot.isPlaying
        if snapshot.isPlaying {
            manager.pause()
            saveProgressNow()
        } else {
            manager.play()
        }
        presentGestureFeedback(.playPause(isPlaying: willPlay))
        if controlsVisible { scheduleControlsHide() }
    }

    func seek(by seconds: Double) {
        AnixraHaptics.playerAction()
        manager.seek(by: seconds)
        saveProgressNow()
        registerInteraction()
    }

    func skipCurrentMark() {
        guard let target = skipTarget else { return }
        AnixraHaptics.playerAction()
        manager.seek(to: target)
        saveProgressNow()
        registerInteraction()
    }

    func setRate(_ rate: Double) {
        preferences.setRate(rate)
        manager.setRate(rate)
        registerInteraction()
    }

    func toggleAutoPlayNext() {
        preferences.setAutoPlayNext(!preferences.autoPlayNext)
    }

    func toggleAutoPictureInPicture() {
        preferences.setAutoPictureInPicture(!preferences.autoPictureInPicture)
        // The setting must reach the live controller: AVKit keeps its own
        // inline-to-PiP policy, and a stale value would auto-start PiP after
        // the user turned it off (or ignore the setting until the next open).
        onAutoPictureInPictureChanged?(preferences.autoPictureInPicture)
    }

    func toggleFillsScreen() {
        preferences.setFillsScreen(!preferences.fillsScreen)
        registerInteraction()
    }

    // MARK: - Scrubbing

    func beginScrubbing() {
        guard !isScrubbing, snapshot.duration.isFinite, snapshot.duration > 0 else { return }
        isScrubbing = true
        scrubTime = snapshot.currentTime
        controlsVisible = true
        hideControlsTask?.cancel()
    }

    func updateScrubbing(to fraction: Double) {
        guard isScrubbing else { return }
        scrubTime = PlayerTimelineMath.seconds(at: fraction, duration: snapshot.duration)
        storyboardLoader.updatePreview(time: scrubTime, duration: snapshot.duration)
    }

    func endScrubbing() {
        guard isScrubbing else { return }
        let target = scrubTime
        isScrubbing = false
        storyboardLoader.clearPreview()
        manager.seek(to: target)
        saveProgressNow()
        scheduleControlsHide()
    }

    // MARK: - Controls and panels

    func toggleControls() {
        guard activePanel == nil, !phase.isLoading else { return }
        controlsVisible.toggle()
        if controlsVisible {
            scheduleControlsHide()
        } else {
            hideControlsTask?.cancel()
        }
    }

    func registerInteraction() {
        if !controlsVisible { controlsVisible = true }
        scheduleControlsHide()
    }

    func scheduleControlsHide() {
        hideControlsTask?.cancel()
        let isLocked = controlsLocked
        guard !keepsControlsVisible,
              !UIAccessibility.isVoiceOverRunning,
              !UIAccessibility.isSwitchControlRunning,
              (isLocked || snapshot.isPlaying),
              activePanel == nil,
              !isScrubbing,
              !snapshot.isBuffering,
              phase == .ready else { return }
        let delay: Duration = isLocked ? .milliseconds(2500) : .milliseconds(4500)
        hideControlsTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            guard let self,
                  !Task.isCancelled,
                  !UIAccessibility.isVoiceOverRunning,
                  !UIAccessibility.isSwitchControlRunning,
                  self.activePanel == nil,
                  (self.controlsLocked || self.snapshot.isPlaying),
                  !self.isScrubbing,
                  !self.snapshot.isBuffering,
                  self.phase == .ready else { return }
            self.controlsVisible = false
        }
    }

    func open(_ panel: PlayerPanel) {
        activePanel = panel
        controlsVisible = true
        hideControlsTask?.cancel()
    }

    func closePanel() {
        activePanel = nil
        scheduleControlsHide()
    }

    func lockControls() {
        controlsLocked = true
        controlsVisible = true
        scheduleControlsHide()
    }

    func unlockControls() {
        controlsLocked = false
        controlsVisible = true
        scheduleControlsHide()
    }

    func requestClose() {
        saveProgressNow()
        hideControlsTask?.cancel()
        onRequestClose?()
    }

    func dismissNotice() {
        noticeTask?.cancel()
        notice = nil
    }

    private func scheduleNoticeDismiss() {
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(5))
            } catch {
                return
            }
            self?.notice = nil
        }
    }

    private func presentGestureFeedback(_ kind: PlayerGestureFeedback.Kind) {
        gestureFeedbackToken += 1
        let token = gestureFeedbackToken
        gestureFeedback = PlayerGestureFeedback(kind: kind, token: token)
        gestureFeedbackTask?.cancel()
        gestureFeedbackTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(650))
            } catch {
                return
            }
            guard let self, self.gestureFeedback?.token == token, !self.isShutDown else { return }
            self.gestureFeedback = nil
        }
    }

    // MARK: - History

    private var canPersistProgress: Bool {
        (phase == .ready || phase == .ended) && !isSwitching
    }

    func saveProgressNow() {
        guard canPersistProgress, let episode = selectedEpisode else { return }
        let seconds = snapshot.currentTime
        let duration = snapshot.duration
        guard seconds > 0 || duration > 0 else { return }
        lastProgressSave = Date()
        library.saveProgress(release: release, episode: episode, seconds: seconds, duration: duration)
    }

    func isEpisodeWatched(_ episode: Episode) -> Bool {
        if episode.isWatched { return true }
        guard let record = historyRecord(for: episode), record.duration > 0 else { return false }
        return record.position / record.duration >= 0.9
    }

    func progress(for episode: Episode) -> Double {
        guard let record = historyRecord(for: episode), record.duration > 0 else { return 0 }
        return min(max(record.position / record.duration, 0), 1)
    }

    private func historyRecord(for episode: Episode) -> WatchRecord? {
        library.history.first {
            $0.release.id == release.id && $0.episode.position == episode.position
        }
    }

    // MARK: - Engine callbacks

    private func installEngineCallbacks() {
        manager.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            let wasPlaying = self.snapshot.isPlaying
            let wasBuffering = self.snapshot.isBuffering
            self.snapshot = snapshot
            self.onSnapshotUpdated?(snapshot, self.release, self.selectedEpisode)
            // Playback actually starting (or recovering from a stall) is when
            // the hide timer becomes valid; commit schedules it while AVPlayer
            // still reports paused.
            if snapshot.isPlaying,
               !wasPlaying || (wasBuffering && !snapshot.isBuffering) {
                self.scheduleControlsHide()
            }
            self.evaluateAutoSkip(for: snapshot)
        }
        manager.onProgress = { [weak self] seconds, duration in
            guard let self, self.canPersistProgress, let episode = self.selectedEpisode else { return }
            if duration > 0, seconds / duration >= 0.85,
               self.watchedSentEpisodes.insert(episode.position).inserted {
                self.onEpisodeWatched?(self.release, episode)
            }
            let now = Date()
            guard now.timeIntervalSince(self.lastProgressSave) >= Self.progressSaveInterval else { return }
            self.lastProgressSave = now
            self.library.saveProgress(
                release: self.release,
                episode: episode,
                seconds: seconds,
                duration: duration
            )
        }
        manager.onEnded = { [weak self] in self?.handleEnded() }
        manager.onFailure = { [weak self] message in self?.handleEngineFailure(message) }
    }

    private func evaluateAutoSkip(for snapshot: PlaybackSnapshot) {
        guard phase == .ready,
              !isScrubbing,
              !isSwitching,
              snapshot.isPlaying,
              let segment = activeSegment,
              !autoSkippedSegmentIDs.contains(segment.id) else { return }
        let shouldSkip = segment.autoSkip == .always
            || (segment.autoSkip == .bySetting && preferences.autoSkipMarkedSegments)
        guard shouldSkip else { return }
        autoSkippedSegmentIDs.insert(segment.id)
        manager.seek(to: segment.end)
        saveProgressNow()
        notice = "Пропущено: \(segment.title)"
        scheduleNoticeDismiss()
    }

    private func handleEnded() {
        saveProgressNow()
        if let episode = selectedEpisode,
           watchedSentEpisodes.insert(episode.position).inserted {
            onEpisodeWatched?(release, episode)
        }
        phase = .ended
        hideControlsTask?.cancel()
        controlsVisible = true
        if sleepTimer == .endOfEpisode {
            sleepTimer = .off
            sleepRemainingSeconds = nil
            notice = "Таймер сна: серия завершена"
            return
        }
        if preferences.autoPlayNext, let next = nextEpisode {
            select(episode: next, autoplay: true)
        }
    }

    private func handleEngineFailure(_ message: String) {
        guard selectedEpisode != nil else { return }
        // During preparation the thrown error is the single source of truth;
        // only a failure of an already running stream switches the phase here.
        guard phase == .ready || phase == .ended else { return }
        phase = .failed(message)
        controlsVisible = true
        hideControlsTask?.cancel()
    }

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        saveProgressNow()
        loadingTask?.cancel()
        hideControlsTask?.cancel()
        noticeTask?.cancel()
        gestureFeedbackTask?.cancel()
        sleepTimerTask?.cancel()
        gestureFeedback = nil
        onSnapshotUpdated = nil
        onEpisodeWatched = nil
        manager.onSnapshot = nil
        manager.onProgress = nil
        manager.onEnded = nil
        manager.onFailure = nil
        manager.shutdown()
        phase = .idle
    }
}
