import SwiftUI

// MARK: - One bookmark list of a profile

@Observable
@MainActor
final class ProfileListViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    let profileID: Int
    let status: Int
    private(set) var releases: [AnimeRelease] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var totalCount = 0

    private var nextPage = 0
    private var generation = 0
    private let api: any ProfileSectionsAPI

    init(api: any ProfileSectionsAPI, profileID: Int, status: Int) {
        self.api = api
        self.profileID = profileID
        self.status = status
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = profileID
        let status = self.status
        if !refresh { releases = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileListByProfile(profileId: id, status: status, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = Self.unique(page.content)
            releases = unique
            nextPage = 1
            totalCount = page.totalCount
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = releases.isEmpty ? .idle : .loaded
                return
            }
            phase = releases.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
            if !releases.isEmpty { loadMoreError = descriptiveMessage(for: error) }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = profileID
        let status = self.status
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileListByProfile(profileId: id, status: status, page: pageNumber)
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

    nonisolated static func unique(_ items: [AnimeRelease]) -> [AnimeRelease] {
        var seen: Set<Int> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    nonisolated static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

struct ProfileListView: View {
    let profileID: Int
    let status: Int
    let title: String
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileListViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                content
            }
            .padding(.bottom, 24)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task {
            if model == nil {
                model = ProfileListViewModel(api: environment.api, profileID: profileID, status: status)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.releases.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("В списке пусто", systemImage: "bookmark", description: Text("Сервер подтвердил, что в этом списке нет тайтлов"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ReleaseGrid(releases: model.releases)
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func footer(_ model: ProfileListViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 10) { ProgressView(); Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if let message = model.loadMoreError {
            VStack(spacing: 8) {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Повторить") { Task { await model.loadMore() } }.buttonStyle(.bordered).controlSize(.small)
            }.frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if model.hasMore {
            Color.clear.frame(height: 1).onAppear { Task { await model.loadMore() } }
        }
    }
}

// MARK: - Full collections list of a profile

@Observable
@MainActor
final class ProfileCollectionsViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    let profileID: Int
    private(set) var collections: [ProfileCollection] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var totalCount = 0

    private var nextPage = 0
    private var generation = 0
    private let api: any ProfileSectionsAPI

    init(api: any ProfileSectionsAPI, profileID: Int) {
        self.api = api
        self.profileID = profileID
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = profileID
        if !refresh { collections = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileCollections(profileId: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = Self.unique(page.content)
            collections = unique
            nextPage = 1
            totalCount = page.totalCount
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = collections.isEmpty ? .idle : .loaded
                return
            }
            phase = collections.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
            if !collections.isEmpty { loadMoreError = descriptiveMessage(for: error) }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = profileID
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileCollections(profileId: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(collections.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            collections.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: collections.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    nonisolated static func unique(_ items: [ProfileCollection]) -> [ProfileCollection] {
        var seen: Set<Int> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    nonisolated static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

struct ProfileCollectionsView: View {
    let profileID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileCollectionsViewModel?
    @State private var searchQuery = ""
    @State private var searchedCollections: [ProfileCollection] = []
    @State private var isSearchingCollections = false

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Поиск коллекций профиля", text: $searchQuery)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())

                if trimmedSearch.isEmpty {
                    content
                } else if isSearchingCollections {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                } else if searchedCollections.isEmpty {
                    ContentUnavailableView(
                        "Ничего не найдено",
                        systemImage: "magnifyingglass",
                        description: Text("У пользователя нет коллекций по запросу «\(trimmedSearch)»")
                    )
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    ForEach(searchedCollections) { collection in
                        NavigationLink(value: AppRoute.collection(collection.id)) {
                            CollectionCard(title: collection.title, image: collection.imageURL, releaseCount: collection.releaseCount)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .navigationTitle("Коллекции")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task(id: trimmedSearch) {
            let query = trimmedSearch
            guard !query.isEmpty else {
                searchedCollections = []
                isSearchingCollections = false
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSearchingCollections = true
            defer { isSearchingCollections = false }
            if let page = try? await environment.api.searchProfileCollections(profileId: profileID, query: query, page: 0),
               !Task.isCancelled {
                searchedCollections = ProfileCollectionsViewModel.unique(page.content)
            }
        }
        .task {
            if model == nil {
                model = ProfileCollectionsViewModel(api: environment.api, profileID: profileID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.collections.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Коллекций нет", systemImage: "square.stack", description: Text("Сервер подтвердил, что у профиля нет коллекций"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ForEach(model.collections) { collection in
                    NavigationLink(value: AppRoute.collection(collection.id)) {
                        CollectionCard(title: collection.title, image: collection.imageURL, releaseCount: collection.releaseCount)
                    }
                    .buttonStyle(.plain)
                }
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func footer(_ model: ProfileCollectionsViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 10) { ProgressView(); Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if let message = model.loadMoreError {
            VStack(spacing: 8) {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Повторить") { Task { await model.loadMore() } }.buttonStyle(.bordered).controlSize(.small)
            }.frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if model.hasMore {
            Color.clear.frame(height: 1).onAppear { Task { await model.loadMore() } }
        }
    }
}

// MARK: - Full video list of a profile

@Observable
@MainActor
final class ProfileVideosViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    let profileID: Int
    private(set) var videos: [ProfileVideo] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var totalCount = 0

    private var nextPage = 0
    private var generation = 0
    private let api: any ProfileSectionsAPI

    init(api: any ProfileSectionsAPI, profileID: Int) {
        self.api = api
        self.profileID = profileID
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = profileID
        if !refresh { videos = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileVideos(profileId: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = Self.unique(page.content)
            videos = unique
            nextPage = 1
            totalCount = page.totalCount
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = videos.isEmpty ? .idle : .loaded
                return
            }
            phase = videos.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
            if !videos.isEmpty { loadMoreError = descriptiveMessage(for: error) }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = profileID
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileVideos(profileId: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(videos.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            videos.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: videos.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    nonisolated static func unique(_ items: [ProfileVideo]) -> [ProfileVideo] {
        var seen: Set<Int> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    nonisolated static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

struct ProfileVideosView: View {
    let profileID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileVideosViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                content
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .navigationTitle("Видео")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task {
            if model == nil {
                model = ProfileVideosViewModel(api: environment.api, profileID: profileID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.videos.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Видео нет", systemImage: "video", description: Text("Сервер подтвердил, что у профиля нет видео"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ForEach(model.videos) { video in
                    videoRow(video)
                }
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func videoRow(_ video: ProfileVideo) -> some View {
        let body = HStack(alignment: .top, spacing: 12) {
            PosterImage(url: video.imageURL)
                .frame(width: 120, height: 68)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title.isEmpty ? "Видео" : video.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                if !video.categoryName.isEmpty {
                    Text(video.categoryName).font(.caption).foregroundStyle(.secondary)
                }
                if video.timestamp > 0 {
                    Text(ReleaseCommentRow.relative(video.timestamp)).font(.caption2).foregroundStyle(.tertiary)
                }
                if video.favoritesCount > 0 {
                    Label("\(video.favoritesCount)", systemImage: "heart").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        if let url = video.playableURL {
            Link(destination: url) { body }
                .buttonStyle(.plain)
        } else {
            body
        }
    }

    @ViewBuilder
    private func footer(_ model: ProfileVideosViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 10) { ProgressView(); Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary) }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if let message = model.loadMoreError {
            VStack(spacing: 8) {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Повторить") { Task { await model.loadMore() } }.buttonStyle(.bordered).controlSize(.small)
            }.frame(maxWidth: .infinity).padding(.vertical, 10)
        } else if model.hasMore {
            Color.clear.frame(height: 1).onAppear { Task { await model.loadMore() } }
        }
    }
}
