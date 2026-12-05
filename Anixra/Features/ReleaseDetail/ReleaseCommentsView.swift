import SwiftUI

enum CommentSortOption: Int, CaseIterable, Identifiable, Sendable {
    case newest = 1
    case oldest = 2
    case popular = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .newest: "Сначала новые"
        case .oldest: "Сначала старые"
        case .popular: "Популярные"
        }
    }
}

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
    private(set) var sort: CommentSortOption = .newest
    private(set) var isLoadingMore = false
    private(set) var loadMoreError: String?
    private(set) var hasMore = false
    private(set) var totalCount = 0
    private(set) var replies: [Int: [ReleaseComment]] = [:]
    private(set) var loadingReplies: Set<Int> = []
    private(set) var repliesError: [Int: String] = [:]
    private(set) var isSubmitting = false
    var actionError: String?

    private var nextPage = 0
    private var generation = 0
    private let api: any ReleaseCommentsAPI

    init(api: any ReleaseCommentsAPI, releaseID: Int) {
        self.api = api
        self.releaseID = releaseID
    }

    func setSort(_ newSort: CommentSortOption) async {
        guard sort != newSort else { return }
        sort = newSort
        await load(refresh: false)
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        generation += 1
        let generation = self.generation
        let id = releaseID
        let currentSort = sort.rawValue
        if !refresh { comments = [] }
        nextPage = 0
        hasMore = false
        isLoadingMore = false
        loadMoreError = nil
        phase = .loading
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.releaseComments(releaseId: id, page: 0, sort: currentSort)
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
        let currentSort = sort.rawValue
        isLoadingMore = true
        loadMoreError = nil
        let api = self.api
        do {
            let page = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.releaseComments(releaseId: id, page: pageNumber, sort: currentSort)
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

    func loadReplies(for comment: ReleaseComment, force: Bool = false) async {
        guard force || replies[comment.id] == nil, !loadingReplies.contains(comment.id) else { return }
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

    @discardableResult
    func submitComment(
        message: String,
        spoiler: Bool,
        replyTo parent: ReleaseComment? = nil
    ) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return false }
        isSubmitting = true
        defer { isSubmitting = false }
        let request = CommentAddRequest(
            parentCommentId: parent?.parentCommentId ?? parent?.id,
            replyToProfileId: parent?.profile?.id,
            message: trimmed,
            spoiler: spoiler
        )
        do {
            let response = try await api.addReleaseComment(releaseId: releaseID, request: request)
            if let created = response.comment {
                if let parentID = request.parentCommentId {
                    var list = replies[parentID] ?? []
                    list.append(created)
                    replies[parentID] = Self.unique(list)
                    if let idx = comments.firstIndex(where: { $0.id == parentID }) {
                        comments[idx].replyCount += 1
                    }
                } else {
                    comments.insert(created, at: 0)
                    totalCount += 1
                    phase = .loaded
                }
            } else {
                await load(refresh: true)
            }
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    @discardableResult
    func editComment(_ comment: ReleaseComment, message: String, spoiler: Bool) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return false }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            _ = try await api.editReleaseComment(
                commentId: comment.id,
                request: CommentEditRequest(message: trimmed, spoiler: spoiler)
            )
            mutateComment(id: comment.id) { item in
                item.message = trimmed
                item.isSpoiler = spoiler
                item.isEdited = true
            }
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    func deleteComment(_ comment: ReleaseComment) async {
        do {
            _ = try await api.deleteReleaseComment(commentId: comment.id)
            mutateComment(id: comment.id) { item in
                item.isDeleted = true
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func voteComment(_ comment: ReleaseComment, targetVote: Int) async {
        let nextVote = comment.vote == targetVote ? 0 : targetVote
        let previous = comment
        let delta = Self.likesDelta(from: comment.vote, to: nextVote)
        mutateComment(id: comment.id) { item in
            item.vote = nextVote
            item.likesCount = max(0, item.likesCount + delta)
            item.voteCount += (nextVote == 0 ? -1 : (previous.vote == 0 ? 1 : 0))
        }
        do {
            _ = try await api.voteReleaseComment(commentId: comment.id, vote: nextVote)
        } catch {
            mutateComment(id: comment.id) { $0 = previous }
            actionError = descriptiveMessage(for: error)
        }
    }

    @discardableResult
    func reportComment(_ comment: ReleaseComment, reason: Int, message: String) async -> Bool {
        do {
            _ = try await api.reportReleaseComment(
                ReleaseCommentReportRequest(entityId: comment.id, message: message, reason: reason)
            )
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    private func mutateComment(id: Int, _ update: (inout ReleaseComment) -> Void) {
        if let idx = comments.firstIndex(where: { $0.id == id }) {
            update(&comments[idx])
        }
        for parentID in replies.keys {
            if let idx = replies[parentID]?.firstIndex(where: { $0.id == id }) {
                var item = replies[parentID]![idx]
                update(&item)
                replies[parentID]![idx] = item
            }
        }
    }

    nonisolated static func likesDelta(from oldVote: Int, to newVote: Int) -> Int {
        let oldLiked = oldVote == 2 ? 1 : 0
        let newLiked = newVote == 2 ? 1 : 0
        return newLiked - oldLiked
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
    @State private var draftMessage = ""
    @State private var draftSpoiler = false
    @State private var replyingTo: ReleaseComment?
    @State private var editingComment: ReleaseComment?
    @State private var reportingComment: ReleaseComment?
    @State private var deletingComment: ReleaseComment?
    @State private var showsRules = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                content
            }
            .padding(.horizontal)
            .padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            composerBar
        }
        .navigationTitle(model.map { $0.totalCount > 0 ? "Комментарии · \($0.totalCount)" : "Комментарии" } ?? "Комментарии")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if let model {
                    Menu {
                        ForEach(CommentSortOption.allCases) { option in
                            Button {
                                Task { await model.setSort(option) }
                            } label: {
                                if model.sort == option {
                                    Label(option.title, systemImage: "checkmark")
                                } else {
                                    Text(option.title)
                                }
                            }
                        }
                    } label: {
                        Label(model.sort.title, systemImage: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Сортировка комментариев")
                }
            }
        }
        .task {
            if model == nil {
                model = ReleaseCommentsViewModel(api: environment.api, releaseID: releaseID)
                await model?.load()
            }
        }
        .refreshable { await model?.load(refresh: true) }
        .alert(
            "Комментарии",
            isPresented: Binding(
                get: { model?.actionError != nil },
                set: { if !$0 { model?.actionError = nil } }
            )
        ) {
            Button("OK") { model?.actionError = nil }
        } message: {
            Text(model?.actionError ?? "")
        }
        .confirmationDialog(
            "Удалить комментарий?",
            isPresented: Binding(
                get: { deletingComment != nil },
                set: { if !$0 { deletingComment = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                guard let target = deletingComment, let model else { return }
                deletingComment = nil
                Task { await model.deleteComment(target) }
            }
            Button("Отмена", role: .cancel) { deletingComment = nil }
        }
        .sheet(item: $reportingComment) { target in
            CommentReportSheet(comment: target) { reason, message in
                await model?.reportComment(target, reason: reason, message: message) ?? false
            }
        }
        .sheet(isPresented: $showsRules) {
            CommunityRulesSheet()
        }
    }

    @ViewBuilder
    private var composerBar: some View {
        if environment.session.isSignedIn, let model {
            VStack(alignment: .leading, spacing: 8) {
                if let editingComment {
                    composerBanner(
                        title: "Редактирование комментария",
                        subtitle: editingComment.message
                    ) {
                        self.editingComment = nil
                        draftMessage = ""
                        draftSpoiler = false
                    }
                } else if let replyingTo {
                    composerBanner(
                        title: "Ответ для \(replyingTo.profile?.login ?? "пользователя")",
                        subtitle: replyingTo.message
                    ) {
                        self.replyingTo = nil
                    }
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Ваш комментарий…", text: $draftMessage, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Button {
                        Task { await sendDraft(model: model) }
                    } label: {
                        if model.isSubmitting {
                            ProgressView()
                                .frame(width: 36, height: 36)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                                .foregroundStyle(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary.opacity(0.45) : Color.accentColor)
                                .frame(width: 36, height: 36)
                        }
                    }
                    .disabled(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSubmitting)
                    .accessibilityLabel("Отправить комментарий")
                }

                HStack(spacing: 8) {
                    Button {
                        withAnimation(.snappy) { draftSpoiler.toggle() }
                    } label: {
                        Label("Спойлер", systemImage: draftSpoiler ? "eye.slash.fill" : "eye.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(draftSpoiler ? .orange : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                draftSpoiler ? Color.orange.opacity(0.18) : Color(uiColor: .secondarySystemFill),
                                in: Capsule()
                            )
                            .overlay {
                                if draftSpoiler {
                                    Capsule().stroke(Color.orange.opacity(0.45), lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(draftSpoiler ? "Спойлер включён" : "Пометить как спойлер")

                    Button {
                        showsRules = true
                    } label: {
                        Label("Правила", systemImage: "doc.text")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(uiColor: .secondarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func composerBanner(title: String, subtitle: String, dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.indigo)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .anixraCardSurface(cornerRadius: 12)
    }

    private func sendDraft(model: ReleaseCommentsViewModel) async {
        let ok: Bool
        if let editingComment {
            ok = await model.editComment(editingComment, message: draftMessage, spoiler: draftSpoiler)
            if ok { self.editingComment = nil }
        } else {
            ok = await model.submitComment(message: draftMessage, spoiler: draftSpoiler, replyTo: replyingTo)
            if ok { replyingTo = nil }
        }
        if ok {
            draftMessage = ""
            draftSpoiler = false
        }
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
                    ContentUnavailableView("Комментариев нет", systemImage: "text.bubble", description: Text("Комментариев пока нет"))
                        .frame(maxWidth: .infinity, minHeight: 220)
                case .loaded:
                    EmptyView()
                }
            } else {
                let currentProfileID = environment.session.profile?.id
                ForEach(model.comments) { comment in
                    ReleaseCommentRow(
                        comment: comment,
                        model: model,
                        isOwn: currentProfileID != nil && currentProfileID == comment.profile?.id,
                        onReply: { target in
                            editingComment = nil
                            replyingTo = target
                        },
                        onEdit: { target in
                            replyingTo = nil
                            editingComment = target
                            draftMessage = target.message
                            draftSpoiler = target.isSpoiler
                        },
                        onDelete: { target in deletingComment = target },
                        onReport: { target in reportingComment = target }
                    )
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
    var isOwn: Bool = false
    var onReply: ((ReleaseComment) -> Void)? = nil
    var onEdit: ((ReleaseComment) -> Void)? = nil
    var onDelete: ((ReleaseComment) -> Void)? = nil
    var onReport: ((ReleaseComment) -> Void)? = nil
    var onVote: ((ReleaseComment, Int) -> Void)? = nil

    @State private var spoilerRevealed = false
    @State private var repliesExpanded = false

    private var displayScore: Int {
        comment.likesCount != 0 ? comment.likesCount : comment.voteCount
    }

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
                if !comment.isDeleted && (onReply != nil || onEdit != nil || onDelete != nil || onReport != nil) {
                    Menu {
                        if let onReply {
                            Button { onReply(comment) } label: {
                                Label("Ответить", systemImage: "arrowshape.turn.up.left")
                            }
                        }
                        if isOwn, let onEdit {
                            Button { onEdit(comment) } label: {
                                Label("Редактировать", systemImage: "pencil")
                            }
                        }
                        if isOwn, let onDelete {
                            Button(role: .destructive) { onDelete(comment) } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                        if !isOwn, let onReport {
                            Button(role: .destructive) { onReport(comment) } label: {
                                Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Действия с комментарием")
                }
            }
            if comment.isDeleted {
                Text("Комментарий удалён").font(.subheadline).foregroundStyle(.secondary).italic()
            } else if comment.isSpoiler && !spoilerRevealed {
                Button {
                    withAnimation(.snappy) { spoilerRevealed = true }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "eye.slash.fill")
                            .foregroundStyle(.orange)
                        Text("Спойлер · нажмите, чтобы прочитать")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Color.orange.opacity(0.28), lineWidth: 0.75)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Спойлер скрыт")
            } else {
                if comment.isSpoiler {
                    Label("Спойлер", systemImage: "eye.slash")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                Text(comment.message)
                    .font(.subheadline)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
            }
            HStack(spacing: 12) {
                if !comment.isDeleted, let onReply {
                    Button("Ответить") {
                        onReply(comment)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }

                if let episode = comment.postedAtEpisode, episode > 0 {
                    Label("серия \(episode)", systemImage: "play.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if comment.isEdited {
                    Text("изменён")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                if comment.replyCount > 0, let model {
                    Button(repliesExpanded ? "Скрыть" : "Ответы (\(comment.replyCount))") {
                        repliesExpanded.toggle()
                        if repliesExpanded { Task { await model.loadReplies(for: comment) } }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)

                if !comment.isDeleted && (model != nil || onVote != nil) {
                    HStack(spacing: 10) {
                        Button {
                            if let onVote {
                                onVote(comment, 1)
                            } else if let model {
                                Task { await model.voteComment(comment, targetVote: 1) }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(comment.vote == 1 ? .red : .secondary)
                                .frame(minWidth: 24, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Не нравится")

                        Text("\(displayScore)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(displayScore > 0 ? .green : (displayScore < 0 ? .red : .secondary))

                        Button {
                            if let onVote {
                                onVote(comment, 2)
                            } else if let model {
                                Task { await model.voteComment(comment, targetVote: 2) }
                            }
                        } label: {
                            Image(systemName: "chevron.up")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(comment.vote == 2 ? .green : .secondary)
                                .frame(minWidth: 24, minHeight: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Нравится")
                    }
                } else if displayScore != 0 {
                    Text("\(displayScore)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(displayScore > 0 ? .green : .red)
                }
            }
            if repliesExpanded, let model {
                repliesBlock(model)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .anixraCardSurface(cornerRadius: 16)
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
                    ReleaseCommentRow(
                        comment: reply,
                        model: model,
                        onReply: onReply,
                        onEdit: onEdit,
                        onDelete: onDelete,
                        onReport: onReport
                    )
                }
            }
        }
    }

    @MainActor
    static func relative(_ timestamp: Int) -> String {
        AnixraFormatters.relativeDate(unixSeconds: timestamp)
    }
}

private struct CommentReportSheet: View {
    let comment: ReleaseComment
    let submit: (Int, String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var selectedReason = 0
    @State private var details = ""
    @State private var isSending = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Причина жалобы") {
                    Picker("Причина", selection: $selectedReason) {
                        ForEach(FilterCatalog.commentReportReasons.indices, id: \.self) { index in
                            Text(FilterCatalog.commentReportReasons[index]).tag(index)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                Section("Комментарий (необязательно)") {
                    TextField("Подробности", text: $details, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle("Пожаловаться")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Отправить") {
                        isSending = true
                        Task {
                            let ok = await submit(selectedReason + 1, details.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSending = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(isSending)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Concise community rules sheet opened from the `[Правила]` button in comment composers,
/// mirroring Android's `btnRules` action.
struct CommunityRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private let rules: [(title: String, body: String, icon: String)] = [
        ("Уважение к участникам", "Запрещены оскорбления, травля, угрозы, дискриминация и провокации конфликтов.", "person.2.fill"),
        ("Прячьте спойлеры", "Любые важные повороты сюжета, концовки и события манги отмечайте кнопкой «Спойлер».", "eye.slash.fill"),
        ("Без спама и рекламы", "Не публикуйте флуд, стороннюю рекламу, реферальные ссылки и мошеннические сайты.", "nosign"),
        ("Без 18+ и шок-контента", "Запрещены материалы откровенного характера, насилие и контент, нарушающий закон.", "exclamationmark.shield.fill"),
        ("По теме обсуждения", "Старайтесь писать комментарии, относящиеся к релизу, коллекции или записи.", "text.bubble.fill"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rules, id: \.title) { rule in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: rule.icon)
                                .font(.headline)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 26)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(rule.body)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Основные правила общения")
                }

                if let url = URL(string: "https://anixart-app.com/rules/") {
                    Section {
                        Button {
                            openURL(url)
                        } label: {
                            Label("Полный текст правил на сайте", systemImage: "safari")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Правила сообщества")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Понятно") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
