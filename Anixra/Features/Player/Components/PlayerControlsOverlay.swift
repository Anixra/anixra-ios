import SwiftUI

/// Two subtle edge gradients so white controls remain legible without dimming
/// the middle of the video frame.
struct PlayerScrim: View {
    var compact = false

    var body: some View {
        GeometryReader { proxy in
            let height = max(proxy.size.height, 1)
            let topHeight = compact ? height * 0.36 : min(124, height * 0.30)
            let bottomHeight = compact ? height * 0.36 : min(148, height * 0.36)
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.black.opacity(0.68), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: topHeight)
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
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
                Button {
                    AnixraHaptics.playerAction()
                    model.unlockControls()
                } label: {
                    Label("Разблокировать", systemImage: "lock.open.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                .accessibilityLabel("Разблокировать управление")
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
    private var isLandscape: Bool { !compact }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 10) {
                PlayerIconButton(
                    symbol: "chevron.left",
                    label: "Закрыть плеер",
                    size: 18,
                    diameter: 44
                ) {
                    AnixraHaptics.light()
                    model.requestClose()
                }

                if !compact {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.release.title)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if let subtitle = model.episodeSubtitle {
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    .shadow(color: .black.opacity(0.4), radius: 4, y: 1)
                }

                Spacer(minLength: 8)

                HStack(spacing: 2) {
                    if isLandscape {
                        PlayerIconButton(
                            symbol: model.preferences.fillsScreen
                                ? "arrow.down.right.and.arrow.up.left"
                                : "arrow.up.left.and.arrow.down.right",
                            label: model.preferences.fillsScreen
                                ? "Показать кадр целиком"
                                : "Растянуть видео на весь экран",
                            size: 17,
                            diameter: 40,
                            usesGlass: false
                        ) {
                            AnixraHaptics.selection()
                            model.toggleFillsScreen()
                        }
                    } else {
                        PlayerIconButton(
                            symbol: "lock.fill",
                            label: "Заблокировать управление",
                            size: 16,
                            diameter: 40,
                            usesGlass: false
                        ) {
                            AnixraHaptics.playerAction()
                            model.lockControls()
                        }
                    }

                    PlayerIconButton(
                        symbol: pip.isActive ? "pip.exit" : "pip.enter",
                        label: pip.isActive ? "Выйти из картинки в картинке" : "Картинка в картинке",
                        size: 17,
                        diameter: 40,
                        usesGlass: false,
                        isEnabled: canUsePiP,
                        hint: canUsePiP
                            ? nil
                            : "Недоступно, пока видео готовится или поток не поддерживает PiP"
                    ) {
                        AnixraHaptics.playerAction()
                        pip.toggle()
                    }

                    if model.preferences.showAirPlayButton {
                        PlayerRoutePicker()
                            .frame(width: 40, height: 40)
                            .accessibilityLabel("AirPlay")
                    }

                    PlayerIconButton(
                        symbol: "gearshape",
                        label: "Настройки воспроизведения",
                        size: 17,
                        diameter: 40,
                        usesGlass: false
                    ) {
                        AnixraHaptics.light()
                        model.open(.settings)
                    }
                }
                .padding(.horizontal, 4)
                .glassEffect(.regular, in: .capsule)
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
                        AnixraHaptics.playerAction()
                        model.skipCurrentMark()
                    } label: {
                        Label(model.skipButtonTitle, systemImage: skip.symbol)
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.accentColor)
                    .frame(minHeight: 44)
                }
            } else if !compact, model.snapshot.duration == 0 || model.snapshot.currentTime < model.snapshot.duration - 20 {
                HStack {
                    Spacer(minLength: 0)
                    Button {
                        AnixraHaptics.playerAction()
                        model.skipOpening()
                    } label: {
                        Label("Пропустить +\(model.effectiveRewindSeconds) с", systemImage: "forward.fill")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    .buttonStyle(.glass)
                    .frame(minHeight: 44)
                }
            }

            PlayerTimeline(model: model)

            if !compact {
                HStack(spacing: 10) {
                    ScrollView(.horizontal) {
                        PlayerParameterChips(model: model)
                    }
                    .scrollIndicators(.hidden)

                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 2) {
                            PlayerIconButton(
                                symbol: "lock.fill",
                                label: "Заблокировать управление",
                                size: 16,
                                diameter: 38,
                                usesGlass: false
                            ) {
                                AnixraHaptics.playerAction()
                                model.lockControls()
                            }

                            if model.hasNextEpisode {
                                PlayerIconButton(
                                    symbol: "forward.end.fill",
                                    label: "Следующая серия",
                                    size: 16,
                                    diameter: 38,
                                    usesGlass: false
                                ) {
                                    AnixraHaptics.playerAction()
                                    model.playNext()
                                }
                            }
                        }
                        .padding(.horizontal, 4)
                        .glassEffect(.regular, in: .capsule)
                    }
                }
                .frame(height: 44)
            }
        }
    }
}
