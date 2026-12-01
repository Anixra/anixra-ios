import CoreImage
import Nuke
import NukeUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var mirrors: [URL] = []
    @State private var selectedMirror: URL?
    @State private var statusMessage: String?
    @State private var isRefreshing = false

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
            } header: {
                Text("API")
            } footer: {
                Text("Anixart 11 BETA 3 • versionCode \(AnixartAPIClient.versionCode)\nЗеркала загружаются с /config/urls")
            }

            Section("Аккаунт") {
                let session = environment.session
                if session.isSignedIn {
                    LabeledContent("Логин", value: session.profile?.login ?? "—")
                    Button("Выйти", role: .destructive) { session.logout() }
                } else {
                    NavigationLink("Войти в аккаунт") { AuthView() }
                }
            }

            Section("Кэш") {
                Button("Очистить кэш изображений") {
                    ImagePipeline.shared.cache.removeAll()
                    statusMessage = "Кэш Nuke очищен"
                }
            }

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

struct AuthView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var login = ""
    @State private var password = ""
    @State private var qr: QrLoginViewModel?
    @State private var isLoading = false
    @State private var error: String?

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
            .navigationTitle("Вход")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
            }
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
                ProgressView()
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
            }
            LabeledContent("Статус", value: model.statusText)
            LabeledContent("Ключ", value: model.deviceKey ?? "—")
        }
        .onDisappear { model.stopPolling() }
    }
}
