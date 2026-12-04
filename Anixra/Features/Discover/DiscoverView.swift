import SwiftUI
import UIKit

@Observable
@MainActor
final class DiscoverViewModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private static let requestTimeout: Double = 30

    private(set) var hub: DiscoverHub?
    private(set) var topRated: [AnimeRelease] = []
    private(set) var phase: Phase = .idle
    private(set) var schedule: ScheduleResponse?
    private(set) var isLoadingRandom = false
    var actionError: String?
    private let api: AnixartAPIClient

    init(api: AnixartAPIClient) { self.api = api }

    /// `/schedule` for the quick action: one read, cached on the model, so
    /// reopening the sheet does not refetch.
    func loadSchedule() async {
        if schedule != nil { return }
        actionError = nil
        let api = self.api
        do {
            schedule = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.schedule()
            }
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            actionError = descriptiveMessage(for: error)
        }
    }

    /// `GET /release/random` — verified live 03.12.2026 (DOCS_API §16).
    func fetchRandom() async -> AnimeRelease? {
        guard !isLoadingRandom else { return nil }
        isLoadingRandom = true
        actionError = nil
        defer { isLoadingRandom = false }
        let api = self.api
        do {
            return try await withTimeout(seconds: Self.requestTimeout) {
                try await api.randomRelease()
            }
        } catch {
            if error is CancellationError || Task.isCancelled { return nil }
            actionError = descriptiveMessage(for: error)
            return nil
        }
    }

    func load(refresh: Bool = false) async {
        if phase == .loading, !refresh { return }
        phase = .loading
        let api = self.api
        do {
            async let hubTask = withTimeout(seconds: Self.requestTimeout) {
                try await api.discoverHub()
            }
            var topFilter = FilterRequest()
            topFilter.sort = 1
            async let topTask = try? api.filter(topFilter, page: 0)
            let response = try await hubTask
            hub = response
            if let topPage = await topTask {
                topRated = Array(topPage.content.prefix(15))
            }
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled {
                phase = hub == nil ? .idle : .loaded
                return
            }
            phase = .failed(descriptiveMessage(for: error))
        }
    }
}

/// The official "Обзор" tab. Everything comes from one guest-safe request,
/// `discover/hub`: watching now, recommendations, editorial banners, weekly
/// collections, discussed titles and recent comments.
struct DiscoverView: View {
    private enum Sheet: Identifiable {
        case auth(AuthMode)

        var id: String {
            switch self {
            case .auth(let mode): "auth-\(mode.rawValue)"
            }
        }
    }

    @Environment(AppEnvironment.self) private var environment
    @State private var model: DiscoverViewModel?
    @State private var showFilters = false
    @State private var sheet: Sheet?
    @State private var banner: DiscoverInteresting?
    @State private var showSchedule = false
    @State private var showCollections = false
    @State private var randomReleaseID: Int?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if let hub = model?.hub {
                    content(hub)
                } else if let phase = model?.phase, case .failed(let message) = phase {
                    ErrorRetryView(message: message) {
                        Task { await model?.load(refresh: true) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    ProgressView("Загрузка обзора")
                        .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .padding(.bottom, 24)
        }
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil { model = DiscoverViewModel(api: environment.api) }
            await model?.load()
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            // Recommendations arrive only with a token, so a fresh sign-in
            // must refill the hub instead of leaving the prompt behind.
            Task { await model?.load(refresh: true) }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Обзор")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            // Trailing only: a leading item is swallowed by the "…" overflow
            // once the inline-large title takes that slot on iOS 26.
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showFilters = true
                } label: {
                    Image(systemName: environment.search.activeFilterCount > 0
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
        .sheet(isPresented: $showFilters) {
            FiltersView(model: environment.search) { filter in
                showFilters = false
                Task {
                    environment.router.tab = .search
                    await environment.search.applyAndSearch(filter)
                }
            }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .auth(let mode):
                AuthView(initialMode: mode)
                    .environment(environment)
                    .environment(environment.session)
            }
        }
        .sheet(item: $banner) { item in
            BannerSheet(item: item)
        }
        .sheet(isPresented: $showSchedule) {
            NavigationStack {
                Group {
                    if let schedule = model?.schedule {
                        ScheduleView(schedule: schedule)
                    } else if let error = model?.actionError {
                        ErrorRetryView(message: error) { Task { await model?.loadSchedule() } }
                    } else {
                        ProgressView("Загрузка расписания")
                            .frame(maxWidth: .infinity, minHeight: 240)
                    }
                }
                .navigationTitle("Расписание")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Закрыть") { showSchedule = false }
                    }
                }
            }
            .task { await model?.loadSchedule() }
        }
        .sheet(isPresented: $showCollections) {
            CollectionsHubSheet(fallbackCollections: model?.hub?.collections ?? [])
                .environment(environment)
        }
        .navigationDestination(item: $randomReleaseID) { releaseID in
            ReleaseDetailView(releaseID: releaseID, allowsRandomRoll: true)
        }
    }

    @ViewBuilder
    private func content(_ hub: DiscoverHub) -> some View {
        if !hub.interesting.isEmpty {
            interestingRail(hub.interesting)
        }
        quickActions(hub)
        if !hub.watching.isEmpty {
            releaseRailHeader(title: "Смотрят сейчас", destination: DiscoverPagedFeedView(kind: .watching))
            releaseRailContent(hub.watching)
        }
        if let topRated = model?.topRated, !topRated.isEmpty {
            releaseRail(title: "Топ по рейтингу", releases: topRated)
        }
        if environment.session.isSignedIn {
            if !hub.recommendations.isEmpty {
                releaseRailHeader(title: "Рекомендации", destination: DiscoverPagedFeedView(kind: .recommendations))
                releaseRailContent(hub.recommendations)
            }
        } else {
            recommendationsPrompt
        }
        if !hub.collections.isEmpty {
            collectionsRail(hub.collections)
        }
        if !hub.discussing.isEmpty {
            discussedSection(hub.discussing)
        }
        if !hub.comments.isEmpty {
            commentsSection(hub.comments)
        }
    }

    /// The five quick actions from the DSC layout. Every one is wired to a
    /// verified contract: popular = filter sort 3, schedule = `/schedule`,
    /// collections = the hub collections by id, filter = the shared sheet,
    /// random = `/release/random`. No dead buttons.
    private func quickActions(_ hub: DiscoverHub) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        var top = FilterRequest()
                        top.sort = 1
                        Task {
                            environment.router.tab = .search
                            await environment.search.applyAndSearch(top)
                        }
                    } label: {
                        Label("Топ рейтинга", systemImage: "star.fill")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        var fresh = FilterRequest()
                        fresh.sort = 0
                        Task {
                            environment.router.tab = .search
                            await environment.search.applyAndSearch(fresh)
                        }
                    } label: {
                        Label("Новые серии", systemImage: "sparkles")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        var popular = FilterRequest()
                        popular.sort = 3
                        Task {
                            environment.router.tab = .search
                            await environment.search.applyAndSearch(popular)
                        }
                    } label: {
                        Label("Популярное", systemImage: "flame")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        showSchedule = true
                    } label: {
                        Label("Расписание", systemImage: "calendar")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        showCollections = true
                    } label: {
                        Label("Коллекции", systemImage: "square.stack")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        showFilters = true
                    } label: {
                        Label("Фильтр", systemImage: "line.3.horizontal.decrease.circle")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    Button {
                        Task {
                            if let release = await model?.fetchRandom() {
                                randomReleaseID = release.id
                            }
                        }
                    } label: {
                        Label(model?.isLoadingRandom == true ? "Загрузка…" : "Случайный", systemImage: "shuffle")
                            .anixraFilterChip()
                    }
                    .buttonStyle(.plain)
                    .disabled(model?.isLoadingRandom == true)
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            if let error = model?.actionError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
            }
        }
    }

    private func releaseRail(title: String, releases: [AnimeRelease]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(releases) { release in
                        ReleaseCard(release: release)
                            .frame(width: 132)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private var recommendationsPrompt: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 6) {
                Text("Рекомендации по вашему вкусу")
                    .font(.subheadline.weight(.semibold))
                Text("Anixart подбирает их по вашим спискам и оценкам. Войдите, чтобы увидеть подборку.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Войти") { sheet = .auth(.password) }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .anixraCardSurface(cornerRadius: 18)
        .padding(.horizontal, 16)
    }

    private func interestingRail(_ items: [DiscoverInteresting]) -> some View {
        let visible = items.filter { !$0.isHidden }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Интересное")
            if !visible.isEmpty {
                InterestingCarouselView(items: visible) { item in
                    banner = item
                }
            }
        }
    }

    private func collectionsRail(_ collections: [DiscoverCollection]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Коллекции недели")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(collections) { collection in
                        NavigationLink(value: AppRoute.collection(collection.id)) {
                            CollectionCard(
                                title: collection.title,
                                image: collection.imageURL,
                                releaseCount: collection.releaseCount
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func discussedSection(_ releases: [AnimeRelease]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Обсуждаемое сегодня")
            VStack(spacing: 8) {
                ForEach(Array(releases.prefix(5).enumerated()), id: \.element.id) { index, release in
                    NavigationLink(value: AppRoute.release(release.id)) {
                        HStack(spacing: 12) {
                            Text("\(index + 1)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(index == 0 ? Color.accentColor : .secondary)
                                .frame(width: 20, alignment: .center)
                            PosterImage(url: release.imageURL)
                                .frame(width: 48, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(release.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 6) {
                                    if let year = release.year, !year.isEmpty {
                                        Text(year)
                                    }
                                    if release.commentCount > 0 {
                                        Label("\(release.commentCount.formatted())", systemImage: "bubble.left")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(10)
                        .anixraCardSurface(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func commentsSection(_ comments: [ReleaseComment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Свежие комментарии")
            VStack(spacing: 10) {
                ForEach(comments.prefix(4)) { comment in
                    if let release = comment.release {
                        NavigationLink(value: AppRoute.release(release.id)) {
                            CommentCard(comment: comment)
                        }
                        .buttonStyle(.plain)
                    } else {
                        CommentCard(comment: comment)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func releaseRailHeader<Destination: View>(title: String, destination: Destination) -> some View {
        HStack {
            Text(title)
                .font(.title3.weight(.bold))
            Spacer()
            NavigationLink {
                destination
            } label: {
                HStack(spacing: 4) {
                    Text("Все")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 16)
    }

    private func releaseRailContent(_ releases: [AnimeRelease]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(releases) { release in
                    ReleaseCard(release: release)
                        .frame(width: 155)
                }
            }
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
    }
}

private struct DiscoverPagedFeedView: View {
    enum Kind {
        case watching
        case recommendations

        var title: String {
            switch self {
            case .watching: "Смотрят сейчас"
            case .recommendations: "Рекомендации"
            }
        }
    }

    let kind: Kind
    @Environment(AppEnvironment.self) private var environment
    @State private var releases: [AnimeRelease] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var hasMore = true
    @State private var nextPage = 0
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if releases.isEmpty && isLoading {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 260)
                } else if let errorMessage, releases.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load(refresh: true) } }
                } else if releases.isEmpty {
                    ContentUnavailableView("Ничего не найдено", systemImage: "film.stack")
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    ReleaseGrid(releases: releases)
                    if isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
                    } else if hasMore {
                        Color.clear
                            .frame(height: 1)
                            .onAppear { Task { await loadMore() } }
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .refreshable { await load(refresh: true) }
        .task {
            if releases.isEmpty {
                await load(refresh: false)
            }
        }
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        if refresh { nextPage = 0; hasMore = true }
        defer { isLoading = false }
        do {
            let page = try await fetch(page: 0)
            releases = HomeViewModel.unique(page.content)
            nextPage = 1
            hasMore = page.content.count >= 25
        } catch {
            if !(error is CancellationError) {
                errorMessage = descriptiveMessage(for: error)
            }
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let pageNumber = nextPage
        do {
            let page = try await fetch(page: pageNumber)
            let existing = Set(releases.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            releases.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMore = page.content.count >= 25 && !fresh.isEmpty
        } catch {
            // Keep loaded items intact on append failure.
        }
    }

    private func fetch(page: Int) async throws -> Page<AnimeRelease> {
        switch kind {
        case .watching:
            try await environment.api.discoverWatching(page: page)
        case .recommendations:
            try await environment.api.discoverRecommendations(page: page, previousPage: max(0, page - 1))
        }
    }
}

// MARK: - Pieces

private struct InterestingCarouselView: View {
    let items: [DiscoverInteresting]
    let onTapBanner: (DiscoverInteresting) -> Void

    private static let slideDuration: TimeInterval = 4.5
    @State private var currentIndex = 0
    @State private var slideProgress: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $currentIndex) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Group {
                        if let releaseID = item.releaseID {
                            NavigationLink(value: AppRoute.release(releaseID)) {
                                InterestingCard(item: item, isActive: currentIndex == index)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                onTapBanner(item)
                            } label: {
                                InterestingCard(item: item, isActive: currentIndex == index)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .aspectRatio(16.0 / 9.2, contentMode: .fit)
            .overlay(alignment: .bottom) {
                if items.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(items.indices, id: \.self) { index in
                            GeometryReader { geo in
                                Capsule()
                                    .fill(.white.opacity(0.28))
                                    .overlay(alignment: .leading) {
                                        Capsule()
                                            .fill(.white.opacity(0.92))
                                            .frame(width: barWidth(for: index, totalWidth: geo.size.width))
                                    }
                            }
                            .frame(height: 3)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 10)
                    .allowsHitTesting(false)
                }
            }
        }
        .task(id: currentIndex) {
            guard items.count > 1 else { return }
            slideProgress = 0
            withAnimation(.linear(duration: Self.slideDuration)) {
                slideProgress = 1
            }
            try? await Task.sleep(for: .seconds(Self.slideDuration))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.45)) {
                currentIndex = (currentIndex + 1) % items.count
            }
        }
    }

    private func barWidth(for index: Int, totalWidth: CGFloat) -> CGFloat {
        if index < currentIndex { return totalWidth }
        if index > currentIndex { return 0 }
        return max(0, min(totalWidth, totalWidth * slideProgress))
    }
}

private struct InterestingCard: View {
    let item: DiscoverInteresting
    var isActive: Bool = false

    var body: some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                PosterImage(url: item.imageURL)
                    .scaleEffect(isActive ? 1.04 : 1.0)
                    .animation(.easeInOut(duration: 4.5), value: isActive)
            }
            .overlay {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.76)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.headline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    if !item.details.isEmpty {
                        Text(item.details)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(2)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct CommentCard: View {
    let comment: ReleaseComment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProfileAvatar(url: comment.profile?.avatarURL, size: 28)
                Text(comment.profile?.login ?? "Пользователь")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text(Self.relative(comment.timestamp))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Text(comment.message)
                .font(.subheadline)
                .lineLimit(4)
                .multilineTextAlignment(.leading)
            if let release = comment.release {
                Label(release.title, systemImage: "play.rectangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    @MainActor
    private static func relative(_ timestamp: Int) -> String {
        AnixraFormatters.relativeDate(unixSeconds: timestamp)
    }
}

/// An editorial banner that carries no release id: it has no screen of its own
/// in the app, so the card opens the text it was published with instead of
/// doing nothing when tapped.
private struct BannerSheet: View {
    let item: DiscoverInteresting
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Color.clear
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .overlay { PosterImage(url: item.imageURL) }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text(item.title)
                        .font(.title3.weight(.bold))
                    if !item.details.isEmpty {
                        Text(item.details)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Интересное")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
    }
}
