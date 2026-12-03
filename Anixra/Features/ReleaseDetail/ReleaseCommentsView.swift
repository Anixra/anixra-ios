import SwiftUI

@Observable
@MainActor
final class ReleaseCommentsViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded, empty
        case failed(String)
    }

    nonisolated static let pageSize = 25
    private static let requestTimeout: Double = 30

    let releaseID: Int
    private(set) var comments: [ReleaseComment] = []
    private(set) var phase: Phase = .idle
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var totalCount = 0
    private(set) var replies: [Int: [ReleaseComment]] = [:]
    private(set) var loadingReplies: Set<Int> = []
    private(set) var repliesError: [Int: String] = [:]

    private var nextPage = 0
    private var generation = 0
    private let api: any ReleaseCommentsAPI

    init(api: any ReleaseCommentsAPI, releaseID: Int) {
        self.api = api
        self.releaseID = releaseID
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = releaseID
        if !refresh { comments = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.releaseComments(releaseId: id, page: 0)
            }
            guard self.generation == generation else { return }
            let unique = Self.unique(page.content)
            comments = unique
            nextPage = 1
            totalCount = page.totalCount
            hasMore = Self.hasMore(received: page.content.count, added: unique.count, loaded: unique.count, totalCount: totalCount)
            phase = unique.isEmpty ? .empty : .loaded
        } catch {
            guard self.generation == generation else { return }
            if error is CancellationError || Task.isCancelled {
                phase = comments.isEmpty ? .idle : .loaded
                return
            }
            phase = comments.isEmpty ? .failed(descriptiveMessage(for: error)) : .loaded
            if !comments.isEmpty { loadMoreError = descriptiveMessage(for: error) }
        }
    }

    func loadMore() async {
        guard phase == .loaded, hasMore, !isLoadingMore else { return }
        let generation = self.generation
        let pageNumber = nextPage
        let id = releaseID
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.releaseComments(releaseId: id, page: pageNumber)
            }
            guard self.generation == generation else { return }
            let existing = Set(comments.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            comments.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            if page.totalCount > 0 { totalCount = page.totalCount }
            hasMore = Self.hasMore(received: page.content.count, added: fresh.count, loaded: comments.count, totalCount: totalCount)
            isLoadingMore = false
        } catch {
            guard self.generation == generation else { return }
            isLoadingMore = false
            if error is CancellationError || Task.isCancelled { return }
            loadMoreError = descriptiveMessage(for: error)
        }
    }

    func loadReplies(for comment: ReleaseComment) async {
        guard replies[comment.id] == nil, !loadingReplies.contains(comment.id) else { return }
        loadingReplies.insert(comment.id)
        repliesError[comment.id] = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.commentReplies(commentId: comment.id, page: 0)
            }
            replies[comment.id] = Self.unique(page.content)
        } catch {
            if !(error is CancellationError) { repliesError[comment.id] = descriptiveMessage(for: error) }
        }
        loadingReplies.remove(comment.id)
    }

    nonisolated static func unique(_ items: [ReleaseComment]) -> [ReleaseComment] {
        var seen: Set<Int> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    nonisolated static func hasMore(received: Int, added: Int, loaded: Int, totalCount: Int) -> Bool {
        guard received == pageSize, added > 0 else { return false }
        if totalCount > 0 && loaded >= totalCount { return false }
        return true
    }
}

struct ReleaseCommentsView: View {
    let releaseID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ReleaseCommentsViewModel?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                content
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .navigationTitle("Комментарии")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .task {
            if model == nil {
                model = ReleaseCommentsViewModel(api: environment.api, releaseID: releaseID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
    }

    @ViewBuilder
    private var content: some View {
        if let model {
            if model.comments.isEmpty {
                switch model.phase {
                case .idle, .loading:
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                case .failed(let message):
                    ErrorRetryView(message: message) { Task { await model.load(refresh: true) } }
                case .empty:
                    ContentUnavailableView("Комментариев нет", systemImage: "text.bubble", description: Text("Сервер подтвердил, что комментариев к этому релизу нет"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                ForEach(model.comments) { comment in
                    ReleaseCommentRow(comment: comment, model: model)
                }
                footer(model)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    @ViewBuilder
    private func footer(_ model: ReleaseCommentsViewModel) -> some View {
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

struct ReleaseCommentRow: View {
    let comment: ReleaseComment
    var model: ReleaseCommentsViewModel? = nil
    @State private var spoilerRevealed = false
    @State private var repliesExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let profile = comment.profile {
                    NavigationLink(value: AppRoute.profile(profile.id)) {
                        HStack(spacing: 8) {
                            ProfileAvatar(url: profile.avatarURL, size: 28)
                            Text(profile.login).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Пользователь").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                Text(Self.relative(comment.timestamp)).font(.caption2).foregroundStyle(.tertiary)
            }
            if comment.isDeleted {
                Text("Комментарий удалён").font(.subheadline).foregroundStyle(.secondary).italic()
            } else if comment.isSpoiler && !spoilerRevealed {
                Button { spoilerRevealed = true } label: {
                    Label("Спойлер — нажмите, чтобы прочитать", systemImage: "eye.slash")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Спойлер скрыт")
            } else {
                Text(comment.message).font(.subheadline).multilineTextAlignment(.leading).textSelection(.enabled)
            }
            HStack(spacing: 14) {
                if let episode = comment.postedAtEpisode, episode > 0 {
                    Label("на момент выхода \(episode) серии", systemImage: "play.rectangle").font(.caption).foregroundStyle(.secondary)
                }
                if comment.likesCount != 0 || comment.voteCount != 0 {
                    Label("\(comment.likesCount)", systemImage: "hand.thumbsup").font(.caption).foregroundStyle(.secondary)
                }
                if comment.isEdited { Text("изменён").font(.caption).foregroundStyle(.tertiary) }
                Spacer(minLength: 0)
                if comment.replyCount > 0, let model {
                    Button(repliesExpanded ? "Скрыть ответы" : "Ответы: \(comment.replyCount)") {
                        repliesExpanded.toggle()
                        if repliesExpanded { Task { await model.loadReplies(for: comment) } }
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            if repliesExpanded, let model {
                repliesBlock(model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func repliesBlock(_ model: ReleaseCommentsViewModel) -> some View {
        if model.loadingReplies.contains(comment.id) {
            ProgressView().frame(maxWidth: .infinity)
        } else if let message = model.repliesError[comment.id] {
            Text(message).font(.caption).foregroundStyle(.secondary)
        } else if let replies = model.replies[comment.id] {
            VStack(spacing: 10) {
                ForEach(replies) { reply in
                    ReleaseCommentRow(comment: reply)
                }
            }
        }
    }

    static func relative(_ timestamp: Int) -> String {
        guard timestamp > 0 else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: Date(timeIntervalSince1970: TimeInterval(timestamp)), relativeTo: Date())
    }
}
