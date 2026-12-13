import SwiftUI
import UIKit

@Observable
@MainActor
final class ArticleDetailViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    enum CommentSort: Int, CaseIterable, Identifiable {
        case newest = 1
        case oldest = 2
        case popular = 3

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .newest: "Новые"
            case .oldest: "Старые"
            case .popular: "Популярные"
            }
        }
    }

    let articleID: Int
    private(set) var article: CommunityArticle?
    private(set) var comments: [ReleaseComment] = []
    private(set) var repliesByParent: [Int: [ReleaseComment]] = [:]
    private(set) var loadingReplies: Set<Int> = []
    private(set) var expandedReplies: Set<Int> = []
    private(set) var phase: Phase = .idle
    private(set) var isSubmitting = false
    private(set) var isLoadingComments = false
    private(set) var hasMoreComments = false
    var commentSort: CommentSort = .newest
    private var nextPage = 0
    var actionError: String?
    var actionNotice: String?

    private let api: AnixartAPIClient

    init(articleID: Int, api: AnixartAPIClient) {
        self.articleID = articleID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        if !refresh { phase = .loading }
        nextPage = 0
        do {
            async let articleTask = api.article(id: articleID)
            async let commentsTask = try? api.articleComments(articleId: articleID, page: 0, sort: commentSort.rawValue)
            let response = try await articleTask
            article = response.article
            if let page = await commentsTask {
                comments = ReleaseCommentsViewModel.unique(page.content.filter { !$0.isDeleted })
                nextPage = 1
                hasMoreComments = page.content.count >= 25
            }
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            if article == nil {
                phase = .failed(descriptiveMessage(for: error))
            } else {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func reloadComments() async {
        guard !isLoadingComments else { return }
        isLoadingComments = true
        defer { isLoadingComments = false }
        nextPage = 0
        do {
            let page = try await api.articleComments(articleId: articleID, page: 0, sort: commentSort.rawValue)
            comments = ReleaseCommentsViewModel.unique(page.content.filter { !$0.isDeleted })
            nextPage = 1
            hasMoreComments = page.content.count >= 25
        } catch {
            if !(error is CancellationError) {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func loadMoreComments() async {
        guard hasMoreComments, !isLoadingComments else { return }
        isLoadingComments = true
        defer { isLoadingComments = false }
        let pageNumber = nextPage
        do {
            let page = try await api.articleComments(articleId: articleID, page: pageNumber, sort: commentSort.rawValue)
            let existing = Set(comments.map(\.id))
            let fresh = page.content.filter { !$0.isDeleted && !existing.contains($0.id) }
            comments.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMoreComments = page.content.count >= 25 && !fresh.isEmpty
        } catch {
            if !(error is CancellationError) {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func toggleReplies(for comment: ReleaseComment) async {
        if expandedReplies.contains(comment.id) {
            expandedReplies.remove(comment.id)
            return
        }
        expandedReplies.insert(comment.id)
        if repliesByParent[comment.id] == nil {
            await loadReplies(for: comment.id)
        }
    }

    func loadReplies(for commentID: Int) async {
        guard !loadingReplies.contains(commentID) else { return }
        loadingReplies.insert(commentID)
        defer { loadingReplies.remove(commentID) }
        do {
            let page = try await api.articleCommentReplies(commentId: commentID, page: 0, sort: 2)
            repliesByParent[commentID] = ReleaseCommentsViewModel.unique(page.content.filter { !$0.isDeleted })
        } catch {
            if !(error is CancellationError) {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    // MARK: - Article Actions

    func toggleVote(targetVote: Int) async {
        guard var current = article else { return }
        let nextVote = current.vote == targetVote ? 0 : targetVote
        let previous = current
        current.vote = nextVote
        current.voteCount += ReleaseCommentsViewModel.likesDelta(from: previous.vote, to: nextVote)
        article = current
        do {
            _ = try await api.voteArticle(id: articleID, vote: nextVote)
        } catch {
            article = previous
            actionError = descriptiveMessage(for: error)
        }
    }

    func togglePin() async {
        guard var current = article else { return }
        let nextPinned = !current.isPinned
        current.isPinned = nextPinned
        article = current
        do {
            _ = try await api.pinArticle(articleId: articleID, isPinned: nextPinned)
            actionNotice = nextPinned ? "Запись закреплена" : "Запись откреплена"
        } catch {
            current.isPinned = !nextPinned
            article = current
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleMute() async {
        guard var current = article else { return }
        let nextMuted = !current.isMuted
        current.isMuted = nextMuted
        article = current
        do {
            if nextMuted {
                _ = try await api.muteArticle(articleId: articleID)
                actionNotice = "Запись скрыта из вашей ленты"
            } else {
                _ = try await api.unmuteArticle(articleId: articleID)
                actionNotice = "Скрытие записи отменено"
            }
        } catch {
            current.isMuted = !nextMuted
            article = current
            actionError = descriptiveMessage(for: error)
        }
    }

    func deleteArticle() async -> Bool {
        do {
            let result = try await api.deleteArticle(articleId: articleID)
            if result.code == 0 {
                return true
            }
            actionError = "Не удалось удалить запись (код \(result.code))"
            return false
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    // MARK: - Comment Actions

    @discardableResult
    func submitComment(message: String, spoiler: Bool, replyTo: ReleaseComment?) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return false }
        isSubmitting = true
        defer { isSubmitting = false }
        let parentID = replyTo?.parentCommentId ?? replyTo?.id
        let replyToProfileID = replyTo?.profile?.id
        do {
            let response = try await api.addArticleComment(
                articleId: articleID,
                request: CommentAddRequest(
                    parentCommentId: parentID,
                    replyToProfileId: replyToProfileID,
                    message: trimmed,
                    spoiler: spoiler
                )
            )
            if let created = response.comment {
                AnixraHaptics.success()
                if let parentID {
                    var list = repliesByParent[parentID] ?? []
                    list.append(created)
                    repliesByParent[parentID] = list
                    expandedReplies.insert(parentID)
                    if let idx = comments.firstIndex(where: { $0.id == parentID }) {
                        comments[idx].replyCount += 1
                    }
                } else {
                    comments.insert(created, at: 0)
                }
                article?.commentCount += 1
            } else {
                await reloadComments()
            }
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    func editComment(id: Int, parentID: Int?, message: String, spoiler: Bool) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            let result = try await api.editArticleComment(
                commentId: id,
                request: CommentEditRequest(message: trimmed, spoiler: spoiler)
            )
            guard result.code == 0 else {
                actionError = "Не удалось изменить комментарий (код \(result.code))"
                return false
            }
            mutateComment(id: id, parentID: parentID) { item in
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

    func deleteComment(id: Int, parentID: Int?) async {
        do {
            let result = try await api.deleteArticleComment(commentId: id)
            guard result.code == 0 else {
                actionError = "Не удалось удалить комментарий (код \(result.code))"
                return
            }
            if let parentID {
                repliesByParent[parentID]?.removeAll { $0.id == id }
                if let idx = comments.firstIndex(where: { $0.id == parentID }) {
                    comments[idx].replyCount = max(0, comments[idx].replyCount - 1)
                }
            } else {
                comments.removeAll { $0.id == id }
                repliesByParent.removeValue(forKey: id)
            }
            if let current = article {
                article?.commentCount = max(0, current.commentCount - 1)
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleCommentVote(comment: ReleaseComment, parentID: Int?, targetVote: Int) async {
        let nextVote = comment.vote == targetVote ? 0 : targetVote
        if nextVote == 2 {
            AnixraHaptics.voteUp()
        } else if nextVote == 1 {
            AnixraHaptics.voteDown()
        } else {
            AnixraHaptics.voteClear()
        }
        let delta = ReleaseCommentsViewModel.likesDelta(from: comment.vote, to: nextVote)
        mutateComment(id: comment.id, parentID: parentID) { item in
            item.vote = nextVote
            item.likesCount += delta
            item.voteCount += delta
        }
        do {
            _ = try await api.voteArticleComment(commentId: comment.id, vote: nextVote)
        } catch {
            mutateComment(id: comment.id, parentID: parentID) { item in
                item.vote = comment.vote
                item.likesCount = comment.likesCount
                item.voteCount = comment.voteCount
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func blockUserInChannel(profileId: Int) async {
        guard let channelID = article?.channel?.id else { return }
        do {
            let result = try await api.manageChannelBlock(
                channelId: channelID,
                request: ChannelBlockManageRequest(
                    targetProfileId: profileId,
                    isBlocked: true,
                    reason: nil,
                    expireDate: nil,
                    isReasonShowingEnabled: false,
                    isPermBlocked: true
                )
            )
            if result.code == 0 {
                actionNotice = "Пользователь заблокирован в канале"
            } else {
                actionError = "Не удалось заблокировать пользователя (код \(result.code))"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    private func mutateComment(id: Int, parentID: Int?, transform: (inout ReleaseComment) -> Void) {
        if let parentID, var replies = repliesByParent[parentID],
           let idx = replies.firstIndex(where: { $0.id == id }) {
            transform(&replies[idx])
            repliesByParent[parentID] = replies
        } else if let idx = comments.firstIndex(where: { $0.id == id }) {
            transform(&comments[idx])
        }
    }
}

// MARK: - Article Detail Screen

struct ArticleDetailView: View {
    let articleID: Int
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var model: ArticleDetailViewModel?
    @State private var draftMessage = ""
    @State private var draftSpoiler = false
    @State private var replyTarget: ReleaseComment?
    @State private var selectedImageIndex: Int?
    @State private var lightboxImages: [String] = []

    @State private var showsRules = false
    @State private var showsVotesSheet = false
    @State private var showsRepostsSheet = false
    @State private var showsRepostComposer = false
    @State private var showsEditSheet = false
    @State private var showsDeleteConfirm = false
    @State private var reportTarget: EntityReportSheet.Target?
    @State private var commentVotesID: Int?
    @State private var editingComment: (comment: ReleaseComment, parentID: Int?)?
    @State private var repostEditorArticle: CommunityArticle?
    @State private var repostEditorChannel: FeedChannel?

    private var myProfileID: Int? { environment.session.profile?.id }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let article = model?.article, let model {
                    let gallery = buildGallery(for: article)
                    articleHeader(article)

                    ArticleDocumentView(document: article.document) { tappedURL in
                        lightboxImages = gallery
                        selectedImageIndex = gallery.firstIndex(of: tappedURL) ?? 0
                    }
                    .padding(.horizontal, 16)

                    if let repost = article.repostArticle {
                        repostCard(repost, gallery: gallery)
                            .padding(.horizontal, 16)
                    }

                    if article.isSigned, let author = article.author {
                        NavigationLink(value: AppRoute.profile(author.id)) {
                            HStack(spacing: 5) {
                                Text("Автор:")
                                    .foregroundStyle(.secondary)
                                Text(author.login)
                                    .fontWeight(.semibold)
                            }
                            .font(.footnote)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 16)
                    }

                    actionsBar(article, model: model)
                    Divider().padding(.horizontal, 16)
                    commentsSection(article: article, model: model)
                } else if case .failed(let message) = model?.phase {
                    ErrorRetryView(message: message) { Task { await model?.load(refresh: true) } }
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    ProgressView("Загрузка записи")
                        .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            if let article = model?.article, let model {
                composerBar(article: article, model: model)
            }
        }
        .navigationTitle("Запись")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            if let article = model?.article, let model {
                ToolbarItem(placement: .topBarTrailing) {
                    articleMoreMenu(article, model: model)
                }
            }
        }
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil {
                model = ArticleDetailViewModel(articleID: articleID, api: environment.api)
                await model?.load()
            }
        }
        .confirmationDialog("Удалить запись?", isPresented: $showsDeleteConfirm, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                Task {
                    if await model?.deleteArticle() == true {
                        dismiss()
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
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
        .fullScreenCover(isPresented: Binding(
            get: { selectedImageIndex != nil },
            set: { if !$0 { selectedImageIndex = nil } }
        )) {
            if let index = selectedImageIndex, !lightboxImages.isEmpty {
                MediaLightboxView(images: lightboxImages, initialIndex: index)
            }
        }
        .sheet(isPresented: $showsRules) {
            CommunityRulesSheet()
        }
        .sheet(isPresented: $showsVotesSheet) {
            ArticleVotesSheet(target: .article(articleID))
                .environment(environment)
        }
        .sheet(isPresented: $showsRepostsSheet) {
            ArticleRepostsSheet(articleID: articleID)
                .environment(environment)
        }
        .sheet(isPresented: $showsRepostComposer) {
            if let article = model?.article {
                ArticleRepostComposerSheet(
                    article: article,
                    onInstantReposted: {
                        Task { await model?.load(refresh: true) }
                    },
                    onOpenWithComment: { channel in
                        repostEditorChannel = channel
                        repostEditorArticle = article
                    }
                )
                .environment(environment)
            }
        }
        .sheet(item: $repostEditorArticle) { target in
            ArticleEditorSheet(mode: .repost(article: target, channel: repostEditorChannel)) { _ in
                Task { await model?.load(refresh: true) }
            }
            .environment(environment)
        }
        .sheet(isPresented: $showsEditSheet) {
            if let article = model?.article {
                ArticleEditorSheet(mode: .edit(article: article)) { _ in
                    Task { await model?.load(refresh: true) }
                }
                .environment(environment)
            }
        }
        .sheet(item: $reportTarget) { target in
            EntityReportSheet(target: target)
                .environment(environment)
        }
        .sheet(isPresented: Binding(
            get: { commentVotesID != nil },
            set: { if !$0 { commentVotesID = nil } }
        )) {
            if let id = commentVotesID {
                ArticleVotesSheet(target: .articleComment(id))
                    .environment(environment)
            }
        }
        .sheet(isPresented: Binding(
            get: { editingComment != nil },
            set: { if !$0 { editingComment = nil } }
        )) {
            if let editing = editingComment, let model {
                ArticleCommentEditSheet(comment: editing.comment) { newText, newSpoiler in
                    let ok = await model.editComment(
                        id: editing.comment.id,
                        parentID: editing.parentID,
                        message: newText,
                        spoiler: newSpoiler
                    )
                    if ok { editingComment = nil }
                    return ok
                }
            }
        }
    }

    private func buildGallery(for article: CommunityArticle) -> [String] {
        var urls = article.previewImages.map(\.absoluteString)
        if let repost = article.repostArticle {
            urls.append(contentsOf: repost.previewImages.map(\.absoluteString))
        }
        return urls
    }

    private func articleMoreMenu(_ article: CommunityArticle, model: ArticleDetailViewModel) -> some View {
        let shareURL = URL(string: "https://anixart.tv/article/\(article.id)")
        return Menu {
            if environment.session.isSignedIn, article.channel?.isAdministratorOrHigher == true {
                Button {
                    Task { await model.togglePin() }
                } label: {
                    Label(article.isPinned ? "Открепить" : "Закрепить", systemImage: article.isPinned ? "pin.slash" : "pin")
                }
            }

            Button { showsVotesSheet = true } label: {
                Label("Оценили", systemImage: "hand.thumbsup")
            }
            Button { showsRepostsSheet = true } label: {
                Label("Репостнули", systemImage: "arrow.2.squarepath")
            }

            if environment.session.isSignedIn, article.channel?.isAdministratorOrHigher == true {
                Divider()
                Button { showsEditSheet = true } label: {
                    Label("Редактировать", systemImage: "pencil")
                }
                Button(role: .destructive) { showsDeleteConfirm = true } label: {
                    Label("Удалить", systemImage: "trash")
                }
            }

            Divider()

            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = shareURL.absoluteString
                    model.actionNotice = "Ссылка скопирована"
                } label: {
                    Label("Скопировать ссылку", systemImage: "link")
                }
            }

            if environment.session.isSignedIn, article.channel?.isCreator != true {
                Button {
                    Task { await model.toggleMute() }
                } label: {
                    Label(article.isMuted ? "Отменить скрытие" : "Скрыть запись", systemImage: article.isMuted ? "eye" : "eye.slash")
                }
                Divider()
                Button(role: .destructive) {
                    reportTarget = .article(article.id)
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Действия с записью")
    }

    private func articleHeader(_ article: CommunityArticle) -> some View {
        HStack(spacing: 10) {
            if let channel = article.channel {
                let destination: AppRoute = (channel.isBlog && channel.blogProfileId != nil)
                    ? .profile(channel.blogProfileId)
                    : .channel(channel.id)
                NavigationLink(value: destination) {
                    HStack(spacing: 10) {
                        ProfileAvatar(url: channel.avatarURL, animationURL: channel.avatarAnimationURL, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(channel.title.isEmpty ? (article.author?.login ?? "Канал") : channel.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                if channel.isVerified {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.accentColor)
                                }
                                if let badgeURL = channel.badgeImageURL ?? article.author?.badgeImageURL {
                                    PosterImage(url: badgeURL)
                                        .frame(width: 18, height: 18)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                }
                            }
                            HStack(spacing: 6) {
                                Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if article.isPinned {
                                    Label("Закреплено", systemImage: "pin.fill")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            } else if let author = article.author {
                NavigationLink(value: AppRoute.profile(author.id)) {
                    HStack(spacing: 10) {
                        ProfileAvatar(url: author.avatarURL, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(author.login).font(.headline)
                            Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private func repostCard(_ repost: CommunityArticle, gallery: [String]) -> some View {
        NavigationLink(value: AppRoute.article(repost.id)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.2.squarepath")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    ProfileAvatar(
                        url: repost.channel?.avatarURL ?? repost.author?.avatarURL,
                        animationURL: repost.channel?.avatarAnimationURL ?? repost.author?.avatarAnimationURL,
                        size: 24
                    )
                    Text(repost.channel?.title.isEmpty == false ? repost.channel!.title : (repost.author?.login ?? "Репост"))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Text(AnixraFormatters.relativeDate(unixSeconds: repost.creationDate))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ArticleDocumentView(document: repost.document) { tappedURL in
                    lightboxImages = gallery
                    selectedImageIndex = gallery.firstIndex(of: tappedURL) ?? 0
                }
            }
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color(uiColor: .separator).opacity(0.35), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }

    private func actionsBar(_ article: CommunityArticle, model: ArticleDetailViewModel) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.right")
                    .font(.subheadline)
                Text("\(article.commentCount)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())

            Button {
                if environment.session.isSignedIn {
                    showsRepostComposer = true
                } else {
                    showsRepostsSheet = true
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.subheadline)
                    Text("\(article.repostCount)")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Репостнуть")

            Spacer()

            HStack(spacing: 12) {
                Button {
                    if article.vote == 1 { AnixraHaptics.voteClear() } else { AnixraHaptics.voteDown() }
                    Task { await model.toggleVote(targetVote: 1) }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 1 ? .red : .secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!environment.session.isSignedIn)

                Button {
                    showsVotesSheet = true
                } label: {
                    Text("\(article.voteCount)")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(article.voteCount > 0 ? .green : (article.voteCount < 0 ? .red : .secondary))
                        .contentTransition(.numericText())
                }
                .buttonStyle(.plain)

                Button {
                    if article.vote == 2 { AnixraHaptics.voteClear() } else { AnixraHaptics.voteUp() }
                    Task { await model.toggleVote(targetVote: 2) }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(article.vote == 2 ? .green : .secondary)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!environment.session.isSignedIn)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func commentsSection(article: CommunityArticle, model: ArticleDetailViewModel) -> some View {
        let isChannelAdmin = article.channel?.isAdministratorOrHigher == true
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Комментарии (\(article.commentCount))")
                    .font(.title3.weight(.bold))
                Spacer()
                Menu {
                    ForEach(ArticleDetailViewModel.CommentSort.allCases) { option in
                        Button {
                            model.commentSort = option
                            Task { await model.reloadComments() }
                        } label: {
                            if model.commentSort == option {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(model.commentSort.title)
                            .font(.subheadline.weight(.medium))
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                }
            }
            .padding(.horizontal, 16)

            if model.isLoadingComments && model.comments.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if model.comments.isEmpty {
                Text("Комментариев пока нет. Станьте первым!")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            } else {
                ForEach(model.comments) { comment in
                    VStack(alignment: .leading, spacing: 8) {
                        ArticleCommentCard(
                            comment: comment,
                            isOwn: comment.profile?.id == myProfileID,
                            isChannelAdmin: isChannelAdmin,
                            isSignedIn: environment.session.isSignedIn,
                            onReply: { replyTarget = comment },
                            onVote: { vote in
                                Task { await model.toggleCommentVote(comment: comment, parentID: nil, targetVote: vote) }
                            },
                            onShowVotes: { commentVotesID = comment.id },
                            onEdit: { editingComment = (comment, nil) },
                            onDelete: { Task { await model.deleteComment(id: comment.id, parentID: nil) } },
                            onBlockAuthor: {
                                if let pid = comment.profile?.id {
                                    Task { await model.blockUserInChannel(profileId: pid) }
                                }
                            },
                            onReport: { reportTarget = .articleComment(comment.id) }
                        )

                        if comment.replyCount > 0 {
                            let isExpanded = model.expandedReplies.contains(comment.id)
                            Button {
                                Task { await model.toggleReplies(for: comment) }
                            } label: {
                                HStack(spacing: 6) {
                                    if model.loadingReplies.contains(comment.id) {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: isExpanded ? "chevron.up" : "arrow.turn.down.right")
                                            .font(.caption2.weight(.semibold))
                                    }
                                    Text(isExpanded ? "Скрыть ответы" : "Показать ответы (\(comment.replyCount))")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(Color.accentColor)
                                .padding(.leading, 42)
                            }
                            .buttonStyle(.plain)

                            if isExpanded, let replies = model.repliesByParent[comment.id] {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(replies) { reply in
                                        ArticleCommentCard(
                                            comment: reply,
                                            isOwn: reply.profile?.id == myProfileID,
                                            isChannelAdmin: isChannelAdmin,
                                            isSignedIn: environment.session.isSignedIn,
                                            isReplyIndent: true,
                                            onReply: { replyTarget = reply },
                                            onVote: { vote in
                                                Task { await model.toggleCommentVote(comment: reply, parentID: comment.id, targetVote: vote) }
                                            },
                                            onShowVotes: { commentVotesID = reply.id },
                                            onEdit: { editingComment = (reply, comment.id) },
                                            onDelete: { Task { await model.deleteComment(id: reply.id, parentID: comment.id) } },
                                            onBlockAuthor: {
                                                if let pid = reply.profile?.id {
                                                    Task { await model.blockUserInChannel(profileId: pid) }
                                                }
                                            },
                                            onReport: { reportTarget = .articleComment(reply.id) }
                                        )
                                    }
                                }
                                .padding(.leading, 26)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .onAppear {
                        if comment.id == model.comments.last?.id {
                            Task { await model.loadMoreComments() }
                        }
                    }
                }

                if model.isLoadingComments {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private func composerBar(article: CommunityArticle, model: ArticleDetailViewModel) -> some View {
        if article.channel?.isCommentingEnabled == false {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.exclamationmark.bubble.right")
                    .foregroundStyle(.secondary)
                Text("Комментарии к этой записи отключены автором канала")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.bar)
        } else if environment.session.isSignedIn {
            VStack(spacing: 6) {
                if let target = replyTarget {
                    HStack(spacing: 6) {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.accentColor)
                        Text("Ответ \(target.profile?.login ?? "пользователю")")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            replyTarget = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                }

                HStack(spacing: 8) {
                    Button {
                        withAnimation(.snappy) { draftSpoiler.toggle() }
                    } label: {
                        Label("Спойлер", systemImage: draftSpoiler ? "eye.slash.fill" : "eye.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(draftSpoiler ? .white : .orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(draftSpoiler ? Color.orange : Color.orange.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        showsRules = true
                    } label: {
                        Label("Правила", systemImage: "doc.text")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
                .padding(.horizontal, 12)

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("Написать комментарий…", text: $draftMessage, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                        )

                    Button {
                        let target = replyTarget
                        Task {
                            if await model.submitComment(message: draftMessage, spoiler: draftSpoiler, replyTo: target) {
                                draftMessage = ""
                                draftSpoiler = false
                                replyTarget = nil
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(
                                draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? Color.secondary : Color.accentColor
                            )
                            .frame(width: 36, height: 36)
                    }
                    .disabled(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSubmitting)
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}

// MARK: - Article Comment Card

private struct ArticleCommentCard: View {
    let comment: ReleaseComment
    let isOwn: Bool
    let isChannelAdmin: Bool
    let isSignedIn: Bool
    var isReplyIndent: Bool = false
    let onReply: () -> Void
    let onVote: (Int) -> Void
    let onShowVotes: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onBlockAuthor: () -> Void
    let onReport: () -> Void

    @State private var isRevealed = false

    private var score: Int {
        comment.likesCount != 0 ? comment.likesCount : comment.voteCount
    }

    private var isCollapsedByDefault: Bool {
        comment.isSpoiler || score <= -5
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let profile = comment.profile {
                    NavigationLink(value: AppRoute.profile(profile.id)) {
                        HStack(spacing: 8) {
                            ProfileAvatar(url: profile.avatarURL, size: isReplyIndent ? 26 : 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(profile.login)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                HStack(spacing: 5) {
                                    Text(AnixraFormatters.relativeDate(unixSeconds: comment.timestamp))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if comment.isEdited {
                                        Text("(изм.)")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                Menu {
                    if isSignedIn {
                        Button { onReply() } label: {
                            Label("Ответить", systemImage: "arrowshape.turn.up.left")
                        }
                    }
                    Button { onShowVotes() } label: {
                        Label("Оценили", systemImage: "hand.thumbsup")
                    }
                    Button {
                        UIPasteboard.general.string = comment.message
                    } label: {
                        Label("Скопировать текст", systemImage: "doc.on.doc")
                    }
                    if isSignedIn && isOwn {
                        Divider()
                        Button { onEdit() } label: {
                            Label("Редактировать", systemImage: "pencil")
                        }
                    }
                    if isSignedIn && (isOwn || isChannelAdmin) {
                        Button(role: .destructive) { onDelete() } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }
                    if isSignedIn && isChannelAdmin && !isOwn {
                        Button(role: .destructive) { onBlockAuthor() } label: {
                            Label("Заблокировать в канале", systemImage: "hand.raised")
                        }
                    }
                    if isSignedIn && !isOwn {
                        Divider()
                        Button(role: .destructive) { onReport() } label: {
                            Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
            }

            if isCollapsedByDefault && !isRevealed {
                Button {
                    withAnimation(.snappy) { isRevealed = true }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: comment.isSpoiler ? "eye.slash.fill" : "exclamationmark.circle")
                            .foregroundStyle(comment.isSpoiler ? .orange : .secondary)
                        Text(comment.isSpoiler ? "Спойлер · нажмите, чтобы показать" : "Комментарий скрыт из-за низкого рейтинга")
                            .font(.caption)
                            .foregroundStyle(comment.isSpoiler ? .orange : .secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Text(comment.message)
                    .font(.subheadline)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 14) {
                if isSignedIn {
                    Button {
                        onReply()
                    } label: {
                        Text("Ответить")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                HStack(spacing: 10) {
                    Button { onVote(1) } label: {
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(comment.vote == 1 ? .red : .secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isSignedIn)

                    Button { onShowVotes() } label: {
                        Text("\(score)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(score > 0 ? .green : (score < 0 ? .red : .secondary))
                    }
                    .buttonStyle(.plain)

                    Button { onVote(2) } label: {
                        Image(systemName: "chevron.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(comment.vote == 2 ? .green : .secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isSignedIn)
                }
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Comment Edit Sheet

private struct ArticleCommentEditSheet: View {
    let comment: ReleaseComment
    let onSave: (String, Bool) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var message: String
    @State private var isSpoiler: Bool
    @State private var isSaving = false

    init(comment: ReleaseComment, onSave: @escaping (String, Bool) async -> Bool) {
        self.comment = comment
        self.onSave = onSave
        _message = State(initialValue: comment.message)
        _isSpoiler = State(initialValue: comment.isSpoiler)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Комментарий") {
                    TextField("Текст комментария", text: $message, axis: .vertical)
                        .lineLimit(3...8)
                    Toggle("Содержит спойлер", isOn: $isSpoiler)
                }
            }
            .navigationTitle("Редактировать")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        Task {
                            isSaving = true
                            let ok = await onSave(message, isSpoiler)
                            isSaving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Article & Comment Votes Sheet

struct ArticleVotesSheet: View {
    enum Target {
        case article(Int)
        case articleComment(Int)
    }

    enum Filter: Int, CaseIterable, Identifiable {
        case all = 0
        case up = 2
        case down = 1

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .all: "Все"
            case .up: "Нравится"
            case .down: "Не нравится"
            }
        }
    }

    let target: Target
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var filter: Filter = .all
    @State private var profiles: [ProfileSnippet] = []
    @State private var isLoading = false
    @State private var nextPage = 0
    @State private var hasMore = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading && profiles.isEmpty {
                    ProgressView("Загрузка…")
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .listRowBackground(Color.clear)
                } else if profiles.isEmpty {
                    ContentUnavailableView("Оценок пока нет", systemImage: "hand.thumbsup")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(profiles) { profile in
                        Button {
                            dismiss()
                            environment.router.pushAfterDismiss(.profile(profile.id))
                        } label: {
                            HStack(spacing: 12) {
                                ProfileAvatar(url: profile.avatarURL, size: 38)
                                Text(profile.login)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                        }
                        .onAppear {
                            if profile.id == profiles.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .safeAreaInset(edge: .top) {
                Picker("Оценки", selection: $filter) {
                    ForEach(Filter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.bar)
                .onChange(of: filter) { _, _ in
                    Task { await load() }
                }
            }
            .navigationTitle("Оценили")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        nextPage = 0
        do {
            let page = try await fetch(page: 0)
            profiles = page.content
            nextPage = 1
            hasMore = !page.content.isEmpty
        } catch {
            profiles = []
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        do {
            let page = try await fetch(page: nextPage)
            let existing = Set(profiles.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            profiles.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty
        } catch {}
    }

    private func fetch(page: Int) async throws -> Page<ProfileSnippet> {
        switch target {
        case .article(let id):
            try await environment.api.articleVotes(articleId: id, page: page, sort: filter.rawValue)
        case .articleComment(let id):
            try await environment.api.articleCommentVotes(commentId: id, page: page, sort: filter.rawValue)
        }
    }
}

// MARK: - Article Reposts List Sheet

struct ArticleRepostsSheet: View {
    let articleID: Int
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var reposts: [CommunityArticle] = []
    @State private var isLoading = false
    @State private var nextPage = 0
    @State private var hasMore = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading && reposts.isEmpty {
                    ProgressView("Загрузка репостов…")
                        .frame(maxWidth: .infinity, minHeight: 120)
                        .listRowBackground(Color.clear)
                } else if reposts.isEmpty {
                    ContentUnavailableView("Репостов пока нет", systemImage: "arrow.2.squarepath")
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(reposts) { item in
                        Button {
                            dismiss()
                            environment.router.pushAfterDismiss(.article(item.id))
                        } label: {
                            HStack(spacing: 12) {
                                ProfileAvatar(url: item.channel?.avatarURL ?? item.author?.avatarURL, size: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.channel?.title.isEmpty == false ? item.channel!.title : (item.author?.login ?? "Блог"))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(item.text.isEmpty ? "Репост без комментария" : item.text)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                Spacer()
                                Text(AnixraFormatters.relativeDate(unixSeconds: item.creationDate))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .onAppear {
                            if item.id == reposts.last?.id {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Репостнули")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await environment.api.articleReposts(articleId: articleID, page: 0, sort: 1)
            reposts = page.content.filter { !$0.isDeleted }
            nextPage = 1
            hasMore = !page.content.isEmpty
        } catch {
            reposts = []
        }
    }

    private func loadMore() async {
        guard hasMore, !isLoading else { return }
        do {
            let page = try await environment.api.articleReposts(articleId: articleID, page: nextPage, sort: 1)
            let existing = Set(reposts.map(\.id))
            let fresh = page.content.filter { !$0.isDeleted && !existing.contains($0.id) }
            reposts.append(contentsOf: fresh)
            nextPage += 1
            hasMore = !fresh.isEmpty
        } catch {}
    }
}

// MARK: - Repost Composer Sheet (Instant Repost or With Comment)

struct ArticleRepostComposerSheet: View {
    let article: CommunityArticle
    let onInstantReposted: () -> Void
    let onOpenWithComment: (FeedChannel) -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    @State private var channels: [FeedChannel] = []
    @State private var selectedChannelID: Int?
    @State private var isLoading = false
    @State private var isReposting = false
    @State private var errorMessage: String?
    @State private var showsReputationUpgrade = false

    private var selectedChannel: FeedChannel? {
        channels.first(where: { $0.id == selectedChannelID })
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if isLoading {
                    ProgressView("Загрузка ваших каналов…")
                        .frame(maxWidth: .infinity, minHeight: 160)
                } else if channels.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.largeTitle)
                            .foregroundStyle(Color.accentColor)
                        Text("Нужен личный блог или канал")
                            .font(.headline)
                        Text("Чтобы делиться записями у себя, улучшите профиль или создайте канал.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Узнать подробнее") {
                            showsReputationUpgrade = true
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(20)
                } else {
                    List {
                        Section("Куда репостнуть") {
                            ForEach(channels) { channel in
                                Button {
                                    selectedChannelID = channel.id
                                } label: {
                                    HStack(spacing: 12) {
                                        ProfileAvatar(url: channel.avatarURL, size: 38)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(channel.isBlog ? "\(channel.title) (Мой блог)" : channel.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text(channel.roleTitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if selectedChannelID == channel.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                }
                            }
                        }

                        if let errorMessage {
                            Section {
                                Text(errorMessage).font(.footnote).foregroundStyle(.red)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)

                    VStack(spacing: 10) {
                        Button {
                            Task { await performInstantRepost() }
                        } label: {
                            HStack(spacing: 8) {
                                if isReposting { ProgressView().controlSize(.small) }
                                Text(isReposting ? "Отправка…" : "Репостнуть сразу")
                                    .font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())
                        .disabled(selectedChannel == nil || isReposting)

                        Button {
                            if let channel = selectedChannel {
                                dismiss()
                                onOpenWithComment(channel)
                            }
                        } label: {
                            Text("Добавить комментарий")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                        .disabled(selectedChannel == nil || isReposting)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            }
            .navigationTitle("Репост")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
            }
            .sheet(isPresented: $showsReputationUpgrade) {
                ReputationUpgradeSheet(currentLevel: 1, requiredLevel: 2, allowUpgrade: true) { channel in
                    channels.insert(channel, at: 0)
                    selectedChannelID = channel.id
                }
                .environment(environment)
            }
            .task { await loadChannels() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func loadChannels() async {
        isLoading = true
        defer { isLoading = false }
        if let response = try? await environment.api.editorAvailableChannels() {
            channels = response.channels
            selectedChannelID = channels.first?.id
        }
    }

    private func performInstantRepost() async {
        guard let channelID = selectedChannelID, !isReposting else { return }
        isReposting = true
        errorMessage = nil
        defer { isReposting = false }

        let effectiveID = (article.document.blocks.isEmpty && article.repostArticle != nil)
            ? article.repostArticle!.id
            : article.id
        let request = ArticleCreateEditRequest(
            repostArticleId: effectiveID,
            payload: ArticlePayloadDTO(blocks: []),
            isSigned: false
        )
        do {
            let response = try await environment.api.createArticle(channelId: channelID, request: request)
            if response.code == 0 {
                onInstantReposted()
                dismiss()
            } else if response.code == 13 {
                showsReputationUpgrade = true
            } else {
                errorMessage = response.errorMessage ?? "Не удалось сделать репост."
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
