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
    private(set) var isMyProfile = false
    private(set) var phase: Phase = .idle
    private(set) var isMutating = false
    var actionError: String?
    private let api: AnixartAPIClient

    init(profileID: Int, api: AnixartAPIClient) {
        self.profileID = profileID
        self.api = api
    }

    func load(refresh: Bool = false) async {
        if phase == .loading, !refresh { return }
        phase = .loading
        let api = self.api
        let profileID = self.profileID
        do {
            async let detailTask = withTimeout(seconds: Self.requestTimeout) {
                try await api.profileDetail(id: profileID)
            }
            async let socialTask: ProfileSocialResponse? = try? api.publicProfileSocial(id: profileID)
            let response = try await detailTask
            guard let profile = response.profile else {
                throw AnixartError.missingData("profile")
            }
            detail = profile
            isMyProfile = response.isMyProfile
            social = await socialTask
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled {
                phase = detail == nil ? .idle : .loaded
                return
            }
            phase = .failed(descriptiveMessage(for: error))
        }
    }

    func toggleFriend() async {
        guard let detail, !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        let status = detail.friendStatus ?? 0
        do {
            if status == 0 {
                _ = try await api.sendFriendRequest(profileId: profileID)
                self.detail?.friendStatus = 2
            } else {
                _ = try await api.removeFriendRequest(profileId: profileID)
                self.detail?.friendStatus = 0
            }
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func blockUser() async {
        guard !isMutating else { return }
        isMutating = true
        defer { isMutating = false }
        do {
            _ = try await api.blockProfile(profileId: profileID)
        } catch {
            actionError = descriptiveMessage(for: error)
        }
    }

    func updateStatus(_ newStatus: String) async -> Bool {
        guard !isMutating else { return false }
        isMutating = true
        defer { isMutating = false }
        do {
            _ = try await api.editProfileStatus(newStatus)
            detail?.status = newStatus
            return true
        } catch {
            actionError = descriptiveMessage(for: error)
            return false
        }
    }
}

/// The profile screen from the official app: cover wash, avatar in a ring,
/// login with the verified seal, counters, badges, friends, collections and
/// watch history. Guests get their own card with local statistics and both
/// sign-in paths, and Settings is one tap away for everyone.
struct ProfileView: View {
    let profileID: Int?

    private enum Sheet: Identifiable {
        case auth(AuthMode)
        case editProfile(login: String, status: String)
        case blockList
        case loginHistory
        case healthStatus

        var id: String {
            switch self {
            case .auth(let mode): "auth-\(mode.rawValue)"
            case .editProfile: "edit-profile"
            case .blockList: "block-list"
            case .loginHistory: "login-history"
            case .healthStatus: "health-status"
            }
        }
    }

    private enum ProfileSectionTab: String, CaseIterable, Identifiable {
        case overview = "Обзор"
        case stats = "Статистика"
        case lists = "Списки"

        var id: String { rawValue }
    }

    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileViewModel?
    @State private var sheet: Sheet?
    @State private var sectionTab: ProfileSectionTab = .overview
    @State private var confirmLogout = false

    private var targetID: Int? { profileID ?? environment.session.profile?.id }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                if let targetID {
                    loadedContent()
                } else {
                    guestContent
                }
            }
            .padding(.bottom, 32)
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 14) {
                    if environment.session.isSignedIn {
                        Button(role: .destructive) {
                            confirmLogout = true
                        } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                        }
                        .accessibilityLabel("Выйти из аккаунта")
                    }
                    NavigationLink(value: AppRoute.settings) {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Настройки")
                }
            }
        }
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Выйти", role: .destructive) {
                environment.session.logout()
            }
            Button("Отмена", role: .cancel) {}
        }
        .task(id: targetID) {
            guard let id = targetID else {
                model = nil
                return
            }
            if model?.profileID != id {
                model = ProfileViewModel(profileID: id, api: environment.api)
            }
            await model?.load()
        }
        .refreshable {
            await model?.load(refresh: true)
        }
        .sheet(item: $sheet) { item in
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
            case .blockList:
                ProfileBlockListSheet()
                    .environment(environment)
            case .loginHistory:
                if let targetID {
                    ProfileLoginHistorySheet(profileID: targetID)
                        .environment(environment)
                }
            case .healthStatus:
                ProfileHealthSheet()
                    .environment(environment)
            }
        }
        .alert(
            "Профиль",
            isPresented: Binding(
                get: { model?.actionError != nil },
                set: { if !$0 { model?.actionError = nil } }
            )
        ) {
            Button("OK") { model?.actionError = nil }
        } message: {
            Text(model?.actionError ?? "")
        }
    }

    // MARK: - Loaded profile

    @ViewBuilder
    private func loadedContent() -> some View {
        if let detail = model?.detail {
            hero(detail)
            Picker("Раздел профиля", selection: $sectionTab) {
                ForEach(ProfileSectionTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            switch sectionTab {
            case .overview:
                if detail.isCountsHidden {
                    hiddenCounts
                } else {
                    counters(detail)
                }
                if !detail.badgesPreview.isEmpty {
                    badges(detail)
                }
                if !detail.friendsPreview.isEmpty {
                    friends(detail)
                }
                if !detail.collectionsPreview.isEmpty {
                    collections(detail)
                }
                if !detail.history.isEmpty {
                    history(detail.history)
                }
            case .stats:
                if !detail.watchDynamics.isEmpty {
                    dynamics(detail.watchDynamics)
                }
                if !detail.preferredGenres.isEmpty {
                    preferences("Любимые жанры", detail.preferredGenres)
                }
                if !detail.preferredAudiences.isEmpty {
                    preferences("Аудитории", detail.preferredAudiences)
                }
                if !detail.preferredThemes.isEmpty {
                    preferences("Темы", detail.preferredThemes)
                }
                if detail.watchDynamics.isEmpty && detail.preferredGenres.isEmpty && detail.preferredAudiences.isEmpty && detail.preferredThemes.isEmpty {
                    ContentUnavailableView("Статистика скрыта или пуста", systemImage: "chart.bar")
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            case .lists:
                profileListsTab(detail)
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

    private func hero(_ detail: ProfileDetail) -> some View {
        VStack(spacing: 14) {
            avatar(detail)
                .padding(.top, 12)

            VStack(spacing: 6) {
                HStack(spacing: 5) {
                    Text(detail.login)
                        .font(.title2.weight(.bold))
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
                }
                if !detail.status.isEmpty {
                    Text(detail.status)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 8) {
                    if detail.ratingScore > 0 {
                        Label("Рейтинг \(detail.ratingScore)", systemImage: "star.fill")
                            .foregroundStyle(.yellow)
                    }
                    if detail.isOnline {
                        Label("В сети", systemImage: "circle.fill")
                            .foregroundStyle(.green)
                    }
                    if detail.registerDate > 0 {
                        Text(registeredSince(detail.registerDate))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption.weight(.medium))
                .labelStyle(.titleAndIcon)

                if environment.session.isSignedIn, let model {
                    HStack(spacing: 10) {
                        if model.isMyProfile || profileID == nil {
                            Button {
                                sheet = .editProfile(login: detail.login, status: detail.status)
                            } label: {
                                Label("Редактировать", systemImage: "pencil")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)

                            Button {
                                sheet = .blockList
                            } label: {
                                Label("Чёрный список", systemImage: "hand.raised")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)

                            Menu {
                                Button {
                                    sheet = .healthStatus
                                } label: {
                                    Label("Здоровье аккаунта", systemImage: "heart.text.square")
                                }
                                Button {
                                    sheet = .loginHistory
                                } label: {
                                    Label("История никнеймов", systemImage: "clock.arrow.circlepath")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .accessibilityLabel("Дополнительно")
                        } else {
                            let friendLabel: String = switch detail.friendStatus {
                            case 1: "В друзьях"
                            case 2: "Заявка отправлена"
                            default: "Добавить в друзья"
                            }
                            Button {
                                Task { await model.toggleFriend() }
                            } label: {
                                Label(friendLabel, systemImage: detail.friendStatus == 1 ? "person.fill.checkmark" : "person.badge.plus")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .buttonStyle(.plain)
                            .disabled(model.isMutating)

                            Menu {
                                Button {
                                    sheet = .loginHistory
                                } label: {
                                    Label("История никнеймов", systemImage: "clock.arrow.circlepath")
                                }
                                Button(role: .destructive) {
                                    Task { await model.blockUser() }
                                } label: {
                                    Label("Заблокировать", systemImage: "hand.raised")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .anixraCardSurface(cornerRadius: 12)
                            }
                            .disabled(model.isMutating)
                            .accessibilityLabel("Действия с профилем")
                        }
                    }
                    .padding(.top, 4)
                }

                if let social = model?.social {
                    socialLinksRow(social)
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func avatar(_ detail: ProfileDetail) -> some View {
        ProfileAvatar(url: detail.avatarURL, size: 104)
            .overlay {
                Circle()
                    .stroke(Color(uiColor: .separator).opacity(0.4), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private func registeredSince(_ timestamp: Int) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let year = Calendar.current.component(.year, from: date)
        return "с \(year)"
    }

    private func counters(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Статистика")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 96), spacing: 10)],
                spacing: 10
            ) {
                ForEach(detail.listCounts, id: \.title) { item in
                    if item.value > 0 {
                        NavigationLink(value: AppRoute.profileList(detail.id, item.status, item.title)) {
                            StatTile(title: item.title, value: item.value)
                        }
                        .buttonStyle(.plain)
                    } else {
                        StatTile(title: item.title, value: item.value)
                    }
                }
                StatTile(title: "Избранное", value: detail.favoriteCount)
                if detail.collectionCount > 0 {
                    NavigationLink(value: AppRoute.profileCollections(detail.id)) {
                        StatTile(title: "Коллекции", value: detail.collectionCount)
                    }
                    .buttonStyle(.plain)
                } else {
                    StatTile(title: "Коллекции", value: detail.collectionCount)
                }
                if detail.friendCount > 0 {
                    NavigationLink(value: AppRoute.profileFriends(detail.id)) {
                        StatTile(title: "Друзья", value: detail.friendCount)
                    }
                    .buttonStyle(.plain)
                } else {
                    StatTile(title: "Друзья", value: detail.friendCount)
                }
                StatTile(title: "Комментарии", value: detail.commentCount)
                if detail.videoCount > 0 {
                    NavigationLink(value: AppRoute.profileVideos(detail.id)) {
                        StatTile(title: "Видео", value: detail.videoCount)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            if detail.watchedEpisodeCount > 0 {
                Text("Просмотрено серий: \(detail.watchedEpisodeCount)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            if detail.watchedTime > 0 {
                Text(Self.watchedTimeText(detail.watchedTime))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
        }
    }

    private var hiddenCounts: some View {
        HStack(spacing: 10) {
            Image(systemName: "eye.slash")
                .foregroundStyle(.secondary)
            Text("Пользователь скрыл статистику")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .padding(.horizontal, 16)
    }

    private func dynamics(_ entries: [WatchDynamicsEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Динамика просмотра")
            WatchDynamicsChart(entries: entries)
                .padding(.horizontal, 16)
            Text("Дневная активность с сервера; дни без просмотров не отображаются.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 16)
        }
    }

    private static func watchedTimeText(_ minutes: Int) -> String {
        guard minutes > 0 else { return "" }
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 {
            return "Время просмотра: \(minutes.formatted()) мин (~\(days) дн.)"
        }
        if hours > 0 {
            return "Время просмотра: \(minutes.formatted()) мин (~\(hours) ч)"
        }
        return "Время просмотра: \(minutes.formatted()) мин"
    }

    private func badges(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Значки")
                Spacer(minLength: 0)
                NavigationLink(value: AppRoute.profileBadges(detail.id)) {
                    Text(detail.badgeCount > 0 ? "Все (\(detail.badgeCount))" : "Все")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(detail.badgesPreview) { badge in
                        VStack(spacing: 6) {
                            PosterImage(url: badge.artworkURL)
                                .frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .stroke(.white.opacity(0.10))
                                }
                            Text(badge.name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(width: 78)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(badge.name)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func friends(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Друзья")
                Spacer(minLength: 0)
                NavigationLink(value: AppRoute.profileFriends(detail.id)) {
                    Text(detail.friendCount > 0 ? "Все (\(detail.friendCount))" : "Все")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(detail.friendsPreview) { friend in
                        NavigationLink(value: AppRoute.profile(friend.id)) {
                            VStack(spacing: 6) {
                                ProfileAvatar(url: friend.avatarURL, size: 64)
                                    .overlay(alignment: .bottomTrailing) {
                                        if friend.isOnline {
                                            Circle()
                                                .fill(.green)
                                                .frame(width: 12, height: 12)
                                                .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 2))
                                        }
                                    }
                                Text(friend.login)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .frame(width: 76)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func collections(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Коллекции")
                Spacer(minLength: 0)
                NavigationLink(value: AppRoute.profileCollections(detail.id)) {
                    Text(detail.collectionCount > 0 ? "Все (\(detail.collectionCount))" : "Все")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
            }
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
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    private func history(_ releases: [AnimeRelease]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "История")
            ReleaseGrid(releases: releases)
        }
    }

    private func preferences(_ title: String, _ items: [ProfilePreference]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 6) {
                            Text(item.name)
                            Text("\(item.percentage)%")
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption.weight(.medium))
                        .anixraTagChip()
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
        }
    }

    // MARK: - Guest

    private var guestContent: some View {
        VStack(spacing: 22) {
            ZStack {
                LinearGradient(
                    colors: [Color.indigo.opacity(0.38), Color.purple.opacity(0.14), Color(uiColor: .systemBackground)],
                    startPoint: .topLeading,
                    endPoint: .bottom
                )
                VStack(spacing: 12) {
                    // The guest header is a decorative profile disc — the one
                    // place where a ring belongs. The toolbar avatar above does
                    // not reuse this shape.
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [.indigo.opacity(0.32), .purple.opacity(0.16)],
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
                                    colors: [.indigo.opacity(0.8), .purple.opacity(0.4)],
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
                    sheet = .auth(.qr)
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

    private func profileListsTab(_ detail: ProfileDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(detail.listCounts, id: \.status) { item in
                NavigationLink(value: AppRoute.profileList(detail.id, item.status, item.title)) {
                    HStack {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(item.value.formatted())
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .anixraCardSurface(cornerRadius: 16)
                }
                .buttonStyle(.plain)
            }

            Divider().padding(.vertical, 4)

            NavigationLink(value: AppRoute.profileCollections(detail.id)) {
                profileSectionRow(title: "Коллекции", count: detail.collectionCount, icon: "square.stack")
            }
            .buttonStyle(.plain)

            NavigationLink(value: AppRoute.profileVideos(detail.id)) {
                profileSectionRow(title: "Видео", count: detail.videoCount, icon: "play.rectangle")
            }
            .buttonStyle(.plain)

            NavigationLink(value: AppRoute.profileBadges(detail.id)) {
                profileSectionRow(title: "Значки", count: detail.badgeCount, icon: "rosette")
            }
            .buttonStyle(.plain)

            NavigationLink(value: AppRoute.profileFriends(detail.id)) {
                profileSectionRow(title: "Друзья", count: detail.friendCount, icon: "person.2")
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
    }

    private func profileSectionRow(title: String, count: Int, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.indigo)
                .frame(width: 24)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
            Text(count.formatted())
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .anixraCardSurface(cornerRadius: 16)
    }
}

// MARK: - Pieces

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
                Section("Статус профиля") {
                    TextField("Напишите статус…", text: $text, axis: .vertical)
                        .lineLimit(2...5)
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
        .presentationDetents([.medium, .large])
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
            profiles.removeAll { $0.id == profile.id }
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}

private extension ProfileView {
    @ViewBuilder
    func socialLinksRow(_ social: ProfileSocialResponse) -> some View {
        let links: [(String, URL?)] = [
            social.vkPage.isEmpty ? nil : ("VK", URL(string: "https://vk.com/\(social.vkPage)")),
            social.tgPage.isEmpty ? nil : ("Telegram", URL(string: "https://t.me/\(social.tgPage)")),
            social.instPage.isEmpty ? nil : ("Instagram", URL(string: "https://instagram.com/\(social.instPage)")),
            social.ttPage.isEmpty ? nil : ("TikTok", URL(string: "https://tiktok.com/@\(social.ttPage)")),
            social.discordPage.isEmpty ? nil : ("Discord: \(social.discordPage)", nil),
        ].compactMap { $0 }

        if !links.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(links, id: \.0) { entry in
                        if let url = entry.1 {
                            Link(destination: url) {
                                Label(entry.0, systemImage: "link")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                    .anixraTagChip()
                            }
                        } else {
                            Button {
                                UIPasteboard.general.string = social.discordPage
                            } label: {
                                Label(entry.0, systemImage: "doc.on.doc")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .anixraTagChip()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
    }
}

private struct ProfileLoginHistorySheet: View {
    let profileID: Int

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ProfileLoginHistoryItem] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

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
            }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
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
}

private struct ProfileHealthSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var status: ProfileHealthStatusResponse?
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
            .task { await load() }
        }
        .presentationDetents([.medium])
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            status = try await environment.api.profileHealthStatus()
        } catch {
            errorMessage = descriptiveMessage(for: error)
        }
    }
}
