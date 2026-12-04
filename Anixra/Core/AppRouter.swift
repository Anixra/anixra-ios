import Foundation

/// The tabs of the main window, in bar order: Главная, Обзор, Закладки, Лента,
/// Поиск. The search tab is special: iOS 26 renders a tab with `role: .search`
/// as a search item that expands into the search field of the floating bar, so
/// search lives in the dock instead of a button in every navigation bar.
///
/// `community` keeps its historical name because deep links and the screenshot
/// hooks already use it; the user-facing label is "Лента".
enum AppTab: String, Hashable, CaseIterable {
    case home
    case discover
    case bookmarks
    case community
    case search
}

enum SearchScope: String, CaseIterable, Identifiable, Hashable {
    case releases, profiles, collections, articles, channels

    var id: String { rawValue }

    var title: String {
        switch self {
        case .releases: "Релизы"
        case .profiles: "Люди"
        case .collections: "Списки"
        case .articles: "Посты"
        case .channels: "Каналы"
        }
    }
}

/// Owns the selected tab so any screen can hand the user to another tab — the
/// filter button in a feed sends the user to search with the filter applied.
@Observable
@MainActor
final class AppRouter {
    var tab: AppTab = .home
    var requestedSearchScope: SearchScope?
}
