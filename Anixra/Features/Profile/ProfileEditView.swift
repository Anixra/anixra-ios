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
    var confirmPassword = ""

    var loadError: String?
    var feedbackMessage: String?

    private let api: AnixartAPIClient

    init(api: AnixartAPIClient, initialLogin: String = "", initialStatus: String = "") {
        self.api = api
        self.loginText = initialLogin
        self.statusText = initialStatus
    }

    var filledSocialsCount: Int {
        [vkPage, tgPage, instPage, ttPage, discordPage]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    var isStatusChanged: Bool {
        let current = statusText.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = (preferences?.status ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return current != saved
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
        let trimmed = statusText.trimmingCharacters(in: .whitespacesAndNewlines)
        await runMutation("Статус обновлён") {
            _ = try await api.editProfileStatus(trimmed)
            statusText = trimmed
            preferences?.status = trimmed
        }
    }

    func saveLogin() async {
        let trimmed = loginText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await runMutation("Логин обновлён") {
            _ = try await api.changeLogin(trimmed)
            loginText = trimmed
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
        if !confirmPassword.isEmpty && newPassword != confirmPassword {
            feedbackMessage = "Новый пароль и подтверждение не совпадают."
            return
        }
        await runMutation("Пароль изменён") {
            _ = try await api.changePassword(current: currentPassword, new: newPassword)
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
        }
    }

    private func runMutation(_ successMessage: String, work: () async throws -> Void) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await work()
            AnixraHaptics.success()
            feedbackMessage = successMessage
        } catch {
            AnixraHaptics.error()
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
                        hubForm(model)
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") {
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
            .alert("Удалить текущий аватар?", isPresented: $confirmAvatarDelete) {
                Button("Удалить", role: .destructive) {
                    Task { await model?.deleteAvatar() }
                }
                Button("Отмена", role: .cancel) {}
            }
        }
    }

    @ViewBuilder
    private func hubForm(_ model: ProfileEditViewModel) -> some View {
        @Bindable var model = model
        Form {
            Section("Фото и статус") {
                HStack(spacing: 14) {
                    ProfileAvatar(url: URL(string: model.preferences?.avatar ?? ""), size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        PhotosPicker(
                            selection: $selectedPhoto,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Text("Изменить фото")
                                .font(.body.weight(.medium))
                        }
                        .disabled(model.isSaving || model.preferences?.isChangeAvatarBanned == true)

                        if model.preferences?.isChangeAvatarBanned == true {
                            Text("Смена фото ограничена")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let avatar = model.preferences?.avatar, !avatar.isEmpty {
                        Button("Удалить", role: .destructive) {
                            confirmAvatarDelete = true
                        }
                        .font(.subheadline)
                        .disabled(model.isSaving || model.preferences?.isChangeAvatarBanned == true)
                    }
                }
                .padding(.vertical, 2)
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
                .disabled(model.isSaving || !model.isStatusChanged)
            }

            Section("Данные и контакты") {
                if let profileID = environment.session.profile?.id {
                    NavigationLink {
                        ProfileBadgesView(profileID: profileID)
                    } label: {
                        hubRow(
                            title: "Значки профиля",
                            systemImage: "sparkles",
                            tint: .yellow
                        )
                    }
                }

                NavigationLink {
                    ProfileEditLoginView(model: model)
                } label: {
                    hubRow(
                        title: "Логин",
                        systemImage: "person.text.rectangle",
                        tint: Color.accentColor,
                        value: model.loginText.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }

                NavigationLink {
                    ProfileEditSocialsView(model: model)
                } label: {
                    hubRow(
                        title: "Социальные сети",
                        systemImage: "link",
                        tint: .blue,
                        value: model.filledSocialsCount > 0 ? "\(model.filledSocialsCount) из 5" : "Нет"
                    )
                }
            }

            Section("Приватность и безопасность") {
                NavigationLink {
                    ProfileEditPrivacyView(model: model)
                } label: {
                    hubRow(
                        title: "Приватность",
                        systemImage: "hand.raised.fill",
                        tint: .purple,
                        value: model.isIncognito ? "Инкогнито" : nil
                    )
                }

                NavigationLink {
                    ProfileEditPasswordView(model: model)
                } label: {
                    hubRow(
                        title: "Безопасность",
                        systemImage: "lock.fill",
                        tint: .orange,
                        value: model.preferences?.emailHint.flatMap { $0.isEmpty ? nil : $0 }
                    )
                }
            }
        }
    }

    private func hubRow(title: String, systemImage: String, tint: Color, value: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 24)
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            if let value, !value.isEmpty {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

// MARK: - Subpages

private struct ProfileEditLoginView: View {
    @Bindable var model: ProfileEditViewModel

    var body: some View {
        Form {
            Section {
                TextField("Новый логин", text: $model.loginText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Отображаемое имя")
            } footer: {
                if model.preferences?.isChangeLoginBanned == true {
                    Text("Смена логина временно ограничена для этого аккаунта.")
                } else {
                    Text("Логин видят другие пользователи. Предыдущие логины сохраняются в истории профиля.")
                }
            }

            Section {
                Button("Изменить логин") {
                    Task { await model.saveLogin() }
                }
                .disabled(
                    model.isSaving
                    || model.loginText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || model.preferences?.isChangeLoginBanned == true
                )
            }
        }
        .navigationTitle("Логин")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfileEditSocialsView: View {
    @Bindable var model: ProfileEditViewModel

    var body: some View {
        Form {
            Section {
                TextField("VK (id или ссылка)", text: $model.vkPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Telegram (никнейм)", text: $model.tgPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Discord", text: $model.discordPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Instagram", text: $model.instPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("TikTok", text: $model.ttPage)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("Ссылки и контакты")
            } footer: {
                Text("Видимость социальных сетей настраивается в разделе «Приватность».")
            }

            Section {
                Button("Сохранить соцсети") {
                    Task { await model.saveSocials() }
                }
                .disabled(model.isSaving)
            }
        }
        .navigationTitle("Социальные сети")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfileEditPrivacyView: View {
    @Bindable var model: ProfileEditViewModel

    var body: some View {
        Form {
            Section("Кто может видеть") {
                Picker("Статистика", selection: Binding(
                    get: { model.privacyStats },
                    set: { newValue in Task { await model.updatePrivacyStats(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.navigationLink)

                Picker("Счётчики и списки", selection: Binding(
                    get: { model.privacyCounts },
                    set: { newValue in Task { await model.updatePrivacyCounts(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.navigationLink)

                Picker("Социальные сети", selection: Binding(
                    get: { model.privacySocial },
                    set: { newValue in Task { await model.updatePrivacySocial(newValue) } }
                )) {
                    ForEach(ProfilePrivacyScope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.navigationLink)

                Picker("Заявки в друзья", selection: Binding(
                    get: { model.privacyFriendRequests },
                    set: { newValue in Task { await model.updatePrivacyFriendRequests(newValue) } }
                )) {
                    ForEach(FriendRequestsPrivacyScope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.navigationLink)
            }

            Section {
                Toggle("Режим инкогнито", isOn: Binding(
                    get: { model.isIncognito },
                    set: { enabled in Task { await model.setIncognito(enabled) } }
                ))
            } footer: {
                Text("Скрывает ваш сетевой статус и время последнего визита от других пользователей.")
            }
        }
        .navigationTitle("Приватность")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfileEditPasswordView: View {
    @Bindable var model: ProfileEditViewModel

    private var canSubmit: Bool {
        !model.isSaving
            && !model.currentPassword.isEmpty
            && !model.newPassword.isEmpty
            && model.newPassword == model.confirmPassword
    }

    var body: some View {
        Form {
            if let email = model.preferences?.emailHint, !email.isEmpty {
                Section("Учётная запись") {
                    LabeledContent("Email", value: email)
                }
            }

            Section {
                SecureField("Текущий пароль", text: $model.currentPassword)
                SecureField("Новый пароль", text: $model.newPassword)
                SecureField("Повторите новый пароль", text: $model.confirmPassword)
            } header: {
                Text("Смена пароля")
            } footer: {
                if !model.confirmPassword.isEmpty && model.newPassword != model.confirmPassword {
                    Text("Пароли не совпадают.")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button("Изменить пароль") {
                    Task { await model.changePassword() }
                }
                .disabled(!canSubmit)
            }
        }
        .navigationTitle("Безопасность")
        .navigationBarTitleDisplayMode(.inline)
    }
}
