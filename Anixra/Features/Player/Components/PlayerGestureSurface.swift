import SwiftUI
import UIKit

/// Single tap toggles the controls. Double tap follows the thirds rule: left
/// rewinds, right forwards (accumulating across rapid taps), center plays or
/// pauses. Holding triggers temporary `2×` speed boost; pinching toggles
/// aspect-fill in landscape; vertical drags adjust screen brightness (left)
/// and video volume (right). Every gesture honors `PlaybackPreferences`.
struct PlayerGestureSurface: View {
    private enum VerticalDragSide {
        case brightness
        case volume
    }

    let model: PlayerViewModel
    @GestureState private var isBoosting = false
    @State private var activeVerticalSide: VerticalDragSide?
    @State private var verticalDragBaseline: Double = 0.5

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .contentShape(Rectangle())
                .gesture(doubleTap(in: proxy.size).exclusively(before: singleTap))
                .simultaneousGesture(longPressBoost)
                .simultaneousGesture(pinchToFill)
                .simultaneousGesture(verticalControlDrag(in: proxy.size))
        }
        .allowsHitTesting(model.activePanel == nil && !model.controlsLocked)
        .onChange(of: isBoosting) { _, active in
            if active && !model.preferences.longPressSpeedBoostEnabled { return }
            model.setSpeedBoost(active)
        }
    }

    private func doubleTap(in size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2).onEnded { value in
            guard model.preferences.doubleTapSeekEnabled else {
                model.toggleControls()
                return
            }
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
                    state = model.preferences.longPressSpeedBoostEnabled
                default:
                    state = false
                }
            }
    }

    private var pinchToFill: some Gesture {
        MagnifyGesture().onEnded { value in
            guard model.preferences.pinchToFillEnabled else { return }
            if value.magnification > 1.12, !model.preferences.fillsScreen {
                model.toggleFillsScreen()
            } else if value.magnification < 0.88, model.preferences.fillsScreen {
                model.toggleFillsScreen()
            }
        }
    }

    private func verticalControlDrag(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                guard model.preferences.brightnessVolumeGesturesEnabled,
                      !isBoosting,
                      size.width > 0,
                      size.height > 0 else { return }

                if activeVerticalSide == nil {
                    guard abs(value.translation.height) >= 16,
                          abs(value.translation.height) > abs(value.translation.width) * 1.25 else {
                        return
                    }
                    if value.startLocation.x < size.width * 0.5 {
                        activeVerticalSide = .brightness
                        let brightness = activeWindowScene()?.screen.brightness ?? 0.5
                        verticalDragBaseline = Double(brightness)
                    } else {
                        activeVerticalSide = .volume
                        verticalDragBaseline = model.currentVolume
                    }
                }

                guard let side = activeVerticalSide else { return }
                let span = max(Double(size.height) * 0.65, 160)
                let delta = -Double(value.translation.height) / span
                let target = min(max(verticalDragBaseline + delta, 0), 1)
                switch side {
                case .brightness:
                    activeWindowScene()?.screen.brightness = CGFloat(target)
                    model.showBrightnessGestureFeedback(target)
                case .volume:
                    model.adjustVolumeByGesture(target)
                }
            }
            .onEnded { _ in
                activeVerticalSide = nil
            }
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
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
