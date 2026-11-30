import AVFoundation
import AVKit
import SwiftUI

@Observable
@MainActor
final class PlayerManager {
    private(set) var player: AVPlayer?
    private(set) var selectedStream: VideoStream
    let streams: [VideoStream]

    @ObservationIgnored private var timeObserver: Any?
    private let release: AnimeRelease
    private let episode: Episode
    private let library: LocalLibraryStore

    init(item: PlaybackItem, library: LocalLibraryStore) {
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
        load(stream: stream, at: position)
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
        if let timeObserver {
            player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        player?.pause()
        player = nil
    }

    private func load(stream: VideoStream, at position: Double) {
        if let timeObserver {
            player?.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        // HTTP headers via AVURLAsset options (key renamed in later SDKs; use string literal for compatibility)
        let headerKey = "AVURLAssetHTTPHeaderFieldsKey"
        let assetOptions: [String: Any] = stream.headers.isEmpty ? [:] : [headerKey: stream.headers]
        let asset = AVURLAsset(url: stream.url, options: assetOptions)
        let playerItem = AVPlayerItem(asset: asset)
        // NowPlaying metadata via AVMetadataIdentifier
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
        if position > 1, position.isFinite {
            let target = CMTime(seconds: position, preferredTimescale: 600)
            let zero = CMTime.zero
            player.seek(to: target, toleranceBefore: zero, toleranceAfter: zero)
        }
        player.play()
        let interval = CMTime(seconds: 5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] (_: CMTime) in
            self?.savePosition()
        }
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
        controller.player = player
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
            } else {
                ProgressView("Загрузка видео…")
                    .tint(.white)
                    .foregroundStyle(.white)
            }
        }
        .task {
            guard manager == nil else { return }
            manager = PlayerManager(item: item, library: library)
        }
        .onDisappear { manager?.shutdown() }
    }
}
