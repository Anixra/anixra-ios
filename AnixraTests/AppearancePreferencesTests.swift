import Foundation
import SwiftUI
import Testing
@testable import Anixra

@MainActor
@Suite("Appearance preferences")
struct AppearancePreferencesTests {
    private func makeStore() -> AppearancePreferences {
        let suite = UserDefaults(suiteName: "anixra.appearance.tests.\(UUID().uuidString)") ?? .standard
        return AppearancePreferences(defaults: suite)
    }

    @Test("System is the default and maps to no override")
    func defaultsToSystem() {
        let store = makeStore()
        #expect(store.theme == .system)
        // `nil` lets SwiftUI follow the device setting instead of pinning one.
        #expect(store.theme.colorScheme == nil)
    }

    @Test("Every choice maps to its scheme and survives a new store")
    func roundTrip() {
        let suite = UserDefaults(suiteName: "anixra.appearance.persist.\(UUID().uuidString)") ?? .standard
        let store = AppearancePreferences(defaults: suite)
        store.setTheme(.light)
        #expect(store.theme.colorScheme == .light)

        // A fresh launch reads the same defaults, so the choice is not lost.
        let relaunched = AppearancePreferences(defaults: suite)
        #expect(relaunched.theme == .light)

        relaunched.setTheme(.dark)
        #expect(relaunched.theme.colorScheme == .dark)
        #expect(AppearancePreferences(defaults: suite).theme == .dark)
    }

    @Test("An unknown stored value falls back to the system theme")
    func unknownValue() {
        let suite = UserDefaults(suiteName: "anixra.appearance.unknown.\(UUID().uuidString)") ?? .standard
        suite.set("sepia", forKey: "appearance.theme.v1")
        #expect(AppearancePreferences(defaults: suite).theme == .system)
    }
}
