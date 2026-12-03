import AVFoundation
import AVKit
import Foundation
import Observation

/// System Picture in Picture for the custom player. The controller is bound to
/// the `AVPlayerLayer` of `PlayerSurface`, which stays alive as long as the
/// playback session does.
@Observable
@MainActor
final class PictureInPictureManager: NSObject, AVPictureInPictureControllerDelegate {
    private(set) var isPossible = false
    private(set) var isActive = false
    private(set) var lastError: String?

    var onRestoreInterface: (() -> Void)?
    var onStopped: (() -> Void)?

    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var possibleObservation: NSKeyValueObservation?

    private(set) var canStartAutomatically = false

    func setCanStartAutomatically(_ value: Bool) {
        canStartAutomatically = value
        controller?.canStartPictureInPictureAutomaticallyFromInline = value
    }

    func configure(layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        if let controller, controller.playerLayer === layer { return }

        possibleObservation?.invalidate()
        controller?.stopPictureInPicture()
        controller?.delegate = nil
        isPossible = false
        isActive = false

        guard let controller = AVPictureInPictureController(playerLayer: layer) else { return }
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = canStartAutomatically
        self.controller = controller

        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            let value = controller.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                self?.isPossible = value
            }
        }
    }

    func start() {
        guard let controller else { return }
        guard controller.isPictureInPicturePossible else { return }
        lastError = nil
        controller.startPictureInPicture()
    }

    func stop() {
        guard let controller, controller.isPictureInPictureActive else { return }
        controller.stopPictureInPicture()
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            start()
        }
    }

    func reset() {
        possibleObservation?.invalidate()
        possibleObservation = nil
        controller?.stopPictureInPicture()
        controller?.delegate = nil
        controller = nil
        isPossible = false
        isActive = false
    }

    // MARK: - AVPictureInPictureControllerDelegate

    // AVKit delivers these callbacks on the main thread but declares the
    // requirements as nonisolated. `assumeIsolated` states that fact instead of
    // hopping and capturing the non-Sendable completion handler in a Task.
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            isActive = true
            lastError = nil
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        MainActor.assumeIsolated {
            isActive = false
            onStopped?()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        let message = error.localizedDescription
        MainActor.assumeIsolated {
            isActive = false
            lastError = message
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        // The handler is not Sendable, so it is invoked here, outside the
        // isolated closure; only the state mutation runs on the main actor.
        let restored = MainActor.assumeIsolated { () -> Bool in
            guard let onRestoreInterface else { return false }
            onRestoreInterface()
            return true
        }
        completionHandler(restored)
    }
}
