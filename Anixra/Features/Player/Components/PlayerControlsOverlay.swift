import SwiftUI

/// Two gradients, never a solid black wash over the middle of the video. The
/// heights follow the video surface, so the portrait 16:9 area is not covered
/// by a landscape-sized scrim.
struct PlayerScrim: View {
    var compact = false

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let topHeight = compact ? height * 0.42 : min(180, height * 0.35)
            let bottomHeight = compact ? height * 0.54 : min(230, height * 0.4)
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.75), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: topHeight)
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.9)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: bottomHeight)
            }
        }
    }
}

struct PlayerControlsOverlay: View {
    let model: PlayerViewModel
    var compact = false
    var insets = PlayerEdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20)

    var body: some View {
        ZStack {
            PlayerScrim(compact: compact)
                .allowsHitTesting(false)
                .ignoresSafeArea(edges: compact ? [] : .all)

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
                    PlayerTopBar(model: model, compact: compact)
                    Spacer(minLength: 0)
                    PlayerBottomBar(model: model, compact: compact)
                }
                .padding(.top, insets.top)
                .padding(.bottom, insets.bottom)
                .padding(.leading, insets.leading)
                .padding(.trailing, insets.trailing)

                PlayerCenterControls(model: model)
            }
        }
    }
}

struct PlayerTopBar: View {
    let model: PlayerViewModel
    var compact = false
    @Environment(AppEnvironment.self) private var environment

    private var pip: PictureInPictureManager { environment.playback.pictureInPicture }

    private var canUsePiP: Bool { pip.isPossible || pip.isActive }

    var body: some View {
        HStack(spacing: 8) {
            PlayerIconButton(
                symbol: "chevron.left",
                label: "Закрыть плеер",
                backgroundOpacity: 0
            ) {
                model.requestClose()
            }

            if !compact {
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
            }

            Spacer(minLength: 8)

            PlayerIconButton(
                symbol: pip.isActive ? "pip.exit" : "pip.enter",
                label: pip.isActive ? "Выйти из картинки в картинке" : "Картинка в картинке",
                backgroundOpacity: 0,
                isEnabled: canUsePiP,
                hint: canUsePiP
                    ? nil
                    : "Недоступно, пока видео готовится или поток не поддерживает PiP"
            ) {
                pip.toggle()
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
    var compact = false

    var body: some View {
        VStack(spacing: 4) {
            if !compact, model.openingSkipTarget != nil {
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

            if !compact {
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        PlayerParameterChips(model: model)
                    }

                    PlayerIconButton(
                        symbol: "lock.fill",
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
}
