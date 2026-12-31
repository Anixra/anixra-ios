import CoreImage
import Nuke
import NukeUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum AuthMode: Int, Identifiable {
    case password
    case qr
    case token

    var id: Int { rawValue }
}

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsProfileEdit = false
    @State private var showsQrScanner = false

    var body: some View {
        Form {
            if environment.session.isSignedIn, let profile = environment.session.profile {
                Section("Аккаунт") {
                    Button {
                        showsProfileEdit = true
                    } label: {
                        HStack {
                            Label("Профиль и приватность", systemImage: "person.crop.circle")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(profile.login)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Button {
                        AnixraHaptics.sheetPresent()
                        showsQrScanner = true
                    } label: {
                        Label("Войти на другом устройстве (QR)", systemImage: "qrcode.viewfinder")
                            .foregroundStyle(.primary)
                    }
                }
                .sheet(isPresented: $showsProfileEdit) {
                    ProfileEditView(initialLogin: profile.login, initialStatus: "") {
                        // Refreshed on return
                    }
                    .environment(environment)
                }
                .sheet(isPresented: $showsQrScanner) {
                    QrScannerSheet()
                        .environment(environment)
                }
            }

            Section("Интерфейс") {
                NavigationLink(value: AppRoute.settingsSubroute(.theme)) {
                    settingsRow("Оформление", icon: "paintbrush", value: environment.appearance.theme.shortTitle)
                }

                NavigationLink(value: AppRoute.settingsSubroute(.appIcon)) {
                    HStack(spacing: 12) {
                        Label("Иконка", systemImage: "app.badge")
                            .lineLimit(1)
                            .layoutPriority(1)
                        Spacer(minLength: 8)
                        Text(environment.settings.appIcon.title)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Image(environment.settings.appIcon.previewAssetName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }

                NavigationLink(value: AppRoute.settingsSubroute(.navigation)) {
                    Label("Разделы и навигация", systemImage: "rectangle.grid.2x2")
                }

                NavigationLink(value: AppRoute.settingsSubroute(.behavior)) {
                    settingsRow(
                        "Отклик и энергия",
                        icon: "bolt.circle",
                        value: environment.settings.isPowerSavingActive ? "Экономия" : nil
                    )
                }
            }

            Section("Воспроизведение и уведомления") {
                NavigationLink(value: AppRoute.settingsSubroute(.playback)) {
                    settingsRow("Видеоплеер", icon: "play.rectangle", value: environment.playback.preferences.playerEngine.shortTitle)
                }

                NavigationLink(value: AppRoute.settingsSubroute(.downloads)) {
                    settingsRow("Офлайн-загрузки", icon: "arrow.down.circle", value: downloadsCountSummary)
                }

                NavigationLink(value: AppRoute.settingsSubroute(.notifications)) {
                    Label("Уведомления", systemImage: "bell.badge")
                }
            }

            Section("Данные и сеть") {
                NavigationLink(value: AppRoute.settingsSubroute(.storage)) {
                    Label("Хранилище и кэш", systemImage: "internaldrive")
                }

                NavigationLink(value: AppRoute.settingsSubroute(.backup)) {
                    Label("Резервная копия", systemImage: "externaldrive.badge.timemachine")
                }

                NavigationLink(value: AppRoute.settingsSubroute(.mirrors)) {
                    Label("Зеркала API", systemImage: "server.rack")
                }

                NavigationLink(value: AppRoute.settingsSubroute(.proxy)) {
                    settingsRow(
                        "Прокси-сервер",
                        icon: "network.badge.shield.half.filled",
                        value: environment.settings.proxy.isEnabled ? environment.settings.proxy.type.title : "Выкл"
                    )
                }
            }

            Section {
                NavigationLink(value: AppRoute.settingsSubroute(.about)) {
                    settingsRow("О приложении", icon: "info.circle", value: appVersion)
                }
            }
        }
        .navigationTitle("Настройки")
        .toolbarTitleDisplayMode(.inlineLarge)
        .onAppear {
            environment.settings.syncAppIconFromSystem()
        }
    }

    private var downloadsCountSummary: String? {
        let completed = environment.downloads.records.filter { $0.state == .completed }.count
        return completed > 0 ? "\(completed)" : nil
    }

    private func settingsRow(_ title: String, icon: String, value: String?) -> some View {
        HStack(spacing: 8) {
            Label(title, systemImage: icon)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if let value, !value.isEmpty {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (version, build) {
        case let (v?, b?) where !v.isEmpty && !b.isEmpty:
            return "\(v) (\(b))"
        case let (v?, _) where !v.isEmpty:
            return v
        default:
            return ""
        }
    }
}

struct AuthView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Int
    @State private var login = ""
    @State private var password = ""
    @State private var tokenProfileID = ""
    @State private var tokenValue = ""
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
                    Text("Пароль").tag(0)
                    Text("QR-код").tag(1)
                    Text("Токен").tag(2)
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
                } else if mode == 1 {
                    Section {
                        Text("Откройте Anixart на Android → Вход → Войти по QR-коду и отсканируйте этот код.")
                    } header: {
                        Text("Как войти")
                    }

                    if let qr {
                        QrLoginView(model: qr, onSuccess: { dismiss() })
                    } else {
                        Section {
                            Button("Показать QR-код") {
                                qr = QrLoginViewModel(sessionStore: environment.session)
                            }
                        }
                    }
                } else {
                    Section {
                        TextField("ID профиля", text: $tokenProfileID)
                            .keyboardType(.numberPad)
                        SecureField("Токен", text: $tokenValue)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote)
                    } header: {
                        Text("Временный вход по токену")
                    } footer: {
                        Text("Укажите ID профиля и токен из официального приложения. Токен хранится только в iOS Keychain на этом устройстве и даёт полный доступ к аккаунту — никому его не передавайте.")
                    }

                    Section {
                        Button("Войти по токену") {
                            let idText = tokenProfileID.trimmingCharacters(in: .whitespacesAndNewlines)
                            let token = tokenValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let id = Int(idText) else {
                                error = "ID профиля должен быть числом."
                                return
                            }
                            error = nil
                            Task {
                                isLoading = true
                                await environment.session.signIn(token: token, profileID: id)
                                isLoading = false
                                if environment.session.isSignedIn { dismiss() }
                            }
                        }
                        .disabled(
                            tokenProfileID.isEmpty || tokenValue.isEmpty || isLoading
                                || environment.session.isBusy
                        )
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
            .navigationTitle(
                mode == 0 ? "Вход по логину"
                    : mode == 1 ? "Вход по QR-коду"
                    : "Вход по токену"
            )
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
            } else if response.code == 1 {
                statusText = "Сервер отклонил QR-сессию. Создайте новый код."
                pollTask?.cancel()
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
                Text("Код действует 10 минут. Если истёк — нажмите «Обновить».")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                LabeledContent("Статус", value: model.statusText)
            } else {
                Text(model.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Создать QR-код ещё раз") { Task { await model.create() } }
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
