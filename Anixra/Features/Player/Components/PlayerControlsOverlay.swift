import SwiftUI

/// Two gradients, never a solid black wash over the middle of the video.
struct PlayerScrim: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(0.75), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 180)
            Spacer(minLength: 0)
            LinearGradient(
                colors: [.clear, .black.opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 230)
        }
    }
}

struct PlayerControlsOverlay: View {
    let model: PlayerViewModel

    var body: some View {
        ZStack {
            PlayerScrim()
                .allowsHitTesting(false)
                .ignoresSafeArea()

            if model.controlsLocked {
                PlayerIconButton(
                    symbol: "lock.open",
                    label: "Разблокировать управление",
                    size: 24,
                    diameter: 56
                ) {
                    model.unlockControls()
                }
            } else {
                VStack(spacing: 0) {
                    PlayerTopBar(model: model)
                    Spacer(minLength: 0)
                    PlayerBottomBar(model: model)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

                PlayerCenterControls(model: model)
            }
        }
    }
}

struct PlayerTopBar: View {
    let model: PlayerViewModel
    @Environment(AppEnvironment.self) private var environment

    private var pip: PictureInPictureManager { environment.playback.pictureInPicture }

    var body: some View {
        HStack(spacing: 8) {
            PlayerIconButton(
                symbol: "chevron.left",
                label: "Закрыть плеер",
                backgroundOpacity: 0
            ) {
                model.requestClose()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(model.release.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle = model.episodeSubtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if pip.isPossible || pip.isActive {
                PlayerIconButton(
                    symbol: pip.isActive ? "pip.exit" : "pip.enter",
                    label: pip.isActive ? "Выйти из картинки в картинке" : "Картинка в картинке",
                    backgroundOpacity: 0
                ) {
                    pip.toggle()
                }
            }

            PlayerIconButton(
                symbol: "gearshape",
                label: "Настройки воспроизведения",
                backgroundOpacity: 0
            ) {
                model.open(.settings)
            }
        }
    }
}

struct PlayerBottomBar: View {
    let model: PlayerViewModel

    var body: some View {
        VStack(spacing: 4) {
            if model.openingSkipTarget != nil {
                Button {
                    model.skipOpening()
                } label: {
                    Label("Пропустить опенинг", systemImage: "forward.end.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
            }

            PlayerTimeline(model: model)

            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PlayerChip(
                            title: "Серии",
                            value: model.selectedEpisode.map { "\($0.position)" }
                        ) {
                            model.open(.episodes)
                        }
                        PlayerChip(title: "Озвучка", value: model.selectedDubber?.name) {
                            model.open(.dubbers)
                        }
                        PlayerChip(title: "Источник", value: model.selectedSource?.name) {
                            model.open(.sources)
                        }
                        PlayerChip(title: "Качество", value: model.selectedStream?.quality) {
                            model.open(.quality)
                        }
                    }
                }

                PlayerIconButton(
                    symbol: "lock.open",
                    label: "Заблокировать управление",
                    size: 17,
                    diameter: 40,
                    backgroundOpacity: 0
                ) {
                    model.lockControls()
                }

                if model.hasNextEpisode {
                    PlayerIconButton(
                        symbol: "forward.end.fill",
                        label: "Следующая серия",
                        size: 18,
                        diameter: 40,
                        backgroundOpacity: 0
                    ) {
                        model.playNext()
                    }
                }
            }
            .frame(height: 44)
        }
    }
}
