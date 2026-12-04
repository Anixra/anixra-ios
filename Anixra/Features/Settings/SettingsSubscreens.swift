import Nuke
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Appearance & Home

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
                    Text("Акцентный цвет")
                        .font(.subheadline)
                    HStack(spacing: 12) {
                        ForEach(AccentColorPreset.allCases) { preset in
                            Button {
                                environment.appearance.setAccentPreset(preset)
                            } label: {
                                Circle()
                                    .fill(preset.color)
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        if environment.appearance.selectedPreset == preset {
                                            Image(systemName: "checkmark")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(preset.title)
                        }
                        Spacer()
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
                }
                .padding(.vertical, 4)
            } header: {
                Text("Оформление")
            } footer: {
                Text("«Как в системе» следует за настройкой iOS. Плеер всегда остаётся тёмным.")
            }

            Section {
                Picker("Вкладка по умолчанию", selection: Binding(
                    get: { environment.home.defaultSection },
                    set: { environment.home.setDefaultSection($0) }
                )) {
                    ForEach(HomeSection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                LabeledContent("Моя вкладка", value: environment.home.isCustomConfigured ? "Настроена" : "Не настроена")
                Button("Сбросить настройки Главной", role: .destructive) {
                    environment.home.reset()
                }
            } header: {
                Text("Главная")
            } footer: {
                Text("Выбранная вкладка открывается при запуске приложения.")
            }
        }
        .navigationTitle("Оформление")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Playback & Downloads

struct SettingsPlaybackView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let preferences = environment.playback.preferences
        Form {
            Section {
                Picker("Скорость по умолчанию", selection: Binding(
                    get: { preferences.rate },
                    set: { environment.playback.setRate($0) }
                )) {
                    ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                        Text(rateLabel(rate)).tag(rate)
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
            } header: {
                Text("Плеер")
            } footer: {
                Text("Озвучка, источник, качество, PiP и масштабирование запоминаются автоматически внутри плеера.")
            }

            Section("Офлайн-загрузки") {
                Toggle("Загружать только по Wi-Fi", isOn: Binding(
                    get: { preferences.wifiOnlyDownloads },
                    set: { preferences.setWifiOnlyDownloads($0) }
                ))
                NavigationLink {
                    DownloadsView(releaseID: nil)
                } label: {
                    LabeledContent("Управление загрузками") {
                        Text(downloadsSummary)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Плеер и загрузки")
        .navigationBarTitleDisplayMode(.inline)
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
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingClear: LibraryClearTarget?
    @State private var dataMessage: String?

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
                NavigationLink {
                    DownloadsView(releaseID: nil)
                } label: {
                    LabeledContent("Офлайн-загрузки") {
                        Text(downloadsSummary)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button {
                    prepareExport()
                } label: {
                    Label("Экспортировать закладки", systemImage: "square.and.arrow.up")
                }
                .disabled(footprint.bookmarksCount == 0)

                Button {
                    isImporting = true
                } label: {
                    Label("Импортировать закладки", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Резервная копия")
            } footer: {
                Text("Закладки сохраняются в JSON и объединяются по дате изменения без потери локальных записей.")
            }

            Section {
                Button("Очистить кэш изображений") {
                    ImagePipeline.shared.cache.removeAll()
                    dataMessage = "Кэш изображений очищен"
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
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: Self.exportFilename()
        ) { result in
            switch result {
            case .success:
                dataMessage = "Закладки сохранены в файл"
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
        .confirmationDialog(
            "Удалить данные?",
            isPresented: Binding(
                get: { pendingClear != nil },
                set: { if !$0 { pendingClear = nil } }
            ),
            titleVisibility: .visible,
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

    private func prepareExport() {
        do {
            let archive = BookmarkArchive(bookmarks: environment.library.bookmarks)
            exportDocument = BookmarkArchiveDocument(data: try archive.encoded())
            isExporting = true
        } catch {
            dataMessage = error.localizedDescription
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

// MARK: - Mirrors

struct SettingsMirrorsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var mirrors: [URL] = []
    @State private var selectedMirror: URL?
    @State private var isRefreshing = false
    @State private var statusMessage: String?

    var body: some View {
        Form {
            Section {
                if mirrors.isEmpty {
                    HStack {
                        ProgressView()
                        Text("Загрузка зеркал…").foregroundStyle(.secondary)
                    }
                } else {
                    Picker("Зеркало API", selection: $selectedMirror) {
                        ForEach(mirrors, id: \.self) { mirror in
                            Text(mirror.host ?? mirror.absoluteString).tag(mirror)
                        }
                    }
                    Button {
                        Task { await refresh() }
                    } label: {
                        if isRefreshing {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Обновление…")
                            }
                        } else {
                            Text("Обновить список")
                        }
                    }
                    .disabled(isRefreshing)
                }
            } footer: {
                Text("При сбое сети клиент автоматически переключается на доступное зеркало.")
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Зеркала API")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .onChange(of: selectedMirror) { _, newValue in
            Task { await environment.api.selectMirror(newValue) }
            statusMessage = newValue == nil ? "Автоматический выбор зеркала" : "Выбрано \(newValue?.host ?? "")"
        }
    }

    private func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            try await environment.api.refreshMirrors()
            let configuration = await environment.api.configuration()
            mirrors = configuration.mirrors
            selectedMirror = configuration.selected
            statusMessage = "Список зеркал обновлён"
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

// MARK: - About & Support Diagnostics

struct SettingsAboutView: View {
    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (version, build) {
        case let (v?, b?) where !v.isEmpty && !b.isEmpty:
            return "\(v) (\(b))"
        case let (v?, _) where !v.isEmpty:
            return v
        default:
            return "—"
        }
    }

    var body: some View {
        Form {
            Section("Anixra") {
                LabeledContent("Версия", value: versionString)
                if let url = URL(string: "https://github.com/Anixra/anixra-ios") {
                    Link(destination: url) {
                        Label("Репозиторий GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
            }

            Section {
                NavigationLink {
                    SettingsDiagnosticsView()
                } label: {
                    Label("Диагностика для поддержки", systemImage: "stethoscope")
                }
            } footer: {
                Text("Техническая информация о сборке, зеркале и последних ошибках сети без токенов и личных данных.")
            }
        }
        .navigationTitle("О приложении")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsDiagnosticsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var diagnostics: DiagnosticsReport?
    @State private var diagnosticsMessage: String?

    var body: some View {
        Form {
            Section {
                if let diagnostics {
                    LabeledContent("Версия", value: "\(diagnostics.appVersion) (\(diagnostics.build))")
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "app.anixra.ios")
                    LabeledContent("API", value: "11 BETA 3 · \(diagnostics.apiVersionCode)")
                    LabeledContent("Зеркало", value: "\(diagnostics.mirrorHost) · из \(diagnostics.mirrorCount)")
                    LabeledContent("Режим", value: diagnostics.account)
                    if diagnostics.failures.isEmpty {
                        LabeledContent("Ошибки", value: "Не было")
                    } else {
                        ForEach(diagnostics.failures.suffix(5)) { failure in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(failure.path)
                                    .font(.footnote.monospaced())
                                Text("\(failure.reason) · \(failure.host) · \(failure.date.formatted(date: .omitted, time: .standard))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if diagnostics.failures.count > 5 {
                            Text("Ещё \(diagnostics.failures.count - 5) в скопированном отчёте")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        UIPasteboard.general.string = diagnostics.text()
                        diagnosticsMessage = "Отчёт скопирован"
                    } label: {
                        Label("Скопировать отчёт", systemImage: "doc.on.doc")
                    }
                    Button {
                        Task {
                            await environment.api.clearFailures()
                            await loadDiagnostics()
                            diagnosticsMessage = "Список ошибок очищен"
                        }
                    } label: {
                        Label("Очистить список ошибок", systemImage: "trash")
                    }
                    .disabled(diagnostics.failures.isEmpty)
                } else {
                    HStack {
                        ProgressView()
                        Text("Сбор диагностики…").foregroundStyle(.secondary)
                    }
                }
                if let diagnosticsMessage {
                    Text(diagnosticsMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Отчёт не содержит токенов, query-параметров, заголовков и тел запросов.")
            }
        }
        .navigationTitle("Диагностика")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadDiagnostics() }
    }

    private func loadDiagnostics() async {
        let configuration = await environment.api.configuration()
        let failures = await environment.api.recentFailures()
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        let account: String
        if environment.session.isSignedIn, let profile = environment.session.profile {
            account = "аккаунт ID \(profile.id)"
        } else {
            account = "гость"
        }
        diagnostics = DiagnosticsReport(
            appVersion: version,
            build: build,
            apiVersionCode: AnixartAPIClient.versionCode,
            mirrorHost: configuration.selected.host ?? "—",
            mirrorCount: configuration.mirrors.count,
            account: account,
            failures: failures
        )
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
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func flip(_ toggle: NotificationPreferenceToggle) async {
        guard prefs != nil else { return }
        busyToggle = toggle
        errorMessage = nil
        defer { busyToggle = nil }
        applyLocalFlip(toggle)
        do {
            _ = try await environment.api.toggleNotificationPreference(toggle)
        } catch {
            applyLocalFlip(toggle)
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func applyLocalFlip(_ toggle: NotificationPreferenceToggle) {
        guard var current = prefs else { return }
        switch toggle {
        case .episode: current.isEpisodeNotificationsEnabled.toggle()
        case .firstEpisode: current.isFirstEpisodeNotificationEnabled.toggle()
        case .relatedRelease: current.isRelatedReleaseNotificationsEnabled.toggle()
        case .reportProcess: current.isReportProcessNotificationsEnabled.toggle()
        case .comment: current.isCommentNotificationsEnabled.toggle()
        case .myCollectionComment: current.isMyCollectionCommentNotificationsEnabled.toggle()
        case .article: current.isArticleNotificationsEnabled.toggle()
        case .myArticleComment: current.isMyArticleCommentNotificationsEnabled.toggle()
        }
        prefs = current
    }
}
