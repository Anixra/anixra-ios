import SwiftUI
import Charts

// MARK: - Friends

@Observable
@MainActor
final class ProfileFriendsViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    let profileID: Int
    private(set) var friends: [ProfileFriend] = []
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
        if !refresh { friends = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileFriends(id: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = Self.unique(page.content)
            friends = unique
            nextPage = 1
            totalCount = page.totalCount
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = friends.isEmpty ? .idle : .loaded
                return
            }
            phase = friends.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
            if !friends.isEmpty { loadMoreError = descriptiveMessage(for: error) }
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
                try await api.profileFriends(id: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(friends.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            friends.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: friends.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    nonisolated static func unique(_ items: [ProfileFriend]) -> [ProfileFriend] {
        var seen: Set<Int> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    nonisolated static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

struct ProfileFriendsView: View {
    let profileID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileFriendsViewModel?
    @State private var searchQuery = ""
    @State private var searchedFriends: [ProfileFriend] = []
    @State private var isSearchingFriends = false

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                if trimmedSearch.isEmpty {
                    content
                } else if isSearchingFriends {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                } else if searchedFriends.isEmpty {
                    ContentUnavailableView(
                        "Ничего не найдено",
                        systemImage: "magnifyingglass",
                        description: Text("Среди друзей нет «\(trimmedSearch)»")
                    )
                    .frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    ForEach(searchedFriends) { friend in
                        friendRow(friend)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .navigationTitle("Друзья")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchQuery, prompt: "Поиск среди друзей")
        .task(id: trimmedSearch) {
            let query = trimmedSearch
            guard !query.isEmpty else {
                searchedFriends = []
                isSearchingFriends = false
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            isSearchingFriends = true
            defer { isSearchingFriends = false }
            if let page = try? await environment.api.searchProfileFriends(profileId: profileID, query: query, page: 0),
               !Task.isCancelled {
                searchedFriends = ProfileFriendsViewModel.unique(page.content)
            }
        }
        .task {
            if model == nil {
                model = ProfileFriendsViewModel(api: environment.api, profileID: profileID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    private func friendRow(_ friend: ProfileFriend) -> some View {
        NavigationLink(value: AppRoute.profile(friend.id)) {
            HStack(spacing: 12) {
                ProfileAvatar(url: friend.avatarURL, size: 48)
                    .overlay(alignment: .bottomTrailing) {
                        if friend.isOnline {
                            Circle().fill(.green).frame(width: 11, height: 11)
                                .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2))
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(friend.login).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if friend.isVerified {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.blue).font(.caption)
                        }
                    }
                    Text("Друзей: \(friend.friendCount)")
                        .font(.caption).foregroundStyle(.secondary)
                    if let badgeName = friend.badgeName, !badgeName.isEmpty {
                        Text(badgeName).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).font(.caption)
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.friends.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Друзей нет", systemImage: "person.2", description: Text("Сервер подтвердил, что список друзей пуст"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ForEach(model.friends) { friend in
                    friendRow(friend)
                }
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func footer(_ model: ProfileFriendsViewModel) -> some View {
        if model.isLoadingMore {
            HStack(spacing: 8) { ProgressView(); Text("Загружаем ещё…").font(.footnote).foregroundStyle(.secondary) }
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

// MARK: - Badges

@Observable
@MainActor
final class ProfileBadgesViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    private static let requestTimeout: Double = 30

    let profileID: Int
    private(set) var sections: [ProfileBadgeSection] = []
    private(set) var showcased: [ProfileBadge] = []
    private(set) var totalCount = 0
    private(set) var phase: Phase = .idle
    private(set) var extraBadges: [Int: [ProfileBadge]] = [:]
    private(set) var loadingSections: Set<Int> = []
    private(set) var sectionErrors: [Int: String] = [:]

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
        phase = .loading
        let api = self.api
        do {
            let response = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileBadgeSections(id: id)
            }
            guard self.generation == generation else { return }
            sections = response.sections
            showcased = response.showcased
            totalCount = response.totalCount
            phase = response.sections.isEmpty && response.showcased.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = sections.isEmpty ? .idle : .loaded
                return
            }
            phase = .failed(descriptiveMessage(for: error))
        }
    }

    func badges(for section: ProfileBadgeSection) -> [ProfileBadge] {
        section.content + (extraBadges[section.id] ?? [])
    }

    func canLoadMore(_ section: ProfileBadgeSection) -> Bool {
        badges(for: section).count < section.count && !loadingSections.contains(section.id)
    }

    func loadMore(for section: ProfileBadgeSection) async {
        guard canLoadMore(section) else { return }
        let loaded = badges(for: section).count
        let page = loaded / ProfileFriendsViewModel.pageSize
        loadingSections.insert(section.id)
        sectionErrors[section.id] = nil
        let api = self.api
        let id = profileID
        do {
            let result = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileBadgeSection(id: id, categoryId: section.id, page: page)
            }
            let existing = Set(badges(for: section).map(\.id))
            let fresh = result.content.filter { !existing.contains($0.id) }
            if !fresh.isEmpty {
                extraBadges[section.id, default: []].append(contentsOf: fresh)
            }
        } catch {
            if !(error is CancellationError) { sectionErrors[section.id] = descriptiveMessage(for: error) }
        }
        loadingSections.remove(section.id)
    }
}

struct ProfileBadgesView: View {
    let profileID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileBadgesViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                content
            }
            .padding(.vertical, 12)
            .padding(.bottom, 24)
        }
        .navigationTitle("Значки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task {
            if model == nil {
                model = ProfileBadgesViewModel(api: environment.api, profileID: profileID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            switch model.phase {
            case .idle, .loading:
                if model.sections.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                } else {
                    sectionsList(model)
                }
            case .failed(let message):
                ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
            case .empty:
                ContentUnavailableView("Значков нет", systemImage: "rosette", description: Text("Сервер подтвердил, что значков у профиля нет"))
                    .frame(maxWidth: .infinity, minHeight: 220)
            case .loaded:
                sectionsList(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func sectionsList(_ model: ProfileBadgesViewModel) -> some View {
        if !model.showcased.isEmpty {
            badgeSection(title: "Витрина", badges: model.showcased)
        }
        ForEach(model.sections) { section in
            VStack(alignment: .leading, spacing: 10) {
                badgeSection(title: section.title, badges: model.badges(for: section))
                if let message = model.sectionErrors[section.id] {
                    Text(message).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 16)
                }
                if model.canLoadMore(section) {
                    Button {
                        Task { await model.loadMore(for: section) }
                    } label: {
                        if model.loadingSections.contains(section.id) {
                            ProgressView()
                        } else {
                            Text("Показать ещё (\(model.badges(for: section).count) из \(section.count))")
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    private func badgeSection(title: String, badges: [ProfileBadge]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 14) {
                ForEach(badges) { badge in
                    VStack(spacing: 6) {
                        PosterImage(url: badge.artworkURL)
                            .frame(width: 72, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        Text(badge.name)
                            .font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(2).multilineTextAlignment(.center)
                        if !badge.details.isEmpty {
                            Text(badge.details)
                                .font(.caption2).foregroundStyle(.tertiary)
                                .lineLimit(3).multilineTextAlignment(.center)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(badge.name)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

// MARK: - Watch dynamics

/// Daily watch counts from `watch_dynamics` in the profile payload
/// (DOCS_API §18). Entries arrive unordered; the chart sorts by timestamp
/// and never invents days the server did not send.
struct WatchDynamicsChart: View {
    let entries: [WatchDynamicsEntry]

    private var sorted: [WatchDynamicsEntry] {
        entries.sorted { $0.timestamp < $1.timestamp }
    }

    var body: some View {
        Chart(sorted) { entry in
            BarMark(
                x: .value("День", entry.date, unit: .day),
                y: .value("Серий", entry.count)
            )
            .foregroundStyle(.indigo)
            .accessibilityLabel(Self.label(for: entry))
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .frame(height: 140)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Динамика просмотра по дням")
    }

    @MainActor
    static func label(for entry: WatchDynamicsEntry) -> String {
        "\(AnixraFormatters.mediumDate(entry.date)): \(entry.count)"
    }
}
