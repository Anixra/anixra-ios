import SwiftUI

@Observable
@MainActor
final class ChannelDetailViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    let channelID: Int
    private(set) var channel: FeedChannel?
    private(set) var articles: [CommunityArticle] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var hasMore = true
    private(set) var isSubscribing = false
    var actionError: String?

    private var nextPage = 0
    private let api: AnixartAPIClient

    init(channelID: Int, api: AnixartAPIClient) {
        self.channelID = channelID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        phase = .loading
        nextPage = 0
        hasMore = true
        do {
            async let channelTask = api.channel(id: channelID)
            async let articlesTask = api.channelArticles(channelId: channelID, page: 0)
            let (channelResp, articlesPage) = try await (channelTask, articlesTask)
            channel = channelResp.channel
            articles = CommunityViewModel.unique(articlesPage.content.filter { !$0.isDeleted })
            nextPage = 1
            hasMore = !articlesPage.content.isEmpty
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            phase = .failed(descriptiveMessage(for: error))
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
}

struct ChannelDetailView: View {
    let channelID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ChannelDetailViewModel?
    @State private var searchQuery = ""
    @State private var searchedArticles: [CommunityArticle] = []
    @State private var isSearchingChannel = false

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 16) {
                if let channel = model?.channel, let model {
                    if trimmedSearch.isEmpty {
                        channelHeader(channel, model: model)
                        if model.articles.isEmpty {
                            ContentUnavailableView("Записей нет", systemImage: "doc.richtext")
                                .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            ForEach(model.articles) { article in
                                NavigationLink(value: AppRoute.article(article.id)) {
                                    CommunityArticleRowCard(article: article)
                                }
                                .buttonStyle(.plain)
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
                            NavigationLink(value: AppRoute.article(article.id)) {
                                CommunityArticleRowCard(article: article)
                            }
                            .buttonStyle(.plain)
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
            .padding(.bottom, 24)
        }
        .navigationTitle(model?.channel?.title ?? "Канал")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: "Поиск записей в канале")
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
        .alert(
            "Канал",
            isPresented: Binding(
                get: { model?.actionError != nil },
                set: { if !$0 { model?.actionError = nil } }
            )
        ) {
            Button("OK") { model?.actionError = nil }
        } message: {
            Text(model?.actionError ?? "")
        }
    }

    private func channelHeader(_ channel: FeedChannel, model: ChannelDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let cover = channel.coverURL {
                Color.clear
                    .frame(height: 140)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        PosterImage(url: cover)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            HStack(spacing: 12) {
                ProfileAvatar(url: channel.avatarURL, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(channel.title)
                            .font(.title3.weight(.bold))
                            .lineLimit(2)
                        if channel.isVerified {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(.indigo)
                                .font(.subheadline)
                        }
                    }
                    Text("\(channel.subscriberCount.formatted()) подписчиков · \(channel.articleCount.formatted()) записей")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !channel.details.isEmpty {
                Text(AnixartHTMLFormatter.attributedString(from: channel.details))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if environment.session.isSignedIn {
                Button {
                    Task { await model.toggleSubscribe() }
                } label: {
                    Text(channel.isSubscribed ? "Вы подписаны" : "Подписаться")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                .tint(channel.isSubscribed ? .secondary : .indigo)
                .disabled(model.isSubscribing)
            }
        }
        .padding(16)
        .anixraCardSurface(cornerRadius: 20)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

struct CommunityArticleRowCard: View {
    let article: CommunityArticle

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProfileAvatar(url: article.channel?.avatarURL ?? article.author?.avatarURL, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(article.channel?.title ?? article.author?.login ?? "Запись")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            if !article.text.isEmpty {
                Text(article.text)
                    .font(.subheadline)
                    .lineLimit(5)
                    .multilineTextAlignment(.leading)
            }
            FeedMediaPreviewStrip(urls: article.previewImages)
            HStack(spacing: 16) {
                Label("\(article.voteCount)", systemImage: article.vote == 2 ? "hand.thumbsup.fill" : "hand.thumbsup")
                Label("\(article.commentCount)", systemImage: "text.bubble")
                if article.repostCount > 0 {
                    Label("\(article.repostCount)", systemImage: "arrow.2.squarepath")
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .anixraCardSurface(cornerRadius: 18)
    }
}
