import AVFoundation
import ImageIO
import Nuke
import NukeUI
import SwiftUI
import UIKit

/// Muted, non-interrupting looping MP4/WebM layer used for animated profile/channel avatars,
/// profile/channel covers, and Discover "Интересное" banners. Automatically pauses when moved
/// off-screen and tears down cleanly when dismantled.
struct LoopingMediaVideoView: UIViewRepresentable {
    let url: URL

    @MainActor
    final class PlayerContainerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }

        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var readyObservation: NSKeyValueObservation?
        private(set) var currentURL: URL?

        override var intrinsicContentSize: CGSize {
            CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            clipsToBounds = true
            isUserInteractionEnabled = false
            alpha = 0
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.backgroundColor = UIColor.clear.cgColor
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                queuePlayer?.pause()
            } else if currentURL != nil {
                queuePlayer?.play()
            }
        }

        func configure(url: URL) {
            ensureNonInterruptingAudioSession()
            guard currentURL != url else {
                if window != nil { queuePlayer?.play() }
                return
            }
            teardown()
            currentURL = url
            alpha = 0

            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = 2.0
            let player = AVQueuePlayer()
            player.isMuted = true
            player.volume = 0
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.automaticallyWaitsToMinimizeStalling = true
            player.audiovisualBackgroundPlaybackPolicy = .pauses
            player.appliesMediaSelectionCriteriaAutomatically = false

            let looper = AVPlayerLooper(player: player, templateItem: item)
            self.queuePlayer = player
            self.looper = looper
            playerLayer.player = player

            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    UIView.animate(withDuration: 0.22) {
                        self.alpha = 1
                    }
                }
            }

            if window != nil {
                player.play()
            }
        }

        func teardown() {
            readyObservation?.invalidate()
            readyObservation = nil
            queuePlayer?.pause()
            looper?.disableLooping()
            looper = nil
            queuePlayer?.removeAllItems()
            queuePlayer = nil
            playerLayer.player = nil
            currentURL = nil
            alpha = 0
        }

        private func ensureNonInterruptingAudioSession() {
            let session = AVAudioSession.sharedInstance()
            guard session.category != .playback else { return }
            try? session.setCategory(.ambient, options: .mixWithOthers)
        }
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(url: url)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.configure(url: url)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PlayerContainerView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: ()) {
        uiView.teardown()
    }
}

/// Off-main-actor ImageIO multi-frame decoder for animated GIF / APNG / WebP payloads.
enum AnimatedImageDecoder {
    nonisolated static func isLikelyAnimatedURL(_ url: URL?) -> Bool {
        guard let url else { return false }
        let ext = url.pathExtension.lowercased()
        if ext == "gif" || ext == "webp" || ext == "apng" {
            return true
        }
        return url.absoluteString.lowercased().contains(".gif")
    }

    nonisolated static func loadAnimatedUIImage(from url: URL, maxPixelSize: CGFloat = 512) async -> UIImage? {
        guard let (data, _) = try? await ImagePipeline.shared.data(for: url),
              !Task.isCancelled else {
            return nil
        }
        return decodeAnimatedUIImage(from: data, maxPixelSize: maxPixelSize)
    }

    nonisolated static func decodeAnimatedUIImage(from data: Data, maxPixelSize: CGFloat = 512) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return nil }

        let sampleStep = count > 48 ? 2 : 1
        var frames: [UIImage] = []
        frames.reserveCapacity(count / sampleStep)
        var totalDuration: TimeInterval = 0

        for index in stride(from: 0, to: count, by: sampleStep) {
            let options: [CFString: Any] = [
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ]
            let cgImage = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, index, nil)
            if let cgImage {
                frames.append(UIImage(cgImage: cgImage))
                totalDuration += frameDelay(source: source, index: index) * Double(sampleStep)
            }
        }

        guard frames.count > 1 else { return frames.first }
        let clampedDuration = max(0.25, totalDuration)
        return UIImage.animatedImage(with: frames, duration: clampedDuration)
    }

    private nonisolated static func frameDelay(source: CGImageSource, index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.1
        }
        let container = (properties[kCGImagePropertyGIFDictionary] as? [CFString: Any])
            ?? (properties[kCGImagePropertyWebPDictionary] as? [CFString: Any])
            ?? (properties[kCGImagePropertyPNGDictionary] as? [CFString: Any])
        let unclamped = container?[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        let clamped = container?[kCGImagePropertyGIFDelayTime] as? Double
        let raw = unclamped ?? clamped ?? 0.1
        return raw < 0.02 ? 0.1 : raw
    }
}

/// UIKit container playing a decoded animated `UIImage` with aspect-fill geometry.
private struct AnimatedUIImageView: UIViewRepresentable {
    let image: UIImage

    /// Plain `UIView` host: a bare `UIImageView` would report its bitmap size
    /// as intrinsic content size and blow up the SwiftUI layout.
    final class Container: UIView {
        let imageView = UIImageView()

        override var intrinsicContentSize: CGSize {
            CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            clipsToBounds = true
            isUserInteractionEnabled = false
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            addSubview(imageView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            imageView.frame = bounds
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                imageView.stopAnimating()
            } else if imageView.image?.images?.isEmpty == false {
                imageView.startAnimating()
            }
        }
    }

    func makeUIView(context: Context) -> Container {
        let view = Container(frame: .zero)
        view.imageView.image = image
        return view
    }

    func updateUIView(_ uiView: Container, context: Context) {
        if uiView.imageView.image !== image {
            uiView.imageView.image = image
            if uiView.window != nil {
                uiView.imageView.startAnimating()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Container, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }
}

/// Renders either a multi-frame animated GIF/WebP/APNG (when power saving and Reduce Motion
/// allow motion) or falls back cleanly to `PosterImage`. Zero animation frame overhead when
/// static; always constrained to parent bounds with `scaledToFill` + `clipped`.
struct AnimatedOrStaticImage: View {
    let url: URL?
    var allowsAnimation: Bool = true
    var maxPixelSize: CGFloat = 480

    @Environment(AppEnvironment.self) private var environment: AppEnvironment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animatedImage: UIImage?

    private var motionAllowed: Bool {
        allowsAnimation && !reduceMotion && !(environment?.settings.isPowerSavingActive ?? false)
    }

    var body: some View {
        Color.clear
            .overlay { PosterImage(url: url) }
            .overlay {
                if motionAllowed, let animatedImage {
                    AnimatedUIImageView(image: animatedImage)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
        .task(id: "\(url?.absoluteString ?? ""):\(motionAllowed)") {
            guard motionAllowed, let url else {
                animatedImage = nil
                return
            }
            // Fast path: skip raw byte decoding unless the URL looks animated.
            guard AnimatedImageDecoder.isLikelyAnimatedURL(url) else {
                animatedImage = nil
                return
            }
            let decoded = await AnimatedImageDecoder.loadAnimatedUIImage(from: url, maxPixelSize: maxPixelSize)
            guard !Task.isCancelled else { return }
            animatedImage = decoded
        }
    }
}
