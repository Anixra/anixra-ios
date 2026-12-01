import AVFoundation
import AVKit
import SwiftUI

@Observable
@MainActor
final class PlayerManager {
    private(set) var player: AVPlayer?
    private(set) var phase: PlayerPhase = .preparing
    private(set) var selectedStream: VideoStream
    let streams: [VideoStream]

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var notificationTokens: [NSObjectProtocol] = []
    @ObservationIgnored private var state = PlayerStateMachine()

    private let release: AnimeRelease
    private let episode: Episode
    private let library: LocalLibraryStore

    init(item: PlaybackItem, library: LocalLibraryStore) {
        precondition(!item.streams.isEmpty, "PlaybackItem must carry at least one stream")
        self.release = item.release
        self.episode = item.episode
        self.streams = item.streams
        self.selectedStream = item.streams[0]
        self.library = library
        configureAudio()
        load(stream: item.streams[0], at: item.resumePosition)
    }

    var openingAvailable: Bool {
        selectedStream.opening?.stop != nil
    }

    func select(_ stream: VideoStream) {
        guard stream != selectedStream else { return }
        let position = player?.currentTime().seconds ?? 0
        selectedStream = stream
        load(stream: stream, at: position.isFinite ? position : 0)
    }

    /// Called from the error overlay: a fresh AVPlayerItem is prepared so a
    /// failed manifest can be retried without leaving the player screen.
    func retry() {
        load(stream: selectedStream, at: 0)
    }

    func skipOpening() {
        guard let stop = selectedStream.opening?.stop, stop.isFinite else { return }
        player?.seek(to: CMTime(seconds: stop, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func savePosition() {
        guard let player else { return }
        let seconds = player.currentTime().seconds
        guard seconds.isFinite else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        library.saveProgress(
            release: release,
            episode: episode,
            seconds: seconds,
            duration: duration.isFinite ? duration : 0
        )
    }

    func shutdown() {
        savePosition()
        player?.pause()
        removeObservers()
        player = nil
        state.reset()
        phase = state.phase
    }

    private func load(stream: VideoStream, at position: Double) {
        player?.pause()
        removeObservers()
        state.reset()
        phase = state.phase

        // HTTP headers via AVURLAsset options (key renamed in later SDKs; use string literal for compatibility)
        let headerKey = "AVURLAssetHTTPHeaderFieldsKey"
        let assetOptions: [String: Any] = stream.headers.isEmpty ? [:] : [headerKey: stream.headers]
        let asset = AVURLAsset(url: stream.url, options: assetOptions)
        let playerItem = AVPlayerItem(asset: asset)
        let titleMetadata = AVMutableMetadataItem()
        titleMetadata.identifier = AVMetadataIdentifier.commonIdentifierTitle
        titleMetadata.value = "\(release.title) — \(episode.name)" as NSString
        titleMetadata.extendedLanguageTag = "und"
        playerItem.externalMetadata = [titleMetadata]

        let player = AVPlayer(playerItem: playerItem)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.automaticallyWaitsToMinimizeStalling = true
        self.player = player
        observe(player: player, item: playerItem)

        if position > 1, position.isFinite {
            let target = CMTime(seconds: position, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        player.play()
        installTimeObserver(on: player)
        AnixraLog.player.debug("load host=\(stream.url.host ?? "-", privacy: .public) quality=\(stream.quality, privacy: .public) resume=\(Int(position), privacy: .public)")
    }

    private func observe(player: AVPlayer, item: AVPlayerItem) {
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let signal: PlayerSignal
            switch item.status {
            case .unknown:
                signal = .itemUnknown
            case .readyToPlay:
                signal = .itemReady
            case .failed:
                signal = .itemFailed(item.error?.localizedDescription ?? "Не удалось подготовить видеопоток")
            @unknown default:
                signal = .itemUnknown
            }
            Task { @MainActor [weak self] in self?.handle(signal) }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let signal: PlayerSignal
            switch player.timeControlStatus {
            case .paused:
                signal = .playbackPaused
            case .waitingToPlayAtSpecifiedRate:
                signal = .playbackWaiting
            case .playing:
                signal = .playbackPlaying
            @unknown default:
                signal = .playbackPaused
            }
            Task { @MainActor [weak self] in self?.handle(signal) }
        }

        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(
            forName: .AVPlayerItemPlaybackStalled,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.handle(.playbackWaiting) }
        })
        notificationTokens.append(center.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] notification in
            let message = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?
                .localizedDescription ?? "Воспроизведение прервано"
            Task { @MainActor [weak self] in self?.handle(.itemFailed(message)) }
        })
    }

    private func installTimeObserver(on player: AVPlayer) {
        let interval = CMTime(seconds: 5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] (_: CMTime) in
            Task { @MainActor [weak self] in self?.savePosition() }
        }
    }

    private func handle(_ signal: PlayerSignal) {
        state.apply(signal)
        phase = state.phase
        if case .failed(let message) = phase {
            AnixraLog.player.error("phase=failed reason=\(message, privacy: .public)")
        } else {
            AnixraLog.player.debug("phase=\(String(describing: self.phase), privacy: .public)")
        }
    }

    private func removeObservers() {
        itemObservation?.invalidate()
        itemObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        if let timeObserver {
            player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        for token in notificationTokens {
            NotificationCenter.default.removeObserver(token)
        }
        notificationTokens.removeAll()
    }

    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }
}

struct PlaybackItem: Identifiable {
    var id: String { episode.id }
    var release: AnimeRelease
    var episode: Episode
    var streams: [VideoStream]
    var resumePosition: Double
}

private struct AVPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.allowsPictureInPicturePlayback = true
        controller.player = player
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
        controller.allowsPictureInPicturePlayback = true
    }
}

struct NativePlayerView: View {
    let item: PlaybackItem
    @Environment(LocalLibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var manager: PlayerManager?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let manager, let player = manager.player {
                AVPlayerRepresentable(player: player)
                    .ignoresSafeArea()
                    .safeAreaInset(edge: .top) {
                        controls(manager)
                    }
            } else {
                ProgressView("Подготовка видео…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }

            if let manager {
                switch manager.phase {
                case .preparing:
                    PlayerStatusOverlay(
                        title: "Подготовка видео…",
                        message: "Проверяем поток и готовим плеер",
                        showsProgress: true,
                        retry: nil,
                        close: { dismiss() }
                    )
                case .stalled:
                    VStack {
                        Spacer()
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("Буферизация…")
                                .font(.footnote)
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 32)
                    }
                    .allowsHitTesting(false)
                case .failed(let message):
                    PlayerStatusOverlay(
                        title: "Не удалось воспроизвести",
                        message: message,
                        showsProgress: false,
                        retry: { manager.retry() },
                        close: { dismiss() }
                    )
                case .ready, .playing:
                    EmptyView()
                }
            }
        }
        .task {
            guard manager == nil else { return }
            manager = PlayerManager(item: item, library: library)
        }
        .onDisappear { manager?.shutdown() }
    }

    @ViewBuilder
    private func controls(_ manager: PlayerManager) -> some View {
        HStack {
            Button("Закрыть", systemImage: "xmark") {
                manager.savePosition()
                dismiss()
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)

            Spacer()

            if manager.openingAvailable {
                Button("Пропустить опенинг") { manager.skipOpening() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
            }

            Menu("Качество", systemImage: "slider.horizontal.3") {
                ForEach(manager.streams) { stream in
                    Button {
                        manager.select(stream)
                    } label: {
                        if stream == manager.selectedStream {
                            Label(stream.quality, systemImage: "checkmark")
                        } else {
                            Text(stream.quality)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}

private struct PlayerStatusOverlay: View {
    let title: String
    let message: String
    let showsProgress: Bool
    let retry: (() -> Void)?
    let close: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if showsProgress { ProgressView().tint(.white) }
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.75))
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                if let retry {
                    Button("Повторить", action: retry)
                        .buttonStyle(.borderedProminent)
                }
                Button("Закрыть", action: close)
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
        }
        .padding(24)
        .frame(maxWidth: 340)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(24)
    }
}
