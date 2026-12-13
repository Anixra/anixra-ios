import SwiftUI
import UIKit

/// Re-tapping the already active dock tab follows one rule on every screen:
/// scrolled down → scroll to the top; already at the top → pop exactly one
/// level; at the tab root → nothing (search keeps its native behavior).
///
/// UIKit would otherwise `popToRootViewController` on a re-tap. The proxy
/// delegate only decides `shouldSelect` for the re-tap and forwards everything
/// else to SwiftUI's own tab bar delegate. Public API only.
struct DockRetapInterceptor: UIViewRepresentable {
    let router: AppRouter

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.proxy.router = router
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        uiView.proxy.router = router
        uiView.install()
    }

    @MainActor
    final class HostView: UIView {
        let proxy = DockRetapProxy()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            install()
            // SwiftUI builds the tab controller lazily; retry once it exists.
            DispatchQueue.main.async { [weak self] in self?.install() }
        }

        func install() {
            guard let root = window?.rootViewController,
                  let tbc = Self.findTabBarController(in: root),
                  tbc.delegate !== proxy else { return }
            proxy.original = tbc.delegate
            tbc.delegate = proxy
        }

        private static func findTabBarController(in vc: UIViewController) -> UITabBarController? {
            if let tbc = vc as? UITabBarController { return tbc }
            for child in vc.children {
                if let found = findTabBarController(in: child) { return found }
            }
            if let presented = vc.presentedViewController {
                return findTabBarController(in: presented)
            }
            return nil
        }
    }
}

@MainActor
final class DockRetapProxy: NSObject, UITabBarControllerDelegate {
    weak var router: AppRouter?
    nonisolated(unsafe) weak var original: (any UITabBarControllerDelegate)?

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || ((original as? NSObject)?.responds(to: aSelector) ?? false)
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        original
    }

    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        if tab === tabBarController.selectedTab {
            return handleRetap(in: tabBarController, isSearch: tab is UISearchTab)
        }
        return original?.tabBarController?(tabBarController, shouldSelectTab: tab) ?? true
    }

    func tabBarController(
        _ tabBarController: UITabBarController,
        shouldSelect viewController: UIViewController
    ) -> Bool {
        if viewController === tabBarController.selectedViewController {
            return handleRetap(in: tabBarController, isSearch: false)
        }
        return original?.tabBarController?(tabBarController, shouldSelect: viewController) ?? true
    }

    /// Returns `true` only when UIKit should continue with its own handling
    /// (search at root, so the field still activates natively).
    private func handleRetap(in tabBarController: UITabBarController, isSearch: Bool) -> Bool {
        guard let router else { return false }
        let selected = tabBarController.selectedViewController
        let nav = selected.flatMap { Self.firstNavigationController(in: $0) }
        if nav?.transitionCoordinator != nil { return false }

        let topController = nav?.topViewController ?? selected
        if let scrollView = topController.flatMap({ Self.primaryScrollView(in: $0.view) }) {
            let topOffset = -scrollView.adjustedContentInset.top
            if scrollView.contentOffset.y > topOffset + 2 {
                scrollView.setContentOffset(
                    CGPoint(x: scrollView.contentOffset.x, y: topOffset),
                    animated: true
                )
                AnixraHaptics.dockRetap(isAtRoot: false)
                return false
            }
        }

        if router.popOne(for: router.tab) {
            AnixraHaptics.dockRetap(isAtRoot: router.path(for: router.tab).isEmpty)
            return false
        }

        AnixraHaptics.dockRetap(isAtRoot: true)
        return isSearch
    }

    private static func firstNavigationController(in vc: UIViewController) -> UINavigationController? {
        if let nav = vc as? UINavigationController { return nav }
        for child in vc.children {
            if let nav = firstNavigationController(in: child) { return nav }
        }
        return nil
    }

    /// The biggest visible vertical scroll view of the screen; horizontal
    /// carousels and chip strips are too short to qualify.
    private static func primaryScrollView(in root: UIView?) -> UIScrollView? {
        guard let root else { return nil }
        var best: UIScrollView?
        var bestArea: CGFloat = 0
        var queue: [UIView] = [root]
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if view.isHidden || view.alpha < 0.01 { continue }
            if let scroll = view as? UIScrollView,
               scroll.isScrollEnabled,
               scroll.bounds.width >= root.bounds.width * 0.8,
               scroll.bounds.height >= root.bounds.height * 0.5 {
                let area = scroll.bounds.width * scroll.bounds.height
                if area > bestArea {
                    best = scroll
                    bestArea = area
                }
            }
            queue.append(contentsOf: view.subviews)
        }
        return best
    }
}
