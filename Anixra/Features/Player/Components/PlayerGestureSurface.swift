import SwiftUI

/// Single tap toggles the controls. Double tap follows the thirds rule: left
/// rewinds, right forwards, center plays or pauses. The two recognizers are
/// exclusive, so a double tap never also fires the single tap and wakes the
/// controls — the same split YouTube uses.
struct PlayerGestureSurface: View {
    let model: PlayerViewModel

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .gesture(doubleTap(in: proxy.size).exclusively(before: singleTap))
        }
        .allowsHitTesting(model.activePanel == nil && !model.controlsLocked)
    }

    private func doubleTap(in size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2).onEnded { value in
            handleDoubleTap(at: value.location.x, width: size.width)
        }
    }

    private var singleTap: some Gesture {
        SpatialTapGesture(count: 1).onEnded { _ in
            model.toggleControls()
        }
    }

    private func handleDoubleTap(at x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let third = width / 3
        if x < third {
            model.seekByGesture(seconds: -10)
        } else if x > width - third {
            model.seekByGesture(seconds: 10)
        } else {
            model.togglePlayPauseByGesture()
        }
    }
}
