import AVFoundation
import CoreGraphics
import UIKit

/// Geometry of the two player compositions. Plain values, so the rules can be
/// tested without SwiftUI.
///
/// Portrait keeps a 16:9 video below the island and puts the parameters under
/// it. Landscape covers the whole screen in both modes, and only the gravity
/// changes: the normal mode fits the complete 16:9 frame (the screen is wider
/// than 16:9, so the bars are symmetric on the sides and nothing is cut off),
/// the «на весь экран» mode crops the picture to fill every pixel. The controls
/// stay inside the safe area either way.
struct PlayerLayoutMetrics: Equatable, Sendable {
    let size: CGSize
    let safeAreaTop: CGFloat
    let safeAreaLeft: CGFloat
    let safeAreaRight: CGFloat
    let safeAreaBottom: CGFloat
    /// Landscape only: crop the picture to fill the screen instead of fitting
    /// the whole frame. Toggled by the player button.
    var fillsScreen: Bool = false

    var isLandscape: Bool { size.width > size.height }

    /// The layer covers the whole screen in landscape; the gravity decides
    /// whether the picture is fitted or cropped. Portrait always fits the exact
    /// 16:9 frame, so it never shows bars.
    var videoGravity: AVLayerVideoGravity {
        guard isLandscape else { return .resizeAspect }
        return fillsScreen ? .resizeAspectFill : .resizeAspect
    }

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
        // Landscape is edge to edge: the picture must never leave a black strip
        // at the bottom or shift up to make room for the home indicator.
        guard !isLandscape else { return CGRect(origin: .zero, size: size) }
        // The island and the status bar sit above the video in portrait.
        let available = max(size.height - safeAreaTop, 0)
        let height = min(size.width * 9 / 16, available * 0.5)
        return CGRect(x: 0, y: safeAreaTop, width: size.width, height: height)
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
    /// whether the video is expanded or not, so no button can drift past the
    /// rounded corners or under the home indicator.
    var controlsInsets: PlayerEdgeInsets {
        PlayerEdgeInsets(
            top: safeAreaTop + 8,
            leading: safeAreaLeft + 20,
            bottom: safeAreaBottom + 8,
            trailing: safeAreaRight + 20
        )
    }

    /// The portrait controls live inside the video rect, which already starts
    /// below the island, so they only need a small edge padding.
    var videoControlsInsets: PlayerEdgeInsets {
        PlayerEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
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
