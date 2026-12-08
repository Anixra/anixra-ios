import SwiftUI
import UIKit

enum HomeSection: String, CaseIterable, Identifiable {
    case custom, anime, donghua, latest, ongoing, announced, completed, movies, ova, schedule

    var id: String { rawValue }

    var title: String {
        switch self {
        case .custom: "Моя вкладка"
        case .anime: "Аниме"
        case .donghua: "Дунхуа"
        case .latest: "Последнее"
        case .ongoing: "Онгоинги"
        case .announced: "Анонсы"
        case .completed: "Завершённые"
        case .movies: "Фильмы"
        case .ova: "OVA"
        case .schedule: "Расписание"
        }
    }

    /// Anixart `status_id` values. They are filter values, not category ids:
    /// 1 = completed, 2 = ongoing, 3 = announced. `nil` + sort 0 = latest.
    var statusId: Int? {
        switch self {
        case .completed: 1
        case .ongoing: 2
        case .announced: 3
        default: nil
        }
    }

    /// `category_id`: 2 = film, 3 = OVA (same values as the filter sheet).
    var categoryId: Int? {
        switch self {
        case .movies: 2
        case .ova: 3
        default: nil
        }
    }

    /// Origin, verified live 03.12.2026: `country=Япония` returns only Japan,
    /// `country=Китай` only China (both category 1). No invented category id.
    var country: String? {
        switch self {
        case .anime: "Япония"
        case .donghua: "Китай"
        default: nil
        }
    }
}

enum FeedPhase: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
}

struct FeedSnapshot: Sendable {
    var releases: [AnimeRelease] = []
    var phase: FeedPhase = .idle
    var nextPage = 0
    var hasMore = true
    var isLoadingMore = false
    var loadMoreError: String?
    var anchor: Int?
    var generation = 0
}

@Observable
@MainActor
final class HomeViewModel {
    /// A verified page of `/filter/{page}` holds 25 releases.
    static let pageSize = 25
    private static let requestTimeout: Double = 30

    var section: HomeSection
    /// Saved filter behind "Моя вкладка"; nil means the tab is not configured.
    var customFilter: FilterRequest?
    private(set) var feeds: [HomeSection: FeedSnapshot] = [:]
    private(set) var schedule: ScheduleResponse?
    private(set) var schedulePhase: FeedPhase = .idle

    private let api: any CatalogAPI

    init(api: any CatalogAPI, initialSection: HomeSection = .latest, customFilter: FilterRequest? = nil) {
        self.api = api
        self.section = initialSection
        self.customFilter = customFilter
    }

    func setCustomFilter(_ filter: FilterRequest?) {
        customFilter = filter
        feeds[.custom] = FeedSnapshot()
    }

    // MARK: - Reads for the view

    func releases(for section: HomeSection) -> [AnimeRelease] {
        feeds[section]?.releases ?? []
    }

    func phase(for section: HomeSection) -> FeedPhase {
        if section == .schedule { return schedulePhase }
        return feeds[section]?.phase ?? .idle
    }

    func hasMore(for section: HomeSection) -> Bool {
        feeds[section]?.hasMore ?? false
    }

    func isLoadingMore(for section: HomeSection) -> Bool {
        feeds[section]?.isLoadingMore ?? false
    }

    func loadMoreError(for section: HomeSection) -> String? {
        feeds[section]?.loadMoreError
    }

    func anchor(for section: HomeSection) -> Int? {
        feeds[section]?.anchor
    }

    func setAnchor(_ id: Int?, for section: HomeSection) {
        guard feeds[section] != nil else { return }
        feeds[section]?.anchor = id
    }

    // MARK: - Loading

    /// Called on first appearance and whenever a section becomes active. It only
    /// starts a request for an untouched section, so a SwiftUI re-render never
    /// reloads data the user has already scrolled through.
    func ensureLoaded() async {
        if section == .schedule {
            if schedulePhase == .idle { await loadSchedule() }
            return
        }
        if phase(for: section) == .idle {
            await load()
        }
    }

    /// Loads page 0 of the active section. `refresh` mirrors pull-to-refresh:
    /// old items are dropped and the first page is fetched again.
    func load(refresh: Bool = false) async {
        if section == .schedule {
            await loadSchedule(refresh: refresh)
            return
        }
        if section == .custom, customFilter == nil {
            // An unconfigured custom tab is an explicit empty state, not a
            // request for the whole catalog: the view explains it and offers
            // "Настроить" instead of loading with a default filter.
            var feed = feeds[.custom] ?? FeedSnapshot()
            feed.phase = .empty
            feeds[.custom] = feed
            return
        }

        let target = section
        var feed = feeds[target] ?? FeedSnapshot()
        if feed.phase == .loading && !refresh { return }

        // Bumping the generation makes every older in-flight response a no-op.
        feed.generation += 1
        let generation = feed.generation
        feed.phase = .loading
        // Pull-to-refresh keeps the current items on screen until the fresh
        // first page arrives; a cold load starts from an empty grid.
        if !refresh { feed.releases = [] }
        feed.nextPage = 0
        feed.hasMore = true
        feed.isLoadingMore = false
        feed.loadMoreError = nil
        feeds[target] = feed

        let request = Self.filter(for: target, customFilter: customFilter)
        let api = self.api
        let startedAt = Date()
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.filter(request, page: 0)
            }
            guard feeds[target]?.generation == generation else {
                AnixraLog.catalog.debug("feed section=\(target.rawValue, privacy: .public) page=0 stale")
                return
            }
            let unique = Self.unique(result.content)
            var current = feeds[target] ?? FeedSnapshot()
            current.releases = unique
            current.nextPage = 1
            current.hasMore = Self.hasMore(
                received: result.content.count,
                added: unique.count,
                nextPage: 1,
                totalPageCount: result.totalPageCount,
                totalCount: result.totalCount
            )
            current.phase = unique.isEmpty ? .empty : .loaded
            feeds[target] = current
            AnixraLog.catalog.debug("""
            feed section=\(target.rawValue, privacy: .public) page=0 \
            status_id=\(target.statusId ?? -1, privacy: .public) \
            count=\(result.content.count, privacy: .public) unique=\(unique.count, privacy: .public) \
            total=\(result.totalCount, privacy: .public) pages=\(result.totalPageCount, privacy: .public) \
            current=\(result.currentPage, privacy: .public) has_more=\(current.hasMore, privacy: .public) \
            ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public)
            """)
        } catch {
            guard feeds[target]?.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                feeds[target]?.phase = .idle
                return
            }
            let message = descriptiveMessage(for: error)
            if let existing = feeds[target], !existing.releases.isEmpty {
                feeds[target]?.phase = .loaded
                feeds[target]?.loadMoreError = message
            } else {
                feeds[target]?.phase = .failed(message)
            }
            AnixraLog.catalog.error("feed section=\(target.rawValue, privacy: .public) page=0 failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func loadMore() async {
        let target = section
        guard target != .schedule,
              var feed = feeds[target],
              feed.phase == .loaded,
              feed.hasMore,
              !feed.isLoadingMore else { return }

        let generation = feed.generation
        let page = feed.nextPage
        feed.isLoadingMore = true
        feed.loadMoreError = nil
        feeds[target] = feed

        let request = Self.filter(for: target, customFilter: customFilter)
        let api = self.api
        let startedAt = Date()
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.filter(request, page: page)
            }
            guard feeds[target]?.generation == generation else {
                AnixraLog.catalog.debug("feed section=\(target.rawValue, privacy: .public) page=\(page, privacy: .public) stale")
                return
            }
            var current = feeds[target] ?? FeedSnapshot()
            let existing = Set(current.releases.map(\.id))
            let fresh = result.content.filter { !existing.contains($0.id) }
            current.releases.append(contentsOf: fresh)
            current.nextPage = page + 1
            current.isLoadingMore = false
            current.hasMore = Self.hasMore(
                received: result.content.count,
                added: fresh.count,
                nextPage: page + 1,
                totalPageCount: result.totalPageCount,
                totalCount: result.totalCount
            )
            feeds[target] = current
            AnixraLog.catalog.debug("""
            feed-more section=\(target.rawValue, privacy: .public) page=\(page, privacy: .public) \
            count=\(result.content.count, privacy: .public) added=\(fresh.count, privacy: .public) \
            total_items=\(current.releases.count, privacy: .public) has_more=\(current.hasMore, privacy: .public) \
            ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public)
            """)
        } catch {
            guard feeds[target]?.generation == generation else { return }
            feeds[target]?.isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            feeds[target]?.loadMoreError = descriptiveMessage(for: error)
            AnixraLog.catalog.error("feed-more section=\(target.rawValue, privacy: .public) page=\(page, privacy: .public) failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    func refresh() async {
        await load(refresh: true)
    }

    private func loadSchedule(refresh: Bool = false) async {
        if schedulePhase == .loading && !refresh { return }
        if refresh { schedule = nil }
        schedulePhase = .loading
        let startedAt = Date()
        let api = self.api
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.schedule()
            }
            schedule = result
            schedulePhase = .loaded
            AnixraLog.catalog.debug("schedule loaded ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public)")
        } catch {
            if error is CancellationError || Task.isCancelled {
                schedulePhase = .idle
                return
            }
            schedulePhase = .failed(descriptiveMessage(for: error))
            AnixraLog.catalog.error("schedule failed error=\(String(describing: type(of: error)), privacy: .public)")
        }
    }

    // MARK: - Pure rules (unit tested)

    static func filter(for section: HomeSection, customFilter: FilterRequest? = nil) -> FilterRequest {
        if section == .custom {
            return customFilter ?? FilterRequest()
        }
        var filter = FilterRequest()
        filter.statusId = section.statusId
        filter.categoryId = section.categoryId
        filter.country = section.country
        filter.sort = 0
        return filter
    }

    static func unique(_ releases: [AnimeRelease]) -> [AnimeRelease] {
        var seen = Set<Int>()
        return releases.filter { seen.insert($0.id).inserted }
    }

    /// The live catalog mirror currently returns `total_page_count = 0` and
    /// `current_page = 0` even when page 1+ has content, and echoes the page
    /// size in `total_count`. The stop rule therefore treats those fields as
    /// hints: a short page, an empty page or a page with no new ids is the
    /// authoritative end of the feed.
    static func hasMore(
        received: Int,
        added: Int,
        nextPage: Int,
        totalPageCount: Int,
        totalCount: Int
    ) -> Bool {
        if received == 0 || added == 0 { return false }
        if received < pageSize { return false }
        if totalPageCount > 0 { return nextPage < totalPageCount }
        if totalCount > pageSize { return nextPage * pageSize < totalCount }
        return true
    }
}

struct HomeView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: HomeViewModel?
    @State private var visibleRelease: Int?
    @State private var showCustomFilters = false
    @Namespace private var sectionPillNamespace

    private var initialSection: HomeSection {
        ProcessInfo.processInfo.environment["ANIXRA_INITIAL_SECTION"]
            .flatMap(HomeSection.init(rawValue:)) ?? environment.home.defaultSection
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if environment.settings.showContinueWatchingOnHome, !resumeEntries.isEmpty {
                    continueRail(resumeEntries)
                }
                sectionPicker
                if let model {
                    content(model)
                        .transaction { $0.animation = nil }
                } else {
                    feedSkeleton
                }
            }
            .padding(.bottom, 20)
        }
        // Tracks the release at the top. Writing the bound id restores a
        // visited section to its saved position once its cached items are
        // laid out. A ScrollViewProxy is deliberately not used: it is not
        // Sendable, so capturing it in the `Task` used for a delayed scroll
        // is a Swift 6 strict-concurrency error.
        .scrollPosition(id: $visibleRelease)
        .refreshable { await model?.refresh() }
        .task {
            if model == nil {
                model = HomeViewModel(api: environment.api, initialSection: initialSection, customFilter: environment.home.customFilter)
            }
            await model?.ensureLoaded()
            await environment.notifications.refresh()
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            Task { await environment.notifications.refresh() }
        }
        .navigationTitle("Anixra")
        // iOS 26's inline-large title keeps the prominent title in the toolbar
        // instead of reserving the tall legacy large-title band, so the feed
        // starts right under the status area and stays consistent with Search.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.notifications) {
                    Image(systemName: environment.notifications.unread > 0 ? "bell.badge.fill" : "bell")
                }
                .accessibilityLabel(environment.notifications.unread > 0
                    ? "Уведомления, непрочитанных: \(environment.notifications.unread)"
                    : "Уведомления")
            }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.profile(nil)) {
                    ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                }
                .accessibilityLabel("Профиль")
            }
        }
        .sheet(isPresented: $showCustomFilters) {
            HomeCustomTabSheet(
                searchModel: environment.search,
                homePreferences: environment.home,
                onApplied: { updatedFilter, defaultSectionChanged in
                    model?.setCustomFilter(updatedFilter)
                    if let defaultSectionChanged {
                        select(defaultSectionChanged)
                    } else if updatedFilter != nil, let model {
                        if model.section != .custom {
                            select(.custom)
                        } else {
                            Task { await model.ensureLoaded() }
                        }
                    }
                }
            )
            .environment(environment)
        }
    }

    private func select(_ section: HomeSection) {
        guard let model, model.section != section else { return }
        // Save before the content changes; `visibleRelease` still belongs to the
        // old section until the new list lays out.
        model.setAnchor(visibleRelease, for: model.section)
        model.section = section
        // Only restore `visibleRelease` when the user had actually scrolled past
        // the first card; writing the first card's ID makes SwiftUI scroll it
        // to the top edge and push the header/chips off-screen.
        let saved = model.anchor(for: section)
        let firstRowIDs = Set(model.releases(for: section).prefix(2).map(\.id))
        if let saved, !firstRowIDs.contains(saved) {
            visibleRelease = saved
        } else {
            visibleRelease = nil
        }
        Task { await model.ensureLoaded() }
    }

    /// Continue rail: one canonical entry per release, newest first,
    /// capped at 5 cards on Home with a trailing card to open the full History tab.
    private var resumeEntries: [WatchRecord] {
        Array(environment.library.resumeEntries.prefix(5))
    }

    /// Formats the episode label without duplicating `"Серия N · N серия"` when
    /// the API's episode name is already just the episode number.
    nonisolated static func formattedEpisodeLabel(position: Int, name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Серия \(position)"
        }
        let lower = trimmed.lowercased()
        let posString = "\(position)"
        if lower == posString
            || lower == "\(posString) серия"
            || lower == "серия \(posString)"
            || lower == "\(posString) эпизод"
            || lower == "эпизод \(posString)"
            || lower == "episode \(posString)"
            || lower == "ep \(posString)"
            || lower == "ep. \(posString)" {
            return "Серия \(position)"
        }
        if lower.hasPrefix("серия \(posString)") || lower.hasPrefix("\(posString) серия") {
            return trimmed
        }
        return "Серия \(position) · \(trimmed)"
    }

    private func continueRail(_ entries: [WatchRecord]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Продолжить просмотр")
                    .font(.headline)
                Spacer()
                Button {
                    environment.router.pendingBookmarksMode = "history"
                    environment.router.tab = .bookmarks
                } label: {
                    HStack(spacing: 3) {
                        Text("История")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(entries) { record in
                        continueCard(record)
                    }
                    Button {
                        environment.router.pendingBookmarksMode = "history"
                        environment.router.tab = .bookmarks
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Text("Вся история")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .frame(width: 112, height: 88)
                        .anixraCardSurface(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func continueCard(_ record: WatchRecord) -> some View {
        let episodeLabel = Self.formattedEpisodeLabel(
            position: record.episode.position,
            name: record.episode.name
        )
        let timeLabel: String? = record.duration > 0
            ? "\(AnixraFormatters.clock(record.position)) / \(AnixraFormatters.clock(record.duration))"
            : nil
        return Button {
            // Direct resume: the main area opens Player 2.0 on the saved
            // episode; the player itself restores the canonical position.
            environment.playback.present(release: record.release, preferredEpisode: record.episode.position)
        } label: {
            HStack(spacing: 10) {
                PosterImage(url: record.release.imageURL)
                    .frame(width: 48, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.release.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(episodeLabel)
                            .lineLimit(1)
                        if let timeLabel {
                            Text("· \(timeLabel)")
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if let fraction = record.progressFraction, fraction > 0 {
                        ProgressView(value: fraction)
                            .tint(Color.accentColor)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "play.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }
            .padding(10)
            .frame(height: 88)
            .anixraCardSurface(cornerRadius: 14)
        }
        .buttonStyle(.plain)
        .containerRelativeFrame(.horizontal, count: 5, span: 4, spacing: 10)
        .accessibilityIdentifier("continue.\(record.release.id)")
        .contextMenu {
            NavigationLink(value: AppRoute.release(record.release.id)) {
                Label("Страница релиза", systemImage: "info.circle")
            }
            Button(role: .destructive) {
                environment.library.hideFromContinue(releaseID: record.release.id)
            } label: {
                Label("Убрать из продолжения", systemImage: "eye.slash")
            }
        }
    }

    private var sectionPicker: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    AnixraHaptics.light()
                    showCustomFilters = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Настроить Мою вкладку")

                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(HomeSection.allCases) { section in
                                let isSelected = model?.section == section
                                Button {
                                    AnixraHaptics.tabSwitch()
                                    if section == .schedule {
                                        environment.router.push(.schedule, on: .home)
                                    } else {
                                        select(section)
                                    }
                                } label: {
                                    Text(section == .custom ? environment.home.resolvedCustomTitle : section.title)
                                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)
                                        .padding(.horizontal, 13)
                                        .frame(height: 34)
                                        .contentShape(Capsule())
                                        .background {
                                            if isSelected {
                                                Capsule()
                                                    .fill(Color.primary.opacity(0.14))
                                                    .matchedGeometryEffect(id: "homeSectionPill", in: sectionPillNamespace)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .id(section)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(3)
                        .animation(.snappy(duration: 0.24), value: model?.section)
                    }
                    .frame(height: 40)
                    .clipShape(Capsule())
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .onChange(of: model?.section) { _, newSection in
                        guard let newSection else { return }
                        withAnimation(.snappy(duration: 0.28)) {
                            proxy.scrollTo(newSection, anchor: .center)
                        }
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            FestiveAttachedGarland(bulbCount: 10)
                .offset(y: 12)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func content(_ model: HomeViewModel) -> some View {
        if model.section == .schedule {
            scheduleContent(model)
        } else {
            feedContent(model)
        }
    }

    @ViewBuilder
    private func feedContent(_ model: HomeViewModel) -> some View {
        let section = model.section
        let releases = model.releases(for: section)
        let phase = model.phase(for: section)

        if releases.isEmpty {
            switch phase {
            case .idle, .loading:
                feedSkeleton
            case .failed(let message):
                ErrorRetryView(message: message) { Task { await model.refresh() } }
                    .frame(maxWidth: .infinity, minHeight: 520)
            case .empty:
                if section == .custom, model.customFilter == nil {
                    ContentUnavailableView {
                        Label("Моя вкладка не настроена", systemImage: "slider.horizontal.3")
                    } description: {
                        Text("Выберите статус, тип, жанры и другие параметры — вкладка покажет каталог именно по ним. Фильтр хранится только на этом устройстве.")
                    } actions: {
                        Button("Настроить") { showCustomFilters = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 520)
                } else {
                    ContentUnavailableView {
                        Label("Ничего нет", systemImage: "tray")
                    } description: {
                        Text("В разделе «\(section.title)» пока нет произведений")
                    } actions: {
                        Button("Обновить") { Task { await model.refresh() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 520)
                }
            case .loaded:
                EmptyView()
            }
        } else {
            ReleaseGrid(releases: releases)
            feedFooter(model, section: section)
        }
    }

    @ViewBuilder
    private func feedFooter(_ model: HomeViewModel, section: HomeSection) -> some View {
        if model.phase(for: section) == .loading {
            // Pull-to-refresh keeps the old grid visible; this row is the only
            // then-visible spinner, and it also stops the page sentinel from
            // firing while the first page is still in flight.
            HStack(spacing: 10) {
                ProgressView()
                Text("Обновляем…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        } else if model.isLoadingMore(for: section) {
            HStack(spacing: 10) {
                ProgressView()
                Text("Загружаем ещё…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        } else if let message = model.loadMoreError(for: section) {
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
        } else if model.hasMore(for: section) {
            // A zero-height sentinel: when it scrolls into view the next page
            // loads, and new rows are appended below the existing ones without
            // moving anything the user is already reading.
            Color.clear
                .frame(height: 1)
                .onAppear { Task { await model.loadMore() } }
        }
    }

    private var feedSkeleton: some View {
        Group {
            if environment.settings.releaseDisplayStyle == .list {
                LazyVStack(spacing: 10) {
                    ForEach(0..<8, id: \.self) { _ in
                        HStack(alignment: .top, spacing: 12) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(uiColor: .tertiarySystemFill))
                                .frame(width: 68, height: 98)
                            VStack(alignment: .leading, spacing: 8) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(uiColor: .tertiarySystemFill))
                                    .frame(maxWidth: 200, minHeight: 16, maxHeight: 16)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color(uiColor: .quaternarySystemFill))
                                    .frame(maxWidth: 130, minHeight: 12, maxHeight: 12)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)],
                    alignment: .leading,
                    spacing: 16
                ) {
                    ForEach(0..<8, id: \.self) { _ in
                        Color.clear
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .background(Color(uiColor: .tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(.white.opacity(0.06))
                            }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .accessibilityLabel("Загрузка каталога")
    }

    @ViewBuilder
    private func scheduleContent(_ model: HomeViewModel) -> some View {
        if let schedule = model.schedule {
            ScheduleView(schedule: schedule)
        } else {
            switch model.schedulePhase {
            case .failed(let message):
                ErrorRetryView(message: message) { Task { await model.refresh() } }
                    .frame(maxWidth: .infinity, minHeight: 520)
            case .empty:
                ContentUnavailableView("Расписание пусто", systemImage: "calendar")
                    .frame(maxWidth: .infinity, minHeight: 520)
            default:
                feedSkeleton
            }
        }
    }
}

struct ScheduleView: View {
    let schedule: ScheduleResponse
    @State private var weekday = Calendar.current.component(.weekday, from: Date())
    private let days = [
        (2, "Пн"), (3, "Вт"), (4, "Ср"), (5, "Чт"), (6, "Пт"), (7, "Сб"), (1, "Вс"),
    ]

    var body: some View {
        VStack(spacing: 18) {
            Picker("День недели", selection: $weekday) {
                ForEach(days, id: \.0) { day in
                    Text(day.1).tag(day.0)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            ReleaseGrid(releases: schedule.releases(for: weekday))
        }
    }
}
