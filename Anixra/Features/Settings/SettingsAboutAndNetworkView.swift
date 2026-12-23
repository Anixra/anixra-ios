import SwiftUI
import UIKit

// MARK: - 1. API Mirrors

enum MirrorPingStatus: Equatable, Sendable {
    case checking
    case reachable(Int)
    case unreachable

    enum Tier: Equatable, Sendable {
        case fast
        case moderate
        case slow
    }

    static func tier(forMilliseconds ms: Int) -> Tier {
        if ms < 300 { return .fast }
        if ms < 800 { return .moderate }
        return .slow
    }

    var formattedLabel: String {
        switch self {
        case .checking: "…"
        case .reachable(let ms): "\(ms) мс"
        case .unreachable: "Недоступно"
        }
    }
}

struct SettingsMirrorsView: View {
    @Environment(AppEnvironment.self) private var environment

    @State private var mirrors: [URL] = []
    @State private var selectedMirror: URL?
    @State private var isRefreshingMirrors = false
    @State private var isPinging = false
    @State private var pingResults: [URL: MirrorPingStatus] = [:]
    @State private var mirrorStatus: String?

    var body: some View {
        Form {
            Section {
                if mirrors.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Загрузка зеркал…")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(Array(mirrors.enumerated()), id: \.element) { index, mirror in
                        let isSelected = selectedMirror == mirror
                        Button {
                            AnixraHaptics.selection()
                            selectedMirror = mirror
                            Task { await environment.api.selectMirror(mirror) }
                            mirrorStatus = "Выбрано: \(mirror.host ?? mirror.absoluteString)"
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mirror.host ?? mirror.absoluteString)
                                        .foregroundStyle(.primary)
                                    Text(index == 0 ? "Основной узел" : "Резервный #\(index)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let ping = pingResults[mirror] {
                                    pingBadge(ping)
                                }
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
                }
            } header: {
                Text("Доступные узлы")
            } footer: {
                if let mirrorStatus {
                    Text(mirrorStatus)
                } else {
                    Text("Используется один основной узел и до двух резервных. При сетевом сбое клиент автоматически переключается на доступное зеркало.")
                }
            }

            Section {
                Button {
                    Task { await refreshMirrors() }
                } label: {
                    if isRefreshingMirrors {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Обновление…")
                        }
                    } else {
                        Text("Обновить список зеркал")
                    }
                }
                .disabled(isRefreshingMirrors)
            }
        }
        .navigationTitle("Зеркала API")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await pingAllMirrors() }
                } label: {
                    if isPinging {
                        ProgressView()
                    } else {
                        Label("Проверить", systemImage: "speedometer")
                    }
                }
                .disabled(isPinging || mirrors.isEmpty)
                .accessibilityLabel("Проверить задержку зеркал")
            }
        }
        .task { await loadMirrors() }
    }

    @ViewBuilder
    private func pingBadge(_ status: MirrorPingStatus) -> some View {
        switch status {
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .reachable(let ms):
            let color: Color = switch MirrorPingStatus.tier(forMilliseconds: ms) {
            case .fast: .green
            case .moderate: .orange
            case .slow: .red
            }
            Text(status.formattedLabel)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(color)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(color.opacity(0.14), in: Capsule())
        case .unreachable:
            Text(status.formattedLabel)
                .font(.caption.weight(.medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.14), in: Capsule())
        }
    }

    private func loadMirrors() async {
        let config = await environment.api.configuration()
        mirrors = config.mirrors
        selectedMirror = config.selected
        await refreshMirrors()
    }

    private func refreshMirrors() async {
        isRefreshingMirrors = true
        defer { isRefreshingMirrors = false }
        do {
            try await environment.api.refreshMirrors()
            let config = await environment.api.configuration()
            mirrors = config.mirrors
            selectedMirror = config.selected
            mirrorStatus = "Список зеркал обновлён"
        } catch {
            mirrorStatus = error.localizedDescription
        }
    }

    private func pingAllMirrors() async {
        let targets = mirrors
        guard !targets.isEmpty, !isPinging else { return }
        isPinging = true
        defer { isPinging = false }

        for url in targets {
            pingResults[url] = .checking
        }

        let proxySettings = environment.settings.proxy
        let proxyPassword = KeychainTokenStore.readProxyPassword()
        let sessionConfig = proxySettings.makeURLSessionConfiguration(password: proxyPassword)
        sessionConfig.timeoutIntervalForRequest = 6
        sessionConfig.timeoutIntervalForResource = 6
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: sessionConfig)
        defer { session.finishTasksAndInvalidate() }

        var reachableCount = 0
        await withTaskGroup(of: (URL, MirrorPingStatus).self) { group in
            for baseURL in targets {
                group.addTask {
                    let probeURL = baseURL.appendingPathComponent("config/toggles")
                    var request = URLRequest(url: probeURL)
                    request.httpMethod = "GET"
                    request.cachePolicy = .reloadIgnoringLocalCacheData
                    request.timeoutInterval = 6
                    request.setValue("Anixra/1.0 iOS", forHTTPHeaderField: "User-Agent")

                    let clock = ContinuousClock()
                    let started = clock.now
                    do {
                        let (_, response) = try await session.data(for: request)
                        let elapsed = started.duration(to: clock.now)
                        let ms = Int(elapsed.components.seconds * 1_000)
                            + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
                        if let http = response as? HTTPURLResponse, http.statusCode < 500 {
                            return (baseURL, .reachable(max(1, ms)))
                        }
                        return (baseURL, .unreachable)
                    } catch {
                        return (baseURL, .unreachable)
                    }
                }
            }

            for await (url, status) in group {
                pingResults[url] = status
                if case .reachable = status {
                    reachableCount += 1
                }
            }
        }

        AnixraHaptics.selection()
        mirrorStatus = "Доступно узлов: \(reachableCount) из \(targets.count)"
    }
}

// MARK: - 2. Proxy Server

struct SettingsProxyView: View {
    @Environment(AppEnvironment.self) private var environment

    @State private var proxyType: NetworkProxyType = .none
    @State private var proxyHost: String = ""
    @State private var proxyPortText: String = "8080"
    @State private var proxyUsername: String = ""
    @State private var proxyPassword: String = ""
    @State private var isTestingConnection = false
    @State private var proxyStatus: String?
    @State private var proxyStatusIsError = false

    var body: some View {
        Form {
            Section("Режим подключения") {
                ForEach(NetworkProxyType.allCases) { item in
                    let isSelected = proxyType == item
                    Button {
                        AnixraHaptics.selection()
                        proxyType = item
                    } label: {
                        HStack {
                            Text(item.title)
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
            }

            if proxyType != .none {
                Section("Сервер") {
                    TextField("Хост (IP или домен)", text: $proxyHost)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    TextField("Порт", text: $proxyPortText)
                        .keyboardType(.numberPad)
                }

                Section("Авторизация (необязательно)") {
                    TextField("Логин", text: $proxyUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Пароль", text: $proxyPassword)
                }
            }

            Section {
                Button("Применить настройки") {
                    applyProxySettings()
                }
                .disabled(proxyType != .none && !isProxyFormValid)

                Button {
                    Task { await testConnection() }
                } label: {
                    if isTestingConnection {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Проверка соединения…")
                        }
                    } else {
                        Text("Проверить соединение")
                    }
                }
                .disabled(isTestingConnection)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let proxyStatus {
                        Text(proxyStatus)
                            .foregroundStyle(proxyStatusIsError ? .red : .green)
                    }
                    Text("Пароль прокси хранится только в системном Keychain и никогда не попадает в диагностику.")
                }
            }
        }
        .navigationTitle("Прокси-сервер")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { loadSavedProxy() }
    }

    private var parsedPort: Int {
        Int(proxyPortText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private var isProxyFormValid: Bool {
        !proxyHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...65535).contains(parsedPort)
    }

    private func loadSavedProxy() {
        let saved = environment.settings.proxy
        proxyType = saved.type
        proxyHost = saved.host
        proxyPortText = saved.port > 0 ? String(saved.port) : "8080"
        proxyUsername = saved.username
        proxyPassword = KeychainTokenStore.readProxyPassword() ?? ""
    }

    private func applyProxySettings() {
        let updated = NetworkProxySettings(
            type: proxyType,
            host: proxyHost.trimmingCharacters(in: .whitespacesAndNewlines),
            port: proxyType == .none ? 8080 : parsedPort,
            username: proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let passwordToSave = proxyType == .none ? nil : proxyPassword
        environment.settings.setProxy(updated, password: passwordToSave)
        Task {
            await environment.api.applyProxy(updated, password: passwordToSave)
        }
        AnixraHaptics.success()
        proxyStatusIsError = false
        proxyStatus = updated.isEnabled
            ? "Прокси \(updated.type.title) (\(updated.trimmedHost):\(updated.port)) применён"
            : "Прокси выключен — используется прямое соединение"
    }

    private func testConnection() async {
        isTestingConnection = true
        defer { isTestingConnection = false }
        do {
            let result = try await environment.api.pingConnection()
            AnixraHaptics.success()
            proxyStatusIsError = false
            proxyStatus = "Соединение работает: \(result.host) · \(result.latencyMs) мс"
        } catch {
            AnixraHaptics.error()
            proxyStatusIsError = true
            proxyStatus = "Не удалось подключиться: \(error.localizedDescription)"
        }
    }
}

// MARK: - About, Credits, Support & Open Source Licenses

struct SettingsAboutView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isCheckingUpdate = false
    @State private var updateResult: AppUpdateCheckResult?
    @State private var updateError: String?

    private var shortVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private var buildNumber: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Image(environment.settings.appIcon.previewAssetName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 82, height: 82)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: Color.accentColor.opacity(0.28), radius: 14, y: 6)

                    VStack(spacing: 4) {
                        Text("Anixra")
                            .font(.title2.weight(.bold))
                        Text("Нативный open-source клиент Anixart для iOS 26+")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: 8) {
                        Text("Версия \(shortVersion) (\(buildNumber))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }

                    Text("© 2026 l1ratch · Неофициальный бесплатный клиент с открытым исходным кодом")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .listRowBackground(Color.clear)

            Section("Обновления") {
                Button {
                    Task { await checkForUpdates() }
                } label: {
                    HStack {
                        Label("Проверить обновления", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if isCheckingUpdate {
                            ProgressView()
                        }
                    }
                }
                .disabled(isCheckingUpdate)

                if let result = updateResult {
                    if result.isUpdateAvailable {
                        Link(destination: result.releaseURL) {
                            Label("Доступна версия \(result.latestVersion) — открыть релиз", systemImage: "arrow.down.circle.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    } else {
                        Label("Установлена актуальная версия (\(result.latestVersion))", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                    }
                } else if let updateError {
                    Text(updateError)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let installURL = URL(string: "https://anixra.github.io/anixra-ios/") {
                    Link(destination: installURL) {
                        Label("Страница установки и релизов", systemImage: "safari")
                    }
                }
            }

            Section("Разработчик и сообщество") {
                if let devURL = URL(string: "https://github.com/l1ratch") {
                    Link(destination: devURL) {
                        LabeledContent {
                            Text("GitHub")
                                .foregroundStyle(.secondary)
                        } label: {
                            Label("l1ratch — разработчик", systemImage: "person.fill")
                        }
                    }
                }

                if let repoURL = URL(string: "https://github.com/Anixra/anixra-ios") {
                    Link(destination: repoURL) {
                        Label("Исходный код на GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }

                if let contributorsURL = URL(string: "https://github.com/Anixra/anixra-ios/graphs/contributors") {
                    Link(destination: contributorsURL) {
                        Label("Контрибьюторы проекта", systemImage: "person.2.fill")
                    }
                }

                if let issuesURL = URL(string: "https://github.com/Anixra/anixra-ios/issues") {
                    Link(destination: issuesURL) {
                        Label("Сообщить об ошибке или предложить идею", systemImage: "ladybug")
                    }
                }
            }

            Section("Благодарности и поддержка") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Спасибо команде Anixart")
                        .font(.subheadline.weight(.semibold))
                    Text("Приложение Anixra существует благодаря сервису Anixart. Если вы хотите, чтобы сервис и дальше развивался и стабильно работал — поддерживайте команду Anixart напрямую в официальном приложении.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Поддержать разработку Anixra")
                        .font(.subheadline.weight(.semibold))
                    Text("Anixra — бесплатный некоммерческий open-source проект. Если вам нравится приложение и хочется поддержать разработку Anixra и других проектов l1ratch (в том числе на покупку аккаунта разработчика Apple для официальных сборок и TestFlight), актуальные способы поддержки (Boosty / Tribute) публикуются на странице проекта.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)

                if let supportURL = URL(string: "https://github.com/Anixra/anixra-ios") {
                    Link(destination: supportURL) {
                        Label("Поддержать проект на странице Anixra", systemImage: "heart.fill")
                            .foregroundStyle(.pink)
                    }
                }
            }

            Section("Ресурсы и диагностика") {
                NavigationLink(value: AppRoute.settingsSubroute(.licenses)) {
                    Label("Лицензии открытого ПО", systemImage: "doc.text")
                }

                if let faqURL = URL(string: "https://anixart.tv/faq") {
                    Link(destination: faqURL) {
                        Label("Помощь (FAQ Anixart)", systemImage: "questionmark.circle")
                    }
                }

                if let rulesURL = URL(string: "https://anixart.tv/rules") {
                    Link(destination: rulesURL) {
                        Label("Правила сообщества", systemImage: "list.bullet.clipboard")
                    }
                }

                NavigationLink(value: AppRoute.settingsSubroute(.diagnostics)) {
                    Label("Диагностика для поддержки", systemImage: "stethoscope")
                }
            }
        }
        .navigationTitle("О приложении")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func checkForUpdates() async {
        isCheckingUpdate = true
        updateError = nil
        defer { isCheckingUpdate = false }
        do {
            updateResult = try await AppUpdateChecker.checkLatest(currentVersion: shortVersion)
            AnixraHaptics.light()
        } catch {
            updateError = "Не удалось проверить обновления: \(error.localizedDescription)"
        }
    }
}

// MARK: - Open Source Licenses

struct SettingsLicensesView: View {
    private struct LicenseEntry: Identifiable {
        let id: String
        let name: String
        let author: String
        let license: String
        let summary: String
        let url: URL
    }

    private let entries: [LicenseEntry] = [
        LicenseEntry(
            id: "nuke",
            name: "Nuke & NukeUI",
            author: "Alexander Grebenyuk (kean)",
            license: "MIT License",
            summary: "Асинхронная загрузка, декодирование и кэширование изображений в SwiftUI.",
            url: URL(string: "https://github.com/kean/Nuke")!
        ),
        LicenseEntry(
            id: "xcodegen",
            name: "XcodeGen",
            author: "Yonas Kolb",
            license: "MIT License",
            summary: "Генерация проекта Xcode из декларативной спецификации project.yml.",
            url: URL(string: "https://github.com/yonaskolb/XcodeGen")!
        ),
        LicenseEntry(
            id: "swift",
            name: "Swift, SwiftUI, AVKit & Swift Testing",
            author: "Apple Inc. / Swift.org",
            license: "Apache License 2.0 / Apple SDK",
            summary: "Язык Swift 6, нативные системные фреймворки iOS 26 и тестовый фреймворк.",
            url: URL(string: "https://www.swift.org/")!
        ),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(entries) { entry in
                    Link(destination: entry.url) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(entry.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(entry.license)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                            Text(entry.author)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(entry.summary)
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 3)
                    }
                }
            } header: {
                Text("Используемое открытое ПО")
            } footer: {
                Text("Все указанные библиотеки и инструменты принадлежат их авторам и распространяются по условиям соответствующих лицензий.")
            }
        }
        .navigationTitle("Лицензии")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Support Diagnostics

struct SettingsDiagnosticsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var diagnostics: DiagnosticsReport?
    @State private var diagnosticsMessage: String?

    var body: some View {
        Form {
            Section {
                if let diagnostics {
                    let containerDiag = AnixraSharedContainer.shared.diagnostics
                    LabeledContent("Версия", value: "\(diagnostics.appVersion) (\(diagnostics.build))")
                    LabeledContent("Bundle ID", value: Bundle.main.bundleIdentifier ?? "app.anixra.ios")
                    LabeledContent("Хранилище", value: containerDiag.mode.title)
                    if let groupID = containerDiag.appGroupID {
                        LabeledContent("App Group", value: groupID)
                    }
                    LabeledContent("Папка Anixra", value: "Anixra/{widgets,background,spotlight}")
                    LabeledContent("API", value: "Anixart 11.1 · \(diagnostics.apiVersionCode)")
                    LabeledContent("Зеркало", value: "\(diagnostics.mirrorHost) · из \(diagnostics.mirrorCount)")
                    LabeledContent("Прокси", value: environment.settings.proxy.isEnabled ? environment.settings.proxy.type.title : "Выключен")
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

                    Button {
                        AnixraHaptics.light()
                        let testError = NSError(
                            domain: "app.anixra.ios.diagnostics",
                            code: 999,
                            userInfo: [NSLocalizedDescriptionKey: "Тестовый отчёт об ошибке из Диагностики Anixra"]
                        )
                        ErrorTracking.capture(testError, category: "diagnostics_test", extra: [
                            "source": "SettingsDiagnosticsView",
                            "mirror": diagnostics.mirrorHost,
                        ])
                        diagnosticsMessage = ErrorTracking.resolvedDSN() != nil
                            ? "Тестовый отчёт отправлен в Better Stack"
                            : "Отправка пропущена: Better Stack DSN не задан в этой сборке"
                    } label: {
                        Label("Отправить тестовый отчёт", systemImage: "paperplane")
                    }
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
                Text("Отчёт не содержит токенов, паролей прокси, query-параметров, заголовков и тел запросов.")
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
        let containerDiag = AnixraSharedContainer.shared.diagnostics
        let storageSummary: String
        if let groupID = containerDiag.appGroupID {
            storageSummary = "\(containerDiag.mode.title) (\(groupID))"
        } else {
            storageSummary = containerDiag.mode.title
        }
        diagnostics = DiagnosticsReport(
            appVersion: version,
            build: build,
            apiVersionCode: AnixartAPIClient.versionCode,
            mirrorHost: configuration.selected.host ?? "—",
            mirrorCount: configuration.mirrors.count,
            account: account,
            failures: failures,
            storageSummary: storageSummary
        )
    }
}
