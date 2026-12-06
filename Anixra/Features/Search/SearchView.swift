import SwiftUI
import UIKit

/// One confirmed search surface. The APK map shows more targets (profiles,
/// collections, own lists), but only `/search/releases` is a verified contract
/// (DOCS_API §3), so nothing else is offered until its endpoint is proven.
enum SearchTarget: String, Hashable, Sendable {
    case releases
}

/// Everything that decides *which* result set a snapshot belongs to. The query
/// is whitespace-normalised but keeps its case, and the filter is compared by a
/// stable canonical fingerprint rather than by `hashValue`, which is seeded per
/// process.
struct SearchKey: Hashable, Sendable {
    let query: String
    let filterFingerprint: String
    let target: SearchTarget
    let accountScope: String
}

enum SearchPhase: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)

    var isLoading: Bool { self == .loading }
}

/// One loaded result set, kept so returning to a tab or a previous query shows
/// the same list instantly instead of re-fetching and blanking the screen.
private struct SearchPage: Sendable {
    var releases: [AnimeRelease]
    var nextPage: Int
    var hasMore: Bool
    var anchor: Int?
}

@Observable
@MainActor
final class SearchViewModel {
    static let catalogPageSize = 25
    private static let requestTimeout: Double = 30
    private static let cacheLimit = 6

    var query = ""
    /// The filter that is actually applied. Only `FiltersView`'s "Применить"
    /// writes it; the sheet edits its own draft, so cancelling changes nothing.
    var filter = FilterRequest()

    private(set) var releases: [AnimeRelease] = []
    private(set) var phase: SearchPhase = .idle
    private(set) var isRefreshing = false
    private(set) var isLoadingMore = false
    private(set) var snapshotKey: SearchKey?
    private(set) var anchor: Int?
    var errorMessage: String?
    var loadMoreError: String?

    /// The voice directory for the filters sheet (~400 entries).
    private(set) var dubbers: [Dubber] = []
    private(set) var dubbersLoading = false
    var dubbersError: String?

    private let api: any SearchAPI & DubberDirectoryAPI
    /// Guest or `account-<id>`: a guest snapshot is never reused for an account
    /// and the other way round.
    @ObservationIgnored private let accountScope: @MainActor () -> String

    private var nextPage = 0
    private var hasMore = false
    private var generation = 0
    private var scopeAtLastLoad: String?
    private var cache: [SearchKey: SearchPage] = [:]
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    private var activeLoadKey: SearchKey?

    init(
        api: any SearchAPI & DubberDirectoryAPI,
        accountScope: @escaping @MainActor () -> String = { "guest" }
    ) {
        self.api = api
        self.accountScope = accountScope
    }

    // MARK: - Key

    var trimmedQuery: String {
        query.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The view binds `.task(id:)` to this, so only a real change of query,
    /// filter, target or account triggers a fetch.
    var requestKey: SearchKey {
        SearchKey(
            query: trimmedQuery,
            filterFingerprint: filter.canonicalFingerprint,
            target: .releases,
            accountScope: accountScope()
        )
    }

    var activeFilterCount: Int {
        [filter.statusId, filter.categoryId, filter.startYear, filter.endYear, filter.season, filter.genresMode].compactMap { $0 }.count
        + filter.genres.count + filter.types.count + filter.ageRatings.count + filter.profileListExclusions.count
        + [filter.country, filter.studio, filter.source].compactMap { $0 }.count
        + [filter.episodesFrom, filter.episodesTo, filter.episodeDurationFrom, filter.episodeDurationTo].compactMap { $0 }.count
        + (filter.sort == 0 ? 0 : 1) + (filter.isGenresExcludeModeEnabled ? 1 : 0)
    }

    // MARK: - Loading

    /// Starts the fetch outside the view's lifetime: leaving the tab must not
    /// cancel a request the user already asked for. A newer key cancels the
    /// older one.
    func beginLoad() {
        let key = requestKey
        guard activeLoadKey != key else { return }
        loadTask?.cancel()
        loadTask = Task { @MainActor [weak self] in
            await self?.ensureLoaded()
        }
    }

    /// Fetches only when this key has never been loaded. A tab re-entry, a
    /// keyboard focus change or a return from a release therefore costs zero
    /// requests and never blanks the list.
    func ensureLoaded() async {
        dropCacheForAnotherAccount()
        let key = requestKey
        if activeLoadKey == key { return }
        if snapshotKey == key, phase != .idle, phase != .loading { return }
        if let cached = cache[key] {
            restore(cached, key: key)
            return
        }
        await load(key: key, refresh: false)
    }

    /// An explicit action (Apply, Retry, pull to refresh). It always fetches,
    /// keeps the visible items while it runs, and never resurrects an older
    /// query.
    func search() async {
        await refresh()
    }

    func refresh() async {
        dropCacheForAnotherAccount()
        await load(key: requestKey, refresh: true)
    }

    /// Text search and catalog filtering are separate verified API operations.
    /// Applying filters explicitly returns to the catalog and performs one read.
    func applyFilter(_ newValue: FilterRequest) {
        query = ""
        filter = newValue
    }

    func applyAndSearch(_ newValue: FilterRequest) async {
        applyFilter(newValue)
        await refresh()
    }

    func setAnchor(_ id: Int?) {
        guard anchor != id else { return }
        anchor = id
        if let key = snapshotKey, var page = cache[key] {
            page.anchor = id
            cache[key] = page
        }
    }

    /// A pull-to-refresh must not lose the user's place: the new first page
    /// belongs to the same key, so it gets the remembered anchor back.
    private func keepAnchor(_ kept: Int?, in page: SearchPage) -> SearchPage {
        var copy = page
        copy.anchor = kept.flatMap { id in
            page.releases.contains(where: { $0.id == id }) ? id : nil
        }
        return copy
    }

    private func load(key: SearchKey, refresh: Bool) async {
        generation += 1
        let currentGeneration = generation
        let sameKey = snapshotKey == key
        activeLoadKey = key
        isRefreshing = false
        isLoadingMore = false
        if !sameKey { hasMore = false }
        // The filter is captured now: if another sheet commits a newer filter
        // while this request is in flight, the late answer cannot pass the
        // `key == requestKey` check and never lands under the new key.
        let filter = self.filter

        if refresh {
            if sameKey, !releases.isEmpty {
                isRefreshing = true
            } else {
                phase = .loading
            }
        } else {
            phase = .loading
        }
        if !sameKey {
            // Items of another key are never presented as this key's results.
            releases = []
            anchor = nil
        }
        snapshotKey = key
        errorMessage = nil
        loadMoreError = nil
        defer {
            if generation == currentGeneration {
                isRefreshing = false
                activeLoadKey = nil
            }
        }

        let api = self.api
        do {
            // Only the network call runs off-actor; the page rules stay on the
            // main actor, where `HomeViewModel` is declared.
            let raw: SearchPage
            if key.query.isEmpty {
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.filter(filter, page: 0)
                }
                let unique = HomeViewModel.unique(result.content)
                raw = SearchPage(
                    releases: unique,
                    nextPage: 1,
                    hasMore: HomeViewModel.hasMore(
                        received: result.content.count,
                        added: unique.count,
                        nextPage: 1,
                        totalPageCount: result.totalPageCount,
                        totalCount: result.totalCount
                    ),
                    anchor: nil
                )
            } else {
                let query = key.query
                let result = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.search(query, page: 0)
                }
                raw = SearchPage(
                    releases: HomeViewModel.unique(result.releases),
                    nextPage: 1,
                    // Search has no verified page-size/count contract. Continue
                    // until an empty page or a page without new IDs arrives.
                    hasMore: !result.releases.isEmpty,
                    anchor: nil
                )
            }
            let page = raw
            guard generation == currentGeneration, key == requestKey else { return }
            let committed = keepAnchor(sameKey ? anchor : nil, in: page)
            releases = committed.releases
            nextPage = committed.nextPage
            hasMore = committed.hasMore
            anchor = committed.anchor
            phase = committed.releases.isEmpty ? .empty : .loaded
            store(committed, key: key)
            AnixraLog.catalog.debug("search query_empty=\(key.query.isEmpty, privacy: .public) count=\(page.releases.count, privacy: .public) has_more=\(page.hasMore, privacy: .public)")
        } catch {
            guard generation == currentGeneration, key == requestKey else { return }
            if error is CancellationError || Task.isCancelled {
                if phase == .loading { phase = releases.isEmpty ? .idle : .loaded }
                return
            }
            let message = descriptiveMessage(for: error)
            errorMessage = message
            // A failed refresh keeps the content already on screen; only an
            // empty result set becomes a full-page failure.
            phase = releases.isEmpty ? .failed(message) : .loaded
            AnixraLog.catalog.error("search failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func loadMore() async {
        guard !phase.isLoading, !isRefreshing, !isLoadingMore, hasMore else { return }
        guard let key = snapshotKey, key == requestKey else { return }
        let currentGeneration = generation
        let page = nextPage
        isLoadingMore = true
        loadMoreError = nil
        defer {
            if generation == currentGeneration { isLoadingMore = false }
        }

        let api = self.api
        let filter = self.filter
        let existing = Set(releases.map(\.id))
        do {
            let result: SearchPage
            if key.query.isEmpty {
                let response = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.filter(filter, page: page)
                }
                let fresh = HomeViewModel.unique(response.content).filter { !existing.contains($0.id) }
                result = SearchPage(
                    releases: fresh,
                    nextPage: page + 1,
                    hasMore: HomeViewModel.hasMore(
                        received: response.content.count,
                        added: fresh.count,
                        nextPage: page + 1,
                        totalPageCount: response.totalPageCount,
                        totalCount: response.totalCount
                    ),
                    anchor: anchor
                )
            } else {
                let query = key.query
                let response = try await withTimeout(seconds: Self.requestTimeout) {
                    try await api.search(query, page: page)
                }
                let fresh = HomeViewModel.unique(response.releases).filter { !existing.contains($0.id) }
                result = SearchPage(
                    releases: fresh,
                    nextPage: page + 1,
                    hasMore: !fresh.isEmpty,
                    anchor: anchor
                )
            }
            guard generation == currentGeneration, key == requestKey else { return }
            releases.append(contentsOf: result.releases)
            nextPage = result.nextPage
            hasMore = result.hasMore
            if let cached = cache[key] {
                store(
                    SearchPage(
                        releases: cached.releases + result.releases,
                        nextPage: result.nextPage,
                        hasMore: result.hasMore,
                        anchor: anchor
                    ),
                    key: key
                )
            }
        } catch {
            guard generation == currentGeneration, key == requestKey else { return }
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    // MARK: - Cache

    private func store(_ page: SearchPage, key: SearchKey) {
        cache[key] = page
        if cache.count > Self.cacheLimit {
            // Drop one entry that is not on screen. Copy the keys first: a
            // dictionary must not be mutated while its own view is iterated.
            let candidates = cache.keys.filter { $0 != key }
            if let victim = candidates.first {
                cache.removeValue(forKey: victim)
            }
        }
    }

    private func restore(_ page: SearchPage, key: SearchKey) {
        generation += 1
        snapshotKey = key
        releases = page.releases
        nextPage = page.nextPage
        hasMore = page.hasMore
        anchor = page.anchor
        phase = page.releases.isEmpty ? .empty : .loaded
        errorMessage = nil
        loadMoreError = nil
        isRefreshing = false
        isLoadingMore = false
        activeLoadKey = nil
    }

    private func dropCacheForAnotherAccount() {
        let scope = accountScope()
        guard scopeAtLastLoad != scope else { return }
        let isFirst = scopeAtLastLoad == nil
        scopeAtLastLoad = scope
        guard !isFirst else { return }
        // Private results of another account never survive a sign-in/out.
        loadTask?.cancel()
        cache = [:]
        isRefreshing = false
        isLoadingMore = false
        activeLoadKey = nil
        generation += 1
        snapshotKey = nil
        releases = []
        nextPage = 0
        hasMore = false
        anchor = nil
        phase = .idle
    }

    // MARK: - Voice directory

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
}

struct SearchTabView: View {
    @Environment(\.dismissSearch) private var dismissSearch
    @Environment(AppEnvironment.self) private var environment
    @State private var showFilters = false
    @State private var visibleRelease: Int?

    // Scoped results state
    @State private var scopedProfiles: [ProfileSnippet] = []
    @State private var scopedCollections: [ProfileCollection] = []
    @State private var scopedArticles: [CommunityArticle] = []
    @State private var scopedChannels: [FeedChannel] = []
    @State private var scopedTags: [String] = []
    @State private var scopedNextPage = 1
    @State private var scopedHasMore = false
    @State private var scopedLoadingMore = false
    @State private var scopedLoading = false
    @State private var scopedError: String?

    // Universal ("Везде") results state
    @State private var universalReleases: [AnimeRelease] = []
    @State private var universalCollections: [ProfileCollection] = []
    @State private var universalChannels: [FeedChannel] = []
    @State private var universalArticles: [CommunityArticle] = []
    @State private var universalProfiles: [ProfileSnippet] = []
    @State private var universalTags: [String] = []
    @State private var universalLoading = false
    @State private var universalError: String?
    @State private var loadedUniversalQuery: String?

    var body: some View {
        @Bindable var search = environment.search
        @Bindable var router = environment.router
        let pathBinding = router.pathBinding(for: .search)

        NavigationStack(path: pathBinding) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    scopePicker(router: router)

                    if search.activeFilterCount > 0,
                       search.trimmedQuery.isEmpty,
                       router.searchScope == .all || router.searchScope == .releases {
                        activeFilterBanner(search: search)
                    }

                    mainContent(search: search, scope: router.searchScope)
                }
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .toolbarVisibility(.visible, for: .tabBar)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition(id: $visibleRelease)
            .onChange(of: visibleRelease) { _, id in
                if router.searchScope == .releases || (router.searchScope == .all && search.trimmedQuery.isEmpty) {
                    search.setAnchor(id)
                }
            }
            .onChange(of: search.snapshotKey) { _, _ in
                if router.searchScope == .releases || (router.searchScope == .all && search.trimmedQuery.isEmpty) {
                    visibleRelease = search.anchor
                }
            }
            .refreshable {
                await refreshCurrentScope(search: search, scope: router.searchScope)
            }
            .navigationTitle("Поиск")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(
                text: $search.query,
                prompt: Text(router.searchScope.prompt)
            )
            .searchScopes($router.searchScope) {
                ForEach(SearchScope.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFilters = true
                    } label: {
                        Image(systemName: search.activeFilterCount > 0
                              ? "line.3.horizontal.decrease.circle.fill"
                              : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Фильтры")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: AppRoute.profile(nil)) {
                        ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                    }
                    .accessibilityLabel("Профиль")
                }
            }
            .appRouteDestinations()
        }
        .animation(.smooth(duration: 0.28), value: pathBinding.wrappedValue.isEmpty)
        .sheet(isPresented: $showFilters) {
            FiltersView(model: environment.search) { filter in
                showFilters = false
                dismissSearch()
                Task { await environment.openCatalogFilter(filter) }
            }
        }
        .task {
            if ProcessInfo.processInfo.environment["ANIXRA_OPEN_FILTERS"] == "1" {
                try? await Task.sleep(for: .milliseconds(600))
                showFilters = true
            }
        }
        .task(id: "\(router.searchScope.rawValue):\(search.requestKey.filterFingerprint):\(search.trimmedQuery)") {
            let scope = router.searchScope
            let query = search.trimmedQuery

            if query.isEmpty {
                if scope == .all || scope == .releases {
                    if let anchor = search.anchor, search.snapshotKey == search.requestKey {
                        visibleRelease = anchor
                    }
                    if search.snapshotKey == search.requestKey,
                       search.phase != .idle, search.phase != .loading { return }
                    search.beginLoad()
                }
                return
            }

            switch scope {
            case .releases:
                if let anchor = search.anchor, search.snapshotKey == search.requestKey {
                    visibleRelease = anchor
                }
                if search.snapshotKey == search.requestKey,
                   search.phase != .idle, search.phase != .loading { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                search.beginLoad()
            case .all:
                await performUniversalSearch(query: query, force: false)
            case .collections, .channels, .articles, .profiles:
                await performScopedSearch(query: query, scope: scope, debounce: true)
            }
        }
    }

    // MARK: - Scope Bar & Filter Banner

    private func scopePicker(router: AppRouter) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(SearchScope.allCases) { item in
                        Button {
                            if router.searchScope != item {
                                AnixraHaptics.tabSwitch()
                            }
                            router.searchScope = item
                        } label: {
                            Text(item.title)
                                .anixraFilterChip(isSelected: router.searchScope == item)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(router.searchScope == item ? .isSelected : [])
                    }
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }

    private func activeFilterBanner(search: SearchViewModel) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(Color.accentColor)
            Text("Фильтры активны (\(search.activeFilterCount))")
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
            Button("Изменить") {
                showFilters = true
            }
            .font(.subheadline.weight(.semibold))
            Button("Сбросить", role: .destructive) {
                Task { await search.applyAndSearch(FilterRequest()) }
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .anixraCardSurface(cornerRadius: 14)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func mainContent(search: SearchViewModel, scope: SearchScope) -> some View {
        let query = search.trimmedQuery
        if query.isEmpty {
            if scope == .all || scope == .releases {
                results(search)
            } else {
                ContentUnavailableView {
                    Label("Поиск: \(scope.title)", systemImage: "magnifyingglass")
                } description: {
                    Text(scope.prompt)
                } actions: {
                    Button("Показать весь каталог") {
                        environment.router.searchScope = .all
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
                .padding(.horizontal, 16)
            }
        } else {
            switch scope {
            case .releases:
                results(search)
            case .all:
                universalResultsView(query: query)
            case .collections, .channels, .articles, .profiles:
                scopedResults(query: query, scope: scope)
            }
        }
    }

    private func refreshCurrentScope(search: SearchViewModel, scope: SearchScope) async {
        let query = search.trimmedQuery
        if query.isEmpty {
            if scope == .all || scope == .releases {
                await search.refresh()
            }
            return
        }
        switch scope {
        case .releases:
            await search.refresh()
        case .all:
            await performUniversalSearch(query: query, force: true)
        case .collections, .channels, .articles, .profiles:
            await performScopedSearch(query: query, scope: scope, debounce: false)
        }
    }

    // MARK: - Universal Search ("Везде")

    private func performUniversalSearch(query: String, force: Bool) async {
        guard !query.isEmpty else { return }
        if !force, loadedUniversalQuery == query, !universalLoading { return }
        if !force {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
        }
        universalLoading = true
        universalError = nil
        defer { universalLoading = false }

        let api = environment.api
        let feedSearchBy = query.hasPrefix("#") ? 1 : 0

        async let releasesRes = Self.safeCall { try await api.search(query, page: 0) }
        async let collectionsRes = Self.safeCall { try await api.searchCollections(query: query, page: 0) }
        async let channelsRes = Self.safeCall { try await api.searchChannels(query: query, page: 0) }
        async let feedRes = Self.safeCall { try await api.searchFeed(query: query, searchBy: feedSearchBy, page: 0) }
        async let profilesRes = Self.safeCall { try await api.searchProfiles(query: query, page: 0) }

        let (rOut, colOut, chOut, feedOut, profOut) = await (releasesRes, collectionsRes, channelsRes, feedRes, profilesRes)
        guard !Task.isCancelled, environment.search.trimmedQuery == query else { return }

        var succeededCount = 0
        var firstError: Error?

        if case .success(let r) = rOut {
            universalReleases = HomeViewModel.unique(r.releases)
            succeededCount += 1
        } else if case .failure(let e) = rOut {
            universalReleases = []
            firstError = firstError ?? e
        }

        if case .success(let c) = colOut {
            universalCollections = c.content
            succeededCount += 1
        } else if case .failure(let e) = colOut {
            universalCollections = []
            firstError = firstError ?? e
        }

        var mergedChannels: [FeedChannel] = []
        if case .success(let ch) = chOut {
            mergedChannels.append(contentsOf: ch.content)
            succeededCount += 1
        } else if case .failure(let e) = chOut {
            firstError = firstError ?? e
        }

        if case .success(let f) = feedOut {
            mergedChannels.append(contentsOf: f.channels?.content ?? [])
            mergedChannels.append(contentsOf: f.blogs?.content ?? [])
            universalArticles = CommunityViewModel.unique((f.articles?.content ?? []).filter { !$0.isDeleted })
            universalTags = f.tags?.content ?? []
            succeededCount += 1
        } else if case .failure(let e) = feedOut {
            universalArticles = []
            universalTags = []
            firstError = firstError ?? e
        }
        universalChannels = Self.uniqueChannels(mergedChannels)

        if case .success(let p) = profOut {
            universalProfiles = p.content
            succeededCount += 1
        } else if case .failure(let e) = profOut {
            universalProfiles = []
            firstError = firstError ?? e
        }

        if succeededCount == 0, let firstError, !(firstError is CancellationError) {
            universalError = descriptiveMessage(for: firstError)
        } else {
            loadedUniversalQuery = query
        }
    }

    @ViewBuilder
    private func universalResultsView(query: String) -> some View {
        let isEmptyAll = universalReleases.isEmpty
            && universalCollections.isEmpty
            && universalChannels.isEmpty
            && universalArticles.isEmpty
            && universalProfiles.isEmpty
            && universalTags.isEmpty

        if universalLoading && isEmptyAll {
            ProgressView("Ищем по всем разделам…")
                .frame(maxWidth: .infinity, minHeight: 240)
        } else if let universalError, isEmptyAll {
            ErrorRetryView(message: universalError) {
                Task { await performUniversalSearch(query: query, force: true) }
            }
            .padding(.horizontal, 16)
        } else if isEmptyAll {
            scopedEmptyView
        } else {
            if !universalTags.isEmpty {
                tagsSection(universalTags)
            }
            if !universalReleases.isEmpty {
                universalSectionHeader(title: "Релизы", scope: .releases)
                ReleaseGrid(releases: Array(universalReleases.prefix(6)))
            }
            if !universalCollections.isEmpty {
                universalSectionHeader(title: "Коллекции", scope: .collections)
                VStack(spacing: 10) {
                    ForEach(universalCollections.prefix(4)) { collection in
                        collectionRow(collection)
                    }
                }
                .padding(.horizontal, 16)
            }
            if !universalChannels.isEmpty {
                universalSectionHeader(title: "Каналы и блоги", scope: .channels)
                VStack(spacing: 10) {
                    ForEach(universalChannels.prefix(4)) { channel in
                        channelRow(channel)
                    }
                }
                .padding(.horizontal, 16)
            }
            if !universalArticles.isEmpty {
                universalSectionHeader(title: "Записи в ленте", scope: .articles)
                VStack(spacing: 12) {
                    ForEach(universalArticles.prefix(4)) { article in
                        NavigationLink(value: AppRoute.article(article.id)) {
                            CommunityArticleRowCard(article: article)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            if !universalProfiles.isEmpty {
                universalSectionHeader(title: "Пользователи", scope: .profiles)
                VStack(spacing: 10) {
                    ForEach(universalProfiles.prefix(5)) { profile in
                        profileRow(profile)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func universalSectionHeader(title: String, scope: SearchScope) -> some View {
        HStack {
            Text(title)
                .font(.title3.weight(.bold))
            Spacer()
            Button {
                environment.router.searchScope = scope
            } label: {
                HStack(spacing: 4) {
                    Text("Все")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    // MARK: - Scoped Search

    private func performScopedSearch(query: String, scope: SearchScope, debounce: Bool) async {
        scopedError = nil
        scopedNextPage = 1
        scopedHasMore = false
        guard !query.isEmpty else {
            scopedProfiles = []
            scopedCollections = []
            scopedArticles = []
            scopedChannels = []
            scopedTags = []
            scopedLoading = false
            return
        }
        if debounce {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
        }
        scopedLoading = true
        defer { scopedLoading = false }
        do {
            switch scope {
            case .all, .releases:
                break
            case .profiles:
                let page = try await environment.api.searchProfiles(query: query, page: 0)
                guard !Task.isCancelled else { return }
                scopedProfiles = page.content
                scopedHasMore = !page.content.isEmpty
            case .collections:
                let page = try await environment.api.searchCollections(query: query, page: 0)
                guard !Task.isCancelled else { return }
                scopedCollections = page.content
                scopedHasMore = !page.content.isEmpty
            case .articles:
                let feed = try await environment.api.searchFeed(
                    query: query,
                    searchBy: query.hasPrefix("#") ? 1 : 0,
                    page: 0
                )
                guard !Task.isCancelled else { return }
                scopedTags = feed.tags?.content ?? []
                scopedChannels = Self.uniqueChannels((feed.channels?.content ?? []) + (feed.blogs?.content ?? []))
                let items = CommunityViewModel.unique((feed.articles?.content ?? []).filter { !$0.isDeleted })
                scopedArticles = items
                scopedHasMore = !(feed.articles?.content.isEmpty ?? true)
            case .channels:
                let page = try await environment.api.searchChannels(query: query, page: 0)
                guard !Task.isCancelled else { return }
                scopedChannels = Self.uniqueChannels(page.content)
                scopedHasMore = !page.content.isEmpty
            }
        } catch {
            if !(error is CancellationError) && !Task.isCancelled {
                scopedError = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMoreScoped(query: String, scope: SearchScope) async {
        guard !scopedLoading, !scopedLoadingMore, scopedHasMore, !query.isEmpty else { return }
        scopedLoadingMore = true
        defer { scopedLoadingMore = false }
        let pageNumber = scopedNextPage
        do {
            switch scope {
            case .all, .releases:
                break
            case .profiles:
                let page = try await environment.api.searchProfiles(query: query, page: pageNumber)
                let existing = Set(scopedProfiles.map(\.id))
                let fresh = page.content.filter { !existing.contains($0.id) }
                scopedProfiles.append(contentsOf: fresh)
                scopedNextPage = pageNumber + 1
                scopedHasMore = !fresh.isEmpty
            case .collections:
                let page = try await environment.api.searchCollections(query: query, page: pageNumber)
                let existing = Set(scopedCollections.map(\.id))
                let fresh = page.content.filter { !existing.contains($0.id) }
                scopedCollections.append(contentsOf: fresh)
                scopedNextPage = pageNumber + 1
                scopedHasMore = !fresh.isEmpty
            case .articles:
                let feed = try await environment.api.searchFeed(
                    query: query,
                    searchBy: query.hasPrefix("#") ? 1 : 0,
                    page: pageNumber
                )
                let incoming = (feed.articles?.content ?? []).filter { !$0.isDeleted }
                let before = scopedArticles.count
                scopedArticles = CommunityViewModel.unique(scopedArticles + incoming)
                scopedNextPage = pageNumber + 1
                scopedHasMore = !incoming.isEmpty && scopedArticles.count > before
            case .channels:
                let page = try await environment.api.searchChannels(query: query, page: pageNumber)
                let before = scopedChannels.count
                scopedChannels = Self.uniqueChannels(scopedChannels + page.content)
                scopedNextPage = pageNumber + 1
                scopedHasMore = !page.content.isEmpty && scopedChannels.count > before
            }
        } catch {
            scopedHasMore = false
        }
    }

    @ViewBuilder
    private func scopedResults(query: String, scope: SearchScope) -> some View {
        if scopedLoading {
            ProgressView().frame(maxWidth: .infinity, minHeight: 240)
        } else if let scopedError {
            ErrorRetryView(message: scopedError) {
                Task { await performScopedSearch(query: query, scope: scope, debounce: false) }
            }
            .padding(.horizontal, 16)
        } else {
            switch scope {
            case .all, .releases:
                EmptyView()
            case .profiles:
                if scopedProfiles.isEmpty {
                    scopedEmptyView
                } else {
                    VStack(spacing: 10) {
                        ForEach(scopedProfiles) { profile in
                            profileRow(profile)
                        }
                    }
                    .padding(.horizontal, 16)
                    scopedPaginationFooter(query: query, scope: scope)
                }
            case .collections:
                if scopedCollections.isEmpty {
                    scopedEmptyView
                } else {
                    VStack(spacing: 10) {
                        ForEach(scopedCollections) { collection in
                            collectionRow(collection)
                        }
                    }
                    .padding(.horizontal, 16)
                    scopedPaginationFooter(query: query, scope: scope)
                }
            case .articles:
                if scopedTags.isEmpty && scopedChannels.isEmpty && scopedArticles.isEmpty {
                    scopedEmptyView
                } else {
                    if !scopedTags.isEmpty {
                        tagsSection(scopedTags)
                    }
                    if !scopedChannels.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Каналы и блоги")
                                .font(.headline)
                                .padding(.horizontal, 16)
                            VStack(spacing: 10) {
                                ForEach(scopedChannels.prefix(4)) { channel in
                                    channelRow(channel)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    if !scopedArticles.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            if !scopedChannels.isEmpty || !scopedTags.isEmpty {
                                Text("Записи")
                                    .font(.headline)
                                    .padding(.horizontal, 16)
                            }
                            VStack(spacing: 12) {
                                ForEach(scopedArticles) { article in
                                    NavigationLink(value: AppRoute.article(article.id)) {
                                        CommunityArticleRowCard(article: article)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        scopedPaginationFooter(query: query, scope: scope)
                    }
                }
            case .channels:
                if scopedChannels.isEmpty {
                    scopedEmptyView
                } else {
                    VStack(spacing: 10) {
                        ForEach(scopedChannels) { channel in
                            channelRow(channel)
                        }
                    }
                    .padding(.horizontal, 16)
                    scopedPaginationFooter(query: query, scope: scope)
                }
            }
        }
    }

    @ViewBuilder
    private func scopedPaginationFooter(query: String, scope: SearchScope) -> some View {
        if scopedLoadingMore {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } else if scopedHasMore {
            Color.clear
                .frame(height: 1)
                .onAppear {
                    Task { await loadMoreScoped(query: query, scope: scope) }
                }
        }
    }

    private func tagsSection(_ tags: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Хэштеги")
                .font(.headline)
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.self) { rawTag in
                        let clean = rawTag.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                        Button {
                            environment.openSearch(query: "#\(clean)", scope: .articles)
                        } label: {
                            Text("#\(clean)")
                                .anixraTagChip()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func profileRow(_ profile: ProfileSnippet) -> some View {
        NavigationLink(value: AppRoute.profile(profile.id)) {
            HStack(spacing: 12) {
                ProfileAvatar(url: profile.avatarURL, size: 44)
                Text(profile.login)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private func collectionRow(_ collection: ProfileCollection) -> some View {
        NavigationLink(value: AppRoute.collection(collection.id)) {
            HStack(spacing: 12) {
                PosterImage(url: collection.imageURL)
                    .frame(width: 48, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(collection.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text("\(collection.releaseCount) тайтлов · ★ \(collection.favoritesCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private func channelRow(_ channel: FeedChannel) -> some View {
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
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text("\(channel.subscriberCount.formatted()) подписчиков · \(channel.articleCount) записей")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(12)
            .anixraCardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
    }

    private static func uniqueChannels(_ channels: [FeedChannel]) -> [FeedChannel] {
        var seen = Set<Int>()
        return channels.filter { seen.insert($0.id).inserted }
    }

    nonisolated private static func safeCall<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async -> Result<T, Error> {
        do {
            return .success(try await operation())
        } catch {
            return .failure(error)
        }
    }

    private var scopedEmptyView: some View {
        ContentUnavailableView {
            Label("Ничего не найдено", systemImage: "magnifyingglass")
        } description: {
            Text("Попробуйте изменить запрос или переключить раздел поиска")
        } actions: {
            if environment.router.searchScope != .all {
                Button("Искать везде") {
                    environment.router.searchScope = .all
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func results(_ model: SearchViewModel) -> some View {
        if (model.phase == .idle || model.phase.isLoading), model.releases.isEmpty {
            skeleton
        } else if case .failed(let message) = model.phase, model.releases.isEmpty {
            ErrorRetryView(message: message) { Task { await model.refresh() } }
                .padding(.horizontal, 16)
        } else if model.phase == .empty {
            ContentUnavailableView(
                "Ничего не найдено",
                systemImage: "magnifyingglass",
                description: Text(model.trimmedQuery.isEmpty
                    ? "Попробуйте изменить фильтры"
                    : "Попробуйте изменить запрос")
            )
            .frame(maxWidth: .infinity, minHeight: 260)
            .padding(.horizontal, 16)
        } else {
            if let message = model.errorMessage {
                VStack(spacing: 8) {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Color.secondary)
                    Button("Повторить обновление") { Task { await model.refresh() } }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            }
            ReleaseGrid(releases: model.releases)
            if model.isRefreshing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Обновляем…").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            } else if model.isLoadingMore {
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
            } else if model.releases.isEmpty {
                EmptyView()
            } else {
                Color.clear
                    .frame(height: 1)
                    .onAppear { Task { await model.loadMore() } }
            }
        }
    }

    private var skeleton: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Поиск")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .padding(.horizontal, 16)
    }
}

// MARK: - Filters

/// Reorganized from one long scroll of every control into compact blocks:
/// the essentials are always visible, and the heavy lists (years, the ~90
/// genres, the dubber directory) live in collapsible disclosures so the sheet
/// no longer overflows.
///
/// The sheet edits its own draft. Nothing reaches the applied filter until
/// "Применить"; closing or "Сбросить" cannot change what the feed shows.
struct FiltersView: View {
    let model: SearchViewModel
    let apply: (FilterRequest) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var draft: FilterRequest
    @State private var showYears = false
    @State private var showGenres = false
    @State private var showDubberPicker = false
    @State private var showStudioPicker = false

    init(model: SearchViewModel, initialFilter: FilterRequest? = nil, apply: @escaping (FilterRequest) -> Void) {
        self.model = model
        self.apply = apply
        _draft = State(initialValue: initialFilter ?? model.filter)
        _showGenres = State(initialValue:
            ProcessInfo.processInfo.environment["ANIXRA_OPEN_GENRES"] == "1"
        )
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    basicsSection
                    detailsSection
                    yearsSection
                    rangesSection
                    genresSection
                        .id("filters-genres")
                    ageRatingsSection
                    exclusionsSection
                    dubbersSection
                }
                .task {
                    // CI aid: on large text the expanded genres section starts
                    // below the fold, so scroll it into the screenshot frame.
                    guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_GENRES"] == "1" else { return }
                    try? await Task.sleep(for: .milliseconds(600))
                    withAnimation {
                        proxy.scrollTo("filters-genres", anchor: .top)
                    }
                }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") { draft = FilterRequest() }
                        .disabled(draft == FilterRequest())
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Применить") { apply(draft) }
                        .disabled(!draft.hasValidYearRange || !hasValidRanges)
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
                    selection: $draft.types,
                    retry: { Task { await model.loadDirectory() } }
                )
            }
            .sheet(isPresented: $showStudioPicker) {
                StudioPickerSheet(selection: $draft.studio)
            }
        }
        .presentationDetents([.large])
    }

    private var basicsSection: some View {
        Section {
            FilterMenuRow(
                title: "Статус",
                selection: $draft.statusId,
                display: statusLabel,
                options: [
                    ("Любой", nil),
                    ("Выходит", 2),
                    ("Завершён", 1),
                    ("Анонс", 3)
                ]
            )
            FilterMenuRow(
                title: "Тип",
                selection: $draft.categoryId,
                display: typeLabel,
                options: [
                    ("Любой", nil),
                    ("Сериал", 1),
                    ("Фильм", 2),
                    ("OVA", 3),
                    ("Дорама", 4)
                ]
            )
            FilterMenuRow(
                title: "Сортировка",
                selection: $draft.sort,
                display: sortLabel,
                options: FilterCatalog.sortOptions.map { ($0.title, $0.id) }
            )
        } header: {
            Text("Основное")
        } footer: {
            Text("Фильтры очищают запрос.")
        }
    }

    private var statusLabel: String {
        switch draft.statusId {
        case 2: return "Выходит"
        case 1: return "Завершён"
        case 3: return "Анонс"
        default: return "Любой"
        }
    }

    private var typeLabel: String {
        switch draft.categoryId {
        case 1: return "Сериал"
        case 2: return "Фильм"
        case 3: return "OVA"
        case 4: return "Дорама"
        default: return "Любой"
        }
    }

    private var sortLabel: String {
        FilterCatalog.sortLabel(for: draft.sort)
    }

    private var seasonLabel: String {
        switch draft.season {
        case 1: return "Зима"
        case 2: return "Весна"
        case 3: return "Лето"
        case 4: return "Осень"
        default: return "Любой"
        }
    }

    private var yearsSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showYears) {
                LabeledContent("Год от") {
                    TextField("—", text: startYearText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
                LabeledContent("Год до") {
                    TextField("—", text: endYearText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                }
                if !draft.hasValidYearRange {
                    Text("Начальный год должен быть не позже конечного")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                FilterMenuRow(
                    title: "Сезон",
                    selection: $draft.season,
                    display: seasonLabel,
                    options: [
                        ("Любой", nil),
                        ("Зима", 1),
                        ("Весна", 2),
                        ("Лето", 3),
                        ("Осень", 4)
                    ]
                )
            } label: {
                FilterDisclosureLabel(title: "Годы и сезон", summary: yearSummary)
            }
        }
    }

    private var genresSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showGenres) {
                FilterMenuRow(
                    title: "Совпадение",
                    selection: $draft.genresMode,
                    display: genresModeLabel,
                    options: [
                        ("По умолчанию", nil),
                        ("Все жанры", 0),
                        ("Любой из выбранных", 1)
                    ]
                )
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Исключить выбранные")
                            .fixedSize(horizontal: false, vertical: true)
                        Toggle("Исключить выбранные", isOn: $draft.isGenresExcludeModeEnabled)
                            .labelsHidden()
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Toggle(
                        "Исключить выбранные",
                        isOn: $draft.isGenresExcludeModeEnabled
                    )
                }
                // The genre grid does not fit a List row: it would be laid out
                // at the row's ideal width and clipped by the disclosure.
                GenreSelector(selected: $draft.genres)
                    .padding(.vertical, 4)
                    .listRowInsets(EdgeInsets())
            } label: {
                FilterDisclosureLabel(title: "Жанры", summary: genresSummary)
            }
        } footer: {
            Text("Жанров: \(draft.genres.count). Список открывается по нажатию.")
        }
    }

    private var detailsSection: some View {
        Section {
            FilterMenuRow(
                title: "Страна",
                selection: $draft.country,
                display: draft.country ?? "Неважно",
                options: [("Неважно", nil)] + FilterCatalog.countries.map { ($0, Optional($0)) }
            )
            Button {
                showStudioPicker = true
            } label: {
                HStack(spacing: 12) {
                    Text("Студия")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(draft.studio ?? "Неважно")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            FilterMenuRow(
                title: "Первоисточник",
                selection: $draft.source,
                display: draft.source ?? "Неважно",
                options: [("Неважно", nil)] + FilterCatalog.sources.map { ($0, Optional($0)) }
            )
        } header: {
            Text("Страна, студия, источник")
        }
    }

    private var rangesSection: some View {
        Section("Серии и длительность") {
            LabeledContent("Серий от") {
                TextField("—", text: episodesFromText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Серий до") {
                TextField("—", text: episodesToText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Длит. от, мин") {
                TextField("—", text: durationFromText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Длит. до, мин") {
                TextField("—", text: durationToText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            if !hasValidRanges {
                Text("Начало диапазона должно быть не позже конца")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var ageRatingsSection: some View {
        Section {
            ForEach([(1, "0+"), (2, "6+"), (3, "12+"), (4, "16+"), (5, "18+")], id: \.0) { rating in
                Toggle(rating.1, isOn: Binding(
                    get: { draft.ageRatings.contains(rating.0) },
                    set: { on in
                        if on, !draft.ageRatings.contains(rating.0) { draft.ageRatings.append(rating.0) }
                        if !on { draft.ageRatings.removeAll { $0 == rating.0 } }
                    }
                ))
            }
        } header: {
            Text("Возрастной рейтинг")
        } footer: {
            Text("Показывать релизы с выбранным возрастным рейтингом.")
        }
    }

    private var exclusionsSection: some View {
        Section {
            ForEach(BookmarkStatus.allCases) { status in
                Toggle(status.title, isOn: Binding(
                    get: { draft.profileListExclusions.contains(status.rawValue) },
                    set: { on in
                        if on, !draft.profileListExclusions.contains(status.rawValue) { draft.profileListExclusions.append(status.rawValue) }
                        if !on { draft.profileListExclusions.removeAll { $0 == status.rawValue } }
                    }
                ))
            }
        } header: {
            Text("Исключить из выдачи списки")
        } footer: {
            Text("Исключит релизы, которые уже есть в выбранных списках закладок.")
        }
    }

    private var genresModeLabel: String {
        switch draft.genresMode {
        case 0: return "Все жанры"
        case 1: return "Любой из выбранных"
        default: return "По умолчанию"
        }
    }

    private var hasValidRanges: Bool {
        if let from = draft.episodesFrom, let to = draft.episodesTo, from > to { return false }
        if let from = draft.episodeDurationFrom, let to = draft.episodeDurationTo, from > to { return false }
        return true
    }

    private var episodesFromText: Binding<String> {
        Binding(
            get: { draft.episodesFrom.map(String.init) ?? "" },
            set: { draft.episodesFrom = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var episodesToText: Binding<String> {
        Binding(
            get: { draft.episodesTo.map(String.init) ?? "" },
            set: { draft.episodesTo = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var durationFromText: Binding<String> {
        Binding(
            get: { draft.episodeDurationFrom.map(String.init) ?? "" },
            set: { draft.episodeDurationFrom = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var durationToText: Binding<String> {
        Binding(
            get: { draft.episodeDurationTo.map(String.init) ?? "" },
            set: { draft.episodeDurationTo = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var dubbersSection: some View {
        Section("Озвучки") {
            Button {
                showDubberPicker = true
            } label: {
                HStack(spacing: 12) {
                    Text(dubbersButtonTitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !draft.types.isEmpty {
                        Text("\(draft.types.count)")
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
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var dubbersButtonTitle: String {
        if model.dubbersLoading, model.dubbers.isEmpty { return "Загрузка списка…" }
        if let error = model.dubbersError, model.dubbers.isEmpty { return error }
        let total = model.dubbers.isEmpty ? "озвучек" : "из \(model.dubbers.count) озвучек"
        return draft.types.isEmpty ? "Выбрать \(total)" : "Выбрано озвучек: \(draft.types.count)"
    }

    private var yearSummary: String {
        let from = draft.startYear.map(String.init)
        let to = draft.endYear.map(String.init)
        switch (from, to) {
        case let (f?, t?): return "\(f)–\(t)"
        case let (f?, nil): return "с \(f)"
        case let (nil, t?): return "до \(t)"
        default: return ""
        }
    }

    private var genresSummary: String {
        draft.genres.isEmpty ? "" : "\(draft.genres.count) выбрано"
    }

    private var startYearText: Binding<String> {
        Binding(
            get: { draft.startYear.map(String.init) ?? "" },
            set: { draft.startYear = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var endYearText: Binding<String> {
        Binding(
            get: { draft.endYear.map(String.init) ?? "" },
            set: { draft.endYear = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }
}

/// The label of a disclosure row. It wraps instead of pushing the chevron and
/// the summary off a narrow screen with a large Dynamic Type size.
private struct FilterDisclosureLabel: View {
    let title: String
    let summary: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Text(title)
                Spacer(minLength: 8)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.primary)
    }
}

private struct FilterMenuRow<T: Hashable>: View {
    let title: String
    @Binding var selection: T
    let display: String
    let options: [(label: String, value: T)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.subheadline)
                Spacer(minLength: 8)
                valueMenu
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                HStack {
                    valueMenu
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private var valueMenu: some View {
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(Color.secondary)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
            .frame(minHeight: 44, alignment: .trailing)
        }
    }
}

private struct GenreFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            let itemWidth = min(size.width, width)
            if x > 0 && x + spacing + itemWidth > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += (x > 0 ? spacing : 0) + itemWidth
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let itemWidth = min(size.width, bounds.width)
            if x > bounds.minX && x + spacing + itemWidth > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: itemWidth, height: size.height)
            )
            rowHeight = max(rowHeight, size.height)
            x += itemWidth + spacing
        }
    }
}

private struct StudioPickerSheet: View {
    @Binding var selection: String?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filteredStudios: [String] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return FilterCatalog.studios }
        return FilterCatalog.studios.filter { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    selection = nil
                    dismiss()
                } label: {
                    HStack {
                        Text("Неважно")
                            .foregroundStyle(.primary)
                        Spacer()
                        if selection == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.indigo)
                        }
                    }
                }
                ForEach(filteredStudios, id: \.self) { studio in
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
                                    .foregroundStyle(.indigo)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Поиск студии")
            .navigationTitle("Студия")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

private struct GenreSelector: View {
    @Binding var selected: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(FilterCatalog.genreGroups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                    GenreFlowLayout(spacing: 8) {
                        ForEach(group.genres, id: \.self) { genre in
                            Button {
                                if selected.contains(genre) {
                                    selected.removeAll { $0 == genre }
                                } else {
                                    selected.append(genre)
                                }
                            } label: {
                                Text(genre)
                                    .font(.caption)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .frame(minHeight: 44)
                                    .padding(.horizontal, 10)
                                    .background(selected.contains(genre) ? Color.indigo : Color(uiColor: .secondarySystemFill))
                                    .foregroundStyle(selected.contains(genre) ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(genre) ? .isSelected : [])
                        }
                    }
                }
            }
        }
    }
}
