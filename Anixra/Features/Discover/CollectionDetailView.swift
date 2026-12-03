import SwiftUI

@Observable
@MainActor
final class CollectionDetailViewModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case empty
        case failed(String)
    }

    static let pageSize = 25
    private static let requestTimeout: Double = 30

    let collectionID: Int
    private(set) var detail: CollectionDetail?
    private(set) var releases: [AnimeRelease] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?

    private var nextPage = 0
    private(set) var hasMore = false
    private var totalCount = 0
    private var generation = 0

    private let api: any CollectionAPI

    init(api: any CollectionAPI, collectionID: Int) {
        self.api = api
        self.collectionID = collectionID
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = collectionID
        if !refresh { releases = [] }
        nextPage = 0
        hasMore = false
        totalCount = 0
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let response = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collection(id: id)
            }
            guard self.generation == generation else { return }
            guard let loaded = response.collection else {
                phase = .failed("Сервер не вернул коллекцию")
                return
            }
            detail = loaded
            totalCount = loaded.releaseCount
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collectionReleases(id: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = HomeViewModel.unique(page.content)
            releases = unique
            nextPage = 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty && totalCount == 0 ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = releases.isEmpty && detail == nil ? .idle : .loaded
                return
            }
            if !releases.isEmpty || detail != nil {
                phase = .loaded
                loadMoreError = descriptiveMessage(for: error)
            } else {
                phase = .failed(descriptiveMessage(for: error))
            }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = collectionID
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.collectionReleases(id: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(releases.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            releases.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: releases.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

/// Full collection screen, pushed by `AppRoute.collection(id)`.
/// The summary that opened it (hub or profile preview) is never shown as
/// the list: metadata comes from `GET /collection/{id}` and titles from
/// the paged releases endpoint, so a collection with `release_count=100`
/// really loads all 100, not the 3 preview titles.
struct CollectionDetailView: View {
    let collectionID: Int
    var previewTitle = ""
    var previewDetails = ""
    var previewImage: URL? = nil

    @Environment(AppEnvironment.self) private var environment
    @State private var model: CollectionDetailViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                content
            }
            .padding(.bottom, 24)
        }
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil {
                model = CollectionDetailViewModel(api: environment.api, collectionID: collectionID)
            }
            await model?.load()
        }
        .navigationTitle("Коллекция")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        let detail = model?.detail
        return VStack(alignment: .leading, spacing: 12) {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay { PosterImage(url: detail?.imageURL ?? previewImage) }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text(detail?.title ?? previewTitle)
                .font(.title2.weight(.bold))
            let details = detail?.details ?? previewDetails
            if !details.isEmpty {
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let detail {
                HStack(spacing: 14) {
                    Label("\(detail.releaseCount)", systemImage: "square.stack")
                    if detail.favoritesCount > 0 {
                        Label("\(detail.favoritesCount)", systemImage: "heart")
                    }
                    if detail.commentCount > 0 {
                        Label("\(detail.commentCount)", systemImage: "text.bubble")
                    }
                    if detail.isFavorite {
                        Label("В избранном", systemImage: "heart.fill")
                    }
                    if detail.isPrivate {
                        Label("Приватная", systemImage: "lock")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let creator = detail.creator {
                    NavigationLink(value: AppRoute.profile(creator.id)) {
                        HStack(spacing: 8) {
                            ProfileAvatar(url: creator.avatarURL, size: 28)
                            Text(creator.login)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.releases.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    loadingRow
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Коллекция пуста", systemImage: "square.stack", description: Text("Сервер подтвердил, что в коллекции нет тайтлов"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ReleaseGrid(releases: model.releases)
                footer(model)
            }
        } else {
            loadingRow
        }
    }

    private var loadingRow: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Загрузка коллекции…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    @ViewBuilder
    private func footer(_ model: CollectionDetailViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 10) {
                ProgressView()
                Text("Загружаем ещё…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
        } else if model.hasMore {
            Color.clear
                .frame(height: 1)
                .onAppear { Task { await model.loadMore() } }
        }
    }
}
