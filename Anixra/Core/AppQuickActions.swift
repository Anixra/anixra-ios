import Foundation
import Observation
import UIKit

/// Unified quick actions shared by Home Screen Quick Actions
/// (`UIApplicationShortcutItem`) and Siri Shortcuts (`AppIntents`).
enum AppQuickAction: String, CaseIterable, Hashable, Sendable {
    case continueWatching = "app.anixra.action.continue"
    case search = "app.anixra.action.search"
    case schedule = "app.anixra.action.schedule"
    case randomRelease = "app.anixra.action.random"

    init?(shortcutType: String) {
        self.init(rawValue: shortcutType)
    }
}

/// Coordinates pending quick actions across cold launch (`willConnectTo`),
/// warm launch (`performActionFor`), and `AppIntents` without race conditions.
@Observable
@MainActor
final class AppQuickActionCenter {
    static let shared = AppQuickActionCenter()

    private(set) var pendingAction: AppQuickAction?

    init() {}

    func enqueue(_ action: AppQuickAction) {
        pendingAction = action
    }

    @discardableResult
    func enqueue(shortcutType: String) -> Bool {
        guard let action = AppQuickAction(shortcutType: shortcutType) else {
            return false
        }
        enqueue(action)
        return true
    }

    func consume() -> AppQuickAction? {
        defer { pendingAction = nil }
        return pendingAction
    }
}

/// UIKit scene delegate attached via `AppDelegate.configurationForConnecting`
/// so both cold-launch and warm-launch Home Screen Quick Actions are delivered.
final class AnixraSceneDelegate: NSObject, UIWindowSceneDelegate {
    @MainActor
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let shortcutItem = connectionOptions.shortcutItem {
            _ = AppQuickActionCenter.shared.enqueue(shortcutType: shortcutItem.type)
        }
    }

    @MainActor
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let handled = AppQuickActionCenter.shared.enqueue(shortcutType: shortcutItem.type)
        completionHandler(handled)
    }
}
