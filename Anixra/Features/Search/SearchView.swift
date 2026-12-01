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

struct SearchOverlay: View {
    let api: AnixartAPIClient
    let onClose: () -> Void

    @State private var model: SearchViewModel?
    @State private var showFilters = false
    @FocusState private var isFocused: Bool

    init(api: AnixartAPIClient, onClose: @escaping () -> Void) {
        self.api = api
        self.onClose = onClose
    }

    var body: some View {
        ZStack(alignment: .top) {
            // The glass hover: the Home feed stays visible, blurred behind an
            // ultra-thin material, so search is one tap away without a tab.
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
                .contentShape(Rectangle())

            VStack(spacing: 0) {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 10)

                ScrollView {
                    LazyVStack(spacing: 18) {
                        if let model {
                            results(model)
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 200)
                        }
                    }
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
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
        .task {
            if model == nil { model = SearchViewModel(api: api) }
            isFocused = true
            // CI aid: open the filters sheet straight away for a screenshot.
            if ProcessInfo.processInfo.environment["ANIXRA_OPEN_FILTERS"] == "1" {
                try? await Task.sleep(for: .milliseconds(600))
                showFilters = true
            }
        }
        .task(id: model?.query) {
            guard let model else { return }
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await model.search()
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Поиск аниме", text: queryBinding)
                    .focused($isFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { Task { await model?.search() } }
                if model?.query.isEmpty == false {
                    Button {
                        model?.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())

            Button {
                showFilters = true
            } label: {
                Image(systemName: (model?.activeFilterCount ?? 0) > 0
                      ? "line.3.horizontal.decrease.circle.fill"
                      : "line.3.horizontal.decrease.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Фильтры")

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть")
        }
    }

    @ViewBuilder
    private func results(_ model: SearchViewModel) -> some View {
        if model.isLoading, model.releases.isEmpty {
            ProgressView("Поиск")
                .frame(maxWidth: .infinity, minHeight: 240)
                .padding(.horizontal, 16)
        } else if let message = model.errorMessage, model.releases.isEmpty {
            ErrorRetryView(message: message) { Task { await model.search() } }
                .padding(.horizontal, 16)
        } else if !model.isLoading, model.releases.isEmpty {
            ContentUnavailableView(
                "Ничего не найдено",
                systemImage: "magnifyingglass",
                description: Text("Попробуйте изменить фильтры")
            )
            .frame(maxWidth: .infinity, minHeight: 260)
            .padding(.horizontal, 16)
        } else {
            ReleaseGrid(releases: model.releases)
            if model.isLoadingMore {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Загрузка ещё").font(.footnote).foregroundStyle(.secondary)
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
                if model == nil { model = SearchViewModel(api: api) }
                model?.query = newValue
            }
        )
    }
}

// MARK: - Filters

/// Reorganized from one long scroll of every control into compact blocks:
/// the essentials are always visible, and the heavy lists (years, the ~90
/// genres, the dubber directory) live in collapsible disclosures so the sheet
/// no longer overflows.
private struct FiltersView: View {
    @Bindable var model: SearchViewModel
    let apply: () -> Void
    @State private var showYears = false
    @State private var showGenres = false
    @State private var showDubbers = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    basicsCard
                    yearsCard
                    genresCard
                    dubbersCard
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") { model.filter = FilterRequest() }
                        .disabled(model.activeFilterCount == 0)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить", action: apply)
                }
            }
            .task { await model.loadDirectory() }
        }
        .presentationDetents([.large])
    }

    private var basicsCard: some View {
        FilterCard(title: "Основное") {
            VStack(spacing: 12) {
                Picker("Статус", selection: $model.filter.statusId) {
                    Text("Любой").tag(Int?.none)
                    Text("Выходит").tag(Int?.some(1))
                    Text("Завершён").tag(Int?.some(2))
                    Text("Анонс").tag(Int?.some(3))
                }
                Picker("Тип", selection: $model.filter.categoryId) {
                    Text("Любой").tag(Int?.none)
                    Text("Сериал").tag(Int?.some(1))
                    Text("Фильм").tag(Int?.some(2))
                    Text("OVA").tag(Int?.some(3))
                    Text("Спешл").tag(Int?.some(4))
                }
                Picker("Сортировка", selection: $model.filter.sort) {
                    Text("По популярности").tag(0)
                    Text("По дате").tag(1)
                    Text("По оценке").tag(2)
                    Text("По алфавиту").tag(3)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var yearsCard: some View {
        FilterDisclosureCard(
            title: "Годы и сезон",
            summary: yearSummary,
            isExpanded: $showYears
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    TextField("Год от", text: startYearText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                    TextField("Год до", text: endYearText)
                        .keyboardType(.numberPad)
                        .textFieldStyle(.roundedBorder)
                }
                Picker("Сезон", selection: $model.filter.season) {
                    Text("Любой").tag(Int?.none)
                    Text("Зима").tag(Int?.some(1))
                    Text("Весна").tag(Int?.some(2))
                    Text("Лето").tag(Int?.some(3))
                    Text("Осень").tag(Int?.some(4))
                }
                .pickerStyle(.menu)
            }
        }
    }

    private var genresCard: some View {
        FilterDisclosureCard(
            title: "Жанры",
            summary: genresSummary,
            isExpanded: $showGenres
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Исключить выбранные", isOn: $model.filter.isGenresExcludeModeEnabled)
                    .font(.subheadline)
                GenreSelector(selected: $model.filter.genres)
            }
        }
    }

    private var dubbersCard: some View {
        FilterDisclosureCard(
            title: "Озвучки",
            summary: dubbersSummary,
            isExpanded: $showDubbers
        ) {
            dubbersContent
        }
    }

    @ViewBuilder
    private var dubbersContent: some View {
        if model.dubbersLoading {
            HStack(spacing: 8) {
                ProgressView()
                Text("Загрузка").foregroundStyle(.secondary)
            }
        } else if let error = model.dubbersError, model.dubbers.isEmpty {
            Text(error).font(.footnote).foregroundStyle(.secondary)
            Button("Повторить") { Task { await model.loadDirectory() } }
        } else if model.dubbers.isEmpty {
            Text("Список озвучек пуст").font(.footnote).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 0) {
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
                    .font(.subheadline)
                }
            }
        }
    }

    private var yearSummary: String {
        let from = model.filter.startYear.map(String.init)
        let to = model.filter.endYear.map(String.init)
        switch (from, to) {
        case let (f?, t?): return "\(f)–\(t)"
        case let (f?, nil): return "с \(f)"
        case let (nil, t?): return "до \(t)"
        default: return ""
        }
    }

    private var genresSummary: String {
        model.filter.genres.isEmpty ? "" : "\(model.filter.genres.count) выбрано"
    }

    private var dubbersSummary: String {
        model.filter.types.isEmpty ? "" : "\(model.filter.types.count) выбрано"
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

private struct FilterCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }
}

private struct FilterDisclosureCard<Content: View>: View {
    let title: String
    let summary: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            content
                .padding(.top, 12)
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(.indigo)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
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
