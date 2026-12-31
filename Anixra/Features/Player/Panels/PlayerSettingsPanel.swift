import SwiftUI

struct PlayerSettingsPanel: View {
    let model: PlayerViewModel
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                speedSection
                seekStepSection
                openingSkipSection
                sleepTimerSection
                if !model.subtitleTracks.isEmpty {
                    subtitlesSection
                }
                behaviorSection
                gesturesSection
                systemPlayerSection
                currentSelectionSection
            }
            .padding(16)
        }
    }

    private var speedSection: some View {
        section("Скорость") {
            GlassEffectContainer(spacing: 8) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 68), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                        let selected = abs(model.preferences.rate - rate) < 0.001
                        optionChip(rateLabel(rate), selected: selected) {
                            model.setRate(rate)
                        }
                    }
                }
            }
        }
    }

    private var seekStepSection: some View {
        section("Шаг перемотки") {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(PlaybackPreferences.seekSteps, id: \.self) { step in
                        optionChip("\(step) с", selected: model.preferences.seekStepSeconds == step) {
                            model.setSeekStepSeconds(step)
                        }
                    }
                }
            }
        }
    }

    private var openingSkipSection: some View {
        section("Перемотка опенинга и эндинга") {
            cardContainer {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Режим", selection: Binding(
                        get: { model.preferences.openingSkipAutoMode },
                        set: { newValue in
                            guard newValue != model.preferences.openingSkipAutoMode else { return }
                            AnixraHaptics.selection()
                            model.setOpeningSkipAutoMode(newValue)
                        }
                    )) {
                        Text("Авто").tag(true)
                        Text("Своё время").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if !model.preferences.openingSkipAutoMode {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Шаг перемотки")
                                    .font(.footnote)
                                    .foregroundStyle(.white.opacity(0.72))
                                Spacer()
                                Text(OpeningSkipSettingsSections.formatDuration(model.preferences.openingSkipSeconds))
                                    .font(.footnote.weight(.semibold).monospacedDigit())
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

                        GlassEffectContainer(spacing: 6) {
                            HStack(spacing: 6) {
                                ForEach(PlaybackPreferences.openingSkipOptions, id: \.self) { step in
                                    optionChip("+\(step) с", selected: model.preferences.openingSkipSeconds == step) {
                                        model.setOpeningSkipSeconds(step)
                                    }
                                }
                            }
                        }
                    }

                    Divider().overlay(.white.opacity(0.1))

                    toggleRow(
                        "Пропускать без нажатия",
                        isOn: model.preferences.autoSkipMarkedSegments
                    ) {
                        model.setAutoSkipMarkedSegments(!model.preferences.autoSkipMarkedSegments)
                    }

                    Text("Если опенинг и эндинг отмечены, кнопка пропустит их целиком. Иначе время подбирается автоматически по длительности серии.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var sleepTimerSection: some View {
        section("Таймер сна") {
            GlassEffectContainer(spacing: 8) {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 84), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(SleepTimerOption.allCases) { option in
                        optionChip(sleepLabel(for: option), selected: model.sleepTimer == option) {
                            model.setSleepTimer(option)
                        }
                    }
                }
            }
        }
    }

    private var subtitlesSection: some View {
        section("Субтитры") {
            cardContainer {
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
    }

    private var behaviorSection: some View {
        section("Поведение") {
            cardContainer {
                VStack(spacing: 0) {
                    toggleRow("Следующая серия автоматически", isOn: model.preferences.autoPlayNext) {
                        model.toggleAutoPlayNext()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Картинка в картинке", isOn: model.preferences.autoPictureInPicture) {
                        model.toggleAutoPictureInPicture()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Видео на весь экран (ландшафт)", isOn: model.preferences.fillsScreen) {
                        model.toggleFillsScreen()
                    }
                }
            }

            Text("Обычный ландшафт показывает кадр целиком. «На весь экран» растягивает кадр на все пиксели, обрезая верх и низ. Кнопки в обоих режимах остаются в безопасной зоне.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var gesturesSection: some View {
        section("Жесты и интерфейс") {
            cardContainer {
                VStack(spacing: 0) {
                    toggleRow("Двойной тап — перемотка", isOn: model.preferences.doubleTapSeekEnabled) {
                        model.toggleDoubleTapSeek()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Удержание — скорость 2×", isOn: model.preferences.longPressSpeedBoostEnabled) {
                        model.toggleLongPressSpeedBoost()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Свайпы яркости и громкости", isOn: model.preferences.brightnessVolumeGesturesEnabled) {
                        model.toggleBrightnessVolumeGestures()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Щипок — растянуть видео", isOn: model.preferences.pinchToFillEnabled) {
                        model.togglePinchToFill()
                    }
                    Divider().overlay(.white.opacity(0.1))
                    toggleRow("Кнопка AirPlay", isOn: model.preferences.showAirPlayButton) {
                        model.toggleShowAirPlayButton()
                    }
                }
            }

            Text("Свайп вверх/вниз по левой половине плеера меняет яркость экрана, по правой — громкость видео.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var systemPlayerSection: some View {
        section("Системный плеер") {
            Button {
                AnixraHaptics.tabSwitch()
                model.closePanel()
                environment.playback.usesSystemPlayer = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "play.tv")
                        .font(.subheadline.weight(.semibold))
                    Text("Открыть в системном плеере iOS")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.glass)
        }
    }

    private var currentSelectionSection: some View {
        section("Сейчас") {
            cardContainer {
                VStack(alignment: .leading, spacing: 8) {
                    infoRow("Озвучка", model.selectedDubber?.name)
                    infoRow("Источник", model.selectedSource?.name)
                    infoRow("Серия", model.selectedEpisode.map { PlayerEpisodeTitle.compact(position: $0.position) })
                    infoRow("Качество", model.selectedStream?.quality)
                }
            }
        }
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))
                .textCase(.uppercase)
            content()
        }
    }

    private func cardContainer<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func optionChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        let button = Button {
            AnixraHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .accessibilityAddTraits(selected ? .isSelected : [])

        if selected {
            button
                .buttonStyle(.glassProminent)
                .tint(Color.accentColor)
        } else {
            button
                .buttonStyle(.glass)
        }
    }

    private func toggleRow(_ title: String, isOn: Bool, onToggle: @escaping () -> Void) -> some View {
        Toggle(title, isOn: Binding(
            get: { isOn },
            set: { newValue in
                guard newValue != isOn else { return }
                AnixraHaptics.selection()
                onToggle()
            }
        ))
        .font(.subheadline)
        .foregroundStyle(.white)
        .tint(Color.accentColor)
        .padding(.vertical, 6)
    }

    private func infoRow(_ title: String, _ value: String?) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: 84, alignment: .leading)
            Text(value ?? "—")
                .font(.footnote)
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
