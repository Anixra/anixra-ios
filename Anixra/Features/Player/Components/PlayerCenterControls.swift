import SwiftUI

/// Centered on the safe area, independent of the top and bottom bars.
///
/// In portrait the transport row also steps between episodes. That is the one
/// place the next-episode action lives there: the info section under the video
/// holds content only, so it never repeats a player control.
struct PlayerCenterControls: View {
    let model: PlayerViewModel
    var showsEpisodeNavigation = false

    var body: some View {
        HStack(spacing: showsEpisodeNavigation ? 16 : 28) {
            if showsEpisodeNavigation {
                PlayerIconButton(
                    symbol: "backward.end.fill",
                    label: "Предыдущая серия",
                    size: 20,
                    diameter: 44,
                    isEnabled: model.hasPreviousEpisode,
                    hint: model.hasPreviousEpisode ? nil : "Это первая серия"
                ) {
                    model.playPrevious()
                }
            }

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

            if showsEpisodeNavigation {
                PlayerIconButton(
                    symbol: "forward.end.fill",
                    label: "Следующая серия",
                    size: 20,
                    diameter: 44,
                    isEnabled: model.hasNextEpisode,
                    hint: model.hasNextEpisode ? nil : "Это последняя серия"
                ) {
                    model.playNext()
                }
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
