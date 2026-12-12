import Nuke
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 1. Theme, Accent & Display Style

struct SettingsThemeView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section {
                ForEach(AppTheme.allCases) { theme in
                    let isSelected = environment.appearance.theme == theme
                    Button {
                        guard !isSelected else { return }
                        AnixraHaptics.selection()
                        environment.appearance.setTheme(theme)
                    } label: {
                        HStack {
                            Text(theme.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Тема оформления")
            } footer: {
                Text("«Как в системе» автоматически следует за светлым или тёмным режимом iOS. Видеоплеер всегда остаётся тёмным.")
            }

            Section("Акцент и карточки") {
                NavigationLink {
                    SettingsAccentColorView()
                } label: {
                    HStack(spacing: 10) {
                        Text("Акцентный цвет")
                        Spacer()
                        Circle()
                            .fill(environment.appearance.accentColor)
                            .frame(width: 14, height: 14)
                        Text(environment.appearance.selectedPreset?.title ?? "Свой")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Picker("Вид релизов", selection: Binding(
                    get: { environment.settings.releaseDisplayStyle },
                    set: { environment.settings.setReleaseDisplayStyle($0) }
                )) {
                    ForEach(ReleaseDisplayStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section {
                NavigationLink {
                    SettingsFestiveDecorView()
                } label: {
                    HStack(spacing: 10) {
                        Label("Новогоднее оформление", systemImage: "snowflake")
                            .lineLimit(1)
                            .layoutPriority(1)
                        Spacer(minLength: 8)
                        Text(environment.settings.festiveDecorMode.shortTitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } header: {
                Text("Сезонный декор")
            } footer: {
                Text("Лёгкий снег, гирлянда и морозная дымка по краям экрана. Анимация ставится на паузу в режиме энергосбережения.")
            }
        }
        .navigationTitle("Оформление")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsFestiveDecorView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section {
                ForEach(FestiveDecorMode.allCases) { mode in
                    let isSelected = environment.settings.festiveDecorMode == mode
                    Button {
                        guard !isSelected else { return }
                        AnixraHaptics.selection()
                        environment.settings.setFestiveDecorMode(mode)
                    } label: {
                        HStack {
                            Text(mode.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Режим")
            }

            if environment.settings.festiveDecorMode != .disabled {
                Section {
                    Toggle("Падающий снег", isOn: Binding(
                        get: { environment.settings.festiveSnowfallEnabled },
                        set: { environment.settings.setFestiveSnowfallEnabled($0) }
                    ))
                    Toggle("Гирлянда", isOn: Binding(
                        get: { environment.settings.festiveGarlandEnabled },
                        set: { environment.settings.setFestiveGarlandEnabled($0) }
                    ))
                    Toggle("Иней и сугробики", isOn: Binding(
                        get: { environment.settings.festiveFrostEnabled },
                        set: { environment.settings.setFestiveFrostEnabled($0) }
                    ))
                } header: {
                    Text("Элементы")
                } footer: {
                    Text("Декор не перекрывает нажатия и автоматически ставит анимацию на паузу при экономии энергии или «Уменьшении движения».")
                }
            }
        }
        .navigationTitle("Новогоднее оформление")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsAccentColorView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section("Палитра Никсеи") {
                ForEach(AccentColorPreset.allCases) { preset in
                    let isSelected = environment.appearance.selectedPreset == preset
                    Button {
                        AnixraHaptics.selection()
                        environment.appearance.setAccentPreset(preset)
                    } label: {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(preset.color)
                                .frame(width: 22, height: 22)
                            Text(preset.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(preset.color)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Section {
                ColorPicker(
                    "Произвольный цвет",
                    selection: Binding(
                        get: { environment.appearance.accentColor },
                        set: { environment.appearance.setCustomAccentColor($0) }
                    ),
                    supportsOpacity: false
                )
            } header: {
                Text("Свой оттенок")
            }
        }
        .navigationTitle("Акцентный цвет")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 2. App Icon Picker (Native Settings List)

struct SettingsAppIconView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isChanging = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if !UIApplication.shared.supportsAlternateIcons {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Смена иконки отключена при подписи")
                                .font(.subheadline.weight(.semibold))
                            Text("При подписи IPA своим сертификатом отключите в инструменте (Feather, ESign, Sideloadly) замену иконки приложения или модификацию Info.plist, затем переустановите IPA.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            ForEach(AppIconOption.Category.allCases) { category in
                let items = AppIconOption.allCases.filter { $0.category == category }
                Section(category.title) {
                    ForEach(items) { option in
                        iconRow(option)
                    }
                }
            }
        }
        .navigationTitle("Иконка")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            environment.settings.syncAppIconFromSystem()
        }
        .alert("Иконка приложения", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func iconRow(_ option: AppIconOption) -> some View {
        let isSelected = environment.settings.appIcon == option
        return Button {
            let needsSystemSync = UIApplication.shared.alternateIconName != option.alternateIconName
            guard !isChanging, (!isSelected || needsSystemSync) else { return }
            Task {
                isChanging = true
                defer { isChanging = false }
                do {
                    try await environment.settings.setAppIcon(option)
                    AnixraHaptics.bookmark()
                } catch {
                    AnixraHaptics.error()
                    errorMessage = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 14) {
                Image(option.previewAssetName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }

                Text(option.title)
                    .foregroundStyle(.primary)

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isChanging)
    }
}

// MARK: - 3. Sections & Navigation

struct SettingsNavigationPreferencesView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section {
                Picker("Раздел при запуске", selection: Binding(
                    get: { environment.home.defaultSection },
                    set: { environment.home.setDefaultSection($0) }
                )) {
                    ForEach(HomeSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                .pickerStyle(.navigationLink)

                Toggle("Продолжить просмотр", isOn: Binding(
                    get: { environment.settings.showContinueWatchingOnHome },
                    set: { environment.settings.setShowContinueWatchingOnHome($0) }
                ))

                LabeledContent("Моя вкладка", value: environment.home.isCustomConfigured ? "Настроена" : "Не задана")

                Button("Сбросить настройки Главной", role: .destructive) {
                    environment.home.reset()
                    AnixraHaptics.voteClear()
                }
            } header: {
                Text("Главная")
            } footer: {
                Text("Выбранный раздел открывается первым при запуске приложения.")
            }

            Section("Библиотека и профиль") {
                Picker("Раздел в «Моё»", selection: Binding(
                    get: { environment.settings.bookmarksDefaultTab },
                    set: { environment.settings.setBookmarksDefaultTab($0) }
                )) {
                    ForEach(BookmarksDefaultTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker("Время просмотра", selection: Binding(
                    get: { environment.settings.watchedTimeFormat },
                    set: { environment.settings.setWatchedTimeFormat($0) }
                )) {
                    ForEach(WatchedTimeFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section {
                Toggle("Сворачивать при прокрутке", isOn: Binding(
                    get: { environment.settings.minimizeTabBarOnScroll },
                    set: { environment.settings.setMinimizeTabBarOnScroll($0) }
                ))
            } header: {
                Text("Панель вкладок")
            } footer: {
                Text("При прокрутке вниз нижняя панель вкладок сворачивается в компактную кнопку. В «Случайном тайтле» сворачивание работает всегда для удобства кнопки броска.")
            }
        }
        .navigationTitle("Разделы и навигация")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 4. Haptics & Power Saving

struct SettingsBehaviorView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section {
                Toggle("Тактильный отклик", isOn: Binding(
                    get: { environment.settings.hapticsEnabled },
                    set: {
                        environment.settings.setHapticsEnabled($0)
                        if $0 { AnixraHaptics.selection() }
                    }
                ))
            } header: {
                Text("Отдача Taptic Engine")
            } footer: {
                Text("Лёгкая тактильная отдача при переключении вкладок дока, оценках и действиях с контентом.")
            }

            Section {
                ForEach(PowerSavingMode.allCases) { mode in
                    let isSelected = environment.settings.powerSavingMode == mode
                    Button {
                        guard !isSelected else { return }
                        AnixraHaptics.selection()
                        environment.settings.setPowerSavingMode(mode)
                    } label: {
                        HStack {
                            Text(mode.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if environment.settings.powerSavingMode == .automatic {
                    LabeledContent("Статус iOS") {
                        Text(environment.settings.isSystemLowPowerMode ? "Энергосбережение" : "Обычный")
                            .foregroundStyle(environment.settings.isSystemLowPowerMode ? .orange : .secondary)
                    }
                }
            } header: {
                Text("Экономия энергии")
            } footer: {
                Text(environment.settings.powerSavingMode.description)
            }
        }
        .navigationTitle("Отклик и энергия")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 5. Video Player

struct SettingsPlaybackView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var resetMessage: String?

    var body: some View {
        let preferences = environment.playback.preferences
        Form {
            Section {
                ForEach(PlayerEngineMode.allCases) { mode in
                    let isSelected = preferences.playerEngine == mode
                    Button {
                        guard !isSelected else { return }
                        AnixraHaptics.selection()
                        preferences.setPlayerEngine(mode)
                    } label: {
                        HStack {
                            Text(mode.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Режим плеера")
            } footer: {
                Text(preferences.playerEngine.subtitle)
            }

            Section("Параметры по умолчанию") {
                Picker("Качество", selection: Binding(
                    get: { preferences.preferredQuality ?? "auto" },
                    set: { preferences.setPreferredQuality($0 == "auto" ? nil : $0) }
                )) {
                    Text("Авто (макс.)").tag("auto")
                    ForEach(PlaybackPreferences.qualityOptions, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker("Скорость", selection: Binding(
                    get: { preferences.rate },
                    set: { environment.playback.setRate($0) }
                )) {
                    ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                        Text(rateLabel(rate)).tag(rate)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker("Перемотка", selection: Binding(
                    get: { preferences.seekStepSeconds },
                    set: { preferences.setSeekStepSeconds($0) }
                )) {
                    ForEach(PlaybackPreferences.seekSteps, id: \.self) { step in
                        Text("\(step) с").tag(step)
                    }
                }
                .pickerStyle(.navigationLink)

                Picker("Пропуск заставки", selection: Binding(
                    get: { preferences.openingSkipSeconds },
                    set: { preferences.setOpeningSkipSeconds($0) }
                )) {
                    ForEach(PlaybackPreferences.openingSkipOptions, id: \.self) { step in
                        Text("+\(step) с").tag(step)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section("Поведение") {
                Toggle("Следующая серия автоматически", isOn: Binding(
                    get: { preferences.autoPlayNext },
                    set: { environment.playback.setAutoPlayNext($0) }
                ))

                Toggle("Автоматический PiP", isOn: Binding(
                    get: { preferences.autoPictureInPicture },
                    set: { preferences.setAutoPictureInPicture($0) }
                ))

                Toggle("Заполнять экран", isOn: Binding(
                    get: { preferences.fillsScreen },
                    set: { preferences.setFillsScreen($0) }
                ))

                Toggle("Только горизонтально", isOn: Binding(
                    get: { preferences.onlyLandscape },
                    set: { preferences.setOnlyLandscape($0) }
                ))
            }

            Section {
                Toggle("Запоминать озвучку и источник", isOn: Binding(
                    get: { preferences.rememberVoiceoverAndSource },
                    set: { preferences.setRememberVoiceoverAndSource($0) }
                ))

                Button("Сбросить запомненные озвучки", role: .destructive) {
                    preferences.resetRememberedSelections()
                    AnixraHaptics.voteClear()
                    resetMessage = "Выбор озвучек и источников сброшен"
                }
            } header: {
                Text("Озвучка и источники")
            } footer: {
                if let resetMessage {
                    Text(resetMessage)
                } else {
                    Text("Для новых тайтлов автоматически выбирается озвучка и источник с наибольшим числом серий (субтитры всегда ниже озвучек).")
                }
            }
        }
        .navigationTitle("Видеоплеер")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func rateLabel(_ rate: Double) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0...2))))×"
    }
}

// MARK: - 6. Offline Downloads

struct SettingsDownloadsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmDeleteAllDownloads = false

    var body: some View {
        let preferences = environment.playback.preferences
        Form {
            Section("Загрузка серий") {
                Toggle("Только по Wi-Fi", isOn: Binding(
                    get: { preferences.wifiOnlyDownloads },
                    set: { preferences.setWifiOnlyDownloads($0) }
                ))

                Picker("Качество", selection: Binding(
                    get: { preferences.downloadQuality ?? "auto" },
                    set: { preferences.setDownloadQuality($0 == "auto" ? nil : $0) }
                )) {
                    Text("Авто (макс.)").tag("auto")
                    ForEach(PlaybackPreferences.qualityOptions, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section("Хранилище загрузок") {
                NavigationLink {
                    DownloadsView(releaseID: nil)
                } label: {
                    LabeledContent("Скачанные серии") {
                        Text(downloadsSummary)
                            .foregroundStyle(.secondary)
                    }
                }

                if !environment.downloads.records.isEmpty {
                    Button("Удалить все загрузки", role: .destructive) {
                        confirmDeleteAllDownloads = true
                    }
                }
            }
        }
        .navigationTitle("Офлайн-загрузки")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Удалить все загрузки?", isPresented: $confirmDeleteAllDownloads) {
            Button("Удалить всё", role: .destructive) {
                for key in environment.downloads.records.map(\.key) {
                    environment.downloads.delete(key)
                }
                AnixraHaptics.voteClear()
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все скачанные серии и активные задачи загрузки будут удалены с устройства.")
        }
    }

    private var downloadsSummary: String {
        let records = environment.downloads.records
        guard !records.isEmpty else { return "Нет" }
        let completed = records.filter { $0.state == .completed }.count
        let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return "\(completed) · \(size)"
    }
}

// MARK: - 7. Storage & Cache

private enum LibraryClearTarget: String, Identifiable {
    case bookmarks
    case history

    var id: String { rawValue }

    var confirmTitle: String {
        switch self {
        case .bookmarks: "Удалить закладки"
        case .history: "Очистить историю"
        }
    }

    var message: String {
        switch self {
        case .bookmarks:
            "Закладки и их статусы исчезнут с этого устройства. Если вы вошли в аккаунт, списки будут очищены и на сервере."
        case .history:
            "История просмотров и позиции серий будут удалены с этого устройства. Закладки останутся."
        }
    }
}

struct SettingsDataView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var pendingClear: LibraryClearTarget?
    @State private var dataMessage: String?
    @State private var diskCacheBytes: Int64 = 0

    var body: some View {
        let footprint = environment.library.footprint()

        Form {
            Section("Занято на устройстве") {
                LabeledContent("Закладки") {
                    Text("\(RussianPlural.bookmarks(footprint.bookmarksCount)) · \(byteText(footprint.bookmarksBytes))")
                }
                LabeledContent("История") {
                    Text("\(RussianPlural.records(footprint.historyCount)) · \(byteText(footprint.historyBytes))")
                }
                LabeledContent("Офлайн-загрузки") {
                    Text(downloadsSummary)
                }
                LabeledContent("Кэш изображений") {
                    Text(ByteCountFormatter.string(fromByteCount: diskCacheBytes, countStyle: .file))
                }

                Picker("Лимит кэша", selection: Binding(
                    get: { environment.settings.imageCacheLimit },
                    set: { environment.settings.setImageCacheLimit($0) }
                )) {
                    ForEach(ImageCacheLimitMB.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section {
                Button("Очистить кэш изображений") {
                    AppSettingsStore.clearImageCache()
                    diskCacheBytes = AppSettingsStore.currentDiskCacheBytes()
                    AnixraHaptics.voteClear()
                    dataMessage = "Кэш изображений очищен"
                }

                Button("Очистить веб-кэш и cookies") {
                    Task {
                        await AppSettingsStore.clearWebCaches()
                        AnixraHaptics.voteClear()
                        dataMessage = "Веб-кэш и cookies очищены"
                    }
                }

                Button("Очистить историю", role: .destructive) {
                    pendingClear = .history
                }
                .disabled(footprint.historyCount == 0)

                Button("Удалить закладки", role: .destructive) {
                    pendingClear = .bookmarks
                }
                .disabled(footprint.bookmarksCount == 0)
            } header: {
                Text("Очистка")
            } footer: {
                if let dataMessage {
                    Text(dataMessage)
                }
            }
        }
        .navigationTitle("Хранилище и кэш")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            diskCacheBytes = AppSettingsStore.currentDiskCacheBytes()
        }
        .alert(
            pendingClear?.confirmTitle ?? "Удалить данные?",
            isPresented: Binding(
                get: { pendingClear != nil },
                set: { if !$0 { pendingClear = nil } }
            ),
            presenting: pendingClear
        ) { target in
            Button(target.confirmTitle, role: .destructive) { clear(target) }
            Button("Отмена", role: .cancel) {}
        } message: { target in
            Text(target.message)
        }
    }

    private var downloadsSummary: String {
        let records = environment.downloads.records
        guard !records.isEmpty else { return "Нет" }
        let completed = records.filter { $0.state == .completed }.count
        let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
        return "\(completed) · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
    }

    private func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func clear(_ target: LibraryClearTarget) {
        switch target {
        case .bookmarks:
            Task {
                let failures = await environment.clearBookmarks()
                dataMessage = failures == 0
                    ? "Закладки удалены"
                    : "Закладки удалены на устройстве, \(failures) шт. не удалось удалить с сервера"
            }
        case .history:
            environment.library.clearHistory()
            dataMessage = "История и позиции просмотра удалены"
        }
    }
}

// MARK: - 8. Backup & Export

struct SettingsBackupView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var exportDocument: BookmarkArchiveDocument?
    @State private var exportFormat: BookmarkExportFormat = .json
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var statusMessage: String?

    var body: some View {
        let hasBookmarks = !environment.library.bookmarks.isEmpty

        Form {
            Section {
                Button {
                    prepareExport(format: .json)
                } label: {
                    Label("Экспортировать в JSON", systemImage: "doc.badge.gearshape")
                }
                .disabled(!hasBookmarks)

                Button {
                    prepareExport(format: .csv)
                } label: {
                    Label("Экспортировать в CSV", systemImage: "tablecells")
                }
                .disabled(!hasBookmarks)

                Button {
                    prepareExport(format: .txt)
                } label: {
                    Label("Экспортировать в TXT", systemImage: "doc.plaintext")
                }
                .disabled(!hasBookmarks)
            } header: {
                Text("Экспорт закладок")
            } footer: {
                Text("JSON сохраняет полный бэкап для повторного импорта в Anixra. CSV и TXT подходят для просмотра или переноса в другие сервисы.")
            }

            Section {
                Button {
                    isImporting = true
                } label: {
                    Label("Импортировать из JSON", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Восстановление")
            } footer: {
                if let statusMessage {
                    Text(statusMessage)
                } else {
                    Text("При импорте записи объединяются по дате изменения без потери существующих закладок.")
                }
            }
        }
        .navigationTitle("Резервная копия")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: exportFormat.contentType,
            defaultFilename: Self.exportFilename()
        ) { result in
            switch result {
            case .success:
                statusMessage = "Закладки сохранены (\(exportFormat.fileExtension.uppercased()))"
            case .failure(let error):
                statusMessage = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                importArchive(from: url)
            case .failure(let error):
                statusMessage = error.localizedDescription
            }
        }
    }

    private func prepareExport(format: BookmarkExportFormat) {
        do {
            let data = try format.encode(bookmarks: environment.library.bookmarks)
            exportFormat = format
            exportDocument = BookmarkArchiveDocument(data: data)
            isExporting = true
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private static func exportFilename() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "anixra-bookmarks-\(formatter.string(from: Date()))"
    }

    private func importArchive(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let archive = try BookmarkArchive.decode(from: Data(contentsOf: url))
            guard !archive.bookmarks.isEmpty else {
                statusMessage = "В файле нет закладок"
                return
            }
            let result = environment.library.importBookmarks(archive.bookmarks)
            guard result.total > 0 else {
                statusMessage = "Новых закладок нет: все записи уже есть на устройстве"
                return
            }
            var parts: [String] = []
            if result.added > 0 { parts.append("добавлено \(result.added)") }
            if result.updated > 0 { parts.append("обновлено \(result.updated)") }
            statusMessage = "Импорт завершён: " + parts.joined(separator: ", ")
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

// MARK: - 9. Notification Preferences

struct SettingsNotificationPreferencesView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var prefs: NotificationPreferencesResponse?
    @State private var isLoading = false
    @State private var busyToggle: NotificationPreferenceToggle?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                NavigationLink(value: AppRoute.notifications) {
                    Label("История уведомлений", systemImage: "bell")
                }
            }

            if !environment.session.isSignedIn {
                Section {
                    Text("Настройки уведомлений синхронизируются с аккаунтом Anixart и станут доступны после входа.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else if isLoading && prefs == nil {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Загрузка…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let prefs {
                Section("Релизы") {
                    preferenceRow("Новые серии", toggle: .episode, value: prefs.isEpisodeNotificationsEnabled)
                    preferenceRow("Только первая озвучка", toggle: .firstEpisode, value: prefs.isFirstEpisodeNotificationEnabled)
                    preferenceRow("Связанные релизы", toggle: .relatedRelease, value: prefs.isRelatedReleaseNotificationsEnabled)
                }

                Section("Сообщество и коллекции") {
                    preferenceRow("Ответы к релизам", toggle: .comment, value: prefs.isCommentNotificationsEnabled)
                    preferenceRow("Комментарии к коллекциям", toggle: .myCollectionComment, value: prefs.isMyCollectionCommentNotificationsEnabled)
                    preferenceRow("Записи каналов", toggle: .article, value: prefs.isArticleNotificationsEnabled)
                    preferenceRow("Комментарии к записям", toggle: .myArticleComment, value: prefs.isMyArticleCommentNotificationsEnabled)
                }

                Section("Модерация") {
                    preferenceRow("Рассмотрение жалоб", toggle: .reportProcess, value: prefs.isReportProcessNotificationsEnabled)
                }
            } else if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    Button("Повторить") { Task { await load() } }
                }
            }

            if let errorMessage, prefs != nil {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Уведомления")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func preferenceRow(
        _ title: String,
        toggle: NotificationPreferenceToggle,
        value: Bool
    ) -> some View {
        Toggle(title, isOn: Binding(
            get: { value },
            set: { _ in Task { await flip(toggle) } }
        ))
        .disabled(busyToggle != nil)
    }

    private func load() async {
        guard environment.session.isSignedIn, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            prefs = try await environment.api.notificationPreferences()
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func flip(_ toggle: NotificationPreferenceToggle) async {
        guard busyToggle == nil else { return }
        busyToggle = toggle
        errorMessage = nil
        defer { busyToggle = nil }
        do {
            try await environment.api.toggleNotificationPreference(toggle)
            prefs = try await environment.api.notificationPreferences()
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }
}
