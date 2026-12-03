import CoreImage
import Nuke
import NukeUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AuthMode: Int, Identifiable {
    case password
    case qr

    var id: Int { rawValue }
}

/// Which destructive action the confirmation dialog is about.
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

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var mirrors: [URL] = []
    @State private var selectedMirror: URL?
    @State private var statusMessage: String?
    @State private var isRefreshing = false
    @State private var authMode: AuthMode?
    @State private var exportDocument: BookmarkArchiveDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingClear: LibraryClearTarget?
    @State private var dataMessage: String?
    @State private var diagnostics: DiagnosticsReport?
    @State private var diagnosticsMessage: String?

    var body: some View {
        Form {
            accountSection
            appearanceSection
            playbackSection
            homeSection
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
            } header: {
                Text("API")
            } footer: {
                Text("Anixart 11 BETA 3 • versionCode \(AnixartAPIClient.versionCode)\nЗеркала загружаются с /config/urls")
            }

            dataSection

            diagnosticsSection

            Section("О приложении") {
                LabeledContent("Название", value: "Anixra")
                LabeledContent("Bundle ID", value: "app.anixra.ios")
                LabeledContent("API", value: "Anixart 11 BETA 3")
                LabeledContent("Гостевой режим", value: "Включён по умолчанию")
            }

            if let statusMessage {
                Section {
                    Text(statusMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Настройки")
        .toolbarTitleDisplayMode(.inlineLarge)
        .task {
            await refresh()
            await loadDiagnostics()
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode)
                .environment(environment)
                .environment(environment.session)
        }
        .onChange(of: selectedMirror) { _, newValue in
            Task { await environment.api.selectMirror(newValue) }
            statusMessage = newValue == nil ? "Автоматический выбор зеркала" : "Выбрано \(newValue?.host ?? "")"
        }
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

    /// Account management lives here, not in the catalog tabs. The guest mode
    /// stays fully usable: no tab requires a session, and both sign-in methods
    /// are offered without navigating away from Settings.
    @ViewBuilder
    private var accountSection: some View {
        let session = environment.session
        Section {
            if session.isSignedIn, let profile = session.profile {
                HStack(spacing: 12) {
                    PosterImage(url: URL(string: profile.avatar))
                        .frame(width: 52, height: 52)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(profile.login).font(.headline)
                        Text("ID \(profile.id)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                Label("Закладки и история синхронизируются с Anixart", systemImage: "checkmark.icloud")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Выйти из аккаунта", role: .destructive) { session.logout() }
            } else {
                Label("Гостевой режим", systemImage: "person.crop.circle.badge.questionmark")
                    .font(.headline)
                Text("Каталог, поиск и закладки доступны без входа. Войдите, чтобы синхронизировать списки и историю между устройствами.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    authMode = .password
                } label: {
                    Label("Войти по логину и паролю", systemImage: "person.badge.key")
                }
                Button {
                    authMode = .qr
                } label: {
                    Label("Войти по QR-коду", systemImage: "qrcode")
                }
            }
        } header: {
            Text("Аккаунт")
        } footer: {
            Text(session.isSignedIn
                 ? "Токен хранится в Keychain, профиль — в защищённом локальном хранилище."
                 : "Без аккаунта приложение работает в гостевом режиме.")
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Тема", selection: Binding(
                get: { environment.appearance.theme },
                set: { environment.appearance.setTheme($0) }
            )) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.title).tag(theme)
                }
            }
        } header: {
            Text("Оформление")
        } footer: {
            Text("«Как в системе» следует за настройкой iOS и меняется на лету. Плеер всегда остаётся тёмным: светлая тема не должна поднимать яркость подписей над кадром.")
        }
    }

    /// Only the two defaults that apply to every session. Dubber, source,
    /// quality, PiP and the landscape mode are chosen in the player and
    /// remembered there; a second copy of those controls here was noise.
    private var playbackSection: some View {
        let preferences = environment.playback.preferences
        return Section {
            Picker("Скорость", selection: Binding(
                get: { preferences.rate },
                set: { environment.playback.setRate($0) }
            )) {
                ForEach(PlaybackPreferences.rates, id: \.self) { rate in
                    Text(rateLabel(rate)).tag(rate)
                }
            }
            Toggle("Следующая серия автоматически", isOn: Binding(
                get: { preferences.autoPlayNext },
                set: { environment.playback.setAutoPlayNext($0) }
            ))
        } header: {
            Text("Воспроизведение")
        } footer: {
            Text("Скорость и автопереход действуют на каждую сессию. Озвучка, источник, качество, PiP и режим экрана выбираются в плеере и запоминаются автоматически.")
        }
    }

    private func rateLabel(_ rate: Double) -> String {
        "\(rate.formatted(.number.precision(.fractionLength(0...2))))×"
    }

    private var homeSection: some View {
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
            Text("Вкладка по умолчанию открывается при запуске. Фильтр «Моей вкладки» хранится только на устройстве.")
        }
    }

    /// Real sizes of what the app keeps on the device, a versioned backup of
    /// the bookmark list, and the destructive actions behind a confirmation.
    /// The numbers come from the encoded payloads, not from a row-count guess.
    private var dataSection: some View {
        let footprint = environment.library.footprint()
        return Section {
            LabeledContent("Закладки") {
                Text("\(RussianPlural.bookmarks(footprint.bookmarksCount)) · \(Self.byteText(footprint.bookmarksBytes))")
            }
            LabeledContent("История") {
                Text("\(RussianPlural.records(footprint.historyCount)) · \(Self.byteText(footprint.historyBytes))")
            }
            NavigationLink(value: AppRoute.downloads(nil)) {
                LabeledContent("Загрузки") {
                    Text(downloadsSummary)
                        .foregroundStyle(.secondary)
                }
            }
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
            Button("Очистить историю", role: .destructive) {
                pendingClear = .history
            }
            .disabled(footprint.historyCount == 0)
            Button("Очистить закладки", role: .destructive) {
                pendingClear = .bookmarks
            }
            .disabled(footprint.bookmarksCount == 0)
            Button("Очистить кэш изображений") {
                ImagePipeline.shared.cache.removeAll()
                dataMessage = "Кэш изображений очищен"
            }
        } header: {
            Text("Данные и кэш")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Закладки выгружаются в JSON версии 1 вместе со статусами и датами. Импорт только добавляет и обновляет записи на этом устройстве — серверные списки он не меняет. Кэш изображений хранится отдельно и в размерах выше не учтён.")
                if let dataMessage {
                    Text(dataMessage)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Version, mirror and the last failed calls in one place, with a copy
    /// button for support. Everything here is safe to paste: no token, no
    /// query string, no headers.
    private var diagnosticsSection: some View {
        Section {
            if let diagnostics {
                LabeledContent("Версия", value: "\(diagnostics.appVersion) (\(diagnostics.build))")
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
        } header: {
            Text("Диагностика")
        } footer: {
            Text("Отчёт содержит версию, выбранное зеркало и пути последних ошибок. Токены, query-параметры, заголовки и тела запросов в него не записываются.")
        }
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

    private static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private var downloadsSummary: String {
        let records = environment.downloads.records
        guard !records.isEmpty else { return "Нет" }
        let completed = records.filter { $0.state == .completed }.count
        let bytes = records.reduce(Int64(0)) { $0 + $1.bytes }
        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return "\(completed) · \(size)"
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

struct AuthView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Int
    @State private var login = ""
    @State private var password = ""
    @State private var qr: QrLoginViewModel?
    @State private var isLoading = false
    @State private var error: String?

    init(initialMode: AuthMode = .password) {
        _mode = State(initialValue: initialMode.rawValue)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Способ входа", selection: $mode) {
                    Text("Логин / пароль").tag(0)
                    Text("QR-код").tag(1)
                }
                .pickerStyle(.segmented)

                if mode == 0 {
                    Section {
                        TextField("Логин", text: $login)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Пароль", text: $password)
                        Button("Войти") {
                            Task {
                                isLoading = true
                                await environment.session.signIn(login: login, password: password)
                                isLoading = false
                                if environment.session.isSignedIn { dismiss() }
                            }
                        }
                        .disabled(login.isEmpty || password.isEmpty || isLoading || environment.session.isBusy)
                    }
                } else {
                    if let qr {
                        QrLoginView(model: qr, session: environment.session, onSuccess: { dismiss() })
                    } else {
                        Button("Показать QR-код") {
                            qr = QrLoginViewModel(sessionStore: environment.session)
                        }
                    }
                }

                if isLoading || environment.session.isBusy {
                    HStack { ProgressView(); Text("Подождите…") }
                }
                if let sessionError = environment.session.errorMessage {
                    Text(sessionError).foregroundStyle(.red)
                }
                if let error {
                    Text(error).foregroundStyle(.red)
                }
            }
            .navigationTitle(mode == 0 ? "Вход по логину" : "Вход по QR-коду")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
            .onAppear { environment.session.errorMessage = nil }
        }
    }
}

@Observable
@MainActor
final class QrLoginViewModel {
    private(set) var qrImage: UIImage?
    private(set) var statusText = "Ожидание кода…"
    private(set) var isConfirmed = false
    private(set) var isLoading = false
    var deviceKey: String?
    var pin: String?
    var scanned = false
    private var sessionKey: String?
    private var secret: String?
    private var pollTask: Task<Void, Never>?
    private let sessionStore: SessionStore

    init(sessionStore: SessionStore) {
        self.sessionStore = sessionStore
        Task { await create() }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func create() async {
        guard !isLoading else { return }
        isLoading = true
        statusText = "Создание QR-сессии…"
        defer { isLoading = false }
        do {
            let response = try await sessionStore.createQr()
            show(response)
        } catch {
            statusText = error.localizedDescription
        }
    }

    func show(_ response: QrAuthResponse) {
        sessionKey = response.key
        secret = response.secret
        deviceKey = response.key
        pin = response.pin
        statusText = "Отсканируйте QR в приложении Anixart"
        if let key = response.key {
            let value = "https://anixart-app.com/sign-in/qr?key=\(key)"
            qrImage = Self.makeQRCode(value)
        }
        let interval = Double(max(2, response.pollInterval ?? 3))
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.isConfirmed {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled else { return }
                await self.poll()
            }
        }
    }

    func poll() async {
        guard let key = sessionKey, let secret else { return }
        do {
            let response = try await sessionStore.qrStatus(key: key, secret: secret)
            if response.code == 0, response.status == 2,
               let profile = response.profile, let token = response.profileToken?.token {
                isConfirmed = true
                statusText = "Вход подтверждён"
                try await sessionStore.accept(profile: profile, token: token)
            } else if response.code == 0, response.status == 1 {
                scanned = true
                statusText = "QR отсканирован, подтвердите вход на устройстве"
            } else if response.code == 2 {
                statusText = "Код истёк, создайте новый"
                pollTask?.cancel()
            } else if response.code == 3 {
                statusText = "Запрос отклонён"
                pollTask?.cancel()
            } else if response.code == 4 {
                statusText = "Слишком много попыток"
                pollTask?.cancel()
            } else if response.code == 5 {
                statusText = "Неверный PIN, создайте новый код"
                pollTask?.cancel()
            } else if response.code == 6 {
                statusText = "Слишком много запросов, подождите"
                pollTask?.cancel()
            }
        } catch {
            statusText = error.localizedDescription
            pollTask?.cancel()
        }
    }

    private static func makeQRCode(_ content: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(content.utf8), forKey: "inputMessage")
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

private struct QrLoginView: View {
    @Bindable var model: QrLoginViewModel
    let session: SessionStore
    let onSuccess: () -> Void

    var body: some View {
        Section("QR-код") {
            if model.isConfirmed {
                Label("Вход выполнен", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .onAppear { onSuccess() }
            } else if model.isLoading {
                HStack { ProgressView(); Text("Создание QR-сессии…").foregroundStyle(.secondary) }
            } else if let image = model.qrImage {
                VStack(spacing: 12) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 210, height: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    Text(model.scanned ? "QR отсканирован" : "Отсканируйте в приложении Anixart")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let pin = model.pin {
                        HStack(spacing: 10) {
                            ForEach(Array(pin.enumerated()), id: \.offset) { _, char in
                                Text(String(char))
                                    .font(.title2.weight(.semibold))
                                    .padding(10)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                        Text("PIN для подтверждения на другом устройстве")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } else {
                Text(model.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Создать QR-код ещё раз") { Task { await model.create() } }
            }
            LabeledContent("Статус", value: model.statusText)
            if let key = model.deviceKey {
                LabeledContent("Ключ", value: key)
            }
            if model.qrImage != nil, !model.isConfirmed {
                Button("Обновить QR-код") {
                    model.stopPolling()
                    Task { await model.create() }
                }
            }
        }
        .onDisappear { model.stopPolling() }
    }
}
