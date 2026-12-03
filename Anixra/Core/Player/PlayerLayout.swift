import CoreGraphics
import UIKit

/// Geometry of the two player compositions. Plain values, so the rules can be
/// tested without SwiftUI.
///
/// The picture is always edge to edge: portrait starts at the very top edge
/// with the island floating over it, landscape fills the whole screen. Only
/// the controls stay inside the safe area, so no button drifts under the
/// island, the rounded corners or the home indicator.
struct PlayerLayoutMetrics: Equatable, Sendable {
    let size: CGSize
    let safeAreaTop: CGFloat
    let safeAreaLeft: CGFloat
    let safeAreaRight: CGFloat
    let safeAreaBottom: CGFloat

    var isLandscape: Bool { size.width > size.height }

    /// The rectangle the system says is fully visible.
    var safeRect: CGRect {
        CGRect(
            x: safeAreaLeft,
            y: safeAreaTop,
            width: max(size.width - safeAreaLeft - safeAreaRight, 0),
            height: max(size.height - safeAreaTop - safeAreaBottom, 0)
        )
    }

    var videoRect: CGRect {
        guard !isLandscape else {
            return CGRect(origin: .zero, size: size)
        }
        // A clean 16:9 rectangle from the top edge: the island floats over the
        // picture instead of pushing it down with a black band.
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

    /// Content insets for the controls. They always stay inside the safe area,
    /// whether the video is edge to edge or not, so no button can drift past
    /// the rounded corners or under the home indicator.
    var controlsInsets: PlayerEdgeInsets {
        PlayerEdgeInsets(
            top: safeAreaTop + 8,
            leading: safeAreaLeft + 20,
            bottom: safeAreaBottom + 8,
            trailing: safeAreaRight + 20
        )
    }

    /// The portrait controls live inside the video rect, which now starts at
    /// the very top of the screen, so they clear the island themselves.
    var videoControlsInsets: PlayerEdgeInsets {
        PlayerEdgeInsets(top: safeAreaTop + 10, leading: 16, bottom: 10, trailing: 16)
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
