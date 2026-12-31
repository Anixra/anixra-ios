import Foundation
import SwiftUI

/// The tabs of the main window, in bar order: Главная, Обзор, Списки, Лента,
/// Поиск. The search tab is special: iOS 26 renders a tab with `role: .search`
/// as a search item that expands into the search field of the floating bar, so
/// search lives in the dock instead of a button in every navigation bar.
///
/// `community` keeps its historical name because deep links and the screenshot
/// hooks already use it; the user-facing label is "Лента".
enum AppTab: String, Hashable, CaseIterable, Sendable {
    case home
    case discover
    case bookmarks
    case community
    case search
}

enum SearchScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case releases
    case collections
    case channels
    case articles
    case profiles

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Везде"
        case .releases: "Релизы"
        case .collections: "Коллекции"
        case .channels: "Каналы"
        case .articles: "Лента"
        case .profiles: "Люди"
        }
    }

    var prompt: String {
        switch self {
        case .all: "Аниме, коллекции, каналы, посты, люди"
        case .releases: "Аниме, жанр, студия"
        case .collections: "Название или описание коллекции"
        case .channels: "Название канала или блога"
        case .articles: "Текст поста или #хэштег"
        case .profiles: "Никнейм пользователя"
        }
    }
}

struct AchievementClaimPrompt: Identifiable, Equatable, Sendable {
    let id = UUID()
    let code: String
}

struct QrAuthPrompt: Identifiable, Equatable, Sendable {
    let id = UUID()
    let key: String
}

/// Owns the selected tab, per-tab navigation stacks, active search scope, and
/// any external URL awaiting user confirmation.
@Observable
@MainActor
final class AppRouter {
    var tab: AppTab = .home

    var homePath: [AppRoute] = [] {
        didSet {
            let cleaned = Self.deduplicateConsecutive(homePath)
            if cleaned != homePath { homePath = cleaned }
        }
    }
    var discoverPath: [AppRoute] = [] {
        didSet {
            let cleaned = Self.deduplicateConsecutive(discoverPath)
            if cleaned != discoverPath { discoverPath = cleaned }
        }
    }
    var bookmarksPath: [AppRoute] = [] {
        didSet {
            let cleaned = Self.deduplicateConsecutive(bookmarksPath)
            if cleaned != bookmarksPath { bookmarksPath = cleaned }
        }
    }
    var communityPath: [AppRoute] = [] {
        didSet {
            let cleaned = Self.deduplicateConsecutive(communityPath)
            if cleaned != communityPath { communityPath = cleaned }
        }
    }
    var searchPath: [AppRoute] = [] {
        didSet {
            let cleaned = Self.deduplicateConsecutive(searchPath)
            if cleaned != searchPath { searchPath = cleaned }
        }
    }

    var paths: [AppTab: [AppRoute]] {
        get {
            [
                .home: homePath,
                .discover: discoverPath,
                .bookmarks: bookmarksPath,
                .community: communityPath,
                .search: searchPath,
            ]
        }
        set {
            homePath = Self.deduplicateConsecutive(newValue[.home] ?? [])
            discoverPath = Self.deduplicateConsecutive(newValue[.discover] ?? [])
            bookmarksPath = Self.deduplicateConsecutive(newValue[.bookmarks] ?? [])
            communityPath = Self.deduplicateConsecutive(newValue[.community] ?? [])
            searchPath = Self.deduplicateConsecutive(newValue[.search] ?? [])
        }
    }

    var searchScope: SearchScope = .all
    var pendingExternalURL: URL?
    var pendingBookmarksMode: String?
    var pendingAchievementClaim: AchievementClaimPrompt?
    var pendingQrAuth: QrAuthPrompt?
    var isRollingRandomRelease = false

    @ObservationIgnored private var randomRollHandlerToken: UUID?
    @ObservationIgnored private var randomRollHandler: (@MainActor () async -> Void)?

    /// Collapses immediate duplicate routes (for example double-tapping a NavigationLink)
    /// without blocking deeper non-adjacent revisits such as profile -> release -> another profile.
    static func deduplicateConsecutive(_ routes: [AppRoute]) -> [AppRoute] {
        var result: [AppRoute] = []
        result.reserveCapacity(routes.count)
        for route in routes where result.last != route {
            result.append(route)
        }
        return result
    }

    func path(for targetTab: AppTab) -> [AppRoute] {
        switch targetTab {
        case .home: homePath
        case .discover: discoverPath
        case .bookmarks: bookmarksPath
        case .community: communityPath
        case .search: searchPath
        }
    }

    private func setPath(_ newPath: [AppRoute], for targetTab: AppTab) {
        let cleaned = Self.deduplicateConsecutive(newPath)
        switch targetTab {
        case .home:
            if homePath != cleaned { homePath = cleaned }
        case .discover:
            if discoverPath != cleaned { discoverPath = cleaned }
        case .bookmarks:
            if bookmarksPath != cleaned { bookmarksPath = cleaned }
        case .community:
            if communityPath != cleaned { communityPath = cleaned }
        case .search:
            if searchPath != cleaned { searchPath = cleaned }
        }
    }

    /// True when the active tab's topmost pushed route is `.randomRelease`,
    /// enabling the system Liquid Glass dock accessory on iOS 26.1+.
    var isShowingRandomRelease: Bool {
        if case .randomRelease = path(for: tab).last {
            return true
        }
        return false
    }

    func registerRandomRollHandler(token: UUID, action: @escaping @MainActor () async -> Void) {
        randomRollHandlerToken = token
        randomRollHandler = action
    }

    func unregisterRandomRollHandler(token: UUID) {
        guard randomRollHandlerToken == token else { return }
        randomRollHandlerToken = nil
        randomRollHandler = nil
        isRollingRandomRelease = false
    }

    func triggerRandomReleaseRoll() {
        guard !isRollingRandomRelease, let action = randomRollHandler else { return }
        Task { @MainActor in
            await action()
        }
    }

    var requestedSearchScope: SearchScope? {
        get { searchScope }
        set {
            if let newValue {
                searchScope = newValue
            }
        }
    }

    func pathBinding(for targetTab: AppTab) -> Binding<[AppRoute]> {
        switch targetTab {
        case .home:
            Binding(get: { self.homePath }, set: { self.homePath = $0 })
        case .discover:
            Binding(get: { self.discoverPath }, set: { self.discoverPath = $0 })
        case .bookmarks:
            Binding(get: { self.bookmarksPath }, set: { self.bookmarksPath = $0 })
        case .community:
            Binding(get: { self.communityPath }, set: { self.communityPath = $0 })
        case .search:
            Binding(get: { self.searchPath }, set: { self.searchPath = $0 })
        }
    }

    func push(_ route: AppRoute, on targetTab: AppTab? = nil) {
        let resolvedTab = targetTab ?? tab
        if tab != resolvedTab {
            tab = resolvedTab
        }
        var current = path(for: resolvedTab)
        if current.last != route {
            current.append(route)
            setPath(current, for: resolvedTab)
        }
    }

    /// Waits for a modal sheet dismissal transition to settle before pushing a route
    /// so UIKit does not collide sheet dismissal and navigation push animations.
    func pushAfterDismiss(_ route: AppRoute, on targetTab: AppTab? = nil) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            self.push(route, on: targetTab)
        }
    }

    /// Steps back exactly one pushed route (dock re-tap on a screen already
    /// scrolled to its top). Returns `false` at the tab root.
    @discardableResult
    func popOne(for targetTab: AppTab? = nil) -> Bool {
        let resolvedTab = targetTab ?? tab
        var current = path(for: resolvedTab)
        guard !current.isEmpty else { return false }
        current.removeLast()
        setPath(current, for: resolvedTab)
        return true
    }

    func popToRoot(for targetTab: AppTab) {
        setPath([], for: targetTab)
    }
}
