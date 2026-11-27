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
                .preferredColorScheme(.dark)
                .tint(.indigo)
        }
    }
}

struct RootTabView: View {
    var body: some View {
        TabView {
            AppNavigation { HomeView() }
                .tabItem { Label("Главная", systemImage: "house.fill") }
            AppNavigation { SearchView() }
                .tabItem { Label("Поиск", systemImage: "magnifyingglass") }
            AppNavigation { BookmarksView() }
                .tabItem { Label("Закладки", systemImage: "bookmark.fill") }
            AppNavigation { SettingsView() }
                .tabItem { Label("Настройки", systemImage: "gearshape.fill") }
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
