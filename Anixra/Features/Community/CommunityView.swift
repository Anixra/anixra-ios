import SwiftUI
import UIKit

@Observable
@MainActor
final class CommunityViewModel {
    enum Tab: String, CaseIterable, Identifiable {
        case mine
        case fresh
        var id: String { rawValue }
        var title: String { self == .mine ? "Моя лента" : "Свежее" }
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
    private(set) var snapshots: [Tab: Snapshot] = [.mine: Snapshot(), .fresh: Snapshot()]
    private(set) var subscriptions: [FeedChannel] = []
    private let api: any FeedAPI

    init(api: any FeedAPI) { self.api = api }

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
        let current = tab
        var snap = snapshots[current] ?? Snapshot()
        if snap.phase == .loading { return }
        if !refresh, !snap.articles.isEmpty { return }
        if refresh { snap.nextPage = 0; snap.hasMore = true }
        snap.phase = .loading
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
            if current == .fresh { await loadSubscriptions() }
        } catch {
            handle(error, tab: current)
        }
    }

    func loadMore() async {
        let current = tab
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

    private func fetch(tab: Tab, page: Int) async throws -> Page<CommunityArticle> {
        switch tab {
        case .fresh: return try await api.latestArticles(page: page)
        case .mine: return try await api.feedArticles(page: page, channelId: nil, date: 0)
        }
    }

    private func loadSubscriptions() async {
        guard subscriptions.isEmpty else { return }
        if let page = try? await api.channelSubscriptions(page: 0) {
            subscriptions = page.content.filter { !$0.isDeleted }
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

struct CommunityView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openURL) private var systemOpenURL
    @State private var model: CommunityViewModel?
    @State private var authMode: AuthMode?
    @State private var opened: CommunityArticle?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let model {
                    content(model)
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .padding(.bottom, 28)
        }
        .refreshable { await model?.load(refresh: true) }
        .safeAreaInset(edge: .top) {
            if let model {
                @Bindable var model = model
                Picker("Лента", selection: $model.tab) {
                    ForEach(CommunityViewModel.Tab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
                .onChange(of: model.tab) { _, _ in Task { await model.load() } }
            }
        }
        .navigationTitle("Лента")
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.profile(nil)) {
                    ProfileAvatar(url: environment.session.profile.flatMap { URL(string: $0.avatar) })
                }
                .accessibilityLabel("Профиль")
            }
        }
        .task {
            if model == nil { model = CommunityViewModel(api: environment.api) }
            await model?.load()
        }
        .onChange(of: environment.session.isSignedIn) { _, _ in
            Task { await model?.load(refresh: true) }
        }
        .sheet(item: $authMode) { mode in
            AuthView(initialMode: mode).environment(environment).environment(environment.session)
        }
        .sheet(item: $opened) { article in
            ArticleSheet(article: article)
        }
        .environment(\.openURL, OpenURLAction { url in
            if url.scheme == "anixra", url.host == "hashtag",
               let tag = url.pathComponents.dropFirst().first?.removingPercentEncoding,
               !tag.isEmpty {
                environment.search.query = "#\(tag)"
                environment.router.requestedSearchScope = .articles
                environment.router.tab = .search
                return .handled
            }
            return systemOpenURL(url)
        })
    }

    @ViewBuilder
    private func content(_ model: CommunityViewModel) -> some View {
        switch model.phase {
        case .needsSignIn:
            signInCard
        case .failed(let message) where model.articles.isEmpty:
            ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                .frame(maxWidth: .infinity, minHeight: 320)
        default:
            if !model.subscriptions.isEmpty, model.tab == .mine {
                subscriptionsRail(model)
            }
            if model.articles.isEmpty, model.phase == .loading || model.phase == .idle {
                ProgressView("Загрузка ленты").frame(maxWidth: .infinity, minHeight: 320)
            } else if model.articles.isEmpty {
                ContentUnavailableView("Пока тихо", systemImage: "person.3", description: Text("Здесь ещё нет записей"))
                    .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                ForEach(model.articles) { article in
                    NavigationLink(value: AppRoute.article(article.id)) {
                        CommunityCard(article: article)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .onAppear { if article.id == model.articles.last?.id { Task { await model.loadMore() } } }
                }
                if model.snapshot.isLoadingMore {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func subscriptionsRail(_ model: CommunityViewModel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(model.subscriptions) { channel in
                    NavigationLink(value: AppRoute.channel(channel.id)) {
                        VStack(spacing: 6) {
                            ProfileAvatar(url: channel.avatarURL, size: 48)
                            Text(channel.title).font(.caption2).lineLimit(1).frame(width: 64)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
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
                Button { authMode = .qr } label: { Text("QR-код").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(18)
        .anixraCardSurface(cornerRadius: 20)
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

private struct CommunityCard: View {
    let article: CommunityArticle
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProfileAvatar(url: article.channel?.avatarURL ?? article.author?.avatarURL, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(article.channel?.title.isEmpty == false ? article.channel!.title : (article.author?.login ?? "Сообщество")).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(Self.relative(article.creationDate)).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if article.isPinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(.secondary) }
            }
            if !article.text.isEmpty {
                Text(AnixartHTMLFormatter.applyHashtagLinks(to: AttributedString(article.text)))
                    .font(.subheadline)
                    .lineLimit(6)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            FeedMediaPreviewStrip(urls: article.previewImages)
            HStack(spacing: 16) {
                Label("\(article.voteCount)", systemImage: "arrow.up")
                Label("\(article.commentCount)", systemImage: "bubble.right")
                Label("\(article.repostCount)", systemImage: "arrow.2.squarepath")
            }
            .font(.caption).foregroundStyle(.secondary).labelStyle(.titleAndIcon)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    @MainActor
    private static func relative(_ timestamp: Int) -> String {
        AnixraFormatters.relativeDate(unixSeconds: timestamp)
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
                        ProfileAvatar(url: article.channel?.avatarURL ?? article.author?.avatarURL, size: 40)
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
