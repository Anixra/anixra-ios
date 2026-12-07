import SwiftUI

// MARK: - Native Settings-Style Catalog Filters Form (Shared by Search & Home Custom Tab)

struct CatalogFiltersForm: View {
    @Binding var draft: FilterRequest
    let model: SearchViewModel

    var body: some View {
        Form {
            Section {
                Picker("Статус", selection: $draft.statusId) {
                    Text("Любой").tag(Optional<Int>.none)
                    Text("Выходит").tag(Optional(2))
                    Text("Завершён").tag(Optional(1))
                    Text("Анонс").tag(Optional(3))
                }
                .pickerStyle(.navigationLink)

                Picker("Тип", selection: $draft.categoryId) {
                    Text("Любой").tag(Optional<Int>.none)
                    Text("Сериал").tag(Optional(1))
                    Text("Фильм").tag(Optional(2))
                    Text("OVA").tag(Optional(3))
                    Text("Дорама").tag(Optional(4))
                }
                .pickerStyle(.navigationLink)

                Picker("Сортировка", selection: $draft.sort) {
                    ForEach(FilterCatalog.sortOptions) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .pickerStyle(.navigationLink)
            } header: {
                Text("Основное")
            }

            Section("Каталог") {
                NavigationLink {
                    FilterGenresSubscreen(
                        selectedGenres: $draft.genres,
                        genresMode: $draft.genresMode,
                        isExcludeMode: $draft.isGenresExcludeModeEnabled
                    )
                } label: {
                    filterSummaryRow("Жанры", value: genresSummary)
                }

                NavigationLink {
                    FilterYearsSubscreen(
                        startYear: $draft.startYear,
                        endYear: $draft.endYear,
                        season: $draft.season
                    )
                } label: {
                    filterSummaryRow("Годы и сезон", value: yearsSummary)
                }

                Picker("Страна", selection: $draft.country) {
                    Text("Любая").tag(Optional<String>.none)
                    ForEach(FilterCatalog.countries, id: \.self) { country in
                        Text(country).tag(Optional(country))
                    }
                }
                .pickerStyle(.navigationLink)

                NavigationLink {
                    FilterStudioSubscreen(selection: $draft.studio)
                } label: {
                    filterSummaryRow("Студия", value: draft.studio ?? "Любая")
                }

                Picker("Первоисточник", selection: $draft.source) {
                    Text("Любой").tag(Optional<String>.none)
                    ForEach(FilterCatalog.sources, id: \.self) { source in
                        Text(source).tag(Optional(source))
                    }
                }
                .pickerStyle(.navigationLink)

                NavigationLink {
                    FilterDubbersSubscreen(model: model, selection: $draft.types)
                } label: {
                    filterSummaryRow("Озвучка", value: dubbersSummary)
                }
            }

            Section("Дополнительно") {
                NavigationLink {
                    FilterRangesSubscreen(
                        episodesFrom: $draft.episodesFrom,
                        episodesTo: $draft.episodesTo,
                        durationFrom: $draft.episodeDurationFrom,
                        durationTo: $draft.episodeDurationTo
                    )
                } label: {
                    filterSummaryRow("Серии и длительность", value: rangesSummary)
                }

                NavigationLink {
                    FilterAgeRatingsSubscreen(ageRatings: $draft.ageRatings)
                } label: {
                    filterSummaryRow("Возрастной рейтинг", value: ageRatingsSummary)
                }

                NavigationLink {
                    FilterExclusionsSubscreen(exclusions: $draft.profileListExclusions)
                } label: {
                    filterSummaryRow("Исключить списки", value: exclusionsSummary)
                }
            }
        }
        .task {
            await model.loadDirectory()
        }
    }

    private func filterSummaryRow(_ title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var genresSummary: String {
        guard !draft.genres.isEmpty else { return "Любые" }
        let prefix = draft.isGenresExcludeModeEnabled ? "Кроме " : ""
        return "\(prefix)\(draft.genres.count)"
    }

    private var yearsSummary: String {
        var parts: [String] = []
        switch (draft.startYear, draft.endYear) {
        case let (f?, t?): parts.append("\(f)–\(t)")
        case let (f?, nil): parts.append("с \(f)")
        case let (nil, t?): parts.append("до \(t)")
        default: break
        }
        if let season = draft.season {
            switch season {
            case 1: parts.append("Зима")
            case 2: parts.append("Весна")
            case 3: parts.append("Лето")
            case 4: parts.append("Осень")
            default: break
            }
        }
        return parts.isEmpty ? "Любые" : parts.joined(separator: " · ")
    }

    private var dubbersSummary: String {
        draft.types.isEmpty ? "Любая" : "\(draft.types.count)"
    }

    private var rangesSummary: String {
        var parts: [String] = []
        if draft.episodesFrom != nil || draft.episodesTo != nil {
            parts.append("серии")
        }
        if draft.episodeDurationFrom != nil || draft.episodeDurationTo != nil {
            parts.append("мин")
        }
        return parts.isEmpty ? "Любые" : parts.joined(separator: ", ")
    }

    private var ageRatingsSummary: String {
        guard !draft.ageRatings.isEmpty else { return "Любой" }
        let labels = [1: "0+", 2: "6+", 3: "12+", 4: "16+", 5: "18+"]
        let sorted = draft.ageRatings.sorted().compactMap { labels[$0] }
        return sorted.joined(separator: ", ")
    }

    private var exclusionsSummary: String {
        draft.profileListExclusions.isEmpty ? "Нет" : "\(draft.profileListExclusions.count)"
    }

    static func hasValidRanges(_ draft: FilterRequest) -> Bool {
        if let from = draft.episodesFrom, let to = draft.episodesTo, from > to { return false }
        if let from = draft.episodeDurationFrom, let to = draft.episodeDurationTo, from > to { return false }
        return true
    }

    static func activeFilterCount(_ filter: FilterRequest?) -> Int {
        guard let filter else { return 0 }
        var count = 0
        if filter.statusId != nil { count += 1 }
        if filter.categoryId != nil { count += 1 }
        if filter.sort != 0 { count += 1 }
        if !filter.genres.isEmpty { count += 1 }
        if filter.startYear != nil || filter.endYear != nil || filter.season != nil { count += 1 }
        if filter.country != nil { count += 1 }
        if filter.studio != nil { count += 1 }
        if filter.source != nil { count += 1 }
        if !filter.types.isEmpty { count += 1 }
        if filter.episodesFrom != nil || filter.episodesTo != nil || filter.episodeDurationFrom != nil || filter.episodeDurationTo != nil { count += 1 }
        if !filter.ageRatings.isEmpty { count += 1 }
        if !filter.profileListExclusions.isEmpty { count += 1 }
        return count
    }
}

// MARK: - Home Custom Tab Sheet ("Моя вкладка")

struct HomeCustomTabSheet: View {
    let searchModel: SearchViewModel
    let homePreferences: HomePreferences
    let onApplied: (FilterRequest?, HomeSection?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draftTitle: String
    @State private var draftFilter: FilterRequest
    @State private var draftDefaultSection: HomeSection
    @State private var confirmReset = false

    init(
        searchModel: SearchViewModel,
        homePreferences: HomePreferences,
        onApplied: @escaping (FilterRequest?, HomeSection?) -> Void
    ) {
        self.searchModel = searchModel
        self.homePreferences = homePreferences
        self.onApplied = onApplied
        _draftTitle = State(initialValue: homePreferences.customTabTitle ?? "")
        _draftFilter = State(initialValue: homePreferences.customFilter ?? FilterRequest())
        _draftDefaultSection = State(initialValue: homePreferences.defaultSection)
    }

    private var activeCount: Int {
        CatalogFiltersForm.activeFilterCount(draftFilter)
    }

    private var canApply: Bool {
        draftFilter.hasValidYearRange && CatalogFiltersForm.hasValidRanges(draftFilter)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Моя вкладка", text: $draftTitle)
                        .autocorrectionDisabled()

                    NavigationLink {
                        CatalogFiltersForm(draft: $draftFilter, model: searchModel)
                            .navigationTitle("Фильтры вкладки")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Сбросить") {
                                        draftFilter = FilterRequest()
                                    }
                                    .disabled(draftFilter == FilterRequest())
                                }
                            }
                    } label: {
                        HStack {
                            Text("Фильтры вкладки")
                            Spacer()
                            Text(activeCount > 0 ? "Активно: \(activeCount)" : "Не заданы")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Моя вкладка")
                } footer: {
                    Text("Настройте название и фильтры — вкладка покажет каталог именно по ним. Настройки хранятся на устройстве.")
                }

                Section {
                    Picker("Раздел при запуске", selection: $draftDefaultSection) {
                        ForEach(HomeSection.allCases) { section in
                            Text(section == .custom ? resolvedPreviewTitle : section.title)
                                .tag(section)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } header: {
                    Text("Главная")
                }

                if activeCount > 0 || !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        Button("Сбросить «Мою вкладку»", role: .destructive) {
                            confirmReset = true
                        }
                    }
                }
            }
            .navigationTitle("Моя вкладка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { saveAndDismiss() }
                        .fontWeight(.semibold)
                        .disabled(!canApply)
                }
            }
            .alert("Сбросить «Мою вкладку»?", isPresented: $confirmReset) {
                Button("Сбросить", role: .destructive) {
                    draftTitle = ""
                    draftFilter = FilterRequest()
                    homePreferences.setCustomTabTitle(nil)
                    homePreferences.setCustomFilter(nil)
                    AnixraHaptics.voteClear()
                    onApplied(nil, nil)
                    dismiss()
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Название и фильтры вашей вкладки вернутся к значениям по умолчанию.")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var resolvedPreviewTitle: String {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? HomeSection.custom.title : trimmed
    }

    private func saveAndDismiss() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        homePreferences.setCustomTabTitle(trimmed.isEmpty ? nil : trimmed)
        let savedFilter: FilterRequest? = draftFilter == FilterRequest() ? nil : draftFilter
        homePreferences.setCustomFilter(savedFilter)
        let defaultChanged = draftDefaultSection != homePreferences.defaultSection ? draftDefaultSection : nil
        homePreferences.setDefaultSection(draftDefaultSection)
        AnixraHaptics.success()
        onApplied(savedFilter, defaultChanged)
        dismiss()
    }
}

// MARK: - Filter Subscreens (Native iOS Checkmark Lists)

private struct FilterGenresSubscreen: View {
    @Binding var selectedGenres: [String]
    @Binding var genresMode: Int?
    @Binding var isExcludeMode: Bool
    @State private var query = ""

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Поиск жанра", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if trimmedQuery.isEmpty {
                Section("Режим") {
                    Picker("Совпадение", selection: $genresMode) {
                        Text("По умолчанию").tag(Optional<Int>.none)
                        Text("Все жанры").tag(Optional(0))
                        Text("Любой из выбранных").tag(Optional(1))
                    }
                    .pickerStyle(.navigationLink)

                    Toggle("Исключить выбранные", isOn: $isExcludeMode)
                }
            }

            ForEach(FilterCatalog.genreGroups) { group in
                let matches = trimmedQuery.isEmpty
                    ? group.genres
                    : group.genres.filter { $0.localizedCaseInsensitiveContains(trimmedQuery) }
                if !matches.isEmpty {
                    Section(group.title) {
                        ForEach(matches, id: \.self) { genre in
                            let isSelected = selectedGenres.contains(genre)
                            Button {
                                AnixraHaptics.selection()
                                if isSelected {
                                    selectedGenres.removeAll { $0 == genre }
                                } else {
                                    selectedGenres.append(genre)
                                }
                            } label: {
                                HStack {
                                    Text(genre)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("Жанры")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !selectedGenres.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Очистить") { selectedGenres.removeAll() }
                }
            }
        }
    }
}

private struct FilterYearsSubscreen: View {
    @Binding var startYear: Int?
    @Binding var endYear: Int?
    @Binding var season: Int?

    var body: some View {
        Form {
            Section {
                LabeledContent("Год от") {
                    TextField("Например, 2015", text: Binding(
                        get: { startYear.map(String.init) ?? "" },
                        set: { startYear = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
                LabeledContent("Год до") {
                    TextField("Например, 2026", text: Binding(
                        get: { endYear.map(String.init) ?? "" },
                        set: { endYear = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
                if let s = startYear, let e = endYear, s > e {
                    Text("Начальный год должен быть не позже конечного")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Диапазон лет")
            }

            Section("Сезон") {
                ForEach([(nil as Int?, "Любой"), (1, "Зима"), (2, "Весна"), (3, "Лето"), (4, "Осень")], id: \.1) { item in
                    let isSelected = season == item.0
                    Button {
                        AnixraHaptics.selection()
                        season = item.0
                    } label: {
                        HStack {
                            Text(item.1)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Годы и сезон")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FilterStudioSubscreen: View {
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return FilterCatalog.studios }
        return FilterCatalog.studios.filter { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Поиск студии", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section {
                Button {
                    selection = nil
                    dismiss()
                } label: {
                    HStack {
                        Text("Любая")
                            .foregroundStyle(.primary)
                        Spacer()
                        if selection == nil {
                            Image(systemName: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                ForEach(filtered, id: \.self) { studio in
                    Button {
                        selection = studio
                        dismiss()
                    } label: {
                        HStack {
                            Text(studio)
                                .foregroundStyle(.primary)
                            Spacer()
                            if selection == studio {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Студия")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FilterDubbersSubscreen: View {
    let model: SearchViewModel
    @Binding var selection: [Int]
    @State private var query = ""

    private var filtered: [Dubber] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return model.dubbers }
        return model.dubbers.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Поиск озвучки", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Section {
                if model.dubbersLoading && model.dubbers.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Загрузка озвучек…")
                            .foregroundStyle(.secondary)
                    }
                } else if let error = model.dubbersError, model.dubbers.isEmpty {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                    Button("Повторить") { Task { await model.loadDirectory() } }
                } else {
                    ForEach(filtered) { dubber in
                        let isSelected = selection.contains(dubber.id)
                        Button {
                            AnixraHaptics.selection()
                            if isSelected {
                                selection.removeAll { $0 == dubber.id }
                            } else {
                                selection.append(dubber.id)
                            }
                        } label: {
                            HStack {
                                Text(dubber.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Озвучка")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !selection.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Очистить") { selection.removeAll() }
                }
            }
        }
        .task { await model.loadDirectory() }
    }
}

private struct FilterRangesSubscreen: View {
    @Binding var episodesFrom: Int?
    @Binding var episodesTo: Int?
    @Binding var durationFrom: Int?
    @Binding var durationTo: Int?

    var body: some View {
        Form {
            Section("Количество серий") {
                LabeledContent("От") {
                    TextField("—", text: Binding(
                        get: { episodesFrom.map(String.init) ?? "" },
                        set: { episodesFrom = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
                LabeledContent("До") {
                    TextField("—", text: Binding(
                        get: { episodesTo.map(String.init) ?? "" },
                        set: { episodesTo = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
            }

            Section("Длительность серии (мин)") {
                LabeledContent("От") {
                    TextField("—", text: Binding(
                        get: { durationFrom.map(String.init) ?? "" },
                        set: { durationFrom = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
                LabeledContent("До") {
                    TextField("—", text: Binding(
                        get: { durationTo.map(String.init) ?? "" },
                        set: { durationTo = Int($0.trimmingCharacters(in: .whitespaces)) }
                    ))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                }
            }

            if (episodesFrom != nil && episodesTo != nil && episodesFrom! > episodesTo!)
                || (durationFrom != nil && durationTo != nil && durationFrom! > durationTo!) {
                Section {
                    Text("Начало диапазона должно быть не больше конца")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("Серии и длительность")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FilterAgeRatingsSubscreen: View {
    @Binding var ageRatings: [Int]

    private let options: [(Int, String)] = [(1, "0+"), (2, "6+"), (3, "12+"), (4, "16+"), (5, "18+")]

    var body: some View {
        Form {
            Section {
                ForEach(options, id: \.0) { rating in
                    let isSelected = ageRatings.contains(rating.0)
                    Button {
                        AnixraHaptics.selection()
                        if isSelected {
                            ageRatings.removeAll { $0 == rating.0 }
                        } else {
                            ageRatings.append(rating.0)
                        }
                    } label: {
                        HStack {
                            Text(rating.1)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text("Если ничего не выбрано, показываются релизы любого возрастного рейтинга.")
            }
        }
        .navigationTitle("Возрастной рейтинг")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FilterExclusionsSubscreen: View {
    @Binding var exclusions: [Int]

    var body: some View {
        Form {
            Section {
                ForEach(BookmarkStatus.allCases) { status in
                    let isSelected = exclusions.contains(status.rawValue)
                    Button {
                        AnixraHaptics.selection()
                        if isSelected {
                            exclusions.removeAll { $0 == status.rawValue }
                        } else {
                            exclusions.append(status.rawValue)
                        }
                    } label: {
                        HStack {
                            Text(status.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } footer: {
                Text("Скроет из выдачи релизы, которые уже находятся в выбранных списках.")
            }
        }
        .navigationTitle("Исключить списки")
        .navigationBarTitleDisplayMode(.inline)
    }
}
