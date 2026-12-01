import SwiftUI

/// A single tap toggles the controls. Double taps follow the thirds rule:
/// left rewinds, right forwards, center plays or pauses.
struct PlayerGestureSurface: View {
    let model: PlayerViewModel

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .highPriorityGesture(
                    SpatialTapGesture(count: 2).onEnded { value in
                        handleDoubleTap(at: value.location.x, width: proxy.size.width)
                    }
                )
                .onTapGesture {
                    model.toggleControls()
                }
        }
        .allowsHitTesting(model.activePanel == nil && !model.controlsLocked)
    }

    private func handleDoubleTap(at x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let third = width / 3
        if x < third {
            model.seek(by: -10)
        } else if x > width - third {
            model.seek(by: 10)
        } else {
            model.togglePlayPause()
        }
    }
}
