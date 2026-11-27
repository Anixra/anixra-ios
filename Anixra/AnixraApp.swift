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

    var body: some View {
        TabView(selection: $selection) {
            AppNavigation { HomeView() }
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
            // Starting on a non-first tab makes TabView render an empty page on iOS 26:
            // it never realized the other tabs. Start on Home, then switch on the next run loop.
            guard let raw = ProcessInfo.processInfo.environment["ANIXRA_INITIAL_TAB"],
                  let tab = Tab(rawValue: raw), tab != .home else { return }
            try? await Task.sleep(for: .milliseconds(300))
            selection = tab
        }
    }
}

struct AppNavigation<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        NavigationStack {
            content
                .navigationDestination(for: Int.self) { id in
                    ReleaseDetailView(releaseID: id)
                }
        }
    }
}
