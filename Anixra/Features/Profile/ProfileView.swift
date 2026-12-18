import NukeUI
import PhotosUI
import SwiftUI
import UIKit

@Observable
@MainActor
final class ProfileViewModel {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private static let requestTimeout: Double = 30

    let profileID: Int
    private(set) var detail: ProfileDetail?
    private(set) var social: ProfileSocialResponse?
    private(set) var blogChannel: FeedChannel?
    private(set) var blogArticles: [CommunityArticle] = []
    private(set) var hasMoreBlogArticles = false
    private(set) var isLoadingMoreBlog = false
    private(set) var isSubscribingBlog = false
    private var blogNextPage = 0

    private(set) var isMyProfile = false
    private(set) var phase: Phase = .idle
    private(set) var isMutating = false
    var actionError: String?
    var actionNotice: String?
    private let api: AnixartAPIClient

    init(profileID: Int, api: AnixartAPIClient) {
        self.profileID = profileID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading, !refresh { return }
        if !refresh, detail != nil, phase == .loaded { return }
        if !refresh { phase = .loading }
        let api = self.api
        let profileID = self.profileID
        do {
            async let detailTask = withTimeout(seconds: Self.requestTimeout) {
                try await api.profileDetail(id: profileID)
            }
            async let socialTask: ProfileSocialResponse? = try? api.publicProfileSocial(id: profileID)
            async let blogTask: ChannelResponse? = try? api.blog(profileId: profileID)

            let response = try await detailTask
            guard let profile = response.profile else {
                throw AnixartError.missingData("profile")
            }
            detail = profile
            isMyProfile = response.isMyProfile
            social = await socialTask

            if let blogResp = await blogTask, blogResp.code == 0, let channel = blogResp.channel, !channel.isDeleted {
                blogChannel = channel
                await loadBlogArticles(channelID: channel.id, reset: true)
            } else {
                blogChannel = nil
                blogArticles = []
                hasMoreBlogArticles = false
            }
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled {
                phase = detail == nil ? .idle : .loaded
                return
            }
            if detail == nil {
                phase = .failed(descriptiveMessage(for: error))
            } else {
                actionError = descriptiveMessage(for: error)
            }
        }
    }

    func loadBlogArticles(channelID: Int, reset: Bool) async {
        if reset {
            blogNextPage = 0
            hasMoreBlogArticles = true
        }
        guard hasMoreBlogArticles, !isLoadingMoreBlog else { return }
        isLoadingMoreBlog = true
        defer { isLoadingMoreBlog = false }
        let pageNumber = blogNextPage
        do {
            let page = try await api.channelArticles(channelId: channelID, page: pageNumber)
            let fresh = page.content.filter { !$0.isDeleted }
            if reset {
                blogArticles = CommunityViewModel.unique(fresh)
            } else {
                let before = blogArticles.count
                blogArticles = CommunityViewModel.unique(blogArticles + fresh)
                if blogArticles.count == before {
                    hasMoreBlogArticles = false
                    return
                }
            }
            blogNextPage = pageNumber + 1
            hasMoreBlogArticles = !fresh.isEmpty
        } catch {
            if reset { blogArticles = [] }
            hasMoreBlogArticles = false
        }
    }

    func recordCreatedBlog(_ channel: FeedChannel) {
        blogChannel = channel
    }

    func toggleSubscribeBlog() async {
        guard var blog = blogChannel, !isSubscribingBlog else { return }
        isSubscribingBlog = true
        defer { isSubscribingBlog = false }
        let wasSubscribed = blog.isSubscribed
        blog.isSubscribed = !wasSubscribed
        blog.subscriberCount = max(0, blog.subscriberCount + (wasSubscribed ? -1 : 1))
        blogChannel = blog
        do {
            if wasSubscribed {
                _ = try await api.unsubscribeChannel(id: blog.id)
                actionNotice = "Вы отписались от блога"
            } else {
                _ = try await api.subscribeChannel(id: blog.id)
                actionNotice = "Вы подписались на блог"
            }
        } catch {
            blog.isSubscribed = wasSubscribed
            blog.subscriberCount = max(0, blog.subscriberCount + (wasSubscribed ? 1 : -1))
            blogChannel = blog
            actionError = descriptiveMessage(for: error)
        }
    }

    // MARK: - Friends & Moderation

    func performFriendAction(myID: Int?) async {
        guard let detail, !isMutating else { return }
        let relation = ProfileFriendRelation.resolve(friendStatus: detail.friendStatus, myID: myID, targetID: detail.id)
        isMutating = true
        defer { isMutating = false }
        do {
            switch relation {
            case .none, .incomingRequest:
                let res = try await api.sendFriendRequestDetailed(profileId: profileID)
                if let err = res.errorMessage {
                    actionError = err
                    AnixraHaptics.error()
                } else {
                    if let next = res.friendStatus {
                        self.detail?.friendStatus = next
                    } else {
                        self.detail?.friendStatus = relation == .incomingRequest ? 2 : ((myID ?? 0) < detail.id ? 0 : 1)
                    }
                    if relation == .incomingRequest {
                        self.detail?.friendCount += 1
                        AnixraHaptics.success()
                        actionNotice = "Пользователь добавлен в друзья"
                    } else {
                        AnixraHaptics.voteUp()
                        actionNotice = "Заявка в друзья отправлена"
                    }
                }
            case .outgoingRequest, .friend:
                _ = try await api.removeFriendRequest(profileId: profileID)
                self.detail?.friendStatus = nil
                if relation == .friend {
                    self.detail?.friendCount = max(0, (self.detail?.friendCount ?? 1) - 1)
                    actionNotice = "Удалён из друзей"
                } else {
                    actionNotice = "Заявка отменена"
                }
                AnixraHaptics.voteClear()
            }
        } catch {
            actionError = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    func hideIncomingFriendRequest() async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            _ = try await api.hideFriendRequest(profileId: profileID)
            detail?.friendStatus = nil
            AnixraHaptics.voteClear()
            actionNotice = "Заявка скрыта"
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleBlockUser() async {
        guard let current = detail, !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        let wasBlocked = current.isBlocked
        do {
            if wasBlocked {
                _ = try await api.unblockProfile(profileId: profileID)
                detail?.isBlocked = false
                AnixraHaptics.voteClear()
                actionNotice = "Пользователь разблокирован"
            } else {
                _ = try await api.blockProfile(profileId: profileID)
                detail?.isBlocked = true
                detail?.friendStatus = nil
                AnixraHaptics.medium()
                actionNotice = "Пользователь добавлен в чёрный список"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    func toggleMuteBlog() async {
        guard var blog = blogChannel, !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        let nextMuted = !blog.isMuted
        do {
            if nextMuted {
                _ = try await api.muteChannel(id: blog.id)
                actionNotice = "Блог скрыт из вашей ленты"
            } else {
                _ = try await api.unmuteChannel(id: blog.id)
                actionNotice = "Блог возвращён в вашу ленту"
            }
            blog.isMuted = nextMuted
            blogChannel = blog
            AnixraHaptics.tabSwitch()
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    // MARK: - Own Profile Edits

    func updateStatus(_ newStatus: String) async -> Bool {
        guard !isMutating else { return false }
        isMutating = true
        defer { isMutating = false }
        do {
            _ = try await api.editProfileStatus(newStatus)
            detail?.status = newStatus
            AnixraHaptics.success()
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            AnixraHaptics.error()
            return false
        }
    }

    func uploadAvatar(imageData: Data) async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            let res = try await api.uploadProfileAvatar(imageData: imageData)
            if !res.avatar.isEmpty {
                detail?.avatar = res.avatar
            }
            AnixraHaptics.success()
            await load(refresh: true)
        } catch {
            actionError = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    func deleteAvatar() async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            _ = try await api.deleteProfileAvatar()
            AnixraHaptics.voteClear()
            await load(refresh: true)
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func uploadCover(imageData: Data) async {
        guard let blog = blogChannel, !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            let res = try await api.uploadChannelCover(channelId: blog.id, imageData: imageData)
            if res.code == 0, let url = res.url {
                blogChannel?.cover = url
                AnixraHaptics.success()
            } else {
                actionError = "Не удалось загрузить обложку (код \(res.code))"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
            AnixraHaptics.error()
        }
    }

    func deleteCover() async {
        guard let blog = blogChannel, !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            let res = try await api.deleteChannelCover(channelId: blog.id)
            if res.code == 0 {
                blogChannel?.cover = nil
                AnixraHaptics.voteClear()
            } else {
                actionError = "Не удалось удалить обложку (код \(res.code))"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func pinShowcaseSection(_ section: ProfileShowcaseSection) async {
        do {
            let res = try await api.selectPinnedSection(id: section.rawValue)
            if res.code == 0 {
                detail?.pinnedSectionId = section.rawValue
                AnixraHaptics.success()
                actionNotice = "Секция «\(section.title)» закреплена первой"
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    // MARK: - Blog Post Mutations

    func toggleBlogArticleVote(_ article: CommunityArticle, targetVote: Int) async {
        let nextVote = article.vote == targetVote ? 0 : targetVote
        let delta = ReleaseCommentsViewModel.likesDelta(from: article.vote, to: nextVote)
        mutateArticle(id: article.id) { item in
            item.vote = nextVote
            item.voteCount += delta
        }
        do {
            _ = try await api.voteArticle(id: article.id, vote: nextVote)
        } catch {
            mutateArticle(id: article.id) { item in
                item.vote = article.vote
                item.voteCount = article.voteCount
            }
            actionError = descriptiveMessage(for: error)
        }
    }

    func toggleBlogArticlePin(_ article: CommunityArticle) async {
        let nextPinned = !article.isPinned
        mutateArticle(id: article.id) { $0.isPinned = nextPinned }
        do {
            _ = try await api.pinArticle(articleId: article.id, isPinned: nextPinned)
            if let blog = blogChannel {
                await loadBlogArticles(channelID: blog.id, reset: true)
            }
        } catch {
            mutateArticle(id: article.id) { $0.isPinned = !nextPinned }
            actionError = descriptiveMessage(for: error)
        }
    }

    func deleteBlogArticle(_ article: CommunityArticle) async {
        do {
            let res = try await api.deleteArticle(articleId: article.id)
            if res.code == 0 {
                blogArticles.removeAll { $0.id == article.id }
                AnixraHaptics.voteClear()
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    private func mutateArticle(id: Int, transform: (inout CommunityArticle) -> Void) {
        guard let idx = blogArticles.firstIndex(where: { $0.id == id }) else { return }
        transform(&blogArticles[idx])
    }
}

// MARK: - Profile 3.0 Screen

struct ProfileView: View {
    let profileID: Int?

    private enum Sheet: Identifiable {
        case auth(AuthMode)
        case editProfile(login: String, status: String)
        case editStatus(String)
        case blockList
        case loginHistory
        case healthStatus
        case reputation
        case badgeDetail(ProfileBadge)
        case showcaseSettings
        case socialLinks(ProfileSocialResponse, String)
        case roleMembers(ProfileRoleBadge)
        case blogUpgrade
        case createBlogPost(FeedChannel)
        case editBlogPost(CommunityArticle)
        case repostArticle(CommunityArticle)
        case repostWithComment(CommunityArticle, FeedChannel)
        case articleVotes(Int)
        case articleReposts(Int)
        case report(EntityReportSheet.Target)

        var id: String {
            switch self {
            case .auth(let mode): "auth-\(mode.rawValue)"
            case .editProfile: "edit-profile"
            case .editStatus: "edit-status"
            case .blockList: "block-list"
            case .loginHistory: "login-history"
            case .healthStatus: "health-status"
            case .reputation: "reputation"
            case .badgeDetail(let b): "badge-\(b.id)"
            case .showcaseSettings: "showcase-settings"
            case .socialLinks: "social-links"
            case .roleMembers(let r): "role-\(r.id)"
            case .blogUpgrade: "blog-upgrade"
            case .createBlogPost(let ch): "create-post-\(ch.id)"
            case .editBlogPost(let a): "edit-post-\(a.id)"
            case .repostArticle(let a): "repost-\(a.id)"
            case .repostWithComment(let a, let ch): "repost-comment-\(a.id)-\(ch.id)"
            case .articleVotes(let id): "votes-\(id)"
            case .articleReposts(let id): "reposts-\(id)"
            case .report(let target): "report-\(target.id)"
            }
        }
    }

    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileViewModel?
    @State private var sheet: Sheet?
    @State private var activeSection: ProfileShowcaseSection = .statistics
    @State private var didInitPinnedSection = false
    @State private var showFullRegDate = false

    @State private var confirmLogout = false
    @State private var confirmDeleteAvatar = false
    @State private var confirmDeleteCover = false
    @State private var confirmRemoveFriend = false
    @State private var confirmBlockUser = false
    @State private var deletePostCandidate: CommunityArticle?

    @State private var avatarPickerItem: PhotosPickerItem?
    @State private var coverPickerItem: PhotosPickerItem?
    @State private var showsAvatarPicker = false
    @State private var showsCoverPicker = false

    @State private var lightboxImages: [String] = []
    @State private var lightboxIndex: Int?

    private var targetID: Int? { profileID ?? environment.session.profile?.id }

    private var isOwnProfile: Bool {
        guard environment.session.isSignedIn else { return false }
        if profileID == nil { return true }
        return model?.isMyProfile == true || profileID == environment.session.profile?.id
    }

    var body: some View {
        profileWithDialogs
            .photosPicker(isPresented: $showsAvatarPicker, selection: $avatarPickerItem, matching: .images)
            .onChange(of: avatarPickerItem) { _, item in
                handlePickedAvatar(item)
            }
            .photosPicker(isPresented: $showsCoverPicker, selection: $coverPickerItem, matching: .images)
            .onChange(of: coverPickerItem) { _, item in
                handlePickedCover(item)
            }
            .fullScreenCover(isPresented: lightboxPresentedBinding) {
                if let idx = lightboxIndex, !lightboxImages.isEmpty {
                    MediaLightboxView(images: lightboxImages, initialIndex: idx)
                }
            }
            .sheet(item: $sheet) { item in
                sheetView(for: item)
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
    }

    private var baseScrollView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if targetID != nil {
                    loadedContent()
                } else {
                    guestContent
                }
            }
            .containerRelativeFrame(.horizontal)
            .padding(.bottom, 32)
        }
        .background { ambientBackground }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .task(id: targetID) {
            await loadForCurrentTarget()
        }
        .refreshable {
            await model?.load(refresh: true)
        }
        .onChange(of: model?.detail?.avatar) { _, _ in
            if isOwnProfile, let detail = model?.detail {
                environment.session.syncProfile(from: detail)
            }
        }
        .onChange(of: model?.detail?.login) { _, _ in
            if isOwnProfile, let detail = model?.detail {
                environment.session.syncProfile(from: detail)
            }
        }
    }

    private var profileWithDialogs: some View {
        baseScrollView
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) {
                    environment.session.logout()
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Удалить аватар?", isPresented: $confirmDeleteAvatar, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    Task { await model?.deleteAvatar() }
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Удалить обложку профиля?", isPresented: $confirmDeleteCover, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    Task { await model?.deleteCover() }
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Удалить из друзей?", isPresented: $confirmRemoveFriend, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    Task { await model?.performFriendAction(myID: environment.session.profile?.id) }
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog(
                model?.detail?.isBlocked == true ? "Разблокировать пользователя?" : "Заблокировать пользователя?",
                isPresented: $confirmBlockUser,
                titleVisibility: .visible
            ) {
                Button(
                    model?.detail?.isBlocked == true ? "Разблокировать" : "Заблокировать",
                    role: model?.detail?.isBlocked == true ? nil : .destructive
                ) {
                    Task { await model?.toggleBlockUser() }
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog(
                "Удалить запись?",
                isPresented: deletePostPresentedBinding,
                titleVisibility: .visible
            ) {
                Button("Удалить", role: .destructive) {
                    if let candidate = deletePostCandidate {
                        deletePostCandidate = nil
                        Task { await model?.deleteBlogArticle(candidate) }
                    }
                }
                Button("Отмена", role: .cancel) { deletePostCandidate = nil }
            }
    }

    private var lightboxPresentedBinding: Binding<Bool> {
        Binding(get: { lightboxIndex != nil }, set: { if !$0 { lightboxIndex = nil } })
    }

    private var deletePostPresentedBinding: Binding<Bool> {
        Binding(get: { deletePostCandidate != nil }, set: { if !$0 { deletePostCandidate = nil } })
    }

    private func handlePickedAvatar(_ item: PhotosPickerItem?) {
        guard let item else { return }
        avatarPickerItem = nil
        Task {
            if let raw = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: raw),
               let jpeg = img.jpegData(compressionQuality: 0.86) {
                await model?.uploadAvatar(imageData: jpeg)
            }
        }
    }

    private func handlePickedCover(_ item: PhotosPickerItem?) {
        guard let item else { return }
        coverPickerItem = nil
        Task {
            if let raw = try? await item.loadTransferable(type: Data.self),
               let img = UIImage(data: raw),
               let jpeg = img.jpegData(compressionQuality: 0.86) {
                await model?.uploadCover(imageData: jpeg)
            }
        }
    }

    private func loadForCurrentTarget() async {
        guard let id = targetID else {
            model = nil
            return
        }
        if model?.profileID != id {
            model = ProfileViewModel(profileID: id, api: environment.api)
            didInitPinnedSection = false
        }
        await model?.load()
        if let detail = model?.detail, !didInitPinnedSection {
            didInitPinnedSection = true
            let ordered = ProfileShowcaseSection.orderedVisible(
                pinnedSectionID: detail.pinnedSectionId,
                isStatsHidden: detail.isStatsHidden,
                isCountsHidden: detail.isCountsHidden,
                isOwnProfile: isOwnProfile
            )
            activeSection = ordered.first ?? .statistics
        }
    }

    // MARK: - Ambient Smooth Hero Backdrop (Zero Hard Cutoff)

    @ViewBuilder
    private var ambientBackground: some View {
        let coverURL = model?.blogChannel?.coverURL
        let hasCover = coverURL != nil
        let backdropURL = coverURL ?? model?.detail?.avatarURL
        ZStack(alignment: .top) {
            Color(uiColor: .systemBackground)
            if let backdropURL {
                Color.clear
                    .frame(height: hasCover ? 620 : 400)
                    .overlay {
                        LazyImage(url: backdropURL) { state in
                            if let image = state.image {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: hasCover ? 64 : 44)
                                    .scaleEffect(hasCover ? 1.32 : 1.20)
                                    .opacity(hasCover ? 0.44 : 0.34)
                            }
                        }
                    }
                    .drawingGroup()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white.opacity(0.86), location: 0.42),
                                .init(color: .white.opacity(0.28), location: 0.76),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipped()
                    .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Toolbar & Official ••• Menu

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if let detail = model?.detail {
            ToolbarItem(placement: .topBarTrailing) {
                profileMoreMenu(detail)
            }
        }
        if isOwnProfile || !environment.session.isSignedIn {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppRoute.settings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Настройки")
            }
        }
    }

    private func profileMoreMenu(_ detail: ProfileDetail) -> some View {
        let shareURL = URL(string: "https://anixart.tv/profile/\(detail.id)")
        return Menu {
            Button {
                sheet = .loginHistory
            } label: {
                Label("История никнеймов", systemImage: "clock.arrow.circlepath")
            }

            if isOwnProfile {
                Button {
                    sheet = .healthStatus
                } label: {
                    Label("Здоровье аккаунта", systemImage: "heart.text.square")
                }
                Button {
                    sheet = .blockList
                } label: {
                    Label("Чёрный список", systemImage: "hand.raised")
                }
            }

            Divider()

            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                }
                Button {
                    UIPasteboard.general.string = shareURL.absoluteString
                    AnixraHaptics.success()
                    model?.actionNotice = "Ссылка на профиль скопирована"
                } label: {
                    Label("Скопировать ссылку", systemImage: "link")
                }
            }

            if !isOwnProfile && environment.session.isSignedIn {
                if let blog = model?.blogChannel, !blog.isCreator {
                    Button {
                        Task { await model?.toggleMuteBlog() }
                    } label: {
                        Label(
                            blog.isMuted ? "Вернуть блог в ленту" : "Скрыть блог из ленты",
                            systemImage: blog.isMuted ? "eye" : "eye.slash"
                        )
                    }
                }

                Divider()

                Button(role: .destructive) {
                    sheet = .report(.profile(detail.id))
                } label: {
                    Label("Пожаловаться", systemImage: "exclamationmark.triangle")
                }

                Button(role: detail.isBlocked ? nil : .destructive) {
                    confirmBlockUser = true
                } label: {
                    Label(
                        detail.isBlocked ? "Разблокировать" : "Заблокировать",
                        systemImage: detail.isBlocked ? "hand.raised.slash" : "hand.raised"
                    )
                }
            }

            if isOwnProfile && environment.session.isSignedIn {
                Divider()
                Button(role: .destructive) {
                    confirmLogout = true
                } label: {
                    Label("Выйти из аккаунта", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Меню профиля")
    }

    // MARK: - Loaded Profile 3.0 Content

    @ViewBuilder
    private func loadedContent() -> some View {
        if let detail = model?.detail, let model {
            if detail.isDeleted {
                deletedProfileView(detail, model: model)
            } else {
                heroHeader(detail, model: model)
                noticesStack(detail)
                showcaseSection(detail, model: model)
                blogSection(detail, model: model)
            }
        } else if let phase = model?.phase, case .failed(let message) = phase {
            ErrorRetryView(message: message) {
                Task { await model?.load(refresh: true) }
            }
            .frame(maxWidth: .infinity, minHeight: 320)
        } else {
            ProgressView("Загрузка профиля")
                .frame(maxWidth: .infinity, minHeight: 320)
        }
    }

    // MARK: - Hero Header (Cover, Avatar, Identity, Reputation, Status, Roles, Friends, Actions)

    private func heroHeader(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        VStack(spacing: 12) {
            if let coverURL = model.blogChannel?.coverURL {
                heroCoverBanner(coverURL, animationURL: model.blogChannel?.coverAnimationURL)
            }
            heroAvatarButton(detail, hasCover: model.blogChannel?.coverURL != nil)
            VStack(spacing: 7) {
                heroIdentityRow(detail, model: model)
                heroMetaRow(detail)
                heroStatusBlock(detail)
                if !detail.roles.isEmpty {
                    heroRolesStrip(detail.roles)
                }
                if detail.friendCount > 0 || isOwnProfile {
                    heroFriendsPill(detail)
                }
                if environment.session.isSignedIn {
                    actionCapsuleRow(detail, model: model)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func heroCoverBanner(_ coverURL: URL, animationURL: URL? = nil) -> some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                AnixraHaptics.light()
                lightboxImages = [coverURL.absoluteString]
                lightboxIndex = 0
            } label: {
                Color.clear
                    .frame(height: 210)
                    .frame(maxWidth: .infinity)
                    .overlay {
                        AnimatedOrStaticImage(url: coverURL, maxPixelSize: 900)
                    }
                    .overlay {
                        if let animationURL, !environment.settings.isPowerSavingActive {
                            LoopingMediaVideoView(url: animationURL)
                                .allowsHitTesting(false)
                        }
                    }
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: Color.black.opacity(0.14), location: 0.0),
                                .init(color: .clear, location: 0.24),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white, location: 0.07),
                                .init(color: .white, location: 0.62),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipped()
            }
            .buttonStyle(.plain)

            if isOwnProfile {
                Menu {
                    Button { showsCoverPicker = true } label: {
                        Label("Заменить обложку", systemImage: "photo")
                    }
                    Button(role: .destructive) { confirmDeleteCover = true } label: {
                        Label("Удалить обложку", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
                .padding(.trailing, 16)
                .padding(.bottom, 16)
            }
        }
        .padding(.top, -16)
    }

    @ViewBuilder
    private func heroAvatarButton(_ detail: ProfileDetail, hasCover: Bool) -> some View {
        if isOwnProfile {
            Menu {
                if let url = detail.avatarURL?.absoluteString {
                    Button {
                        lightboxImages = [url]
                        lightboxIndex = 0
                    } label: {
                        Label("Открыть фото", systemImage: "photo")
                    }
                }
                Button {
                    showsAvatarPicker = true
                } label: {
                    Label("Изменить аватар", systemImage: "photo.badge.plus")
                }
                if detail.avatarURL != nil {
                    Divider()
                    Button(role: .destructive) {
                        confirmDeleteAvatar = true
                    } label: {
                        Label("Удалить аватар", systemImage: "trash")
                    }
                }
            } label: {
                heroAvatarBadgeView(detail)
            }
            .buttonStyle(.plain)
            .padding(.top, hasCover ? -56 : 8)
        } else {
            Button {
                AnixraHaptics.light()
                if let url = detail.avatarURL?.absoluteString {
                    lightboxImages = [url]
                    lightboxIndex = 0
                }
            } label: {
                heroAvatarBadgeView(detail)
            }
            .buttonStyle(.plain)
            .padding(.top, hasCover ? -56 : 8)
        }
    }

    private func heroAvatarBadgeView(_ detail: ProfileDetail) -> some View {
        ZStack(alignment: .bottomTrailing) {
            ProfileAvatar(url: detail.avatarURL, animationURL: detail.avatarAnimationURL, size: 104)
                .overlay {
                    Circle()
                        .stroke(Color(uiColor: .systemBackground).opacity(0.9), lineWidth: 3)
                }
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)

            if detail.isOnline {
                Circle()
                    .fill(.green)
                    .frame(width: 18, height: 18)
                    .overlay {
                        Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 3)
                    }
                    .offset(x: -2, y: -2)
            } else if isOwnProfile {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 26, height: 26)
                    .overlay {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .overlay {
                        Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2.5)
                    }
            }
        }
    }

    private func heroIdentityRow(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        HStack(spacing: 6) {
            Text(detail.login)
                .font(.title2.weight(.bold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .onLongPressGesture {
                    UIPasteboard.general.string = "https://anixart.tv/profile/\(detail.id)"
                    AnixraHaptics.success()
                    model.actionNotice = "Ссылка на профиль скопирована"
                }

            if detail.isVerified {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.blue)
                    .font(.subheadline)
            }

            if detail.isSponsor {
                Image(systemName: "star.circle.fill")
                    .foregroundStyle(.yellow)
                    .font(.subheadline)
            }

            if let activeBadge = detail.badge {
                Button {
                    AnixraHaptics.light()
                    sheet = .badgeDetail(activeBadge)
                } label: {
                    PosterImage(url: activeBadge.artworkURL)
                        .frame(width: 24, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Значок профиля: \(activeBadge.name)")
            }
        }
    }

    private func heroMetaRow(_ detail: ProfileDetail) -> some View {
        let score = detail.ratingScore
        let color: Color = score > 0 ? .green : (score < 0 ? .red : .secondary)
        let label = score < 0 ? "–\(abs(score))" : "\(score)"
        return HStack(spacing: 8) {
            Button {
                AnixraHaptics.light()
                sheet = .reputation
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "bolt.shield.fill")
                        .font(.caption2)
                    Text(label)
                        .font(.caption.weight(.bold).monospacedDigit())
                }
                .foregroundStyle(color)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(color.opacity(0.15), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Уровень репутации: \(detail.ratingScore)")

            if detail.isOnline {
                Label("В сети", systemImage: "circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            } else if detail.lastActivityTime > 0 {
                Button {
                    withAnimation(.snappy) { showFullRegDate.toggle() }
                } label: {
                    HStack(spacing: 3) {
                        Text("Был(а) \(AnixraFormatters.relativeDate(unixSeconds: detail.lastActivityTime))")
                        Image(systemName: showFullRegDate ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if detail.registerDate > 0 && (detail.isOnline || detail.lastActivityTime == 0 || showFullRegDate) {
                Text("· с \(registeredYear(detail.registerDate))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func heroStatusBlock(_ detail: ProfileDetail) -> some View {
        if isOwnProfile {
            Button {
                AnixraHaptics.light()
                sheet = .editStatus(detail.status)
            } label: {
                Text(detail.status.isEmpty ? "Нажмите, чтобы установить статус" : detail.status)
                    .font(.subheadline)
                    .foregroundStyle(detail.status.isEmpty ? .tertiary : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        } else if !detail.status.isEmpty {
            Text(detail.status)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .textSelection(.enabled)
                .padding(.top, 2)
        }
    }

    private func heroRolesStrip(_ roles: [ProfileRoleBadge]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(roles) { role in
                    Button {
                        AnixraHaptics.light()
                        sheet = .roleMembers(role)
                    } label: {
                        Text(role.name)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(role.tintColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(role.tintColor.opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 2)
    }

    private func heroFriendsPill(_ detail: ProfileDetail) -> some View {
        Button {
            AnixraHaptics.light()
            environment.router.push(.profileFriends(detail.id))
        } label: {
            HStack(spacing: 8) {
                if !detail.friendsPreview.isEmpty {
                    HStack(spacing: -8) {
                        ForEach(detail.friendsPreview.prefix(3)) { friend in
                            ProfileAvatar(url: friend.avatarURL, size: 24)
                                .overlay {
                                    Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5)
                                }
                        }
                    }
                } else {
                    Image(systemName: "person.2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(detail.friendCount > 0 ? "\(detail.friendCount) \(friendsWord(detail.friendCount))" : "Друзья и заявки")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 2)
    }

    @ViewBuilder
    private func actionCapsuleRow(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        if isOwnProfile {
            HStack(spacing: 10) {
                Button {
                    sheet = .editProfile(login: detail.login, status: detail.status)
                } label: {
                    Label("Редактировать", systemImage: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.bordered)
                .clipShape(Capsule())

                Button {
                    if let blog = model.blogChannel {
                        sheet = .createBlogPost(blog)
                    } else {
                        sheet = .blogUpgrade
                    }
                } label: {
                    Label(model.blogChannel != nil ? "Написать" : "Открыть блог", systemImage: model.blogChannel != nil ? "square.and.pencil" : "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
            }
        } else {
            let relation = ProfileFriendRelation.resolve(
                friendStatus: detail.friendStatus,
                myID: environment.session.profile?.id,
                targetID: detail.id
            )
            let hasSocial = !detail.isSocialHidden && hasVisibleSocial(model.social)

            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    if relation == .incomingRequest {
                        Button {
                            Task { await model.performFriendAction(myID: environment.session.profile?.id) }
                        } label: {
                            Label("Принять заявку", systemImage: "person.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())
                        .disabled(model.isMutating)

                        Button {
                            Task { await model.hideIncomingFriendRequest() }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 42, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Circle())
                        .disabled(model.isMutating)
                        .accessibilityLabel("Скрыть заявку")
                    } else {
                        let title: String = switch relation {
                        case .friend: "В друзьях"
                        case .outgoingRequest: "Заявка отправлена"
                        case .none, .incomingRequest: "Добавить в друзья"
                        }
                        let icon: String = switch relation {
                        case .friend: "person.fill.checkmark"
                        case .outgoingRequest: "clock"
                        case .none, .incomingRequest: "person.badge.plus"
                        }
                        let isDisabled = detail.isBlocked || detail.isMeBlocked || (relation == .none && detail.isFriendRequestsDisallowed)

                        Button {
                            if relation == .friend {
                                confirmRemoveFriend = true
                            } else {
                                Task { await model.performFriendAction(myID: environment.session.profile?.id) }
                            }
                        } label: {
                            Label(title, systemImage: icon)
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(relation == .none ? Color.accentColor : .secondary)
                        .clipShape(Capsule())
                        .disabled(model.isMutating || isDisabled)
                    }

                    if hasSocial, let social = model.social {
                        Button {
                            AnixraHaptics.light()
                            sheet = .socialLinks(social, detail.login)
                        } label: {
                            Image(systemName: "link")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 42, height: 38)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Circle())
                        .accessibilityLabel("Соцсети пользователя")
                    }
                }

                if relation == .incomingRequest {
                    Text("Отправил(а) вам заявку в друзья")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    // MARK: - Conditional Notices Stack

    @ViewBuilder
    private func noticesStack(_ detail: ProfileDetail) -> some View {
        VStack(spacing: 10) {
            if detail.isBanned {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(detail.isPermBanned ? "Профиль заблокирован навсегда" : "Профиль временно заблокирован")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                        if let reason = detail.banReason, !reason.isEmpty {
                            Text("Причина: \(reason)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !detail.isPermBanned && detail.banExpires > 0 {
                            Text("До \(AnixraFormatters.dateTime(unixSeconds: detail.banExpires))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if isOwnProfile {
                            Button("Подробнее") {
                                sheet = .healthStatus
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if isOwnProfile && detail.isDeletionRequested {
                HStack(spacing: 10) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Запланировано удаление аккаунта")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        if let deleteAt = detail.deletionDeleteAt, deleteAt > 0 {
                            Text("Дата удаления: \(AnixraFormatters.dateTime(unixSeconds: deleteAt))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if isOwnProfile && detail.isIncognito {
                HStack(spacing: 8) {
                    Image(systemName: "eye.slash.fill")
                        .foregroundStyle(Color.accentColor)
                    Text("Режим инкогнито включён — ваш статус онлайн скрыт")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(11)
                .anixraCardSurface(cornerRadius: 14)
            }

            if !isOwnProfile && detail.isMeBlocked {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .foregroundStyle(.red)
                    Text("Пользователь ограничил вам доступ к своему профилю")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(11)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if !isOwnProfile && (detail.isStatsHidden || detail.isCountsHidden) {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                    Text("Часть разделов скрыта настройками приватности")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(11)
                .anixraCardSurface(cornerRadius: 14)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Profile 3.0 Themed Showcase (Pinned Section + 6 Tabs)

    private func showcaseSection(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        let visibleSections = ProfileShowcaseSection.orderedVisible(
            pinnedSectionID: detail.pinnedSectionId,
            isStatsHidden: detail.isStatsHidden,
            isCountsHidden: detail.isCountsHidden,
            isOwnProfile: isOwnProfile
        )
        let resolvedSection = visibleSections.contains(activeSection) ? activeSection : (visibleSections.first ?? .badges)

        return VStack(alignment: .leading, spacing: 14) {
            // Section Chips Bar + Settings Gear (Own)
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(visibleSections) { section in
                            let isSelected = resolvedSection == section
                            let isPinned = section.rawValue == detail.pinnedSectionId
                            Button {
                                AnixraHaptics.tabSwitch()
                                withAnimation(.snappy(duration: 0.24)) {
                                    activeSection = section
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if isPinned {
                                        Image(systemName: "pin.fill")
                                            .font(.caption2)
                                    }
                                    Text(section.title)
                                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                }
                                .anixraFilterChip(isSelected: isSelected)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if isOwnProfile && !isPinned {
                                    Button {
                                        Task { await model.pinShowcaseSection(section) }
                                    } label: {
                                        Label("Закрепить первой", systemImage: "pin.fill")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }

                if isOwnProfile {
                    Button {
                        AnixraHaptics.light()
                        sheet = .showcaseSettings
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, height: 34)
                            .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Настроить витрину")
                }
            }

            // Active Showcase Tab Body
            switch resolvedSection {
            case .statistics:
                statisticsShowcase(detail)
            case .votes:
                votesShowcase(detail)
            case .collections:
                collectionsShowcase(detail)
            case .comments:
                commentsShowcase(detail)
            case .videos:
                videosShowcase(detail)
            case .badges:
                badgesShowcase(detail)
            }
        }
        .padding(14)
        .background {
            showcaseBackground(detail)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.75)
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func showcaseBackground(_ detail: ProfileDetail) -> some View {
        let start = Color.anixraHex(detail.themeGradientStartColor)
        let end = Color.anixraHex(detail.themeGradientEndColor)
        ZStack {
            Color(uiColor: .secondarySystemGroupedBackground)
            if detail.themeEnabled, let start, let end {
                LinearGradient(
                    colors: [start.opacity(0.22), end.opacity(0.14)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            if detail.themeEnabled, let bgURL = detail.themeBackgroundURL {
                PosterImage(url: bgURL)
                    .opacity(min(max(detail.themeBackgroundAlpha ?? 0.16, 0.08), 0.3))
            }
        }
    }

    @ViewBuilder
    private func statisticsShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !detail.isCountsHidden {
                let totalListed = max(1, detail.listCounts.reduce(0) { $0 + $1.value })
                let segments: [AnixraSegmentedBar.Segment] = [
                    .init(id: "watching", value: detail.watchingCount, color: .green),
                    .init(id: "planned", value: detail.planCount, color: .indigo),
                    .init(id: "completed", value: detail.completedCount, color: .blue),
                    .init(id: "postponed", value: detail.holdOnCount, color: .orange),
                    .init(id: "dropped", value: detail.droppedCount, color: .red),
                ]
                AnixraSegmentedBar(segments: segments, total: totalListed)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8)], spacing: 8) {
                    ForEach(detail.listCounts, id: \.status) { item in
                        NavigationLink(value: AppRoute.profileList(detail.id, item.status, item.title)) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(BookmarkStatus(rawValue: item.status)?.tintColor ?? .secondary)
                                        .frame(width: 7, height: 7)
                                    Text(item.title)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                Text(item.value.formatted())
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 8))
                                .foregroundStyle(.pink)
                            Text("Избранное")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Text(detail.favoriteCount.formatted())
                            .font(.headline.monospacedDigit())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if detail.watchedEpisodeCount > 0 || detail.watchedTime > 0 {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(detail.watchedEpisodeCount.formatted())
                            .font(.title3.weight(.bold).monospacedDigit())
                        Text("Просмотрено серий")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(environment.settings.watchedTimeFormat.format(minutes: detail.watchedTime))
                            .font(.title3.weight(.bold).monospacedDigit())
                        Text("Время просмотра")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if !detail.preferredGenres.isEmpty {
                inlinePreferenceStrip("Жанры", detail.preferredGenres)
            }
            if !detail.preferredAudiences.isEmpty {
                inlinePreferenceStrip("Аудитории", detail.preferredAudiences)
            }
            if !detail.preferredThemes.isEmpty {
                inlinePreferenceStrip("Темы", detail.preferredThemes)
            }

            if !detail.watchDynamics.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Динамика просмотра")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    WatchDynamicsChart(entries: detail.watchDynamics)
                }
            }

            if !detail.history.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Недавно просмотренные")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(detail.history.prefix(6)) { release in
                                ReleaseCard(release: release)
                                    .frame(width: 112)
                            }
                        }
                    }
                }
            }

            NavigationLink(value: AppRoute.profileList(detail.id, 1, "Смотрю")) {
                showcaseFooterCTA("Все списки")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func votesShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if detail.votesPreview.isEmpty {
                Text("Оценённых релизов пока нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(detail.votesPreview.prefix(10)) { release in
                            ReleaseCard(release: release)
                                .frame(width: 120)
                                .overlay(alignment: .topTrailing) {
                                    if let vote = release.yourVote, vote > 0 {
                                        Label("\(vote)", systemImage: "star.fill")
                                            .font(.caption2.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.yellow)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(.black.opacity(0.68), in: Capsule())
                                            .padding(6)
                                    }
                                }
                        }
                    }
                }
            }

            NavigationLink(value: AppRoute.profileVotes(detail.id)) {
                showcaseFooterCTA("Все оценки")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func collectionsShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if detail.collectionsPreview.isEmpty {
                Text("Коллекций пока нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(detail.collectionsPreview) { collection in
                            NavigationLink(value: AppRoute.collection(collection.id)) {
                                CollectionCard(
                                    title: collection.title,
                                    image: collection.imageURL,
                                    releaseCount: collection.releaseCount
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            NavigationLink(value: AppRoute.profileCollections(detail.id)) {
                showcaseFooterCTA(detail.collectionCount > 0 ? "Все коллекции · \(detail.collectionCount)" : "Все коллекции")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func commentsShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if detail.commentsPreview.isEmpty {
                Text("Комментариев пока нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                ForEach(detail.commentsPreview.prefix(4)) { comment in
                    ProfileCommentPreviewCard(comment: comment) { route in
                        environment.router.push(route)
                    }
                }
            }

            NavigationLink(value: AppRoute.profileComments(detail.id)) {
                showcaseFooterCTA(detail.commentCount > 0 ? "Все комментарии · \(detail.commentCount)" : "Все комментарии")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func videosShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if detail.videosPreview.isEmpty {
                Text("Добавленных видео пока нет")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(detail.videosPreview.prefix(6)) { video in
                            VStack(alignment: .leading, spacing: 5) {
                                Color.clear
                                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                    .overlay { PosterImage(url: video.imageURL) }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Text(video.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                            }
                            .frame(width: 170)
                        }
                    }
                }
            }

            NavigationLink(value: AppRoute.profileVideos(detail.id)) {
                showcaseFooterCTA(detail.videoCount > 0 ? "Все видео · \(detail.videoCount)" : "Все видео")
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func badgesShowcase(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if detail.badgesPreview.isEmpty {
                Text("На витрине пока нет значков")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
                    ForEach(detail.badgesPreview.prefix(6)) { badge in
                        Button {
                            AnixraHaptics.light()
                            sheet = .badgeDetail(badge)
                        } label: {
                            VStack(spacing: 6) {
                                PosterImage(url: badge.artworkURL)
                                    .frame(width: 68, height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(
                                                detail.badge?.id == badge.id ? Color.accentColor : Color.primary.opacity(0.08),
                                                lineWidth: detail.badge?.id == badge.id ? 2 : 0.75
                                            )
                                    }
                                Text(badge.name)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            NavigationLink(value: AppRoute.profileBadges(detail.id)) {
                showcaseFooterCTA(detail.badgeCount > 0 ? "Все значки · \(detail.badgeCount)" : "Все значки")
            }
            .buttonStyle(.plain)
        }
    }

    private func showcaseFooterCTA(_ title: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func inlinePreferenceStrip(_ title: String, _ items: [ProfilePreference]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        HStack(spacing: 4) {
                            Text(item.name)
                            Text("\(item.percentage)%")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
        }
    }

    // MARK: - Profile Blog Feed Section

    @ViewBuilder
    private func blogSection(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        if let blog = model.blogChannel {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("Записи блога")
                        .font(.title3.weight(.bold))
                    Spacer()
                    if isOwnProfile {
                        Button {
                            AnixraHaptics.light()
                            sheet = .createBlogPost(blog)
                        } label: {
                            Label("Написать", systemImage: "square.and.pencil")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        if environment.session.isSignedIn {
                            Button {
                                if blog.isSubscribed {
                                    AnixraHaptics.voteClear()
                                } else {
                                    AnixraHaptics.primaryCTA()
                                }
                                Task { await model.toggleSubscribeBlog() }
                            } label: {
                                Text(blog.isSubscribed ? "Вы подписаны" : "Подписаться")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(blog.isSubscribed ? .secondary : Color.accentColor)
                            .controlSize(.small)
                            .disabled(model.isSubscribingBlog)
                        }

                        NavigationLink(value: AppRoute.channel(blog.id)) {
                            Text("Блог")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)

                if model.blogArticles.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.richtext")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text(isOwnProfile ? "Здесь появятся ваши записи" : "В блоге пока нет записей")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if isOwnProfile {
                            Button("Создать первую запись") {
                                sheet = .createBlogPost(blog)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .anixraCardSurface(cornerRadius: 18)
                    .padding(.horizontal, 16)
                } else {
                    ForEach(model.blogArticles) { article in
                        CommunityArticleCard(
                            article: article,
                            isPinAvailable: isOwnProfile,
                            isMuteAvailable: !isOwnProfile,
                            isSignedIn: environment.session.isSignedIn,
                            onOpenArticle: { environment.router.push(.article(article.id)) },
                            onOpenChannel: { id in environment.router.push(.channel(id)) },
                            onOpenAuthor: { id in
                                if id != detail.id { environment.router.push(.profile(id)) }
                            },
                            onOpenImage: { tapped, gallery in
                                lightboxImages = gallery
                                lightboxIndex = gallery.firstIndex(of: tapped) ?? 0
                            },
                            onVote: { vote in
                                guard environment.session.isSignedIn else { return }
                                Task { await model.toggleBlogArticleVote(article, targetVote: vote) }
                            },
                            onRepost: {
                                if environment.session.isSignedIn {
                                    sheet = .repostArticle(article)
                                } else {
                                    sheet = .articleReposts(article.id)
                                }
                            },
                            onShowVotes: { sheet = .articleVotes(article.id) },
                            onShowReposts: { sheet = .articleReposts(article.id) },
                            onPinToggle: { Task { await model.toggleBlogArticlePin(article) } },
                            onEdit: { sheet = .editBlogPost(article) },
                            onDelete: { deletePostCandidate = article },
                            onReport: { sheet = .report(.article(article.id)) }
                        )
                        .padding(.horizontal, 16)
                        .onAppear {
                            if article.id == model.blogArticles.last?.id {
                                Task { await model.loadBlogArticles(channelID: blog.id, reset: false) }
                            }
                        }
                    }
                    if model.isLoadingMoreBlog {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
            }
        } else if isOwnProfile {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Улучшите профиль")
                            .font(.headline)
                        Text("Откройте личный блог, обложку профиля и создание каналов по интересам.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button {
                    sheet = .blogUpgrade
                } label: {
                    Text("Подробнее")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
            }
            .padding(16)
            .anixraCardSurface(cornerRadius: 18)
            .padding(.horizontal, 16)
        }
    }

    private func deletedProfileView(_ detail: ProfileDetail, model: ProfileViewModel) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("Профиль удалён")
                .font(.title3.weight(.bold))
            Text("Этот пользователь удалил свой аккаунт на Anixart.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if detail.friendStatus == 2 {
                Button("Удалить из друзей", role: .destructive) {
                    Task { await model.performFriendAction(myID: environment.session.profile?.id) }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 340)
        .padding(.horizontal, 24)
    }

    // MARK: - Sheet Router

    @ViewBuilder
    private func sheetView(for item: Sheet) -> some View {
        switch item {
        case .auth(let mode):
            AuthView(initialMode: mode)
                .environment(environment)
                .environment(environment.session)
        case .editProfile(let login, let status):
            ProfileEditView(initialLogin: login, initialStatus: status) {
                await model?.load(refresh: true)
            }
            .environment(environment)
        case .editStatus(let current):
            ProfileStatusEditSheet(currentStatus: current) { updated in
                await model?.updateStatus(updated) ?? false
            }
        case .blockList:
            ProfileBlockListSheet()
                .environment(environment)
        case .loginHistory:
            if let id = targetID {
                ProfileLoginHistorySheet(profileID: id, isOwnProfile: isOwnProfile)
                    .environment(environment)
            }
        case .healthStatus:
            ProfileHealthSheet()
                .environment(environment)
        case .reputation:
            ProfileReputationSheet(
                ratingScore: model?.detail?.ratingScore ?? 0,
                isOwnProfile: isOwnProfile,
                hasBlog: model?.blogChannel != nil
            ) {
                sheet = .blogUpgrade
            }
        case .badgeDetail(let badge):
            ProfileBadgeDetailSheet(
                badge: badge,
                isOwnProfile: isOwnProfile,
                isEquipped: model?.detail?.badge?.id == badge.id,
                onMutated: {
                    await model?.load(refresh: true)
                },
                onOpenAllBadges: {
                    if let id = targetID {
                        environment.router.push(.profileBadges(id))
                    }
                }
            )
            .environment(environment)
        case .showcaseSettings:
            ProfileShowcaseSettingsSheet(
                currentPinnedSection: model?.detail?.pinnedSectionId ?? 0,
                showcasedBadgesCount: model?.detail?.badgesPreview.count ?? 0,
                onOpenBadges: {
                    if let id = targetID {
                        environment.router.push(.profileBadges(id))
                    }
                },
                onSaved: {
                    await model?.load(refresh: true)
                }
            )
            .environment(environment)
        case .socialLinks(let social, let login):
            ProfileSocialSheet(login: login, social: social)
        case .roleMembers(let role):
            ProfileRoleMembersSheet(role: role)
                .environment(environment)
        case .blogUpgrade:
            ReputationUpgradeSheet(
                currentLevel: max(1, model?.detail?.ratingScore ?? 1),
                requiredLevel: 2,
                allowUpgrade: true
            ) { created in
                model?.recordCreatedBlog(created)
                Task { await model?.load(refresh: true) }
            }
            .environment(environment)
        case .createBlogPost(let blog):
            ArticleEditorSheet(mode: .create(channel: blog)) { _ in
                Task { await model?.loadBlogArticles(channelID: blog.id, reset: true) }
            }
            .environment(environment)
        case .editBlogPost(let article):
            ArticleEditorSheet(mode: .edit(article: article)) { _ in
                if let blog = model?.blogChannel {
                    Task { await model?.loadBlogArticles(channelID: blog.id, reset: true) }
                }
            }
            .environment(environment)
        case .repostArticle(let article):
            ArticleRepostComposerSheet(
                article: article,
                onInstantReposted: {
                    if let blog = model?.blogChannel {
                        Task { await model?.loadBlogArticles(channelID: blog.id, reset: true) }
                    }
                },
                onOpenWithComment: { channel in
                    sheet = .repostWithComment(article, channel)
                }
            )
            .environment(environment)
        case .repostWithComment(let article, let channel):
            ArticleEditorSheet(mode: .repost(article: article, channel: channel)) { _ in
                if let blog = model?.blogChannel {
                    Task { await model?.loadBlogArticles(channelID: blog.id, reset: true) }
                }
            }
            .environment(environment)
        case .articleVotes(let id):
            ArticleVotesSheet(target: .article(id))
                .environment(environment)
        case .articleReposts(let id):
            ArticleRepostsSheet(articleID: id)
                .environment(environment)
        case .report(let target):
            EntityReportSheet(target: target)
                .environment(environment)
        }
    }

    // MARK: - Guest

    private var guestContent: some View {
        VStack(spacing: 22) {
            ZStack {
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.36), Color.purple.opacity(0.14), Color(uiColor: .systemBackground)],
                    startPoint: .topLeading,
                    endPoint: .bottom
                )
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color.accentColor.opacity(0.32), Color.purple.opacity(0.16)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        Image(systemName: "person.fill")
                            .font(.system(size: 46, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 96, height: 96)
                    .overlay {
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [Color.accentColor.opacity(0.8), Color.purple.opacity(0.4)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 2
                            )
                            .padding(-5)
                    }
                    .accessibilityHidden(true)
                    Text("Гостевой режим")
                        .font(.title2.weight(.bold))
                    Text("Каталог, поиск и закладки доступны без входа")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 32)
                .padding(.horizontal, 24)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 16)

            VStack(spacing: 10) {
                Button {
                    sheet = .auth(.password)
                } label: {
                    Label("Войти по логину и паролю", systemImage: "person.badge.key")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    sheet = .auth(.password)
                } label: {
                    Label("Войти по QR-коду", systemImage: "qrcode")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(title: "На этом устройстве")
                HStack(spacing: 10) {
                    StatTile(title: "Закладки", value: environment.library.bookmarks.count)
                    StatTile(title: "История", value: environment.library.history.count)
                }
                .padding(.horizontal, 16)
            }

            Text("Войдите, чтобы синхронизировать списки, историю и рекомендации между устройствами.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(.top, 8)
    }

    // MARK: - Formatting Helpers

    private func registeredYear(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return "\(Calendar.current.component(.year, from: date))"
    }

    private func friendsWord(_ count: Int) -> String {
        let r100 = count % 100
        let r10 = count % 10
        if (11...14).contains(r100) { return "друзей" }
        switch r10 {
        case 1: return "друг"
        case 2...4: return "друга"
        default: return "друзей"
        }
    }

    private func hasVisibleSocial(_ social: ProfileSocialResponse?) -> Bool {
        guard let social else { return false }
        return !social.vkPage.isEmpty || !social.tgPage.isEmpty || !social.ttPage.isEmpty || !social.discordPage.isEmpty
    }

    private static func compactWatchedTime(_ minutes: Int) -> String {
        guard minutes > 0 else { return "0 ч" }
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "~\(days) дн." }
        if hours > 0 { return "~\(hours) ч" }
        return "\(minutes) мин"
    }
}

// MARK: - Shared Pieces

struct StatTile: View {
    let title: String
    let value: Int

    var body: some View {
        VStack(spacing: 3) {
            Text(value.formatted())
                .font(.title3.weight(.bold))
                .monospacedDigit()
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .anixraCardSurface(cornerRadius: 14)
    }
}

/// A wide collection tile: 16:9 cover, title and the number of titles inside.
struct CollectionCard: View {
    let title: String
    let image: URL?
    let releaseCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay { PosterImage(url: image) }
                .overlay {
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.45)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(releaseCount > 0 ? "\(releaseCount) \(Self.titlesWord(releaseCount))" : "Коллекция")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 180, alignment: .leading)
    }

    private static func titlesWord(_ count: Int) -> String {
        let remainder100 = count % 100
        let remainder10 = count % 10
        if (11...14).contains(remainder100) { return "тайтлов" }
        switch remainder10 {
        case 1: return "тайтл"
        case 2...4: return "тайтла"
        default: return "тайтлов"
        }
    }
}

// MARK: - Quick Status, Blocklist, Login History & Health Sheets

private struct ProfileStatusEditSheet: View {
    let currentStatus: String
    let onSave: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSaving = false

    init(currentStatus: String, onSave: @escaping (String) async -> Bool) {
        self.currentStatus = currentStatus
        self.onSave = onSave
        _text = State(initialValue: currentStatus)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Напишите статус…", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                        .onChange(of: text) { _, newValue in
                            if newValue.count > 80 {
                                text = String(newValue.prefix(80))
                            }
                        }
                } header: {
                    Text("Статус профиля")
                } footer: {
                    Text("\(text.count)/80 символов")
                }
            }
            .navigationTitle("Изменить статус")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        isSaving = true
                        Task {
                            let ok = await onSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSaving = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(isSaving)
                }
            }
        }
        .presentationDetents([.height(260)])
        .presentationDragIndicator(.visible)
    }
}

private struct ProfileBlockListSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var profiles: [ProfileSnippet] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && profiles.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, profiles.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if profiles.isEmpty {
                    ContentUnavailableView("Чёрный список пуст", systemImage: "hand.raised")
                } else {
                    List {
                        ForEach(profiles) { profile in
                            HStack(spacing: 12) {
                                ProfileAvatar(url: profile.avatarURL, size: 36)
                                Text(profile.login)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Button("Разблокировать") {
                                    Task { await unblock(profile) }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Чёрный список")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .task { await load() }
        }
        .presentationDetents([.large])
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            profiles = try await environment.api.blockList(page: 0).content
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func unblock(_ profile: ProfileSnippet) async {
        do {
            _ = try await environment.api.unblockProfile(profileId: profile.id)
            AnixraHaptics.voteClear()
            profiles.removeAll { $0.id == profile.id }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

private struct ProfileLoginHistorySheet: View {
    let profileID: Int
    let isOwnProfile: Bool

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ProfileLoginHistoryItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && items.isEmpty {
                    ProgressView("Загрузка…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, items.isEmpty {
                    ErrorRetryView(message: errorMessage) { Task { await load() } }
                } else if items.isEmpty {
                    ContentUnavailableView(
                        "История никнеймов пуста",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Пользователь ещё не менял никнейм.")
                    )
                } else {
                    List(items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.newLogin)
                                .font(.subheadline.weight(.semibold))
                            if item.timestamp > 0 {
                                Text(AnixraFormatters.relativeDate(unixSeconds: item.timestamp))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("История никнеймов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                if isOwnProfile && !items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Очистить", role: .destructive) {
                            confirmClear = true
                        }
                    }
                }
            }
            .confirmationDialog("Очистить историю никнеймов?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Очистить", role: .destructive) {
                    Task { await clearHistory() }
                }
                Button("Отмена", role: .cancel) {}
            }
            .task { await load() }
        }
        .presentationDetents([.large])
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            items = try await environment.api.profileLoginHistory(id: profileID, page: 0).content
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }

    private func clearHistory() async {
        do {
            let res = try await environment.api.clearLoginHistory()
            if res.code == 0 {
                AnixraHaptics.voteClear()
                items = []
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

private struct ProfileHealthSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var status: ProfileHealthStatusResponse?
    @State private var accountEnforcements: [ProfileEnforcementItem] = []
    @State private var contentEnforcements: [ProfileEnforcementItem] = []
    @State private var appealingItem: ProfileEnforcementItem?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let status {
                    let hasActiveRestriction = status.lastBanExpires > Int(Date().timeIntervalSince1970)
                        || status.blogSuspensionExpires > Int(Date().timeIntervalSince1970)
                        || status.blogMuteExpires > Int(Date().timeIntervalSince1970)
                    Section("Состояние") {
                        LabeledContent("Статус", value: hasActiveRestriction ? "Есть ограничения" : "Всё хорошо")
                        LabeledContent("Всего блокировок", value: "\(status.banCount)")
                        LabeledContent("За последние 3 месяца", value: "\(status.banFor3MonthCount)")
                    }
                    if hasActiveRestriction {
                        Section("Активные ограничения") {
                            if status.lastBanExpires > 0 {
                                LabeledContent("Бан до", value: AnixraFormatters.dateTime(unixSeconds: status.lastBanExpires))
                            }
                            if status.blogSuspensionExpires > 0 {
                                LabeledContent("Ограничение блога до", value: AnixraFormatters.dateTime(unixSeconds: status.blogSuspensionExpires))
                            }
                            if status.blogMuteExpires > 0 {
                                LabeledContent("Мут в блоге до", value: AnixraFormatters.dateTime(unixSeconds: status.blogMuteExpires))
                            }
                        }
                    }

                    if !accountEnforcements.isEmpty {
                        Section("Нарушения аккаунта") {
                            ForEach(accountEnforcements) { item in
                                enforcementRow(item)
                            }
                        }
                    }

                    if !contentEnforcements.isEmpty {
                        Section("Ограничения контента") {
                            ForEach(contentEnforcements) { item in
                                enforcementRow(item)
                            }
                        }
                    }

                    if accountEnforcements.isEmpty && contentEnforcements.isEmpty {
                        Section("История нарушений") {
                            Text("Нарушений не обнаружено")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if isLoading {
                    ProgressView("Проверяем аккаунт…")
                } else if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                        Button("Повторить") { Task { await load() } }
                    }
                }
            }
            .navigationTitle("Здоровье аккаунта")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .sheet(item: $appealingItem) { item in
                EnforcementAppealSheet(enforcement: item) {
                    Task { await load() }
                }
                .environment(environment)
            }
            .task { await load() }
        }
        .presentationDetents([.large])
    }

    private func enforcementRow(_ item: ProfileEnforcementItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(item.localizedTypeTitle)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if item.isRevoked {
                    Text("Снято")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    Text(item.localizedAppealStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if !item.reason.isEmpty {
                Text(item.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                if item.creationTimestamp > 0 {
                    Text(AnixraFormatters.dateTime(unixSeconds: item.creationTimestamp))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if let exp = item.expirationTimestamp, exp > 0 {
                    Text("до \(AnixraFormatters.dateTime(unixSeconds: exp))")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }
            if let moderatorNote = item.appealProcessMessage, !moderatorNote.isEmpty {
                Text("Ответ: \(moderatorNote)")
                    .font(.caption)
                    .foregroundStyle(.primary)
            }
            if item.canSubmitMessageAppeal {
                Button("Подать апелляцию") {
                    appealingItem = item
                }
                .font(.caption.weight(.semibold))
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 3)
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            async let statusTask = environment.api.profileHealthStatus()
            async let accountTask = try? environment.api.accountEnforcements(page: 0)
            async let contentTask = try? environment.api.contentEnforcements(page: 0)
            status = try await statusTask
            accountEnforcements = await accountTask ?? []
            contentEnforcements = await contentTask ?? []
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

private struct EnforcementAppealSheet: View {
    let enforcement: ProfileEnforcementItem
    let onSubmitted: () -> Void

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var isSending = false
    @State private var errorMessage: String?

    private var trimmed: String {
        message.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Нарушение") {
                    Text(enforcement.localizedTypeTitle)
                        .font(.subheadline.weight(.semibold))
                    if !enforcement.reason.isEmpty {
                        Text(enforcement.reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Текст апелляции") {
                    TextField("Опишите, почему ограничение стоит пересмотреть", text: $message, axis: .vertical)
                        .lineLimit(4...8)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Апелляция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSending { ProgressView() } else { Text("Отправить") }
                    }
                    .disabled(trimmed.count < 5 || isSending)
                }
            }
        }
    }

    private func submit() async {
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            let res = try await environment.api.submitEnforcementAppeal(enforcementId: enforcement.id, message: trimmed)
            if res.code == 0 {
                AnixraHaptics.success()
                environment.toast.success("Апелляция отправлена")
                onSubmitted()
                dismiss()
            } else {
                errorMessage = "Не удалось отправить апелляцию (код \(res.code))."
            }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
