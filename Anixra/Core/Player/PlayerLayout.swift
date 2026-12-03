import CoreGraphics
import UIKit

/// Geometry of the two player compositions. Plain values, so the rules can be
/// tested without SwiftUI: portrait keeps a 16:9 video at the top edge and
/// puts the parameters below it, landscape uses the whole screen.
struct PlayerLayoutMetrics: Equatable, Sendable {
    let size: CGSize
    let safeAreaTop: CGFloat
    let safeAreaLeft: CGFloat
    let safeAreaRight: CGFloat
    let safeAreaBottom: CGFloat

    var isLandscape: Bool { size.width > size.height }

    var videoRect: CGRect {
        guard !isLandscape else { return CGRect(origin: .zero, size: size) }
        let height = min(size.width * 9 / 16, size.height * 0.5)
        return CGRect(x: 0, y: 0, width: size.width, height: height)
    }

    var infoRect: CGRect {
        guard !isLandscape else { return .zero }
        let video = videoRect
        return CGRect(
            x: 0,
            y: video.maxY,
            width: size.width,
            height: max(size.height - video.maxY, 0)
        )
    }

    /// Content insets for the controls: the island on top, the home indicator
    /// at the bottom, and the notch sides in landscape.
    var controlsInsets: PlayerEdgeInsets {
        if isLandscape {
            return PlayerEdgeInsets(
                top: 8,
                leading: safeAreaLeft + 20,
                bottom: 8,
                trailing: safeAreaRight + 20
            )
        }
        return PlayerEdgeInsets(
            top: safeAreaTop + 8,
            leading: 20,
            bottom: 12,
            trailing: 20
        )
    }

    /// The info section sits under the video and keeps clear of the home
    /// indicator; the top inset is already handled by the video rect.
    var infoInsets: PlayerEdgeInsets {
        PlayerEdgeInsets(top: 14, leading: 16, bottom: safeAreaBottom + 12, trailing: 16)
    }
}

struct PlayerEdgeInsets: Equatable, Sendable {
    var top: CGFloat
    var leading: CGFloat
    var bottom: CGFloat
    var trailing: CGFloat
}

/// The real window insets. A `GeometryReader` that ignores the safe area
/// reports zero insets, so the player reads them from the key window once per
/// layout pass instead of guessing a fixed island height.
@MainActor
enum PlayerSafeArea {
    static var insets: UIEdgeInsets {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let window = windowScene.windows.first(where: { $0.isKeyWindow }) {
                return window.safeAreaInsets
            }
        }
        return .zero
    }
}
