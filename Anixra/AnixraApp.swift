import SwiftUI
import UIKit

@main
struct AnixraApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(environment)
                .environment(environment.library)
                .environment(environment.session)
                .tint(environment.appearance.accentColor)
        }
    }
}

/// The app is portrait everywhere except the player, which needs landscape.
/// This is the supported UIKit hook for that policy — no private APIs.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        ErrorTracking.start()
        return true
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationController.shared.supportedOrientations
    }
}

/// Every push in the app goes through one typed route, so a release, a profile
/// and Settings can share a stack. Value links (`NavigationLink(value:)`) carry
/// `AppRoute` instead of a bare release id for that reason.
enum AppRoute: Hashable, Sendable {
    case release(Int)
    case randomRelease(Int)
    /// `nil` means the signed-in user's own profile; a guest with no id gets
    /// the guest card.
    case profile(Int?)
    case settings
    /// Full collection by id: the screen loads its own metadata and paged
    /// releases, never the preview it was opened from.
    case collection(Int)
    /// All comments of one release: paged reads, lazy replies (DOCS_API §17).
    case comments(Int)
    /// Full friends list of one profile (DOCS_API §18).
    case profileFriends(Int)
    /// Full badge sections of one profile (DOCS_API §18).
    case profileBadges(Int)
    /// One bookmark list of one profile by status 1-5 (DOCS_API §18).
    case profileList(Int, Int, String)
    /// Full collections list of one profile (DOCS_API §18).
    case profileCollections(Int)
    /// Full video list of one profile (DOCS_API §18).
    case profileVideos(Int)
    /// Rated & unvoted releases of one profile (Profile 3.0).
    case profileVotes(Int)
    /// Release, collection & article comments of one profile (Profile 3.0).
    case profileComments(Int)
    /// The notification inbox (DOCS_API §19). Needs an account; a guest sees
    /// the sign-in card, never an empty list.
    case notifications
    /// Episodes kept on disk (DOCS_API §20). `nil` is the whole library; an id
    /// narrows the screen to one release.
    case downloads(Int?)
    case channel(Int)
    case article(Int)
    case schedule
    case collectionsHub
    case bookmarkList(BookmarkStatus)
    case favoriteReleases
    case discoverWatching
    case discoverRecommendations
    case channelsDirectory

    /// Most pushed detail screens hide the floating tab bar for full-height
    /// content. Random release keeps the system Liquid Glass dock visible so
    /// the "Ещё случайный" accessory integrates natively into the dock and
    /// moves into the center gap when the dock collapses on scroll.
    var keepsTabBarVisible: Bool {
        if case .randomRelease = self { return true }
        return false
    }
}

extension View {
    /// The single place that maps a route to a screen. Used by the main stack
    /// and by sheets that host their own `NavigationStack` (collections).
    /// Pushed screens hide the floating bar: it belongs to the root tabs only,
    /// so a detail page gets the full height instead of a bar over its content.
    func appRouteDestinations() -> some View {
        navigationDestination(for: AppRoute.self) { route in
            Group {
                switch route {
                case .release(let id):
                    ReleaseDetailView(releaseID: id)
                case .randomRelease(let id):
                    ReleaseDetailView(releaseID: id, allowsRandomRoll: true)
                case .profile(let id):
                    ProfileView(profileID: id)
                case .settings:
                    SettingsView()
                case .collection(let id):
                    CollectionDetailView(collectionID: id)
                case .comments(let id):
                    ReleaseCommentsView(releaseID: id)
                case .profileFriends(let id):
                    ProfileFriendsView(profileID: id)
                case .profileBadges(let id):
                    ProfileBadgesView(profileID: id)
                case .profileList(let id, let status, let title):
                    ProfileListView(profileID: id, status: status, title: title)
                case .profileCollections(let id):
                    ProfileCollectionsView(profileID: id)
                case .profileVideos(let id):
                    ProfileVideosView(profileID: id)
                case .profileVotes(let id):
                    ProfileVotesView(profileID: id)
                case .profileComments(let id):
                    ProfileCommentsView(profileID: id)
                case .notifications:
                    NotificationsView()
                case .downloads(let releaseID):
                    DownloadsView(releaseID: releaseID)
                case .channel(let id):
                    ChannelDetailView(channelID: id)
                case .article(let id):
                    ArticleDetailView(articleID: id)
                case .schedule:
                    ScheduleScreenView()
                case .collectionsHub:
                    CollectionsHubView()
                case .bookmarkList(let status):
                    BookmarkListDetailView(status: status)
                case .favoriteReleases:
                    FavoriteReleasesDetailView()
                case .discoverWatching:
                    DiscoverPagedFeedView(kind: .watching)
                case .discoverRecommendations:
                    DiscoverPagedFeedView(kind: .recommendations)
                case .channelsDirectory:
                    ChannelsDirectoryView()
                }
            }
            .toolbarVisibility(route.keepsTabBarVisible ? .visible : .hidden, for: .tabBar)
        }
    }
}

struct RootTabView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.scenePhase) private var scenePhase

    /// CI aid: `ANIXRA_INITIAL_RELEASE=<id>` opens the Home tab with that
    /// release's detail page already pushed, so the screenshot job can verify
    /// the hero background and the native back button. No effect in normal use.
    private var initialReleaseID: Int? {
        ProcessInfo.processInfo.environment["ANIXRA_INITIAL_RELEASE"].flatMap(Int.init)
    }

    var body: some View {
        @Bindable var router = environment.router
        @Bindable var playback = environment.playback
        // The system TabView owns the floating Liquid Glass bar on iOS 26:
        // its shape, refraction, selection capsule, animations and the bottom
        // safe area are all native. Never wrap it in a custom container or
        // override UITabBarAppearance/toolbarBackground here — doing so turns
        // the bar into an opaque rectangle with extra height.
        //
        // Profile is not a tab: like the official app, the avatar in the top
        // bar opens it, and Settings lives inside the profile page. Search is
        // a tab with `role: .search`, which iOS 26 turns into the dock item
        // that expands into a search field instead of a button in every bar.
        TabView(selection: $router.tab) {
            Tab("Главная", systemImage: "house", value: AppTab.home) {
                AppNavigation(
                    tab: .home,
                    initialRelease: initialReleaseID,
                    automation: true
                ) { HomeView() }
            }
            Tab("Обзор", systemImage: "safari", value: AppTab.discover) {
                AppNavigation(tab: .discover) { DiscoverView() }
            }
            Tab("Моё", systemImage: "bookmark", value: AppTab.bookmarks) {
                AppNavigation(tab: .bookmarks) { BookmarksView() }
            }
            // The official app calls this tab "Лента". The internal case stays
            // `community` so existing deep links and the screenshot hooks that
            // pass `ANIXRA_INITIAL_TAB=community` keep working.
            Tab("Лента", systemImage: "rectangle.stack", value: AppTab.community) {
                AppNavigation(tab: .community) { CommunityView() }
            }
            Tab("Поиск", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                SearchTabView()
            }
        }
        .tabBarMinimizeBehavior(
            (environment.settings.minimizeTabBarOnScroll || router.isShowingRandomRelease)
                ? .onScrollDown
                : .never
        )
        .overlay {
            if environment.settings.isFestiveDecorActive {
                FestiveWinterOverlay(
                    snowfallEnabled: environment.settings.festiveSnowfallEnabled,
                    frostEnabled: environment.settings.festiveFrostEnabled,
                    pauseMotion: environment.settings.isPowerSavingActive
                )
            }
        }
        .onChange(of: router.tab) { _, newTab in
            AnixraHaptics.dockTab(isSearch: newTab == .search)
        }
        .background {
            DockHapticsBridge(
                selectedTabIndex: AppTab.allCases.firstIndex(of: router.tab) ?? 0,
                isAtRoot: (router.paths[router.tab] ?? []).isEmpty
            ) {
                if !(router.paths[router.tab] ?? []).isEmpty {
                    router.popToRoot(for: router.tab)
                }
            }
        }
        .anixraRandomDockAccessory(
            isEnabled: router.isShowingRandomRelease,
            isRolling: router.isRollingRandomRelease
        ) {
            router.triggerRandomReleaseRoll()
        }
        // The player lives at the root, not inside a detail screen: it survives
        // a dismissed detail stack and Picture in Picture can restore it.
        .fullScreenCover(item: $playback.presentedRequest) { request in
            AnixraPlayerView(request: request)
        }
        .sheet(item: $playback.externalPlatformsRelease) { release in
            ReleaseStreamingPlatformsSheet(
                release: release,
                initialPlatforms: []
            ) {
                playback.present(release: release)
            }
            .environment(environment)
        }
        // One place owns the theme, and it is a real view body so a change in
        // Settings re-renders immediately. `nil` keeps the system choice; an
        // explicit value overrides it for every screen, tabs and sheets alike.
        // The player still forces its own dark scheme inside the cover.
        .preferredColorScheme(environment.appearance.theme.colorScheme)
        .tint(environment.appearance.accentColor)
        .environment(\.openURL, OpenURLAction { url in
            environment.handleURL(url)
        })
        .onOpenURL { url in
            _ = environment.handleURL(url)
        }
        .task {
            await environment.session.refreshOwnProfileIfSignedIn()
            await environment.notifications.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await environment.notifications.refresh() }
        }
        .alert(
            "Переход по внешней ссылке",
            isPresented: Binding(
                get: { router.pendingExternalURL != nil },
                set: { if !$0 { router.pendingExternalURL = nil } }
            )
        ) {
            Button("Открыть в браузере") {
                if let url = router.pendingExternalURL {
                    router.pendingExternalURL = nil
                    environment.openExternalDirectly(url)
                }
            }
            Button("Отмена", role: .cancel) {
                router.pendingExternalURL = nil
            }
        } message: {
            if let url = router.pendingExternalURL {
                let host = url.host ?? url.absoluteString
                Text("Вы переходите на сторонний ресурс «\(host)». Приложение не несёт ответственности за содержимое внешних сайтов.\n\n\(url.absoluteString)")
            }
        }
        .task {
            // Starting on a non-first tab made TabView render an empty page on
            // iOS 26: it never realized the other tabs. Start on Home, then
            // switch on the next run loop. Used by the CI screenshot job.
            guard let raw = ProcessInfo.processInfo.environment["ANIXRA_INITIAL_TAB"],
                  let tab = AppTab(rawValue: raw), tab != .home else { return }
            try? await Task.sleep(for: .milliseconds(300))
            environment.router.tab = tab
        }
    }
}

struct AppNavigation<Content: View>: View {
    let tab: AppTab
    var initialRelease: Int? = nil
    /// Only the Home stack reacts to the screenshot-only route variables, so
    /// the other tabs never push a screen the user cannot see.
    var automation = false
    @ViewBuilder var content: Content
    @Environment(AppEnvironment.self) private var appEnvironment

    var body: some View {
        let pathBinding = appEnvironment.router.pathBinding(for: tab)
        NavigationStack(path: pathBinding) {
            content
                .toolbarVisibility(.visible, for: .tabBar)
                .appRouteDestinations()
        }
        .animation(.smooth(duration: 0.28), value: pathBinding.wrappedValue.isEmpty)
        .task {
            guard automation, pathBinding.wrappedValue.isEmpty else { return }
            var routes: [AppRoute] = []
            if let initialRelease { routes.append(.release(initialRelease)) }
            let env = ProcessInfo.processInfo.environment
            if let raw = env["ANIXRA_PROFILE_ID"], let id = Int(raw) {
                routes.append(.profile(id))
            }
            if env["ANIXRA_OPEN_PROFILE"] == "1" {
                routes.append(.profile(nil))
            }
            if env["ANIXRA_OPEN_SETTINGS"] == "1" {
                if !routes.contains(where: { if case .profile = $0 { return true } else { return false } }) {
                    routes.append(.profile(nil))
                }
                routes.append(.settings)
            }
            guard !routes.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(400))
            pathBinding.wrappedValue = routes
        }
    }
}

private extension View {
    @ViewBuilder
    func anixraRandomDockAccessory(
        isEnabled: Bool,
        isRolling: Bool,
        action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.1, *) {
            self.tabViewBottomAccessory(isEnabled: isEnabled) {
                RandomReleaseDockAccessoryView(
                    isRolling: isRolling,
                    action: action
                )
            }
        } else {
            self
        }
    }
}

@available(iOS 26.1, *)
private struct RandomReleaseDockAccessoryView: View {
    let isRolling: Bool
    let action: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        Button {
            AnixraHaptics.dockRandomRoll()
            action()
        } label: {
            HStack(spacing: 8) {
                if isRolling {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.accentColor)
                } else {
                    Image(systemName: "dice.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }

                Text(isRolling ? "Подбираем…" : "Ещё случайный")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                if placement != .inline {
                    Spacer(minLength: 4)
                    Image(systemName: "shuffle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, placement == .inline ? 12 : 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(isRolling)
        .onChange(of: isRolling) { wasRolling, nowRolling in
            if wasRolling && !nowRolling {
                AnixraHaptics.success()
            }
        }
        .accessibilityLabel(isRolling ? "Подбираем случайный релиз" : "Ещё случайный релиз")
    }
}

/// Passive touch observer on the system `UITabBarController.tabBar` (standard
/// public UIKit — zero private APIs, zero appearance overrides) that adds
/// nuanced Taptic Engine feedback for:
/// - finger touch-down on the Liquid Glass dock
/// - sliding the Liquid Glass bubble across tab slots
/// - re-tapping the already-active tab (plus pop-to-root when deep in a stack).
private struct DockHapticsBridge: UIViewRepresentable {
    let selectedTabIndex: Int
    let isAtRoot: Bool
    let onRetapActiveTab: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            selectedTabIndex: selectedTabIndex,
            isAtRoot: isAtRoot,
            onRetapActiveTab: onRetapActiveTab
        )
    }

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: ObserverView, context: Context) {
        context.coordinator.selectedTabIndex = selectedTabIndex
        context.coordinator.isAtRoot = isAtRoot
        context.coordinator.onRetapActiveTab = onRetapActiveTab
        uiView.attachIfNeeded()
    }

    final class ObserverView: UIView {
        weak var coordinator: Coordinator?
        private weak var attachedTabBar: UITabBar?
        private var touchObserver: UILongPressGestureRecognizer?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil {
                detach()
            } else {
                attachIfNeeded()
            }
        }

        func attachIfNeeded() {
            guard window != nil else { return }
            guard let tabBar = findTabBar(), attachedTabBar !== tabBar else { return }
            detach()
            let gesture = UILongPressGestureRecognizer(
                target: coordinator,
                action: #selector(Coordinator.handleDockTouch(_:))
            )
            gesture.minimumPressDuration = 0
            gesture.allowableMovement = .greatestFiniteMagnitude
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
            gesture.delaysTouchesEnded = false
            gesture.delegate = coordinator
            tabBar.addGestureRecognizer(gesture)
            attachedTabBar = tabBar
            touchObserver = gesture
        }

        private func detach() {
            if let bar = attachedTabBar, let gesture = touchObserver {
                bar.removeGestureRecognizer(gesture)
            }
            attachedTabBar = nil
            touchObserver = nil
        }

        private func findTabBar() -> UITabBar? {
            if let root = window?.rootViewController, let found = searchTabBar(in: root) {
                return found
            }
            var responder: UIResponder? = self
            while let current = responder {
                if let tbc = current as? UITabBarController {
                    return tbc.tabBar
                }
                responder = current.next
            }
            return nil
        }

        private func searchTabBar(in vc: UIViewController) -> UITabBar? {
            if let tbc = vc as? UITabBarController {
                return tbc.tabBar
            }
            for child in vc.children {
                if let found = searchTabBar(in: child) {
                    return found
                }
            }
            return nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var selectedTabIndex: Int
        var isAtRoot: Bool
        var onRetapActiveTab: () -> Void

        private var initialSlot: Int?
        private var lastSlot: Int?
        private var didSlideAcrossSlots = false

        init(selectedTabIndex: Int, isAtRoot: Bool, onRetapActiveTab: @escaping () -> Void) {
            self.selectedTabIndex = selectedTabIndex
            self.isAtRoot = isAtRoot
            self.onRetapActiveTab = onRetapActiveTab
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc func handleDockTouch(_ gesture: UILongPressGestureRecognizer) {
            guard let tabBar = gesture.view as? UITabBar else { return }
            let count = max(tabBar.items?.count ?? AppTab.allCases.count, 1)
            let location = gesture.location(in: tabBar)
            let width = max(tabBar.bounds.width, 1)
            let slot = min(max(Int((location.x / width) * CGFloat(count)), 0), count - 1)

            switch gesture.state {
            case .began:
                initialSlot = slot
                lastSlot = slot
                didSlideAcrossSlots = false
                AnixraHaptics.dockTouchDown()

            case .changed:
                guard tabBar.bounds.insetBy(dx: -12, dy: -24).contains(location) else { return }
                if let previous = lastSlot, previous != slot {
                    lastSlot = slot
                    didSlideAcrossSlots = true
                    AnixraHaptics.dockBubbleSlide()
                }

            case .ended:
                let endedSlot = slot
                let wasRetap = !didSlideAcrossSlots
                    && initialSlot == endedSlot
                    && endedSlot == selectedTabIndex
                if wasRetap {
                    AnixraHaptics.dockRetap(isAtRoot: isAtRoot)
                    onRetapActiveTab()
                }
                initialSlot = nil
                lastSlot = nil
                didSlideAcrossSlots = false

            case .cancelled, .failed:
                initialSlot = nil
                lastSlot = nil
                didSlideAcrossSlots = false

            default:
                break
            }
        }
    }
}
