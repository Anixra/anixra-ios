import SwiftUI

struct PlayerSettingsPanel: View {
    let model: PlayerViewModel
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("Скорость") {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 72), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                            let selected = abs(model.preferences.rate - rate) < 0.001
                            Button {
                                model.setRate(rate)
                            } label: {
                                Text(rateLabel(rate))
                                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(
                                        selected ? Color.accentColor : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }

                section("Шаг перемотки") {
                    HStack(spacing: 8) {
                        ForEach(PlaybackPreferences.seekSteps, id: \.self) { step in
                            let selected = model.preferences.seekStepSeconds == step
                            Button {
                                model.setSeekStepSeconds(step)
                            } label: {
                                Text("\(step) с")
                                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(
                                        selected ? Color.accentColor : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }

                section("Перемотка опенинга и эндинга") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            modeButton("Авто", selected: model.preferences.openingSkipAutoMode) {
                                model.setOpeningSkipAutoMode(true)
                            }
                            modeButton("Своё время", selected: !model.preferences.openingSkipAutoMode) {
                                model.setOpeningSkipAutoMode(false)
                            }
                        }

                        if !model.preferences.openingSkipAutoMode {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Шаг перемотки")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white.opacity(0.7))
                                    Spacer()
                                    Text(OpeningSkipSettingsSections.formatDuration(model.preferences.openingSkipSeconds))
                                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.white)
                                }
                                Slider(
                                    value: Binding(
                                        get: { Double(model.preferences.openingSkipSeconds) },
                                        set: { model.setOpeningSkipSeconds(Int($0)) }
                                    ),
                                    in: 30...180,
                                    step: 5
                                )
                                .tint(Color.accentColor)
                            }
                            HStack(spacing: 8) {
                                ForEach(PlaybackPreferences.openingSkipOptions, id: \.self) { step in
                                    let selected = model.preferences.openingSkipSeconds == step
                                    Button {
                                        model.setOpeningSkipSeconds(step)
                                    } label: {
                                        Text("+\(step) с")
                                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity, minHeight: 32)
                                            .background(
                                                selected ? Color.accentColor : Color.white.opacity(0.08),
                                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        toggleRow(
                            "Пропускать без нажатия",
                            isOn: model.preferences.autoSkipMarkedSegments
                        ) {
                            model.setAutoSkipMarkedSegments(!model.preferences.autoSkipMarkedSegments)
                        }

                        Text("Если опенинг и эндинг отмечены, кнопка пропустит их целиком. Иначе время подбирается автоматически по длительности серии.")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.45))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                section("Таймер сна") {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 84), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(SleepTimerOption.allCases) { option in
                            let selected = model.sleepTimer == option
                            Button {
                                model.setSleepTimer(option)
                            } label: {
                                Text(sleepLabel(for: option))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity, minHeight: 36)
                                    .background(
                                        selected ? Color.accentColor : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }

                if !model.subtitleTracks.isEmpty {
                    section("Субтитры") {
                        VStack(spacing: 2) {
                            PlayerPanelRow(
                                title: "Выключены",
                                isSelected: model.selectedSubtitleID == nil
                            ) {
                                model.selectSubtitle(id: nil)
                            }
                            ForEach(model.subtitleTracks) { track in
                                PlayerPanelRow(
                                    title: track.title,
                                    isSelected: model.selectedSubtitleID == track.id
                                ) {
                                    model.selectSubtitle(id: track.id)
                                }
                            }
                        }
                    }
                }

                section("Поведение") {
                    VStack(spacing: 0) {
                        toggleRow(
                            "Следующая серия автоматически",
                            isOn: model.preferences.autoPlayNext
                        ) {
                            model.toggleAutoPlayNext()
                        }
                        toggleRow(
                            "Картинка в картинке",
                            isOn: model.preferences.autoPictureInPicture
                        ) {
                            model.toggleAutoPictureInPicture()
                        }
                        toggleRow(
                            "Видео на весь экран (ландшафт)",
                            isOn: model.preferences.fillsScreen
                        ) {
                            model.toggleFillsScreen()
                        }
                    }

                    Text("Обычный ландшафт показывает кадр целиком: экран шире 16:9, поэтому полосы остаются только по бокам и одинаковые. «На весь экран» растягивает кадр на все пиксели, обрезая верх и низ. Кнопки в обоих режимах остаются в безопасной зоне.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Жесты и интерфейс") {
                    VStack(spacing: 0) {
                        toggleRow(
                            "Двойной тап — перемотка",
                            isOn: model.preferences.doubleTapSeekEnabled
                        ) {
                            model.toggleDoubleTapSeek()
                        }
                        toggleRow(
                            "Удержание — скорость 2×",
                            isOn: model.preferences.longPressSpeedBoostEnabled
                        ) {
                            model.toggleLongPressSpeedBoost()
                        }
                        toggleRow(
                            "Свайпы яркости и громкости",
                            isOn: model.preferences.brightnessVolumeGesturesEnabled
                        ) {
                            model.toggleBrightnessVolumeGestures()
                        }
                        toggleRow(
                            "Щипок — растянуть видео",
                            isOn: model.preferences.pinchToFillEnabled
                        ) {
                            model.togglePinchToFill()
                        }
                        toggleRow(
                            "Кнопка AirPlay",
                            isOn: model.preferences.showAirPlayButton
                        ) {
                            model.toggleShowAirPlayButton()
                        }
                    }

                    Text("Свайп вверх/вниз по левой половине плеера меняет яркость экрана, по правой — громкость видео.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Системный плеер") {
                    Button {
                        AnixraHaptics.tabSwitch()
                        model.closePanel()
                        environment.playback.usesSystemPlayer = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.tv")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Открыть в системном плеере iOS")
                                .font(.system(size: 14, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                section("Сейчас") {
                    VStack(alignment: .leading, spacing: 8) {
                        infoRow("Озвучка", model.selectedDubber?.name)
                        infoRow("Источник", model.selectedSource?.name)
                        infoRow("Серия", model.selectedEpisode.map { PlayerEpisodeTitle.compact(position: $0.position) })
                        infoRow("Качество", model.selectedStream?.quality)
                    }
                }
            }
            .padding(16)
        }
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .textCase(.uppercase)
            content()
        }
    }

    private func modeButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    selected ? Color.accentColor : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggleRow(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                Spacer()
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18))
                    .foregroundStyle(isOn ? Color.accentColor : .white.opacity(0.35))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "Включено" : "Выключено")
    }

    private func infoRow(_ title: String, _ value: String?) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 84, alignment: .leading)
            Text(value ?? "—")
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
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

    private func sleepLabel(for option: SleepTimerOption) -> String {
        if option == model.sleepTimer, let remaining = model.sleepRemainingSeconds {
            return PlayerTimeFormatter.string(from: Double(remaining))
        }
        return option.title
    }
}
