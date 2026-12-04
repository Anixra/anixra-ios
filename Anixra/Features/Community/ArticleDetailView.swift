import SwiftUI

@Observable
@MainActor
final class ArticleDetailViewModel {
    enum Phase: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    let articleID: Int
    private(set) var article: CommunityArticle?
    private(set) var comments: [ReleaseComment] = []
    private(set) var phase: Phase = .idle
    private(set) var isSubmitting = false
    private(set) var hasMoreComments = false
    private var nextPage = 0
    var actionError: String?

    private let api: AnixartAPIClient

    init(articleID: Int, api: AnixartAPIClient) {
        self.articleID = articleID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading && !refresh { return }
        phase = .loading
        nextPage = 0
        do {
            async let articleTask = api.article(id: articleID)
            async let commentsTask = try? api.articleComments(articleId: articleID, page: 0, sort: 1)
            let response = try await articleTask
            article = response.article
            if let page = await commentsTask {
                comments = ReleaseCommentsViewModel.unique(page.content)
                nextPage = 1
                hasMoreComments = page.content.count == 25
            }
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled { return }
            phase = .failed(descriptiveMessage(for: error))
        }
    }

    func loadMoreComments() async {
        guard hasMoreComments else { return }
        let pageNumber = nextPage
        do {
            let page = try await api.articleComments(articleId: articleID, page: pageNumber, sort: 1)
            let existing = Set(comments.map(\.id))
            let fresh = page.content.filter { !existing.contains($0.id) }
            comments.append(contentsOf: fresh)
            nextPage = pageNumber + 1
            hasMoreComments = page.content.count == 25 && !fresh.isEmpty
        } catch {
            if !(error is CancellationError) {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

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

    @discardableResult
    func submitComment(message: String, spoiler: Bool) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return false }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let response = try await api.addArticleComment(
                articleId: articleID,
                request: CommentAddRequest(parentCommentId: nil, replyToProfileId: nil, message: trimmed, spoiler: spoiler)
            )
            if let created = response.comment {
                comments.insert(created, at: 0)
                article?.commentCount += 1
            } else {
                await load(refresh: true)
            }
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }
}

struct ArticleDetailView: View {
    let articleID: Int
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ArticleDetailViewModel?
    @State private var draftMessage = ""
    @State private var draftSpoiler = false
    @State private var selectedImageIndex: Int?
    @Environment(\.openURL) private var systemOpenURL

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let article = model?.article, let model {
                    let gallery = article.previewImages.map(\.absoluteString)
                    articleHeader(article)
                    ArticleDocumentView(document: article.document) { tappedURL in
                        if let idx = gallery.firstIndex(of: tappedURL) {
                            selectedImageIndex = idx
                        } else {
                            selectedImageIndex = 0
                        }
                    }
                    .padding(.horizontal, 16)
                    actionsBar(article, model: model)
                    Divider().padding(.horizontal, 16)
                    commentsSection(model)
                } else if case .failed(let message) = model?.phase {
                    ErrorRetryView(message: message) { Task { await model?.load(refresh: true) } }
                        .frame(maxWidth: .infinity, minHeight: 320)
                } else {
                    ProgressView("Загрузка записи")
                        .frame(maxWidth: .infinity, minHeight: 320)
                }
            }
            .padding(.vertical, 12)
        }
        .safeAreaInset(edge: .bottom) {
            if environment.session.isSignedIn, let model {
                HStack(alignment: .bottom, spacing: 8) {
                    Button {
                        draftSpoiler.toggle()
                    } label: {
                        Image(systemName: draftSpoiler ? "eye.slash.fill" : "eye.slash")
                            .foregroundStyle(draftSpoiler ? Color.accentColor : .secondary)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)

                    TextField("Комментарий…", text: $draftMessage, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    Button {
                        Task {
                            if await model.submitComment(message: draftMessage, spoiler: draftSpoiler) {
                                draftMessage = ""
                                draftSpoiler = false
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : Color.accentColor)
                            .frame(width: 36, height: 36)
                    }
                    .disabled(draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSubmitting)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .navigationTitle("Запись")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .refreshable { await model?.load(refresh: true) }
        .task {
            if model == nil {
                model = ArticleDetailViewModel(articleID: articleID, api: environment.api)
                await model?.load()
            }
        }
        .alert(
            "Запись",
            isPresented: Binding(
                get: { model?.actionError != nil },
                set: { if !$0 { model?.actionError = nil } }
            )
        ) {
            Button("OK") { model?.actionError = nil }
        } message: {
            Text(model?.actionError ?? "")
        }
        .fullScreenCover(isPresented: Binding(
            get: { selectedImageIndex != nil },
            set: { if !$0 { selectedImageIndex = nil } }
        )) {
            if let article = model?.article, let index = selectedImageIndex {
                let images = article.previewImages.map(\.absoluteString)
                if !images.isEmpty {
                    MediaLightboxView(images: images, initialIndex: index)
                }
            }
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

    private func articleHeader(_ article: CommunityArticle) -> some View {
        HStack(spacing: 10) {
            if let channel = article.channel {
                NavigationLink(value: AppRoute.channel(channel.id)) {
                    HStack(spacing: 10) {
                        ProfileAvatar(url: channel.avatarURL, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(channel.title).font(.headline)
                            Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                ProfileAvatar(url: article.author?.avatarURL, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(article.author?.login ?? "Автор").font(.headline)
                    Text(AnixraFormatters.relativeDate(unixSeconds: article.creationDate))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
    }

    private func actionsBar(_ article: CommunityArticle, model: ArticleDetailViewModel) -> some View {
        HStack(spacing: 14) {
            Button {
                Task { await model.toggleVote(targetVote: 2) }
            } label: {
                Label("\(article.voteCount)", systemImage: article.vote == 2 ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(article.vote == 2 ? Color.accentColor : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .anixraCardSurface(cornerRadius: 12)
            }
            .buttonStyle(.plain)

            Label("\(article.commentCount)", systemImage: "text.bubble")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func commentsSection(_ model: ArticleDetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Комментарии")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)

            if model.comments.isEmpty {
                Text("Комментариев пока нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            } else {
                ForEach(model.comments) { comment in
                    ReleaseCommentRow(comment: comment)
                        .padding(.horizontal, 16)
                        .onAppear {
                            if comment.id == model.comments.last?.id {
                                Task { await model.loadMoreComments() }
                            }
                        }
                }
            }
        }
    }
}
