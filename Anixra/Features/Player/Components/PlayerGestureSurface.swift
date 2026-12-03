import SwiftUI

/// Single tap toggles the controls. Double tap follows the thirds rule: left
/// rewinds, right forwards (accumulating across rapid taps), center plays or
/// pauses. Holding triggers temporary `2×` speed boost; pinching toggles
/// aspect-fill in landscape.
struct PlayerGestureSurface: View {
    let model: PlayerViewModel
    @GestureState private var isBoosting = false

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .gesture(doubleTap(in: proxy.size).exclusively(before: singleTap))
                .simultaneousGesture(longPressBoost)
                .simultaneousGesture(pinchToFill)
        }
        .allowsHitTesting(model.activePanel == nil && !model.controlsLocked)
        .onChange(of: isBoosting) { _, active in
            model.setSpeedBoost(active)
        }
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

    private var longPressBoost: some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isBoosting) { value, state, _ in
                switch value {
                case .second(true, _):
                    state = true
                default:
                    state = false
                }
            }
    }

    private var pinchToFill: some Gesture {
        MagnifyGesture().onEnded { value in
            if value.magnification > 1.12, !model.preferences.fillsScreen {
                model.toggleFillsScreen()
            } else if value.magnification < 0.88, model.preferences.fillsScreen {
                model.toggleFillsScreen()
            }
        }
    }

    private func handleDoubleTap(at x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let step = Double(model.preferences.seekStepSeconds)
        let third = width / 3
        if x < third {
            model.seekByGesture(seconds: -step)
        } else if x > width - third {
            model.seekByGesture(seconds: step)
        } else {
            model.togglePlayPauseByGesture()
        }
    }
}
