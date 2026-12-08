import UIKit

/// The app is portrait everywhere except the player. UIKit asks the app
/// delegate which orientations a window supports; the player flips that mask
/// for its lifetime and asks the scene to rotate with `requestGeometryUpdate`.
@MainActor
final class OrientationController {
    static let shared = OrientationController()

    private(set) var allowsLandscape = false

    private init() {}

    var supportedOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return .all
        }
        return allowsLandscape ? .allButUpsideDown : .portrait
    }

    func enterPlayer() {
        allowsLandscape = true
        request(.allButUpsideDown)
    }

    func exitPlayer() {
        allowsLandscape = false
        request(.portrait)
        Task { @MainActor in
            for delay in [120, 320] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !allowsLandscape, isLandscape else { return }
                request(.portrait)
            }
        }
    }

    /// Screenshot hook only: the player is portrait-first, and this is how CI
    /// proves the landscape composition. The mask flips on the same run loop
    /// turn the player appears, and a rotation asked for in that turn is
    /// dropped, so ask again once the mask is in place and the cover settled.
    func requestLandscape() {
        Task { @MainActor in
            for delay in [0, 350, 700] {
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(delay))
                }
                guard !isLandscape else { return }
                request(.landscapeRight)
            }
        }
    }

    var isLandscape: Bool {
        activeScene?.interfaceOrientation.isLandscape ?? false
    }

    private var activeScene: UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }

    private func request(_ mask: UIInterfaceOrientationMask) {
        guard let scene = activeScene else { return }
        // The system reads the supported set before it honours the request,
        // including any presented full-screen cover (e.g. the video player).
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            var presented = window.rootViewController?.presentedViewController
            while let controller = presented {
                controller.setNeedsUpdateOfSupportedInterfaceOrientations()
                presented = controller.presentedViewController
            }
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            AnixraLog.player.debug("orientation update failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
