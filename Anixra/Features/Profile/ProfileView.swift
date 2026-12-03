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
    private(set) var phase: Phase = .idle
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
            let response = try await withTimeout(seconds: Self.requestTimeout) {
                try await api.profileDetail(id: profileID)
            }
            guard let profile = response.profile else {
                throw AnixartError.missingData("profile")
            }
            detail = profile
            phase = .loaded
        } catch {
            if error is CancellationError || Task.isCancelled {
                phase = detail == nil ? .idle : .loaded
                return
            }
            phase = .failed(descriptiveMessage(for: error))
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

        var id: String {
            switch self {
            case .auth(let mode): "auth-\(mode.rawValue)"
            }
        }
    }

    @Environment(AppEnvironment.self) private var environment
    @State private var model: ProfileViewModel?
    @State private var sheet: Sheet?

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
                NavigationLink(value: AppRoute.settings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Настройки")
            }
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
            }
        }
    }

    // MARK: - Loaded profile

    @ViewBuilder
    private func loadedContent() -> some View {
        if let detail = model?.detail {
            hero(detail)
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
            if !detail.watchDynamics.isEmpty {
                dynamics(detail.watchDynamics)
            }
            if !detail.collectionsPreview.isEmpty {
                collections(detail)
            }
            if !detail.history.isEmpty {
                history(detail.history)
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
        // The official profile has a cover behind the avatar. A watch-history
        // poster makes the best cover; without one the avatar itself is washed
        // out behind the gradient.
        let cover = detail.history.first?.imageURL ?? detail.avatarURL
        let background = Color(uiColor: .systemBackground)
        return VStack(spacing: 12) {
            ZStack {
                PosterImage(url: cover)
                    .frame(height: 210)
                    .blur(radius: 40)
                    .opacity(0.55)
                    .overlay {
                        // The band starts under the transparent navigation bar,
                        // so its top fades into the background instead of
                        // ending on a straight cut.
                        LinearGradient(
                            stops: [
                                .init(color: background, location: 0.0),
                                .init(color: background.opacity(0.0), location: 0.16),
                                .init(color: Color.indigo.opacity(0.34), location: 0.38),
                                .init(color: Color.purple.opacity(0.14), location: 0.64),
                                .init(color: background, location: 0.94),
                                .init(color: background, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipped()
                avatar(detail)
                    .padding(.top, 10)
            }
            .frame(height: 210)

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
            }
            .padding(.horizontal, 16)
        }
    }

    private func avatar(_ detail: ProfileDetail) -> some View {
        ProfileAvatar(url: detail.avatarURL, size: 108)
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [.indigo, .purple.opacity(0.6)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 3
                    )
                    .padding(-5)
            }
            .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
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
            Text("Дневные counts с сервера; дни без ответа не дорисовываются.")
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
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
        .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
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
