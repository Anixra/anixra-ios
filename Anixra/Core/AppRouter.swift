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

/// Owns the selected tab, per-tab navigation stacks, active search scope, and
/// any external URL awaiting user confirmation.
@Observable
@MainActor
final class AppRouter {
    var tab: AppTab = .home
    var paths: [AppTab: [AppRoute]] = [:]
    var searchScope: SearchScope = .all
    var pendingExternalURL: URL?
    var pendingBookmarksMode: String?
    var isRollingRandomRelease = false

    @ObservationIgnored private var randomRollHandlerToken: UUID?
    @ObservationIgnored private var randomRollHandler: (@MainActor () async -> Void)?

    /// True when the active tab's topmost pushed route is `.randomRelease`,
    /// enabling the system Liquid Glass dock accessory on iOS 26.1+.
    var isShowingRandomRelease: Bool {
        if case .randomRelease = paths[tab]?.last {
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

    func pathBinding(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding(
            get: { self.paths[tab] ?? [] },
            set: { self.paths[tab] = $0 }
        )
    }

    func push(_ route: AppRoute, on targetTab: AppTab? = nil) {
        let resolvedTab = targetTab ?? tab
        if tab != resolvedTab {
            tab = resolvedTab
        }
        var current = paths[resolvedTab] ?? []
        if current.last != route {
            current.append(route)
            paths[resolvedTab] = current
        }
    }

    func popToRoot(for targetTab: AppTab) {
        paths[targetTab] = []
    }
}
