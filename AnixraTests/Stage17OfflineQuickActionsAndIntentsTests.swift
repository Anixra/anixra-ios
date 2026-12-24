import AppIntents
import Foundation
import Testing
@testable import Anixra

@Suite("Stage 17: Offline Mode, Quick Actions & AppIntents")
struct Stage17OfflineQuickActionsAndIntentsTests {
    @Test("Quick action parsing matches all Info.plist shortcut types")
    func quickActionParsingMatchesAllInfoPlistTypes() {
        let expected: [String: AppQuickAction] = [
            "app.anixra.action.continue": .continueWatching,
            "app.anixra.action.search": .search,
            "app.anixra.action.schedule": .schedule,
            "app.anixra.action.random": .randomRelease
        ]

        #expect(AppQuickAction.allCases.count == expected.count)
        for (shortcutType, action) in expected {
            #expect(AppQuickAction(shortcutType: shortcutType) == action)
            #expect(action.rawValue == shortcutType)
        }
        #expect(AppQuickAction(shortcutType: "app.anixra.action.unknown") == nil)
        #expect(AppQuickAction(shortcutType: "") == nil)
    }

    @Test("AppQuickActionCenter enqueues valid shortcuts and consumes once")
    @MainActor
    func quickActionCenterEnqueueAndConsume() {
        let center = AppQuickActionCenter()
        #expect(center.pendingAction == nil)
        #expect(center.consume() == nil)

        #expect(center.enqueue(shortcutType: "app.anixra.action.unknown") == false)
        #expect(center.pendingAction == nil)

        #expect(center.enqueue(shortcutType: AppQuickAction.schedule.rawValue) == true)
        #expect(center.pendingAction == .schedule)
        #expect(center.consume() == .schedule)
        #expect(center.pendingAction == nil)

        center.enqueue(.randomRelease)
        #expect(center.consume() == .randomRelease)
        #expect(center.consume() == nil)
    }

    @Test("NetworkMonitor reflects offline state inversion")
    @MainActor
    func networkMonitorOfflineInversion() {
        let monitor = NetworkMonitor(startMonitoring: false)
        #expect(monitor.isOnline)
        #expect(!monitor.isOffline)

        monitor.setOnlineForTesting(false)
        #expect(!monitor.isOnline)
        #expect(monitor.isOffline)

        monitor.setOnlineForTesting(true)
        #expect(monitor.isOnline)
        #expect(!monitor.isOffline)
    }

    @Test("AnixraShortcutsProvider exposes all four shortcuts")
    func appShortcutsProviderRegistersAllFourIntents() {
        #expect(AnixraShortcutsProvider.appShortcuts.count == 4)
    }
}
