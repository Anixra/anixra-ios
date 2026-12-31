import SwiftUI

@Observable
@MainActor
final class BookmarksViewModel {
    enum Mode: String, CaseIterable, Identifiable {
        case lists
        case history
        case collections

        var id: String { rawValue }

        var title: String {
            switch self {
            case .lists: "Списки"
            case .history: "История"
            case .collections: "Коллекции"
            }
        }
    }

    var mode: Mode = .lists
    private(set) var isLoading = false

    // Remote history
    private(set) var remoteHistory: [AnimeRelease] = []
    private(set) var isLoadingMoreHistory = false
    private(set) var hasMoreHistory = false
    private var historyPage = 0

    // Favorites (authenticated)
    private(set) var favoriteReleases: [AnimeRelease] = []
    private(set) var favoritesTotal = 0

    // Collections (authenticated)
    private(set) var savedCollections: [ProfileCollection] = []
    private(set) var myCollections: [ProfileCollection] = []
    private(set) var isLoadingMoreSavedCollections = false
    private(set) var hasMoreSavedCollections = false
    private var savedCollectionsPage = 0

    var errorMessage: String?
    private var generation = 0

    func synchronize(_ environment: AppEnvironment) async {
        guard !isLoading else { return }
        if environment.network.isOffline {
            errorMessage = nil
            return
        }
        generation += 1
        let currentGen = generation
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            await environment.synchronizeBookmarks()
            guard environment.session.isSignedIn else {
                remoteHistory = []
                historyPage = 0
                hasMoreHistory = false
                favoriteReleases = []
                favoritesTotal = 0
                savedCollections = []
                myCollections = []
                savedCollectionsPage = 0
                hasMoreSavedCollections = false
                return
            }

            async let historyTask = environment.api.history(page: 0)
            async let favoritesTask = environment.api.favoriteReleases(page: 0)
            async let savedCollectionsTask = environment.api.favoriteCollections(page: 0)

            let historyPageResult = try await historyTask
            guard generation == currentGen else { return }
            remoteHistory = historyPageResult.content
            if environment.library.syncRemoteHistory(historyPageResult.content) > 0 {
                Task { await environment.syncWidgetsAndSpotlight() }
            }
            historyPage = 1
            hasMoreHistory = !historyPageResult.content.isEmpty
                && (historyPageResult.totalCount == 0 || historyPageResult.content.count < historyPageResult.totalCount)

            if let favs = try? await favoritesTask, generation == currentGen {
                favoriteReleases = favs.content
                favoritesTotal = favs.totalCount > 0 ? favs.totalCount : favs.content.count
            }

            if let saved = try? await savedCollectionsTask, generation == currentGen {
                savedCollections = saved.content
                savedCollectionsPage = 1
                hasMoreSavedCollections = !saved.content.isEmpty
                    && (saved.totalCount == 0 || saved.content.count < saved.totalCount)
            }

            if let profileID = environment.session.profile?.id,
               let mine = try? await environment.api.profileCollections(profileId: profileID, page: 0),
               generation == currentGen {
                myCollections = mine.content
            }
        } catch {
            guard generation == currentGen else { return }
            errorMessage = "Локальные данные доступны, сервер недоступен: \(error.localizedDescription)"
        }
    }

    func loadMoreHistory(_ environment: AppEnvironment) async {
        guard environment.session.isSignedIn, hasMoreHistory, !isLoadingMoreHistory else { return }
        let currentGen = generation
        let nextPage = historyPage
        isLoadingMoreHistory = true
        defer { isLoadingMoreHistory = false }
        do {
            let page = try await environment.api.history(page: nextPage)
            guard generation == currentGen else { return }
            let existing = Set(remoteHistory.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            remoteHistory.append(contentsOf: fresh)
            historyPage = nextPage + 1
            hasMoreHistory = !fresh.isEmpty && (page.totalCount == 0 || remoteHistory.count < page.totalCount)
        } catch {
            // Keep existing rows visible if paging fails.
        }
    }

    func loadMoreSavedCollections(_ environment: AppEnvironment) async {
        guard environment.session.isSignedIn, hasMoreSavedCollections, !isLoadingMoreSavedCollections else { return }
        let currentGen = generation
        let nextPage = savedCollectionsPage
        isLoadingMoreSavedCollections = true
        defer { isLoadingMoreSavedCollections = false }
        do {
            let page = try await environment.api.favoriteCollections(page: nextPage)
            guard generation == currentGen else { return }
            let existing = Set(savedCollections.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            savedCollections.append(contentsOf: fresh)
            savedCollectionsPage = nextPage + 1
            hasMoreSavedCollections = !fresh.isEmpty && (page.totalCount == 0 || savedCollections.count < page.totalCount)
        } catch {
            // Keep existing rows visible if paging fails.
        }
    }

    func prependMyCollection(_ collection: ProfileCollection) {
        if !myCollections.contains(where: { $0.id == collection.id }) {
            myCollections.insert(collection, at: 0)
        }
    }

    func removeFromHistory(releaseID: Int, environment: AppEnvironment) async {
        AnixraHaptics.voteClear()
        environment.library.removeFromHistory(releaseID: releaseID)
        let previousRemote = remoteHistory
        remoteHistory.removeAll { $0.id == releaseID }
        guard environment.session.isSignedIn else { return }
        do {
            let result = try await environment.api.deleteHistory(releaseId: releaseID)
            if result.code != 0 {
                remoteHistory = previousRemote
                errorMessage = "Не удалось удалить запись с сервера (код \(result.code))"
            }
        } catch {
            remoteHistory = previousRemote
            errorMessage = "Удалено локально; сервер недоступен: \(error.localizedDescription)"
        }
    }
}

struct BookmarksView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: BookmarksViewModel?
    @State private var authMode: AuthMode?
    @State private var showsCreateCollection = false
    @State private var isReorderingLists = false
    @State private var showsClearHistoryConfirm = false
    @State private var historyQuery = ""
    @State private var remoteHistorySearch: [AnimeRelease] = []
    @State private var isSearchingHistory = false
    @State private var collectionsQuery = ""
    @State private var remoteSavedCollectionSearch: [ProfileCollection] = []
    @State private var isSearchingCollections = false
    @Namespace private var glassTabNamespace

    var body: some View {
        Group {
            if let model, model.mode == .lists, isReorderingLists {
                reorderListsView(model)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if environment.network.isOffline {
                            OfflineStatusBanner {
                                environment.router.push(.downloads(nil))
                            }
                            .padding(.horizontal, 16)
                        }
                        if let model {
                            content(model)

                            if let message = model.errorMessage {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 16)
                            }
                        } else {
                            ContentUnavailableView(
                                "Загрузка…",
                                systemImage: "bookmark",
                                description: Text("Подготавливаем ваши списки")
                            )
                            .frame(maxWidth: .infinity, minHeight: 260)
                        }
                    }
                    .containerRelativeFrame(.horizontal)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .refreshable { await model?.synchronize(environment) }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let model {
                floatingLiquidGlassTopBar(model)
            }
        }
        .navigationTitle("Моё")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if let model {
                if model.mode == .lists {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            AnixraHaptics.tabSwitch()
                            withAnimation(.snappy) {
                                isReorderingLists.toggle()
                            }
                        } label: {
                            if isReorderingLists {
                                Text("Готово")
                                    .fontWeight(.semibold)
                            } else {
                                Image(systemName: "arrow.up.arrow.down")
                            }
                        }
                        .accessibilityLabel(isReorderingLists ? "Завершить сортировку списков" : "Порядок списков")
                    }
                } else if model.mode == .history, !environment.library.latestHistoryByRelease.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsClearHistoryConfirm = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .accessibilityLabel("Очистить локальную историю")
                    }
                } else if model.mode == .collections, environment.session.isSignedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showsCreateCollection = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .accessibilityLabel("Создать коллекцию")
                    }
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarProfileButton()
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .alert(
            "Очистить локальную историю?",
            isPresented: $showsClearHistoryConfirm
        ) {
            Button("Очистить", role: .destructive) {
                AnixraHaptics.voteClear()
                withAnimation(.snappy) {
                    environment.library.clearHistory()
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Локальные отметки прогресса на этом устройстве будут удалены. Серверную историю можно удалять по одному релизу через меню карточки.")
        }
        .onChange(of: model?.mode) { _, newMode in
            if newMode != .lists && isReorderingLists {
                isReorderingLists = false
            }
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode)
                .environment(environment)
                .environment(environment.session)
        }
        .sheet(isPresented: $showsCreateCollection) {
            CreateCollectionSheet { created in
                model?.prependMyCollection(created)
            }
            .environment(environment)
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            Task { await model?.synchronize(environment) }
        }
        .onChange(of: environment.router.pendingBookmarksMode) { _, raw in
            guard let raw, let requested = BookmarksViewModel.Mode(rawValue: raw) else { return }
            model?.mode = requested
            environment.router.pendingBookmarksMode = nil
        }
        .task {
            if model == nil {
                let created = BookmarksViewModel()
                if let raw = environment.router.pendingBookmarksMode,
                   let requested = BookmarksViewModel.Mode(rawValue: raw) {
                    created.mode = requested
                    environment.router.pendingBookmarksMode = nil
                } else if let defaultMode = BookmarksViewModel.Mode(rawValue: environment.settings.bookmarksDefaultTab.rawValue) {
                    created.mode = defaultMode
                }
                model = created
                await created.synchronize(environment)
            } else if let raw = environment.router.pendingBookmarksMode,
                      let requested = BookmarksViewModel.Mode(rawValue: raw) {
                model?.mode = requested
                environment.router.pendingBookmarksMode = nil
            }
        }
        .task(id: historyQuery.trimmingCharacters(in: .whitespacesAndNewlines)) {
            let q = historyQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty, environment.session.isSignedIn else {
                remoteHistorySearch = []
                isSearchingHistory = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isSearchingHistory = true
            defer { isSearchingHistory = false }
            if let page = try? await environment.api.searchHistory(query: q, page: 0), !Task.isCancelled {
                remoteHistorySearch = page.content
            }
        }
        .task(id: collectionsQuery.trimmingCharacters(in: .whitespacesAndNewlines)) {
            let q = collectionsQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty, environment.session.isSignedIn else {
                remoteSavedCollectionSearch = []
                isSearchingCollections = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isSearchingCollections = true
            defer { isSearchingCollections = false }
            if let page = try? await environment.api.searchFavoriteCollections(query: q, page: 0), !Task.isCancelled {
                remoteSavedCollectionSearch = page.content
            }
        }
    }

    // MARK: - Floating Liquid Glass Top Bar

    private func selectMode(_ mode: BookmarksViewModel.Mode, model: BookmarksViewModel) {
        guard model.mode != mode else { return }
        AnixraHaptics.tabSwitch()
        withAnimation(.snappy(duration: 0.28)) {
            model.mode = mode
        }
    }

    private func floatingLiquidGlassTopBar(_ model: BookmarksViewModel) -> some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(BookmarksViewModel.Mode.allCases) { mode in
                    let isSelected = model.mode == mode
                    Button {
                        selectMode(mode, model: model)
                    } label: {
                        Text(mode.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? .primary : .secondary)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .contentShape(Capsule())
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.primary.opacity(0.13))
                                        .matchedGeometryEffect(id: "bookmarksGlassTab", in: glassTabNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .frame(maxWidth: 312)
            .glassEffect(.regular.interactive(), in: .capsule)
            .overlay(alignment: .bottom) {
                FestiveAttachedGarland(bulbCount: 8)
                    .offset(y: 12)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private func reorderListsView(_ model: BookmarksViewModel) -> some View {
        List {
                Section {
                    ForEach(environment.library.listSections) { section in
                        reorderRow(for: section, model: model)
                    }
                    .onMove { indices, newOffset in
                        environment.library.moveListSections(fromOffsets: indices, toOffset: newOffset)
                    }
                } header: {
                    Text("Перетащите строки, чтобы изменить порядок списков")
                } footer: {
                    if environment.library.listSections != LibraryListSection.defaultOrder {
                        Button("Восстановить порядок по умолчанию") {
                            withAnimation(.snappy) {
                                environment.library.resetListSectionsOrder()
                            }
                        }
                        .font(.footnote)
                        .padding(.top, 6)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(.active))
    }

    private func reorderRow(for section: LibraryListSection, model: BookmarksViewModel) -> some View {
        let count: Int = {
            if let status = section.bookmarkStatus {
                return environment.library.bookmarks.filter { $0.status == status }.count
            }
            return model.favoritesTotal
        }()
        let symbol = section.bookmarkStatus?.symbolName ?? "heart.fill"
        let tint: Color = section.bookmarkStatus?.tintColor ?? .pink

        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.18))
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                }

            Text(section.title)
                .font(.body.weight(.semibold))

            Spacer()

            if count > 0 {
                Text("\(count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func content(_ model: BookmarksViewModel) -> some View {
        switch model.mode {
        case .lists:
            listsContent(model)
        case .history:
            historyContent(model)
        case .collections:
            collectionsContent(model)
        }
    }

    private func listsContent(_ model: BookmarksViewModel) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(environment.library.listSections) { section in
                if let status = section.bookmarkStatus {
                    BookmarkCarouselSection(
                        status: status,
                        records: environment.library.bookmarks.filter { $0.status == status },
                        onMove: { release, target in
                            AnixraHaptics.bookmark()
                            Task {
                                do {
                                    try await environment.setBookmark(release, status: target)
                                } catch {
                                    environment.toast.error("Не удалось обновить список")
                                }
                            }
                        },
                        onRemove: { release in
                            AnixraHaptics.voteClear()
                            Task {
                                do {
                                    try await environment.setBookmark(release, status: nil)
                                } catch {
                                    environment.toast.error("Не удалось удалить из списка")
                                }
                            }
                        }
                    )
                } else {
                    favoritesSection(model)
                }
            }
        }
    }

    private func favoritesSection(_ model: BookmarksViewModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.pink.opacity(0.18))
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.pink)
                    }

                Text("Избранное")
                    .font(.title3.weight(.bold))

                if model.favoritesTotal > 0 {
                    Text("(\(model.favoritesTotal))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if environment.session.isSignedIn && !model.favoriteReleases.isEmpty {
                    NavigationLink(value: AppRoute.favoriteReleases) {
                        HStack(spacing: 3) {
                            Text("Все")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(.horizontal, 16)

            if !environment.session.isSignedIn {
                HStack(spacing: 10) {
                    Image(systemName: "heart")
                        .foregroundStyle(.secondary)
                    Text("Войдите, чтобы видеть избранные релизы")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Войти") { authMode = .password }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .anixraCardSurface(cornerRadius: 14)
                .padding(.horizontal, 16)
            } else if model.favoriteReleases.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "heart")
                        .foregroundStyle(.secondary)
                    Text("В избранном пока пусто")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .anixraCardSurface(cornerRadius: 14)
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(model.favoriteReleases.prefix(15)) { release in
                            ReleaseCard(release: release)
                                .frame(width: 128)
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
            }
        }
    }

    @ViewBuilder
    private func historyContent(_ model: BookmarksViewModel) -> some View {
        let localRecords = environment.library.latestHistoryByRelease
        let localIDs = Set(localRecords.map(\.release.id))
        let trimmed = historyQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if localRecords.isEmpty && model.remoteHistory.isEmpty && trimmed.isEmpty {
            ContentUnavailableView(
                "История пуста",
                systemImage: "clock.arrow.circlepath",
                description: Text("Начните просмотр, и серия появится здесь")
            )
            .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            let matchingLocal = trimmed.isEmpty ? localRecords : localRecords.filter {
                $0.release.title.localizedCaseInsensitiveContains(trimmed)
                    || $0.release.titleOriginal.localizedCaseInsensitiveContains(trimmed)
            }
            let matchingLocalIDs = Set(matchingLocal.map(\.release.id))
            let remoteOnly: [AnimeRelease] = {
                if trimmed.isEmpty {
                    return model.remoteHistory.filter { !localIDs.contains($0.id) }
                }
                var seen = matchingLocalIDs
                var combined: [AnimeRelease] = []
                for item in model.remoteHistory where (item.title.localizedCaseInsensitiveContains(trimmed) || item.titleOriginal.localizedCaseInsensitiveContains(trimmed)) && seen.insert(item.id).inserted {
                    combined.append(item)
                }
                for item in remoteHistorySearch where seen.insert(item.id).inserted {
                    combined.append(item)
                }
                return combined
            }()

            LazyVStack(spacing: 12) {
                AnixraInlineSearchField(text: $historyQuery, prompt: "Поиск по истории")

                if matchingLocal.isEmpty && remoteOnly.isEmpty {
                    if isSearchingHistory {
                        ProgressView("Поиск по истории…")
                            .padding(.vertical, 36)
                    } else {
                        ContentUnavailableView(
                            "Ничего не найдено",
                            systemImage: "magnifyingglass",
                            description: Text("По запросу «\(trimmed)» в истории пусто")
                        )
                        .frame(maxWidth: .infinity, minHeight: 200)
                    }
                } else {
                    ForEach(matchingLocal) { record in
                        localHistoryCard(record, model: model)
                    }
                    ForEach(remoteOnly) { release in
                        remoteHistoryCard(release, model: model)
                            .task {
                                if trimmed.isEmpty && release.id == remoteOnly.last?.id {
                                    await model.loadMoreHistory(environment)
                                }
                            }
                    }
                    if (trimmed.isEmpty && model.isLoadingMoreHistory) || isSearchingHistory {
                        ProgressView()
                            .padding(.vertical, 8)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func collectionsContent(_ model: BookmarksViewModel) -> some View {
        if !environment.session.isSignedIn {
            VStack(spacing: 14) {
                ContentUnavailableView(
                    "Коллекции аккаунта",
                    systemImage: "square.stack.3d.up",
                    description: Text("Войдите, чтобы открыть сохранённые и собственные подборки аниме")
                )
                HStack(spacing: 12) {
                    Button("Войти") { authMode = .password }
                        .buttonStyle(.borderedProminent)
                    Button("QR-код") { authMode = .password }
                        .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260)
            .padding(.horizontal, 16)
        } else {
            let trimmed = collectionsQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let visibleMy = trimmed.isEmpty ? model.myCollections : model.myCollections.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed)
                    || $0.details.localizedCaseInsensitiveContains(trimmed)
            }
            let visibleSaved: [ProfileCollection] = {
                if trimmed.isEmpty { return model.savedCollections }
                var seen: Set<Int> = []
                var combined: [ProfileCollection] = []
                for item in model.savedCollections where (item.title.localizedCaseInsensitiveContains(trimmed) || item.details.localizedCaseInsensitiveContains(trimmed)) && seen.insert(item.id).inserted {
                    combined.append(item)
                }
                for item in remoteSavedCollectionSearch where seen.insert(item.id).inserted {
                    combined.append(item)
                }
                return combined
            }()

            VStack(alignment: .leading, spacing: 18) {
                if !model.savedCollections.isEmpty || !model.myCollections.isEmpty || !trimmed.isEmpty {
                    AnixraInlineSearchField(text: $collectionsQuery, prompt: "Поиск по коллекциям")
                        .padding(.horizontal, 16)
                }

                if model.savedCollections.isEmpty && model.myCollections.isEmpty && trimmed.isEmpty {
                    ContentUnavailableView {
                        Label("Коллекций пока нет", systemImage: "square.stack.3d.up")
                    } description: {
                        Text("Создайте свою первую подборку по кнопке «+» сверху или сохраняйте интересные коллекции из раздела «Обзор».")
                    } actions: {
                        Button {
                            showsCreateCollection = true
                        } label: {
                            Label("Создать коллекцию", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                    .padding(.horizontal, 16)
                } else if visibleMy.isEmpty && visibleSaved.isEmpty {
                    if isSearchingCollections {
                        ProgressView("Поиск коллекций…")
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        ContentUnavailableView(
                            "Ничего не найдено",
                            systemImage: "square.stack.3d.up",
                            description: Text("По запросу «\(trimmed)» коллекции не найдены")
                        )
                        .frame(maxWidth: .infinity, minHeight: 200)
                        .padding(.horizontal, 16)
                    }
                } else {
                    if !visibleMy.isEmpty {
                        collectionGroup(title: "Мои коллекции", items: visibleMy, isPagedSaved: false, model: model)
                    }
                    if !visibleSaved.isEmpty {
                        collectionGroup(title: "Сохранённые коллекции", items: visibleSaved, isPagedSaved: trimmed.isEmpty, model: model)
                    }
                    if isSearchingCollections {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    private func collectionGroup(
        title: String,
        items: [ProfileCollection],
        isPagedSaved: Bool,
        model: BookmarksViewModel
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)

            LazyVStack(spacing: 10) {
                ForEach(items) { (collection: ProfileCollection) in
                    NavigationLink(value: AppRoute.collection(collection.id)) {
                        HStack(spacing: 12) {
                            PosterImage(url: collection.imageURL)
                                .frame(width: 62, height: 86)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(collection.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                if !collection.details.isEmpty {
                                    Text(collection.details)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Text("Тайтлов: \(collection.releaseCount) · В избранном: \(collection.favoritesCount)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .anixraCardSurface(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                    .task {
                        if isPagedSaved && collection.id == items.last?.id {
                            await model.loadMoreSavedCollections(environment)
                        }
                    }
                }
                if isPagedSaved && model.isLoadingMoreSavedCollections {
                    ProgressView().padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func localHistoryCard(_ record: WatchRecord, model: BookmarksViewModel) -> some View {
        let epTitle = formattedEpisodeTitle(name: record.episode.name, position: record.episode.position)
        let clockText: String? = record.duration > 0
            ? "\(AnixraFormatters.clock(record.position)) / \(AnixraFormatters.clock(record.duration))"
            : nil
        let watchedAgo = AnixraFormatters.relativeDate(unixSeconds: Int(record.updatedAt.timeIntervalSince1970))
        let status = environment.library.status(for: record.release.id)
            ?? record.release.profileListStatus.flatMap(BookmarkStatus.init(rawValue:))

        return HistoryReleaseCard(
            release: record.release,
            episodeSubtitle: epTitle,
            detailMeta: clockText,
            watchedAtText: watchedAgo,
            progress: record.progressFraction,
            isCompleted: record.isCompleted,
            bookmarkStatus: status,
            onPlay: {
                AnixraHaptics.watchStart()
                environment.playback.present(release: record.release, preferredEpisode: record.episode.position)
            },
            onOpenRelease: {
                environment.router.push(.release(record.release.id))
            },
            onHideFromHome: {
                AnixraHaptics.voteClear()
                environment.library.hideFromContinue(releaseID: record.release.id)
            },
            onDelete: {
                Task {
                    await model.removeFromHistory(releaseID: record.release.id, environment: environment)
                }
            }
        )
    }

    private func remoteHistoryCard(_ release: AnimeRelease, model: BookmarksViewModel) -> some View {
        let epName = release.lastViewEpisodeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let dubName = release.lastViewEpisodeTypeName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let episodeSubtitle: String = {
            if !epName.isEmpty && !dubName.isEmpty { return "\(epName) · \(dubName)" }
            if !epName.isEmpty { return epName }
            if let ep = release.lastViewEpisode {
                return formattedEpisodeTitle(name: ep.name, position: ep.position)
            }
            if !dubName.isEmpty { return dubName }
            return [release.year, release.category?.name].compactMap { $0 }.joined(separator: " · ")
        }()
        let watchedAgo = release.lastViewTimestamp > 0
            ? AnixraFormatters.relativeDate(unixSeconds: release.lastViewTimestamp)
            : "Недавно"
        let status = environment.library.status(for: release.id)
            ?? release.profileListStatus.flatMap(BookmarkStatus.init(rawValue:))

        return HistoryReleaseCard(
            release: release,
            episodeSubtitle: episodeSubtitle.isEmpty ? "Из истории аккаунта" : episodeSubtitle,
            detailMeta: nil,
            watchedAtText: watchedAgo,
            progress: nil,
            isCompleted: false,
            bookmarkStatus: status,
            onPlay: {
                AnixraHaptics.watchStart()
                environment.playback.present(release: release, preferredEpisode: release.lastViewEpisode?.position)
            },
            onOpenRelease: {
                environment.router.push(.release(release.id))
            },
            onHideFromHome: nil,
            onDelete: {
                Task {
                    await model.removeFromHistory(releaseID: release.id, environment: environment)
                }
            }
        )
    }

    private func formattedEpisodeTitle(name: String, position: Int) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "\(position) серия" }
        return trimmed
    }
}

// MARK: - Rich Continue Watching / History Card

private struct HistoryReleaseCard: View {
    let release: AnimeRelease
    let episodeSubtitle: String
    let detailMeta: String?
    let watchedAtText: String
    let progress: Double?
    let isCompleted: Bool
    let bookmarkStatus: BookmarkStatus?
    let onPlay: () -> Void
    let onOpenRelease: () -> Void
    let onHideFromHome: (() -> Void)?
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onPlay) {
                ZStack {
                    PosterImage(url: release.imageURL)
                        .frame(width: 80, height: 114)
                    Color.black.opacity(0.24)
                    Circle()
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .frame(width: 36, height: 36)
                        .overlay {
                            Image(systemName: "play.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                        .overlay {
                            Circle()
                                .stroke(.white.opacity(0.25), lineWidth: 0.75)
                        }
                }
                .frame(width: 80, height: 114)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Продолжить просмотр \(release.title)")

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Menu {
                        Button { onPlay() } label: {
                            Label("Продолжить просмотр", systemImage: "play.fill")
                        }
                        Button { onOpenRelease() } label: {
                            Label("Открыть релиз", systemImage: "info.circle")
                        }
                        if let onHideFromHome {
                            Button { onHideFromHome() } label: {
                                Label("Скрыть с Главной", systemImage: "eye.slash")
                            }
                        }
                        Divider()
                        Button(role: .destructive) { onDelete() } label: {
                            Label("Удалить из истории", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Действия с записью истории")
                }

                Text(episodeSubtitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let progress, progress > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.2))
                            .frame(height: 4)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(isCompleted ? Color.green : Color.accentColor)
                                    .scaleEffect(x: max(0.04, min(1, progress)), y: 1, anchor: .leading)
                            }
                        if let detailMeta {
                            Text(isCompleted ? "Просмотрено · \(detailMeta)" : detailMeta)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                } else if let detailMeta {
                    Text(detailMeta)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 2)

                HStack(spacing: 8) {
                    if let bookmarkStatus {
                        Text(bookmarkStatus.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(bookmarkStatus.tintColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(bookmarkStatus.tintColor.opacity(0.14), in: Capsule())
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(watchedAtText)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(minHeight: 114)
        }
        .padding(11)
        .anixraCardSurface(cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture { onPlay() }
        .contextMenu {
            Button { onPlay() } label: {
                Label("Продолжить просмотр", systemImage: "play.fill")
            }
            Button { onOpenRelease() } label: {
                Label("Открыть релиз", systemImage: "info.circle")
            }
            if let onHideFromHome {
                Button { onHideFromHome() } label: {
                    Label("Скрыть с Главной", systemImage: "eye.slash")
                }
            }
            Divider()
            Button(role: .destructive) { onDelete() } label: {
                Label("Удалить из истории", systemImage: "trash")
            }
        }
    }
}

// MARK: - UserCollectionsV2-style Section

private struct BookmarkCarouselSection: View {
    let status: BookmarkStatus
    let records: [BookmarkRecord]
    var onHorizontalScrollActive: ((Bool) -> Void)? = nil
    let onMove: (AnimeRelease, BookmarkStatus) -> Void
    let onRemove: (AnimeRelease) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(status.tintColor.opacity(0.18))
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: status.symbolName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(status.tintColor)
                    }

                Text(status.title)
                    .font(.title3.weight(.bold))

                if !records.isEmpty {
                    Text("(\(records.count))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if !records.isEmpty {
                    NavigationLink(value: AppRoute.bookmarkList(status)) {
                        HStack(spacing: 3) {
                            Text("Все")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(.horizontal, 16)

            if records.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: status.symbolName)
                        .foregroundStyle(.secondary)
                    Text("Список «\(status.title)» пока пуст")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
                .anixraCardSurface(cornerRadius: 14)
                .padding(.horizontal, 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(records.prefix(15)) { record in
                            ReleaseCard(release: record.release)
                                .frame(width: 128)
                                .contextMenu {
                                    statusMenu(for: record.release)
                                }
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .onScrollPhaseChange { _, newPhase in
                    onHorizontalScrollActive?(newPhase != .idle)
                }
            }
        }
    }

    @ViewBuilder
    private func statusMenu(for release: AnimeRelease) -> some View {
        ForEach(BookmarkStatus.allCases) { target in
            if target != status {
                Button {
                    onMove(release, target)
                } label: {
                    Label("В «\(target.title)»", systemImage: target.symbolName)
                }
            }
        }
        Divider()
        Button(role: .destructive) {
            onRemove(release)
        } label: {
            Label("Убрать из списка", systemImage: "trash")
        }
    }
}

// MARK: - Drilldown List Views

struct BookmarkListDetailView: View {
    enum SortOption: String, CaseIterable, Identifiable {
        case recent, title, rating, year
        var id: String { rawValue }
        var label: String {
            switch self {
            case .recent: "По дате добавления"
            case .title: "По названию"
            case .rating: "По рейтингу"
            case .year: "По году"
            }
        }
    }

    let status: BookmarkStatus
    @Environment(AppEnvironment.self) private var environment
    @State private var query = ""
    @State private var sortOption: SortOption = .recent
    @State private var isCompactList = false
    @State private var hideAnnounced = false
    @State private var serverSearchResults: [AnimeRelease] = []
    @State private var isSearchingServer = false
    @State private var isPickingRandom = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredReleases: [AnimeRelease] {
        var items = filteredRecords.map(\.release)
        if !trimmedQuery.isEmpty && !serverSearchResults.isEmpty {
            var seen = Set(items.map(\.id))
            for remote in serverSearchResults where seen.insert(remote.id).inserted {
                if hideAnnounced && remote.statusId == 3 { continue }
                items.append(remote)
            }
        }
        return items
    }

    private var filteredRecords: [BookmarkRecord] {
        var items = environment.library.bookmarks.filter { $0.status == status }
        if hideAnnounced {
            items = items.filter { $0.release.statusId != 3 }
        }
        let trimmed = trimmedQuery
        if !trimmed.isEmpty {
            items = items.filter {
                $0.release.title.localizedCaseInsensitiveContains(trimmed)
                    || $0.release.titleOriginal.localizedCaseInsensitiveContains(trimmed)
            }
        }
        switch sortOption {
        case .recent:
            items.sort { $0.updatedAt > $1.updatedAt }
        case .title:
            items.sort { $0.release.title.localizedCompare($1.release.title) == .orderedAscending }
        case .rating:
            items.sort { $0.release.grade > $1.release.grade }
        case .year:
            items.sort { ($0.release.year ?? "") > ($1.release.year ?? "") }
        }
        return items
    }

    var body: some View {
        ScrollView {
            AnixraInlineSearchField(text: $query, prompt: "Поиск в списке")
                .padding(.horizontal, 16)
                .padding(.top, 8)
            let items = filteredReleases
            if items.isEmpty {
                if isSearchingServer {
                    ProgressView("Поиск по списку…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    ContentUnavailableView(
                        trimmedQuery.isEmpty ? "Список пуст" : "Ничего не найдено",
                        systemImage: status.symbolName,
                        description: Text(trimmedQuery.isEmpty ? "Добавьте релизы со страницы аниме" : "Измените запрос или фильтры")
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                }
            } else if isCompactList {
                LazyVStack(spacing: 10) {
                    ForEach(items) { release in
                        compactRow(release)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } else {
                ReleaseGrid(releases: items)
                    .padding(.vertical, 12)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(status.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await openRandomRelease() }
                } label: {
                    if isPickingRandom {
                        ProgressView()
                    } else {
                        Image(systemName: "dice.fill")
                    }
                }
                .disabled(isPickingRandom || (filteredReleases.isEmpty && !environment.session.isSignedIn))
                .accessibilityLabel("Случайный релиз из списка")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: $sortOption) {
                        ForEach(SortOption.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                    Toggle("Скрыть анонсы", isOn: $hideAnnounced)
                    Divider()
                    Button {
                        isCompactList.toggle()
                    } label: {
                        Label(
                            isCompactList ? "Вид: Сетка" : "Вид: Список",
                            systemImage: isCompactList ? "square.grid.2x2" : "list.bullet"
                        )
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle")
                }
                .accessibilityLabel("Сортировка и вид")
            }
        }
        .task(id: trimmedQuery) {
            let q = trimmedQuery
            guard !q.isEmpty, environment.session.isSignedIn else {
                serverSearchResults = []
                isSearchingServer = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isSearchingServer = true
            defer { isSearchingServer = false }
            if let page = try? await environment.api.searchProfileList(status: status.rawValue, query: q, page: 0), !Task.isCancelled {
                serverSearchResults = page.content
            }
        }
    }

    private func openRandomRelease() async {
        guard !isPickingRandom else { return }
        AnixraHaptics.dockRandomRoll()
        if environment.session.isSignedIn, let profileID = environment.session.profile?.id {
            isPickingRandom = true
            defer { isPickingRandom = false }
            if let pick = try? await environment.api.randomProfileListRelease(profileId: profileID, status: status.rawValue) {
                environment.router.push(.release(pick.id))
                return
            }
        }
        if let fallback = filteredReleases.randomElement() {
            environment.router.push(.release(fallback.id))
        } else {
            environment.toast.show("В списке пока нет тайтлов", style: .info)
        }
    }

    private func compactRow(_ release: AnimeRelease) -> some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            HStack(spacing: 12) {
                PosterImage(url: release.imageURL)
                    .frame(width: 58, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        if release.grade > 0 {
                            Label(
                                release.grade.formatted(.number.precision(.fractionLength(1))),
                                systemImage: "star.fill"
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.yellow)
                        }
                        Text([release.year, release.category?.name].compactMap { $0 }.joined(separator: " • "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }
}

struct FavoriteReleasesDetailView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var releases: [AnimeRelease] = []
    @State private var query = ""
    @State private var searchResults: [AnimeRelease] = []
    @State private var isSearching = false
    @State private var isPickingRandom = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasMore = false
    @State private var page = 0
    @State private var sort: Int = 0
    @State private var hideAnnounced = false
    @State private var errorMessage: String?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            AnixraInlineSearchField(text: $query, prompt: "Поиск в избранном")
                .padding(.horizontal, 16)
                .padding(.top, 8)

            if !trimmedQuery.isEmpty {
                if isSearching && searchResults.isEmpty {
                    ProgressView("Поиск в избранном…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                } else if searchResults.isEmpty {
                    ContentUnavailableView(
                        "Ничего не найдено",
                        systemImage: "magnifyingglass",
                        description: Text("По запросу «\(trimmedQuery)» в избранном пусто")
                    )
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else {
                    ReleaseGrid(releases: searchResults)
                        .padding(.vertical, 12)
                }
            } else if isLoading && releases.isEmpty {
                ProgressView("Загрузка избранного…")
                    .frame(maxWidth: .infinity, minHeight: 280)
            } else if let errorMessage, releases.isEmpty {
                ErrorRetryView(message: errorMessage) { Task { await load(refresh: true) } }
            } else if releases.isEmpty {
                ContentUnavailableView(
                    "В избранном пусто",
                    systemImage: "heart",
                    description: Text("Отмечайте понравившиеся релизы сердечком")
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else {
                LazyVStack(spacing: 14) {
                    ReleaseGrid(releases: releases)
                    if hasMore {
                        ProgressView()
                            .padding(.vertical, 10)
                            .task { await loadMore() }
                    }
                }
                .padding(.vertical, 12)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Избранное")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await openRandomFavorite() }
                } label: {
                    if isPickingRandom {
                        ProgressView()
                    } else {
                        Image(systemName: "dice.fill")
                    }
                }
                .disabled(isPickingRandom || !environment.session.isSignedIn)
                .accessibilityLabel("Случайный релиз из избранного")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: $sort) {
                        Text("По умолчанию").tag(0)
                        Text("По алфавиту").tag(1)
                        Text("По дате добавления").tag(2)
                    }
                    Toggle("Скрыть анонсы", isOn: $hideAnnounced)
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Фильтр избранного")
            }
        }
        .refreshable { await load(refresh: true) }
        .onChange(of: sort) { _, _ in Task { await load(refresh: true) } }
        .onChange(of: hideAnnounced) { _, _ in Task { await load(refresh: true) } }
        .task(id: trimmedQuery) {
            let q = trimmedQuery
            guard !q.isEmpty, environment.session.isSignedIn else {
                searchResults = []
                isSearching = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isSearching = true
            defer { isSearching = false }
            if let page = try? await environment.api.searchFavorites(query: q, page: 0), !Task.isCancelled {
                searchResults = page.content
            }
        }
        .task {
            if releases.isEmpty { await load(refresh: true) }
        }
    }

    private func openRandomFavorite() async {
        guard !isPickingRandom else { return }
        AnixraHaptics.dockRandomRoll()
        isPickingRandom = true
        defer { isPickingRandom = false }
        if let pick = try? await environment.api.randomFavoriteRelease() {
            environment.router.push(.release(pick.id))
        } else if let fallback = releases.randomElement() {
            environment.router.push(.release(fallback.id))
        } else {
            environment.toast.show("В избранном пока нет тайтлов", style: .info)
        }
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await environment.api.favoriteReleases(
                page: 0,
                sort: sort == 0 ? nil : sort,
                filterAnnounce: hideAnnounced ? 1 : nil
            )
            releases = result.content
            page = 1
            hasMore = !result.content.isEmpty && (result.totalCount == 0 || result.content.count < result.totalCount)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await environment.api.favoriteReleases(
                page: page,
                sort: sort == 0 ? nil : sort,
                filterAnnounce: hideAnnounced ? 1 : nil
            )
            let existing = Set(releases.map(\.id))
            let fresh = result.content.filter { !existing.contains($0.id) }
            releases.append(contentsOf: fresh)
            page += 1
            hasMore = !fresh.isEmpty && (result.totalCount == 0 || releases.count < result.totalCount)
        } catch {
            // Keep existing items visible.
        }
    }
}

extension BookmarkStatus {
    var symbolName: String {
        switch self {
        case .watching: "play.circle.fill"
        case .planned: "bookmark.fill"
        case .completed: "checkmark.circle.fill"
        case .postponed: "pause.circle.fill"
        case .dropped: "xmark.circle.fill"
        }
    }

    var tintColor: Color {
        switch self {
        case .watching: .indigo
        case .planned: .orange
        case .completed: .green
        case .postponed: .blue
        case .dropped: .secondary
        }
    }
}
