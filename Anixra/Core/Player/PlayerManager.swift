import AVFoundation
import Foundation
import Observation

/// Owns exactly one `AVPlayer` for the whole session. Switching an episode,
/// dubber, source or quality replaces the item — it never replaces the player,
/// so the PiP controller and the render layer stay valid.
@Observable
@MainActor
final class PlayerManager: PlaybackEngine {
    let player = AVPlayer()
    private(set) var snapshot = PlaybackSnapshot()

    var avPlayer: AVPlayer? { player }

    @ObservationIgnored var onSnapshot: ((PlaybackSnapshot) -> Void)?
    @ObservationIgnored var onProgress: ((Double, Double) -> Void)?
    @ObservationIgnored var onEnded: (() -> Void)?
    @ObservationIgnored var onFailure: ((String) -> Void)?

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var itemObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var playerObservations: [NSKeyValueObservation] = []
    @ObservationIgnored private var itemNotifications: [NSObjectProtocol] = []
    @ObservationIgnored private var audioNotifications: [NSObjectProtocol] = []
    @ObservationIgnored private var readiness: CheckedContinuation<Void, Error>?
    @ObservationIgnored private var readinessGeneration = 0
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var lastProgressTick: Double = 0
    @ObservationIgnored private var storedRate: Double = 1
    @ObservationIgnored private var resumeAfterSeek = false
    @ObservationIgnored private var wasPlayingBeforeInterruption = false
    @ObservationIgnored private var isShutDown = false
    @ObservationIgnored private var isAudioSessionConfigured = false
    private(set) var subtitleTracks: [SubtitleTrack] = []
    private(set) var selectedSubtitleID: String?
    @ObservationIgnored private var legibleGroup: AVMediaSelectionGroup?

    init() {
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = 1
        installPlayerObservations()
        installAudioObservers()
        installTimeObserver()
    }

    // MARK: - Preparation

    func prepare(_ source: PlaybackSource, resumeAt: Double) async throws {
        // A dismissed session must never be revived by a late switch.
        guard !isShutDown else { throw PlaybackEngineError.cancelled }
        ensureAudioSession()
        // A previous wait must not survive the new item.
        finishReadiness(.failure(PlaybackEngineError.cancelled))
        readinessGeneration &+= 1
        let generation = readinessGeneration
        removeItemObservers()
        subtitleTracks = []
        selectedSubtitleID = nil
        legibleGroup = nil
        player.pause()

        isActive = true
        lastProgressTick = 0
        // The old item's time and buffer belong to the old item; showing them
        // until the first tick would misplace the new episode's timeline.
        snapshot.currentTime = 0
        snapshot.duration = 0
        snapshot.bufferedTime = 0
        snapshot.isBuffering = true
        publishSnapshot()

        let item = makeItem(source)
        player.replaceCurrentItem(with: item)
        observe(item: item, generation: generation)
        try await waitUntilReady(item, timeout: 20, generation: generation)
        guard !isShutDown, generation == readinessGeneration else { throw PlaybackEngineError.cancelled }

        let readyDuration = item.duration.seconds
        if readyDuration.isFinite, readyDuration > 0 {
            snapshot.duration = readyDuration
            publishSnapshot()
        }
        await loadLegibleOptions(from: item, generation: generation)
        if resumeAt.isFinite, resumeAt > 1 {
            let target = (readyDuration.isFinite && readyDuration > 0) ? min(resumeAt, readyDuration) : resumeAt
            snapshot.currentTime = target
            publishSnapshot()
            let time = CMTime(seconds: target, preferredTimescale: 600)
            _ = await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        AnixraLog.player.debug(
            "prepared host=\(source.url.host ?? "-", privacy: .public) resume=\(Int(resumeAt), privacy: .public)"
        )
    }

    private func makeItem(_ source: PlaybackSource) -> AVPlayerItem {
        // Header key renamed in later SDKs; the string literal works across them.
        let headerKey = "AVURLAssetHTTPHeaderFieldsKey"
        let options: [String: Any] = source.headers.isEmpty ? [:] : [headerKey: source.headers]
        let asset = AVURLAsset(url: source.url, options: options)
        let item = AVPlayerItem(asset: asset)

        let title = AVMutableMetadataItem()
        title.identifier = AVMetadataIdentifier.commonIdentifierTitle
        title.value = source.title as NSString
        title.extendedLanguageTag = "und"

        let subtitle = AVMutableMetadataItem()
        subtitle.identifier = AVMetadataIdentifier.commonIdentifierDescription
        subtitle.value = source.subtitle as NSString
        subtitle.extendedLanguageTag = "und"

        item.externalMetadata = [title, subtitle]
        return item
    }

    private func waitUntilReady(_ item: AVPlayerItem, timeout: Double, generation: Int) async throws {
        switch item.status {
        case .readyToPlay:
            return
        case .failed:
            throw PlaybackEngineError.failed(
                item.error?.localizedDescription ?? "Не удалось подготовить видеопоток"
            )
        default:
            break
        }

        let timeoutTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            self?.finishReadiness(.failure(PlaybackEngineError.timedOut), generation: generation)
        }
        defer { timeoutTask.cancel() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: PlaybackEngineError.cancelled)
                    return
                }
                readiness = continuation
                // The item can become ready between the check above and this
                // line; re-check so the continuation is never left hanging.
                if item.status == .readyToPlay {
                    finishReadiness(.success(()), generation: generation)
                } else if item.status == .failed {
                    finishReadiness(.failure(PlaybackEngineError.failed(
                        item.error?.localizedDescription ?? "Не удалось подготовить видеопоток"
                    )), generation: generation)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finishReadiness(.failure(PlaybackEngineError.cancelled), generation: generation)
            }
        }
    }

    private func finishReadiness(_ result: Result<Void, Error>, generation: Int? = nil) {
        if let generation, generation != readinessGeneration { return }
        guard let continuation = readiness else { return }
        readiness = nil
        continuation.resume(with: result)
    }

    // MARK: - Transport

    func play() {
        ensureAudioSession()
        player.defaultRate = Float(storedRate)
        player.play()
        if storedRate != 1 {
            player.rate = Float(storedRate)
        }
    }

    func selectSubtitle(id: String?) {
        guard let item = player.currentItem, let group = legibleGroup else {
            selectedSubtitleID = nil
            return
        }
        guard let id else {
            item.select(nil, in: group)
            selectedSubtitleID = nil
            return
        }
        if let option = group.options.first(where: { Self.subtitleID(for: $0) == id }) {
            item.select(option, in: group)
            selectedSubtitleID = id
        }
    }

    private func loadLegibleOptions(from item: AVPlayerItem, generation: Int) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
        guard !isShutDown, generation == readinessGeneration else { return }
        legibleGroup = group
        subtitleTracks = group.options.map { option in
            SubtitleTrack(id: Self.subtitleID(for: option), title: option.displayName)
        }
        let current = item.currentMediaSelection.selectedMediaOption(in: group)
        selectedSubtitleID = current.map(Self.subtitleID(for:))
    }

    private static func subtitleID(for option: AVMediaSelectionOption) -> String {
        let lang = option.locale?.identifier ?? option.extendedLanguageTag ?? "und"
        return "\(lang)::\(option.displayName)"
    }

    func pause() {
        // A pause during an in-flight seek is a user decision: the seek
        // completion must not resume playback behind it.
        resumeAfterSeek = false
        player.pause()
    }

    var volume: Float { player.volume }

    func setVolume(_ value: Float) {
        player.volume = min(max(value, 0), 1)
    }

    func setRate(_ rate: Double) {
        let clamped = min(max(rate, 0.25), 3)
        storedRate = clamped
        player.defaultRate = Float(clamped)
        // Changing rate on a paused player would start it; only apply while playing.
        if player.timeControlStatus == .playing {
            player.rate = Float(clamped)
        }
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return }
        let duration = snapshot.duration
        let target = duration > 0 ? min(seconds, duration) : seconds
        resumeAfterSeek = player.timeControlStatus == .playing
        let generation = readinessGeneration
        snapshot.currentTime = target
        publishSnapshot()
        let time = CMTime(seconds: target, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                // A seek that finishes after the item was replaced must not
                // start the new item while it is still preparing.
                guard let self, generation == self.readinessGeneration else { return }
                if self.resumeAfterSeek {
                    self.resumeAfterSeek = false
                    self.play()
                } else {
                    self.resumeAfterSeek = false
                }
            }
        }
    }

    func seek(by seconds: Double) {
        let current = snapshot.currentTime
        guard current.isFinite, snapshot.duration.isFinite, snapshot.duration > 0 else { return }
        seek(to: min(max(current + seconds, 0), snapshot.duration))
    }

    func shutdown() {
        isShutDown = true
        finishReadiness(.failure(PlaybackEngineError.cancelled))
        readinessGeneration &+= 1
        player.pause()
        removeItemObservers()
        player.replaceCurrentItem(with: nil)
        isActive = false
        removeTimeObserver()
        playerObservations.forEach { $0.invalidate() }
        playerObservations.removeAll()
        for token in audioNotifications {
            NotificationCenter.default.removeObserver(token)
        }
        audioNotifications.removeAll()
        snapshot = PlaybackSnapshot()
        isAudioSessionConfigured = false
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.ambient, options: .mixWithOthers)
    }

    // MARK: - Observation

    private func installPlayerObservations() {
        playerObservations.append(player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.snapshot.isPlaying = status == .playing
                self.snapshot.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self.publishSnapshot()
            }
        })
    }

    private func observe(item: AVPlayerItem, generation: Int) {
        itemObservations.append(item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            switch item.status {
            case .unknown:
                break
            case .readyToPlay:
                Task { @MainActor [weak self] in
                    self?.finishReadiness(.success(()), generation: generation)
                }
            case .failed:
                let message = item.error?.localizedDescription ?? "Не удалось подготовить видеопоток"
                Task { @MainActor [weak self] in
                    guard let self, generation == self.readinessGeneration else { return }
                    self.finishReadiness(.failure(PlaybackEngineError.failed(message)), generation: generation)
                    self.onFailure?(message)
                }
            @unknown default:
                break
            }
        })

        let center = NotificationCenter.default
        itemNotifications.append(center.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.onEnded?() }
        })
        itemNotifications.append(center.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                .localizedDescription ?? "Воспроизведение прервано"
            Task { @MainActor [weak self] in self?.onFailure?(message) }
        })
        itemNotifications.append(center.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.snapshot.isBuffering = true
                self.publishSnapshot()
            }
        })
    }

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.4, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in self?.handleTick(time) }
        }
    }

    private func handleTick(_ time: CMTime) {
        guard isActive else { return }
        let seconds = time.seconds
        if seconds.isFinite {
            snapshot.currentTime = max(0, seconds)
        }
        if let item = player.currentItem {
            let duration = item.duration.seconds
            if duration.isFinite, duration > 0 {
                snapshot.duration = duration
            }
            if let last = item.loadedTimeRanges.last?.timeRangeValue {
                let end = last.start.seconds + last.duration.seconds
                if end.isFinite {
                    snapshot.bufferedTime = max(snapshot.bufferedTime, end)
                }
            }
        }
        publishSnapshot()

        if abs(snapshot.currentTime - lastProgressTick) >= 5 {
            lastProgressTick = snapshot.currentTime
            onProgress?(snapshot.currentTime, snapshot.duration)
        }
    }

    private func publishSnapshot() {
        let value = snapshot
        onSnapshot?(value)
    }

    private func removeItemObservers() {
        itemObservations.forEach { $0.invalidate() }
        itemObservations.removeAll()
        for token in itemNotifications {
            NotificationCenter.default.removeObserver(token)
        }
        itemNotifications.removeAll()
    }

    private func removeTimeObserver() {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
    }

    // MARK: - Audio

    private func ensureAudioSession() {
        guard !isAudioSessionConfigured else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
            isAudioSessionConfigured = true
        } catch {
            AnixraLog.player.error("audio session failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func installAudioObservers() {
        let center = NotificationCenter.default
        audioNotifications.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume)
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.snapshot.isPlaying
                    self.player.pause()
                case .ended:
                    if shouldResume, self.wasPlayingBeforeInterruption {
                        self.wasPlayingBeforeInterruption = false
                        self.play()
                    }
                @unknown default:
                    break
                }
            }
        })
        audioNotifications.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: raw),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor [weak self] in
                // Headphones unplugged: pause instead of blasting the speaker.
                self?.player.pause()
            }
        })
    }
}
