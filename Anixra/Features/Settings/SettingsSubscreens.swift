import Nuke
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Appearance, Navigation & Behavior

struct SettingsAppearanceView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Form {
            Section {
                Picker("Тема", selection: Binding(
                    get: { environment.appearance.theme },
                    set: { environment.appearance.setTheme($0) }
                )) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Акцентный цвет")
                            .font(.subheadline)
                        Spacer()
                        Text(environment.appearance.selectedPreset?.title ?? "Свой")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ColorPicker(
                            "",
                            selection: Binding(
                                get: { environment.appearance.accentColor },
                                set: { environment.appearance.setCustomAccentColor($0) }
                            ),
                            supportsOpacity: false
                        )
                        .labelsHidden()
                        .accessibilityLabel("Свой цвет")
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(AccentColorPreset.allCases) { preset in
                                let isSelected = environment.appearance.selectedPreset == preset
                                Button {
                                    AnixraHaptics.selection()
                                    environment.appearance.setAccentPreset(preset)
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(preset.color)
                                            .frame(width: 18, height: 18)
                                            .overlay {
                                                if isSelected {
                                                    Image(systemName: "checkmark")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundStyle(.white)
                                                }
                                            }
                                        Text(preset.title)
                                            .font(.caption.weight(isSelected ? .semibold : .medium))
                                            .foregroundStyle(isSelected ? preset.color : .primary)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected ? preset.color.opacity(0.16) : Color(uiColor: .tertiarySystemGroupedBackground),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        if isSelected {
                                            Capsule().stroke(preset.color.opacity(0.55), lineWidth: 1)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(preset.title)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 4)

                Picker("Вид релизов", selection: Binding(
                    get: { environment.settings.releaseDisplayStyle },
                    set: { environment.settings.setReleaseDisplayStyle($0) }
                )) {
                    ForEach(ReleaseDisplayStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }

                NavigationLink {
                    SettingsAppIconView()
                } label: {
                    HStack(spacing: 12) {
                        Image(environment.settings.appIcon.previewAssetName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Иконка приложения")
                                .foregroundStyle(.primary)
                            Text(environment.settings.appIcon.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Оформление")
            } footer: {
                Text("«Как в системе» следует за настройкой iOS. Плеер всегда остаётся тёмным.")
            }

            Section {
                Picker("Вкладка Главной по умолчанию", selection: Binding(
                    get: { environment.home.defaultSection },
                    set: { environment.home.setDefaultSection($0) }
                )) {
                    ForEach(HomeSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                Toggle("«Продолжить просмотр» на Главной", isOn: Binding(
                    get: { environment.settings.showContinueWatchingOnHome },
                    set: { environment.settings.setShowContinueWatchingOnHome($0) }
                ))
                Picker("Вкладка «Моё» по умолчанию", selection: Binding(
                    get: { environment.settings.bookmarksDefaultTab },
                    set: { environment.settings.setBookmarksDefaultTab($0) }
                )) {
                    ForEach(BookmarksDefaultTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                Picker("Время просмотра в профиле", selection: Binding(
                    get: { environment.settings.watchedTimeFormat },
                    set: { environment.settings.setWatchedTimeFormat($0) }
                )) {
                    ForEach(WatchedTimeFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                LabeledContent("Моя вкладка", value: environment.home.isCustomConfigured ? "Настроена" : "Не настроена")
                Button("Сбросить настройки Главной", role: .destructive) {
                    environment.home.reset()
                }
            } header: {
                Text("Навигация и разделы")
            } footer: {
                Text("Выбранная вкладка Главной открывается при запуске приложения.")
            }

            Section {
                Toggle("Тактильный отклик (Haptics)", isOn: Binding(
                    get: { environment.settings.hapticsEnabled },
                    set: {
                        environment.settings.setHapticsEnabled($0)
                        if $0 { AnixraHaptics.selection() }
                    }
                ))

                Picker("Экономия энергии", selection: Binding(
                    get: { environment.settings.powerSavingMode },
                    set: { environment.settings.setPowerSavingMode($0) }
                )) {
                    ForEach(PowerSavingMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }

                if environment.settings.powerSavingMode == .automatic {
                    LabeledContent("Режим iOS сейчас") {
                        Text(environment.settings.isSystemLowPowerMode ? "Энергосбережение активно" : "Обычный")
                            .foregroundStyle(environment.settings.isSystemLowPowerMode ? .orange : .secondary)
                    }
                }
            } header: {
                Text("Поведение и энергия")
            } footer: {
                Text(environment.settings.powerSavingMode.description)
            }
        }
        .navigationTitle("Оформление")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - App Icon Picker (Никсея Mascot Collection)

struct SettingsAppIconView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isChanging = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 94, maximum: 120), spacing: 14, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(AppIconOption.Category.allCases) { category in
                    let items = AppIconOption.allCases.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.title)
                            .font(.headline)
                            .padding(.horizontal, 4)

                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(items) { option in
                                iconTile(option)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Иконка приложения")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Иконка приложения", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func iconTile(_ option: AppIconOption) -> some View {
        let isSelected = environment.settings.appIcon == option
        return Button {
            guard !isChanging, !isSelected else { return }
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
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(option.previewAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 78, height: 78)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(
                                    isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                                    lineWidth: isSelected ? 2.5 : 0.75
                                )
                        }
                        .shadow(color: .black.opacity(isSelected ? 0.28 : 0.14), radius: isSelected ? 10 : 5, y: 4)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white, Color.accentColor)
                            .offset(x: 6, y: -6)
                    }
                }

                Text(option.title)
                    .font(.caption.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(
                isSelected ? Color.accentColor.opacity(0.10) : Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(isChanging)
    }
}

// MARK: - Playback & Downloads

struct SettingsPlaybackView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var confirmDeleteAllDownloads = false
    @State private var resetMessage: String?

    var body: some View {
        let preferences = environment.playback.preferences
        Form {
            Section {
                Picker("Видеоплеер", selection: Binding(
                    get: { preferences.playerEngine },
                    set: { preferences.setPlayerEngine($0) }
                )) {
                    ForEach(PlayerEngineMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            } header: {
                Text("Режим плеера")
            } footer: {
                Text(preferences.playerEngine.subtitle)
            }

            Section {
                Picker("Приоритет качества", selection: Binding(
                    get: { preferences.preferredQuality ?? "auto" },
                    set: { preferences.setPreferredQuality($0 == "auto" ? nil : $0) }
                )) {
                    Text("Максимальное (Авто)").tag("auto")
                    ForEach(PlaybackPreferences.qualityOptions, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }

                Picker("Скорость по умолчанию", selection: Binding(
                    get: { preferences.rate },
                    set: { environment.playback.setRate($0) }
                )) {
                    ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                        Text(rateLabel(rate)).tag(rate)
                    }
                }

                Picker("Шаг перемотки", selection: Binding(
                    get: { preferences.seekStepSeconds },
                    set: { preferences.setSeekStepSeconds($0) }
                )) {
                    ForEach(PlaybackPreferences.seekSteps, id: \.self) { step in
                        Text("\(step) с").tag(step)
                    }
                }

                Picker("Пропуск заставки", selection: Binding(
                    get: { preferences.openingSkipSeconds },
                    set: { preferences.setOpeningSkipSeconds($0) }
                )) {
                    ForEach(PlaybackPreferences.openingSkipOptions, id: \.self) { step in
                        Text("+\(step) с").tag(step)
                    }
                }

                Toggle("Следующая серия автоматически", isOn: Binding(
                    get: { preferences.autoPlayNext },
                    set: { environment.playback.setAutoPlayNext($0) }
                ))

                Toggle("Картинка в картинке (авто)", isOn: Binding(
                    get: { preferences.autoPictureInPicture },
                    set: { preferences.setAutoPictureInPicture($0) }
                ))

                Toggle("Заполнять экран (ландшафт)", isOn: Binding(
                    get: { preferences.fillsScreen },
                    set: { preferences.setFillsScreen($0) }
                ))

                Toggle("Только горизонтальная ориентация", isOn: Binding(
                    get: { preferences.onlyLandscape },
                    set: { preferences.setOnlyLandscape($0) }
                ))
            } header: {
                Text("Воспроизведение")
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
                    Text("Для новых тайтлов плеер автоматически выбирает озвучку и источник с наибольшим числом серий (субтитры всегда ниже озвучек).")
                }
            }

            Section("Офлайн-загрузки") {
                Toggle("Загружать только по Wi-Fi", isOn: Binding(
                    get: { preferences.wifiOnlyDownloads },
                    set: { preferences.setWifiOnlyDownloads($0) }
                ))

                Picker("Качество загрузки", selection: Binding(
                    get: { preferences.downloadQuality ?? "auto" },
                    set: { preferences.setDownloadQuality($0 == "auto" ? nil : $0) }
                )) {
                    Text("Максимальное").tag("auto")
                    ForEach(PlaybackPreferences.qualityOptions, id: \.self) { quality in
                        Text(quality).tag(quality)
                    }
                }

                NavigationLink {
                    DownloadsView(releaseID: nil)
                } label: {
                    LabeledContent("Управление загрузками") {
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
        .navigationTitle("Плеер и загрузки")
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

    private func rateLabel(_ rate: Double) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0...2))))×"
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

// MARK: - Data & Cache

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
            "Закладки и их статусы исчезнут с этого устройства. Если вы вошли в аккаунт, списки будут очищены и на сервере. Экспортированный файл останется."
        case .history:
            "История просмотров и позиции серий будут удалены с этого устройства. Закладки останутся; серверная история Anixart не затрагивается."
        }
    }
}

struct SettingsDataView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var exportDocument: BookmarkArchiveDocument?
    @State private var exportFormat: BookmarkExportFormat = .json
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingClear: LibraryClearTarget?
    @State private var dataMessage: String?
    @State private var diskCacheBytes: Int64 = 0

    var body: some View {
        let footprint = environment.library.footprint()
        let limitBytes = Int64(environment.settings.imageCacheLimit.bytes)
        let cacheFraction = limitBytes > 0 ? min(1.0, Double(diskCacheBytes) / Double(limitBytes)) : 0

        Form {
            Section("Занято на устройстве") {
                LabeledContent("Закладки") {
                    Text("\(RussianPlural.bookmarks(footprint.bookmarksCount)) · \(byteText(footprint.bookmarksBytes))")
                }
                LabeledContent("История") {
                    Text("\(RussianPlural.records(footprint.historyCount)) · \(byteText(footprint.historyBytes))")
                }
                NavigationLink {
                    DownloadsView(releaseID: nil)
                } label: {
                    LabeledContent("Офлайн-загрузки") {
                        Text(downloadsSummary)
                            .foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Кэш изображений")
                        Spacer()
                        Text("\(ByteCountFormatter.string(fromByteCount: diskCacheBytes, countStyle: .file)) / \(environment.settings.imageCacheLimit.title)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: cacheFraction)
                        .tint(cacheFraction > 0.85 ? .orange : Color.accentColor)
                }
                .padding(.vertical, 2)

                Picker("Лимит кэша изображений", selection: Binding(
                    get: { environment.settings.imageCacheLimit },
                    set: { environment.settings.setImageCacheLimit($0) }
                )) {
                    ForEach(ImageCacheLimitMB.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                }
            }

            Section {
                Menu {
                    Button {
                        prepareExport(format: .json)
                    } label: {
                        Label("JSON (полный бэкап для импорта)", systemImage: "curlybraces")
                    }
                    Button {
                        prepareExport(format: .csv)
                    } label: {
                        Label("CSV (таблица)", systemImage: "tablecells")
                    }
                    Button {
                        prepareExport(format: .txt)
                    } label: {
                        Label("TXT (читаемый список)", systemImage: "doc.plaintext")
                    }
                } label: {
                    Label("Экспортировать закладки", systemImage: "square.and.arrow.up")
                }
                .disabled(footprint.bookmarksCount == 0)

                Button {
                    isImporting = true
                } label: {
                    Label("Импортировать закладки (JSON)", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Резервная копия")
            } footer: {
                Text("JSON сохраняет закладки для переноса и объединяется по дате изменения без потери локальных записей. CSV и TXT удобны для просмотра или импорта в сторонние сервисы.")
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

                Button("Очистить закладки", role: .destructive) {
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
        .navigationTitle("Данные и кэш")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            diskCacheBytes = AppSettingsStore.currentDiskCacheBytes()
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: exportFormat.contentType,
            defaultFilename: Self.exportFilename(format: exportFormat)
        ) { result in
            switch result {
            case .success:
                dataMessage = "Закладки сохранены (\(exportFormat.fileExtension.uppercased()))"
            case .failure(let error):
                dataMessage = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                importArchive(from: url)
            case .failure(let error):
                dataMessage = error.localizedDescription
            }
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

    private func prepareExport(format: BookmarkExportFormat) {
        do {
            let data = try format.encode(bookmarks: environment.library.bookmarks)
            exportFormat = format
            exportDocument = BookmarkArchiveDocument(data: data)
            isExporting = true
        } catch {
            dataMessage = error.localizedDescription
        }
    }

    private static func exportFilename(format: BookmarkExportFormat) -> String {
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
                dataMessage = "В файле нет закладок"
                return
            }
            let result = environment.library.importBookmarks(archive.bookmarks)
            guard result.total > 0 else {
                dataMessage = "Новых закладок нет: всё из файла уже есть на устройстве"
                return
            }
            var parts: [String] = []
            if result.added > 0 { parts.append("добавлено \(result.added)") }
            if result.updated > 0 { parts.append("обновлено \(result.updated)") }
            dataMessage = "Импорт закладок: " + parts.joined(separator: ", ")
        } catch {
            dataMessage = error.localizedDescription
        }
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

// MARK: - Notification Preferences (NotificationPreferenceApi)

struct SettingsNotificationPreferencesView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var prefs: NotificationPreferencesResponse?
    @State private var isLoading = false
    @State private var busyToggle: NotificationPreferenceToggle?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if !environment.session.isSignedIn {
                Section {
                    ContentUnavailableView(
                        "Войдите в аккаунт",
                        systemImage: "bell.slash",
                        description: Text("Настройки уведомлений синхронизируются с аккаунтом Anixart.")
                    )
                }
            } else if isLoading && prefs == nil {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Загрузка настроек уведомлений…")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let prefs {
                Section("Релизы") {
                    preferenceRow("Новые серии", toggle: .episode, value: prefs.isEpisodeNotificationsEnabled)
                    preferenceRow("Первая серия", toggle: .firstEpisode, value: prefs.isFirstEpisodeNotificationEnabled)
                    preferenceRow("Связанные релизы", toggle: .relatedRelease, value: prefs.isRelatedReleaseNotificationsEnabled)
                }

                Section("Сообщество и коллекции") {
                    preferenceRow("Комментарии к релизам", toggle: .comment, value: prefs.isCommentNotificationsEnabled)
                    preferenceRow("Комментарии к моим коллекциям", toggle: .myCollectionComment, value: prefs.isMyCollectionCommentNotificationsEnabled)
                    preferenceRow("Новые записи каналов", toggle: .article, value: prefs.isArticleNotificationsEnabled)
                    preferenceRow("Комментарии к моим записям", toggle: .myArticleComment, value: prefs.isMyArticleCommentNotificationsEnabled)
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
