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
}

struct BookmarksView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: BookmarksViewModel?
    @State private var authMode: AuthMode?
    @State private var showsCreateCollection = false
    @State private var isReorderingLists = false

    var body: some View {
        Group {
            if let model, model.mode == .lists, isReorderingLists {
                reorderListsView(model)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        if let model {
                            modePicker(model)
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
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .refreshable { await model?.synchronize(environment) }
            }
        }
        .navigationTitle("Моё")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if let model {
                if model.mode == .lists {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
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
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.profile(nil)) {
                    ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                }
                .accessibilityLabel("Профиль")
            }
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
                }
                model = created
                await created.synchronize(environment)
            } else if let raw = environment.router.pendingBookmarksMode,
                      let requested = BookmarksViewModel.Mode(rawValue: raw) {
                model?.mode = requested
                environment.router.pendingBookmarksMode = nil
            }
        }
    }

    private func modePicker(_ model: BookmarksViewModel) -> some View {
        Picker("Режим", selection: Binding(
            get: { model.mode },
            set: {
                if model.mode != $0 {
                    AnixraHaptics.tabSwitch()
                }
                model.mode = $0
            }
        )) {
            ForEach(BookmarksViewModel.Mode.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
    }

    private func reorderListsView(_ model: BookmarksViewModel) -> some View {
        VStack(spacing: 8) {
            modePicker(model)
                .padding(.top, 4)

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
                            Task { try? await environment.setBookmark(release, status: target) }
                        },
                        onRemove: { release in
                            Task { try? await environment.setBookmark(release, status: nil) }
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
        let remoteOnly = model.remoteHistory.filter { !localIDs.contains($0.id) }

        if localRecords.isEmpty && remoteOnly.isEmpty {
            ContentUnavailableView(
                "История пуста",
                systemImage: "clock.arrow.circlepath",
                description: Text("Начните просмотр, и серия появится здесь")
            )
            .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(localRecords) { record in
                    localHistoryRow(record)
                }
                ForEach(remoteOnly) { release in
                    remoteHistoryRow(release)
                        .task {
                            if release.id == remoteOnly.last?.id {
                                await model.loadMoreHistory(environment)
                            }
                        }
                }
                if model.isLoadingMoreHistory {
                    ProgressView()
                        .padding(.vertical, 8)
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
                    Button("QR-код") { authMode = .qr }
                        .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 260)
            .padding(.horizontal, 16)
        } else {
            VStack(alignment: .leading, spacing: 18) {
                if model.savedCollections.isEmpty && model.myCollections.isEmpty {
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
                } else {
                    if !model.myCollections.isEmpty {
                        collectionGroup(title: "Мои коллекции", items: model.myCollections, isPagedSaved: false, model: model)
                    }
                    if !model.savedCollections.isEmpty {
                        collectionGroup(title: "Сохранённые коллекции", items: model.savedCollections, isPagedSaved: true, model: model)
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

    private func localHistoryRow(_ record: WatchRecord) -> some View {
        NavigationLink(value: AppRoute.release(record.release.id)) {
            HStack(spacing: 12) {
                PosterImage(url: record.release.imageURL)
                    .frame(width: 72, height: 102)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(record.release.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(record.episode.name.isEmpty ? "Серия \(record.episode.position)" : record.episode.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(record.duration > 0
                         ? "Серия \(record.episode.position) · \(AnixraFormatters.clock(record.position)) / \(AnixraFormatters.clock(record.duration))"
                         : "Серия \(record.episode.position)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }

    private func remoteHistoryRow(_ release: AnimeRelease) -> some View {
        NavigationLink(value: AppRoute.release(release.id)) {
            HStack(spacing: 12) {
                PosterImage(url: release.imageURL)
                    .frame(width: 72, height: 102)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(release.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text([release.year, release.category?.name].compactMap { $0 }.joined(separator: " • "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("Из истории аккаунта")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(10)
            .anixraCardSurface(cornerRadius: 18)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - UserCollectionsV2-style Section

private struct BookmarkCarouselSection: View {
    let status: BookmarkStatus
    let records: [BookmarkRecord]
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

    private var filteredRecords: [BookmarkRecord] {
        var items = environment.library.bookmarks.filter { $0.status == status }
        if hideAnnounced {
            items = items.filter { $0.release.statusId != 3 }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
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
            let items = filteredRecords
            if items.isEmpty {
                ContentUnavailableView(
                    query.isEmpty ? "Список пуст" : "Ничего не найдено",
                    systemImage: status.symbolName,
                    description: Text(query.isEmpty ? "Добавьте релизы со страницы аниме" : "Измените запрос или фильтры")
                )
                .frame(maxWidth: .infinity, minHeight: 280)
            } else if isCompactList {
                LazyVStack(spacing: 10) {
                    ForEach(items) { record in
                        compactRow(record.release)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            } else {
                ReleaseGrid(releases: items.map(\.release))
                    .padding(.vertical, 12)
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(status.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .searchable(text: $query, prompt: "Поиск в списке")
        .toolbar {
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
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasMore = false
    @State private var page = 0
    @State private var sort: Int = 0
    @State private var hideAnnounced = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            if isLoading && releases.isEmpty {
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
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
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
        .task {
            if releases.isEmpty { await load(refresh: true) }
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

private extension BookmarkStatus {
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
