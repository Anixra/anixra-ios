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
    }

    func requestLandscape() {
        request(.landscapeRight)
    }

    private func request(_ mask: UIInterfaceOrientationMask) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            AnixraLog.player.debug("orientation update failed: \(error.localizedDescription, privacy: .public)")
        }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
}
