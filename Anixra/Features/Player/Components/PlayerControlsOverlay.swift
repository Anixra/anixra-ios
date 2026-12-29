import SwiftUI

/// Two gradients, never a solid black wash over the middle of the video. The
/// heights follow the video surface, so the portrait 16:9 area is not covered
/// by a landscape-sized scrim.
struct PlayerScrim: View {
    var compact = false

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let topHeight = compact ? height * 0.38 : min(120, height * 0.30)
            let bottomHeight = compact ? height * 0.36 : min(140, height * 0.34)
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

                PlayerCenterControls(model: model, showsEpisodeNavigation: compact)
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

    /// The overlay is created with `compact == true` only for the portrait
    /// composition, so this is the same orientation rule the layout uses.
    private var isLandscape: Bool { !compact }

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

            if isLandscape {
                PlayerIconButton(
                    symbol: model.preferences.fillsScreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    label: model.preferences.fillsScreen
                        ? "Показать кадр целиком"
                        : "Растянуть видео на весь экран",
                    backgroundOpacity: 0
                ) {
                    model.toggleFillsScreen()
                }
            } else {
                // Portrait keeps the lock in the player chrome: the info
                // section under the video holds content only.
                PlayerIconButton(
                    symbol: "lock.fill",
                    label: "Заблокировать управление",
                    backgroundOpacity: 0
                ) {
                    model.lockControls()
                }
            }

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

            if model.preferences.showAirPlayButton {
                PlayerRoutePicker()
                    .frame(width: 44, height: 44)
                    .accessibilityLabel("AirPlay")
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
        VStack(spacing: 6) {
            if !compact, let skip = model.skipKind {
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        model.skipCurrentMark()
                    } label: {
                        Label(model.skipButtonTitle, systemImage: skip.symbol)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.accentColor.opacity(0.92), in: Capsule())
                            .overlay {
                                Capsule().stroke(.white.opacity(0.28), lineWidth: 0.75)
                            }
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }
            } else if !compact, model.snapshot.duration == 0 || model.snapshot.currentTime < model.snapshot.duration - 20 {
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        model.skipOpening()
                    } label: {
                        Label("Пропустить +\(model.effectiveRewindSeconds) с", systemImage: "forward.fill")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Color.black.opacity(0.72), in: Capsule())
                            .overlay {
                                Capsule().stroke(.white.opacity(0.28), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                }
            }

            PlayerTimeline(model: model)

            if !compact {
                HStack(spacing: 8) {
                    ScrollView(.horizontal) {
                        PlayerParameterChips(model: model)
                    }
                    .scrollIndicators(.hidden)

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
