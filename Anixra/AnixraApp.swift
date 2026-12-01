import SwiftUI

@main
struct AnixraApp: App {
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(environment)
                .environment(environment.library)
                .environment(environment.session)
                .tint(.indigo)
        }
    }
}

struct RootTabView: View {
    enum Tab: String, Hashable, CaseIterable {
        case home, search, bookmarks, settings
    }

    @State private var selection: Tab = .home

    /// CI aid: `ANIXRA_INITIAL_RELEASE=<id>` opens the Home tab with that
    /// release's detail page already pushed, so the screenshot job can verify
    /// the hero background and the native back button. No effect in normal use.
    private var initialReleaseID: Int? {
        ProcessInfo.processInfo.environment["ANIXRA_INITIAL_RELEASE"].flatMap(Int.init)
    }

    var body: some View {
        // The system TabView owns the floating Liquid Glass bar on iOS 26:
        // its shape, refraction, selection capsule, animations and the bottom
        // safe area are all native. Never wrap it in a custom container or
        // override UITabBarAppearance/toolbarBackground here — doing so turns
        // the bar into an opaque rectangle with extra height.
        TabView(selection: $selection) {
            AppNavigation(initialRelease: initialReleaseID) { HomeView() }
                .tabItem { Label("Главная", systemImage: "house.fill") }
                .tag(Tab.home)
            AppNavigation { SearchView() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
                .tag(Tab.search)
            AppNavigation { BookmarksView() }
                .tabItem { Label("Закладки", systemImage: "bookmark.fill") }
                .tag(Tab.bookmarks)
            AppNavigation { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .onOpenURL { url in
            guard url.scheme == "anixra", url.host == "tab",
                  let name = url.pathComponents.dropFirst().first,
                  let tab = Tab(rawValue: name) else { return }
            selection = tab
        }
        .task {
            // Starting on a non-first tab made TabView render an empty page on
            // iOS 26: it never realized the other tabs. Start on Home, then
            // switch on the next run loop. Used by the CI screenshot job.
            guard let raw = ProcessInfo.processInfo.environment["ANIXRA_INITIAL_TAB"],
                  let tab = Tab(rawValue: raw), tab != .home else { return }
            try? await Task.sleep(for: .milliseconds(300))
            selection = tab
        }
    }
}

struct AppNavigation<Content: View>: View {
    var initialRelease: Int? = nil
    @ViewBuilder var content: Content
    @State private var path: [Int] = []

    var body: some View {
        // A bound path keeps regular pushes working exactly as before and lets
        // the CI screenshot job pre-push a release detail (see RootTabView).
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: Int.self) { id in
                    ReleaseDetailView(releaseID: id)
                }
        }
        .task {
            guard let initialRelease, path.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(400))
            path = [initialRelease]
        }
    }
}
