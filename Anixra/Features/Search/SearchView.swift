import SwiftUI
import UIKit

@Observable
@MainActor
final class SearchViewModel {
    var query = ""
    var filter = FilterRequest()
    private(set) var releases: [AnimeRelease] = []
    private(set) var dubbers: [Dubber] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    var errorMessage: String?

    private let api: AnixartAPIClient
    private var page = 0
    private var totalPages = 1

    init(api: AnixartAPIClient) { self.api = api }

    var activeFilterCount: Int {
        [filter.statusId, filter.categoryId, filter.startYear, filter.endYear, filter.season].compactMap { $0 }.count
        + filter.genres.count + filter.types.count + (filter.sort == 0 ? 0 : 1)
    }

    func loadDirectory() async {
        guard dubbers.isEmpty else { return }
        dubbers = (try? await api.dubberDirectory()) ?? []
    }

    func search() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            page = 0
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let result = try await api.filter(filter, page: 0)
                releases = result.content
                totalPages = result.totalPageCount
            } else {
                let result = try await api.search(query, page: 0)
                releases = result.releases
                totalPages = releases.count < 20 ? 1 : Int.max
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadMore() async {
        guard !isLoading, !isLoadingMore, page + 1 < totalPages else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let result = try await api.filter(filter, page: page + 1)
                releases.append(contentsOf: result.content)
                totalPages = result.totalPageCount
            } else {
                let result = try await api.search(query, page: page + 1)
                if result.releases.isEmpty { totalPages = page + 1 }
                releases.append(contentsOf: result.releases)
            }
            page += 1
        } catch {
            errorMessage = error.localizedDescription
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
                    ReleaseGrid(releases: model.releases)
                    if model.isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    if model.isLoadingMore {
                        ProgressView()
                    } else if !model.releases.isEmpty {
                        Color.clear.frame(height: 1).task { await model.loadMore() }
                    }
                    if let message = model.errorMessage, model.releases.isEmpty {
                        ErrorRetryView(message: message) { Task { await model.search() } }
                    }
                    if !model.isLoading, model.releases.isEmpty, model.errorMessage == nil {
                        ContentUnavailableView("Ничего не найдено", systemImage: "magnifyingglass", description: Text("Измените запрос или фильтры"))
                    }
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
                    if model.dubbers.isEmpty {
                        ProgressView()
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
        .onChange(of: selected) { _, newValue in
            if newValue.isEmpty { return }
        }
    }
}
