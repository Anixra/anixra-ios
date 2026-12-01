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

        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] controller, _ in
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

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
        lastError = nil
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = false
        onStopped?()
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        isActive = false
        lastError = error.localizedDescription
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        guard let onRestoreInterface else {
            completionHandler(false)
            return
        }
        onRestoreInterface()
        completionHandler(true)
    }
}
