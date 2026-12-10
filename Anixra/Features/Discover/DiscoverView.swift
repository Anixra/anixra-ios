import AVFoundation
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

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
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
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("Обзор")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.profile(nil)) {
                    ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                }
                .accessibilityLabel("Профиль")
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

    /// Four prominent square icon blocks with captions underneath, matching the
    /// official Android Discover screen: Популярное, Расписание, Коллекции, Рандом.
    private var quickActionsGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, alignment: .center, spacing: 12) {
                Button {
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

            if let error = model?.actionError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
            }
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
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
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

// MARK: - Peeking Interesting Carousel with Per-Card Progress Bar

private struct InterestingCarouselView: View {
    let items: [DiscoverInteresting]
    let onTapBanner: (DiscoverInteresting) -> Void

    private static let slideDuration: TimeInterval = 8.0
    private static let cardAspectRatio: CGFloat = 16.0 / 9.2
    private static let cardSpacing: CGFloat = 12

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var containerWidth: CGFloat = 0
    @State private var virtualIndex: Int = 0
    @State private var dragOffset: CGFloat = 0
    @State private var dragAxis: DragAxis = .undecided
    @State private var activeProgress: Double = 0

    private enum DragAxis: Equatable {
        case undecided
        case horizontal
        case vertical
    }

    private var resolvedWidth: CGFloat {
        containerWidth > 0 ? containerWidth : 390
    }

    private var cardWidth: CGFloat {
        items.count > 1 ? max(240, resolvedWidth - 48) : max(240, resolvedWidth - 32)
    }

    private var cardHeight: CGFloat {
        cardWidth / Self.cardAspectRatio
    }

    private var strideWidth: CGFloat {
        cardWidth + Self.cardSpacing
    }

    private func normalizedIndex(for slot: Int) -> Int {
        let count = items.count
        return ((slot % count) + count) % count
    }

    private func handleTap(for item: DiscoverInteresting) {
        guard dragAxis != .horizontal, abs(dragOffset) < 4 else { return }
        if let releaseID = item.releaseID {
            environment.router.push(.release(releaseID))
        } else {
            onTapBanner(item)
        }
    }

    var body: some View {
        Group {
            if items.count == 1, let single = items.first {
                Button {
                    handleTap(for: single)
                } label: {
                    InterestingCard(item: single, isActive: true, progress: 0)
                        .frame(width: cardWidth, height: cardHeight)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            } else {
                ZStack {
                    ForEach((virtualIndex - 2)...(virtualIndex + 2), id: \.self) { slot in
                        let idx = normalizedIndex(for: slot)
                        let item = items[idx]
                        let isActive = (slot == virtualIndex)
                        let cardProgress = isActive ? activeProgress : 0

                        Button {
                            handleTap(for: item)
                        } label: {
                            InterestingCard(item: item, isActive: isActive, progress: cardProgress)
                                .frame(width: cardWidth, height: cardHeight)
                        }
                        .buttonStyle(.plain)
                        .offset(x: CGFloat(slot - virtualIndex) * strideWidth + dragOffset)
                        .transition(.identity)
                        .id(slot)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: cardHeight)
                .contentShape(Rectangle())
                .clipped()
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            if dragAxis == .undecided {
                                guard abs(dx) > 10 || abs(dy) > 10 else { return }
                                dragAxis = abs(dx) > abs(dy) * 1.15 ? .horizontal : .vertical
                            }
                            if dragAxis == .horizontal {
                                dragOffset = max(-strideWidth * 1.15, min(strideWidth * 1.15, dx))
                            }
                        }
                        .onEnded { value in
                            defer { dragAxis = .undecided }
                            guard dragAxis == .horizontal else {
                                dragOffset = 0
                                return
                            }
                            let dx = value.translation.width
                            let predicted = value.predictedEndTranslation.width
                            let step: Int
                            if dx < -cardWidth * 0.20 || predicted < -cardWidth * 0.42 {
                                step = 1
                            } else if dx > cardWidth * 0.20 || predicted > cardWidth * 0.42 {
                                step = -1
                            } else {
                                step = 0
                            }
                            if step != 0 {
                                AnixraHaptics.tabSwitch()
                            }
                            if reduceMotion {
                                virtualIndex += step
                                dragOffset = 0
                            } else {
                                withAnimation(.interactiveSpring(response: 0.36, dampingFraction: 0.86)) {
                                    virtualIndex += step
                                    dragOffset = 0
                                }
                            }
                        }
                )
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if newWidth > 0, abs(containerWidth - newWidth) > 0.5 {
                containerWidth = newWidth
            }
        }
        .onChange(of: items.map(\.id)) { _, _ in
            virtualIndex = 0
            dragOffset = 0
            dragAxis = .undecided
            activeProgress = 0
        }
        .task(id: "\(virtualIndex)-\(dragAxis == .horizontal)-\(items.count)") {
            activeProgress = 0
            guard dragAxis != .horizontal, items.count > 1 else { return }
            let startedAt = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled else { return }
                let elapsed = Date().timeIntervalSince(startedAt)
                let fraction = min(1.0, max(0.0, elapsed / Self.slideDuration))
                activeProgress = fraction
                if fraction >= 1.0 {
                    activeProgress = 0
                    if reduceMotion {
                        virtualIndex += 1
                    } else {
                        withAnimation(.easeInOut(duration: 0.42)) {
                            virtualIndex += 1
                        }
                    }
                    return
                }
            }
        }
    }
}

private struct InterestingCard: View {
    let item: DiscoverInteresting
    var isActive: Bool = false
    var progress: Double = 0
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Color.clear
            .aspectRatio(16.0 / 9.2, contentMode: .fit)
            .overlay {
                PosterImage(url: item.imageURL)
            }
            .overlay {
                if isActive, !reduceMotion, !environment.settings.isPowerSavingActive, let videoURL = item.animationURL {
                    LoopingBannerVideoView(url: videoURL)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.28),
                        .init(color: .black.opacity(0.45), location: 0.68),
                        .init(color: .black.opacity(0.84), location: 1.0),
                    ],
                    startPoint: .top,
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
                        .multilineTextAlignment(.leading)
                    if !item.details.isEmpty {
                        Text(item.details)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
            .overlay(alignment: .bottom) {
                // Individual bottom progress bar embedded right at the base of each card
                Canvas { context, size in
                    let bgRect = CGRect(origin: .zero, size: size)
                    context.fill(Path(bgRect), with: .color(.white.opacity(0.22)))
                    if progress > 0 {
                        let fillRect = CGRect(x: 0, y: 0, width: size.width * CGFloat(progress), height: size.height)
                        context.fill(Path(fillRect), with: .color(.white.opacity(0.95)))
                    }
                }
                .frame(height: 3.5)
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(isActive ? 0.14 : 0.06), lineWidth: 0.75)
            }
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

/// Lightweight muted looping MP4 player for Discover "Интересное" animated banners
/// (`image_animation` from `GET discover/hub`), mirroring Android's `LoopVideoView`.
/// Only mounted on the currently active centered card and fades in once the first
/// frame is ready so the static poster underneath never flashes black.
private struct LoopingBannerVideoView: UIViewRepresentable {
    let url: URL

    final class PlayerContainerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }

        private var queuePlayer: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var readyObservation: NSKeyValueObservation?
        private(set) var currentURL: URL?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isUserInteractionEnabled = false
            alpha = 0
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.backgroundColor = UIColor.clear.cgColor
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func configure(url: URL) {
            ensureNonInterruptingAudioSession()
            guard currentURL != url else {
                queuePlayer?.play()
                return
            }
            teardown()
            currentURL = url
            alpha = 0

            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = 2.0
            let player = AVQueuePlayer()
            player.isMuted = true
            player.volume = 0
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.automaticallyWaitsToMinimizeStalling = true
            player.audiovisualBackgroundPlaybackPolicy = .pauses
            player.appliesMediaSelectionCriteriaAutomatically = false

            let looper = AVPlayerLooper(player: player, templateItem: item)
            self.queuePlayer = player
            self.looper = looper
            playerLayer.player = player

            readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    UIView.animate(withDuration: 0.25) {
                        self.alpha = 1
                    }
                }
            }

            player.play()
        }

        func teardown() {
            readyObservation?.invalidate()
            readyObservation = nil
            queuePlayer?.pause()
            looper?.disableLooping()
            looper = nil
            queuePlayer?.removeAllItems()
            queuePlayer = nil
            playerLayer.player = nil
            currentURL = nil
        }

        private func ensureNonInterruptingAudioSession() {
            let session = AVAudioSession.sharedInstance()
            guard session.category != .playback else { return }
            try? session.setCategory(.ambient, options: .mixWithOthers)
        }

        deinit {
            readyObservation?.invalidate()
        }
    }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.configure(url: url)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.configure(url: url)
    }

    static func dismantleUIView(_ uiView: PlayerContainerView, coordinator: ()) {
        uiView.teardown()
    }
}
