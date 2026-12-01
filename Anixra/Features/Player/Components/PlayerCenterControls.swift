import SwiftUI

/// Centered on the safe area, independent of the top and bottom bars.
struct PlayerCenterControls: View {
    let model: PlayerViewModel

    var body: some View {
        HStack(spacing: 28) {
            PlayerIconButton(
                symbol: "gobackward.10",
                label: "Назад 10 секунд",
                size: 24,
                diameter: 52
            ) {
                model.seek(by: -10)
            }

            centralButton

            PlayerIconButton(
                symbol: "goforward.10",
                label: "Вперёд 10 секунд",
                size: 24,
                diameter: 52
            ) {
                model.seek(by: 10)
            }
        }
    }

    @ViewBuilder
    private var centralButton: some View {
        if model.isBuffering && model.phase == .ready {
            ZStack {
                Circle().fill(Color.black.opacity(0.4))
                ProgressView().tint(.white)
            }
            .frame(width: 68, height: 68)
            .accessibilityLabel("Буферизация")
        } else {
            PlayerIconButton(
                symbol: model.isPlaying ? "pause.fill" : "play.fill",
                label: model.isPlaying ? "Пауза" : "Воспроизвести",
                size: 30,
                diameter: 68,
                backgroundOpacity: 0.4
            ) {
                model.togglePlayPause()
            }
        }
    }
}
