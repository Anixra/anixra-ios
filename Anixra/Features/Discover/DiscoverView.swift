import AVFoundation
import Nuke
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
        if !refresh, hub != nil, phase == .loaded { return }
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
/// `discover/hub`: editorial banners, 4 primary square tiles, watching now,
/// recommendations, weekly collections, discussed titles and recent comments.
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
    @State private var sheet: Sheet?
    @State private var banner: DiscoverInteresting?
    @State private var showsFilters = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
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
            Task { await model?.load(refresh: true) }
        }
        .onChange(of: model?.actionError) { _, newValue in
            guard let newValue, !newValue.isEmpty else { return }
            environment.toast.error(newValue)
            model?.actionError = nil
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Обзор")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarProfileButton()
            }
            .sharedBackgroundVisibility(.hidden)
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
        .sheet(isPresented: $showsFilters) {
            FiltersView(model: environment.search) { filter in
                showsFilters = false
                Task { await environment.openCatalogFilter(filter) }
            }
            .environment(environment)
        }
    }

    @ViewBuilder
    private func content(_ hub: DiscoverHub) -> some View {
        if !hub.interesting.isEmpty {
            interestingRail(hub.interesting)
        }
        quickActionsGrid
        if !hub.watching.isEmpty {
            routeRailHeader(title: "Смотрят сейчас", route: .discoverWatching)
            releaseRailContent(hub.watching)
        }
        if let topRated = model?.topRated, !topRated.isEmpty {
            releaseRail(title: "Топ по рейтингу", releases: topRated)
        }
        if environment.session.isSignedIn {
            if !hub.recommendations.isEmpty {
                routeRailHeader(title: "Рекомендации", route: .discoverRecommendations)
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

    /// Five compact square icon blocks with captions underneath, matching the
    /// official Android 11.1 Discover screen: Популярное, Расписание, Коллекции, Фильтр, Рандом.
    private var quickActionsGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, alignment: .center, spacing: 8) {
                Button {
                    AnixraHaptics.light()
                    var popular = FilterRequest()
                    popular.sort = 3
                    Task { await environment.openCatalogFilter(popular) }
                } label: {
                    discoverSquareTile(title: "Популярное", systemImage: "flame.fill", tint: .orange, snowSeed: 1)
                }
                .buttonStyle(.plain)

                NavigationLink(value: AppRoute.schedule) {
                    discoverSquareTile(title: "Расписание", systemImage: "calendar", tint: Color.accentColor, snowSeed: 2)
                }
                .buttonStyle(.plain)

                NavigationLink(value: AppRoute.collectionsHub) {
                    discoverSquareTile(title: "Коллекции", systemImage: "square.stack.3d.up.fill", tint: .pink, snowSeed: 3)
                }
                .buttonStyle(.plain)

                Button {
                    AnixraHaptics.sheetPresent()
                    showsFilters = true
                } label: {
                    discoverSquareTile(title: "Фильтр", systemImage: "slider.horizontal.3", tint: .indigo, snowSeed: 5)
                }
                .buttonStyle(.plain)

                Button {
                    AnixraHaptics.dockRandomRoll()
                    Task {
                        if let release = await model?.fetchRandom() {
                            AnixraHaptics.success()
                            environment.router.push(.randomRelease(release.id), on: .discover)
                        }
                    }
                } label: {
                    discoverSquareTile(
                        title: model?.isLoadingRandom == true ? "Ищем…" : "Рандом",
                        systemImage: "dice.fill",
                        tint: .mint,
                        isLoading: model?.isLoadingRandom == true,
                        snowSeed: 4
                    )
                }
                .buttonStyle(.plain)
                .disabled(model?.isLoadingRandom == true)
            }
            .padding(.horizontal, 16)
        }
    }

    private func discoverSquareTile(
        title: String,
        systemImage: String,
        tint: Color,
        isLoading: Bool = false,
        snowSeed: Int = 0
    ) -> some View {
        VStack(spacing: 8) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: systemImage)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(tint)
                    }
                }
                .overlay {
                    FestiveCornerSnowCap(seed: snowSeed)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .anixraCardSurface(cornerRadius: 18)

            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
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
                Button("Войти") {
                    AnixraHaptics.primaryCTA()
                    sheet = .auth(.password)
                }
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
            routeRailHeader(title: "Коллекции недели", route: .collectionsHub)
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

    private func routeRailHeader(title: String, route: AppRoute) -> some View {
        HStack {
            Text(title)
                .font(.title3.weight(.bold))
            Spacer()
            NavigationLink(value: route) {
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

struct DiscoverPagedFeedView: View {
    enum Kind: Hashable, Sendable {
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

// MARK: - Peeking Infinite UIKit Carousel ("Интересное")

/// Rebuilt purely in UIKit `UICollectionView` (`UIViewRepresentable`) so each card's
/// rounded container, loaded image, optional MP4 overlay, gradient, and text move
/// together as a single rigid `UIView` hierarchy at 120Hz — zero SwiftUI animation
/// transaction leaks or detached image lags.
private struct InterestingCarouselView: View {
    let items: [DiscoverInteresting]
    let onTapBanner: (DiscoverInteresting) -> Void

    private static let cardAspectRatio: CGFloat = 16.0 / 9.2

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var containerWidth: CGFloat = 0

    private var resolvedWidth: CGFloat {
        containerWidth > 0 ? containerWidth : 390
    }

    private var cardHeight: CGFloat {
        let horizontalPadding: CGFloat = items.count > 1 ? 48 : 32
        let width = max(240, resolvedWidth - horizontalPadding)
        return width / Self.cardAspectRatio
    }

    var body: some View {
        InterestingCollectionRepresentable(
            items: items,
            allowVideo: !reduceMotion && !environment.settings.isPowerSavingActive,
            reduceMotion: reduceMotion
        ) { item in
            if let releaseID = item.releaseID {
                environment.router.push(.release(releaseID))
            } else {
                AnixraHaptics.sheetPresent()
                onTapBanner(item)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 0, abs(containerWidth - newWidth) > 0.5 {
                containerWidth = newWidth
            }
        }
    }
}

private struct InterestingCollectionRepresentable: UIViewRepresentable {
    let items: [DiscoverInteresting]
    let allowVideo: Bool
    let reduceMotion: Bool
    let onSelect: (DiscoverInteresting) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> CarouselHostView {
        let layout = CenteredCarouselFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 12
        layout.minimumInteritemSpacing = 0

        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.decelerationRate = .fast
        collectionView.clipsToBounds = false
        collectionView.alwaysBounceHorizontal = items.count > 1
        collectionView.isScrollEnabled = items.count > 1
        collectionView.register(
            InterestingCarouselCell.self,
            forCellWithReuseIdentifier: InterestingCarouselCell.reuseID
        )
        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator

        let host = CarouselHostView(collectionView: collectionView)
        host.isMultiItem = items.count > 1
        host.onFirstLayout = { [weak coordinator = context.coordinator, weak collectionView] in
            guard let coordinator, let collectionView else { return }
            coordinator.configureInitialPosition(in: collectionView)
        }
        host.onBoundsChanged = { [weak coordinator = context.coordinator] in
            coordinator?.snapToCurrentSlot()
        }
        context.coordinator.collectionView = collectionView
        context.coordinator.startTimer()
        return host
    }

    func updateUIView(_ uiView: CarouselHostView, context: Context) {
        let oldIDs = context.coordinator.parent.items.map(\.id)
        let oldAllowVideo = context.coordinator.parent.allowVideo
        context.coordinator.parent = self

        let cv = uiView.collectionView
        cv.isScrollEnabled = items.count > 1
        cv.alwaysBounceHorizontal = items.count > 1
        let isMulti = items.count > 1
        if uiView.isMultiItem != isMulti {
            uiView.isMultiItem = isMulti
            uiView.setNeedsLayout()
        }

        if oldIDs != items.map(\.id) {
            cv.reloadData()
            context.coordinator.configureInitialPosition(in: cv)
        } else if oldAllowVideo != allowVideo {
            context.coordinator.refreshActiveCellMedia()
        }
    }

    static func dismantleUIView(_ uiView: CarouselHostView, coordinator: Coordinator) {
        coordinator.stopTimer()
        uiView.collectionView.visibleCells.forEach {
            ($0 as? InterestingCarouselCell)?.teardownVideo()
        }
    }

    // MARK: - Host & Flow Layout

    final class CarouselHostView: UIView {
        let collectionView: UICollectionView
        var isMultiItem: Bool = true
        var onFirstLayout: (() -> Void)?
        var onBoundsChanged: (() -> Void)?
        private var hasReportedInitialLayout = false
        private var lastLaidOutSize: CGSize = .zero

        init(collectionView: UICollectionView) {
            self.collectionView = collectionView
            super.init(frame: .zero)
            backgroundColor = .clear
            clipsToBounds = true
            collectionView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(collectionView)
            NSLayoutConstraint.activate([
                collectionView.topAnchor.constraint(equalTo: topAnchor),
                collectionView.bottomAnchor.constraint(equalTo: bottomAnchor),
                collectionView.leadingAnchor.constraint(equalTo: leadingAnchor),
                collectionView.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.height > 0, bounds.size != lastLaidOutSize else { return }
            lastLaidOutSize = bounds.size
            if let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout {
                let hMargin: CGFloat = isMultiItem ? 24 : 16
                let width = max(240, bounds.width - hMargin * 2)
                layout.sectionInset = UIEdgeInsets(top: 0, left: hMargin, bottom: 0, right: hMargin)
                layout.itemSize = CGSize(width: width, height: bounds.height)
                layout.invalidateLayout()
            }
            if !hasReportedInitialLayout {
                hasReportedInitialLayout = true
                onFirstLayout?()
            } else {
                onBoundsChanged?()
            }
        }
    }

    final class CenteredCarouselFlowLayout: UICollectionViewFlowLayout {
        var dragStartSlot: Int?

        var stepStride: CGFloat {
            itemSize.width + minimumLineSpacing
        }

        override func targetContentOffset(
            forProposedContentOffset proposedContentOffset: CGPoint,
            withScrollingVelocity velocity: CGPoint
        ) -> CGPoint {
            guard let collectionView, stepStride > 0 else {
                return super.targetContentOffset(forProposedContentOffset: proposedContentOffset, withScrollingVelocity: velocity)
            }
            let total = collectionView.numberOfItems(inSection: 0)
            guard total > 1 else { return .zero }

            let startSlot = dragStartSlot ?? Int(round(collectionView.contentOffset.x / stepStride))
            var targetSlot = startSlot

            if velocity.x > 0.25 {
                targetSlot = startSlot + 1
            } else if velocity.x < -0.25 {
                targetSlot = startSlot - 1
            } else {
                let rawSlot = Int(round(proposedContentOffset.x / stepStride))
                targetSlot = min(max(rawSlot, startSlot - 1), startSlot + 1)
            }

            targetSlot = min(max(targetSlot, 0), total - 1)
            if targetSlot != startSlot {
                AnixraHaptics.carouselSnap()
            }
            return CGPoint(x: CGFloat(targetSlot) * stepStride, y: 0)
        }
    }

    // MARK: - Coordinator (Infinite Virtual Ring + 8s Progress Timer)

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        private static let virtualMultiplier = 400
        private static let slideDuration: TimeInterval = 8.0

        var parent: InterestingCollectionRepresentable
        weak var collectionView: UICollectionView?

        private var activeVirtualSlot: Int = 0
        private var elapsed: TimeInterval = 0
        private var timerTask: Task<Void, Never>?
        private var isUserInteracting = false

        init(parent: InterestingCollectionRepresentable) {
            self.parent = parent
        }

        private var itemCount: Int { parent.items.count }

        private var virtualCount: Int {
            itemCount > 1 ? itemCount * Self.virtualMultiplier : itemCount
        }

        func configureInitialPosition(in collectionView: UICollectionView) {
            elapsed = 0
            guard itemCount > 0 else { return }
            let initialSlot = itemCount > 1 ? itemCount * (Self.virtualMultiplier / 2) : 0
            activeVirtualSlot = initialSlot

            DispatchQueue.main.async { [weak self, weak collectionView] in
                guard let self, let collectionView,
                      let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
                      layout.stepStride > 0 else { return }
                let targetX = CGFloat(initialSlot) * layout.stepStride
                collectionView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
                self.refreshActiveCellMedia()
            }
        }

        func snapToCurrentSlot() {
            guard let collectionView,
                  let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
                  layout.stepStride > 0,
                  itemCount > 0 else { return }
            let targetX = CGFloat(activeVirtualSlot) * layout.stepStride
            collectionView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
        }

        func startTimer() {
            stopTimer()
            timerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard let self, !Task.isCancelled else { return }
                    self.tick()
                }
            }
        }

        func stopTimer() {
            timerTask?.cancel()
            timerTask = nil
        }

        private func tick() {
            guard itemCount > 1,
                  !isUserInteracting,
                  let collectionView,
                  collectionView.window != nil,
                  !collectionView.isTracking,
                  !collectionView.isDragging,
                  !collectionView.isDecelerating else {
                return
            }

            elapsed += 0.05
            let fraction = min(1.0, max(0.0, elapsed / Self.slideDuration))
            if let cell = collectionView.cellForItem(at: IndexPath(item: activeVirtualSlot, section: 0)) as? InterestingCarouselCell {
                cell.setProgress(fraction)
            }

            if elapsed >= Self.slideDuration {
                advanceToNextSlide()
            }
        }

        private func advanceToNextSlide() {
            guard let collectionView,
                  let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
                  layout.stepStride > 0,
                  itemCount > 1 else { return }

            recenterIfNeeded()
            elapsed = 0
            if let currentCell = collectionView.cellForItem(at: IndexPath(item: activeVirtualSlot, section: 0)) as? InterestingCarouselCell {
                currentCell.setProgress(0)
            }

            let nextSlot = activeVirtualSlot + 1
            activeVirtualSlot = nextSlot
            let targetPoint = CGPoint(x: CGFloat(nextSlot) * layout.stepStride, y: 0)
            collectionView.setContentOffset(targetPoint, animated: !parent.reduceMotion)
            if parent.reduceMotion {
                refreshActiveCellMedia()
            }
        }

        private func recenterIfNeeded() {
            guard let collectionView,
                  let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
                  layout.stepStride > 0,
                  itemCount > 1 else { return }

            let lowBound = itemCount * 100
            let highBound = itemCount * 300
            guard activeVirtualSlot < lowBound || activeVirtualSlot > highBound else { return }

            let recentered = itemCount * (Self.virtualMultiplier / 2) + (activeVirtualSlot % itemCount)
            activeVirtualSlot = recentered
            collectionView.setContentOffset(CGPoint(x: CGFloat(recentered) * layout.stepStride, y: 0), animated: false)
        }

        func refreshActiveCellMedia() {
            guard let collectionView else { return }
            for cell in collectionView.visibleCells {
                guard let carouselCell = cell as? InterestingCarouselCell,
                      let indexPath = collectionView.indexPath(for: carouselCell) else { continue }
                let isActive = indexPath.item == activeVirtualSlot
                let item = parent.items[indexPath.item % itemCount]
                carouselCell.updateActiveState(
                    isActive: isActive,
                    animationURL: parent.allowVideo ? item.animationURL : nil,
                    progress: isActive ? min(1, elapsed / Self.slideDuration) : 0
                )
            }
        }

        // MARK: UICollectionViewDataSource

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            virtualCount
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: InterestingCarouselCell.reuseID,
                for: indexPath
            ) as! InterestingCarouselCell
            guard itemCount > 0 else { return cell }
            let item = parent.items[indexPath.item % itemCount]
            let isActive = indexPath.item == activeVirtualSlot
            cell.configure(
                item: item,
                isActive: isActive,
                animationURL: (isActive && parent.allowVideo && !isUserInteracting) ? item.animationURL : nil,
                progress: isActive ? min(1, elapsed / Self.slideDuration) : 0
            )
            return cell
        }

        // MARK: UICollectionViewDelegate

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            guard itemCount > 0 else { return }
            let item = parent.items[indexPath.item % itemCount]
            parent.onSelect(item)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            isUserInteracting = true
            elapsed = 0
            if let collectionView,
               let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
               layout.stepStride > 0 {
                let current = Int(round(scrollView.contentOffset.x / layout.stepStride))
                layout.dragStartSlot = current
                activeVirtualSlot = current
            }
            for cell in collectionView?.visibleCells ?? [] {
                (cell as? InterestingCarouselCell)?.teardownVideo()
                (cell as? InterestingCarouselCell)?.setProgress(0)
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {
                finishSettling(scrollView)
            }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            finishSettling(scrollView)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            finishSettling(scrollView)
        }

        private func finishSettling(_ scrollView: UIScrollView) {
            isUserInteracting = false
            elapsed = 0
            if let collectionView,
               let layout = collectionView.collectionViewLayout as? CenteredCarouselFlowLayout,
               layout.stepStride > 0 {
                layout.dragStartSlot = nil
                let settled = Int(round(scrollView.contentOffset.x / layout.stepStride))
                activeVirtualSlot = min(max(settled, 0), max(0, virtualCount - 1))
                recenterIfNeeded()
            }
            refreshActiveCellMedia()
        }
    }
}

/// Pure UIKit card cell for the Discover "Интересное" carousel. All visual layers
/// live in a single clipped container view, eliminating SwiftUI transaction lag.
@MainActor
private final class InterestingCarouselCell: UICollectionViewCell {
    static let reuseID = "InterestingCarouselCell"

    private let cardView = UIView()
    private let posterImageView = UIImageView()
    private var videoView: LoopingMediaVideoView.PlayerContainerView?
    private let gradientLayer = CAGradientLayer()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let progressTrackView = UIView()
    private let progressFillView = UIView()

    private var imageTask: Task<Void, Never>?
    private var currentImageURL: URL?
    private var currentProgress: Double = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupHierarchy() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear

        cardView.backgroundColor = UIColor.secondarySystemGroupedBackground
        cardView.clipsToBounds = true
        cardView.layer.cornerRadius = 18
        cardView.layer.cornerCurve = .continuous
        cardView.layer.borderWidth = 0.75
        cardView.layer.borderColor = UIColor.white.withAlphaComponent(0.12).cgColor
        contentView.addSubview(cardView)

        posterImageView.contentMode = .scaleAspectFill
        posterImageView.clipsToBounds = true
        posterImageView.backgroundColor = UIColor.systemIndigo.withAlphaComponent(0.14)
        cardView.addSubview(posterImageView)

        gradientLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.black.withAlphaComponent(0.45).cgColor,
            UIColor.black.withAlphaComponent(0.86).cgColor,
        ]
        gradientLayer.locations = [0.28, 0.68, 1.0]
        cardView.layer.addSublayer(gradientLayer)

        titleLabel.font = .preferredFont(forTextStyle: .headline)
        titleLabel.textColor = .white
        titleLabel.numberOfLines = 2
        cardView.addSubview(titleLabel)

        subtitleLabel.font = .preferredFont(forTextStyle: .caption1)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.84)
        subtitleLabel.numberOfLines = 2
        cardView.addSubview(subtitleLabel)

        progressTrackView.backgroundColor = UIColor.white.withAlphaComponent(0.22)
        cardView.addSubview(progressTrackView)

        progressFillView.backgroundColor = UIColor.white.withAlphaComponent(0.95)
        progressTrackView.addSubview(progressFillView)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        cardView.frame = contentView.bounds
        posterImageView.frame = cardView.bounds
        videoView?.frame = cardView.bounds
        gradientLayer.frame = cardView.bounds

        let width = cardView.bounds.width
        let height = cardView.bounds.height
        let textWidth = max(0, width - 28)

        let subtitleHeight: CGFloat = subtitleLabel.isHidden ? 0 : subtitleLabel.sizeThatFits(CGSize(width: textWidth, height: 48)).height
        let titleHeight = titleLabel.sizeThatFits(CGSize(width: textWidth, height: 56)).height
        let bottomInset: CGFloat = 15

        if subtitleLabel.isHidden {
            titleLabel.frame = CGRect(
                x: 14,
                y: height - bottomInset - titleHeight,
                width: textWidth,
                height: titleHeight
            )
            subtitleLabel.frame = .zero
        } else {
            subtitleLabel.frame = CGRect(
                x: 14,
                y: height - bottomInset - subtitleHeight,
                width: textWidth,
                height: subtitleHeight
            )
            titleLabel.frame = CGRect(
                x: 14,
                y: subtitleLabel.frame.minY - 4 - titleHeight,
                width: textWidth,
                height: titleHeight
            )
        }

        progressTrackView.frame = CGRect(x: 0, y: height - 3.5, width: width, height: 3.5)
        progressFillView.frame = CGRect(
            x: 0,
            y: 0,
            width: width * CGFloat(currentProgress),
            height: 3.5
        )
        CATransaction.commit()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        imageTask = nil
        currentImageURL = nil
        posterImageView.image = nil
        teardownVideo()
        setProgress(0)
    }

    func configure(
        item: DiscoverInteresting,
        isActive: Bool,
        animationURL: URL?,
        progress: Double
    ) {
        titleLabel.text = item.title
        subtitleLabel.text = item.details
        subtitleLabel.isHidden = item.details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        if currentImageURL != item.imageURL {
            currentImageURL = item.imageURL
            posterImageView.image = nil
            imageTask?.cancel()
            if let url = item.imageURL {
                imageTask = Task { [weak self] in
                    guard let image = try? await ImagePipeline.shared.image(for: url),
                          !Task.isCancelled else { return }
                    guard let self, self.currentImageURL == url else { return }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.posterImageView.image = image
                    CATransaction.commit()
                }
            }
        }

        updateActiveState(isActive: isActive, animationURL: animationURL, progress: progress)
        setNeedsLayout()
    }

    func updateActiveState(isActive: Bool, animationURL: URL?, progress: Double) {
        cardView.layer.borderColor = UIColor.white.withAlphaComponent(isActive ? 0.16 : 0.06).cgColor
        setProgress(progress)

        if isActive, let animationURL {
            if videoView == nil {
                let playerView = LoopingMediaVideoView.PlayerContainerView(frame: cardView.bounds)
                cardView.insertSubview(playerView, aboveSubview: posterImageView)
                videoView = playerView
            }
            videoView?.frame = cardView.bounds
            videoView?.configure(url: animationURL)
        } else {
            teardownVideo()
        }
    }

    func setProgress(_ fraction: Double) {
        currentProgress = min(max(fraction, 0), 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressFillView.frame = CGRect(
            x: 0,
            y: 0,
            width: cardView.bounds.width * CGFloat(currentProgress),
            height: 3.5
        )
        CATransaction.commit()
    }

    func teardownVideo() {
        videoView?.teardown()
        videoView?.removeFromSuperview()
        videoView = nil
    }
}

private struct CommentCard: View {
    let comment: ReleaseComment

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProfileAvatar(url: comment.profile?.avatarURL, animationURL: comment.profile?.avatarAnimationURL, size: 28)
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
                            .lineSpacing(4)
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
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
