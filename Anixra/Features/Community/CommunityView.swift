import SwiftUI
import UIKit

@Observable
@MainActor
final class CommunityViewModel {
    enum Tab: String, CaseIterable, Identifiable {
        case mine
        case fresh
        case manage

        var id: String { rawValue }

        var title: String {
            switch self {
            case .mine: "Моя лента"
            case .fresh: "Свежее"
            case .manage: "Каналы"
            }
        }
    }

    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case empty
        case needsSignIn
        case failed(String)
    }

    struct Snapshot {
        var articles: [CommunityArticle] = []
        var phase: Phase = .idle
        var nextPage: Int = 0
        var hasMore: Bool = true
        var isLoadingMore: Bool = false
    }

    private static let requestTimeout: Double = 30

    var tab: Tab = .fresh
    var dateFilter: FeedDateFilter = .latest
    var selectedChannelFilter: FeedChannel? = nil
    var ownChannelsOnlySubscribed: Bool = false

    private(set) var snapshots: [Tab: Snapshot] = [.mine: Snapshot(), .fresh: Snapshot()]
    private(set) var subscriptions: [FeedChannel] = []
    private(set) var recommendedChannels: [FeedChannel] = []
    private(set) var ownChannels: [FeedChannel] = []
    private(set) var myBlog: FeedChannel?
    private(set) var myRatingScore: Int = 1
    private(set) var isLoadingOwnChannels = false
    private(set) var ownChannelsError: String?
    private(set) var subscribingChannelIDs: Set<Int> = []
    var actionError: String?
    var actionNotice: String?

    private let api: any FeedAPI

    init(api: any FeedAPI) { self.api = api }

    private var richAPI: AnixartAPIClient? { api as? AnixartAPIClient }

    var snapshot: Snapshot { snapshots[tab] ?? Snapshot() }
    var articles: [CommunityArticle] { snapshot.articles }
    var phase: Phase { snapshot.phase }
    var hasMore: Bool { snapshot.hasMore }

    static func unique(_ articles: [CommunityArticle]) -> [CommunityArticle] {
        var seen = Set<Int>()
        return articles.filter { seen.insert($0.id).inserted }
    }

    static func hasMore(received: Int, added: Int) -> Bool {
        received > 0 && added > 0
    }

    func load(refresh: Bool = false) async {
        await load(tab: tab, refresh: refresh)
    }

    func load(tab targetTab: Tab, refresh: Bool = false) async {
        let current = targetTab
        if current == .manage {
            await loadOwnChannels(refresh: refresh)
            return
        }

        var snap = snapshots[current] ?? Snapshot()
        if snap.phase == .loading && !refresh { return }
        if !refresh, !snap.articles.isEmpty { return }
        if refresh {
            snap.nextPage = 0
            snap.hasMore = true
        }
        if snap.articles.isEmpty {
            snap.phase = .loading
        }
        snapshots[current] = snap

        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await self.fetch(tab: current, page: 0)
            }
            var next = snapshots[current] ?? Snapshot()
            next.articles = Self.unique(page.content.filter { !$0.isDeleted })
            next.nextPage = 1
            next.hasMore = Self.hasMore(received: page.content.count, added: next.articles.count)
            next.phase = next.articles.isEmpty ? .empty : .loaded
            snapshots[current] = next

            if current == .mine || subscriptions.isEmpty {
                await loadSubscriptions(force: refresh)
            }
        } catch {
            handle(error, tab: current)
        }
    }

    func loadMore() async {
        await loadMore(tab: tab)
    }

    func loadMore(tab targetTab: Tab) async {
        let current = targetTab
        guard current != .manage else { return }
        var snap = snapshots[current] ?? Snapshot()
        guard snap.phase == .loaded, snap.hasMore, !snap.isLoadingMore else { return }
        snap.isLoadingMore = true
        snapshots[current] = snap
        let pageNumber = snap.nextPage
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await self.fetch(tab: current, page: pageNumber)
            }
            var next = snapshots[current] ?? Snapshot()
            let before = next.articles.count
            next.articles = Self.unique(next.articles + page.content.filter { !$0.isDeleted })
            let added = next.articles.count - before
            next.nextPage = pageNumber + 1
            next.hasMore = Self.hasMore(received: page.content.count, added: added)
            next.isLoadingMore = false
            snapshots[current] = next
        } catch {
            var next = snapshots[current] ?? Snapshot()
            next.isLoadingMore = false
            snapshots[current] = next
            if let apiError = error as? AnixartError, case .api(401) = apiError {
                next.phase = .needsSignIn
                snapshots[current] = next
            }
        }
    }

    func selectDateFilter(_ filter: FeedDateFilter) async {
        guard dateFilter != filter else { return }
        AnixraHaptics.selection()
        dateFilter = filter
        var snap = snapshots[.mine] ?? Snapshot()
        snap.articles = []
        snap.nextPage = 0
        snap.hasMore = true
        snapshots[.mine] = snap
        await load(refresh: true)
    }

    func toggleChannelFilter(_ channel: FeedChannel) async {
        AnixraHaptics.selection()
        ChannelLastSeenStore.shared.markSeen(channelID: channel.id, lastArticleDate: channel.lastArticleDate)
        if selectedChannelFilter?.id == channel.id {
            selectedChannelFilter = nil
        } else {
            selectedChannelFilter = channel
        }
        var snap = snapshots[.mine] ?? Snapshot()
        snap.articles = []
        snap.nextPage = 0
        snap.hasMore = true
        snapshots[.mine] = snap
        await load(refresh: true)
    }

    func clearChannelFilter() async {
        guard selectedChannelFilter != nil else { return }
        selectedChannelFilter = nil
        var snap = snapshots[.mine] ?? Snapshot()
        snap.articles = []
        snap.nextPage = 0
        snap.hasMore = true
        snapshots[.mine] = snap
        await load(refresh: true)
    }

    func loadOwnChannels(refresh: Bool = false, profileID: Int? = nil) async {
        guard let richAPI else { return }
        if isLoadingOwnChannels && !refresh { return }
        isLoadingOwnChannels = true
        ownChannelsError = nil
        defer { isLoadingOwnChannels = false }
        do {
            let filter = ChannelsFilterRequest(
                permission: 1,
                isBlog: false,
                isSubscribed: ownChannelsOnlySubscribed ? true : nil,
                sort: 1
            )
            async let channelsTask = richAPI.channels(page: 0, filter: filter)
            async let blogTask: ChannelResponse? = {
                guard let profileID else { return nil }
                return try? await richAPI.blog(profileId: profileID)
            }()
            async let profileTask: ProfileDetailResponse? = {
                guard let profileID else { return nil }
                return try? await richAPI.profileDetail(id: profileID)
            }()

            let page = try await channelsTask
            ownChannels = page.content.filter { !$0.isDeleted }
            if let blogResp = await blogTask, blogResp.code == 0 {
                myBlog = blogResp.channel
            }
            if let profileResp = await profileTask, let score = profileResp.profile?.ratingScore {
                myRatingScore = max(1, score)
            }
        } catch {
            if !(error is CancellationError) {
                ownChannelsError = descriptiveMessage(for: error)
            }
        }
    }

    func loadAccountBlogContext(profileID: Int) async {
        guard let richAPI else { return }
        async let blogTask = try? richAPI.blog(profileId: profileID)
        async let profileTask = try? richAPI.profileDetail(id: profileID)
        if let blogResp = await blogTask, blogResp.code == 0 {
            myBlog = blogResp.channel
        }
        if let profileResp = await profileTask, let score = profileResp.profile?.ratingScore {
            myRatingScore = max(1, score)
        }
    }

    func recordCreatedBlog(_ channel: FeedChannel) {
        myBlog = channel
    }

    func toggleSubscribeRecommended(_ channel: FeedChannel) async {
        guard let richAPI, !subscribingChannelIDs.contains(channel.id) else { return }
        subscribingChannelIDs.insert(channel.id)
        defer { subscribingChannelIDs.remove(channel.id) }
        let wasSubscribed = channel.isSubscribed
        if let idx = recommendedChannels.firstIndex(where: { $0.id == channel.id }) {
            recommendedChannels[idx].isSubscribed = !wasSubscribed
            recommendedChannels[idx].subscriberCount = max(0, recommendedChannels[idx].subscriberCount + (wasSubscribed ? -1 : 1))
        }
        do {
            if wasSubscribed {
                _ = try await richAPI.unsubscribeChannel(id: channel.id)
            } else {
                _ = try await richAPI.subscribeChannel(id: channel.id)
            }
            await loadSubscriptions(force: true)
        } catch {
            if let idx = recommendedChannels.firstIndex(where: { $0.id == channel.id }) {
                recommendedChannels[idx].isSubscribed = wasSubscribed
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func subscribeFromArticleFeed(channelID: Int, title: String) async {
        guard let richAPI, !subscribingChannelIDs.contains(channelID) else { return }
        subscribingChannelIDs.insert(channelID)
        defer { subscribingChannelIDs.remove(channelID) }
        do {
            _ = try await richAPI.subscribeChannel(id: channelID)
            await loadSubscriptions(force: true)
            actionNotice = title.isEmpty ? "Подписка оформлена" : "Вы подписались на «\(title)»"
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    // MARK: - Feed Post Mutations

    func toggleVote(article: CommunityArticle, targetVote: Int) async {
        guard let richAPI else { return }
        let nextVote = article.vote == targetVote ? 0 : targetVote
        let delta = ReleaseCommentsViewModel.likesDelta(from: article.vote, to: nextVote)
        mutateArticle(id: article.id) { item in
            item.vote = nextVote
            item.voteCount += delta
        }
        do {
            _ = try await richAPI.voteArticle(id: article.id, vote: nextVote)
        } catch {
            mutateArticle(id: article.id) { item in
                item.vote = article.vote
                item.voteCount = article.voteCount
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleMute(article: CommunityArticle) async {
        guard let richAPI else { return }
        let nextMuted = !article.isMuted
        mutateArticle(id: article.id) { item in
            item.isMuted = nextMuted
        }
        do {
            if nextMuted {
                _ = try await richAPI.muteArticle(articleId: article.id)
                removeArticle(id: article.id)
                actionNotice = "Запись скрыта из вашей ленты"
            } else {
                _ = try await richAPI.unmuteArticle(articleId: article.id)
                actionNotice = "Скрытие записи отменено"
            }
        } catch {
            mutateArticle(id: article.id) { item in
                item.isMuted = !nextMuted
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func deleteArticle(_ article: CommunityArticle) async {
        guard let richAPI else { return }
        do {
            let result = try await richAPI.deleteArticle(articleId: article.id)
            if result.code == 0 {
                removeArticle(id: article.id)
                actionNotice = "Запись удалена"
            } else {
                actionError = "Не удалось удалить запись (код \(result.code))"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    private func mutateArticle(id: Int, transform: (inout CommunityArticle) -> Void) {
        for key in [Tab.mine, Tab.fresh] {
            guard var snap = snapshots[key],
                  let idx = snap.articles.firstIndex(where: { $0.id == id }) else { continue }
            transform(&snap.articles[idx])
            snapshots[key] = snap
        }
    }

    private func removeArticle(id: Int) {
        for key in [Tab.mine, Tab.fresh] {
            guard var snap = snapshots[key] else { continue }
            snap.articles.removeAll { $0.id == id }
            if snap.articles.isEmpty && snap.phase == .loaded {
                snap.phase = .empty
            }
            snapshots[key] = snap
        }
    }

    private func fetch(tab: Tab, page: Int) async throws -> Page<CommunityArticle> {
        switch tab {
        case .fresh:
            return try await api.latestArticles(page: page)
        case .mine:
            return try await api.feedArticles(
                page: page,
                channelId: selectedChannelFilter?.id,
                date: dateFilter.rawValue
            )
        case .manage:
            return Page(content: [], totalCount: 0, totalPageCount: 0, currentPage: page)
        }
    }

    private func loadSubscriptions(force: Bool = false) async {
        if !force && !subscriptions.isEmpty { return }
        if let page = try? await api.channelSubscriptions(page: 0) {
            subscriptions = page.content.filter { !$0.isDeleted }
        }
        if subscriptions.isEmpty, let richAPI {
            if let recPage = try? await richAPI.channelRecommendations(page: 0, isBlog: false, excludeSubscribed: true) {
                recommendedChannels = recPage.content.filter { !$0.isDeleted }
            }
        }
    }

    private func handle(_ error: Error, tab: Tab) {
        var snap = snapshots[tab] ?? Snapshot()
        if error is CancellationError || Task.isCancelled {
            snap.phase = snap.articles.isEmpty ? .idle : .loaded
        } else if let apiError = error as? AnixartError, case .api(401) = apiError {
            snap.phase = .needsSignIn
        } else if let apiError = error as? AnixartError, case .api(403) = apiError {
            snap.phase = .failed("Доступ к ленте запрещён для этого аккаунта.")
        } else {
            snap.phase = snap.articles.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
        }
        snapshots[tab] = snap
    }
}

// MARK: - Community Screen

struct CommunityView: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: CommunityViewModel?
    @State private var authMode: AuthMode?
    @State private var hasAppliedInitialSignedInTab = false

    @Namespace private var glassTabNamespace

    // Sheets & overlays
    @State private var editorMode: EditorSheetRoute?
    @State private var showsCreateChannel = false
    @State private var showsReputationUpgrade = false
    @State private var votesArticleID: Int?
    @State private var repostsArticleID: Int?
    @State private var repostComposerArticle: CommunityArticle?
    @State private var reportTarget: EntityReportSheet.Target?
    @State private var deleteCandidate: CommunityArticle?
    @State private var lightboxImages: [String] = []
    @State private var lightboxIndex: Int?

    private enum EditorSheetRoute: Identifiable {
        case create(FeedChannel?)
        case edit(CommunityArticle)
        case repost(CommunityArticle, FeedChannel?)

        var id: String {
            switch self {
            case .create(let ch): "create-\(ch?.id ?? 0)"
            case .edit(let a): "edit-\(a.id)"
            case .repost(let a, let ch): "repost-\(a.id)-\(ch?.id ?? 0)"
            }
        }
    }

    private var visibleTabs: [CommunityViewModel.Tab] {
        environment.session.isSignedIn ? [.mine, .fresh, .manage] : [.mine, .fresh]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let model {
                    if model.tab == .manage {
                        ownChannelsContent(model)
                    } else {
                        feedContent(model, for: model.tab)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable {
            if let model {
                if model.tab == .manage {
                    await model.loadOwnChannels(refresh: true, profileID: environment.session.profile?.id)
                } else {
                    await model.load(tab: model.tab, refresh: true)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let model {
                floatingLiquidGlassTopBar(model)
            }
        }
        .navigationTitle("Лента")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            if environment.session.isSignedIn, let model {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        handleCreateTapped(model: model)
                    } label: {
                        Image(systemName: model.tab == .manage ? "plus.rectangle.on.folder" : "square.and.pencil")
                    }
                    .accessibilityLabel(model.tab == .manage ? "Создать канал" : "Создать запись")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    AnixraHaptics.light()
                    environment.openSearch(scope: .articles)
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("Поиск по ленте")
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarProfileButton()
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .task {
            if model == nil {
                model = CommunityViewModel(api: environment.api)
            }
            guard let model else { return }
            if environment.session.isSignedIn && !hasAppliedInitialSignedInTab {
                hasAppliedInitialSignedInTab = true
                model.tab = .mine
                if let pid = environment.session.profile?.id {
                    Task { await model.loadAccountBlogContext(profileID: pid) }
                }
            }
            await model.load()
        }
        .onChange(of: environment.session.isSignedIn) { _, signedIn in
            guard let model else { return }
            if !signedIn && model.tab == .manage {
                model.tab = .fresh
            } else if signedIn, let pid = environment.session.profile?.id {
                Task { await model.loadAccountBlogContext(profileID: pid) }
            }
            Task { await model.load(refresh: true) }
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode).environment(environment).environment(environment.session)
        }
        .sheet(item: $editorMode) { route in
            Group {
                switch route {
                case .create(let channel):
                    ArticleEditorSheet(mode: .create(channel: channel)) { _ in
                        Task { await model?.load(refresh: true) }
                    }
                case .edit(let article):
                    ArticleEditorSheet(mode: .edit(article: article)) { _ in
                        Task { await model?.load(refresh: true) }
                    }
                case .repost(let article, let channel):
                    ArticleEditorSheet(mode: .repost(article: article, channel: channel)) { _ in
                        Task { await model?.load(refresh: true) }
                    }
                }
            }
            .environment(environment)
        }
        .sheet(isPresented: $showsCreateChannel) {
            ChannelEditorSheet(existingChannel: nil) { created in
                if let model {
                    Task { await model.loadOwnChannels(refresh: true, profileID: environment.session.profile?.id) }
                }
                environment.router.pushAfterDismiss(.channel(created.id))
            }
            .environment(environment)
        }
        .sheet(isPresented: $showsReputationUpgrade) {
            ReputationUpgradeSheet(
                currentLevel: model?.myRatingScore ?? 1,
                requiredLevel: 2,
                allowUpgrade: true
            ) { channel in
                model?.recordCreatedBlog(channel)
            }
            .environment(environment)
        }
        .sheet(isPresented: Binding(
            get: { votesArticleID != nil },
            set: { if !$0 { votesArticleID = nil } }
        )) {
            if let id = votesArticleID {
                ArticleVotesSheet(target: .article(id))
                    .environment(environment)
            }
        }
        .sheet(isPresented: Binding(
            get: { repostsArticleID != nil },
            set: { if !$0 { repostsArticleID = nil } }
        )) {
            if let id = repostsArticleID {
                ArticleRepostsSheet(articleID: id)
                    .environment(environment)
            }
        }
        .sheet(item: $repostComposerArticle) { article in
            ArticleRepostComposerSheet(
                article: article,
                onInstantReposted: {
                    Task { await model?.load(refresh: true) }
                },
                onOpenWithComment: { channel in
                    editorMode = .repost(article, channel)
                }
            )
            .environment(environment)
        }
        .sheet(item: $reportTarget) { target in
            EntityReportSheet(target: target)
                .environment(environment)
        }
        .fullScreenCover(isPresented: Binding(
            get: { lightboxIndex != nil },
            set: { if !$0 { lightboxIndex = nil } }
        )) {
            if let idx = lightboxIndex, !lightboxImages.isEmpty {
                MediaLightboxView(images: lightboxImages, initialIndex: idx)
            }
        }
        .confirmationDialog(
            "Удалить запись?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let candidate = deleteCandidate {
                    deleteCandidate = nil
                    Task { await model?.deleteArticle(candidate) }
                }
            }
            Button("Отмена", role: .cancel) { deleteCandidate = nil }
        } message: {
            Text("Запись будет удалена без возможности восстановления.")
        }
        .onChange(of: model?.actionError) { _, newValue in
            guard let newValue, !newValue.isEmpty else { return }
            environment.toast.error(newValue)
            model?.actionError = nil
        }
        .onChange(of: model?.actionNotice) { _, newValue in
            guard let newValue, !newValue.isEmpty else { return }
            environment.toast.success(newValue)
            model?.actionNotice = nil
        }
    }

    // MARK: - Floating Liquid Glass Top Bar

    private func selectTab(_ tab: CommunityViewModel.Tab, model: CommunityViewModel) {
        guard model.tab != tab else { return }
        AnixraHaptics.selection()
        withAnimation(.snappy(duration: 0.28)) {
            model.tab = tab
        }
        if tab == .manage {
            Task { await model.loadOwnChannels(profileID: environment.session.profile?.id) }
        } else {
            Task { await model.load(tab: tab) }
        }
    }

    private func floatingLiquidGlassTopBar(_ model: CommunityViewModel) -> some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(visibleTabs) { tab in
                    let isSelected = model.tab == tab
                    Button {
                        selectTab(tab, model: model)
                    } label: {
                        Group {
                            if tab == .manage {
                                Image(systemName: isSelected ? "star.fill" : "star")
                                    .font(.subheadline.weight(.semibold))
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: "plus")
                                            .font(.system(size: 8, weight: .black))
                                            .offset(x: 4, y: -3)
                                    }
                            } else {
                                Text(tab.title)
                                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(
                            maxWidth: tab == .manage ? 46 : .infinity,
                            minHeight: 34
                        )
                        .contentShape(Capsule())
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color.primary.opacity(0.13))
                                    .matchedGeometryEffect(id: "communityGlassTab", in: glassTabNamespace)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab == .manage ? "Мои каналы и блог" : tab.title)
                }
            }
            .padding(3)
            .frame(maxWidth: 304)
            .glassEffect(.regular.interactive(), in: .capsule)
            .overlay(alignment: .bottom) {
                FestiveAttachedGarland(bulbCount: 8)
                    .offset(y: 12)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    // MARK: - Feed Content ("Моя лента" & "Свежее")

    @ViewBuilder
    private func feedContent(_ model: CommunityViewModel, for pageTab: CommunityViewModel.Tab) -> some View {
        let snap = model.snapshots[pageTab] ?? CommunityViewModel.Snapshot()
        switch snap.phase {
        case .needsSignIn:
            signInCard
        case .failed(let message) where snap.articles.isEmpty:
            ErrorRetryView(message: message) { Task { await model.load(tab: pageTab, refresh: true) } }
                .frame(maxWidth: .infinity, minHeight: 320)
        default:
            if pageTab == .mine {
                if !model.subscriptions.isEmpty {
                    subscriptionsCard(model)
                        .padding(.horizontal, 16)
                } else if snap.phase != .loading && !model.recommendedChannels.isEmpty {
                    recommendedChannelsOnboarding(model)
                        .padding(.horizontal, 16)
                }
            }

            if snap.articles.isEmpty, snap.phase == .loading || snap.phase == .idle {
                ProgressView("Загрузка ленты")
                    .frame(maxWidth: .infinity, minHeight: 280)
            } else if snap.articles.isEmpty {
                ContentUnavailableView(
                    (pageTab == .mine && model.selectedChannelFilter != nil) ? "В этом канале пока нет записей" : "Пока тихо",
                    systemImage: "rectangle.stack",
                    description: Text(
                        (pageTab == .mine && model.selectedChannelFilter != nil)
                            ? "Сбросьте фильтр по каналу или выберите другой период."
                            : "Здесь ещё нет записей."
                    )
                )
                .frame(maxWidth: .infinity, minHeight: 260)
            } else {
                ForEach(snap.articles) { article in
                    CommunityArticleCard(
                        article: article,
                        isPinAvailable: false,
                        isMuteAvailable: true,
                        isSignedIn: environment.session.isSignedIn,
                        isSubscribeAvailable: pageTab == .fresh
                            && environment.session.isSignedIn
                            && article.channel != nil
                            && article.channel?.isBlog != true
                            && !model.subscriptions.contains(where: { $0.id == article.channel?.id }),
                        isSubscribingChannel: article.channel.map { model.subscribingChannelIDs.contains($0.id) } ?? false,
                        onOpenArticle: { environment.router.push(.article(article.id)) },
                        onOpenChannel: { id in environment.router.push(.channel(id)) },
                        onOpenAuthor: { id in environment.router.push(.profile(id)) },
                        onSubscribeChannel: {
                            if let channel = article.channel {
                                Task {
                                    await model.subscribeFromArticleFeed(channelID: channel.id, title: channel.title)
                                }
                            }
                        },
                        onOpenImage: { tapped, gallery in
                            lightboxImages = gallery
                            lightboxIndex = gallery.firstIndex(of: tapped) ?? 0
                        },
                        onVote: { vote in
                            guard environment.session.isSignedIn else { authMode = .password; return }
                            Task { await model.toggleVote(article: article, targetVote: vote) }
                        },
                        onRepost: {
                            if environment.session.isSignedIn {
                                repostComposerArticle = article
                            } else {
                                repostsArticleID = article.id
                            }
                        },
                        onShowVotes: { votesArticleID = article.id },
                        onShowReposts: { repostsArticleID = article.id },
                        onEdit: { editorMode = .edit(article) },
                        onDelete: { deleteCandidate = article },
                        onMuteToggle: { Task { await model.toggleMute(article: article) } },
                        onReport: { reportTarget = .article(article.id) }
                    )
                    .padding(.horizontal, 16)
                    .onAppear {
                        if article.id == snap.articles.last?.id {
                            Task { await model.loadMore(tab: pageTab) }
                        }
                    }
                }
                if snap.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: - Subscriptions Card with Date Filter + Coral Unread Dot

    private func subscriptionsCard(_ model: CommunityViewModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Menu {
                    ForEach(FeedDateFilter.allCases) { option in
                        Button {
                            Task { await model.selectDateFilter(option) }
                        } label: {
                            Label(
                                option.title,
                                systemImage: model.dateFilter == option ? "checkmark" : (option.isPopularPeriod ? "flame" : "clock")
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if model.dateFilter.isPopularPeriod {
                            Image(systemName: "flame.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        Text(model.dateFilter.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("Фильтр ленты по периоду")

                Spacer()

                NavigationLink(value: AppRoute.channelsDirectory) {
                    Text("Все")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(model.subscriptions) { channel in
                        let isSelected = model.selectedChannelFilter?.id == channel.id
                        let hasUnread = ChannelLastSeenStore.shared.hasUnread(for: channel)
                        Button {
                            Task { await model.toggleChannelFilter(channel) }
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topLeading) {
                                    ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 60)
                                        .overlay {
                                            if isSelected {
                                                Circle()
                                                    .stroke(Color.accentColor, lineWidth: 2.5)
                                                    .padding(-3)
                                            }
                                        }
                                    if hasUnread && !isSelected {
                                        Circle()
                                            .fill(Color(red: 0.94, green: 0.36, blue: 0.42))
                                            .frame(width: 12, height: 12)
                                            .overlay {
                                                Circle()
                                                    .stroke(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2)
                                            }
                                            .offset(x: 1, y: 1)
                                    }
                                }
                                .padding(3)

                                Text(channel.title)
                                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                    .frame(width: 68)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }

            if let filtered = model.selectedChannelFilter {
                HStack(spacing: 10) {
                    Button {
                        if filtered.isBlog, let pid = filtered.blogProfileId {
                            environment.router.push(.profile(pid))
                        } else {
                            environment.router.push(.channel(filtered.id))
                        }
                    } label: {
                        Label("Открыть «\(filtered.title)»", systemImage: "arrow.up.right.circle.fill")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.accentColor)

                    Spacer(minLength: 4)

                    Button("Сбросить") {
                        Task { await model.clearChannelFilter() }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func recommendedChannelsOnboarding(_ model: CommunityViewModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Рекомендуемые каналы")
                        .font(.headline)
                    Text("Подпишитесь, чтобы наполнить «Мою ленту»")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                NavigationLink(value: AppRoute.channelsDirectory) {
                    Text("Все")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            ForEach(model.recommendedChannels.prefix(5)) { channel in
                HStack(spacing: 12) {
                    NavigationLink(value: AppRoute.channel(channel.id)) {
                        HStack(spacing: 10) {
                            ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(channel.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text("\(channel.subscriberCount.formatted()) подписчиков")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        Task { await model.toggleSubscribeRecommended(channel) }
                    } label: {
                        Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(channel.isSubscribed ? .secondary : Color.accentColor)
                    .disabled(model.subscribingChannelIDs.contains(channel.id))
                }
            }
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Own Channels & Blog Tab (☆+)

    @ViewBuilder
    private func ownChannelsContent(_ model: CommunityViewModel) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Personal Blog Card
            if let blog = model.myBlog {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        ProfileAvatar(
                            url: blog.avatarURL ?? environment.session.profile.flatMap { URL(string: $0.avatar) },
                            animationURL: blog.avatarAnimationURL,
                            size: 48
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Личный блог")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Text(blog.title.isEmpty ? (environment.session.profile?.login ?? "Мой блог") : blog.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text("\(blog.subscriberCount.formatted()) подписчиков · \(blog.articleCount.formatted()) записей")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        Button {
                            editorMode = .create(blog)
                        } label: {
                            Label("Написать запись", systemImage: "square.and.pencil")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)

                        Button {
                            environment.router.push(.channel(blog.id))
                        } label: {
                            Text("Открыть")
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Личный блог и каналы")
                                .font(.headline)
                            Text("Улучшите профиль, чтобы публиковать записи, создавать каналы и ставить обложку.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        showsReputationUpgrade = true
                    } label: {
                        Text("Улучшить профиль")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Capsule())
                }
                .padding(14)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
            }

            // Managed Channels Header + Filter
            HStack {
                Text("Мои каналы")
                    .font(.headline)
                Spacer()
                Menu {
                    Button {
                        model.ownChannelsOnlySubscribed = false
                        Task { await model.loadOwnChannels(refresh: true, profileID: environment.session.profile?.id) }
                    } label: {
                        if model.ownChannelsOnlySubscribed {
                            Text("Все каналы")
                        } else {
                            Label("Все каналы", systemImage: "checkmark")
                        }
                    }
                    Button {
                        model.ownChannelsOnlySubscribed = true
                        Task { await model.loadOwnChannels(refresh: true, profileID: environment.session.profile?.id) }
                    } label: {
                        if model.ownChannelsOnlySubscribed {
                            Label("Только с подпиской", systemImage: "checkmark")
                        } else {
                            Text("Только с подпиской")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(model.ownChannelsOnlySubscribed ? "С подпиской" : "Все")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                }
            }
            .padding(.horizontal, 16)

            if model.isLoadingOwnChannels && model.ownChannels.isEmpty {
                ProgressView("Загрузка каналов…")
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else if let error = model.ownChannelsError, model.ownChannels.isEmpty {
                ErrorRetryView(message: error) {
                    Task { await model.loadOwnChannels(refresh: true, profileID: environment.session.profile?.id) }
                }
                .frame(maxWidth: .infinity, minHeight: 220)
            } else if model.ownChannels.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "tray")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary.opacity(0.7))
                    Text("Ой, а управлять-то нечем!")
                        .font(.headline)
                    Text("Здесь будут каналы, которыми вы управляете. Создайте свой канал или получите права администратора.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                    Button {
                        handleCreateChannelTapped(model: model)
                    } label: {
                        Label("Создать канал", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Capsule())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
                .padding(.horizontal, 16)
            } else {
                ForEach(model.ownChannels) { channel in
                    NavigationLink(value: AppRoute.channel(channel.id)) {
                        HStack(spacing: 12) {
                            ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 48)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(channel.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    if channel.isVerified {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.caption2)
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                HStack(spacing: 6) {
                                    Text(channel.roleTitle)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    Text("\(channel.subscriberCount.formatted()) подп. · \(channel.articleCount.formatted()) зап.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }

                Button {
                    handleCreateChannelTapped(model: model)
                } label: {
                    Label("Создать новый канал", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .clipShape(Capsule())
                .padding(.horizontal, 16)
            }
        }
    }

    private func handleCreateTapped(model: CommunityViewModel) {
        if model.tab == .manage {
            handleCreateChannelTapped(model: model)
        } else if model.myBlog != nil || !model.ownChannels.isEmpty || model.myRatingScore >= 2 {
            AnixraHaptics.light()
            editorMode = .create(model.selectedChannelFilter?.isAdministratorOrHigher == true ? model.selectedChannelFilter : model.myBlog)
        } else {
            environment.toast.warning(
                "Нужен 2-й уровень репутации",
                subtitle: "Чтобы публиковать записи, улучшите профиль.",
                actionTitle: "Подробнее"
            ) {
                showsReputationUpgrade = true
            }
        }
    }

    private func handleCreateChannelTapped(model: CommunityViewModel) {
        if model.myBlog != nil || model.myRatingScore >= 2 {
            AnixraHaptics.light()
            showsCreateChannel = true
        } else {
            environment.toast.warning(
                "Нужен 2-й уровень репутации",
                subtitle: "Создание каналов открывается со 2-го уровня.",
                actionTitle: "Подробнее"
            ) {
                showsReputationUpgrade = true
            }
        }
    }

    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "person.3.fill").font(.title2).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Лента Anixart").font(.headline)
                    Text("Записи каналов и блогов видны после входа: лента открывается только аккаунту.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button { authMode = .password } label: { Text("Войти").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                Button { authMode = .password } label: { Text("QR-код").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(18)
        .anixraCardSurface(cornerRadius: 20)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

/// The full article as a sheet. Shared with the notifications inbox, which
/// opens a compact article from a notification with the same block renderer.
struct ArticleSheet: View {
    let article: CommunityArticle
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        ProfileAvatar(
                            url: article.channel?.avatarURL ?? article.author?.avatarURL,
                            animationURL: article.channel?.avatarAnimationURL ?? article.author?.avatarAnimationURL,
                            size: 40
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(article.channel?.title.isEmpty == false ? article.channel!.title : (article.author?.login ?? "Сообщество")).font(.headline)
                            if let author = article.author, article.channel != nil {
                                Text(author.login).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if article.document.blocks.isEmpty {
                        Text("У этой записи нет содержимого").font(.body).foregroundStyle(.secondary)
                    } else {
                        ArticleDocumentView(document: article.document)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .navigationTitle("Запись")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        }
    }
}
