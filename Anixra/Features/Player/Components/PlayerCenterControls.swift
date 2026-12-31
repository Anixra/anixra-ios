import SwiftUI

/// Centered transport cluster wrapped in a `GlassEffectContainer` so sibling
/// Liquid Glass controls blend cleanly during transitions and interactions.
struct PlayerCenterControls: View {
    let model: PlayerViewModel
    var showsEpisodeNavigation = false

    private var seekStep: Int {
        model.preferences.seekStepSeconds
    }

    private var backwardSymbol: String {
        [5, 10, 15, 30].contains(seekStep) ? "gobackward.\(seekStep)" : "gobackward"
    }

    private var forwardSymbol: String {
        [5, 10, 15, 30].contains(seekStep) ? "goforward.\(seekStep)" : "goforward"
    }

    var body: some View {
        GlassEffectContainer(spacing: showsEpisodeNavigation ? 14 : 24) {
            HStack(spacing: showsEpisodeNavigation ? 14 : 24) {
                if showsEpisodeNavigation {
                    PlayerIconButton(
                        symbol: "backward.end.fill",
                        label: "Предыдущая серия",
                        size: 18,
                        diameter: 44,
                        isEnabled: model.hasPreviousEpisode,
                        hint: model.hasPreviousEpisode ? nil : "Это первая серия"
                    ) {
                        AnixraHaptics.playerAction()
                        model.playPrevious()
                    }
                }

                PlayerIconButton(
                    symbol: backwardSymbol,
                    label: "Назад \(seekStep) секунд",
                    size: 22,
                    diameter: 52
                ) {
                    AnixraHaptics.playerAction()
                    model.seek(by: -Double(seekStep))
                }

                centralButton

                PlayerIconButton(
                    symbol: forwardSymbol,
                    label: "Вперёд \(seekStep) секунд",
                    size: 22,
                    diameter: 52
                ) {
                    AnixraHaptics.playerAction()
                    model.seek(by: Double(seekStep))
                }

                if showsEpisodeNavigation {
                    PlayerIconButton(
                        symbol: "forward.end.fill",
                        label: "Следующая серия",
                        size: 18,
                        diameter: 44,
                        isEnabled: model.hasNextEpisode,
                        hint: model.hasNextEpisode ? nil : "Это последняя серия"
                    ) {
                        AnixraHaptics.playerAction()
                        model.playNext()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var centralButton: some View {
        if model.isBuffering && model.phase == .ready {
            ProgressView()
                .tint(.white)
                .frame(width: 68, height: 68)
                .glassEffect(.regular, in: .circle)
                .accessibilityLabel("Буферизация")
        } else {
            PlayerIconButton(
                symbol: model.isPlaying ? "pause.fill" : "play.fill",
                label: model.isPlaying ? "Пауза" : "Воспроизвести",
                size: 28,
                diameter: 68
            ) {
                AnixraHaptics.playerAction()
                model.togglePlayPause()
            }
        }
    }
}
