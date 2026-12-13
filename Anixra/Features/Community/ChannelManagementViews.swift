import PhotosUI
import SwiftUI
import UIKit

// MARK: - Reputation Level Upgrade Modal (Screenshot 1:1 Parity)

/// Mirrors APK `BlogCreateDialogFragment` (`dialog_blog_create.xml`):
/// - When `currentLevel < requiredLevel`: renders progress bar (`currentLevel` -> coral `requiredLevel` pill),
///   tappable hint "Для улучшения профиля необходим N-й уровень репутации. Узнай как повысить »",
///   3 perks, and "Понятно".
/// - When `currentLevel >= requiredLevel` and `allowUpgrade == true`: offers "Улучшить профиль"
///   which calls `POST channel/blog/create`.
struct ReputationUpgradeSheet: View {
    let currentLevel: Int
    var requiredLevel: Int = 2
    var allowUpgrade: Bool = true
    var onBlogCreated: ((FeedChannel) -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var showsHowToImprove = false
    @State private var isCreatingBlog = false
    @State private var errorMessage: String?
    @State private var forceLowReputationView = false

    private var isEligible: Bool {
        allowUpgrade && !forceLowReputationView && currentLevel >= requiredLevel
    }

    private var progressFraction: Double {
        guard requiredLevel > 0 else { return 1 }
        return min(max(Double(currentLevel) / Double(requiredLevel), 0.1), 1.0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    badgeIllustration
                        .padding(.top, 8)

                    if !isEligible {
                        VStack(spacing: 10) {
                            HStack {
                                Text("\(currentLevel) уровень")
                                    .font(.subheadline.weight(.bold))
                                Spacer()
                                Text("\(requiredLevel) уровень")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(
                                        LinearGradient(
                                            colors: [Color(red: 0.94, green: 0.36, blue: 0.42), Color(red: 0.96, green: 0.62, blue: 0.43)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        ),
                                        in: Capsule()
                                    )
                            }

                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color(uiColor: .tertiarySystemFill))
                                    Capsule()
                                        .fill(Color.primary.opacity(0.85))
                                        .frame(width: max(18, proxy.size.width * progressFraction))
                                }
                            }
                            .frame(height: 8)

                            Button {
                                AnixraHaptics.sheetPresent()
                                showsHowToImprove = true
                            } label: {
                                Text("Для улучшения профиля необходим \(requiredLevel)-й уровень репутации. ")
                                    .foregroundStyle(.secondary)
                                + Text("Узнай как повысить")
                                    .underline()
                                    .foregroundStyle(.primary)
                                + Text(" »")
                                    .foregroundStyle(.secondary)
                            }
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .buttonStyle(.plain)
                            .padding(.top, 2)
                        }
                    } else {
                        VStack(spacing: 6) {
                            Text("Улучшить профиль")
                                .font(.title3.weight(.bold))
                            Text("Твой уровень репутации позволяет открыть личный блог и создание каналов.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }

                    VStack(alignment: .leading, spacing: 16) {
                        perkRow(
                            icon: "arrow.uturn.forward.circle",
                            title: "Публикация записей в профиле",
                            subtitle: "Друзья будут видеть твои публикации в своей ленте"
                        )
                        perkRow(
                            icon: "person.3",
                            title: "Создание каналов по интересам",
                            subtitle: "Собери свой фандом по Наруто или просто публикуй котиков"
                        )
                        perkRow(
                            icon: "photo.on.rectangle",
                            title: "Установка обложки профиля",
                            subtitle: "Выделись с помощью стильной обложки"
                        )
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }

                    if isEligible {
                        Button {
                            AnixraHaptics.primaryCTA()
                            Task { await createBlog() }
                        } label: {
                            HStack(spacing: 8) {
                                if isCreatingBlog { ProgressView().controlSize(.small) }
                                Text(isCreatingBlog ? "Улучшаем…" : "Улучшить профиль")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())
                        .disabled(isCreatingBlog)
                    } else {
                        Button {
                            dismiss()
                        } label: {
                            Text("Понятно")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 22)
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
        .sheet(isPresented: $showsHowToImprove) {
            ImproveReputationInfoSheet(requiredLevel: requiredLevel)
        }
    }

    private var badgeIllustration: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.orange.opacity(0.45), Color.accentColor.opacity(0.18), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 56
                    )
                )
                .frame(width: 112, height: 112)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.94, green: 0.36, blue: 0.42), Color.accentColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 72, height: 72)
                .overlay {
                    Image(systemName: "sparkles")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                }
                .shadow(color: Color.accentColor.opacity(0.35), radius: 12, y: 4)
        }
    }

    private func perkRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.primary.opacity(0.85))
                .frame(width: 28, height: 28)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func createBlog() async {
        guard !isCreatingBlog else { return }
        isCreatingBlog = true
        errorMessage = nil
        defer { isCreatingBlog = false }
        do {
            let response = try await environment.api.createBlog()
            if response.code == 0, let channel = response.channel {
                onBlogCreated?(channel)
                dismiss()
            } else if response.code == 2 {
                forceLowReputationView = true
                errorMessage = "Ой, кажется, твой уровень репутации слишком низок."
            } else {
                errorMessage = "Не удалось улучшить профиль (код \(response.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

/// Official APK `improve_reputation_content` explainer modal.
struct ImproveReputationInfoSheet: View {
    var requiredLevel: Int = 2
    @Environment(\.dismiss) private var dismiss

    private var cards: [(icon: String, tint: Color, title: String, text: String)] {
        [
            (
                "bolt.shield.fill",
                .accentColor,
                "Уровень рядом с никнеймом",
                "У каждого пользователя существует свой уровень репутации, который отображается в профиле рядом с никнеймом. Он может как повышаться, так и понижаться в зависимости от действий в сообществе."
            ),
            (
                "arrow.up.heart.fill",
                .green,
                "Как повысить уровень",
                "Оставляйте полезные комментарии к релизам, собирайте интересные коллекции и заводите новых друзей. В случае токсичного поведения и нарушений правил уровень может снижаться."
            ),
            (
                "sparkles",
                .orange,
                "Бонусы со \(requiredLevel)-го уровня",
                "Достигнув \(requiredLevel)-го уровня репутации, вы сможете улучшить профиль, открыть личный блог, создавать каналы и ставить обложку — эти возможности останутся навсегда, даже если уровень снизится."
            ),
            (
                "slider.horizontal.3",
                .blue,
                "Лимиты сообщества",
                "Текущий уровень репутации влияет на доступные лимиты: например, количество создаваемых записей, коллекций и комментариев."
            ),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(cards, id: \.title) { card in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: card.icon)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(card.tint)
                                .frame(width: 32, height: 32)
                                .background(card.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(card.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(card.text)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineSpacing(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .anixraCardSurface(cornerRadius: 16)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Как повысить репутацию")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Понятно") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Full Subscriptions & Recommendations Directory ("Все")

struct ChannelsDirectoryView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case subscriptions
        case recommendations
        var id: String { rawValue }
        var title: String { self == .subscriptions ? "Подписки" : "Рекомендации" }
    }

    @Environment(AppEnvironment.self) private var environment
    @State private var tab: Tab = .subscriptions
    @State private var subscriptions: [FeedChannel] = []
    @State private var recommendations: [FeedChannel] = []
    @State private var isLoading = false
    @State private var subPage = 0
    @State private var recPage = 0
    @State private var subHasMore = true
    @State private var recHasMore = true
    @State private var busyIDs: Set<Int> = []
    @State private var errorMessage: String?

    private var activeList: [FeedChannel] {
        tab == .subscriptions ? subscriptions : recommendations
    }

    var body: some View {
        List {
            if isLoading && activeList.isEmpty {
                ProgressView("Загрузка каналов…")
                    .frame(maxWidth: .infinity, minHeight: 180)
                    .listRowBackground(Color.clear)
            } else if let errorMessage, activeList.isEmpty {
                ErrorRetryView(message: errorMessage) {
                    Task { await load(refresh: true) }
                }
                .listRowBackground(Color.clear)
            } else if activeList.isEmpty {
                ContentUnavailableView(
                    tab == .subscriptions ? "Подписок нет" : "Рекомендаций нет",
                    systemImage: "person.3",
                    description: Text(tab == .subscriptions ? "Подпишитесь на каналы из вкладки «Рекомендации»." : "Попробуйте обновить позже.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(activeList) { channel in
                    channelRow(channel)
                        .onAppear {
                            if channel.id == activeList.last?.id {
                                Task { await loadMore() }
                            }
                        }
                }
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .top) {
            Picker("Раздел", selection: $tab) {
                ForEach(Tab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .onChange(of: tab) { _, _ in
                if activeList.isEmpty {
                    Task { await load(refresh: true) }
                }
            }
        }
        .navigationTitle("Каналы")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load(refresh: true) }
        .task { if activeList.isEmpty { await load(refresh: true) } }
    }

    private func channelRow(_ channel: FeedChannel) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: AppRoute.channel(channel.id)) {
                HStack(spacing: 12) {
                    ProfileAvatar(url: channel.avatarURL, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(channel.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            if channel.isVerified {
                                Image(systemName: "checkmark.seal.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        Text("\(channel.subscriberCount.formatted()) подписчиков · \(channel.articleCount.formatted()) записей")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            if environment.session.isSignedIn {
                Button {
                    Task { await toggleSubscribe(channel) }
                } label: {
                    Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(channel.isSubscribed ? .secondary : Color.accentColor)
                .disabled(busyIDs.contains(channel.id))
            }
        }
        .padding(.vertical, 2)
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if tab == .subscriptions {
                let page = try await environment.api.channelSubscriptions(page: 0, sort: 1)
                subscriptions = page.content.filter { !$0.isDeleted }
                subPage = 1
                subHasMore = !page.content.isEmpty
            } else {
                let page = try await environment.api.channelRecommendations(page: 0, isBlog: false, excludeSubscribed: false)
                recommendations = page.content.filter { !$0.isDeleted }
                recPage = 1
                recHasMore = !page.content.isEmpty
            }
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard !isLoading else { return }
        if tab == .subscriptions, subHasMore {
            do {
                let page = try await environment.api.channelSubscriptions(page: subPage, sort: 1)
                let seen = Set(subscriptions.map(\.id))
                let fresh = page.content.filter { !$0.isDeleted && !seen.contains($0.id) }
                subscriptions.append(contentsOf: fresh)
                subPage += 1
                subHasMore = !fresh.isEmpty
            } catch {}
        } else if tab == .recommendations, recHasMore {
            do {
                let page = try await environment.api.channelRecommendations(page: recPage, isBlog: false, excludeSubscribed: false)
                let seen = Set(recommendations.map(\.id))
                let fresh = page.content.filter { !$0.isDeleted && !seen.contains($0.id) }
                recommendations.append(contentsOf: fresh)
                recPage += 1
                recHasMore = !fresh.isEmpty
            } catch {}
        }
    }

    private func toggleSubscribe(_ channel: FeedChannel) async {
        guard !busyIDs.contains(channel.id) else { return }
        busyIDs.insert(channel.id)
        defer { busyIDs.remove(channel.id) }
        let wasSubscribed = channel.isSubscribed
        updateChannel(id: channel.id) { item in
            item.isSubscribed = !wasSubscribed
            item.subscriberCount = max(0, item.subscriberCount + (wasSubscribed ? -1 : 1))
        }
        do {
            if wasSubscribed {
                _ = try await environment.api.unsubscribeChannel(id: channel.id)
            } else {
                _ = try await environment.api.subscribeChannel(id: channel.id)
            }
        } catch {
            updateChannel(id: channel.id) { item in
                item.isSubscribed = wasSubscribed
                item.subscriberCount = max(0, item.subscriberCount + (wasSubscribed ? 1 : -1))
            }
        }
    }

    private func updateChannel(id: Int, mutate: (inout FeedChannel) -> Void) {
        if let idx = subscriptions.firstIndex(where: { $0.id == id }) {
            mutate(&subscriptions[idx])
        }
        if let idx = recommendations.firstIndex(where: { $0.id == id }) {
            mutate(&recommendations[idx])
        }
    }
}

// MARK: - Channel Create & Edit Sheet

struct ChannelEditorSheet: View {
    let existingChannel: FeedChannel?
    let onSaved: (FeedChannel) -> Void
    var onDeleted: (() -> Void)? = nil

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var details: String
    @State private var isCommentingEnabled: Bool
    @State private var isArticleSuggestionEnabled: Bool
    @State private var avatarURL: URL?
    @State private var coverURL: URL?
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var selectedCoverItem: PhotosPickerItem?
    @State private var isUploadingMedia = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var showsDeleteConfirm = false
    @State private var showsAdmins = false
    @State private var showsBlocks = false

    init(
        existingChannel: FeedChannel? = nil,
        onSaved: @escaping (FeedChannel) -> Void,
        onDeleted: (() -> Void)? = nil
    ) {
        self.existingChannel = existingChannel
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        _title = State(initialValue: existingChannel?.title ?? "")
        _details = State(initialValue: existingChannel?.details ?? "")
        _isCommentingEnabled = State(initialValue: existingChannel?.isCommentingEnabled ?? true)
        _isArticleSuggestionEnabled = State(initialValue: existingChannel?.isArticleSuggestionEnabled ?? false)
        _avatarURL = State(initialValue: existingChannel?.avatarURL)
        _coverURL = State(initialValue: existingChannel?.coverURL)
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool { trimmedTitle.count >= 5 && trimmedTitle.count <= 60 && details.count <= 1000 }

    var body: some View {
        NavigationStack {
            Form {
                if let channel = existingChannel, channel.isCreator {
                    Section("Оформление") {
                        HStack(spacing: 14) {
                            ProfileAvatar(url: avatarURL, size: 54)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Аватар канала").font(.subheadline.weight(.semibold))
                                PhotosPicker(selection: $selectedAvatarItem, matching: .images) {
                                    Text(isUploadingMedia ? "Загрузка…" : "Выбрать фото")
                                        .font(.caption.weight(.semibold))
                                }
                                .disabled(isUploadingMedia)
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            if let coverURL {
                                Color.clear
                                    .frame(height: 110)
                                    .overlay { PosterImage(url: coverURL) }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            HStack(spacing: 16) {
                                PhotosPicker(selection: $selectedCoverItem, matching: .images) {
                                    Label(coverURL == nil ? "Загрузить обложку" : "Заменить обложку", systemImage: "photo")
                                        .font(.subheadline)
                                }
                                .disabled(isUploadingMedia)

                                if coverURL != nil {
                                    Button(role: .destructive) {
                                        Task { await deleteCover(channelID: channel.id) }
                                    } label: {
                                        Text("Удалить")
                                            .font(.subheadline)
                                    }
                                    .disabled(isUploadingMedia)
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField("Название канала (5–60 символов)", text: $title)
                    TextField("Описание (до 1000 символов)", text: $details, axis: .vertical)
                        .lineLimit(3...7)
                } header: {
                    Text("Основное")
                } footer: {
                    Text("\(trimmedTitle.count)/60 · \(details.count)/1000")
                }

                Section("Настройки канала") {
                    Toggle("Комментирование", isOn: $isCommentingEnabled)
                    Toggle("Предложение записей", isOn: $isArticleSuggestionEnabled)
                }

                if let channel = existingChannel {
                    Section("Управление") {
                        if channel.isCreator {
                            Button {
                                showsAdmins = true
                            } label: {
                                Label("Администраторы", systemImage: "person.badge.key")
                            }
                        }
                        if channel.isAdministratorOrHigher {
                            Button {
                                showsBlocks = true
                            } label: {
                                Label("Чёрный список канала", systemImage: "hand.raised")
                            }
                        }
                    }

                    if channel.isCreator {
                        Section {
                            Button(role: .destructive) {
                                showsDeleteConfirm = true
                            } label: {
                                Label("Удалить канал", systemImage: "trash")
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(existingChannel == nil ? "Новый канал" : "Управление каналом")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingChannel == nil ? "Создать" : "Сохранить") {
                        Task { await save() }
                    }
                    .disabled(!isValid || isSaving || isUploadingMedia)
                }
            }
            .onChange(of: selectedAvatarItem) { _, item in
                guard let item, let id = existingChannel?.id else { return }
                Task { await uploadAvatar(item: item, channelID: id) }
            }
            .onChange(of: selectedCoverItem) { _, item in
                guard let item, let id = existingChannel?.id else { return }
                Task { await uploadCover(item: item, channelID: id) }
            }
            .confirmationDialog(
                "Удалить канал навсегда?",
                isPresented: $showsDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Удалить канал", role: .destructive) {
                    Task { await deleteChannel() }
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Все записи и подписчики этого канала будут удалены без возможности восстановления.")
            }
            .sheet(isPresented: $showsAdmins) {
                if let channel = existingChannel {
                    ChannelPermissionsSheet(channel: channel)
                        .environment(environment)
                }
            }
            .sheet(isPresented: $showsBlocks) {
                if let channel = existingChannel {
                    ChannelBlocksSheet(channel: channel)
                        .environment(environment)
                }
            }
        }
    }

    private func save() async {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        let request = ChannelCreateEditRequest(
            title: trimmedTitle,
            description: details.trimmingCharacters(in: .whitespacesAndNewlines),
            isCommentingEnabled: isCommentingEnabled,
            isArticleSuggestionEnabled: isArticleSuggestionEnabled
        )
        do {
            let response: ChannelCreateEditResponse
            if let existingChannel {
                response = try await environment.api.editChannel(id: existingChannel.id, request: request)
            } else {
                response = try await environment.api.createChannel(request)
            }
            if response.code == 0, let channel = response.channel {
                onSaved(channel)
                dismiss()
            } else {
                errorMessage = response.errorMessage ?? "Не удалось сохранить канал"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func deleteChannel() async {
        guard let id = existingChannel?.id else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let res = try await environment.api.deleteChannel(id: id)
            if res.code == 0 {
                onDeleted?()
                dismiss()
            } else {
                errorMessage = "Не удалось удалить канал (код \(res.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func uploadAvatar(item: PhotosPickerItem, channelID: Int) async {
        isUploadingMedia = true
        errorMessage = nil
        defer { isUploadingMedia = false }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: raw),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                errorMessage = "Не удалось прочитать выбранное изображение"
                return
            }
            let response = try await environment.api.uploadChannelAvatar(channelId: channelID, imageData: jpeg)
            if response.code == 0, let urlString = response.url, let url = URL(string: urlString) {
                avatarURL = url
            } else {
                errorMessage = "Не удалось загрузить аватар (код \(response.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func uploadCover(item: PhotosPickerItem, channelID: Int) async {
        isUploadingMedia = true
        errorMessage = nil
        defer { isUploadingMedia = false }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: raw),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                errorMessage = "Не удалось прочитать выбранное изображение"
                return
            }
            let response = try await environment.api.uploadChannelCover(channelId: channelID, imageData: jpeg)
            if response.code == 0, let urlString = response.url, let url = URL(string: urlString) {
                coverURL = url
            } else {
                errorMessage = "Не удалось загрузить обложку (код \(response.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func deleteCover(channelID: Int) async {
        isUploadingMedia = true
        errorMessage = nil
        defer { isUploadingMedia = false }
        do {
            let response = try await environment.api.deleteChannelCover(channelId: channelID)
            if response.code == 0 {
                coverURL = nil
            } else {
                errorMessage = "Не удалось удалить обложку (код \(response.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

// MARK: - Channel Info, Suggestions, Admins, Blocklist, Subscribers & Report Sheets

struct ChannelInfoSheet: View {
    let channel: FeedChannel
    @Environment(\.dismiss) private var dismiss
    @State private var copiedField: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Название") {
                    HStack {
                        Text(channel.title).font(.headline)
                        Spacer()
                        Button {
                            UIPasteboard.general.string = channel.title
                            copiedField = "title"
                        } label: {
                            Image(systemName: copiedField == "title" ? "checkmark" : "doc.on.doc")
                        }
                    }
                }
                if !channel.details.isEmpty {
                    Section("Описание") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(AnixartHTMLFormatter.attributedString(from: channel.details))
                                .font(.subheadline)
                                .textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = channel.details
                                copiedField = "desc"
                            } label: {
                                Label(
                                    copiedField == "desc" ? "Скопировано" : "Скопировать описание",
                                    systemImage: copiedField == "desc" ? "checkmark" : "doc.on.doc"
                                )
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }
                Section("Статистика") {
                    LabeledContent("Подписчики", value: channel.subscriberCount.formatted())
                    LabeledContent("Записи", value: channel.articleCount.formatted())
                    LabeledContent("Комментарии", value: channel.isCommentingEnabled ? "Включены" : "Отключены")
                    LabeledContent("Предложение записей", value: channel.isArticleSuggestionEnabled ? "Включено" : "Отключено")
                }
            }
            .navigationTitle("О канале")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct ChannelSuggestionsSheet: View {
    let channel: FeedChannel
    let onPublished: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var suggestions: [CommunityArticle] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && suggestions.isEmpty {
                    ProgressView("Загрузка предложенных записей…")
                } else if let errorMessage, suggestions.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if suggestions.isEmpty {
                    ContentUnavailableView(
                        "Предложений нет",
                        systemImage: "tray",
                        description: Text("Когда подписчики предложат записи, они появятся здесь.")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(suggestions) { item in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        ProfileAvatar(url: item.author?.avatarURL, size: 30)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.author?.login ?? "Подписчик")
                                                .font(.subheadline.weight(.semibold))
                                            Text(AnixraFormatters.relativeDate(unixSeconds: item.creationDate))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    ArticleDocumentView(document: item.document)
                                    HStack(spacing: 8) {
                                        Button {
                                            Task { await publish(item, isSigned: true) }
                                        } label: {
                                            Text("Опубликовать")
                                                .font(.caption.weight(.semibold))
                                                .frame(maxWidth: .infinity)
                                        }
                                        .buttonStyle(.borderedProminent)

                                        Button {
                                            Task { await publish(item, isSigned: false) }
                                        } label: {
                                            Text("Анонимно")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.bordered)

                                        Button(role: .destructive) {
                                            Task { await remove(item) }
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                                .padding(14)
                                .anixraCardSurface(cornerRadius: 16)
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Предложенные записи")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.articleSuggestions(channelId: channel.id, page: 0)
            suggestions = page.content.filter { !$0.isDeleted }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func publish(_ item: CommunityArticle, isSigned: Bool) async {
        do {
            let res = try await environment.api.publishArticleSuggestion(suggestionId: item.id, isSigned: isSigned)
            if res.code == 0 {
                suggestions.removeAll { $0.id == item.id }
                onPublished()
            } else {
                errorMessage = res.errorMessage ?? "Не удалось опубликовать"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func remove(_ item: CommunityArticle) async {
        do {
            _ = try await environment.api.deleteArticleSuggestion(suggestionId: item.id)
            suggestions.removeAll { $0.id == item.id }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

struct ChannelPermissionsSheet: View {
    let channel: FeedChannel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var admins: [ChannelProfile] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading && admins.isEmpty {
                    ProgressView("Загрузка…")
                } else if admins.isEmpty {
                    ContentUnavailableView(
                        "Администраторов нет",
                        systemImage: "person.badge.key",
                        description: Text("Назначить администратора можно из списка подписчиков канала.")
                    )
                } else {
                    ForEach(admins) { member in
                        HStack(spacing: 12) {
                            ProfileAvatar(url: member.avatarURL, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.login).font(.subheadline.weight(.semibold))
                                Text(member.roleTitle).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if channel.isCreator && member.permission == 1 {
                                Button("Снять", role: .destructive) {
                                    Task { await revoke(member) }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Администраторы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
            .alert("Ошибка", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await environment.api.channelPermissions(channelId: channel.id, page: 0, permission: 1)
            admins = page.content
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func revoke(_ member: ChannelProfile) async {
        do {
            _ = try await environment.api.manageChannelPermission(
                channelId: channel.id,
                request: ChannelPermissionManageRequest(targetProfileId: member.id, permission: nil)
            )
            admins.removeAll { $0.id == member.id }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

struct ChannelBlocksSheet: View {
    let channel: FeedChannel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var blocked: [ChannelProfile] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading && blocked.isEmpty {
                    ProgressView("Загрузка…")
                } else if blocked.isEmpty {
                    ContentUnavailableView("Чёрный список пуст", systemImage: "hand.raised")
                } else {
                    ForEach(blocked) { member in
                        HStack(spacing: 12) {
                            ProfileAvatar(url: member.avatarURL, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.login).font(.subheadline.weight(.semibold))
                                if let reason = member.blockReason, !reason.isEmpty {
                                    Text(reason).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            Button("Разблокировать") {
                                Task { await unblock(member) }
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .navigationTitle("Чёрный список")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
            .alert("Ошибка", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await environment.api.channelBlocks(channelId: channel.id, page: 0)
            blocked = page.content
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func unblock(_ member: ChannelProfile) async {
        do {
            _ = try await environment.api.manageChannelBlock(
                channelId: channel.id,
                request: ChannelBlockManageRequest(
                    targetProfileId: member.id,
                    isBlocked: false,
                    reason: nil,
                    expireDate: nil,
                    isReasonShowingEnabled: false,
                    isPermBlocked: false
                )
            )
            blocked.removeAll { $0.id == member.id }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

struct ChannelSubscribersSheet: View {
    let channel: FeedChannel
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var members: [ChannelProfile] = []
    @State private var isLoading = false
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if isLoading && members.isEmpty {
                    ProgressView("Загрузка подписчиков…")
                } else if members.isEmpty {
                    ContentUnavailableView("Подписчики не найдены", systemImage: "person.2")
                } else {
                    ForEach(members) { member in
                        HStack(spacing: 12) {
                            ProfileAvatar(url: member.avatarURL, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(member.login).font(.subheadline.weight(.semibold))
                                if member.permission >= 1 {
                                    Text(member.roleTitle)
                                        .font(.caption)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            Spacer()
                            if channel.isAdministratorOrHigher && member.permission < 2 {
                                Menu {
                                    if channel.isCreator {
                                        Button {
                                            Task { await toggleAdmin(member) }
                                        } label: {
                                            Label(
                                                member.permission == 1 ? "Снять администратора" : "Назначить администратором",
                                                systemImage: "person.badge.key"
                                            )
                                        }
                                    }
                                    Button(role: .destructive) {
                                        Task { await blockMember(member) }
                                    } label: {
                                        Label("Заблокировать в канале", systemImage: "hand.raised")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Поиск подписчиков")
            .navigationTitle("Подписчики")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task(id: query) {
                if !query.isEmpty {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                guard !Task.isCancelled else { return }
                await load()
            }
            .alert("Подписчики", isPresented: Binding(get: { statusMessage != nil }, set: { if !$0 { statusMessage = nil } })) {
                Button("OK") { statusMessage = nil }
            } message: {
                Text(statusMessage ?? "")
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if let page = try? await environment.api.searchChannelSubscribers(channelId: channel.id, query: query, page: 0) {
            members = page.content
        }
    }

    private func toggleAdmin(_ member: ChannelProfile) async {
        let nextPerm: Int? = member.permission == 1 ? nil : 1
        do {
            _ = try await environment.api.manageChannelPermission(
                channelId: channel.id,
                request: ChannelPermissionManageRequest(targetProfileId: member.id, permission: nextPerm)
            )
            if let idx = members.firstIndex(where: { $0.id == member.id }) {
                members[idx].permission = nextPerm ?? 0
            }
        } catch {
            statusMessage = descriptiveMessage(for: error)
        }
    }

    private func blockMember(_ member: ChannelProfile) async {
        do {
            _ = try await environment.api.manageChannelBlock(
                channelId: channel.id,
                request: ChannelBlockManageRequest(
                    targetProfileId: member.id,
                    isBlocked: true,
                    reason: "Нарушение правил канала",
                    expireDate: nil,
                    isReasonShowingEnabled: true,
                    isPermBlocked: true
                )
            )
            members.removeAll { $0.id == member.id }
            statusMessage = "\(member.login) заблокирован в канале"
        } catch {
            statusMessage = descriptiveMessage(for: error)
        }
    }
}

/// Reusable report sheet for Articles, Channels, and Article Comments loading
/// real server reasons from `ReportApi`.
struct EntityReportSheet: View {
    enum Target: Identifiable {
        case article(Int)
        case channel(Int)
        case articleComment(Int)
        case profile(Int)

        var id: String {
            switch self {
            case .article(let id): "article-\(id)"
            case .channel(let id): "channel-\(id)"
            case .articleComment(let id): "articleComment-\(id)"
            case .profile(let id): "profile-\(id)"
            }
        }

        var title: String {
            switch self {
            case .article: "Пожаловаться на запись"
            case .channel: "Пожаловаться на канал"
            case .articleComment: "Пожаловаться на комментарий"
            case .profile: "Пожаловаться на профиль"
            }
        }
    }

    let target: Target
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var reasons: [ReleaseReportReason] = []
    @State private var selectedReasonID: Int = 1
    @State private var message = ""
    @State private var isLoading = false
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if isLoading && reasons.isEmpty {
                    ProgressView("Загрузка причин…")
                } else {
                    Section("Причина жалобы") {
                        Picker("Причина", selection: $selectedReasonID) {
                            ForEach(reasons) { reason in
                                Text(reason.name).tag(reason.id)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                    Section("Подробности (необязательно)") {
                        TextField("Опишите нарушение", text: $message, axis: .vertical)
                            .lineLimit(3...6)
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Отправить") {
                        Task { await submit() }
                    }
                    .disabled(isSending || reasons.isEmpty)
                }
            }
            .task { await loadReasons() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func loadReasons() async {
        isLoading = true
        defer { isLoading = false }
        do {
            switch target {
            case .article:
                reasons = try await environment.api.articleReportReasons()
            case .channel:
                reasons = try await environment.api.channelReportReasons()
            case .articleComment:
                reasons = try await environment.api.articleCommentReportReasons()
            case .profile:
                reasons = try await environment.api.profileReportReasons()
            }
            if let first = reasons.first { selectedReasonID = first.id }
        } catch {
            reasons = FilterCatalog.commentReportReasons.enumerated().map {
                ReleaseReportReason(id: $0.offset + 1, name: $0.element)
            }
            selectedReasonID = 1
        }
    }

    private func submit() async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result: APIResult
            switch target {
            case .article(let id):
                result = try await environment.api.reportArticle(articleId: id, reasonId: selectedReasonID, message: trimmed)
            case .channel(let id):
                result = try await environment.api.reportChannel(channelId: id, reasonId: selectedReasonID, message: trimmed)
            case .articleComment(let id):
                result = try await environment.api.reportArticleComment(commentId: id, reasonId: selectedReasonID, message: trimmed)
            case .profile(let id):
                result = try await environment.api.reportProfile(profileId: id, reasonId: selectedReasonID, message: trimmed)
            }
            if result.code == 0 {
                dismiss()
            } else {
                errorMessage = "Не удалось отправить жалобу (код \(result.code))"
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
