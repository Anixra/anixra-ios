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
            if model.controlsLocked {
                VStack {
                    Spacer(minLength: 0)
                    HStack {
                        Spacer(minLength: 0)
                        Button {
                            AnixraHaptics.playerAction()
                            model.unlockControls()
                        } label: {
                            Label("Разблокировать", systemImage: "lock.open.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                        .accessibilityLabel("Разблокировать управление")
                    }
                }
                .padding(.bottom, insets.bottom)
                .padding(.trailing, insets.trailing)
                .padding(.leading, insets.leading)
            } else {
                PlayerScrim(compact: compact)
                    .allowsHitTesting(false)
                    .ignoresSafeArea(edges: compact ? [] : .all)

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

    private var hasNonDefaultRate: Bool {
        abs(model.preferences.rate - 1.0) > 0.01
    }

    private var canOpenWebPlayer: Bool {
        model.webFallback?.url != nil || URL(string: model.selectedEpisode?.url ?? "") != nil
    }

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
                    if hasNonDefaultRate {
                        Menu {
                            speedMenuItems
                        } label: {
                            Text(rateLabel(model.preferences.rate))
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9)
                                .frame(height: 30)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Скорость \(rateLabel(model.preferences.rate))")
                    }

                    if model.sleepTimer != .off {
                        Menu {
                            sleepMenuItems
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "moon.zzz.fill")
                                    .font(.caption2.weight(.semibold))
                                if let remaining = model.sleepRemainingSeconds {
                                    Text(PlayerTimeFormatter.string(from: Double(remaining)))
                                        .font(.caption.weight(.bold).monospacedDigit())
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .frame(height: 30)
                            .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Таймер сна: \(sleepSummary)")
                    }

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

                    quickOptionsMenu
                }
                .padding(.horizontal, 4)
                .glassEffect(.regular, in: .capsule)
            }
        }
    }

    private var quickOptionsMenu: some View {
        Menu {
            Menu {
                speedMenuItems
            } label: {
                Label("Скорость · \(rateLabel(model.preferences.rate))", systemImage: "gauge.with.dots.needle.67percent")
            }

            Menu {
                sleepMenuItems
            } label: {
                Label("Таймер сна · \(sleepSummary)", systemImage: "moon.zzz")
            }

            if !model.subtitleTracks.isEmpty {
                Menu {
                    Button {
                        AnixraHaptics.selection()
                        model.selectSubtitle(id: nil)
                    } label: {
                        if model.selectedSubtitleID == nil {
                            Label("Выключены", systemImage: "checkmark")
                        } else {
                            Text("Выключены")
                        }
                    }
                    ForEach(model.subtitleTracks) { track in
                        let isSelected = model.selectedSubtitleID == track.id
                        Button {
                            AnixraHaptics.selection()
                            model.selectSubtitle(id: track.id)
                        } label: {
                            if isSelected {
                                Label(track.title, systemImage: "checkmark")
                            } else {
                                Text(track.title)
                            }
                        }
                    }
                } label: {
                    Label("Субтитры", systemImage: "captions.bubble")
                }
            }

            Divider()

            Toggle(isOn: Binding(
                get: { model.preferences.autoSkipMarkedSegments },
                set: { newValue in
                    guard newValue != model.preferences.autoSkipMarkedSegments else { return }
                    AnixraHaptics.selection()
                    model.setAutoSkipMarkedSegments(newValue)
                }
            )) {
                Label("Автопропуск опенингов", systemImage: "forward.frame")
            }

            Toggle(isOn: Binding(
                get: { model.preferences.autoPlayNext },
                set: { newValue in
                    guard newValue != model.preferences.autoPlayNext else { return }
                    AnixraHaptics.selection()
                    model.toggleAutoPlayNext()
                }
            )) {
                Label("Следующая серия авто", systemImage: "play.circle")
            }

            Divider()

            Button {
                AnixraHaptics.tabSwitch()
                environment.playback.usesSystemPlayer = true
            } label: {
                Label("Системный плеер iOS", systemImage: "play.tv")
            }

            if canOpenWebPlayer {
                Button {
                    AnixraHaptics.light()
                    model.openInWebPlayer()
                } label: {
                    Label("Веб-плеер", systemImage: "globe")
                }
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(minWidth: 44, minHeight: 44)
        .accessibilityLabel("Параметры воспроизведения")
    }

    @ViewBuilder
    private var speedMenuItems: some View {
        ForEach(PlaybackPreferences.rates, id: \.self) { rate in
            let isSelected = abs(model.preferences.rate - rate) < 0.001
            Button {
                AnixraHaptics.selection()
                model.setRate(rate)
            } label: {
                if isSelected {
                    Label(rateLabel(rate), systemImage: "checkmark")
                } else {
                    Text(rateLabel(rate))
                }
            }
        }
    }

    @ViewBuilder
    private var sleepMenuItems: some View {
        ForEach(SleepTimerOption.allCases) { option in
            let isSelected = model.sleepTimer == option
            Button {
                AnixraHaptics.selection()
                model.setSleepTimer(option)
            } label: {
                if isSelected {
                    Label(option.title, systemImage: "checkmark")
                } else {
                    Text(option.title)
                }
            }
        }
    }

    private var sleepSummary: String {
        if model.sleepTimer == .off {
            return "Выкл."
        }
        if let remaining = model.sleepRemainingSeconds {
            return PlayerTimeFormatter.string(from: Double(remaining))
        }
        return model.sleepTimer.title
    }

    private func rateLabel(_ rate: Double) -> String {
        switch rate {
        case 0.5: "0.5×"
        case 0.75: "0.75×"
        case 1: "1×"
        case 1.25: "1.25×"
        case 1.5: "1.5×"
        case 2: "2×"
        default: "\(rate)×"
        }
    }
}

struct PlayerBottomBar: View {
    let model: PlayerViewModel
    var compact = false

    private var showsManualSkip: Bool {
        !model.hasMarkedSegments
            && (model.snapshot.duration == 0 || model.snapshot.currentTime < model.snapshot.duration - 20)
    }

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
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.accentColor)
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
                        HStack(spacing: 8) {
                            if showsManualSkip {
                                Button {
                                    AnixraHaptics.playerAction()
                                    model.skipOpening()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "forward.fill")
                                            .font(.caption.weight(.semibold))
                                        Text("+\(model.effectiveRewindSeconds)с")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .frame(height: 36)
                                    .glassEffect(.regular.interactive(), in: .capsule)
                                }
                                .buttonStyle(.plain)
                                .frame(minHeight: 44)
                                .accessibilityLabel("Пропустить \(model.effectiveRewindSeconds) секунд")
                            }

                            PlayerIconButton(
                                symbol: "lock.fill",
                                label: "Заблокировать управление",
                                size: 16,
                                diameter: 38,
                                usesGlass: true
                            ) {
                                AnixraHaptics.playerAction()
                                model.lockControls()
                            }
                        }
                    }
                }
                .frame(height: 44)
            }
        }
    }
}
