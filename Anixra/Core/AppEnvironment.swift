import Foundation
import SwiftUI
import UIKit

@Observable
@MainActor
final class SessionStore {
    private(set) var profile: Profile?
    private(set) var isBusy = false
    var errorMessage: String?

    private let api: AnixartAPIClient
    private let defaults: UserDefaults
    private let profileKey = "account.profile.v1"

    var isSignedIn: Bool { profile != nil && KeychainTokenStore.read() != nil }
    var onAccountChanged: (@MainActor () -> Void)?

    init(api: AnixartAPIClient, defaults: UserDefaults = .standard, syncInitialToken: Bool = true) {
        self.api = api
        self.defaults = defaults
        if let data = defaults.data(forKey: profileKey) {
            profile = try? JSONDecoder().decode(Profile.self, from: data)
        }
        if syncInitialToken {
            let token = KeychainTokenStore.read()
            Task { await api.setToken(token) }
        }
    }

    func signIn(login: String, password: String) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            let response = try await api.signIn(login: login, password: password)
            guard let profile = response.profile, let token = response.profileToken else {
                throw AnixartError.missingData("profileToken")
            }
            try await accept(profile: profile, token: token.token)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Signs in with a session token copied from another Anixart client.
    /// The token is valid only together with its profile id; `profile/{id}`
    /// reports `is_my_profile` when the pair matches.
    func signIn(token: String, profileID: Int) async {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, profileID > 0 else {
            errorMessage = "Укажите корректные ID профиля и токен."
            return
        }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        await api.setToken(trimmed)
        do {
            let response = try await api.profileDetail(id: profileID)
            guard response.isMyProfile, let detail = response.profile else {
                await api.setToken(KeychainTokenStore.read())
                errorMessage = "Токен недействителен или относится к другому профилю."
                return
            }
            let profile = Profile(
                id: detail.id,
                login: detail.login,
                avatar: detail.avatar,
                avatarAnimation: detail.avatarAnimation,
                status: detail.status
            )
            try await accept(profile: profile, token: trimmed)
        } catch {
            await api.setToken(KeychainTokenStore.read())
            errorMessage = error.localizedDescription
        }
    }

    func createQr() async throws -> QrAuthResponse {
        try await api.createQr(device: "\(UIDevice.current.model) Anixra")
    }

    func qrStatus(key: String, secret: String) async throws -> QrAuthResponse {
        try await api.qrStatus(key: key, secret: secret)
    }

    func accept(profile: Profile, token: String) async throws {
        let switchedAccount = self.profile?.id != nil && self.profile?.id != profile.id
        KeychainTokenStore.save(token)
        self.profile = profile
        defaults.set(try JSONEncoder().encode(profile), forKey: profileKey)
        await api.setToken(token)
        if switchedAccount {
            onAccountChanged?()
        }
        errorMessage = nil
    }

    /// Updates cached own-profile metadata (e.g. after avatar or login edit)
    /// so top-bar avatars across all tabs reflect the latest image immediately.
    func syncProfile(from detail: ProfileDetail) {
        guard isSignedIn, profile?.id == detail.id else { return }
        let updated = Profile(
            id: detail.id,
            login: detail.login,
            avatar: detail.avatar,
            avatarAnimation: detail.avatarAnimation,
            status: detail.status
        )
        guard updated != profile else { return }
        self.profile = updated
        if let encoded = try? JSONEncoder().encode(updated) {
            defaults.set(encoded, forKey: profileKey)
        }
    }

    /// Lightweight startup refresh so top-bar avatar & login stay current even if
    /// edited on another device without requiring the user to open Profile first.
    func refreshOwnProfileIfSignedIn() async {
        guard isSignedIn, let id = profile?.id else { return }
        if let response = try? await api.profileDetail(id: id),
           let detail = response.profile {
            syncProfile(from: detail)
        }
    }

    func logout() {
        profile = nil
        defaults.removeObject(forKey: profileKey)
        KeychainTokenStore.remove()
        Task { await api.setToken(nil) }
        onAccountChanged?()
    }
}

@Observable
@MainActor
final class AppEnvironment {
    let api: AnixartAPIClient
    let library: LocalLibraryStore
    let session: SessionStore
    /// Home tab choices: default sub-feed and the saved «Моя вкладка» filter.
    let home: HomePreferences
    /// Theme choice, applied once at the root.
    let appearance: AppearancePreferences
    /// Unified app settings (haptics, power saving, display style, cache limit, proxy).
    let settings: AppSettingsStore
    /// One search state for the whole app: the search tab, and the filter
    /// sheets opened from the feeds, all read and write the same query/filter.
    let search: SearchViewModel
    /// The active playback session, its Picture in Picture controller and the
    /// preferences that survive a restart.
    let playback: PlaybackCoordinator
    /// Unread notifications behind the bell in the Home toolbar.
    let notifications: NotificationBadgeStore
    /// Server-driven Home banner cards (`GET config/bulletins`, e.g. «Твои итоги 2026»).
    let bulletins: BulletinStore
    /// Offline episodes: the queue, the index and the files on disk.
    let downloads: OfflineDownloadManager
    /// Floating iOS 26 Liquid Glass capsule toast banners.
    let toast = AnixraToastCenter()
    /// Live network reachability tracker for offline reading mode.
    let network = NetworkMonitor()
    let router = AppRouter()

    @ObservationIgnored private var isSyncingHistory = false
    @ObservationIgnored private var lastHistorySyncAt: Date = .distantPast

    init() {
        let settings = AppSettingsStore()
        let initialToken = KeychainTokenStore.read()
        let proxyPassword = KeychainTokenStore.readProxyPassword()
        let api = AnixartAPIClient(
            token: initialToken,
            proxy: settings.proxy,
            proxyPassword: proxyPassword
        )
        let library = LocalLibraryStore()
        let session = SessionStore(api: api, syncInitialToken: false)
        self.api = api
        self.library = library
        self.session = session
        self.home = HomePreferences()
        self.appearance = AppearancePreferences()
        self.settings = settings
        settings.applyImagePipelineConfiguration(password: proxyPassword)
        self.search = SearchViewModel(api: api) { [weak session] in
            // Private results are scoped to the account that fetched them; a
            // guest snapshot is never reused after sign-in or logout.
            guard let id = session?.profile?.id else { return "guest" }
            return "account-\(id)"
        }
        let playbackPreferences = PlaybackPreferences()
        let downloads = OfflineDownloadManager(
            resolver: OfflineDownloadResolver(
                api: api,
                preferredQuality: { [weak playbackPreferences] in playbackPreferences?.downloadQuality }
            )
        )
        self.downloads = downloads
        let playback = PlaybackCoordinator(
            api: api,
            library: library,
            session: session,
            preferences: playbackPreferences,
            offline: downloads
        )
        self.playback = playback
        session.onAccountChanged = { [weak playback] in
            Task { await playback?.watchSync.clear() }
        }
        self.notifications = NotificationBadgeStore(api: api, account: session)
        self.notifications.onUnreadChanged = { count in
            BackgroundRefreshManager.shared.syncForegroundUnreadCount(count)
        }
        self.bulletins = BulletinStore(api: api)
        Task {
            try? await api.refreshMirrors()
            if let toggles = try? await api.configToggles() {
                ExtractorConfigStore.shared.update(from: toggles)
            }
        }
    }

    func setBookmark(_ release: AnimeRelease, status: BookmarkStatus?) async throws {
        let previous = library.status(for: release.id)
        library.setBookmark(release, status: status)
        Task { await syncWidgetsAndSpotlight() }
        guard session.isSignedIn else { return }
        do {
            if let status {
                try await api.addBookmark(releaseId: release.id, status: status.rawValue)
            } else if let previous {
                try await api.deleteBookmark(releaseId: release.id, status: previous.rawValue)
            }
        } catch {
            library.setBookmark(release, status: previous)
            Task { await syncWidgetsAndSpotlight() }
            throw error
        }
    }

    func removeBookmark(_ release: AnimeRelease, previous: BookmarkStatus) async throws {
        library.setBookmark(release, status: nil)
        Task { await syncWidgetsAndSpotlight() }
        guard session.isSignedIn else { return }
        do {
            try await api.deleteBookmark(releaseId: release.id, status: previous.rawValue)
        } catch {
            library.setBookmark(release, status: previous)
            Task { await syncWidgetsAndSpotlight() }
            throw error
        }
    }

    /// Clears the local list and, when signed in, the server lists too —
    /// otherwise the next sync would bring the same bookmarks back and the
    /// button would look broken. Returns how many server deletions failed, so
    /// Settings can say so instead of claiming a clean result.
    @discardableResult
    func clearBookmarks() async -> Int {
        let removed = library.bookmarks
        library.clearBookmarks()
        Task { await syncWidgetsAndSpotlight() }
        guard session.isSignedIn else { return 0 }
        var failures = 0
        for record in removed {
            do {
                try await api.deleteBookmark(releaseId: record.release.id, status: record.status.rawValue)
            } catch {
                failures += 1
            }
        }
        return failures
    }

    func synchronizeBookmarks() async {
        guard session.isSignedIn else { return }
        let api = self.api
        var snapshots: [BookmarkStatus: [AnimeRelease]] = [:]
        await withTaskGroup(of: (Int, [AnimeRelease]?).self) { group in
            for status in BookmarkStatus.allCases {
                group.addTask {
                    let releases = try? await api.profileList(status: status.rawValue).content
                    return (status.rawValue, releases)
                }
            }
            for await (rawValue, releases) in group {
                guard let status = BookmarkStatus(rawValue: rawValue),
                      let releases else { continue }
                snapshots[status] = releases
            }
        }
        if snapshots.count == BookmarkStatus.allCases.count {
            library.syncRemoteSnapshots(snapshots)
        } else {
            for (status, releases) in snapshots {
                library.mergeRemote(releases, status: status)
            }
        }
        await syncWidgetsAndSpotlight()
    }

    /// Flushes queued watch mutations and pulls page 0 of the server watch
    /// history so "Продолжить просмотр" stays aligned across devices without
    /// overwriting local playback seconds.
    func synchronizeHistory(force: Bool = false) async {
        guard session.isSignedIn else { return }
        if !force, Date().timeIntervalSince(lastHistorySyncAt) < 30 { return }
        guard !isSyncingHistory else { return }
        isSyncingHistory = true
        defer { isSyncingHistory = false }
        await playback.watchSync.flushIfNeeded()
        guard let page = try? await api.history(page: 0) else { return }
        lastHistorySyncAt = Date()
        let changed = library.syncRemoteHistory(page.content)
        if changed > 0 {
            await syncWidgetsAndSpotlight()
        }
    }

    /// Updates WidgetKit snapshots and CoreSpotlight entries inside the
    /// isolated `<container>/Anixra/<module>/` folders.
    @discardableResult
    func syncWidgetsAndSpotlight(refreshScheduleIfStale: Bool = false) async -> Int {
        WidgetSnapshotSync.syncContinueWatching(
            history: library.history,
            hiddenReleaseIDs: library.hiddenContinueReleaseIDs
        )
        let indexed = await SpotlightIndexer.reindex(
            bookmarks: library.bookmarks,
            history: library.history,
            downloads: downloads.records,
            enabled: settings.spotlightIndexingEnabled
        )
        if refreshScheduleIfStale, WidgetSnapshotSync.isScheduleSnapshotStale(),
           let response = try? await api.schedule() {
            WidgetSnapshotSync.syncSchedule(response)
        }
        return indexed
    }

    // MARK: - Search & URL Routing

    func openCatalogFilter(_ filter: FilterRequest) async {
        router.popToRoot(for: .search)
        router.searchScope = .releases
        router.tab = .search
        await search.applyAndSearch(filter)
    }

    func openSearch(query: String = "", scope: SearchScope = .all) {
        router.popToRoot(for: .search)
        router.searchScope = scope
        search.query = query
        router.tab = .search
    }

    @discardableResult
    func handleURL(_ url: URL) -> OpenURLAction.Result {
        switch AnixartLinkRouter.resolve(url) {
        case .route(let route):
            router.push(route)
            return .handled
        case .tab(let targetTab):
            router.tab = targetTab
            return .handled
        case .hashtag(let tag):
            openSearch(query: "#\(tag)", scope: .articles)
            return .handled
        case .catalogFilter:
            router.popToRoot(for: .search)
            router.searchScope = .releases
            router.tab = .search
            return .handled
        case .achievementClaim(let code):
            router.pendingAchievementClaim = AchievementClaimPrompt(code: code)
            return .handled
        case .qrAuth(let key):
            router.pendingQrAuth = QrAuthPrompt(key: key)
            return .handled
        case .external(let externalURL):
            router.pendingExternalURL = externalURL
            return .handled
        case .ignore:
            return .discarded
        }
    }

    func openExternalDirectly(_ url: URL) {
        UIApplication.shared.open(url)
    }

    func performQuickAction(_ action: AppQuickAction) async {
        switch action {
        case .continueWatching:
            if let record = library.resumeEntries.first {
                playback.present(release: record.release, preferredEpisode: record.episode.position)
            } else {
                router.pendingBookmarksMode = "history"
                router.tab = .bookmarks
            }
        case .search:
            openSearch()
        case .schedule:
            router.push(.schedule)
        case .randomRelease:
            if network.isOffline {
                toast.show("Нет подключения к сети", style: .info)
                return
            }
            do {
                let release = try await api.randomRelease()
                router.push(.randomRelease(release.id))
            } catch {
                toast.error("Не удалось подобрать случайный релиз")
            }
        }
    }
}
