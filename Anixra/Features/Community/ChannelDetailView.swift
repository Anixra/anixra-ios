import SwiftUI
import UIKit

@Observable
@MainActor
final class ChannelDetailViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    let channelID: Int
    private(set) var channel: FeedChannel?
    private(set) var suggestionCount: Int = 0
    private(set) var articles: [CommunityArticle] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var hasMore = true
    private(set) var isSubscribing = false
    private(set) var isMuting = false
    private(set) var isTogglingNotifications = false
    var actionError: String?
    var actionNotice: String?

    private var nextPage = 0
    private let api: AnixartAPIClient

    init(channelID: Int, api: AnixartAPIClient) {
        self.channelID = channelID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        if !refresh { phase = .loading }
        nextPage = 0
        hasMore = true
        do {
            async let channelTask = api.channel(id: channelID)
            async let articlesTask = api.channelArticles(channelId: channelID, page: 0)
            let (channelResp, articlesPage) = try await (channelTask, articlesTask)
            channel = channelResp.channel
            suggestionCount = channelResp.suggestionCount
            articles = CommunityViewModel.unique(articlesPage.content.filter { !$0.isDeleted })
            nextPage = 1
            hasMore = !articlesPage.content.isEmpty
            phase = .loaded
            if let loaded = channelResp.channel {
                ChannelLastSeenStore.shared.markSeen(channelID: loaded.id, lastArticleDate: loaded.lastArticleDate)
            }
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            if channel == nil {
                phase = .failed(descriptiveMessage(for: error))
            } else {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let pageNumber = nextPage
        do {
            let page = try await api.channelArticles(channelId: channelID, page: pageNumber)
            let before = articles.count
            articles = CommunityViewModel.unique(articles + page.content.filter { !$0.isDeleted })
            nextPage = pageNumber + 1
            hasMore = !page.content.isEmpty && articles.count > before
        } catch {
            if !(error is CancellationError) {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func applyUpdatedChannel(_ updated: FeedChannel) {
        channel = updated
    }

    func toggleSubscribe() async {
        guard var current = channel, !isSubscribing else { return }
        isSubscribing = true
        defer { isSubscribing = false }
        let wasSubscribed = current.isSubscribed
        current.isSubscribed.toggle()
        current.subscriberCount = max(0, current.subscriberCount + (wasSubscribed ? -1 : 1))
        channel = current
        do {
            if wasSubscribed {
                _ = try await api.unsubscribeChannel(id: channelID)
            } else {
                _ = try await api.subscribeChannel(id: channelID)
            }
        } catch {
            current.isSubscribed = wasSubscribed
            current.subscriberCount = max(0, current.subscriberCount + (wasSubscribed ? 1 : -1))
            channel = current
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleMuteChannel() async {
        guard var current = channel, !isMuting else { return }
        isMuting = true
        defer { isMuting = false }
        let nextMuted = !current.isMuted
        current.isMuted = nextMuted
        channel = current
        do {
            if nextMuted {
                _ = try await api.muteChannel(id: channelID)
                actionNotice = "Канал скрыт из вашей ленты"
            } else {
                _ = try await api.unmuteChannel(id: channelID)
                actionNotice = "Скрытие канала отменено"
            }
        } catch {
            current.isMuted = !nextMuted
            channel = current
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleChannelNotifications() async {
        guard var current = channel, current.isSubscribed, !isTogglingNotifications else { return }
        isTogglingNotifications = true
        defer { isTogglingNotifications = false }
        let wasEnabled = current.notificationsEnabledOrDefault
        current.isNotificationsEnabled = !wasEnabled
        channel = current
        do {
            let response = wasEnabled
                ? try await api.disableChannelNotifications(channelId: channelID)
                : try await api.enableChannelNotifications(channelId: channelID)
            guard response.code == 0 else {
                current.isNotificationsEnabled = wasEnabled
                channel = current
                actionError = ChannelNotificationsResponse.errorMessage(for: response.code)
                return
            }
            current.isNotificationsEnabled = response.isNotificationsEnabled
            channel = current
            if response.isNotificationsEnabled && !response.isArticleNotificationsEnabled {
                actionNotice = "Уведомления канала включены, но общие уведомления о записях выключены в настройках"
            } else if response.isNotificationsEnabled {
                actionNotice = "Уведомления о новых записях включены"
            } else {
                actionNotice = "Уведомления о новых записях выключены"
            }
        } catch {
            current.isNotificationsEnabled = wasEnabled
            channel = current
            actionError = descriptiveMessage(for: error)
        }
    }

    // MARK: - In-Channel Article Actions

    func toggleArticleVote(article: CommunityArticle, targetVote: Int) async {
        let nextVote = article.vote == targetVote ? 0 : targetVote
        let delta = ReleaseCommentsViewModel.likesDelta(from: article.vote, to: nextVote)
        mutateArticle(id: article.id) { item in
            item.vote = nextVote
            item.voteCount += delta
        }
        do {
            _ = try await api.voteArticle(id: article.id, vote: nextVote)
        } catch {
            mutateArticle(id: article.id) { item in
                item.vote = article.vote
                item.voteCount = article.voteCount
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleArticlePin(article: CommunityArticle) async {
        let nextPinned = !article.isPinned
        mutateArticle(id: article.id) { item in
            item.isPinned = nextPinned
        }
        do {
            _ = try await api.pinArticle(articleId: article.id, isPinned: nextPinned)
            actionNotice = nextPinned ? "Запись закреплена" : "Запись откреплена"
            await load(refresh: true)
        } catch {
            mutateArticle(id: article.id) { item in
                item.isPinned = !nextPinned
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleArticleMute(article: CommunityArticle) async {
        let nextMuted = !article.isMuted
        mutateArticle(id: article.id) { item in
            item.isMuted = nextMuted
        }
        do {
            if nextMuted {
                _ = try await api.muteArticle(articleId: article.id)
                actionNotice = "Запись скрыта"
            } else {
                _ = try await api.unmuteArticle(articleId: article.id)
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
        do {
            let result = try await api.deleteArticle(articleId: article.id)
            if result.code == 0 {
                articles.removeAll { $0.id == article.id }
                if var current = channel {
                    current.articleCount = max(0, current.articleCount - 1)
                    channel = current
                }
                actionNotice = "Запись удалена"
            } else {
                actionError = "Не удалось удалить запись (код \(result.code))"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    private func mutateArticle(id: Int, transform: (inout CommunityArticle) -> Void) {
        guard let idx = articles.firstIndex(where: { $0.id == id }) else { return }
        transform(&articles[idx])
    }
}

// MARK: - Channel Detail Screen

struct ChannelDetailView: View {
    let channelID: Int
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var model: ChannelDetailViewModel?
    @State private var searchQuery = ""
    @State private var searchedArticles: [CommunityArticle] = []
    @State private var isSearchingChannel = false

    // Channel management sheets
    @State private var showsEditChannel = false
    @State private var showsInfoSheet = false
    @State private var showsSuggestions = false
    @State private var showsPermissions = false
    @State private var showsBlocks = false
    @State private var showsSubscribers = false
    @State private var reportTarget: EntityReportSheet.Target?

    // Article sheets & lightbox
    @State private var editorMode: ChannelEditorRoute?
    @State private var votesArticleID: Int?
    @State private var repostsArticleID: Int?
    @State private var repostComposerArticle: CommunityArticle?
    @State private var deleteCandidate: CommunityArticle?
    @State private var lightboxImages: [String] = []
    @State private var lightboxIndex: Int?

    private enum ChannelEditorRoute: Identifiable {
        case create(FeedChannel)
        case suggest(FeedChannel)
        case edit(CommunityArticle)
        case repost(CommunityArticle, FeedChannel?)

        var id: String {
            switch self {
            case .create(let c): "create-\(c.id)"
            case .suggest(let c): "suggest-\(c.id)"
            case .edit(let a): "edit-\(a.id)"
            case .repost(let a, let c): "repost-\(a.id)-\(c?.id ?? 0)"
            }
        }
    }

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let channel = model?.channel, let model {
                    channelHeader(channel, model: model)
                    AnixraInlineSearchField(text: $searchQuery, prompt: "Поиск записей в канале")
                        .padding(.horizontal, 16)
                    if trimmedSearch.isEmpty {
                        if model.articles.isEmpty {
                            ContentUnavailableView(
                                "Записей пока нет",
                                systemImage: "doc.richtext",
                                description: Text(channel.isAdministratorOrHigher ? "Опубликуйте первую запись в канале." : "В этом канале ещё нет публикаций.")
                            )
                            .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            ForEach(model.articles) { article in
                                articleCard(article, model: model)
                                    .padding(.horizontal, 16)
                                    .onAppear {
                                        if article.id == model.articles.last?.id {
                                            Task { await model.loadMore() }
                                        }
                                    }
                            }
                            if model.isLoadingMore {
                                ProgressView().frame(maxWidth: .infinity)
                            }
                        }
                    } else if isSearchingChannel {
                        ProgressView("Поиск по каналу…")
                            .frame(maxWidth: .infinity, minHeight: 220)
                    } else if searchedArticles.isEmpty {
                        ContentUnavailableView(
                            "Ничего не найдено",
                            systemImage: "magnifyingglass",
                            description: Text("В канале нет записей по запросу «\(trimmedSearch)»")
                        )
                        .frame(maxWidth: .infinity, minHeight: 220)
                    } else {
                        ForEach(searchedArticles) { article in
                            articleCard(article, model: model)
                                .padding(.horizontal, 16)
                        }
                    }
                } else if case .failed(let message) = model?.phase {
                    ErrorRetryView(message: message) { Task { await model?.load(refresh: true) } }
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    ProgressView("Загрузка канала")
                        .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.bottom, 28)
        }
        .navigationTitle(model?.channel?.title ?? "Канал")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let channel = model?.channel, let model {
                ToolbarItem(placement: .topBarTrailing) {
                    channelMoreMenu(channel, model: model)
                }
            }
        }
        .task(id: trimmedSearch) {
            let query = trimmedSearch
            guard !query.isEmpty else {
                searchedArticles = []
                isSearchingChannel = false
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            isSearchingChannel = true
            defer { isSearchingChannel = false }
            if let page = try? await environment.api.searchChannelArticles(channelId: channelID, query: query, page: 0),
               !Task.isCancelled {
                searchedArticles = CommunityViewModel.unique(page.content.filter { !$0.isDeleted })
            }
        }
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil {
                model = ChannelDetailViewModel(channelID: channelID, api: environment.api)
                await model?.load()
            }
        }
        .sheet(isPresented: $showsEditChannel) {
            if let channel = model?.channel {
                ChannelEditorSheet(
                    existingChannel: channel,
                    onSaved: { updated in
                        model?.applyUpdatedChannel(updated)
                        Task { await model?.load(refresh: true) }
                    },
                    onDeleted: {
                        dismiss()
                    }
                )
                .environment(environment)
            }
        }
        .sheet(isPresented: $showsInfoSheet) {
            if let channel = model?.channel {
                ChannelInfoSheet(channel: channel)
            }
        }
        .sheet(isPresented: $showsSuggestions) {
            if let channel = model?.channel {
                ChannelSuggestionsSheet(channel: channel) {
                    Task { await model?.load(refresh: true) }
                }
                .environment(environment)
            }
        }
        .sheet(isPresented: $showsPermissions) {
            if let channel = model?.channel {
                ChannelPermissionsSheet(channel: channel)
                    .environment(environment)
            }
        }
        .sheet(isPresented: $showsBlocks) {
            if let channel = model?.channel {
                ChannelBlocksSheet(channel: channel)
                    .environment(environment)
            }
        }
        .sheet(isPresented: $showsSubscribers) {
            if let channel = model?.channel {
                ChannelSubscribersSheet(channel: channel)
                    .environment(environment)
            }
        }
        .sheet(item: $editorMode) { route in
            Group {
                switch route {
                case .create(let channel):
                    ArticleEditorSheet(mode: .create(channel: channel)) { _ in
                        Task { await model?.load(refresh: true) }
                    }
                case .suggest(let channel):
                    ArticleEditorSheet(mode: .suggest(channel: channel)) { _ in
                        model?.actionNotice = "Запись отправлена в предложку"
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

    private func articleCard(_ article: CommunityArticle, model: ChannelDetailViewModel) -> some View {
        CommunityArticleCard(
            article: article,
            isPinAvailable: true,
            isMuteAvailable: true,
            isSignedIn: environment.session.isSignedIn,
            onOpenArticle: { environment.router.push(.article(article.id)) },
            onOpenChannel: { id in
                if id != channelID { environment.router.push(.channel(id)) }
            },
            onOpenAuthor: { id in environment.router.push(.profile(id)) },
            onOpenImage: { tapped, gallery in
                lightboxImages = gallery
                lightboxIndex = gallery.firstIndex(of: tapped) ?? 0
            },
            onVote: { vote in
                guard environment.session.isSignedIn else { return }
                Task { await model.toggleArticleVote(article: article, targetVote: vote) }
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
            onPinToggle: { Task { await model.toggleArticlePin(article: article) } },
            onEdit: { editorMode = .edit(article) },
            onDelete: { deleteCandidate = article },
            onMuteToggle: { Task { await model.toggleArticleMute(article: article) } },
            onReport: { reportTarget = .article(article.id) }
        )
    }

    private func channelMoreMenu(_ channel: FeedChannel, model: ChannelDetailViewModel) -> some View {
        let shareURL = URL(string: "https://anixart.tv/channel/\(channel.id)")
        return Menu {
            if environment.session.isSignedIn, channel.isAdministratorOrHigher {
                Button { showsEditChannel = true } label: {
                    Label("Управление каналом", systemImage: "slider.horizontal.3")
                }
                Button { showsSuggestions = true } label: {
                    Label(
                        model.suggestionCount > 0 ? "Предложка (\(model.suggestionCount))" : "Предложка",
                        systemImage: "tray.and.arrow.down"
                    )
                }
                Button { showsPermissions = true } label: {
                    Label("Администраторы", systemImage: "person.badge.shield.checkmark")
                }
                Button { showsBlocks = true } label: {
                    Label("Чёрный список", systemImage: "hand.raised")
                }
                Divider()
            }

            Button { showsInfoSheet = true } label: {
                Label("О канале", systemImage: "info.circle")
            }
            Button { showsSubscribers = true } label: {
                Label("Подписчики", systemImage: "person.2")
            }

            Divider()

            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = shareURL.absoluteString
                    model.actionNotice = "Ссылка на канал скопирована"
                } label: {
                    Label("Скопировать ссылку", systemImage: "link")
                }
            }

            if environment.session.isSignedIn, !channel.isCreator {
                if channel.isSubscribed {
                    Button {
                        AnixraHaptics.chipToggle(isSelected: !channel.notificationsEnabledOrDefault)
                        Task { await model.toggleChannelNotifications() }
                    } label: {
                        Label(
                            channel.notificationsEnabledOrDefault ? "Выключить уведомления" : "Включить уведомления",
                            systemImage: channel.notificationsEnabledOrDefault ? "bell.slash" : "bell"
                        )
                    }
                    .disabled(model.isTogglingNotifications)
                }
                Button {
                    Task { await model.toggleMuteChannel() }
                } label: {
                    Label(
                        channel.isMuted ? "Отменить скрытие канала" : "Скрыть канал",
                        systemImage: channel.isMuted ? "eye" : "eye.slash"
                    )
                }
                Divider()
                Button(role: .destructive) {
                    reportTarget = .channel(channel.id)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Меню канала")
    }

    private func channelHeader(_ channel: FeedChannel, model: ChannelDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let cover = channel.coverURL {
                Button {
                    lightboxImages = [cover.absoluteString]
                    lightboxIndex = 0
                } label: {
                    Color.clear
                        .frame(height: 146)
                        .frame(maxWidth: .infinity)
                        .overlay { PosterImage(url: cover) }
                        .overlay {
                            if let coverAnim = channel.coverAnimationURL,
                               !environment.settings.isPowerSavingActive {
                                LoopingMediaVideoView(url: coverAnim)
                                    .allowsHitTesting(false)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                Button {
                    if let url = channel.avatarURL?.absoluteString {
                        lightboxImages = [url]
                        lightboxIndex = 0
                    }
                } label: {
                    ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 58)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(channel.title)
                            .font(.title3.weight(.bold))
                            .lineLimit(2)
                        if channel.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Color.accentColor)
                                .font(.subheadline)
                        }
                    }

                    Button {
                        showsSubscribers = true
                    } label: {
                        Text("\(channel.subscriberCount.formatted()) подписчиков · \(channel.articleCount.formatted()) записей")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    if channel.isAdministratorOrHigher {
                        Text(channel.roleTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }
                Spacer(minLength: 0)
            }

            if !channel.details.isEmpty {
                Button {
                    showsInfoSheet = true
                } label: {
                    Text(AnixartHTMLFormatter.attributedString(from: channel.details))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }

            if channel.isBlocked {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Вы заблокированы в этом канале")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                        if let reason = channel.blockReason, !reason.isEmpty {
                            Text("Причина: \(reason)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if channel.isBlog, let ownerID = channel.blogProfileId {
                NavigationLink(value: AppRoute.profile(ownerID)) {
                    Label("Открыть профиль автора", systemImage: "person.crop.circle")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
            }

            if environment.session.isSignedIn {
                HStack(spacing: 10) {
                    if !channel.isCreator || !channel.isBlog {
                        Button {
                            if channel.isSubscribed {
                                AnixraHaptics.voteClear()
                            } else {
                                AnixraHaptics.voteUp()
                            }
                            Task { await model.toggleSubscribe() }
                        } label: {
                            Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(channel.isSubscribed ? .secondary : Color.accentColor)
                        .disabled(model.isSubscribing)
                    }

                    if !channel.isCreator, channel.isSubscribed {
                        Button {
                            AnixraHaptics.chipToggle(isSelected: !channel.notificationsEnabledOrDefault)
                            Task { await model.toggleChannelNotifications() }
                        } label: {
                            Image(systemName: channel.notificationsEnabledOrDefault ? "bell.fill" : "bell.slash")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 42, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .tint(channel.notificationsEnabledOrDefault ? Color.accentColor : .secondary)
                        .disabled(model.isTogglingNotifications)
                        .accessibilityLabel(channel.notificationsEnabledOrDefault ? "Выключить уведомления о записях" : "Включить уведомления о записях")
                    }

                    if !channel.isCreator {
                        Button {
                            Task { await model.toggleMuteChannel() }
                        } label: {
                            Image(systemName: channel.isMuted ? "eye.slash.fill" : "eye")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 42, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .tint(channel.isMuted ? .orange : .secondary)
                        .disabled(model.isMuting)
                        .accessibilityLabel(channel.isMuted ? "Показать канал в ленте" : "Скрыть канал из ленты")
                    }
                }

                if channel.isAdministratorOrHigher {
                    HStack(spacing: 10) {
                        Button {
                            editorMode = .create(channel)
                        } label: {
                            Label("Написать запись", systemImage: "square.and.pencil")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.bordered)
                        .tint(Color.accentColor)

                        Button {
                            showsEditChannel = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 42, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Настройки канала")
                    }
                } else if channel.isArticleSuggestionEnabled && !channel.isBlocked {
                    Button {
                        editorMode = .suggest(channel)
                    } label: {
                        Label("Предложить запись", systemImage: "paperplane")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                    }
                    .buttonStyle(.bordered)
                }

                if channel.isAdministratorOrHigher && model.suggestionCount > 0 {
                    Button {
                        showsSuggestions = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "tray.full.fill")
                                .foregroundStyle(Color.accentColor)
                            Text("Предложенные записи")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(model.suggestionCount)")
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor, in: Capsule())
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(12)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .anixraCardSurface(cornerRadius: 20)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

/// Compact article card retained for `SearchView` and other read-only article lists,
/// sharing the same typed block renderer & zero-pillarbox media grid as `CommunityArticleCard`.
struct CommunityArticleRowCard: View {
    let article: CommunityArticle

    var body: some View {
        let preview = article.previewSlice()
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProfileAvatar(
                    url: article.channel?.avatarURL ?? article.author?.avatarURL,
                    animationURL: article.channel?.avatarAnimationURL ?? article.author?.avatarAnimationURL,
                    size: 36
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(article.channel?.title.isEmpty == false ? article.channel!.title : (article.author?.login ?? "Запись"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if article.channel?.isVerified == true {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        if let badgeURL = article.channel?.badgeImageURL ?? article.author?.badgeImageURL {
                            PosterImage(url: badgeURL)
                                .frame(width: 16, height: 16)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            if !preview.blocks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(preview.blocks) { block in
                        ArticleBlockView(block: block, isFeedPreview: true)
                    }
                }
            }
            HStack(spacing: 16) {
                Label("\(article.commentCount)", systemImage: "bubble.right")
                if article.repostCount > 0 {
                    Label("\(article.repostCount)", systemImage: "arrowshape.turn.up.left")
                }
                Spacer()
                Label("\(article.voteCount)", systemImage: article.vote == 1 ? "chevron.down" : "chevron.up")
                    .foregroundStyle(article.voteCount > 0 ? .green : (article.voteCount < 0 ? .red : .secondary))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .anixraCardSurface(cornerRadius: 18)
    }
}
