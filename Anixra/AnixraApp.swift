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

        var title: String {
            switch self {
            case .home: "Главная"
            case .search: "Поиск"
            case .bookmarks: "Закладки"
            case .settings: "Настройки"
            }
        }

        var icon: String {
            switch self {
            case .home: "house.fill"
            case .search: "magnifyingglass"
            case .bookmarks: "bookmark.fill"
            case .settings: "gearshape.fill"
            }
        }
    }

    @State private var selection: Tab = .home

    var body: some View {
        VStack(spacing: 0) {
            currentTab
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            tabBar
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onOpenURL { url in
            guard url.scheme == "anixra", url.host == "tab",
                  let name = url.pathComponents.dropFirst().first,
                  let tab = Tab(rawValue: name) else { return }
            selection = tab
        }
        .task {
            // Kept for tooling that launches with ANIXRA_INITIAL_TAB. A custom
            // tab view realises every tab immediately, so no delay is needed.
            guard let raw = ProcessInfo.processInfo.environment["ANIXRA_INITIAL_TAB"],
                  let tab = Tab(rawValue: raw) else { return }
            selection = tab
        }
    }

    @ViewBuilder
    private var currentTab: some View {
        switch selection {
        case .home: AppNavigation { HomeView() }
        case .search: AppNavigation { SearchView() }
        case .bookmarks: AppNavigation { BookmarksView() }
        case .settings: AppNavigation { SettingsView() }
        }
    }

    /// One glass surface, no nested capsules: the selected tab is marked by
    /// tint and weight only. iOS 26's stock TabView puts a glass pill around the
    /// selected item, which reads as a button inside a button - and double
    /// material on top of material.
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 21, weight: selection == tab ? .semibold : .regular))
                        Text(tab.title)
                            .font(.caption2.weight(selection == tab ? .semibold : .regular))
                    }
                    .foregroundStyle(selection == tab ? Color.indigo : Color.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.35))
                .frame(height: 0.5)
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
