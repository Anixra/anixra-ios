import PhotosUI
import SwiftUI
import UIKit

@Observable
@MainActor
final class ProfileEditViewModel {
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var preferences: ProfilePreferenceResponse?
    var statusText = ""
    var loginText = ""
    var vkPage = ""
    var tgPage = ""
    var instPage = ""
    var ttPage = ""
    var discordPage = ""
    var privacyStats: ProfilePrivacyScope = .everyone
    var privacyCounts: ProfilePrivacyScope = .everyone
    var privacySocial: ProfilePrivacyScope = .everyone
    var privacyFriendRequests: FriendRequestsPrivacyScope = .everyone
    var isIncognito = false

    var currentPassword = ""
    var newPassword = ""

    var loadError: String?
    var feedbackMessage: String?

    private let api: AnixartAPIClient

    init(api: AnixartAPIClient, initialLogin: String = "", initialStatus: String = "") {
        self.api = api
        self.loginText = initialLogin
        self.statusText = initialStatus
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        loadError = nil
        defer { isLoading = false }
        do {
            async let prefTask = api.profilePreferences()
            async let socialTask = try? api.profileSocial()
            let pref = try await prefTask
            preferences = pref
            statusText = pref.status
            privacyStats = ProfilePrivacyScope(rawValue: pref.privacyStats) ?? .everyone
            privacyCounts = ProfilePrivacyScope(rawValue: pref.privacyCounts) ?? .everyone
            privacySocial = ProfilePrivacyScope(rawValue: pref.privacySocial) ?? .everyone
            privacyFriendRequests = FriendRequestsPrivacyScope(rawValue: pref.privacyFriendRequests) ?? .everyone
            isIncognito = pref.isIncognito
            if let social = await socialTask {
                vkPage = social.vkPage
                tgPage = social.tgPage
                instPage = social.instPage
                ttPage = social.ttPage
                discordPage = social.discordPage
            }
        } catch {
            if !(error is CancellationError) {
                loadError = descriptiveMessage(for: error)
            }
        }
    }

    func saveStatus() async {
        await runMutation("Статус обновлён") {
            _ = try await api.editProfileStatus(statusText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    func saveLogin() async {
        let trimmed = loginText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await runMutation("Логин обновлён") {
            _ = try await api.changeLogin(trimmed)
        }
    }

    func deleteAvatar() async {
        await runMutation("Аватар удалён") {
            _ = try await api.deleteProfileAvatar()
            preferences?.avatar = ""
        }
    }

    func uploadAvatar(data: Data) async {
        await runMutation("Аватар обновлён") {
            let updated = try await api.uploadProfileAvatar(imageData: data)
            if !updated.avatar.isEmpty {
                preferences?.avatar = updated.avatar
            } else {
                await load()
            }
        }
    }

    func saveSocials() async {
        await runMutation("Соцсети сохранены") {
            _ = try await api.editProfileSocial(
                SocialPagesEditRequest(
                    vkPage: vkPage.trimmingCharacters(in: .whitespacesAndNewlines),
                    tgPage: tgPage.trimmingCharacters(in: .whitespacesAndNewlines),
                    instPage: instPage.trimmingCharacters(in: .whitespacesAndNewlines),
                    ttPage: ttPage.trimmingCharacters(in: .whitespacesAndNewlines),
                    discordPage: discordPage.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            )
        }
    }

    func updatePrivacyStats(_ scope: ProfilePrivacyScope) async {
        let previous = privacyStats
        privacyStats = scope
        do {
            _ = try await api.editPrivacyStats(scope.rawValue)
        } catch {
            privacyStats = previous
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    func updatePrivacyCounts(_ scope: ProfilePrivacyScope) async {
        let previous = privacyCounts
        privacyCounts = scope
        do {
            _ = try await api.editPrivacyCounts(scope.rawValue)
        } catch {
            privacyCounts = previous
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    func updatePrivacySocial(_ scope: ProfilePrivacyScope) async {
        let previous = privacySocial
        privacySocial = scope
        do {
            _ = try await api.editPrivacySocial(scope.rawValue)
        } catch {
            privacySocial = previous
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    func updatePrivacyFriendRequests(_ scope: FriendRequestsPrivacyScope) async {
        let previous = privacyFriendRequests
        privacyFriendRequests = scope
        do {
            _ = try await api.editPrivacyFriendRequests(scope.rawValue)
        } catch {
            privacyFriendRequests = previous
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    func setIncognito(_ enabled: Bool) async {
        let previous = isIncognito
        isIncognito = enabled
        do {
            _ = try await api.toggleIncognito()
        } catch {
            isIncognito = previous
            feedbackMessage = descriptiveMessage(for: error)
        }
    }

    func changePassword() async {
        guard !currentPassword.isEmpty, !newPassword.isEmpty else { return }
        await runMutation("Пароль изменён") {
            _ = try await api.changePassword(current: currentPassword, new: newPassword)
            currentPassword = ""
            newPassword = ""
        }
    }

    private func runMutation(_ successMessage: String, work: () async throws -> Void) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await work()
            feedbackMessage = successMessage
        } catch {
            feedbackMessage = descriptiveMessage(for: error)
        }
    }
}

struct ProfileEditView: View {
    let initialLogin: String
    let initialStatus: String
    let onProfileUpdated: () async -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var model: ProfileEditViewModel?
    @State private var confirmAvatarDelete = false
    @State private var selectedPhoto: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    if model.isLoading && model.preferences == nil {
                        ProgressView("Загрузка настроек профиля")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = model.loadError, model.preferences == nil {
                        ErrorRetryView(message: error) { Task { await model.load() } }
                    } else {
                        formContent(model)
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Редактировать профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") {
                        Task {
                            await onProfileUpdated()
                            dismiss()
                        }
                    }
                }
            }
            .task {
                if model == nil {
                    let vm = ProfileEditViewModel(
                        api: environment.api,
                        initialLogin: initialLogin,
                        initialStatus: initialStatus
                    )
                    model = vm
                    await vm.load()
                }
            }
            .alert(
                "Профиль",
                isPresented: Binding(
                    get: { model?.feedbackMessage != nil },
                    set: { if !$0 { model?.feedbackMessage = nil } }
                )
            ) {
                Button("OK") { model?.feedbackMessage = nil }
            } message: {
                Text(model?.feedbackMessage ?? "")
            }
            .confirmationDialog("Удалить текущий аватар?", isPresented: $confirmAvatarDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    Task { await model?.deleteAvatar() }
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    @ViewBuilder
    private func formContent(_ model: ProfileEditViewModel) -> some View {
        @Bindable var model = model
        Form {
            Section("Аватар и статус") {
                HStack(spacing: 12) {
                    ProfileAvatar(url: URL(string: model.preferences?.avatar ?? ""), size: 52)
                    PhotosPicker(
                        selection: $selectedPhoto,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Text("Изменить фото")
                    }
                    .disabled(model.isSaving || model.preferences?.isChangeAvatarBanned == true)
                    Spacer()
                    if let avatar = model.preferences?.avatar, !avatar.isEmpty {
                        Button("Удалить", role: .destructive) {
                            confirmAvatarDelete = true
                        }
                        .disabled(model.isSaving || model.preferences?.isChangeAvatarBanned == true)
                    }
                }
                .onChange(of: selectedPhoto) { _, newItem in
                    guard let newItem else { return }
                    Task {
                        if let raw = try? await newItem.loadTransferable(type: Data.self),
                           let jpeg = Self.compressedJPEG(from: raw) {
                            await model.uploadAvatar(data: jpeg)
                        }
                        selectedPhoto = nil
                    }
                }
                TextField("Статус профиля", text: $model.statusText, axis: .vertical)
                    .lineLimit(2...4)
                Button("Сохранить статус") {
                    Task { await model.saveStatus() }
                }
                .disabled(model.isSaving)
            }

            Section {
                TextField("Логин", text: $model.loginText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Изменить логин") {
                    Task { await model.saveLogin() }
                }
                .disabled(
                    model.isSaving
                    || model.loginText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || model.preferences?.isChangeLoginBanned == true
                )
            } header: {
                Text("Логин")
            } footer: {
                if model.preferences?.isChangeLoginBanned == true {
                    Text("Смена логина временно ограничена для этого аккаунта.")
                }
            }

            Section("Социальные сети") {
                TextField("VK (id или ссылка)", text: $model.vkPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Telegram", text: $model.tgPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Instagram", text: $model.instPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("TikTok", text: $model.ttPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Discord", text: $model.discordPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Сохранить соцсети") {
                    Task { await model.saveSocials() }
                }
                .disabled(model.isSaving)
            }

            Section("Приватность") {
                Picker("Статистика", selection: Binding(
                    get: { model.privacyStats },
                    set: { newValue in Task { await model.updatePrivacyStats(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }

                Picker("Счётчики и списки", selection: Binding(
                    get: { model.privacyCounts },
                    set: { newValue in Task { await model.updatePrivacyCounts(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }

                Picker("Социальные сети", selection: Binding(
                    get: { model.privacySocial },
                    set: { newValue in Task { await model.updatePrivacySocial(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }

                Picker("Заявки в друзья", selection: Binding(
                    get: { model.privacyFriendRequests },
                    set: { newValue in Task { await model.updatePrivacyFriendRequests(newValue) } }
                )) {
                    ForEach(FriendRequestsPrivacyScope.allCases) { Text($0.title).tag($0) }
                }

                Toggle("Режим инкогнито", isOn: Binding(
                    get: { model.isIncognito },
                    set: { enabled in Task { await model.setIncognito(enabled) } }
                ))
            }

            Section {
                if let email = model.preferences?.emailHint, !email.isEmpty {
                    LabeledContent("Email", value: email)
                }
                SecureField("Текущий пароль", text: $model.currentPassword)
                SecureField("Новый пароль", text: $model.newPassword)
                Button("Сменить пароль") {
                    Task { await model.changePassword() }
                }
                .disabled(model.isSaving || model.currentPassword.isEmpty || model.newPassword.isEmpty)
            } header: {
                Text("Безопасность")
            }
        }
    }

    private static func compressedJPEG(from data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let maxDimension: CGFloat = 1024
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return scaled.jpegData(compressionQuality: 0.85)
    }
}
