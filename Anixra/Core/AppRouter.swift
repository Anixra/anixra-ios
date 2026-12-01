import Foundation

/// The tabs of the main window, in bar order. The search tab is special: iOS 26
/// renders a tab with `role: .search` as a search item that expands into the
/// search field of the floating bar, so search lives in the dock instead of a
/// button in every navigation bar.
enum AppTab: String, Hashable, CaseIterable {
    case home
    case discover
    case community
    case bookmarks
    case search
}

/// Owns the selected tab so any screen can hand the user to another tab — the
/// filter button in a feed sends the user to search with the filter applied.
@Observable
@MainActor
final class AppRouter {
    var tab: AppTab = .home
}
