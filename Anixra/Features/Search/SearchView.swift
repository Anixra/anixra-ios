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
            // Focusing raises the simulator keyboard, which covers the whole
            // result grid in the CI capture. Skip it only for that capture.
            if ProcessInfo.processInfo.environment["ANIXRA_OPEN_SEARCH"] != "1" {
                isFocused = true
            }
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
    @State private var showDubberPicker = false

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
            .task {
                await model.loadDirectory()
                // CI aid: capture the lazy voice picker itself.
                if ProcessInfo.processInfo.environment["ANIXRA_OPEN_DUBBERS"] == "1" {
                    try? await Task.sleep(for: .milliseconds(900))
                    showDubberPicker = true
                }
            }
            .sheet(isPresented: $showDubberPicker) {
                DubberPickerView(
                    dubbers: model.dubbers,
                    isLoading: model.dubbersLoading,
                    error: model.dubbersError,
                    selection: $model.filter.types,
                    retry: { Task { await model.loadDirectory() } }
                )
            }
        }
        .presentationDetents([.large])
    }

    private var basicsCard: some View {
        FilterCard(title: "Основное") {
            VStack(spacing: 0) {
                FilterMenuRow(
                    title: "Статус",
                    selection: $model.filter.statusId,
                    display: statusLabel,
                    options: [
                        ("Любой", nil),
                        ("Выходит", 1),
                        ("Завершён", 2),
                        ("Анонс", 3)
                    ]
                )
                rowDivider
                FilterMenuRow(
                    title: "Тип",
                    selection: $model.filter.categoryId,
                    display: typeLabel,
                    options: [
                        ("Любой", nil),
                        ("Сериал", 1),
                        ("Фильм", 2),
                        ("OVA", 3),
                        ("Спешл", 4)
                    ]
                )
                rowDivider
                FilterMenuRow(
                    title: "Сортировка",
                    selection: $model.filter.sort,
                    display: sortLabel,
                    options: [
                        ("По популярности", 0),
                        ("По дате", 1),
                        ("По оценке", 2),
                        ("По алфавиту", 3)
                    ]
                )
            }
        }
    }

    private var rowDivider: some View {
        Divider().opacity(0.5)
    }

    private var statusLabel: String {
        switch model.filter.statusId {
        case 1: return "Выходит"
        case 2: return "Завершён"
        case 3: return "Анонс"
        default: return "Любой"
        }
    }

    private var typeLabel: String {
        switch model.filter.categoryId {
        case 1: return "Сериал"
        case 2: return "Фильм"
        case 3: return "OVA"
        case 4: return "Спешл"
        default: return "Любой"
        }
    }

    private var sortLabel: String {
        switch model.filter.sort {
        case 1: return "По дате"
        case 2: return "По оценке"
        case 3: return "По алфавиту"
        default: return "По популярности"
        }
    }

    private var seasonLabel: String {
        switch model.filter.season {
        case 1: return "Зима"
        case 2: return "Весна"
        case 3: return "Лето"
        case 4: return "Осень"
        default: return "Любой"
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
                FilterMenuRow(
                    title: "Сезон",
                    selection: $model.filter.season,
                    display: seasonLabel,
                    options: [
                        ("Любой", nil),
                        ("Зима", 1),
                        ("Весна", 2),
                        ("Лето", 3),
                        ("Осень", 4)
                    ]
                )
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
        FilterCard(title: "Озвучки") {
            Button {
                showDubberPicker = true
            } label: {
                HStack(spacing: 12) {
                    Text(dubbersButtonTitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.primary)
                    Spacer(minLength: 8)
                    if !model.filter.types.isEmpty {
                        Text("\(model.filter.types.count)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(.indigo))
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var dubbersButtonTitle: String {
        if model.dubbersLoading, model.dubbers.isEmpty { return "Загрузка списка…" }
        if let error = model.dubbersError, model.dubbers.isEmpty { return error }
        return "Выбрать из \(model.dubbers.count) озвучек"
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
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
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

private struct FilterMenuRow<T: Hashable>: View {
    let title: String
    @Binding var selection: T
    let display: String
    let options: [(label: String, value: T)]

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 8)
            Menu {
                ForEach(options.indices, id: \.self) { index in
                    let option = options[index]
                    Button {
                        selection = option.value
                    } label: {
                        if option.value == selection {
                            Label(option.label, systemImage: "checkmark")
                        } else {
                            Text(option.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(display)
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
            }
        }
        .padding(.vertical, 10)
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
