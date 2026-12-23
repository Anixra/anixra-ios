import SwiftUI
import UIKit

// MARK: - Reputation Level Modal (APK DialogRatingScore)

struct ProfileReputationSheet: View {
    let ratingScore: Int
    let isOwnProfile: Bool
    let hasBlog: Bool
    var onOpenBlogUpgrade: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private var scoreColor: Color {
        if ratingScore > 0 { return .green }
        if ratingScore < 0 { return .red }
        return .secondary
    }

    private var formattedScore: String {
        ratingScore < 0 ? "–\(abs(ratingScore))" : "\(ratingScore)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [scoreColor.opacity(0.32), scoreColor.opacity(0.06), .clear],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: 56
                                )
                            )
                            .frame(width: 112, height: 112)
                        Circle()
                            .fill(scoreColor.opacity(0.18))
                            .frame(width: 74, height: 74)
                            .overlay {
                                Text(formattedScore)
                                    .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(scoreColor)
                            }
                            .overlay {
                                Circle().stroke(scoreColor.opacity(0.45), lineWidth: 1.5)
                            }
                    }
                    .padding(.top, 6)

                    Text("Уровень репутации")
                        .font(.title3.weight(.bold))

                    VStack(alignment: .leading, spacing: 12) {
                        Text("У каждого пользователя существует свой уровень репутации, который отображается в профиле рядом с никнеймом. Он может как повышаться, так и понижаться в зависимости от действий в сообществе.")
                        Text("Чтобы повысить уровень репутации, достаточно оставлять полезные комментарии к релизам, создавать интересные коллекции и заводить новых друзей. Токсичное поведение и нарушения правил, наоборот, понижают репутацию.")
                        Text("Текущий уровень репутации влияет на доступные возможности и лимиты — например, открытие личного блога, создание каналов, количество записей, коллекций и комментариев.")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if isOwnProfile && !hasBlog, let onOpenBlogUpgrade {
                        Button {
                            dismiss()
                            onOpenBlogUpgrade()
                        } label: {
                            Label("Улучшить профиль (открыть блог)", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())
                    }

                    Button {
                        dismiss()
                    } label: {
                        Text("Понятно")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Badge Details Modal (APK ProfileBadgeDetailsBottomFragment)

struct ProfileBadgeDetailSheet: View {
    let badge: ProfileBadge
    let isOwnProfile: Bool
    let isEquipped: Bool
    let onMutated: () async -> Void
    var onOpenAllBadges: (() -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var isShowcased: Bool
    @State private var isEquippedState: Bool
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var isError = false

    init(
        badge: ProfileBadge,
        isOwnProfile: Bool,
        isEquipped: Bool,
        onMutated: @escaping () async -> Void,
        onOpenAllBadges: (() -> Void)? = nil
    ) {
        self.badge = badge
        self.isOwnProfile = isOwnProfile
        self.isEquipped = isEquipped
        self.onMutated = onMutated
        self.onOpenAllBadges = onOpenAllBadges
        _isShowcased = State(initialValue: badge.isShowcased)
        _isEquippedState = State(initialValue: isEquipped)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemGroupedBackground))
                            .frame(width: 112, height: 112)
                        PosterImage(url: badge.artworkURL)
                            .frame(width: 96, height: 96)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
                    .padding(.top, 8)

                    VStack(spacing: 6) {
                        Text(badge.name)
                            .font(.title3.weight(.bold))
                            .multilineTextAlignment(.center)
                        if let rarityTitle = badge.localizedRarityTitle {
                            let tint = Color(anixraHex: badge.rarityColorHex) ?? Color.accentColor
                            Text(rarityTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(tint.opacity(0.16), in: Capsule())
                        }
                        if !badge.details.isEmpty {
                            Text(badge.details)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        if badge.timestamp > 0 {
                            Text("Получен \(AnixraFormatters.relativeDate(unixSeconds: badge.timestamp))")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    if let award = badge.award, award.hasVisibleContent {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Почему получен", systemImage: "trophy.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            if !award.displayTitle.isEmpty {
                                Text(award.displayTitle)
                                    .font(.subheadline.weight(.semibold))
                            }
                            if let subtitle = award.displaySubtitle {
                                Text(subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            if let releaseID = award.releaseId {
                                Button {
                                    dismiss()
                                    environment.router.pushAfterDismiss(.release(releaseID))
                                } label: {
                                    Label("Открыть связанный релиз", systemImage: "arrow.up.right.circle.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .tint(Color.accentColor)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .anixraCardSurface(cornerRadius: 16)
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(isError ? .red : .green)
                            .multilineTextAlignment(.center)
                    }

                    if isOwnProfile && environment.session.isSignedIn {
                        VStack(spacing: 10) {
                            Button {
                                Task { await toggleEquip() }
                            } label: {
                                Label(
                                    isEquippedState ? "Снять значок с никнейма" : "Установить рядом с никнеймом",
                                    systemImage: isEquippedState ? "xmark.circle" : "checkmark.seal.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(isEquippedState ? .secondary : Color.accentColor)
                            .clipShape(Capsule())
                            .disabled(isBusy)

                            Button {
                                Task { await toggleShowcase() }
                            } label: {
                                Label(
                                    isShowcased ? "Открепить с витрины" : "Закрепить на витрине (до 3)",
                                    systemImage: isShowcased ? "pin.slash" : "pin.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                            }
                            .buttonStyle(.bordered)
                            .clipShape(Capsule())
                            .disabled(isBusy)
                        }
                    }

                    if let onOpenAllBadges {
                        Button {
                            dismiss()
                            onOpenAllBadges()
                        } label: {
                            Text("Все значки")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
            }
            .navigationTitle("Значок")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func toggleEquip() async {
        guard !isBusy else { return }
        isBusy = true
        statusMessage = nil
        defer { isBusy = false }
        do {
            if isEquippedState {
                let res = try await environment.api.removeProfileBadge()
                if res.code == 0 {
                    isEquippedState = false
                    isError = false
                    statusMessage = "Значок снят с профиля"
                    AnixraHaptics.voteClear()
                    await onMutated()
                } else {
                    isError = true
                    statusMessage = "Не удалось снять значок (код \(res.code))"
                }
            } else {
                let res = try await environment.api.equipProfileBadge(badgeId: badge.id)
                if res.code == 0 {
                    isEquippedState = true
                    isError = false
                    statusMessage = "Значок установлен рядом с никнеймом"
                    AnixraHaptics.success()
                    await onMutated()
                } else {
                    isError = true
                    statusMessage = "Не удалось установить значок (код \(res.code))"
                }
            }
        } catch {
            isError = true
            statusMessage = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    private func toggleShowcase() async {
        guard !isBusy else { return }
        isBusy = true
        statusMessage = nil
        defer { isBusy = false }
        do {
            let res: ProfileBadgeShowcaseResponse
            if isShowcased {
                res = try await environment.api.unpinShowcaseBadge(badgeId: badge.id)
            } else {
                res = try await environment.api.pinShowcaseBadge(badgeId: badge.id)
            }
            if res.code == 0 {
                isShowcased.toggle()
                isError = false
                statusMessage = isShowcased ? "Закреплено на витрине профиля" : "Убрано с витрины профиля"
                AnixraHaptics.success()
                await onMutated()
            } else {
                isError = true
                statusMessage = res.errorMessage
                AnixraHaptics.error()
            }
        } catch {
            isError = true
            statusMessage = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }
}

// MARK: - Claim Badge by Code Modal (APK ProfileBadgeClaimBottomFragment)

struct ProfileBadgeClaimSheet: View {
    var initialCode: String = ""
    let onClaimed: () async -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var codeInput = ""
    @State private var didApplyInitialCode = false
    @State private var preview: AchievementPreviewResponse.Achievement?
    @State private var isLoading = false
    @State private var statusMessage: String?
    @State private var isError = false

    private var trimmedCode: String {
        codeInput.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Введите промокод на значок", text: $codeInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        Task { await checkCode() }
                    } label: {
                        HStack {
                            if isLoading && preview == nil { ProgressView().controlSize(.small) }
                            Text("Проверить код")
                        }
                    }
                    .disabled(trimmedCode.isEmpty || isLoading)
                } header: {
                    Text("Активация кода")
                } footer: {
                    Text("Промокоды на уникальные значки выдаются на событиях и в официальных каналах Anixart.")
                }

                if let preview {
                    Section("Предпросмотр значка") {
                        HStack(spacing: 14) {
                            PosterImage(url: preview.artworkURL)
                                .frame(width: 60, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preview.name.isEmpty ? (preview.badge?.name ?? "Значок") : preview.name)
                                    .font(.headline)
                                if !preview.details.isEmpty {
                                    Text(preview.details)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Button {
                            Task { await claim(badgeId: preview.badge?.id) }
                        } label: {
                            Label("Получить значок", systemImage: "gift.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isLoading)
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(isError ? .red : .green)
                    }
                }
            }
            .navigationTitle("Получить по коду")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task {
                guard !didApplyInitialCode else { return }
                didApplyInitialCode = true
                let trimmed = initialCode.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                codeInput = trimmed
                await checkCode()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func checkCode() async {
        guard !trimmedCode.isEmpty, !isLoading else { return }
        isLoading = true
        statusMessage = nil
        preview = nil
        defer { isLoading = false }
        do {
            let res = try await environment.api.previewAchievement(code: trimmedCode)
            if res.code == 0, let ach = res.achievement {
                preview = ach
                AnixraHaptics.tabSwitch()
            } else {
                isError = true
                statusMessage = res.code == 3 ? "Код не найден или недействителен" : "Не удалось проверить код (код \(res.code))"
                AnixraHaptics.error()
            }
        } catch {
            isError = true
            statusMessage = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    private func claim(badgeId: Int?) async {
        guard !trimmedCode.isEmpty, !isLoading else { return }
        isLoading = true
        statusMessage = nil
        defer { isLoading = false }
        do {
            let res = try await environment.api.claimAchievement(code: trimmedCode, badgeId: badgeId)
            if res.code == 0 {
                isError = false
                statusMessage = "Значок успешно добавлен в ваш профиль!"
                AnixraHaptics.success()
                await onClaimed()
                try? await Task.sleep(for: .milliseconds(700))
                dismiss()
            } else {
                isError = true
                statusMessage = res.errorMessage
                AnixraHaptics.error()
            }
        } catch {
            isError = true
            statusMessage = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }
}

// MARK: - Showcase Settings Sheet (Pinned Section + Theme + Badges)

struct ProfileShowcaseSettingsSheet: View {
    let currentPinnedSection: Int
    let showcasedBadgesCount: Int
    let onOpenBadges: () -> Void
    let onSaved: () async -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var pinnedSection: Int
    @State private var themes: [ProfileAvailableTheme] = []
    @State private var selectedThemeID: Int?
    @State private var isLoadingThemes = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        currentPinnedSection: Int,
        showcasedBadgesCount: Int,
        onOpenBadges: @escaping () -> Void,
        onSaved: @escaping () async -> Void
    ) {
        self.currentPinnedSection = currentPinnedSection
        self.showcasedBadgesCount = showcasedBadgesCount
        self.onOpenBadges = onOpenBadges
        self.onSaved = onSaved
        _pinnedSection = State(initialValue: currentPinnedSection)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Секция по умолчанию", selection: $pinnedSection) {
                        ForEach(ProfileShowcaseSection.allCases) { section in
                            Label(section.title, systemImage: section.systemImage)
                                .tag(section.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    .onChange(of: pinnedSection) { _, newValue in
                        Task { await savePinnedSection(newValue) }
                    }
                } header: {
                    Text("Закреплённая секция витрины")
                } footer: {
                    Text("Эта секция будет открываться первой в вашем профиле с иконкой булавки.")
                }

                Section("Тема витрины") {
                    if isLoadingThemes {
                        ProgressView("Загрузка доступных тем…")
                    } else if themes.isEmpty {
                        Text("Дополнительные темы витрины пока недоступны для этого аккаунта.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(themes) { theme in
                            Button {
                                Task { await selectTheme(theme.id) }
                            } label: {
                                HStack {
                                    Text(theme.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedThemeID == theme.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                            .fontWeight(.semibold)
                                    }
                                }
                            }
                            .disabled(isSaving)
                        }
                    }
                }

                Section("Витрина значков") {
                    Button {
                        dismiss()
                        onOpenBadges()
                    } label: {
                        HStack {
                            Label("Управление значками", systemImage: "rosette")
                            Spacer()
                            Text("Закреплено \(min(showcasedBadgesCount, 3)) из 3")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Настройка витрины")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
            .task { await loadPreferences() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func loadPreferences() async {
        isLoadingThemes = true
        defer { isLoadingThemes = false }
        if let prefs = try? await environment.api.profilePreferences() {
            themes = prefs.availableThemes
            selectedThemeID = prefs.selectedThemeId
            pinnedSection = prefs.pinnedSectionId
        }
    }

    private func savePinnedSection(_ sectionID: Int) async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let res = try await environment.api.selectPinnedSection(id: sectionID)
            if res.code == 0 {
                AnixraHaptics.success()
                await onSaved()
            } else {
                errorMessage = "Не удалось закрепить секцию (код \(res.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func selectTheme(_ themeID: Int) async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let res = try await environment.api.selectProfileTheme(id: themeID)
            if res.code == 0 {
                selectedThemeID = themeID
                AnixraHaptics.success()
                await onSaved()
            } else {
                errorMessage = "Эта тема недоступна (код \(res.code))"
                AnixraHaptics.error()
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

// MARK: - Social Links Sheet (Other Profile)

struct ProfileSocialSheet: View {
    let login: String
    let social: ProfileSocialResponse

    @Environment(\.dismiss) private var dismiss
    @State private var copiedDiscord = false

    var body: some View {
        NavigationStack {
            List {
                if !social.vkPage.isEmpty, let url = URL(string: "https://vk.com/\(social.vkPage)") {
                    Link(destination: url) {
                        Label("ВКонтакте · \(social.vkPage)", systemImage: "link")
                    }
                }
                if !social.tgPage.isEmpty, let url = URL(string: "https://t.me/\(social.tgPage)") {
                    Link(destination: url) {
                        Label("Telegram · @\(social.tgPage)", systemImage: "paperplane.fill")
                    }
                }
                if !social.ttPage.isEmpty, let url = URL(string: "https://tiktok.com/@\(social.ttPage)") {
                    Link(destination: url) {
                        Label("TikTok · @\(social.ttPage)", systemImage: "music.note")
                    }
                }
                if !social.discordPage.isEmpty {
                    Button {
                        UIPasteboard.general.string = social.discordPage
                        AnixraHaptics.success()
                        copiedDiscord = true
                    } label: {
                        HStack {
                            Label("Discord · \(social.discordPage)", systemImage: "message.fill")
                            Spacer()
                            Image(systemName: copiedDiscord ? "checkmark" : "doc.on.doc")
                                .foregroundStyle(copiedDiscord ? .green : .secondary)
                        }
                    }
                }
            }
            .navigationTitle("Соцсети \(login)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.height(280), .medium])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Role Members Sheet (APK ProfileRoleListFragment)

struct ProfileRoleMembersSheet: View {
    let role: ProfileRoleBadge

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var members: [ProfileFriend] = []
    @State private var isLoading = false
    @State private var nextPage = 0
    @State private var hasMore = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading && members.isEmpty {
                    ProgressView("Загрузка участников…")
                        .frame(maxWidth: .infinity, minHeight: 140)
                        .listRowBackground(Color.clear)
                } else if members.isEmpty {
                    ContentUnavailableView("Участников не найдено", systemImage: "person.2")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(members) { member in
                        Button {
                            dismiss()
                            environment.router.pushAfterDismiss(.profile(member.id))
                        } label: {
                            HStack(spacing: 12) {
                                ProfileAvatar(url: member.avatarURL, size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        Text(member.login)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        if member.isVerified {
                                            Image(systemName: "checkmark.seal.fill")
                                                .font(.caption2)
                                                .foregroundStyle(.blue)
                                        }
                                    }
                                    Text("Друзей: \(member.friendCount)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .onAppear {
                            if member.id == members.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(role.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if let page = try? await environment.api.profileRoleMembers(roleId: role.id, page: 0) {
            members = page.content.compactMap(\.profile)
            nextPage = 1
            hasMore = !page.content.isEmpty
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        if let page = try? await environment.api.profileRoleMembers(roleId: role.id, page: nextPage) {
            let existing = Set(members.map(\.id))
            let fresh = page.content.compactMap(\.profile).filter { !existing.contains($0.id) }
            members.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty
        }
    }
}

// MARK: - Profile Votes Screen (APK ProfileReleaseVoteFragment + Unvoted)

struct ProfileVotesView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case voted = "Оценённые"
        case unvoted = "Без оценки"
        var id: String { rawValue }
    }

    enum Sort: Int, CaseIterable, Identifiable {
        case dateDesc = 1
        case dateAsc = 2
        case fiveStars = 3
        case fourStars = 4
        case threeStars = 5
        case twoStars = 6
        case oneStar = 7

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .dateDesc: "Сначала новые"
            case .dateAsc: "Сначала старые"
            case .fiveStars: "Оценка 5 ★"
            case .fourStars: "Оценка 4 ★"
            case .threeStars: "Оценка 3 ★"
            case .twoStars: "Оценка 2 ★"
            case .oneStar: "Оценка 1 ★"
            }
        }
    }

    let profileID: Int
    @Environment(AppEnvironment.self) private var environment

    @State private var mode: Mode = .voted
    @State private var sort: Sort = .dateDesc
    @State private var releases: [AnimeRelease] = []
    @State private var isLoading = false
    @State private var nextPage = 0
    @State private var hasMore = true
    @State private var errorMessage: String?
    @Namespace private var glassNamespace

    private var isOwnProfile: Bool {
        environment.session.profile?.id == profileID
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if isLoading && releases.isEmpty {
                    ProgressView("Загрузка оценок…")
                        .frame(maxWidth: .infinity, minHeight: 280)
                } else if let errorMessage, releases.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if releases.isEmpty {
                    ContentUnavailableView(
                        mode == .voted ? "Оценок пока нет" : "Всё оценено!",
                        systemImage: "star",
                        description: Text(mode == .voted ? "Пользователь ещё не оценивал релизы." : "Нет просмотренных релизов без вашей оценки.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)],
                        spacing: 16
                    ) {
                        ForEach(releases) { release in
                            ReleaseCard(release: release)
                                .overlay(alignment: .topTrailing) {
                                    if let vote = release.yourVote, vote > 0 {
                                        Label("\(vote)", systemImage: "star.fill")
                                            .font(.caption.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.yellow)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(.black.opacity(0.68), in: Capsule())
                                            .padding(8)
                                    }
                                }
                                .onAppear {
                                    if release.id == releases.last?.id {
                                        Task { await loadMore() }
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 16)
                    if isLoading {
                        ProgressView().padding(.vertical, 10)
                    }
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if isOwnProfile {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 2) {
                        ForEach(Mode.allCases) { item in
                            let isSelected = mode == item
                            Button {
                                guard mode != item else { return }
                                AnixraHaptics.tabSwitch()
                                withAnimation(.snappy(duration: 0.25)) { mode = item }
                                Task { await load() }
                            } label: {
                                Text(item.rawValue)
                                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .contentShape(Capsule())
                                    .background {
                                        if isSelected {
                                            Capsule()
                                                .fill(Color.primary.opacity(0.13))
                                                .matchedGeometryEffect(id: "votesGlass", in: glassNamespace)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .frame(maxWidth: 280)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
        }
        .navigationTitle("Оценки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if mode == .voted {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(Sort.allCases) { item in
                            Button {
                                AnixraHaptics.tabSwitch()
                                sort = item
                                Task { await load() }
                            } label: {
                                if sort == item {
                                    Label(item.title, systemImage: "checkmark")
                                } else {
                                    Text(item.title)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Сортировка оценок")
                }
            }
        }
        .refreshable { await load() }
        .task { if releases.isEmpty { await load() } }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        nextPage = 0
        hasMore = true
        defer { isLoading = false }
        do {
            let page = try await fetch(page: 0)
            releases = page.content
            nextPage = 1
            hasMore = !page.content.isEmpty
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if let page = try? await fetch(page: nextPage) {
            let existing = Set(releases.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            releases.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty
        }
    }

    private func fetch(page: Int) async throws -> Page<AnimeRelease> {
        if mode == .unvoted && isOwnProfile {
            return try await environment.api.profileUnvotedReleases(page: page)
        }
        return try await environment.api.profileVotedReleases(profileId: profileID, page: page, sort: sort.rawValue)
    }
}

// MARK: - Profile Comments Screen (APK ProfileCommentsFragment — 3 Tabs)

struct ProfileCommentsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case releases = "Релизы"
        case collections = "Коллекции"
        case articles = "Статьи"
        var id: String { rawValue }
    }

    let profileID: Int
    @Environment(AppEnvironment.self) private var environment

    @State private var tab: Tab = .releases
    @State private var comments: [ProfilePolymorphicComment] = []
    @State private var isLoading = false
    @State private var nextPage = 0
    @State private var hasMore = true
    @State private var errorMessage: String?
    @Namespace private var glassNamespace

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if isLoading && comments.isEmpty {
                    ProgressView("Загрузка комментариев…")
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else if let errorMessage, comments.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if comments.isEmpty {
                    ContentUnavailableView("Комментариев нет", systemImage: "text.bubble")
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    ForEach(comments) { comment in
                        ProfileCommentPreviewCard(comment: comment) { route in
                            environment.router.push(route)
                        }
                        .onAppear {
                            if comment.id == comments.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                    if isLoading {
                        ProgressView().padding(.vertical, 8)
                    }
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 2) {
                    ForEach(Tab.allCases) { item in
                        let isSelected = tab == item
                        Button {
                            guard tab != item else { return }
                            AnixraHaptics.tabSwitch()
                            withAnimation(.snappy(duration: 0.25)) { tab = item }
                            Task { await load() }
                        } label: {
                            Text(item.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .contentShape(Capsule())
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.13))
                                            .matchedGeometryEffect(id: "profileCommentsGlass", in: glassNamespace)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .frame(maxWidth: 312)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .navigationTitle("Комментарии")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { if comments.isEmpty { await load() } }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        nextPage = 0
        hasMore = true
        defer { isLoading = false }
        do {
            let page = try await fetch(page: 0)
            comments = page.content.filter { !$0.isDeleted }
            nextPage = 1
            hasMore = !page.content.isEmpty
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if let page = try? await fetch(page: nextPage) {
            let existing = Set(comments.map(\.id))
            let fresh = page.content.filter { !$0.isDeleted && !existing.contains($0.id) }
            comments.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty
        }
    }

    private func fetch(page: Int) async throws -> Page<ProfilePolymorphicComment> {
        switch tab {
        case .releases:
            try await environment.api.profileReleaseComments(profileId: profileID, page: page, sort: 1)
        case .collections:
            try await environment.api.profileCollectionComments(profileId: profileID, page: page, sort: 1)
        case .articles:
            try await environment.api.profileArticleComments(profileId: profileID, page: page, sort: 1)
        }
    }
}

/// Compact comment card shared by Profile Showcase (Tab 3) and `ProfileCommentsView`.
struct ProfileCommentPreviewCard: View {
    let comment: ProfilePolymorphicComment
    let onOpenTarget: (AppRoute) -> Void

    @State private var isSpoilerRevealed = false

    var body: some View {
        Button {
            if let route = comment.targetRoute {
                onOpenTarget(route)
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(comment.kindLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())

                    Text(comment.targetTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(AnixraFormatters.relativeDate(unixSeconds: comment.timestamp))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                if comment.isSpoiler && !isSpoilerRevealed {
                    Button {
                        withAnimation(.snappy) { isSpoilerRevealed = true }
                    } label: {
                        Label("Спойлер · нажмите, чтобы открыть", systemImage: "eye.slash.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(comment.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }

                HStack {
                    if comment.isEdited {
                        Text("изменено")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Label("\(comment.score)", systemImage: comment.score >= 0 ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(comment.score > 0 ? .green : (comment.score < 0 ? .red : .secondary))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .anixraCardSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }
}
