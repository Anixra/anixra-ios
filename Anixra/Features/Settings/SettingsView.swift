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

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsProfileEdit = false

    var body: some View {
        Form {
            Section("Основные") {
                NavigationLink {
                    SettingsAppearanceView()
                } label: {
                    Label("Оформление и интерфейс", systemImage: "paintbrush")
                }

                NavigationLink {
                    SettingsPlaybackView()
                } label: {
                    Label("Плеер и загрузки", systemImage: "play.rectangle")
                }

                NavigationLink {
                    SettingsNotificationPreferencesView()
                } label: {
                    Label("Уведомления", systemImage: "bell.badge")
                }

                NavigationLink(value: AppRoute.notifications) {
                    Label("История уведомлений", systemImage: "bell")
                }
            }

            if environment.session.isSignedIn, let profile = environment.session.profile {
                Section("Аккаунт") {
                    Button {
                        showsProfileEdit = true
                    } label: {
                        Label("Профиль, соцсети и приватность", systemImage: "person.crop.circle")
                    }
                    .foregroundStyle(.primary)
                }
                .sheet(isPresented: $showsProfileEdit) {
                    ProfileEditView(initialLogin: profile.login, initialStatus: "") {
                        // Profile refreshed on next visit
                    }
                    .environment(environment)
                }
            }

            Section("Данные и сеть") {
                NavigationLink {
                    SettingsDataView()
                } label: {
                    Label("Данные и кэш", systemImage: "internaldrive")
                }

                NavigationLink {
                    SettingsNetworkView()
                } label: {
                    LabeledContent {
                        if environment.settings.proxy.isEnabled {
                            Text(environment.settings.proxy.type.title)
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                    } label: {
                        Label("Сеть, зеркала и прокси", systemImage: "network")
                    }
                }
            }

            Section {
                NavigationLink {
                    SettingsAboutView()
                } label: {
                    LabeledContent {
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    } label: {
                        Label("О приложении", systemImage: "info.circle")
                    }
                }
            }
        }
        .navigationTitle("Настройки")
        .toolbarTitleDisplayMode(.inlineLarge)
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
