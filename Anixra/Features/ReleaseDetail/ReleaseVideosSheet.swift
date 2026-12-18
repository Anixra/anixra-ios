import SwiftUI

// MARK: - Release Videos Hub (All / Favorites / My Appeals)

struct ReleaseVideosSheet: View {
    enum Tab: String, CaseIterable, Identifiable {
        case all = "Видео"
        case favorites = "Избранные"
        case appeals = "Мои заявки"

        var id: String { rawValue }
    }

    let releaseID: Int
    let releaseTitle: String
    let initialVideos: [ProfileVideo]

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var activeTab: Tab = .all
    @State private var videos: [ProfileVideo] = []
    @State private var videosPage = 0
    @State private var hasMoreVideos = false

    @State private var favorites: [ProfileVideo] = []
    @State private var favoritesPage = 0
    @State private var hasMoreFavorites = false

    @State private var appeals: [ProfileVideo] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showsSubmitAppeal = false

    private var availableTabs: [Tab] {
        environment.session.isSignedIn ? Tab.allCases : [.all]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if availableTabs.count > 1 {
                    Picker("Раздел", selection: $activeTab) {
                        ForEach(availableTabs) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }

                content
            }
            .navigationTitle("Видео и трейлеры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                if environment.session.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsSubmitAppeal = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Предложить видео")
                    }
                }
            }
            .sheet(isPresented: $showsSubmitAppeal) {
                SubmitVideoAppealSheet(releaseID: releaseID, releaseTitle: releaseTitle) {
                    activeTab = .appeals
                    Task { await loadAppeals() }
                }
                .environment(environment)
            }
            .task {
                if videos.isEmpty && !initialVideos.isEmpty {
                    videos = initialVideos
                }
                await loadCurrentTab(reset: true)
            }
            .onChange(of: activeTab) { _, _ in
                Task { await loadCurrentTab(reset: false) }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var content: some View {
        switch activeTab {
        case .all:
            videosList(
                items: videos,
                emptyTitle: "Видео пока нет",
                emptyDescription: "Здесь появятся трейлеры, опенинги и клипы. Вы можете предложить своё видео по кнопке «+».",
                hasMore: hasMoreVideos,
                allowAppealDelete: false,
                onLoadMore: { await loadVideos(reset: false) },
                onRefresh: { await loadVideos(reset: true) }
            )
        case .favorites:
            videosList(
                items: favorites,
                emptyTitle: "Избранных видео нет",
                emptyDescription: "Отмечайте понравившиеся трейлеры и AMV сердечком.",
                hasMore: hasMoreFavorites,
                allowAppealDelete: false,
                onLoadMore: { await loadFavorites(reset: false) },
                onRefresh: { await loadFavorites(reset: true) }
            )
        case .appeals:
            videosList(
                items: appeals,
                emptyTitle: "Заявок нет",
                emptyDescription: "Нажмите «+», чтобы предложить трейлер или опенинг к этому релизу.",
                hasMore: false,
                allowAppealDelete: true,
                onLoadMore: {},
                onRefresh: { await loadAppeals() }
            )
        }
    }

    @ViewBuilder
    private func videosList(
        items: [ProfileVideo],
        emptyTitle: String,
        emptyDescription: String,
        hasMore: Bool,
        allowAppealDelete: Bool,
        onLoadMore: @escaping () async -> Void,
        onRefresh: @escaping () async -> Void
    ) -> some View {
        if isLoading && items.isEmpty {
            ProgressView("Загружаем видео…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage, items.isEmpty {
            ErrorRetryView(message: errorMessage) {
                Task { await onRefresh() }
            }
        } else if items.isEmpty {
            ContentUnavailableView(
                emptyTitle,
                systemImage: "play.rectangle.on.rectangle",
                description: Text(emptyDescription)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(items) { video in
                    videoRow(video, allowAppealDelete: allowAppealDelete)
                        .onAppear {
                            if hasMore && video.id == items.last?.id {
                                Task { await onLoadMore() }
                            }
                        }
                }
            }
            .listStyle(.plain)
            .refreshable { await onRefresh() }
        }
    }

    private func videoRow(_ video: ProfileVideo, allowAppealDelete: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                if let url = video.playableURL {
                    openURL(url)
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        PosterImage(url: video.imageURL)
                            .frame(width: 112, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .shadow(radius: 4)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(video.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        if !video.categoryName.isEmpty {
                            Text(video.categoryName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                }
            }
            .buttonStyle(.plain)

            if allowAppealDelete {
                Button(role: .destructive) {
                    Task { await deleteAppeal(video) }
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Удалить заявку")
            } else if environment.session.isSignedIn {
                Button {
                    Task { await toggleFavorite(video) }
                } label: {
                    Image(systemName: video.isFavorite ? "heart.fill" : "heart")
                        .font(.body)
                        .foregroundStyle(video.isFavorite ? .pink : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(video.isFavorite ? "Убрать из избранного" : "В избранное")
            }
        }
        .padding(.vertical, 4)
    }

    private func loadCurrentTab(reset: Bool) async {
        switch activeTab {
        case .all:
            if reset || videos.isEmpty { await loadVideos(reset: true) }
        case .favorites:
            if reset || favorites.isEmpty { await loadFavorites(reset: true) }
        case .appeals:
            if reset || appeals.isEmpty { await loadAppeals() }
        }
    }

    private func loadVideos(reset: Bool) async {
        if reset { videosPage = 0 }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.releaseVideosPage(releaseId: releaseID, page: videosPage)
            if reset {
                videos = page.content
            } else {
                let existing = Set(videos.map(\.id))
                videos.append(contentsOf: page.content.filter { !existing.contains($0.id) })
            }
            videosPage += 1
            hasMoreVideos = page.content.count >= 25
        } catch {
            if videos.isEmpty { errorMessage = descriptiveMessage(for: error) }
        }
    }

    private func loadFavorites(reset: Bool) async {
        guard let profileID = environment.session.profile?.id else { return }
        if reset { favoritesPage = 0 }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.favoriteVideos(profileId: profileID, page: favoritesPage)
            if reset {
                favorites = page.content
            } else {
                let existing = Set(favorites.map(\.id))
                favorites.append(contentsOf: page.content.filter { !existing.contains($0.id) })
            }
            favoritesPage += 1
            hasMoreFavorites = page.content.count >= 25
        } catch {
            if favorites.isEmpty { errorMessage = descriptiveMessage(for: error) }
        }
    }

    private func loadAppeals() async {
        guard environment.session.isSignedIn, !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await environment.api.videoAppeals(page: 0)
            appeals = page.content
        } catch {
            if appeals.isEmpty { errorMessage = descriptiveMessage(for: error) }
        }
    }

    private func toggleFavorite(_ video: ProfileVideo) async {
        let target = !video.isFavorite
        AnixraHaptics.favoriteToggle(isFavorite: target)
        updateFavoriteState(videoID: video.id, isFavorite: target)
        do {
            if target {
                _ = try await environment.api.addFavoriteVideo(id: video.id)
            } else {
                _ = try await environment.api.deleteFavoriteVideo(id: video.id)
            }
        } catch {
            updateFavoriteState(videoID: video.id, isFavorite: !target)
            environment.toast.error(descriptiveMessage(for: error))
        }
    }

    private func updateFavoriteState(videoID: Int, isFavorite: Bool) {
        for idx in videos.indices where videos[idx].id == videoID {
            videos[idx].isFavorite = isFavorite
        }
        if isFavorite {
            if let source = videos.first(where: { $0.id == videoID }),
               !favorites.contains(where: { $0.id == videoID }) {
                favorites.insert(source, at: 0)
            }
        } else {
            favorites.removeAll { $0.id == videoID }
        }
    }

    private func deleteAppeal(_ video: ProfileVideo) async {
        do {
            let response = try await environment.api.deleteVideoAppeal(appealId: video.id)
            if response.code == 0 {
                appeals.removeAll { $0.id == video.id }
                AnixraHaptics.voteClear()
                environment.toast.show("Заявка удалена", style: .info, icon: "trash")
            } else {
                environment.toast.error(ReleaseVideoAppealResponse.errorMessage(for: response.code))
            }
        } catch {
            environment.toast.error(descriptiveMessage(for: error))
        }
    }
}

// MARK: - Submit Video Appeal Sheet

private struct SubmitVideoAppealSheet: View {
    let releaseID: Int
    let releaseTitle: String
    let onSubmitted: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var categories: [ReleaseVideoCategory] = []
    @State private var selectedCategoryID: Int?
    @State private var title = ""
    @State private var urlText = ""
    @State private var isLoadingCategories = false
    @State private var isSending = false
    @State private var errorMessage: String?

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && selectedCategoryID != nil
            && !isSending
    }

    var body: some View {
        NavigationStack {
            Form {
                if !releaseTitle.isEmpty {
                    Section("Релиз") {
                        Text(releaseTitle)
                            .font(.subheadline.weight(.semibold))
                    }
                }

                Section("Информация о видео") {
                    TextField("Название видео", text: $title)
                    TextField("Ссылка (например, YouTube)", text: $urlText)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section("Категория") {
                    if isLoadingCategories && categories.isEmpty {
                        ProgressView("Загружаем категории…")
                    } else if categories.isEmpty {
                        Text("Категории недоступны")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Категория", selection: $selectedCategoryID) {
                            ForEach(categories) { category in
                                Text(category.name).tag(Optional(category.id))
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
            .navigationTitle("Предложить видео")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSending { ProgressView() } else { Text("Отправить") }
                    }
                    .disabled(!canSubmit)
                }
            }
            .task {
                isLoadingCategories = true
                defer { isLoadingCategories = false }
                if let loaded = try? await environment.api.releaseVideoCategories() {
                    categories = loaded
                    if selectedCategoryID == nil { selectedCategoryID = loaded.first?.id }
                }
            }
        }
    }

    private func submit() async {
        guard let categoryID = selectedCategoryID else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let request = ReleaseVideoAppealRequest(
            releaseId: releaseID,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            categoryId: categoryID,
            url: urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        do {
            let response = try await environment.api.addVideoAppeal(request)
            if response.code == 0 {
                AnixraHaptics.success()
                environment.toast.success("Заявка отправлена на модерацию")
                onSubmitted()
                dismiss()
            } else {
                errorMessage = ReleaseVideoAppealResponse.errorMessage(for: response.code)
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

// MARK: - Episode Report Sheet (POST report/episode)

struct EpisodeReportSheet: View {
    let releaseID: Int
    let sourceID: Int
    let episode: Episode

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var reasons: [ReleaseReportReason] = []
    @State private var selectedReasonID: Int?
    @State private var message = ""
    @State private var isLoading = false
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Серия") {
                    Text(PlayerEpisodeTitle.subtitle(position: episode.position, name: episode.name))
                        .font(.subheadline.weight(.semibold))
                }

                Section("Причина жалобы") {
                    if isLoading && reasons.isEmpty {
                        ProgressView("Загружаем причины…")
                    } else if reasons.isEmpty {
                        Text("Не удалось загрузить причины")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(reasons) { reason in
                            Button {
                                selectedReasonID = reason.id
                            } label: {
                                HStack {
                                    Text(reason.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedReasonID == reason.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Комментарий") {
                    TextField("Опишите проблему (необязательно)", text: $message, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Жалоба на серию")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await sendReport() }
                    } label: {
                        if isSending { ProgressView() } else { Text("Отправить") }
                    }
                    .disabled(selectedReasonID == nil || isSending)
                }
            }
            .task {
                isLoading = true
                defer { isLoading = false }
                do {
                    reasons = try await environment.api.episodeReportReasons()
                    if selectedReasonID == nil { selectedReasonID = reasons.first?.id }
                } catch {
                    errorMessage = descriptiveMessage(for: error)
                }
            }
        }
    }

    private func sendReport() async {
        guard let reasonID = selectedReasonID else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        let payload = EpisodeReportPayload(
            releaseId: releaseID,
            sourceId: sourceID,
            position: episode.position,
            name: episode.name,
            url: episode.url,
            iframe: episode.iframe,
            isFiller: episode.isFiller,
            isWatched: episode.isWatched
        )
        let request = EpisodeReportRequest(
            entityId: payload,
            message: message.trimmingCharacters(in: .whitespacesAndNewlines),
            reason: reasonID
        )
        do {
            _ = try await environment.api.reportEpisode(request)
            AnixraHaptics.success()
            environment.toast.success("Жалоба на серию отправлена")
            dismiss()
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

// MARK: - Collection Report Sheet (POST report/collection)

struct CollectionReportSheet: View {
    let collectionID: Int
    let collectionTitle: String

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var reasons: [ReleaseReportReason] = []
    @State private var selectedReasonID: Int?
    @State private var message = ""
    @State private var isLoading = false
    @State private var isSending = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !collectionTitle.isEmpty {
                    Section("Коллекция") {
                        Text(collectionTitle)
                            .font(.subheadline.weight(.semibold))
                    }
                }

                Section("Причина жалобы") {
                    if isLoading && reasons.isEmpty {
                        ProgressView("Загружаем причины…")
                    } else if reasons.isEmpty {
                        Text("Не удалось загрузить причины")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(reasons) { reason in
                            Button {
                                selectedReasonID = reason.id
                            } label: {
                                HStack {
                                    Text(reason.name)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if selectedReasonID == reason.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("Комментарий") {
                    TextField("Опишите проблему (необязательно)", text: $message, axis: .vertical)
                        .lineLimit(2...5)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Жалоба на коллекцию")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await sendReport() }
                    } label: {
                        if isSending { ProgressView() } else { Text("Отправить") }
                    }
                    .disabled(selectedReasonID == nil || isSending)
                }
            }
            .task {
                isLoading = true
                defer { isLoading = false }
                do {
                    reasons = try await environment.api.collectionReportReasons()
                    if selectedReasonID == nil { selectedReasonID = reasons.first?.id }
                } catch {
                    errorMessage = descriptiveMessage(for: error)
                }
            }
        }
    }

    private func sendReport() async {
        guard let reasonID = selectedReasonID else { return }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            _ = try await environment.api.reportCollection(
                collectionId: collectionID,
                reasonId: reasonID,
                message: message.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            AnixraHaptics.success()
            environment.toast.success("Жалоба на коллекцию отправлена")
            dismiss()
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
