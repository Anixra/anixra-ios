import SwiftUI
import UIKit

@Observable
@MainActor
final class SearchViewModel {
    static let catalogPageSize = 25
    static let searchPageSize = 20
    private static let requestTimeout: Double = 30

    var query = ""
    var filter = FilterRequest()
    private(set) var releases: [AnimeRelease] = []
    private(set) var dubbers: [Dubber] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var dubbersLoading = false
    var errorMessage: String?
    var loadMoreError: String?
    var dubbersError: String?

    private let api: AnixartAPIClient
    private var page = 0
    private var hasMore = false
    private var generation = 0

    init(api: AnixartAPIClient) { self.api = api }

    var activeFilterCount: Int {
        [filter.statusId, filter.categoryId, filter.startYear, filter.endYear, filter.season].compactMap { $0 }.count
        + filter.genres.count + filter.types.count + (filter.sort == 0 ? 0 : 1)
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func loadDirectory() async {
        guard !dubbersLoading, dubbers.isEmpty else { return }
        dubbersLoading = true
        dubbersError = nil
        defer { dubbersLoading = false }
        let api = self.api
        do {
            dubbers = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.dubberDirectory()
            }
        } catch {
            dubbersError = descriptiveMessage(for: error)
        }
    }

    /// Loads the first page. Every older request is invalidated so a slow
    /// response for a previous query can never overwrite the current one.
    /// A running request is not treated as a reason to skip: typing cancels the
    /// previous task and the newest query must still be searched.
    func search() async {
        generation += 1
        let currentGeneration = generation
        isLoading = true
        errorMessage = nil
        loadMoreError = nil
        releases = []
        page = 0
        hasMore = false
        defer {
            if generation == currentGeneration { isLoading = false }
        }

        let api = self.api
        let filter = self.filter
        do {
            if trimmedQuery.isEmpty {
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.filter(filter, page: 0)
                }
                guard generation == currentGeneration else { return }
                releases = HomeViewModel.unique(result.content)
                page = 1
                hasMore = HomeViewModel.hasMore(
                    received: result.content.count,
                    added: releases.count,
                    nextPage: 1,
                    totalPageCount: result.totalPageCount,
                    totalCount: result.totalCount
                )
            } else {
                let query = trimmedQuery
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.search(query, page: 0)
                }
                guard generation == currentGeneration else { return }
                releases = HomeViewModel.unique(result.releases)
                page = 1
                hasMore = result.releases.count >= Self.searchPageSize
            }
            AnixraLog.catalog.debug("search query_empty=\(self.trimmedQuery.isEmpty, privacy: .public) count=\(self.releases.count, privacy: .public) has_more=\(self.hasMore, privacy: .public)")
        } catch {
            guard generation == currentGeneration else { return }
            if error is CancellationError || Task.isCancelled { return }
            errorMessage = descriptiveMessage(for: error)
            AnixraLog.catalog.error("search failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func loadMore() async {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        let currentGeneration = generation
        let nextPage = page
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }

        let api = self.api
        let filter = self.filter
        do {
            if trimmedQuery.isEmpty {
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.filter(filter, page: nextPage)
                }
                guard generation == currentGeneration else { return }
                let existing = Set(releases.map(\.id))
                let fresh = result.content.filter { !existing.contains($0.id) }
                releases.append(contentsOf: fresh)
                page = nextPage + 1
                hasMore = HomeViewModel.hasMore(
                    received: result.content.count,
                    added: fresh.count,
                    nextPage: page,
                    totalPageCount: result.totalPageCount,
                    totalCount: result.totalCount
                )
            } else {
                let query = trimmedQuery
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.search(query, page: nextPage)
                }
                guard generation == currentGeneration else { return }
                let existing = Set(releases.map(\.id))
                let fresh = result.releases.filter { !existing.contains($0.id) }
                releases.append(contentsOf: fresh)
                page = nextPage + 1
                hasMore = result.releases.count >= Self.searchPageSize && !fresh.isEmpty
            }
        } catch {
            guard generation == currentGeneration else { return }
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }
}

struct SearchView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: SearchViewModel?
    @State private var showFilters = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 18) {
                if let model {
                    content(model)
                } else {
                    ProgressView("Загрузка каталога…")
                        .frame(maxWidth: .infinity, minHeight: 240)
                }
            }
            .padding(.bottom, 20)
        }
        .navigationTitle("Поиск")
        // Match Home: the title sits in the toolbar (iOS 26 inline-large)
        // instead of the tall large-title band. The trailing filter button and
        // the system search field keep their native Liquid Glass styling.
        .toolbarTitleDisplayMode(.inlineLarge)
        .searchable(text: queryBinding, prompt: "Название аниме")
        .onSubmit(of: .search) { Task { await model?.search() } }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showFilters = true
                } label: {
                    Image(systemName: model?.activeFilterCount ?? 0 > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("Фильтры")
            }
        }
        .sheet(isPresented: $showFilters) {
            if let model {
                FiltersView(model: model) {
                    showFilters = false
                    Task { await model.search() }
                }
            }
        }
        .task(id: model?.query) {
            guard let model else {
                self.model = SearchViewModel(api: environment.api)
                return
            }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await model.search()
        }
    }

    @ViewBuilder
    private func content(_ model: SearchViewModel) -> some View {
        if model.isLoading, model.releases.isEmpty {
            ProgressView("Поиск…")
                .frame(maxWidth: .infinity, minHeight: 240)
        } else if let message = model.errorMessage, model.releases.isEmpty {
            ErrorRetryView(message: message) { Task { await model.search() } }
        } else if !model.isLoading, model.releases.isEmpty {
            ContentUnavailableView(
                "Ничего не найдено",
                systemImage: "magnifyingglass",
                description: Text("Измените запрос или фильтры")
            )
            .frame(maxWidth: .infinity, minHeight: 260)
        } else {
            ReleaseGrid(releases: model.releases)
            if model.isLoadingMore {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else if let message = model.loadMoreError {
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Повторить") { Task { await model.loadMore() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else {
                Color.clear
                    .frame(height: 1)
                    .onAppear { Task { await model.loadMore() } }
            }
        }
    }

    private var queryBinding: Binding<String> {
        Binding(
            get: { model?.query ?? "" },
            set: { newValue in
                if model == nil { model = SearchViewModel(api: environment.api) }
                model?.query = newValue
            }
        )
    }
}

private struct FiltersView: View {
    @Bindable var model: SearchViewModel
    let apply: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Основное") {
                    Picker("Статус", selection: $model.filter.statusId) {
                        Text("Любой").tag(Int?.none)
                        Text("Завершён").tag(Int?.some(1))
                        Text("Онгоинг").tag(Int?.some(2))
                        Text("Анонс").tag(Int?.some(3))
                    }
                    Picker("Категория", selection: $model.filter.categoryId) {
                        Text("Любая").tag(Int?.none)
                        Text("Сериал").tag(Int?.some(1))
                        Text("Фильм").tag(Int?.some(2))
                        Text("OVA").tag(Int?.some(3))
                        Text("Дорама").tag(Int?.some(4))
                    }
                    Picker("Сортировка", selection: $model.filter.sort) {
                        Text("По обновлению").tag(0)
                        Text("По рейтингу").tag(1)
                        Text("По году").tag(2)
                        Text("По популярности").tag(3)
                    }
                    TextField("Год от", text: startYearText)
                        .keyboardType(.numberPad)
                    TextField("Год до", text: endYearText)
                        .keyboardType(.numberPad)
                    Picker("Сезон", selection: $model.filter.season) {
                        Text("Любой").tag(Int?.none)
                        Text("Зима").tag(Int?.some(1))
                        Text("Весна").tag(Int?.some(2))
                        Text("Лето").tag(Int?.some(3))
                        Text("Осень").tag(Int?.some(4))
                    }
                }

                Section {
                    Toggle("Исключить выбранные жанры", isOn: $model.filter.isGenresExcludeModeEnabled)
                    GenreSelector(selected: $model.filter.genres)
                } header: {
                    Text("Жанры")
                }

                Section("Озвучки") {
                    if model.dubbersLoading {
                        HStack { ProgressView(); Text("Загрузка…").foregroundStyle(.secondary) }
                    } else if let error = model.dubbersError, model.dubbers.isEmpty {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Повторить") { Task { await model.loadDirectory() } }
                    } else if model.dubbers.isEmpty {
                        Text("Справочник озвучек пуст").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(model.dubbers) { dubber in
                            Toggle(dubber.name, isOn: Binding(
                                get: { model.filter.types.contains(dubber.id) },
                                set: { selected in
                                    if selected {
                                        model.filter.types.append(dubber.id)
                                    } else {
                                        model.filter.types.removeAll { $0 == dubber.id }
                                    }
                                    model.filter.types = Array(Set(model.filter.types)).sorted()
                                }
                            ))
                        }
                    }
                }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") {
                        model.filter = FilterRequest()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить", action: apply)
                }
            }
            .task { await model.loadDirectory() }
        }
        .presentationDetents([.large])
    }

    private var startYearText: Binding<String> {
        Binding(
            get: { model.filter.startYear.map(String.init) ?? "" },
            set: { model.filter.startYear = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var endYearText: Binding<String> {
        Binding(
            get: { model.filter.endYear.map(String.init) ?? "" },
            set: { model.filter.endYear = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }
}

private struct GenreSelector: View {
    @Binding var selected: [String]
    private let genres = "авангард,гурман,драма,комедия,повседневность,приключения,романтика,сверхъестественное,спорт,тайна,триллер,ужасы,фантастика,фэнтези,экшен,эротика,этти,детское,дзёсей,сэйнэн,сёдзё,сёдзё-ай,сёнен,сёнен-ай,CGDCT,антропоморфизм,боевые искусства,вампиры,взрослые персонажи,видеоигры,военное,выживание,гарем,гонки,городское фэнтези,гэг-юмор,детектив,жестокость,забота о детях,злодейка,игра с высокими ставками,идолы (жен.),идолы (муж.),изобразительное искусство,исполнительское искусство,исторический,исэкай,иясикэй,командный спорт,космос,кроссдрессинг,культура отаку,любовный многоугольник,магическая смена пола,махо-сёдзё,медицина,меха,мифология,музыка,образовательное,организованная преступность,пародия,питомцы,психологическое,путешествие во времени,работа,реверс-гарем,романтический подтекст,самураи,спортивные единоборства,стратегические игры,супер сила,удостоено наград,хулиганы,школа,шоу-бизнес".components(separatedBy: ",")

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 125))], spacing: 8) {
            ForEach(genres, id: \.self) { genre in
                Button {
                    if selected.contains(genre) {
                        selected.removeAll { $0 == genre }
                    } else {
                        selected.append(genre)
                    }
                } label: {
                    Text(genre)
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(selected.contains(genre) ? Color.indigo : Color(uiColor: .secondarySystemFill))
                        .foregroundStyle(selected.contains(genre) ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
