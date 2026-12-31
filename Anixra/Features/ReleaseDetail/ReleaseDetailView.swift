import SwiftUI
import UIKit

@Observable
@MainActor
final class ReleaseDetailViewModel {
    private(set) var releaseID: Int
    private(set) var release: AnimeRelease?
    private(set) var videosResponse: ReleaseVideosResponse?
    private(set) var streamingPlatforms: [ReleaseStreamingPlatform] = []
    private(set) var franchiseReleases: [AnimeRelease] = []
    private(set) var releaseCollections: [ProfileCollection] = []
    private(set) var releaseCollectionsTotal = 0
    private(set) var isLoading = false
    private(set) var isVoting = false
    private(set) var isTogglingFavorite = false
    private(set) var isSubmittingComment = false
    private(set) var isRollingRandom = false
    var errorMessage: String?
    var actionError: String?
    private let api: AnixartAPIClient
    private weak var library: LocalLibraryStore?

    init(releaseID: Int, api: AnixartAPIClient, library: LocalLibraryStore? = nil) {
        self.releaseID = releaseID
        self.api = api
        self.library = library
    }

    func load(id: Int? = nil) async {
        if let id { releaseID = id }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let targetID = releaseID
        do {
            async let detailTask = api.release(id: targetID)
            async let videosTask = try? api.releaseVideos(releaseId: targetID)
            async let platformsTask = try? api.releaseStreamingPlatforms(releaseId: targetID)
            async let collectionsTask = try? api.releaseCollections(releaseId: targetID, page: 0)

            let loadedRelease = try await detailTask
            release = loadedRelease
            library?.syncRemoteHistory([loadedRelease])
            let loadedVideos = await videosTask
            videosResponse = loadedVideos

            var mergedPlatforms = (await platformsTask)?.content ?? []
            for p in loadedVideos?.streamingPlatforms ?? []
            where !mergedPlatforms.contains(where: { $0.url == p.url || ($0.id > 0 && $0.id == p.id) }) {
                mergedPlatforms.append(p)
            }
            streamingPlatforms = mergedPlatforms

            if let page = await collectionsTask {
                releaseCollections = page.content
                releaseCollectionsTotal = max(loadedRelease.collectionCount, page.totalCount > 0 ? page.totalCount : page.content.count)
            } else {
                releaseCollections = []
                releaseCollectionsTotal = loadedRelease.collectionCount
            }

            // Load full franchise timeline via `GET related/{related.id}/0` when present
            if let relatedID = loadedRelease.related?.id, relatedID > 1 {
                if let franchisePage = try? await api.related(id: relatedID, page: 0), !franchisePage.content.isEmpty {
                    franchiseReleases = franchisePage.content
                } else {
                    franchiseReleases = loadedRelease.relatedReleases
                }
            } else {
                franchiseReleases = loadedRelease.relatedReleases
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rollRandom() async {
        guard !isRollingRandom else { return }
        isRollingRandom = true
        defer { isRollingRandom = false }
        do {
            let next = try await api.randomRelease()
            await load(id: next.id)
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleFavorite() async {
        guard var current = release, !isTogglingFavorite else { return }
        let wasFavorite = current.isFavorite
        if wasFavorite {
            AnixraHaptics.voteClear()
        } else {
            AnixraHaptics.voteUp()
        }
        let oldCount = current.favoritesCount
        isTogglingFavorite = true
        current.isFavorite = !wasFavorite
        current.favoritesCount = max(0, oldCount + (wasFavorite ? -1 : 1))
        release = current
        defer { isTogglingFavorite = false }
        do {
            let result: APIResult
            if wasFavorite {
                result = try await api.deleteFavoriteRelease(releaseId: releaseID)
            } else {
                result = try await api.addFavoriteRelease(releaseId: releaseID)
            }
            if result.code != 0 {
                release?.isFavorite = wasFavorite
                release?.favoritesCount = oldCount
                actionError = "Не удалось обновить избранное"
            }
        } catch {
            release?.isFavorite = wasFavorite
            release?.favoritesCount = oldCount
            actionError = descriptiveMessage(for: error)
        }
    }

    func vote(stars: Int) async {
        guard !isVoting, (1...5).contains(stars) else { return }
        AnixraHaptics.starRating(stars)
        let previous = release?.yourVote
        isVoting = true
        release?.yourVote = stars
        defer { isVoting = false }
        do {
            _ = try await api.voteRelease(releaseId: releaseID, vote: stars)
        } catch {
            release?.yourVote = previous
            actionError = descriptiveMessage(for: error)
        }
    }

    func clearVote() async {
        guard !isVoting else { return }
        AnixraHaptics.voteClear()
        let previous = release?.yourVote
        isVoting = true
        release?.yourVote = nil
        defer { isVoting = false }
        do {
            _ = try await api.deleteReleaseVote(releaseId: releaseID)
        } catch {
            release?.yourVote = previous
            actionError = descriptiveMessage(for: error)
        }
    }

    func votePreviewComment(_ comment: ReleaseComment, targetVote: Int) async {
        guard var current = release,
              let idx = current.previewComments.firstIndex(where: { $0.id == comment.id }) else { return }
        let previous = current.previewComments[idx]
        let nextVote = previous.vote == targetVote ? 0 : targetVote
        if nextVote == 2 {
            AnixraHaptics.voteUp()
        } else if nextVote == 1 {
            AnixraHaptics.voteDown()
        } else {
            AnixraHaptics.voteClear()
        }
        let delta = Self.scoreDelta(from: previous.vote, to: nextVote)
        current.previewComments[idx].vote = nextVote
        current.previewComments[idx].likesCount += delta
        current.previewComments[idx].voteCount += delta
        release = current
        do {
            _ = try await api.voteReleaseComment(commentId: comment.id, vote: nextVote)
        } catch {
            if var reverted = release,
               let revertIdx = reverted.previewComments.firstIndex(where: { $0.id == comment.id }) {
                reverted.previewComments[revertIdx] = previous
                release = reverted
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    @discardableResult
    func submitPreviewComment(
        message: String,
        spoiler: Bool,
        replyTo parent: ReleaseComment?
    ) async -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmittingComment else { return false }
        isSubmittingComment = true
        defer { isSubmittingComment = false }
        let request = CommentAddRequest(
            parentCommentId: parent?.parentCommentId ?? parent?.id,
            replyToProfileId: parent?.profile?.id,
            message: trimmed,
            spoiler: spoiler
        )
        do {
            let response = try await api.addReleaseComment(releaseId: releaseID, request: request)
            if var current = release {
                if let created = response.comment {
                    if request.parentCommentId == nil {
                        current.previewComments.insert(created, at: 0)
                    } else if let idx = current.previewComments.firstIndex(where: { $0.id == request.parentCommentId }) {
                        current.previewComments[idx].replyCount += 1
                    }
                }
                current.commentCount += 1
                release = current
            }
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }

    @discardableResult
    func reportPreviewComment(_ comment: ReleaseComment, reason: Int, message: String) async -> Bool {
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

    func deletePreviewComment(_ comment: ReleaseComment) async {
        do {
            _ = try await api.deleteReleaseComment(commentId: comment.id)
            if var current = release {
                current.previewComments.removeAll { $0.id == comment.id }
                current.commentCount = max(0, current.commentCount - 1)
                release = current
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    nonisolated static func scoreDelta(from oldVote: Int, to newVote: Int) -> Int {
        func value(_ v: Int) -> Int {
            switch v {
            case 2: return 1
            case 1: return -1
            default: return 0
            }
        }
        return value(newVote) - value(oldVote)
    }

    /// Formats large counts concisely in Russian: `2225 -> "2,2 тыс."`, `10400 -> "10 тыс."`.
    nonisolated static func compactCount(_ count: Int) -> String {
        if count >= 1_000_000 {
            let val = Double(count) / 1_000_000.0
            return String(format: "%.1f млн", val).replacingOccurrences(of: ".", with: ",")
        }
        if count >= 10_000 {
            return "\(count / 1000) тыс."
        }
        if count >= 1_000 {
            let val = Double(count) / 1000.0
            let formatted = String(format: "%.1f", val).replacingOccurrences(of: ".", with: ",")
            return "\(formatted) тыс."
        }
        return "\(count)"
    }
}

struct ReleaseDetailView: View {
    let releaseID: Int
    var allowsRandomRoll = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    @State private var model: ReleaseDetailViewModel?
    @State private var didAutoOpenPlayback = false
    @State private var descriptionExpanded = false
    @State private var titleExpanded = false
    @State private var franchiseExpanded = false
    @State private var bookmarkError: String?
    @State private var showsEpisodes = false
    @State private var pendingEpisodeSelection: (position: Int, preloaded: PreloadedPlaybackContext?)?
    @State private var pendingChannelID: Int?
    @State private var showsEpisodeUpdates = false
    @State private var didAutoOpenEpisodes = false
    @State private var selectedScreenshotIndex: Int?
    @State private var showsAddToCollection = false
    @State private var showsReleaseCollections = false
    @State private var showsReportSheet = false
    @State private var showsVideosSheet = false
    @State private var showsStreamingPlatforms = false
    @State private var pendingOpenEpisodesAfterPlatforms = false
    @State private var showsAuth = false
    @State private var showsRules = false
    @State private var copiedOriginalTitle = false

    // Inline comment composer on release page
    @State private var commentDraft = ""
    @State private var commentSpoiler = false
    @State private var replyingToComment: ReleaseComment?
    @State private var reportingComment: ReleaseComment?
    @State private var deletingComment: ReleaseComment?
    @State private var randomRollToken = UUID()

    private let commentsAnchorID = "release.comments.section"

    private var usesDockRandomAccessory: Bool {
        guard allowsRandomRoll, environment.router.isShowingRandomRelease else { return false }
        if #available(iOS 26.1, *) {
            return true
        }
        return false
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if let release = model?.release {
                ambientBackground(release)
                releaseContent(release)
            } else if model?.isLoading == true {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let message = model?.errorMessage {
                ErrorRetryView(message: message) { Task { await model?.load() } }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if model == nil {
                model = ReleaseDetailViewModel(releaseID: releaseID, api: environment.api, library: environment.library)
                registerRandomRollIfNeeded()
                await model?.load()
            } else {
                registerRandomRollIfNeeded()
            }
            await autoOpenPlaybackIfRequested()
            autoOpenEpisodesIfRequested()
        }
        .onAppear {
            registerRandomRollIfNeeded()
        }
        .onDisappear {
            if allowsRandomRoll {
                environment.router.unregisterRandomRollHandler(token: randomRollToken)
            }
        }
        .onChange(of: model?.isRollingRandom ?? false) { _, rolling in
            if allowsRandomRoll {
                environment.router.isRollingRandomRelease = rolling
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showsEpisodes, onDismiss: {
            if let channelID = pendingChannelID {
                pendingChannelID = nil
                environment.router.push(.channel(channelID))
                return
            }
            guard let selection = pendingEpisodeSelection, let release = model?.release else { return }
            pendingEpisodeSelection = nil
            openPlayback(
                release,
                preferredEpisode: selection.position,
                preloaded: selection.preloaded,
                forceAllowThirdParty: true,
                fromEpisodesSheet: true
            )
        }) {
            if let release = model?.release {
                ReleaseEpisodesSheet(
                    release: release,
                    onOpenChannel: { channelID in
                        pendingChannelID = channelID
                        showsEpisodes = false
                    }
                ) { position, preloaded in
                    pendingEpisodeSelection = (position, preloaded)
                    showsEpisodes = false
                }
            }
        }
        .sheet(isPresented: $showsStreamingPlatforms, onDismiss: {
            if pendingOpenEpisodesAfterPlatforms {
                pendingOpenEpisodesAfterPlatforms = false
                showsEpisodes = true
            }
        }) {
            if let release = model?.release {
                ReleaseStreamingPlatformsSheet(
                    release: release,
                    initialPlatforms: model?.streamingPlatforms ?? []
                ) {
                    pendingOpenEpisodesAfterPlatforms = true
                }
                .environment(environment)
            }
        }
        .sheet(isPresented: $showsAuth) {
            AuthView(initialMode: .password)
                .environment(environment)
                .environment(environment.session)
        }
        .sheet(isPresented: $showsRules) {
            CommunityRulesSheet()
        }
        .alert("Уведомление", isPresented: Binding(
            get: { bookmarkError != nil || model?.actionError != nil },
            set: { if !$0 { bookmarkError = nil; model?.actionError = nil } }
        )) {
            Button("OK") { bookmarkError = nil; model?.actionError = nil }
        } message: {
            Text(bookmarkError ?? model?.actionError ?? "")
        }
        .fullScreenCover(isPresented: Binding(
            get: { selectedScreenshotIndex != nil },
            set: { if !$0 { selectedScreenshotIndex = nil } }
        )) {
            if let release = model?.release, let start = selectedScreenshotIndex {
                MediaLightboxView(
                    images: screenshotURLs(release),
                    initialIndex: start
                )
            }
        }
        .modifier(SecondarySheetsProxy(
            showsAddToCollection: $showsAddToCollection,
            showsReleaseCollections: $showsReleaseCollections,
            showsReportSheet: $showsReportSheet,
            showsEpisodeUpdates: $showsEpisodeUpdates,
            showsVideosSheet: $showsVideosSheet,
            reportingComment: $reportingComment,
            deletingComment: $deletingComment,
            releaseID: releaseID,
            release: model?.release,
            initialVideos: model?.videosResponse?.lastVideos ?? [],
            environment: environment,
            onReportComment: { target, reason, message in
                await model?.reportPreviewComment(target, reason: reason, message: message) ?? false
            },
            onDeleteComment: { target in
                await model?.deletePreviewComment(target)
            }
        ))
        .toolbar {
            if let release = model?.release {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let shareURL = URL(string: "https://anixart.tv/release/\(release.id)") {
                            ShareLink(item: shareURL) {
                                Label("Поделиться", systemImage: "square.and.arrow.up")
                            }
                            Button {
                                UIPasteboard.general.string = shareURL.absoluteString
                            } label: {
                                Label("Скопировать ссылку", systemImage: "link")
                            }
                        }
                        Button {
                            showsEpisodeUpdates = true
                        } label: {
                            Label("История обновлений", systemImage: "clock.arrow.circlepath")
                        }
                        Button {
                            showsVideosSheet = true
                        } label: {
                            Label("Видео и трейлеры", systemImage: "play.rectangle.on.rectangle")
                        }
                        if environment.session.isSignedIn {
                            Divider()
                            Button(role: .destructive) {
                                showsReportSheet = true
                            } label: {
                                Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Действия с релизом")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if allowsRandomRoll, !usesDockRandomAccessory, let model {
                Button {
                    Task { await model.rollRandom() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isRollingRandom {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "dice.fill")
                        }
                        Text(model.isRollingRandom ? "Подбираем…" : "Ещё случайный")
                            .font(.subheadline.weight(.semibold))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .disabled(model.isRollingRandom)
                .padding(.bottom, 10)
            }
        }
    }

    private func registerRandomRollIfNeeded() {
        guard allowsRandomRoll, let currentModel = model else { return }
        environment.router.registerRandomRollHandler(token: randomRollToken) { [weak currentModel] in
            await currentModel?.rollRandom()
        }
        environment.router.isRollingRandomRelease = currentModel.isRollingRandom
    }

    private func openPlayback(
        _ release: AnimeRelease,
        preferredEpisode: Int? = nil,
        preloaded: PreloadedPlaybackContext? = nil,
        forceAllowThirdParty: Bool = false,
        fromEpisodesSheet: Bool = false
    ) {
        let prefs = environment.playback.preferences
        let canBypassPlatformsSheet = forceAllowThirdParty
            || prefs.skipStreamingPlatforms
            || prefs.isThirdPartyUnlocked(for: release.id)
            || environment.library.history.contains { $0.release.id == release.id }
            || release.lastViewEpisode != nil
        switch release.watchAccess {
        case .announcement:
            return
        case .blocked, .disabled:
            if !canBypassPlatformsSheet {
                showsStreamingPlatforms = true
                return
            }
        case .officialPlatformsOnly:
            if !forceAllowThirdParty {
                showsStreamingPlatforms = true
                return
            }
        case .available:
            break
        }
        // When System Player (AVPlayerViewController) is selected as default,
        // open the episodes/dubber/source picker first so the user can confirm
        // or change their voiceover, source, and episode before fullscreen playback.
        if prefs.playerEngine == .system, !fromEpisodesSheet {
            AnixraHaptics.light()
            showsEpisodes = true
            return
        }
        AnixraHaptics.watchStart()
        environment.playback.present(
            release: release,
            preferredEpisode: preferredEpisode,
            preloaded: preloaded
        )
    }

    private func autoOpenPlaybackIfRequested() async {
        guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_PLAYBACK"] == "1",
              !didAutoOpenPlayback,
              let release = model?.release else { return }
        didAutoOpenPlayback = true
        try? await Task.sleep(for: .seconds(2))
        openPlayback(release)
    }

    private func autoOpenEpisodesIfRequested() {
        guard ProcessInfo.processInfo.environment["ANIXRA_OPEN_EPISODES"] == "1",
              !didAutoOpenEpisodes,
              model?.release != nil else { return }
        didAutoOpenEpisodes = true
        showsEpisodes = true
    }

    @ViewBuilder
    private func releaseContent(_ release: AnimeRelease) -> some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 18) {
                        hero(release)
                        summaryFactsRow(release)
                        watchAndActions(release) {
                            withAnimation(.snappy) {
                                proxy.scrollTo(commentsAnchorID, anchor: .top)
                            }
                        }
                        releaseNoteCard(release)
                        descriptionAndGenres(release)
                        screenshots(release)
                        videosSection
                        franchiseSection(release)
                        ratingsAndListsCard(release)
                        detailsCard(release)
                        collectionsCard(release)
                        platformsCard(release)
                        recommendedSection(release)
                        commentsPreviewSection(release)
                            .id(commentsAnchorID)
                    }
                    .frame(width: geo.size.width)
                    .padding(.bottom, 34)
                }
                .refreshable { await model?.load() }
            }
        }
    }

    /// Ambient poster wash behind the navigation bar and hero, blending smoothly
    /// into `systemBackground` with no visible seam.
    private func ambientBackground(_ release: AnimeRelease) -> some View {
        let background = Color(uiColor: .systemBackground)
        let topScrim = colorScheme == .light ? Color.white.opacity(0.28) : Color.black.opacity(0.26)
        let midScrim = colorScheme == .light ? Color.white.opacity(0.18) : Color.black.opacity(0.10)
        return Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 520)
            .overlay {
                PosterImage(url: release.imageURL)
                    .blur(radius: 34)
                    .opacity(colorScheme == .light ? 0.55 : 0.90)
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: topScrim, location: 0.00),
                        .init(color: midScrim, location: 0.22),
                        .init(color: background.opacity(0.75), location: 0.48),
                        .init(color: background.opacity(0.95), location: 0.66),
                        .init(color: background, location: 0.80),
                        .init(color: background, location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .ignoresSafeArea(edges: .top)
    }

    // MARK: - Hero (Poster + Title + [16+] Badge + Tappable Original Title)

    @ViewBuilder
    private func hero(_ release: AnimeRelease) -> some View {
        VStack(spacing: 14) {
            PosterImage(url: release.imageURL)
                .frame(width: 196, height: 292)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(.white.opacity(0.16), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.28), radius: 22, y: 12)

            VStack(spacing: 6) {
                HStack(alignment: .center, spacing: 6) {
                    Text(release.title)
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if let age = release.ageRatingLabel {
                        Text(age)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }

                let alternateTitles = [release.titleOriginal, release.titleAlt]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0 != release.title }

                if let primaryAlt = alternateTitles.first {
                    Button {
                        withAnimation(.snappy) {
                            titleExpanded.toggle()
                        }
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Text(primaryAlt)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(titleExpanded ? nil : 1)
                                    .multilineTextAlignment(.center)
                                Image(systemName: titleExpanded ? "chevron.up" : "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            if titleExpanded {
                                if alternateTitles.count > 1 {
                                    Text(alternateTitles.dropFirst().joined(separator: "\n"))
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .multilineTextAlignment(.center)
                                }
                                Button {
                                    UIPasteboard.general.string = primaryAlt
                                    withAnimation(.snappy) { copiedOriginalTitle = true }
                                    Task {
                                        try? await Task.sleep(for: .seconds(1.6))
                                        withAnimation(.snappy) { copiedOriginalTitle = false }
                                    }
                                } label: {
                                    Label(
                                        copiedOriginalTitle ? "Скопировано" : "Скопировать оригинальное название",
                                        systemImage: copiedOriginalTitle ? "checkmark" : "doc.on.doc"
                                    )
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: .infinity)
    }

    // MARK: - 3-Column Summary Row with Hairlines

    @ViewBuilder
    private func summaryFactsRow(_ release: AnimeRelease) -> some View {
        let ratingCol: (String, String, Bool)? = release.grade > 0
            ? (
                release.grade.formatted(.number.precision(.fractionLength(1))).replacingOccurrences(of: ".", with: ","),
                release.voteCount > 0 ? "\(ReleaseDetailViewModel.compactCount(release.voteCount)) оценок" : "рейтинг",
                true
            )
            : nil

        let episodesCol: (String, String, Bool)? = {
            if let released = release.episodesReleased {
                let top = release.episodesTotal.map { "\($0 > 0 ? "\(released) из \($0)" : "\(released) из ?")" } ?? "\(released) из ?"
                let bottom = release.duration > 0 ? "эп. по \(release.duration) мин" : "серии"
                return (top, bottom, false)
            } else if let total = release.episodesTotal, total > 0 {
                let bottom = release.duration > 0 ? "эп. по \(release.duration) мин" : "серии"
                return ("\(total) эп.", bottom, false)
            }
            return nil
        }()

        let seasonCol: (String, String, Bool)? = {
            guard let top = release.seasonAndYearLabel else { return nil }
            let parts = [release.category?.name.lowercased(), release.status?.name.lowercased()]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            let bottom = parts.isEmpty ? "релиз" : parts.joined(separator: " · ")
            return (top, bottom, false)
        }()

        let columns = [ratingCol, episodesCol, seasonCol].compactMap { $0 }
        if !columns.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(columns.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        Rectangle()
                            .fill(Color(uiColor: .separator).opacity(0.55))
                            .frame(width: 0.6, height: 28)
                    }
                    VStack(spacing: 3) {
                        HStack(spacing: 3) {
                            Text(item.0)
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            if item.2 {
                                Image(systemName: "star.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.yellow)
                            }
                        }
                        Text(item.1)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Watch Container + 4 Equal Compact Action Tiles

    private func watchAndActions(_ release: AnimeRelease, onTapComments: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            watchContainer(release)
            actionTilesRow(release, onTapComments: onTapComments)

            if environment.downloads.records.contains(where: { $0.key.releaseId == release.id }) {
                NavigationLink(value: AppRoute.downloads(release.id)) {
                    Label("Скачанные серии", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .anixraCardSurface(cornerRadius: 14)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    private func watchContainer(_ release: AnimeRelease) -> some View {
        let record = environment.library.history.first { $0.release.id == release.id }
        let lastSelection = environment.playback.preferences.lastSelection(for: release.id)
        let fraction = record?.progressFraction ?? 0
        let access = release.watchAccess
        let updateLine = release.episodeLastUpdate?.summaryLine
        let prefs = environment.playback.preferences
        let canDirectWatch = access == .available
            || ((access == .blocked || access == .disabled) && (
                prefs.skipStreamingPlatforms
                    || prefs.isThirdPartyUnlocked(for: release.id)
                    || record != nil
                    || release.lastViewEpisode != nil
            ))
        let resumeEpisode = record?.episode.position
            ?? lastSelection?.episodePosition
            ?? release.lastViewEpisode?.position
        let subtitleLine = watchSubtitle(release: release, record: record, lastSelection: lastSelection)

        return VStack(spacing: 0) {
            if access == .announcement {
                HStack(spacing: 10) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Анонс")
                            .font(.headline)
                        Text("Релиз ещё не вышел")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            } else if canDirectWatch {
                HStack(spacing: 0) {
                    Button {
                        if let resumeEpisode {
                            openPlayback(release, preferredEpisode: resumeEpisode, forceAllowThirdParty: access != .available)
                        } else {
                            AnixraHaptics.sheetPresent()
                            showsEpisodes = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                                .font(.headline)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(playTitle(record: record, lastSelection: lastSelection, release: release))
                                    .font(.headline)
                                if let subtitleLine {
                                    Text(subtitleLine)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.82))
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            if fraction > 0 {
                                Text("\(Int(fraction * 100))%")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.88))
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle()
                        .fill(.white.opacity(0.24))
                        .frame(width: 1, height: 28)

                    Button {
                        showsEpisodes = true
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 18, weight: .semibold))
                            .frame(width: 56, height: 54)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Озвучки и серии")
                }
                .foregroundStyle(.white)
                .background(Color.accentColor)
            } else {
                Button {
                    showsStreamingPlatforms = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.tv.fill")
                            .font(.headline)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Где посмотреть")
                                .font(.headline)
                            Text(access == .officialPlatformsOnly
                                 ? "Доступно только на официальных платформах"
                                 : "Официальные сервисы и другие источники")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.84))
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(.white)
                    .background(Color.accentColor)
                }
                .buttonStyle(.plain)
            }

            if let updateLine, canDirectWatch {
                Button {
                    AnixraHaptics.sheetPresent()
                    showsEpisodeUpdates = true
                } label: {
                    HStack(spacing: 8) {
                        Text("Новая")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.green.opacity(0.16), in: Capsule())
                        Text(updateLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("История")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                }
                .buttonStyle(.plain)
            } else if access != .available, let note = release.restrictionNote, !note.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.08), lineWidth: 0.75)
        }
    }

    private func actionTilesRow(_ release: AnimeRelease, onTapComments: @escaping () -> Void) -> some View {
        let currentStatus = environment.library.status(for: release.id)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

        return LazyVGrid(columns: columns, spacing: 8) {
            // 1. List status picker
            Menu {
                ForEach(BookmarkStatus.allCases) { status in
                    Button {
                        updateBookmark(release, status: status)
                    } label: {
                        if currentStatus == status {
                            Label(status.title, systemImage: "checkmark")
                        } else {
                            Text(status.title)
                        }
                    }
                }
                if currentStatus != nil {
                    Divider()
                    Button("Удалить из списка", role: .destructive) {
                        updateBookmark(release, status: nil)
                    }
                }
            } label: {
                compactActionTile(
                    icon: currentStatus == nil ? "plus" : "checkmark.circle.fill",
                    label: currentStatus?.title ?? "В список",
                    highlighted: currentStatus != nil
                )
            }
            .buttonStyle(.plain)

            // 2. Favorite toggle + live count
            Button {
                guard environment.session.isSignedIn else {
                    showsAuth = true
                    return
                }
                Task { await model?.toggleFavorite() }
            } label: {
                compactActionTile(
                    icon: release.isFavorite ? "bookmark.fill" : "bookmark",
                    label: release.favoritesCount > 0 ? release.favoritesCount.formatted() : "Избранное",
                    highlighted: release.isFavorite
                )
            }
            .buttonStyle(.plain)
            .disabled(model?.isTogglingFavorite == true)

            // 3. Comments jump + count
            Button(action: onTapComments) {
                compactActionTile(
                    icon: "bubble.left",
                    label: release.commentCount > 0 ? release.commentCount.formatted() : "Комменты",
                    highlighted: false
                )
            }
            .buttonStyle(.plain)

            // 4. Add to collection
            Button {
                guard environment.session.isSignedIn else {
                    showsAuth = true
                    return
                }
                showsAddToCollection = true
            } label: {
                compactActionTile(
                    icon: "rectangle.stack.badge.plus",
                    label: "Коллекция",
                    highlighted: false
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func compactActionTile(icon: String, label: String, highlighted: Bool) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(highlighted ? Color.accentColor : .primary)
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(highlighted ? Color.accentColor : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(.horizontal, 4)
        .anixraCardSurface(cornerRadius: 14)
    }

    private func playTitle(
        record: WatchRecord?,
        lastSelection: LastWatchedSelection?,
        release: AnimeRelease
    ) -> String {
        if let record, !record.isCompleted { return "Продолжить" }
        if lastSelection != nil || release.lastViewEpisode != nil { return "Продолжить" }
        return "Смотреть"
    }

    private func watchSubtitle(
        release: AnimeRelease,
        record: WatchRecord?,
        lastSelection: LastWatchedSelection?
    ) -> String? {
        if let record {
            let ep = HomeView.formattedEpisodeLabel(position: record.episode.position, name: record.episode.name)
            if let lastSelection, lastSelection.episodePosition == record.episode.position {
                return "\(ep) · \(lastSelection.dubberName) · \(lastSelection.sourceName)"
            }
            return ep
        }
        if let lastSelection {
            let ep = HomeView.formattedEpisodeLabel(position: lastSelection.episodePosition, name: lastSelection.episodeName)
            return "\(ep) · \(lastSelection.dubberName) · \(lastSelection.sourceName)"
        }
        if let serverEp = release.lastViewEpisode {
            let ep = HomeView.formattedEpisodeLabel(position: serverEp.position, name: serverEp.name)
            if let typeName = release.lastViewEpisodeTypeName, !typeName.isEmpty {
                return "\(ep) · \(typeName)"
            }
            return ep
        }
        return nil
    }

    private func updateBookmark(_ release: AnimeRelease, status: BookmarkStatus?) {
        if status == nil {
            AnixraHaptics.voteClear()
        } else {
            AnixraHaptics.bookmark()
        }
        Task {
            do {
                try await environment.setBookmark(release, status: status)
            } catch {
                bookmarkError = "Сохранено локально. Сервер: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Release Note Banner

    @ViewBuilder
    private func releaseNoteCard(_ release: AnimeRelease) -> some View {
        if let note = release.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            let customBgHex = colorScheme == .dark
                ? release.noteBackgroundColorDark
                : release.noteBackgroundColorLight
            let customTextHex = colorScheme == .dark
                ? release.noteTextColorDark
                : release.noteTextColorLight
            let customBg = customBgHex.flatMap(AppearancePreferences.color(fromHex:))
            let customText = customTextHex.flatMap(AppearancePreferences.color(fromHex:))

            let card = HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(customText ?? Color.accentColor)
                    .padding(.top, 1)
                Text(note)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(customText ?? .primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Group {
                if let customBg {
                    card
                        .background(customBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke((customText ?? .primary).opacity(0.14), lineWidth: 0.7)
                        }
                } else {
                    card
                        .anixraCardSurface(cornerRadius: 16)
                }
            }
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Description & Genres

    @ViewBuilder
    private func descriptionAndGenres(_ release: AnimeRelease) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !release.description.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(release.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(descriptionExpanded ? nil : 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button(descriptionExpanded ? "Свернуть" : "ещё") {
                        withAnimation(.snappy) {
                            descriptionExpanded.toggle()
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }

            if !release.genreList.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(release.genreList, id: \.self) { genre in
                            Button {
                                openSearchFilter { $0.genres = [genre] }
                            } label: {
                                Text(genre)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .anixraTagChip()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
            }
        }
    }

    private func openSearchFilter(_ configure: (inout FilterRequest) -> Void) {
        var filter = FilterRequest()
        configure(&filter)
        Task { await environment.openCatalogFilter(filter) }
    }

    // MARK: - Screenshots & Trailers

    private func screenshotURLs(_ release: AnimeRelease) -> [String] {
        var images = release.screenshotImages.filter { !$0.isEmpty }
        if images.isEmpty {
            let base = "https://s.anixmirai.com/screenshots/"
            images = release.screenshots.compactMap { name in
                name.isEmpty ? nil : base + name + ".jpg"
            }
        }
        if images.isEmpty { images = release.screenshotAnimations.filter { !$0.isEmpty } }
        return images
    }

    @ViewBuilder
    private func screenshots(_ release: AnimeRelease) -> some View {
        let images = screenshotURLs(release)
        if !images.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Кадры")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                            Button {
                                selectedScreenshotIndex = index
                            } label: {
                                PosterImage(url: URL(string: image))
                                    .frame(width: 240, height: 138)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
            }
        }
    }

    @ViewBuilder
    private var videosSection: some View {
        let videos = model?.videosResponse?.lastVideos ?? []
        if !videos.isEmpty {
            VStack(spacing: 10) {
                HStack {
                    Text("Видео и трейлеры")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Button {
                        showsVideosSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Text("Все")
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(videos) { video in
                            Button {
                                if let url = video.playableURL {
                                    openURL(url)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    ZStack {
                                        PosterImage(url: video.imageURL)
                                            .frame(width: 220, height: 124)
                                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                        Image(systemName: "play.circle.fill")
                                            .font(.largeTitle)
                                            .foregroundStyle(.white)
                                            .shadow(radius: 6)
                                    }
                                    Text(video.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(2)
                                        .frame(width: 220, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
            }
        }
    }

    // MARK: - Franchise Timeline Card (Screenshot 1)

    @ViewBuilder
    private func franchiseSection(_ release: AnimeRelease) -> some View {
        let rawList = model?.franchiseReleases ?? []
        let items: [AnimeRelease] = {
            var unique: [AnimeRelease] = []
            for item in rawList where !unique.contains(where: { $0.id == item.id }) {
                unique.append(item)
            }
            return unique
        }()

        if items.count > 1 {
            let visibleItems = franchiseExpanded ? items : Array(items.prefix(5))
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Франшиза")
                        .font(.title3.weight(.bold))
                    Text("\(items.count)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    Spacer()
                }
                .padding(.horizontal, 16)

                VStack(spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        let isCurrent = item.id == release.id
                        let isFirst = index == 0
                        let isLast = index == visibleItems.count - 1 && (franchiseExpanded || items.count <= 5)

                        Group {
                            if isCurrent {
                                franchiseRow(item: item, isCurrent: true, isFirst: isFirst, isLast: isLast)
                            } else {
                                NavigationLink(value: AppRoute.release(item.id)) {
                                    franchiseRow(item: item, isCurrent: false, isFirst: isFirst, isLast: isLast)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if index < visibleItems.count - 1 {
                            Divider()
                                .padding(.leading, 40)
                        }
                    }

                    if !franchiseExpanded && items.count > 5 {
                        Divider()
                        Button {
                            withAnimation(.snappy) { franchiseExpanded = true }
                        } label: {
                            HStack {
                                Text("Показать все \(items.count) частей")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .anixraCardSurface(cornerRadius: 16)
                .padding(.horizontal, 16)
            }
        }
    }

    private func franchiseRow(item: AnimeRelease, isCurrent: Bool, isFirst: Bool, isLast: Bool) -> some View {
        HStack(spacing: 12) {
            // Vertical timeline column
            ZStack {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(isFirst ? Color.clear : Color(uiColor: .separator))
                        .frame(width: 1.5)
                    Rectangle()
                        .fill(isLast ? Color.clear : Color(uiColor: .separator))
                        .frame(width: 1.5)
                }
                if isCurrent {
                    Circle()
                        .fill(Color.accentColor.opacity(0.22))
                        .frame(width: 16, height: 16)
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                } else {
                    Circle()
                        .fill(Color(uiColor: .tertiaryLabel))
                        .frame(width: 7, height: 7)
                }
            }
            .frame(width: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.subheadline.weight(isCurrent ? .bold : .medium))
                    .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                let yearText = item.year?.nilIfEmpty
                let subtitle: String = {
                    if isCurrent {
                        return yearText.map { "Вы здесь · \($0)" } ?? "Вы здесь"
                    }
                    let parts = [yearText, item.category?.name.nilIfEmpty].compactMap { $0 }
                    return parts.joined(separator: " · ")
                }()
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(isCurrent ? Color.accentColor.opacity(0.85) : .secondary)
                }
            }

            Spacer(minLength: 6)

            if !isCurrent {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    // MARK: - Unified "Оценки и списки" Card (Screenshot 2)

    @ViewBuilder
    private func ratingsAndListsCard(_ release: AnimeRelease) -> some View {
        let voteCounts = [release.vote5Count, release.vote4Count, release.vote3Count, release.vote2Count, release.vote1Count]
        let voteDistTotal = voteCounts.reduce(0, +)
        let listSegments: [(String, Int, Color)] = [
            ("Смотрят", release.watchingCount, .green),
            ("В планах", release.planCount, .indigo),
            ("Просмотрено", release.completedCount, .blue),
            ("Отложено", release.holdOnCount, .orange),
            ("Брошено", release.droppedCount, .red),
        ]
        let listTotal = listSegments.reduce(0) { $0 + $1.1 }

        if release.grade > 0 || voteDistTotal > 0 || listTotal > 0 {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Оценки и списки")

                VStack(alignment: .leading, spacing: 14) {
                    // Score + 5..1 distribution bars
                    if release.grade > 0 || voteDistTotal > 0 {
                        HStack(alignment: .center, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(release.grade.formatted(.number.precision(.fractionLength(2))).replacingOccurrences(of: ".", with: ","))
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text("\(release.voteCount > 0 ? release.voteCount.formatted() : voteDistTotal.formatted()) оценок")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(minWidth: 92, alignment: .leading)

                            if voteDistTotal > 0 {
                                VStack(spacing: 5) {
                                    ForEach(Array(voteCounts.enumerated()), id: \.offset) { idx, count in
                                        let star = 5 - idx
                                        HStack(spacing: 6) {
                                            Text("\(star)")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 10, alignment: .trailing)
                                            AnixraSegmentedBar(
                                                segments: [.init(id: "\(star)", value: count, color: .yellow)],
                                                total: voteDistTotal
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        Divider()

                        // Interactive "Ваша оценка" row
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Ваша оценка")
                                    .font(.subheadline.weight(.semibold))
                                if let vote = release.yourVote, vote > 0 {
                                    Text("Нажмите снова, чтобы снять")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                ForEach(1...5, id: \.self) { star in
                                    let active = (release.yourVote ?? 0) >= star
                                    Button {
                                        guard environment.session.isSignedIn else {
                                            showsAuth = true
                                            return
                                        }
                                        Task {
                                            if release.yourVote == star {
                                                await model?.clearVote()
                                            } else {
                                                await model?.vote(stars: star)
                                            }
                                        }
                                    } label: {
                                        Image(systemName: active ? "star.fill" : "star")
                                            .font(.title3)
                                            .foregroundStyle(active ? .yellow : .secondary.opacity(0.55))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(model?.isVoting == true)
                                    .accessibilityLabel("Оценка \(star) из 5")
                                }
                            }
                        }
                    }

                    // "В списках у людей"
                    if listTotal > 0 {
                        if release.grade > 0 || voteDistTotal > 0 {
                            Divider()
                        }
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("В списках у людей")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(ReleaseDetailViewModel.compactCount(listTotal))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            AnixraSegmentedBar(
                                segments: listSegments.map { .init(id: $0.0, value: $0.1, color: $0.2) },
                                total: listTotal
                            )

                            let legendColumns = [
                                GridItem(.flexible(), spacing: 12),
                                GridItem(.flexible(), spacing: 12),
                            ]
                            LazyVGrid(columns: legendColumns, alignment: .leading, spacing: 8) {
                                ForEach(listSegments, id: \.0) { segment in
                                    if segment.1 > 0 {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(segment.2)
                                                .frame(width: 8, height: 8)
                                            Text(segment.0)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(ReleaseDetailViewModel.compactCount(segment.1))
                                                .font(.caption.weight(.semibold).monospacedDigit())
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .anixraCardSurface(cornerRadius: 16)
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Clean "Подробности" Card (Screenshot 2)

    private struct DetailEntry {
        let label: String
        let value: String
        let onTap: (() -> Void)?
    }

    @ViewBuilder
    private func detailsCard(_ release: AnimeRelease) -> some View {
        let episodesValue: String? = {
            if let released = release.episodesReleased {
                let countStr = release.episodesTotal.map { $0 > 0 ? "\(released) из \($0) эп." : "\(released) из ? эп." } ?? "\(released) эп."
                return release.duration > 0 ? "\(countStr) по ~\(release.duration) мин." : countStr
            } else if release.duration > 0 {
                return "~\(release.duration) мин."
            }
            return nil
        }()

        let releaseTypeAndStatus: String? = {
            let parts = [release.category?.name.nilIfEmpty, release.status?.name.nilIfEmpty.map { $0.lowercased() }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }()

        let candidates: [DetailEntry?] = [
            release.countryWithFlag.map { display in
                DetailEntry(label: "Страна", value: display) {
                    if let raw = release.country?.nilIfEmpty {
                        openSearchFilter { $0.country = raw }
                    }
                }
            },
            release.seasonAndYearLabel.map { DetailEntry(label: "Сезон", value: $0, onTap: nil) },
            episodesValue.map { DetailEntry(label: "Эпизоды", value: $0, onTap: nil) },
            releaseTypeAndStatus.map { DetailEntry(label: "Выход", value: $0, onTap: nil) },
            release.studio?.nilIfEmpty.map { studio in
                DetailEntry(label: "Студия", value: studio) {
                    openSearchFilter { $0.studio = studio }
                }
            },
            release.director?.nilIfEmpty.map { DetailEntry(label: "Режиссёр", value: $0, onTap: nil) },
            release.author?.nilIfEmpty.map { DetailEntry(label: "Автор", value: $0, onTap: nil) },
            release.source?.nilIfEmpty.map { source in
                DetailEntry(label: "Первоисточник", value: source) {
                    openSearchFilter { $0.source = source }
                }
            },
        ]

        let rows = candidates.compactMap { $0 }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "Подробности")

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if let onTap = row.onTap {
                            Button(action: onTap) {
                                HStack(spacing: 12) {
                                    Text(row.label)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Spacer(minLength: 8)
                                    Text(row.value)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                        .multilineTextAlignment(.trailing)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            HStack(spacing: 12) {
                                Text(row.label)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Text(row.value)
                                    .font(.subheadline.weight(.medium))
                                    .multilineTextAlignment(.trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        }

                        if index < rows.count - 1 {
                            Divider()
                                .padding(.leading, 14)
                        }
                    }
                }
                .anixraCardSurface(cornerRadius: 16)
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Grouped Collections Card (Screenshot 2)

    @ViewBuilder
    private func collectionsCard(_ release: AnimeRelease) -> some View {
        let items = model?.releaseCollections ?? []
        let total = max(release.collectionCount, model?.releaseCollectionsTotal ?? 0)

        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                if total > 0 || !items.isEmpty {
                    Button {
                        showsReleaseCollections = true
                    } label: {
                        HStack {
                            Label("В коллекциях", systemImage: "square.stack.3d.up")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(total) коллекций")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if !items.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 10) {
                                ForEach(items.prefix(6)) { collection in
                                    NavigationLink(value: AppRoute.collection(collection.id)) {
                                        HStack(spacing: 8) {
                                            PosterImage(url: collection.imageURL)
                                                .frame(width: 44, height: 44)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(collection.title)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text("\(collection.releaseCount) тайтлов")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .frame(width: 120, alignment: .leading)
                                        }
                                        .padding(6)
                                        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 14)
                        }
                        .padding(.bottom, 12)
                    }

                    Divider()
                        .padding(.leading, 14)
                }

                Button {
                    guard environment.session.isSignedIn else {
                        showsAuth = true
                        return
                    }
                    showsAddToCollection = true
                } label: {
                    HStack {
                        Label("Добавить в свою коллекцию", systemImage: "plus.square.on.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Spacer()
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 13)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .anixraCardSurface(cornerRadius: 16)
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Streaming Platforms & External Sources Card

    @ViewBuilder
    private func platformsCard(_ release: AnimeRelease) -> some View {
        let platforms = model?.streamingPlatforms ?? []
        if !platforms.isEmpty || release.isPlayDisabled || release.isViewBlocked {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Где ещё посмотреть")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Button("Все источники") {
                        showsStreamingPlatforms = true
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 16)

                if !platforms.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(platforms) { platform in
                                Button {
                                    if let url = platform.targetURL {
                                        openURL(url)
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        if let iconURL = platform.iconURL {
                                            PosterImage(url: iconURL)
                                                .frame(width: 24, height: 24)
                                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        } else {
                                            Image(systemName: "play.tv")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                        Text(platform.name)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .anixraCardSurface(cornerRadius: 12)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                } else {
                    Button {
                        showsStreamingPlatforms = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.tv")
                                .foregroundStyle(Color.accentColor)
                            Text("Проверить Кинопоиск, VK Видео и сторонние источники")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(14)
                        .anixraCardSurface(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    // MARK: - Recommended Releases Rail

    @ViewBuilder
    private func recommendedSection(_ release: AnimeRelease) -> some View {
        let items = release.recommendedReleases
        if !items.isEmpty {
            VStack(spacing: 10) {
                SectionTitle(title: "Похожие релизы")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(items) { item in
                            ReleaseCard(release: item)
                                .frame(width: 140)
                        }
                    }
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
            }
        }
    }

    // MARK: - Interactive Comments Preview + Inline Composer (Point 2, Screenshot 3)

    @ViewBuilder
    private func commentsPreviewSection(_ release: AnimeRelease) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Text("Комментарии")
                        .font(.title3.weight(.bold))
                    if release.commentCount > 0 {
                        Text(release.commentCount.formatted())
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                    }
                }
                Spacer()
                NavigationLink(value: AppRoute.comments(release.id)) {
                    HStack(spacing: 3) {
                        Text("Все")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.horizontal, 16)

            // Inline composer card matching Android Screenshot 3
            inlineCommentComposer(release)
                .padding(.horizontal, 16)

            if !release.previewComments.isEmpty {
                let currentProfileID = environment.session.profile?.id
                VStack(spacing: 10) {
                    ForEach(release.previewComments.prefix(5)) { comment in
                        ReleaseCommentRow(
                            comment: comment,
                            isOwn: currentProfileID != nil && currentProfileID == comment.profile?.id,
                            onReply: { target in
                                guard environment.session.isSignedIn else {
                                    showsAuth = true
                                    return
                                }
                                withAnimation(.snappy) {
                                    replyingToComment = target
                                }
                            },
                            onDelete: { target in
                                deletingComment = target
                            },
                            onReport: { target in
                                guard environment.session.isSignedIn else {
                                    showsAuth = true
                                    return
                                }
                                reportingComment = target
                            },
                            onVote: { target, voteDirection in
                                guard environment.session.isSignedIn else {
                                    showsAuth = true
                                    return
                                }
                                Task {
                                    await model?.votePreviewComment(target, targetVote: voteDirection)
                                }
                            }
                        )
                    }

                    NavigationLink(value: AppRoute.comments(release.id)) {
                        Label("Все комментарии (\(release.commentCount.formatted()))", systemImage: "text.bubble")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .anixraCardSurface(cornerRadius: 14)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func inlineCommentComposer(_ release: AnimeRelease) -> some View {
        let trimmed = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 10) {
            if let replyingToComment {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                    Text("Ответ для \(replyingToComment.profile?.login ?? "пользователя")")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Button {
                        withAnimation(.snappy) { self.replyingToComment = nil }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ваш комментарий…", text: $commentDraft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.subheadline)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    guard environment.session.isSignedIn else {
                        showsAuth = true
                        return
                    }
                    Task {
                        let ok = await model?.submitPreviewComment(
                            message: commentDraft,
                            spoiler: commentSpoiler,
                            replyTo: replyingToComment
                        ) ?? false
                        if ok {
                            commentDraft = ""
                            commentSpoiler = false
                            replyingToComment = nil
                        }
                    }
                } label: {
                    if model?.isSubmittingComment == true {
                        ProgressView()
                            .frame(width: 34, height: 34)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundStyle(trimmed.isEmpty ? Color.secondary.opacity(0.45) : Color.accentColor)
                            .frame(width: 34, height: 34)
                    }
                }
                .buttonStyle(.plain)
                .disabled(trimmed.isEmpty || model?.isSubmittingComment == true)
                .accessibilityLabel("Отправить комментарий")
            }

            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { commentSpoiler.toggle() }
                } label: {
                    Label("Спойлер", systemImage: commentSpoiler ? "eye.slash.fill" : "eye.slash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(commentSpoiler ? .orange : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            commentSpoiler ? Color.orange.opacity(0.18) : Color(uiColor: .tertiarySystemFill),
                            in: Capsule()
                        )
                        .overlay {
                            if commentSpoiler {
                                Capsule().stroke(Color.orange.opacity(0.45), lineWidth: 1)
                            }
                        }
                }
                .buttonStyle(.plain)

                Button {
                    showsRules = true
                } label: {
                    Label("Правила", systemImage: "doc.text")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer()
            }
        }
        .padding(12)
        .anixraCardSurface(cornerRadius: 16)
    }
}

@MainActor
private struct SecondarySheetsProxy: ViewModifier {
    @Binding var showsAddToCollection: Bool
    @Binding var showsReleaseCollections: Bool
    @Binding var showsReportSheet: Bool
    @Binding var showsEpisodeUpdates: Bool
    @Binding var showsVideosSheet: Bool
    @Binding var reportingComment: ReleaseComment?
    @Binding var deletingComment: ReleaseComment?
    let releaseID: Int
    let release: AnimeRelease?
    let initialVideos: [ProfileVideo]
    let environment: AppEnvironment
    let onReportComment: @MainActor (ReleaseComment, Int, String) async -> Bool
    let onDeleteComment: @MainActor (ReleaseComment) async -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showsAddToCollection) {
                if let release {
                    AddToCollectionSheet(release: release)
                        .environment(environment)
                }
            }
            .sheet(isPresented: $showsReleaseCollections) {
                if let release {
                    ReleaseCollectionsSheet(releaseID: release.id)
                        .environment(environment)
                }
            }
            .sheet(isPresented: $showsReportSheet) {
                if let release {
                    ReleaseReportSheet(releaseID: release.id, releaseTitle: release.title)
                        .environment(environment)
                }
            }
            .sheet(isPresented: $showsEpisodeUpdates) {
                ReleaseEpisodeUpdatesSheet(
                    releaseID: releaseID,
                    releaseTitle: release?.title ?? ""
                )
                .environment(environment)
            }
            .sheet(isPresented: $showsVideosSheet) {
                ReleaseVideosSheet(
                    releaseID: releaseID,
                    releaseTitle: release?.title ?? "",
                    initialVideos: initialVideos
                )
                .environment(environment)
            }
            .sheet(item: $reportingComment) { target in
                CommentReportSheet(comment: target) { reason, message in
                    await onReportComment(target, reason, message)
                }
            }
            .alert(
                "Удалить комментарий?",
                isPresented: Binding(
                    get: { deletingComment != nil },
                    set: { if !$0 { deletingComment = nil } }
                )
            ) {
                Button("Удалить", role: .destructive) {
                    if let target = deletingComment {
                        deletingComment = nil
                        Task { await onDeleteComment(target) }
                    }
                }
                Button("Отмена", role: .cancel) { deletingComment = nil }
            }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
